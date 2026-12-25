#!/usr/bin/env python3
"""Crypto perps through ccxt: isolated margin, a leverage cap and a stop on every entry. Dry run by default.

  perp_orders.py --limits limits.json --symbol BTC/USDT:USDT --side buy --qty 0.1 --price 100000 --leverage 2 \\
      --stop 85000 --replay recordings/perp-btc.json
Needs `pip install ccxt`. Keys, from a 5dive secret link: PERP_TEST_KEY + PERP_TEST_SECRET (dry run, --paper),
PERP_LIVE_KEY + PERP_LIVE_SECRET (--live), and PERP_TEST_PASSPHRASE / PERP_LIVE_PASSPHRASE on OKX.
"""
import argparse
import json
import math
import os
import sys
import time
import uuid
from pathlib import Path

import desk_guard as guard

EXCHANGES = ("bybit", "okx")    # both have a test account, a leverage setting to read back and a stop sent with the entry
MAINTENANCE = 0.02              # assumed margin the exchange keeps back; most big markets keep less
STOP_AT = 0.5                   # the stop sits no further than half way to the liquidation price


def liquidation(side, price, leverage):
    """Where an isolated position is closed by force, on the careful side. The exchange's own number is read after the fill."""
    return price * (1 - 1 / leverage + MAINTENANCE) if side == "buy" else price * (1 + 1 / leverage - MAINTENANCE)


def prepare(broker, order, snap, limits):
    side, price, stop, lev = order["side"], order["price"], order["stop"], order["leverage"]
    if lev > limits["max_leverage"] or lev < 1:
        raise guard.Refused(f"leverage setting {lev:g}x is outside 1x to the maximum {limits['max_leverage']:g}x")
    if not stop:
        raise guard.Refused("a leveraged entry needs --stop")
    if (stop >= price) == (side == "buy"):
        raise guard.Refused("the stop is on the wrong side of the price")
    liq = liquidation(side, price, lev)
    if abs(price - stop) > STOP_AT * abs(price - liq):
        raise guard.Refused(f"the stop {stop:g} is too close to the liquidation price, about {liq:g}")
    notional = order["qty"] * price
    rate, hours = guard.number(snap["funding_rate"], "funding rate"), guard.number(snap["funding_hours"], "funding hours")
    cost = notional * rate * 24 / hours * (1 if side == "buy" else -1)
    return {"liquidation_about": round(liq, 2), "funding_per_day": round(cost, 2)}


