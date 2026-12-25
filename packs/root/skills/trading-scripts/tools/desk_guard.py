"""The limits every order script shares. One place, so no script can forget one.

Snapshot (what a broker adapter or a recording returns), all money in the account's currency:
  {"now": 0, "price": 0, "price_time": 0, "market_open": true, "equity": 0, "day_start_equity": 0,
   "positions": [{"symbol": "", "qty": 0, "price": 0}],            qty is negative for a short
   "open_orders": [{"symbol": "", "side": "buy", "qty": 0, "price": 0}],
   "shortable": true}                                               only needed to open a short
"""
import json
import math
import os
import subprocess
import time
from pathlib import Path

LIMITS = ("money_cap", "start_equity", "max_position", "max_total_position",
          "max_day_loss", "max_total_loss", "max_leverage")
STALE_SECONDS = 60


class Refused(Exception):
    """The order does not go out."""


def number(value, name):
    try:
        out = float(value)
    except (TypeError, ValueError):
        raise Refused(f"{name} is not a number: {value!r}") from None
    if not math.isfinite(out):
        raise Refused(f"{name} is not a finite number")
    return out


def load_limits(path, live):
    """The mandate's limits. A dry run without max_leverage uses 1x; live refuses to start."""
    raw = json.loads(Path(path).read_text())
    missing = [k for k in LIMITS if raw.get(k) is None]
    if live and missing:
        raise Refused("live start refused, limits missing: " + ", ".join(missing))
    if [k for k in missing if k != "max_leverage"]:
        raise Refused("limits missing: " + ", ".join(missing))
    limits = {k: number(1 if raw.get(k) is None else raw[k], k) for k in LIMITS}   # only max_leverage can be unset here
    if limits["max_leverage"] < 1 or min(limits.values()) <= 0:
        raise Refused("every limit must be above zero, and max_leverage at least 1")
    return limits


def kill_switch(state):
    if os.environ.get("TRADING_KILL") == "1" or (Path(state) / "KILL").exists():
        raise Refused("kill switch is on; a person clears it")


def trip(state, why):
    Path(state).mkdir(parents=True, exist_ok=True)
    with open(Path(state) / "KILL", "a") as f:
        f.write(f"{time.strftime('%Y-%m-%dT%H:%M:%SZ', time.gmtime())} {why}\n")


def check(order, snap, limits, state):
    """Raise Refused, or return the numbers the order was judged on."""
    kill_switch(state)
    qty, last = number(order["qty"], "qty"), number(snap["price"], "price")
    limit_price = number(order["price"], "limit price")
    if min(qty, last, limit_price) <= 0:
        raise Refused("size and price must be above zero")
    if order["side"] not in ("buy", "sell"):
        raise Refused("side must be buy or sell")
    age = number(snap["now"], "now") - number(snap["price_time"], "price time")
    if not -5 <= age <= STALE_SECONDS:
        raise Refused(f"price is {age:.0f}s old")
    if not snap["market_open"]:
        raise Refused("market is closed")

    equity = number(snap["equity"], "equity")
    day_loss = number(snap["day_start_equity"], "day start equity") - equity
    total_loss = limits["start_equity"] - equity
    for loss, name in ((day_loss, "max_day_loss"), (total_loss, "max_total_loss")):
        if loss >= limits[name]:
            trip(state, f"{name} hit: down {loss:.2f}")
            raise Refused(f"{name} hit: down {loss:.2f} of {limits[name]:.2f}; kill switch tripped")
    # Leverage is measured on the owner's money for the desk, never on a bigger account around it.
    capital = min(equity, limits["money_cap"])
    if capital <= 0:
        raise Refused("no money to trade with")

    # Worst case per market: every open order on one side fills, none on the other does.
    price = max(last, limit_price)
    held, bought, sold, marks = {}, {}, {}, {}
    for p in snap["positions"]:
        s = p["symbol"]
        held[s] = held.get(s, 0) + number(p["qty"], "position size")
        marks[s] = max(marks.get(s, 0), number(p["price"], "position price"))
    for o in snap["open_orders"]:
        book = bought if o["side"] == "buy" else sold
        s = o["symbol"]
        book[s] = book.get(s, 0) + number(o["qty"], "open order size")
        marks[s] = max(marks.get(s, 0), number(o["price"], "open order price"))
    symbol = order["symbol"]
    before = held.get(symbol, 0)
    after = before + (qty if order["side"] == "buy" else -qty)
    waiting = (bought if order["side"] == "buy" else sold).get(symbol, 0)
    # Only closing: smaller, same direction, also after the orders already waiting on that side.
    closing = before != 0 and qty + waiting <= abs(before) and (before > 0) == (order["side"] == "sell")
    book = bought if order["side"] == "buy" else sold
    book[symbol] = book.get(symbol, 0) + qty
    marks[symbol] = max(marks.get(symbol, 0), price)

    def worst(s):
        return max(abs(held.get(s, 0) + bought.get(s, 0)), abs(held.get(s, 0) - sold.get(s, 0))) * marks[s]

    position = worst(symbol)
    total = sum(worst(s) for s in marks)
    out = {"position": position, "total": total, "capital": capital,
           "position_leverage": position / capital, "account_leverage": total / capital,
           "closing": closing, "held_after": after}
    if closing:          # getting smaller is allowed even above a size or leverage limit
        return out
    if order["side"] == "sell" and before - sold[symbol] < 0:
        if not order.get("short"):
            raise Refused("this would open a short; pass --short if that is the idea")
        if snap.get("shortable") is not True:
            raise Refused("the broker does not say these shares can be borrowed for a short")
    top, tiny = limits["max_leverage"], 1e-9
    if out["position_leverage"] > top + tiny:
        raise Refused(f"position leverage {out['position_leverage']:.2f}x is above the maximum {top:g}x")
    if out["account_leverage"] > top + tiny:
        raise Refused(f"account leverage {out['account_leverage']:.2f}x is above the maximum {top:g}x")
    if position > limits["max_position"]:
        raise Refused(f"position {position:.2f} is above max_position {limits['max_position']:.2f}")
    if total > limits["max_total_position"]:
        raise Refused(f"total {total:.2f} is above max_total_position {limits['max_total_position']:.2f}")
    return out


