#!/usr/bin/env python3
"""US stocks through Alpaca's Trading API. Dry run by default; needs only Python.

  alpaca_orders.py --limits limits.json --symbol AAPL --side buy --qty 10 --price 200 --replay recordings/alpaca-aapl.json
Keys, from a 5dive secret link: ALPACA_PAPER_KEY_ID + ALPACA_PAPER_SECRET (dry run, --paper),
ALPACA_LIVE_KEY_ID + ALPACA_LIVE_SECRET (--live).
"""
import argparse
import json
import os
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid
from datetime import datetime

import desk_guard as guard

DATA = "https://data.alpaca.markets"
STEPS = (1, 2, 4)      # the only values Alpaca accepts for max_margin_multiplier


def http(method, url, headers, body=None):
    req = urllib.request.Request(url, method=method, headers={**headers, "Content-Type": "application/json"},
                                 data=json.dumps(body).encode() if body is not None else None)
    try:
        with urllib.request.urlopen(req, timeout=15) as r:
            return json.loads(r.read() or b"null")
    except urllib.error.HTTPError as e:       # the broker answered: this is a rejection, not a lost call
        raise guard.Refused(f"Alpaca said {e.code}: {e.read()[:300].decode(errors='replace')}") from None


def when(text):
    head, _, tail = text.replace("Z", "+00:00").partition(".")     # Alpaca sends nanoseconds
    zone = tail[tail.index("+" if "+" in tail else "-"):] if tail else ""
    return datetime.fromisoformat(head + zone).timestamp()


class Alpaca:
    def __init__(self, args, call=http):
        kind = "LIVE" if args.live else "PAPER"
        self.base = "https://api.alpaca.markets" if args.live else "https://paper-api.alpaca.markets"
        self.headers = {"APCA-API-KEY-ID": os.environ[f"ALPACA_{kind}_KEY_ID"],
                        "APCA-API-SECRET-KEY": os.environ[f"ALPACA_{kind}_SECRET"]}
        self.http = call

    def call(self, method, path, body=None, base=None):
        return self.http(method, (base or self.base) + path, self.headers, body)

    def positions(self):
        return [{"symbol": p["symbol"], "price": float(p["current_price"]),
                 "qty": abs(float(p["qty"])) * (-1 if p["side"] == "short" else 1)}
                for p in self.call("GET", "/v2/positions")]

    def snapshot(self, order):
        symbol = urllib.parse.quote(order["symbol"], safe="")
        account = self.call("GET", "/v2/account")
        if account["status"] != "ACTIVE" or account["trading_blocked"] or account["account_blocked"]:
            raise guard.Refused("the Alpaca account cannot trade right now")
        asset = self.call("GET", f"/v2/assets/{symbol}")
        if not asset["tradable"]:
            raise guard.Refused(f"{order['symbol']} is not tradable at Alpaca")
        clock = self.call("GET", "/v2/clock")
        trade = self.call("GET", f"/v2/stocks/{symbol}/trades/latest", base=DATA)["trade"]
        waiting = self.call("GET", "/v2/orders?status=open&limit=500")
        if len(waiting) >= 500:
            raise guard.Refused("too many open orders to count")
        orders = []
        for o in waiting:
            price = o["limit_price"] or o["stop_price"]
            if not o["qty"] or not price:
                raise guard.Refused(f"open order {o['id']} has no size or price to count; cancel it first")
            orders.append({"symbol": o["symbol"], "side": o["side"], "price": float(price),
                           "qty": float(o["qty"]) - float(o["filled_qty"] or 0)})
        return {"now": when(clock["timestamp"]), "price": float(trade["p"]), "price_time": when(trade["t"]),
                "market_open": clock["is_open"] or order["extended"],
                "equity": float(account["equity"]), "day_start_equity": float(account["last_equity"]),
                "positions": self.positions(), "open_orders": orders,
                "shortable": account["shorting_enabled"] and asset["shortable"] and asset["borrow_status"] == "easy_to_borrow"}

    def set_leverage(self, order, limits, seen):
        """Alpaca's own cap, on its nearest step that is not above the maximum. The guard does the exact number."""
        if seen["closing"]:
            return
        want = max(s for s in STEPS if s <= limits["max_leverage"])
        path = "/v2/account/configurations"
        self.call("PATCH", path, {"max_margin_multiplier": str(want)})
        got = float(self.call("GET", path)["max_margin_multiplier"])
        if got > limits["max_leverage"]:
            raise guard.Refused(f"Alpaca still allows {got:g}x after it was set to {want}x")

    def place(self, order):
        body = {"symbol": order["symbol"], "side": order["side"], "qty": f"{order['qty']:g}", "type": "limit",
                "limit_price": f"{order['price']:.10g}", "time_in_force": "day",
                "client_order_id": f"desk-{uuid.uuid4()}"}
        if order["extended"]:
            body["extended_hours"] = True
        if order["stop"] and not order["closing"]:
            body.update(order_class="oto", stop_loss={"stop_price": f"{order['stop']:.10g}"})
        try:
            return self.call("POST", "/v2/orders", body)
        except OSError:          # the line dropped: ask whether it arrived, never send it twice
            time.sleep(2)
            return self.call("GET", f"/v2/orders:by_client_order_id?client_order_id={body['client_order_id']}")

    def read_back(self, order, reply, limits):
        for _ in range(10):
            now = self.call("GET", f"/v2/orders/{reply['id']}")
            if now["status"] in ("filled", "canceled", "expired", "rejected"):
                break
            time.sleep(1)
        positions, account = self.positions(), self.call("GET", "/v2/account")
        return {"status": now["status"], "filled": now["filled_qty"], "price": now["filled_avg_price"],
                "account_leverage": guard.account_leverage(positions, float(account["equity"]), limits)}


def prepare(broker, order, snap, limits):
    if order["extended"] and order["stop"]:
        raise guard.Refused("Alpaca takes no attached stop outside regular hours")
    if order["stop"] and (order["stop"] >= order["price"]) == (order["side"] == "buy"):
        raise guard.Refused("the stop is on the wrong side of the price")
    return {}


def main(argv=None, connect=None):
    p = guard.arguments(argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter))
    p.add_argument("--stop", type=float, help="stop price, sent with the order")
    p.add_argument("--extended", action="store_true", help="also trade outside 9:30-16:00 New York time")
    args = p.parse_args(argv)
    return guard.run(args, connect or (lambda a: guard.Recording(a.replay) if a.replay else Alpaca(a)), prepare)


if __name__ == "__main__":
    sys.exit(main())
