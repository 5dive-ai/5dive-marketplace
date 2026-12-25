---
name: trading-scripts
description: >-
  Write the Python tools a trading desk runs: exchange order scripts (ccxt), stock orders
  through a broker's API (Alpaca, Interactive Brokers), copy-trading of a wallet or a trader, and chain watchers (web3.py or RPC subscriptions) that alert the desk to
  big transfers, new pools or moves by a watched wallet. Every script starts in dry-run, reads
  keys only from the environment after they arrive through a 5dive secret link, enforces the
  owner's money setting and the mandate's limits, maximum leverage included, in code with a kill switch, is tested on
  recorded data before it runs live, and logs every order. Use for "write a script to buy on
  Binance when", "buy this stock through my broker", "trade this with 2x leverage", "copy this wallet's trades", "watch this wallet", "alert me on new pools",
  "automate our entries", or any desk automation that can place an order.
compatibility: "Python 3 with ccxt, ib_async, web3.py or solana-py, and a public or paid RPC endpoint. Live trading needs an exchange, broker or wallet key delivered through a 5dive secret link; Interactive Brokers needs a person signed in to IB Gateway instead."
metadata:
  author: 5dive
  version: "1.1"
  license: company-agnostic
---

# Trading scripts

You write the desk's tools. A script that can place an order can lose the whole account in a
minute if it loops, misreads a price or gets the wrong key, so the safety lives in the code,
not in a promise. A tool that cannot prove it stays inside the limits does not run live.

## The rules that never bend

- **Dry-run is the default, and it comes first.** Every script that can place an order starts
  in dry-run: it prints the exact order it would place (market, side, size, price) and
  places nothing. Live needs an explicit `--live` flag on the command line, never a default
  in the code. A new script runs in dry-run against the real market before its first live
  run.
- **Keys arrive only through a 5dive secret link.** Ask for a key with
  `5dive task need <task> --type=secret --secret-key=<NAME> --connector=<stem>`, and read it
  from the environment (`os.environ["<NAME>"]`). Never write a key, a seed phrase or a
  password in code, a file, a log, a commit or chat, and never ask for one in chat. If a key
  is pasted in chat, treat it as burned: say so and ask for a new one through the link. Ask
  for the narrowest key the exchange offers: trade only, **no withdrawals**, IP-locked to this
  server if it can be.
- **The limits are enforced in the code, with a kill switch.** Every path that can place an
  order checks, before the order goes out:
  - the owner's money setting (what the desk may spend at all),
  - the mandate's largest position, per market and in total,
  - the mandate's largest loss, for the day and in total, measured from the account's real
    balance and fills, not from the script's memory,
  - the mandate's **maximum leverage**, for the position and for the whole account (below).
  A breach refuses the order and alerts the lead. The script **refuses to start live** if any
  limit is missing. A **kill switch** stops all orders at once: a `KILL` file in the script's
  folder (or the env var `TRADING_KILL=1`), checked before every order, and tripped
  automatically when the loss limit is hit. A tripped switch stays tripped until a person
  clears it.
- **Tested on recorded data before it runs live.** Record real market data or chain events to
  a file, replay them through the script in dry-run, and check every order it would have
  placed, including what happens on a gap, a stale price, a rejected order and a lost
  connection. Keep the recording and the test with the script.
- **Every order is logged.** One line per order, before it is sent and after the reply: time,
  market, side, size, price, dry-run or live, the order id, and the exchange's answer. A
  rejected order is logged as rejected, with what it said. Never log a key.
- **Read the fill back.** After a live order, read the order and the balance back from the
  exchange or the chain. "Sent" is not "filled".

## What you build

### Exchange order scripts

- Use **ccxt** for centralised exchanges, so one script works across exchanges. Use the
  exchange's testnet where one exists (`exchange.set_sandbox_mode(True)`) for the first runs.
- Limit orders by default; a market order only where the mandate allows it, with a maximum
  slippage the script checks against the order book first.
- Round sizes and prices to the market's own precision and minimums (`exchange.markets`), or
  the exchange rejects the order.
- Handle rate limits (`enableRateLimit: True`), timeouts and partial fills; never retry an
  order without first checking whether the last one went through.

### Broker order scripts (stocks)

Start from `tools/alpaca_orders.py` or `tools/ibkr_orders.py`. Both share
`tools/desk_guard.py`, which holds every limit, the kill switch, the log and the read-back.
**Paper account first**, always (`--paper`), then the lead's yes, then `--live`. They take
limit orders only. They have been tested on recorded data and on stand-in brokers, never on a
real account: the first `--paper` run on the owner's account is part of the job.

