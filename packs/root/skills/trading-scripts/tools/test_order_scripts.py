#!/usr/bin/env python3
"""The order scripts on recorded data and on fake brokers. No network, no key, no money: python3 test_order_scripts.py"""
import contextlib
import io
import json
import os
import sys
import tempfile
import types
import unittest
from pathlib import Path
from unittest import mock

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
sys.dont_write_bytecode = True
import alpaca_orders  # noqa: E402
import desk_guard as guard  # noqa: E402
import ibkr_orders  # noqa: E402
import perp_orders  # noqa: E402

REC = HERE / "recordings"
LIMITS = json.loads((REC / "limits.example.json").read_text())      # 10,000 of the owner's money, 2x at most


def note(**kw):
    return types.SimpleNamespace(**kw)


class Desk(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.TemporaryDirectory()
        self.addCleanup(self.dir.cleanup)
        self.state = Path(self.dir.name) / "state"
        self.alerts = []
        for p in (mock.patch.object(guard, "alert", lambda agent, text: self.alerts.append(text)),
                  mock.patch("time.sleep")):
            p.start()
            self.addCleanup(p.stop)

    def limits(self, **change):
        f = Path(self.dir.name) / "limits.json"
        f.write_text(json.dumps({k: v for k, v in {**LIMITS, **change}.items() if v is not None}))
        return str(f)

    def go(self, script, recording, dollars, *more, limits=None, connect=None, side="buy", replay=True):
        rec = json.loads((REC / recording).read_text())
        qty = dollars / rec["price"]
        qty = round(qty, 3) if script is perp_orders else int(qty)
        argv = ["--limits", limits or self.limits(), "--symbol", rec["symbol"], "--side", side, "--qty", str(qty),
                "--price", str(rec["price"]), "--state", str(self.state), *map(str, more)]
        if replay:
            argv += ["--replay", str(REC / recording)]
        with contextlib.redirect_stdout(io.StringIO()) as out:
            code = script.main(argv, connect)
        return code, out.getvalue()


class Recorded(Desk):
    CASES = ((alpaca_orders, "alpaca-aapl.json", ()), (ibkr_orders, "ibkr-msft.json", ()),
             (perp_orders, "perp-btc.json", ("--leverage", 2, "--stop", 42000)))

    def each(self):
        for script, rec, more in self.CASES:
            with self.subTest(script.__name__):
                yield script, rec, more

    def test_1_inside_the_limit_goes_through_and_nothing_is_placed(self):
        for script, rec, more in self.each():
            code, out = self.go(script, rec, 15000, *more)          # 1.5x of 10,000
            self.assertEqual(code, 0, out)
            self.assertIn("nothing was placed", out)

    def test_2_above_the_maximum_leverage_is_refused(self):
        for script, rec, more in self.each():
            code, out = self.go(script, rec, 21000, *more, limits=self.limits(max_position=99999, max_total_position=99999))
            self.assertEqual(code, 3, out)
            self.assertIn("leverage", out)
            self.assertIn("above the maximum 2x", out)

    def test_3_live_does_not_start_without_the_limit(self):
        def never(_):
            raise AssertionError("reached the broker")
        for script, rec, more in self.each():
            code, out = self.go(script, rec, 1000, *more, "--live", limits=self.limits(max_leverage=None),
                                connect=never, replay=False)
            self.assertEqual(code, 3, out)
            self.assertIn("limits missing: max_leverage", out)

    def test_4_no_number_set_means_no_leverage(self):
        for script, rec, _ in self.each():
            more = ("--stop", 42000) if script is perp_orders else ()
            unset = self.limits(max_leverage=None)
            self.assertEqual(self.go(script, rec, 8000, *more, limits=unset)[0], 0)
            code, out = self.go(script, rec, 11000, *more, limits=unset)
            self.assertEqual(code, 3)
            self.assertIn("above the maximum 1x", out)


class Guard(Desk):
    def snap(self, **change):
        return {"now": 100, "price": 100, "price_time": 95, "market_open": True, "equity": 10000,
                "day_start_equity": 10000, "positions": [], "open_orders": [], "shortable": True, **change}

    def judge(self, qty, side="buy", short=False, limits=None, **change):
        order = {"symbol": "A", "side": side, "qty": qty, "price": 100, "short": short}
        return guard.check(order, self.snap(**change), {**LIMITS, **(limits or {})}, self.state)

    def refused(self, why, *a, **kw):
        with self.assertRaisesRegex(guard.Refused, why):
            self.judge(*a, **kw)

    def test_the_whole_account_counts_not_only_this_order(self):
        other = [{"symbol": "B", "qty": -150, "price": 100}]
        self.assertAlmostEqual(self.judge(50, positions=other)["account_leverage"], 2)
        self.refused("account leverage", 51, positions=other)

    def test_orders_still_waiting_count(self):
        self.refused("position leverage", 60, open_orders=[{"symbol": "A", "side": "buy", "qty": 150, "price": 100}])

    def test_leverage_is_measured_on_the_owners_money_not_the_whole_account(self):
        self.refused("position leverage", 201, equity=50000, day_start_equity=50000)

    def test_getting_out_is_allowed_above_the_limit_but_turning_around_is_not(self):
        big = [{"symbol": "A", "qty": 300, "price": 100}]
        self.assertTrue(self.judge(100, "sell", positions=big)["closing"])
        self.refused("leverage", 700, "sell", short=True, positions=big)
        self.refused("leverage", 200, "sell", short=True, positions=big,
                     open_orders=[{"symbol": "A", "side": "sell", "qty": 200, "price": 100}])

    def test_a_short_is_never_an_accident(self):
        self.refused("open a short", 10, "sell")
        self.refused("borrowed", 10, "sell", short=True, shortable=False)
        self.assertEqual(self.judge(10, "sell", short=True)["position"], 1000)

    def test_a_loss_trips_the_switch_and_it_stays_on(self):
        self.refused("max_day_loss", 1, equity=9700)
        self.refused("kill switch", 1)

    def test_old_price_closed_market_and_broken_numbers(self):
        self.refused("old", 1, now=200)
        self.refused("closed", 1, market_open=False)
        self.refused("finite", 1, equity=float("nan"))
        self.refused("above zero", -5)
        self.refused("no money", 1, equity=0, day_start_equity=0, limits={"max_total_loss": 99999})

    def test_every_limit_must_be_there_even_in_a_dry_run(self):
        with self.assertRaisesRegex(guard.Refused, "max_position"):
            guard.load_limits(self.limits(max_position=None), False)


class PerpRules(Desk):
    def test_the_stop(self):
        for more, why in (((), "needs --stop"), (("--stop", 60000), "wrong side"), (("--stop", 30000), "too close")):
            code, out = self.go(perp_orders, "perp-btc.json", 5000, "--leverage", 2, *more)
            self.assertEqual(code, 3)
            self.assertIn(why, out)

    def test_the_leverage_setting_itself_is_capped(self):
        code, out = self.go(perp_orders, "perp-btc.json", 1000, "--leverage", 3, "--stop", 47000)
        self.assertEqual(code, 3)
        self.assertIn("leverage setting", out)

    def test_funding_is_shown(self):
        self.assertIn("funding_per_day", self.go(perp_orders, "perp-btc.json", 5000, "--stop", 42000)[1])


class FakeAlpaca:
    def __init__(self, sticks=True):
        self.multiplier, self.sticks, self.sent, self.price = "4", sticks, [], json.loads((REC / "alpaca-aapl.json").read_text())["price"]

    def __call__(self, method, url, headers, body=None):
        path = url.split("alpaca.markets")[1]
        if method == "PATCH":
            self.multiplier = body["max_margin_multiplier"] if self.sticks else self.multiplier
        if path == "/v2/account/configurations":
            return {"max_margin_multiplier": self.multiplier}
        if method == "POST":
            self.sent.append(body)
            raise TimeoutError("line dropped")
        if path == "/v2/account":
            return dict(status="ACTIVE", trading_blocked=False, account_blocked=False, shorting_enabled=True,
                        equity="10000", last_equity="10000")
        if path.startswith("/v2/assets"):
            return dict(tradable=True, shortable=True, borrow_status="easy_to_borrow")
        if path == "/v2/clock":
            return dict(timestamp="2026-12-23T11:00:05.123456789-05:00", is_open=True)
        if "trades/latest" in path:
            return {"trade": {"p": self.price, "t": "2026-12-23T16:00:00.123456789Z"}}
        if path == "/v2/positions" or path.startswith("/v2/orders?"):
            return []
        return dict(id="1", status="filled", filled_qty="1", filled_avg_price="1")


class Brokers(Desk):
    """--paper against fakes: what is set, what is read back, what is sent."""

    def test_alpaca(self):
        env = mock.patch.dict(os.environ, {"ALPACA_PAPER_KEY_ID": "k", "ALPACA_PAPER_SECRET": "s3cret"})
        with env:
            fake = FakeAlpaca()
            code, out = self.go(alpaca_orders, "alpaca-aapl.json", 15000, "--paper", replay=False,
                                connect=lambda a: alpaca_orders.Alpaca(a, fake))
            self.assertEqual((code, fake.multiplier, len(fake.sent)), (0, "2", 1), out)   # a dropped line is not sent twice
            self.assertNotIn("s3cret", out + (self.state / "orders.log").read_text())
            fake = FakeAlpaca(sticks=False)
            code, out = self.go(alpaca_orders, "alpaca-aapl.json", 15000, "--paper", replay=False,
                                connect=lambda a: alpaca_orders.Alpaca(a, fake))
            self.assertEqual((code, fake.sent), (3, []))
            self.assertIn("still allows 4x", out)
            self.assertEqual(len(self.alerts), 1)

    def perp(self, back, liquidation=30000.0):
        price, sent = json.loads((REC / "perp-btc.json").read_text())["price"], []
        x = mock.Mock()
        symbol = "BTC/USDT:USDT"
        x.load_markets.return_value = {symbol: dict(swap=True, linear=True, settle="USDT", contractSize=0.01, active=True)}
        x.fetch_positions.side_effect = lambda: [dict(symbol=symbol, contracts=20, side="long", markPrice=price, entryPrice=price,
                                                      liquidationPrice=liquidation, unrealizedPnl=0)] if sent else []
        x.fetch_ticker.return_value = dict(last=price, timestamp=1000)
        x.fetch_funding_rate.return_value = dict(fundingRate=0.0001, interval="8h")
        x.fetch_balance.return_value = {"total": {"USDT": 10000}}
        x.fetch_open_orders.return_value = []
        x.milliseconds.return_value = 2000
        x.fetch_leverage.return_value = dict(marginMode="isolated", longLeverage=back, shortLeverage=back)
        x.amount_to_precision.side_effect = x.price_to_precision.side_effect = lambda s, v: str(v)
        x.create_order.side_effect = lambda *a: sent.append(a) or {"id": "1"}
        code, out = self.go(perp_orders, "perp-btc.json", 10000, "--paper", "--exchange", "okx", "--leverage", 2,
                            "--stop", 45000, replay=False, connect=lambda a: perp_orders.Perp(a, x))
        return code, out, sent, x

    def test_perp(self):
        code, out, sent, x = self.perp(back=2)
        self.assertEqual(code, 0, out)
        x.set_leverage.assert_called_with(2, "BTC/USDT:USDT", {"marginMode": "isolated"})
        qty = json.loads(out.splitlines()[0])["order"]["qty"]
        self.assertAlmostEqual(sent[0][3], qty / 0.01)                        # contracts, not coins
        self.assertEqual(sent[0][5]["stopLoss"], {"triggerPrice": 45000.0})

    def test_perp_exchange_kept_its_old_leverage(self):
        code, out, sent, _ = self.perp(back=10)
        self.assertEqual((code, sent), (3, []))
        self.assertIn("reads back", out)

    def test_perp_liquidation_closer_than_thought_trips_the_switch(self):
        self.assertEqual(self.perp(back=2, liquidation=44000.0)[0], 3)
        self.assertTrue((self.state / "KILL").exists())

    def ibkr(self, margin_after, gross=0, account="DU1"):
        rec = json.loads((REC / "ibkr-msft.json").read_text())
        lib = note(Stock=lambda s, e, c: note(symbol=s, currency=c, secType="STK"),
                   LimitOrder=lambda a, q, p, **k: note(action=a, qty=q, price=p, orderId=0, transmit=True, parentId=0, **k),
                   StopOrder=lambda a, q, p, **k: note(action=a, qty=q, stop=p, orderId=0, transmit=True, parentId=0, **k))
        ib, sent = mock.Mock(), []
        at = mock.Mock(timestamp=lambda: 1766595600.0)                          # 24 Dec 2025, 12:00 in New York
        ib.managedAccounts.return_value = [account]
        ib.accountSummary.return_value = [note(tag=t, value=v, currency="USD") for t, v in (
            ("NetLiquidation", "10000"), ("PreviousDayEquityWithLoanValue", "10000"), ("GrossPositionValue", str(gross)))]
        ib.reqContractDetails.return_value = [note(contract=lib.Stock("MSFT", "", "USD"), timeZoneId="US/Eastern",
                                                   liquidHours="20251224:0930-20251224:1300;20251225:CLOSED")]
        ib.reqMktData.return_value = note(marketDataType=1, time=at, last=rec["price"], shortableShares=1000)
        ib.reqCurrentTime.return_value = at
        ib.reqAllOpenOrders.return_value = ib.portfolio.return_value = []
        ib.whatIfOrder.return_value = note(initMarginAfter=str(margin_after), equityWithLoanAfter="10000")
        ib.client.getReqId.return_value = 7
        ib.placeOrder.side_effect = lambda c, o: sent.append(o) or note(
            order=o, isDone=lambda: True, orderStatus=note(status="Filled", filled=1, avgFillPrice=1))
        with mock.patch.dict(sys.modules, ib_async=lib), mock.patch.dict(os.environ, IBKR_ACCOUNT="DU1"):
            code, out = self.go(ibkr_orders, "ibkr-msft.json", 15000, "--paper", "--stop", 1, replay=False,
                                connect=lambda a: ibkr_orders.IBKR(a, ib))
        return code, out, sent

    def test_ibkr(self):
        code, out, sent = self.ibkr(7500)
        self.assertEqual(code, 0, out)
        self.assertEqual([(o.action, o.transmit, o.parentId) for o in sent], [("BUY", False, 0), ("SELL", True, 7)])

    def test_ibkr_refuses_on_its_own_figures(self):
        self.assertEqual(self.ibkr(10001)[0::2], (3, []))
        self.assertEqual(self.ibkr(7500, gross=25000)[0::2], (3, []))
        self.assertEqual(self.ibkr(7500, account="DU2")[0::2], (3, []))

    def test_ibkr_hours(self):
        hours = "20251224:0930-20251224:1300;20251225:CLOSED"
        self.assertTrue(ibkr_orders.is_open(hours, "US/Eastern", 1766595600))
        self.assertFalse(ibkr_orders.is_open(hours, "US/Eastern", 1766602800))      # 14:00, the short day is over


if __name__ == "__main__":
    unittest.main()
