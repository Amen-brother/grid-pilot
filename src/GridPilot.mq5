//+------------------------------------------------------------------+
//| GridPilot.mq5 - multi-symbol grid manager                         |
//| Attach to ANY one chart. Every master order on the account        |
//| (manual/phone = magic 0, plus listed magics) gets a grid of       |
//| limit (averaging) or stop (add-to-winner) orders, managed until   |
//| the grid closes. Account-wide lot cap and drawdown stop.          |
//| Requires a hedging account.                                       |
//+------------------------------------------------------------------+
#property copyright "GridPilot"
#property version   "1.00"
#property description "Multi-symbol grid manager: grids every master order on the account, with an on-chart panel."

#include "GPTypes.mqh"

input group "=== Masters ==="
input string            InpManagedMagics  = "0";          // Master magic numbers (0 = manual/phone), comma list
input string            InpSymbolsOnly    = "";           // Only these symbols (blank = all; XAUUSD matches XAUUSDm)
input string            InpSymbolsExclude = "";           // Never these symbols
input bool              InpAdoptExisting  = true;         // Grid positions already open when the EA starts
input ENUM_GP_GRID_TYPE InpGridType       = GRID_LIMIT;   // Default grid type (switchable per grid on the panel)

input group "=== Grid steps ==="
input ENUM_GP_STEP_MODE InpStepMode       = STEP_ATR;     // Step mode
input double            InpStep           = 1.0;          // Step: points (Fixed) or ATR multiple (ATR)
input double            InpStepMult       = 1.0;          // Step multiplier (each step = previous x this)
input double            InpMinStepPts     = 0;            // Minimum step in points (ATR mode)
input ENUM_TIMEFRAMES   InpAtrTf          = PERIOD_H1;    // ATR timeframe
input int               InpAtrPeriod      = 14;           // ATR period
input int               InpLevels         = 5;            // Max grid levels per master

input group "=== Grid lots ==="
input double            InpLotStart       = 0;            // First level lot (0 = master's lot)
input ENUM_GP_LOT_CALC  InpLotCalc        = LOTS_GEOMETRIC; // Lot increase type
input double            InpLotStep        = 1.5;          // Lot step (x for geometric, + for arithmetic)
input int               InpLotCalcFrom    = 2;            // First level whose lot is increased
input double            InpMaxLot         = 1.0;          // Max lot per level (0 = no cap)

input group "=== Exits ==="
input ENUM_GP_DIST_UNIT InpDistUnit       = DIST_ATR;     // Unit for TP / SL / breakeven / trailing
input ENUM_GP_TP_LIMIT  InpTpLimit        = TPL_AGGRESSIVE; // Limit grid take profit
input ENUM_GP_TP_STOP   InpTpStop         = TPS_AUTO;     // Stop grid take profit
input double            InpTp             = 1.0;          // Take profit (0 = off)
input double            InpSl             = 0;            // Stop loss beyond the last level (0 = off)
input double            InpBeDist         = 0;            // Breakeven: move SL once this far past BE (0 = off)
input double            InpBeProfit       = 0.1;          // Breakeven: SL this far past BE
input double            InpTrailStart     = 0;            // Trailing: start this far past BE
input double            InpTrailStop      = 0;            // Trailing: distance (0 = off)
input double            InpTrailStep      = 0.1;          // Trailing: min SL improvement per modify
input double            InpGridProfitMoney = 0;           // Close a grid at this floating profit, account ccy (0 = off)
input double            InpGridLossMoney  = 0;            // Close a grid at this floating loss, account ccy (0 = off)

input group "=== Account safety ==="
input double            InpMaxTotalLots   = 2.0;          // Max lots across all grids incl. masters (0 = off)
input int               InpMaxGrids       = 10;           // Max active grids
input double            InpMaxDDPct       = 20;           // Close all + pause at this equity drawdown % (0 = off)
input double            InpAccProfitMoney = 0;            // Close all grids at this total floating profit (0 = off)
input double            InpAccLossMoney   = 0;            // Close all grids at this total floating loss (0 = off)

input group "=== Panel ==="
input bool              InpShowPanel      = true;         // Show the panel
input int               InpPanelX         = 10;           // Panel X
input int               InpPanelY         = 30;           // Panel Y
input bool              InpConfirm        = true;         // Confirm close buttons
input bool              InpBELines        = true;         // Breakeven lines on symbol charts
input color             InpBEColor        = clrDodgerBlue; // Breakeven line colour
input string            InpSymbolFile     = "GridPilot_symbols.csv"; // Per-symbol overrides (MQL5\Files)

input group "=== Execution ==="
input long              InpMagic          = 880088;       // Magic for grid orders
input int               InpSlippage       = 30;           // Slippage (points)
input int               InpTimerMs        = 250;          // Scan interval (ms)

input group "=== Strategy Tester ==="
input bool              InpTestSimMasters = false;        // Tester: open simulated manual masters
input int               InpTestEverySec   = 3600;         // Tester: seconds between masters
input double            InpTestLot        = 0.01;         // Tester: master lot

#include "GPSettings.mqh"
#include "GPGrid.mqh"
#include "GPManager.mqh"
#include "GPState.mqh"
#include "GPPanel.mqh"
#include "GPTesterSim.mqh"

int OnInit()
  {
   if(AccountInfoInteger(ACCOUNT_MARGIN_MODE) != ACCOUNT_MARGIN_MODE_RETAIL_HEDGING)
     {
      Alert(GP_LOG, "needs a hedging account (grid levels are separate positions)");
      return INIT_PARAMETERS_INCORRECT;
     }
   string err = ValidateInputs();
   if(err != "")
     {
      Alert(GP_LOG, err);
      return INIT_PARAMETERS_INCORRECT;
     }
   g_trade.SetExpertMagicNumber(InpMagic);
   g_trade.SetDeviationInPoints(InpSlippage);
   g_trade.LogLevel(LOG_LEVEL_NO); // GridPilot prints its own failures
   LoadFilters();
   LoadOverrides();
   g_startTime = TimeCurrent();
   LoadState();
   if(InpShowPanel)
      PanelCreate();
   EventSetMillisecondTimer(MathMax(50, InpTimerMs));
   RunCycle();
   return INIT_SUCCEEDED;
  }

void OnDeinit(const int reason)
  {
   EventKillTimer();
   SaveState(true);
   PanelDestroy();
   RemoveBELines();
   ReleaseAtr();
  }

void RunCycle()
  {
   static bool busy = false;
   if(busy)
      return;
   busy = true;
   static datetime lastAdopt = 0;
   TesterSimMasters();
   if(TimeCurrent() - lastAdopt >= 10)
     {
      lastAdopt = TimeCurrent();
      AdoptOrphans();
     }
   DetectMasters();
   ProcessGrids();
   CheckAccountSafety();
   SaveState(false);
   PanelUpdate();
   UpdateBELines();
   busy = false;
  }

void OnTick()  { RunCycle(); }
void OnTimer() { RunCycle(); }

void OnChartEvent(const int id, const long &lparam, const double &dparam, const string &sparam)
  {
   if(id == CHARTEVENT_OBJECT_CLICK)
      PanelOnClick(sparam);
  }