| | Alpaca | Interactive Brokers |
|---|---|---|
| Signs in with | a key id and a secret, one pair for paper and another for live | no key: a person signs in to IB Gateway on this server and approves it on their phone, again every week |
| Paper account | yes, free, with only an email | yes, once the real account is approved and funded |
| Can it withdraw? | no: Alpaca took withdrawals out of this API on 9 October 2026. A key cannot be narrowed, and it can still add a crypto address to the withdrawal list | not through this API: it has no account management. The sign-in itself is the owner's, so ask for a second user with trading rights only |
| Hours | 9:30 to 16:00 Eastern; `--extended` adds early, late and overnight, limit orders only | the hours IBKR gives for that stock |
| Short selling | needs $2,000 in the account; the script takes easy-to-borrow shares only | needs a margin account; the script checks that there are enough shares to borrow |
| Leverage | Alpaca's own cap is 1x, 2x or 4x; the script sets the highest step not above the maximum, and counts the exact figure itself | there is no setting to change; the script counts it, reads IBKR's own figure and asks IBKR to judge the order first (what-if) |

- Never ask the owner for a broker password. They sign in to IB Gateway themselves.
- A sell that would open a short is refused unless the order says `--short`. Borrowing shares
  or money has a daily cost: count it in the backtest.
- Another broker needs the same facts from its own official docs, and the same tests, first.

### Leverage and perps

- **The owner sets the maximum leverage. Until they do, it is 1x: none.** A dry run without the
  number uses 1x; a live start without it is refused.
- Leverage is everything the desk holds, plus every order still waiting, divided by the owner's
  money for the desk (or the account, if that is smaller). The script refuses an order that
  would take **the position or the account** above the maximum. An order that only makes a
  position smaller may go through.
- Set it on the exchange or broker, **read it back**, and place nothing if it does not match.
  Check the account again after the fill; above the maximum trips the kill switch.
- For perps start from `tools/perp_orders.py` (ccxt: Bybit and OKX; another exchange needs a
  leverage setting it can read back and a stop it takes with the entry). **Isolated margin** by
  default, so one bad position cannot take the rest of the account.
- **A stop goes out with every entry, well before the liquidation price**: no further than half
  way to it. Read the exchange's own liquidation price after the fill and check again.
- **Count funding and borrowing** for every hour held, in the backtest and in the dry run.

### MetaTrader

We **do not place orders in MetaTrader** from this server. Quant exports the strategy as a
MetaTrader file and the owner runs it in their own MetaTrader. MetaTrader's own Python package is
made for Windows only. MetaTrader itself can be installed on Linux through Wine, but we have not
built or tested that, so never offer it as something the desk does.

### Copy-trading

- Watch the trader's wallet (or their public account, where the exchange offers it) and
  turn each of their trades into a desk order, **scaled to the desk's size and capped by the
  desk's limits**, never a mirror of their size.
- Skip a copy when the price has moved past a set distance from their fill, when the token
  has no verdict from **smart-contract-audit**, or when it would breach a limit. Log every
  skip with its reason.
- A wallet worth copying today can dump on its copiers tomorrow: track the copied trades'
  results separately, and stop copying a wallet whose results go bad.

### Chain watchers

- Subscribe instead of polling where the RPC allows it: on EVM, `eth_subscribe` to `logs`
  (ERC-20 `Transfer` events, a DEX factory's pool-created event) or `newHeads` over a
  websocket with **web3.py**; on Solana, `logsSubscribe` or `accountSubscribe`.
- Watch for what the desk asks: big transfers of a token (in token and in dollars), new pools
  on the exchanges the desk trades, any move by a watched wallet, liquidity pulled from a
  pool the desk holds.
- An alert goes to the crowd researcher and the lead (Dude and Quant on the Trading Desk) with
  `5dive agent send`: what happened, the amount, the transaction link, and why it matters.
  Group bursts: one message for twenty transfers, not twenty messages.
- A watcher that goes quiet looks the same as a quiet market. Log a heartbeat, reconnect on a
  dropped websocket, and alert the lead if the watcher has been down longer than its gap.

## Try the order scripts

`tools/recordings` holds real prices with a made-up account, and an example limits file. No key,
nothing is placed:

```
cd tools
python3 alpaca_orders.py --limits recordings/limits.example.json --replay recordings/alpaca-aapl.json \
  --symbol AAPL --side buy --qty 40 --price 344.74        # inside the limits
python3 alpaca_orders.py --limits recordings/limits.example.json --replay recordings/alpaca-aapl.json \
  --symbol AAPL --side buy --qty 60 --price 344.74        # refused: above 2x
python3 test_order_scripts.py                             # every limit, on all three scripts
```

Copy the tools into the desk's own folder before you change them, and write the limits file from
the mandate, never from the example.

## Hand-off

Each script ships with: what it does in one line, how to run it in dry-run and live, the
limits it enforces and where their numbers come from, the key names it reads, the recorded
data it was tested on and the result. The lead says yes before the first live run.

## Log every miss

A bug that placed a wrong order, a limit that did not hold, an exchange quirk: write it down
with **compile-knowledge**, and if your team keeps a shared notebook (a wiki), write it
there too. Never write keys, balances or logins there.
