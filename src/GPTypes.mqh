//+------------------------------------------------------------------+
//| GPTypes.mqh - enums, constants and data structures for GridPilot  |
//+------------------------------------------------------------------+
#ifndef GP_TYPES_MQH
#define GP_TYPES_MQH

#define GP_MAX_GRIDS        50
#define GP_MAX_LEVELS       100
#define GP_LOG              "GridPilot: "
#define GP_MISSING_SEC      3      // an order must be missing this long before it counts as cancelled
#define GP_RETRY_SEC        10     // wait after a failed order before trying again

enum ENUM_GP_GRID_TYPE
  {
   GRID_LIMIT = 0,   // Limit (average against the master)
   GRID_STOP  = 1    // Stop (add in the profit direction)
  };

enum ENUM_GP_STEP_MODE
  {
   STEP_FIXED = 0,   // Fixed (points)
   STEP_ATR   = 1    // ATR multiple
  };

enum ENUM_GP_DIST_UNIT
  {
   DIST_POINTS = 0,  // Points
   DIST_ATR    = 1   // ATR multiples (ATR at grid start)
  };

enum ENUM_GP_LOT_CALC
  {
   LOTS_GEOMETRIC  = 0,  // Geometric (previous x step)
   LOTS_ARITHMETIC = 1   // Arithmetic (previous + step)
  };

enum ENUM_GP_TP_LIMIT
  {
   TPL_OFF          = 0, // Off (each level gets its own TP, master untouched)
   TPL_AGGRESSIVE   = 1, // Aggressive (TP distance from grid breakeven)
   TPL_CONSERVATIVE = 2  // Conservative (grid earns what the master alone would)
  };

enum ENUM_GP_TP_STOP
  {
   TPS_OFF  = 0,     // Off
   TPS_AUTO = 1      // Auto (TP distance beyond the furthest open level)
  };

enum ENUM_GP_LEVEL_STATE
  {
   LVL_EMPTY   = 0,
   LVL_PENDING = 1,
   LVL_OPEN    = 2,
   LVL_CLOSED  = 3
  };

// Per-symbol grid settings (global inputs, optionally overridden from the symbol CSV).
struct GPSettings
  {
   ENUM_GP_STEP_MODE stepMode;
   double            step;        // points (Fixed) or ATR multiple (ATR)
   double            stepMult;    // each further step = previous x stepMult
   double            minStep;     // floor in points (ATR mode)
   int               levels;      // max grid levels besides the master
   double            lotStart;    // first level lot, 0 = master's lot
   ENUM_GP_LOT_CALC  lotCalc;
   double            lotStep;
   int               lotCalcFrom; // first level whose lot is increased
   double            maxLot;      // 0 = no cap
   ENUM_GP_DIST_UNIT distUnit;
   ENUM_GP_TP_LIMIT  tpLimit;
   ENUM_GP_TP_STOP   tpStop;
   double            tp;          // 0 = off
   double            sl;          // 0 = off
   double            beDist;      // 0 = off
   double            beProfit;
   double            trailStart;
   double            trailStop;   // 0 = off
   double            trailStep;
  };

struct GPLevel
  {
   double              price;      // planned level price
   double              lot;
   ulong               ticket;     // pending order ticket, then position ticket
   ENUM_GP_LEVEL_STATE state;
   double              openPrice;
   datetime            missingSince;
  };

struct GPGrid
  {
   ulong             master;       // master position ticket
   string            symbol;
   int               dir;          // +1 buy, -1 sell
   ENUM_GP_GRID_TYPE type;
   bool              paused;
   bool              closing;      // close everything, retry until done
   bool              slLocked;     // breakeven/trailing has taken over the SL
   bool              masterAlive;
   bool              capped;       // next level blocked by the account lot cap
   double            lastSL;
   double            atr;          // ATR when the grid started (distance unit)
   double            masterLot;
   double            masterOpen;
   double            be;           // last computed breakeven (panel, chart lines)
   double            profit;       // last computed floating P/L
   double            lots;         // open lots incl. master
   datetime          created;
   datetime          retryAt;      // next level placement allowed after a failure
   datetime          stopsRetryAt; // next SL/TP modify allowed after a failure
   int               count;        // levels created so far
   GPLevel           lv[GP_MAX_LEVELS];
   GPSettings        s;
  };

#endif