class Perp:
    def __init__(self, args, exchange=None):
        self.name, self.state = args.exchange, Path(args.state)
        kind = "LIVE" if args.live else "TEST"
        if exchange is None:
            import ccxt
            exchange = getattr(ccxt, self.name)({
                "apiKey": os.environ[f"PERP_{kind}_KEY"], "secret": os.environ[f"PERP_{kind}_SECRET"],
                "password": os.environ.get(f"PERP_{kind}_PASSPHRASE", ""), "enableRateLimit": True,
                "options": {"defaultType": "swap"}})
            if not args.live:
                exchange.set_sandbox_mode(True)
        self.x, self.live = exchange, args.live
        self.markets = exchange.load_markets()

    def size(self, symbol, contracts):
        return float(contracts) * float(self.markets[symbol]["contractSize"])

    def positions(self):
        out = []
        for p in self.x.fetch_positions():
            if not p["contracts"]:
                continue
            if not self.markets[p["symbol"]]["linear"]:
                raise guard.Refused(f"{p['symbol']} is settled in the coin itself and cannot be counted here")
            out.append({"symbol": p["symbol"], "price": float(p["markPrice"] or p["entryPrice"]),
                        "qty": self.size(p["symbol"], p["contracts"]) * (-1 if p["side"] == "short" else 1), "raw": p})
        return out

    def equity(self, settle, positions):
        total = float(self.x.fetch_balance()["total"][settle])
        return total + min(0, sum(float(p["raw"].get("unrealizedPnl") or 0) for p in positions))   # open losses count

    def day_start(self, equity):
        """The first balance read from the exchange each UTC day."""
        f, day = self.state / f"day-{self.name}-{'live' if self.live else 'test'}.json", time.strftime("%Y-%m-%d", time.gmtime())
        old = json.loads(f.read_text()) if f.exists() else {}
        if old.get("day") != day:
            old = {"day": day, "equity": equity}
            self.state.mkdir(parents=True, exist_ok=True)
            f.write_text(json.dumps(old))
        return old["equity"]

    def snapshot(self, order):
        m = self.markets[order["symbol"]]
        if not (m["swap"] and m["linear"]):
            raise guard.Refused("only perps settled in a dollar coin, like BTC/USDT:USDT")
        ticker, funding = self.x.fetch_ticker(order["symbol"]), self.x.fetch_funding_rate(order["symbol"])
        positions = self.positions()
        equity = self.equity(m["settle"], positions)
        orders = []
        for o in self.x.fetch_open_orders(None, None, None, {"settleCoin": m["settle"]} if self.name == "bybit" else {}):
            if o.get("reduceOnly"):
                continue
            price = o["price"] or o.get("triggerPrice")
            if not price or o["remaining"] is None:
                raise guard.Refused("an open order there has no size or price to count; cancel it first")
            orders.append({"symbol": o["symbol"], "side": o["side"], "price": float(price),
                           "qty": self.size(o["symbol"], o["remaining"])})
        return {"now": self.x.milliseconds() / 1000, "price": float(ticker["last"]),
                "price_time": (ticker["timestamp"] or 0) / 1000, "market_open": m["active"] is not False,
                "equity": equity, "day_start_equity": self.day_start(equity),
                "positions": [{k: p[k] for k in ("symbol", "qty", "price")} for p in positions],
                "open_orders": orders, "shortable": True, "funding_rate": funding["fundingRate"],
                "funding_hours": float((funding.get("interval") or "8h").rstrip("h"))}

    def set_leverage(self, order, limits, seen):
        """Isolated margin and the leverage, set on the exchange and read back. No match, no order."""
        if seen["closing"]:
            return
        symbol, lev = order["symbol"], order["leverage"]
        if self.name == "okx":                    # OKX sets both in one call
            self.x.set_leverage(lev, symbol, {"marginMode": "isolated"})
            back = self.x.fetch_leverage(symbol, {"marginMode": "isolated"})
            mode = back["marginMode"]
        else:
            self.x.set_margin_mode("isolated", symbol, {"leverage": lev})
            self.x.set_leverage(lev, symbol)
            back = self.x.fetch_leverage(symbol)
            mode = self.x.privateGetV5AccountInfo()["result"]["marginMode"].split("_")[0].lower()
        got = {float(back["longLeverage"]), float(back["shortLeverage"])}
        if mode != "isolated" or got != {float(lev)}:
            raise guard.Refused(f"the exchange reads back {mode} margin at {sorted(got)}x, not isolated at {lev:g}x")

    def place(self, order):
        symbol = order["symbol"]
        amount = float(self.x.amount_to_precision(symbol, order["qty"] / float(self.markets[symbol]["contractSize"])))
        params = {"clientOrderId": uuid.uuid4().hex}
        if order["closing"]:
            params["reduceOnly"] = True
        else:
            params["stopLoss"] = {"triggerPrice": order["stop"]}
        if self.name == "okx":
            params["marginMode"] = "isolated"
        price = float(self.x.price_to_precision(symbol, order["price"]))
        return {"id": self.x.create_order(symbol, "limit", order["side"], amount, price, params)["id"]}

    def read_back(self, order, reply, limits):
        time.sleep(3)
        positions = self.positions()
        mine = next((p for p in positions if p["symbol"] == order["symbol"]), None)
        m = self.markets[order["symbol"]]
        out = {"held": mine["qty"] if mine else 0, "liquidation_price": mine and mine["raw"].get("liquidationPrice"),
               "account_leverage": guard.account_leverage(positions, self.equity(m["settle"], positions), limits)}
        liq, stop = out["liquidation_price"], order["stop"]
        if mine and liq and stop and not order["closing"]:
            entry = float(mine["raw"]["entryPrice"])
            if abs(entry - stop) > STOP_AT * abs(entry - float(liq)):
                out["account_leverage"] = math.inf       # trips the switch and alerts the lead
                out["problem"] = "the exchange's liquidation price is too close to the stop"
        return out


def main(argv=None, connect=None):
    p = guard.arguments(argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter))
    p.add_argument("--exchange", choices=EXCHANGES, default=EXCHANGES[0])
    p.add_argument("--leverage", type=int, default=1, help="set on the exchange for this market; 1 is none")
    p.add_argument("--stop", type=float, help="stop price, sent with the order; every entry needs one")
    args = p.parse_args(argv)
    return guard.run(args, connect or (lambda a: guard.Recording(a.replay) if a.replay else Perp(a)), prepare)


if __name__ == "__main__":
    sys.exit(main())