def log(state, event, **data):
    """One line per event. Never pass a key in here."""
    line = json.dumps({"time": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()), "event": event, **data})
    Path(state).mkdir(parents=True, exist_ok=True)
    with open(Path(state) / "orders.log", "a") as f:
        f.write(line + "\n")
    print(line)


def alert(agent, text):
    """Tell the lead. An alert that fails is printed, and never lets an order through."""
    try:
        subprocess.run(["5dive", "agent", "send", agent, text], check=True, capture_output=True, timeout=30)
    except (OSError, subprocess.SubprocessError) as e:
        print(f"ALERT NOT SENT to {agent}: {e}")


def arguments(parser):
    parser.add_argument("--limits", required=True, help="the mandate's limits, a JSON file")
    parser.add_argument("--symbol", required=True)
    parser.add_argument("--side", required=True, choices=("buy", "sell"))
    parser.add_argument("--qty", required=True, type=float)
    parser.add_argument("--price", required=True, type=float, help="limit price; there are no market orders")
    parser.add_argument("--short", action="store_true", help="this sell may open a short")
    parser.add_argument("--state", default="state", help="folder for orders.log and KILL")
    parser.add_argument("--alert", default="quant", help="the agent told about a refusal")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--replay", help="recorded data; no network, nothing is placed")
    mode.add_argument("--paper", action="store_true", help="place it on the paper or test account")
    mode.add_argument("--live", action="store_true", help="place it with real money")
    return parser


def run(args, connect, prepare=lambda broker, order, snap, limits: {}):
    """dry run (default) -> prints the order. --paper / --live -> places it and reads it back."""
    order = {"symbol": args.symbol, "side": args.side, "qty": args.qty, "price": args.price,
             "short": args.short, **{k: getattr(args, k) for k in ("stop", "leverage", "extended") if hasattr(args, k)}}
    mode = "live" if args.live else "paper" if args.paper else "dry-run"
    placing, sent = mode != "dry-run", False
    try:
        limits = load_limits(args.limits, args.live)     # before any key is read or any call is made
        kill_switch(args.state)
        broker = connect(args)
        snap = broker.snapshot(order)
        seen = check(order, snap, limits, args.state)
        extra = {} if seen["closing"] else prepare(broker, order, snap, limits)
        if placing:
            broker.set_leverage(order, limits, seen)      # sets it, reads it back, raises on a mismatch
            snap = broker.snapshot(order)                 # the account may have moved: judge it again
            seen = check(order, snap, limits, args.state)
            if not seen["closing"]:
                prepare(broker, order, snap, limits)
        order["closing"] = seen["closing"]
        numbers = {k: round(v, 4) if isinstance(v, float) else v for k, v in seen.items()}
        log(args.state, "order", mode=mode, order=order, judged=numbers, **extra)
        if not placing:
            print("DRY RUN: nothing was placed")
            return 0
        kill_switch(args.state)
        sent = True
        reply = broker.place(order)
        log(args.state, "reply", mode=mode, reply=reply)
        after = broker.read_back(order, reply, limits)
        log(args.state, "read-back", mode=mode, **after)
        if after["account_leverage"] > limits["max_leverage"] * 1.02:   # 2%: the price moves between reads
            trip(args.state, "leverage above the maximum after the fill")
            raise Refused(f"after the fill the account is at {after['account_leverage']:.2f}x; kill switch tripped")
        return 0
    except Refused as e:
        log(args.state, "refused", mode=mode, order=order, why=str(e))
        if placing:
            alert(args.alert, f"Order refused ({mode}) {args.side} {args.qty:g} {args.symbol}: {e}")
        return 3
    except Exception as e:                                # unknown state: say so, never retry
        log(args.state, "error", mode=mode, order=order, why=f"{type(e).__name__}: {e}")
        if placing:
            what = "state UNKNOWN, check it at the broker before any new order" if sent else "not sent, the script failed"
            alert(args.alert, f"Order {what} ({mode}) {args.side} {args.qty:g} {args.symbol}")
        return 4


def account_leverage(positions, equity, limits):
    capital = min(equity, limits["money_cap"])
    return sum(abs(p["qty"]) * p["price"] for p in positions) / capital if capital > 0 else math.inf


class Recording:
    """A recorded snapshot in place of a broker."""

    def __init__(self, path):
        self.data = json.loads(Path(path).read_text())

    def snapshot(self, order):
        if order["symbol"] != self.data["symbol"]:
            raise Refused(f"the recording is for {self.data['symbol']}")
        return self.data
