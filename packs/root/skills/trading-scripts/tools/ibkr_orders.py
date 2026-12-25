#!/usr/bin/env python3
"""Stocks through Interactive Brokers (IB Gateway and the TWS API). Dry run by default.

  ibkr_orders.py --limits limits.json --symbol MSFT --side buy --qty 10 --price 400 --replay recordings/ibkr-msft.json
There is no key: a person signs in to IB Gateway on this server. Needs `pip install ib_async`.
IBKR_ACCOUNT (paper) or IBKR_LIVE_ACCOUNT names the one account the script may use.
"""
import argparse
import os
import sys
import uuid
from datetime import datetime
from zoneinfo import ZoneInfo

import desk_guard as guard

PORTS = {"paper": 4002, "live": 4001}      # IB Gateway's defaults
# IBKR uses old zone names that a plain Linux server may not have.
ZONES = {"US/Eastern": "America/New_York", "EST5EDT": "America/New_York", "US/Central": "America/Chicago"}


def is_open(hours, zone, now):
    """IBKR's liquidHours: '20261224:0930-20261224:1300;20261225:CLOSED'"""
    zone = ZoneInfo(ZONES.get(zone, zone))
    for part in hours.split(";"):
        if "-" not in part:
            continue
        start, end = (datetime.strptime(x, "%Y%m%d:%H%M").replace(tzinfo=zone).timestamp()
                      for x in part.split("-"))
        if start <= now < end:
            return True
    return False


class IBKR:
    def __init__(self, args, ib=None):
        import ib_async
        self.lib = ib_async
        self.account = os.environ["IBKR_LIVE_ACCOUNT" if args.live else "IBKR_ACCOUNT"]
        self.ib = ib or ib_async.IB()
        self.ib.connect("127.0.0.1", PORTS["live" if args.live else "paper"], clientId=94,
                        readonly=not (args.live or args.paper), account=self.account, timeout=15)
        if self.account not in self.ib.managedAccounts():
            raise guard.Refused("IB Gateway is signed in to another account")

    def money(self):
        return {v.tag: v for v in self.ib.accountSummary(self.account)}

    def positions(self, currency):
        out = []
        for p in self.ib.portfolio(self.account):
            if p.contract.currency != currency:
                raise guard.Refused(f"a position in {p.contract.currency} on a {currency} account cannot be counted")
            stock = p.contract.secType == "STK"
            out.append({"symbol": p.contract.symbol if stock else p.contract.localSymbol, "qty": float(p.position),
                        "price": float(p.marketPrice) * (1 if stock else float(p.contract.multiplier or 1))})
        return out

    def snapshot(self, order):
        ib = self.ib
        money = self.money()
        currency = money["NetLiquidation"].currency
        self.contract = self.lib.Stock(order["symbol"], "SMART", currency)
        details = ib.reqContractDetails(self.contract)
        if len(details) != 1:
            raise guard.Refused(f"{order['symbol']} matches {len(details)} stocks at IBKR; name one")
        self.contract = details[0].contract
        ticker = ib.reqMktData(self.contract, "236")            # 236: shares there are to borrow
        ib.sleep(3)
        if ticker.marketDataType not in (1, None) or not ticker.time:
            raise guard.Refused("no live price from IBKR (delayed data does not count)")
        now = ib.reqCurrentTime().timestamp()
        orders = []
        for t in ib.reqAllOpenOrders():
            if t.order.account != self.account or not t.isActive():
                continue
            price = next((x for x in (t.order.lmtPrice, t.order.auxPrice) if x and 0 < x < 1e9), None)
            if t.contract.secType != "STK" or t.contract.currency != currency or not price:
                raise guard.Refused("an open order there cannot be counted; cancel it first")
            orders.append({"symbol": t.contract.symbol, "side": t.order.action.lower(),
                           "qty": float(t.remaining()), "price": float(price)})
        return {"now": now, "price": float(ticker.last), "price_time": ticker.time.timestamp(),
                "market_open": is_open(details[0].liquidHours, details[0].timeZoneId, now),
                "equity": float(money["NetLiquidation"].value),
                "day_start_equity": float(money["PreviousDayEquityWithLoanValue"].value),
                "positions": self.positions(currency), "open_orders": orders,
                "shortable": (ticker.shortableShares or 0) >= order["qty"]}

    def set_leverage(self, order, limits, seen):
        """IBKR has no leverage setting to change, so read its own figure and ask it to judge the order first."""
        if seen["closing"]:
            return
        money = self.money()
        there = float(money["GrossPositionValue"].value) / float(money["NetLiquidation"].value)
        if there > limits["max_leverage"]:
            raise guard.Refused(f"IBKR has the account at {there:.2f}x already")
        state = self.ib.whatIfOrder(self.contract, self.orders(order)[0])
        if float(state.initMarginAfter) > float(state.equityWithLoanAfter):
            raise guard.Refused("IBKR says the account has too little margin for this order")

    def orders(self, order):
        action = order["side"].upper()
        entry = self.lib.LimitOrder(action, order["qty"], order["price"], tif="DAY", account=self.account,
                                    orderRef=f"desk-{uuid.uuid4()}")
        if not order["stop"] or order.get("closing"):
            return [entry]
        stop = self.lib.StopOrder("SELL" if action == "BUY" else "BUY", order["qty"], order["stop"], tif="GTC",
                                  account=self.account, orderRef=entry.orderRef + "-stop")
        return [entry, stop]

    def place(self, order):
        entry, *stop = self.orders(order)
        if stop:                                  # both go out together, or neither does
            entry.orderId = self.ib.client.getReqId()
            entry.transmit, stop[0].parentId = False, entry.orderId
        self.trade = self.ib.placeOrder(self.contract, entry)
        if stop:
            self.ib.placeOrder(self.contract, stop[0])
        return {"id": self.trade.order.orderId, "ref": entry.orderRef}

    def read_back(self, order, reply, limits):
        for _ in range(10):
            if self.trade.isDone():
                break
            self.ib.sleep(1)
        money = self.money()["NetLiquidation"]
        status = self.trade.orderStatus
        return {"status": status.status, "filled": float(status.filled), "price": float(status.avgFillPrice),
                "account_leverage": guard.account_leverage(self.positions(money.currency), float(money.value), limits)}


def prepare(broker, order, snap, limits):
    if order["qty"] != int(order["qty"]):
        raise guard.Refused("the TWS API takes whole shares only")
    if order["stop"] and (order["stop"] >= order["price"]) == (order["side"] == "buy"):
        raise guard.Refused("the stop is on the wrong side of the price")
    return {}


def main(argv=None, connect=None):
    p = guard.arguments(argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter))
    p.add_argument("--stop", type=float, help="stop price, sent with the order")
    args = p.parse_args(argv)
    return guard.run(args, connect or (lambda a: guard.Recording(a.replay) if a.replay else IBKR(a)), prepare)


if __name__ == "__main__":
    sys.exit(main())
