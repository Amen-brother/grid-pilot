# GridPilot

**Open a trade on any symbol and GridPilot builds and manages a grid around it, all from one MetaTrader 5 chart.**

![MQL5](https://img.shields.io/badge/MQL5-MetaTrader_5-1f6feb) ![Account](https://img.shields.io/badge/account-hedging_only-orange) ![Version](https://img.shields.io/badge/version-1.00-2ea043)

You choose the entry. GridPilot watches the whole account, places the next grid level, moves the stops and shows every grid on one panel. Trades opened from your phone are picked up too.

- **Two grid types:** limit (averages against the move) and stop (adds to winners)
- **Fixed or ATR steps**, so one set of inputs works across symbols
- **Account limits on by default:** total lots, number of grids, equity drawdown
- **State saved to a file**, so grids can be picked up again after a restart
- **Full [user manual (PDF)](docs/GridPilot_Manual.pdf)**

> **Grids are risky.** A limit grid adds to a losing position, so one strong trend can cause a large loss. Use a demo account first and keep the safety limits on.

## Install

1. In MT5, open **File > Open Data Folder**, then `MQL5\Experts`.
2. Make a `GridPilot` folder and copy everything from [`src`](src) into it.
3. Open `GridPilot.mq5` in MetaEditor and press **F7**.
4. Drag the EA onto any one chart and turn on **Algo Trading**.

## How a grid works

A *master* is the trade that starts a grid: one you opened by hand or from your phone, or one from an EA whose magic number you list.

| | Limit grid (default) | Stop grid |
|---|---|---|
| New levels | Against the master | In the profit direction |
| Pending orders | Buy/Sell Limit | Buy/Sell Stop |
| Take profit | Measured from breakeven, or what the master alone would earn | Beyond the furthest open level |
| Stop loss | Beyond the last level | Behind the furthest open level, only tightens |

- Only the **next** level is ever pending. When it fills, the following one is placed.
- Lots can stay flat or grow by multiplying or adding, always up to a maximum lot.
- Breakeven and trailing work on the whole grid, with swaps included.
- For per-symbol settings, copy [`GridPilot_symbols.example.csv`](src/GridPilot_symbols.example.csv) to `MQL5\Files\GridPilot_symbols.csv`.

## Safety limits

| Limit | Default | What happens |
|---|---|---|
| Lots across all grids | 2.0 | The next level isn't placed |
| Active grids | 10 | No new grids start |
| Equity drawdown | 20% | Every grid closes, masters included, and the EA pauses |

## Panel

There's one row per grid with its levels, lots, breakeven and P/L. You can pause a grid, switch its type before any level fills, close only the winners, or close everything. Close buttons ask for confirmation.

## Testing

[`GPTests.mq5`](src/GPTests.mq5) holds unit tests for the grid maths: lots, steps, breakeven and stops. The configs in [`tests`](tests) also run limit and stop grids in the Strategy Tester.

The tester can't open manual trades, so `InpTestSimMasters=true` opens alternating buys and sells instead. All three one-month gold runs lost money (profit factor 0.65 to 0.94). With no real entry signal, they check how grids are handled, not whether a strategy pays.

## Code layout

| File | Role |
|---|---|
| `GridPilot.mq5` | Inputs and event handlers |
| `GPManager.mqh` | Finds masters, runs all grids, applies safety limits |
| `GPGrid.mqh` | One grid's life: levels, fills, stops, closing |
| `GPMath.mqh` | Pure maths, covered by the unit tests |
| `GPMarket.mqh` | Prices, lots, ATR and sessions |
| `GPSettings.mqh` | Defaults, CSV overrides, filters |
| `GPState.mqh` | Save and restore |
| `GPPanel.mqh` | Panel and breakeven lines |
| `GPTypes.mqh` | Types |
| `GPTesterSim.mqh` | Simulated masters, tester only |

## Risk

Trading leveraged products can lose you money quickly. This isn't financial advice.
