//+------------------------------------------------------------------+
//| GPGrid.mqh - life of one grid: levels, fills, TP/SL, closing      |
//+------------------------------------------------------------------+
#ifndef GP_GRID_MQH
#define GP_GRID_MQH

#include "GPSettings.mqh"
#include "GPMarket.mqh"

bool g_stateDirty = false;  // grid state changed since the last save
bool g_saveNow = false;     // save on this pass, skipping the throttle

enum ENUM_GP_STOPS_RESULT
  {
   STOPS_OK     = 0,
   STOPS_CLOSE  = 1,  // price is already past the target SL/TP: close the grid now
   STOPS_FAILED = 2   // a modify was rejected: back off before trying again
  };

void GridInit(GPGrid &g, const ulong master, const string sym, const int dir,
              const double lot, const double openPrice, const double atr)
  {
   g.master      = master;
   g.symbol      = sym;
   g.dir         = dir;
   g.type        = InpGridType;
   g.paused      = false;
   g.closing     = false;
   g.slLocked    = false;
   g.masterAlive = true;
   g.capped      = false;
   g.lastSL      = 0;
   g.atr         = atr;
   g.masterLot   = lot;
   g.masterOpen  = openPrice;
   g.be          = openPrice;
   g.profit      = 0;
   g.lots        = lot;
   g.created     = TimeCurrent();
   g.retryAt     = 0;
   g.stopsRetryAt = 0;
   g.count       = 0;
   g.s           = ResolveSettings(sym);
  }

double GridDist(const GPGrid &g, const double value)
  {
   return g.s.distUnit == DIST_POINTS ? value * Pt(g.symbol) : value * g.atr;
  }

int GridPendingIndex(const GPGrid &g)
  {
   for(int i = g.count - 1; i >= 0; i--)
      if(g.lv[i].state == LVL_PENDING)
         return i;
   return -1;
  }

int GridOpenLevels(const GPGrid &g)
  {
   int n = 0;
   for(int i = 0; i < g.count; i++)
      if(g.lv[i].state == LVL_OPEN)
         n++;
   return n;
  }

// Lots this grid holds or has pending, including the master.
double GridExposure(const GPGrid &g)
  {
   double v = g.masterAlive ? g.masterLot : 0;
   for(int i = 0; i < g.count; i++)
      if(g.lv[i].state == LVL_OPEN || g.lv[i].state == LVL_PENDING)
         v += g.lv[i].lot;
   return v;
  }

// Pending order that vanished: filled, filled-and-closed, or cancelled outside the EA.
void RefreshPendingLevel(GPGrid &g, const int i)
  {
   ulong id = g.lv[i].ticket;
   if(OrderSelect(id))
     {
      g.lv[i].missingSince = 0;
      return;
     }
   ulong pos = FindPositionById(id);
   if(pos != 0 && PositionSelectByTicket(pos))
     {
      g.lv[i].state = LVL_OPEN;
      g.lv[i].ticket = pos;
      g.lv[i].openPrice = PositionGetDouble(POSITION_PRICE_OPEN);
      g.lv[i].lot = PositionGetDouble(POSITION_VOLUME);
      PrintFormat("%s%s grid #%I64u level %d filled at %s", GP_LOG, g.symbol, g.master, i + 1,
                  DoubleToString(g.lv[i].openPrice, (int)SymbolInfoInteger(g.symbol, SYMBOL_DIGITS)));
      return;
     }
   if(PositionHadDeals(id))
     {
      g.lv[i].state = LVL_CLOSED;
      return;
     }
   // Give the terminal a moment to show a fresh fill before deciding the order was cancelled.
   if(g.lv[i].missingSince == 0)
     {
      g.lv[i].missingSince = TimeCurrent();
      return;
     }
   if(TimeCurrent() - g.lv[i].missingSince < GP_MISSING_SEC)
      return;
   PrintFormat("%s%s grid #%I64u level %d order was removed outside the EA; it will be placed again", GP_LOG, g.symbol, g.master, i + 1);
   if(i == g.count - 1)
      g.count--;
   else
      g.lv[i].state = LVL_CLOSED;
  }

void GridRefresh(GPGrid &g)
  {
   g.masterAlive = PositionSelectByTicket(g.master);
   if(g.masterAlive)
      g.masterLot = PositionGetDouble(POSITION_VOLUME);
   for(int i = g.count - 1; i >= 0; i--)
     {
      if(g.lv[i].state == LVL_PENDING)
         RefreshPendingLevel(g, i);
      else
         if(g.lv[i].state == LVL_OPEN)
           {
            if(PositionSelectByTicket(g.lv[i].ticket))
               g.lv[i].lot = PositionGetDouble(POSITION_VOLUME);
            else
               g.lv[i].state = LVL_CLOSED;
           }
     }
  }

double NextLevelPrice(const GPGrid &g)
  {
   int k = g.count + 1;
   double ref = g.count == 0 ? g.masterOpen : g.lv[g.count - 1].price;
   double atrNow = AtrValue(g.symbol, InpAtrTf, InpAtrPeriod);
   double step = GPStepDistance(g.s, k, Pt(g.symbol), atrNow > 0 ? atrNow : g.atr);
   return NormPrice(g.symbol, ref + GPLevelSide(g.type, g.dir) * step);
  }

ENUM_ORDER_TYPE PendingType(const GPGrid &g)
  {
   if(g.type == GRID_LIMIT)
      return g.dir > 0 ? ORDER_TYPE_BUY_LIMIT : ORDER_TYPE_SELL_LIMIT;
   return g.dir > 0 ? ORDER_TYPE_BUY_STOP : ORDER_TYPE_SELL_STOP;
  }

// Own TP for a level when the limit grid TP mode is Off; 0 otherwise.
double LevelOwnTP(const GPGrid &g, const double price)
  {
   if(g.type != GRID_LIMIT || g.s.tpLimit != TPL_OFF || g.s.tp <= 0)
      return 0;
   return NormPrice(g.symbol, price + g.dir * GridDist(g, g.s.tp));
  }

bool SendPending(const GPGrid &g, const double lot, const double price, const string comment)
  {
   double tp = LevelOwnTP(g, price);
   g_trade.SetTypeFillingBySymbol(g.symbol);
   if(g_trade.OrderOpen(g.symbol, PendingType(g), lot, 0, price, 0, tp, ORDER_TIME_GTC, 0, comment))
      return true;
   if(g_trade.ResultRetcode() != TRADE_RETCODE_INVALID_FILL)
      return false;
   g_trade.SetTypeFilling(ORDER_FILLING_RETURN);
   return g_trade.OrderOpen(g.symbol, PendingType(g), lot, 0, price, 0, tp, ORDER_TIME_GTC, 0, comment);
  }

bool SendMarket(const GPGrid &g, const double lot, const double price, const string comment)
  {
   double tp = LevelOwnTP(g, price);
   g_trade.SetTypeFillingBySymbol(g.symbol);
   return g.dir > 0 ? g_trade.Buy(lot, g.symbol, 0, 0, tp, comment)
                    : g_trade.Sell(lot, g.symbol, 0, 0, tp, comment);
  }

// Places the next level when there is none pending. headroom = lots still allowed by the
// account cap; reduced by the lot placed. Returns true when a level was added.
bool GridPlaceNext(GPGrid &g, double &headroom)
  {
   if(g.count >= g.s.levels || g.count >= GP_MAX_LEVELS || GridPendingIndex(g) >= 0)
      return false;
   if(TimeCurrent() < g.retryAt)
      return false;
   int k = g.count + 1;
   double lot = NormLot(g.symbol, GPLevelLot(g.s, g.masterLot, k));
   g.capped = lot > headroom + 1e-9;
   if(g.capped)
      return false;
   double price = NextLevelPrice(g);
   double market = EntryPrice(g.symbol, g.dir);
   if(price <= 0 || market <= 0)
      return false;
   string comment = StringFormat("GP|%I64u|%d", g.master, k);
   bool crossed = GPLevelCrossed(GPLevelSide(g.type, g.dir), market, price);
   if(!crossed && MathAbs(market - price) < StopsDist(g.symbol))
      return false; // too close to place yet; it will either move away or cross
   bool ok = crossed ? SendMarket(g, lot, price, comment) : SendPending(g, lot, price, comment);
   if(!ok)
     {
      PrintFormat("%s%s grid #%I64u level %d %s failed: %d %s", GP_LOG, g.symbol, g.master, k,
                  crossed ? "market order" : "pending order", g_trade.ResultRetcode(), g_trade.ResultRetcodeDescription());
      g.retryAt = TimeCurrent() + GP_RETRY_SEC;
      NoteTradeFailure(g.symbol);
      return false;
     }
   int i = g.count;
   g.lv[i].price = price;
   g.lv[i].lot = lot;
   g.lv[i].missingSince = 0;
   if(crossed)
     {
      g.lv[i].state = LVL_OPEN;
      g.lv[i].ticket = LastResultPositionId();
      g.lv[i].openPrice = g_trade.ResultPrice() > 0 ? g_trade.ResultPrice() : market;
      // Rebase on the fill so the next level is a full step away (no burst of market orders
      // when price has run through several planned levels).
      g.lv[i].price = g.lv[i].openPrice;
     }
   else
     {
      g.lv[i].state = LVL_PENDING;
      g.lv[i].ticket = g_trade.ResultOrder();
      g.lv[i].openPrice = 0;
     }
   g.count++;
   headroom -= lot;
   g_stateDirty = true;
   g_saveNow = true; // a new order must reach the state file before anything else happens
   return true;
  }

// Sums over the master (if open) and open levels.
void GridTotals(const GPGrid &g, double &sumLots, double &sumLotPrice, double &costs, double &profit)
  {
   sumLots = 0;
   sumLotPrice = 0;
   costs = 0;
   profit = 0;
   for(int i = -1; i < g.count; i++)
     {
      ulong t = i < 0 ? g.master : g.lv[i].ticket;
      if(i >= 0 && g.lv[i].state != LVL_OPEN)
         continue;
      if(!PositionSelectByTicket(t))
         continue;
      double v = PositionGetDouble(POSITION_VOLUME);
      double swap = PositionGetDouble(POSITION_SWAP);
      sumLots += v;
      sumLotPrice += v * PositionGetDouble(POSITION_PRICE_OPEN);
      costs += swap;
      profit += PositionGetDouble(POSITION_PROFIT) + swap;
     }
  }

// Price of the open position furthest in the profit direction (master included).
double FurthestOpenPrice(const GPGrid &g)
  {
   double best = g.masterAlive ? g.masterOpen : 0;
   for(int i = 0; i < g.count; i++)
      if(g.lv[i].state == LVL_OPEN && (best == 0 || g.dir * (g.lv[i].openPrice - best) > 0))
         best = g.lv[i].openPrice;
   return best;
  }

// Common TP for the grid; -1 = leave TPs alone.
double GridTargetTP(const GPGrid &g, const double sumLots, const double sumLotPrice, const double be)
  {
   if(g.s.tp <= 0)
      return -1;
   double tpD = GridDist(g, g.s.tp);
   if(g.type == GRID_LIMIT)
     {
      if(g.s.tpLimit == TPL_AGGRESSIVE)
         return be + g.dir * tpD;
      if(g.s.tpLimit == TPL_CONSERVATIVE)
         return GPConservativeTP(sumLots, sumLotPrice, g.dir, g.masterLot, tpD);
      return -1;
     }
   if(g.s.tpStop != TPS_AUTO)
      return -1;
   double far = FurthestOpenPrice(g);
   return far > 0 ? far + g.dir * tpD : -1;
  }

// Stop loss placed beyond the last level before breakeven/trailing take over.
double GridBaseSL(const GPGrid &g)
  {
   if(g.s.sl <= 0)
      return 0;
   double slD = GridDist(g, g.s.sl);
   if(g.type == GRID_LIMIT)
     {
      double last = g.count > 0 ? g.lv[g.count - 1].price : g.masterOpen;
      return last - g.dir * slD;
     }
   double far = FurthestOpenPrice(g);
   return far > 0 ? far - g.dir * slD : 0;
  }

// Common SL for the grid; 0 = leave SLs alone. Updates slLocked/lastSL.
double GridTargetSL(GPGrid &g, const double be)
  {
   double px = ExitPrice(g.symbol, g.dir);
   double prot = GPProtectiveSL(g.dir, px, be, GridDist(g, g.s.beDist), GridDist(g, g.s.beProfit),
                                GridDist(g, g.s.trailStart), GridDist(g, g.s.trailStop));
   if(prot > 0 && !g.slLocked)
     {
      g.slLocked = true;
      g_stateDirty = true;
     }
   if(!g.slLocked)
     {
      double base = GridBaseSL(g);
      // Stop grids only ever tighten their SL.
      if(g.type == GRID_STOP)
         base = GPBetterSL(g.dir, g.lastSL, base);
      return base;
     }
   double sl = GPBetterSL(g.dir, g.lastSL, prot);
   if(g.lastSL > 0 && g.dir * (sl - g.lastSL) < GridDist(g, g.s.trailStep))
      sl = g.lastSL; // trailing step not reached
   return sl;
  }

// Applies the target SL/TP to one position. Returns STOPS_CLOSE when price is already past one.
ENUM_GP_STOPS_RESULT ApplyStopsTo(const GPGrid &g, const ulong ticket, const double sl, const double tp)
  {
   if(!PositionSelectByTicket(ticket))
      return STOPS_OK;
   double curSL = PositionGetDouble(POSITION_SL);
   double curTP = PositionGetDouble(POSITION_TP);
   double px = ExitPrice(g.symbol, g.dir);
   double minD = StopsDist(g.symbol);
   double newSL = sl > 0 ? NormPrice(g.symbol, sl) : curSL;
   double newTP = tp >= 0 ? NormPrice(g.symbol, tp) : curTP;
   if(sl > 0 && g.dir * (px - newSL) <= 0)
      return STOPS_CLOSE;
   if(tp > 0 && g.dir * (newTP - px) <= 0)
      return STOPS_CLOSE;
   if(sl > 0 && g.dir * (px - newSL) < minD)
      newSL = curSL;
   if(tp > 0 && g.dir * (newTP - px) < minD)
      newTP = curTP;
   if(SamePrice(g.symbol, newSL, curSL) && SamePrice(g.symbol, newTP, curTP))
      return STOPS_OK;
   if(!g_trade.PositionModify(ticket, newSL, newTP))
     {
      PrintFormat("%s%s modify #%I64u failed: %d %s", GP_LOG, g.symbol, ticket, g_trade.ResultRetcode(), g_trade.ResultRetcodeDescription());
      NoteTradeFailure(g.symbol);
      return STOPS_FAILED;
     }
   return STOPS_OK;
  }

ENUM_GP_STOPS_RESULT GridApplyStops(GPGrid &g, const double sl, const double tp)
  {
   if(TimeCurrent() < g.stopsRetryAt)
      return STOPS_OK;
   for(int i = -1; i < g.count; i++)
     {
      if(i < 0 && !g.masterAlive)
         continue;
      if(i >= 0 && g.lv[i].state != LVL_OPEN)
         continue;
      ENUM_GP_STOPS_RESULT r = ApplyStopsTo(g, i < 0 ? g.master : g.lv[i].ticket, sl, tp);
      if(r == STOPS_CLOSE)
         return STOPS_CLOSE;
      if(r == STOPS_FAILED)
        {
         g.stopsRetryAt = TimeCurrent() + GP_RETRY_SEC;
         return STOPS_OK; // lastSL is not recorded: the new SL was not applied
        }
     }
   if(sl > 0 && !SamePrice(g.symbol, sl, g.lastSL))
     {
      g.lastSL = sl;
      g_stateDirty = true;
     }
   return STOPS_OK;
  }

// True when a pending level's order has filled (now OPEN, or already CLOSED) - checked
// before deleting so a fill racing the delete is never lost.
bool PendingHasFilled(GPGrid &g, const int i)
  {
   if(OrderSelect(g.lv[i].ticket))
      return false;
   ulong id = g.lv[i].ticket;
   ulong pos = FindPositionById(id);
   if(pos != 0 && PositionSelectByTicket(pos))
     {
      g.lv[i].state = LVL_OPEN;
      g.lv[i].ticket = pos;
      g.lv[i].openPrice = PositionGetDouble(POSITION_PRICE_OPEN);
      g.lv[i].lot = PositionGetDouble(POSITION_VOLUME);
      return true;
     }
   if(PositionHadDeals(id))
     {
      g.lv[i].state = LVL_CLOSED;
      return true;
     }
   return false;
  }

// Deletes pending levels so they are re-placed later (pause, type switch, grid end).
// Returns false while something is still open or could not be deleted.
bool GridDropPending(GPGrid &g)
  {
   bool all = true;
   for(int i = g.count - 1; i >= 0; i--)
     {
      if(g.lv[i].state != LVL_PENDING)
         continue;
      if(PendingHasFilled(g, i))
        {
         if(g.lv[i].state == LVL_OPEN)
            all = false;
         continue;
        }
      if(!DeleteOrder(g.lv[i].ticket))
        {
         all = false;
         continue;
        }
      if(i == g.count - 1)
         g.count--;
      else
         g.lv[i].state = LVL_CLOSED;
     }
   return all;
  }

// Closes every position and order of the grid. True once nothing is left.
bool GridCloseAll(GPGrid &g)
  {
   bool done = GridDropPending(g);
   if(g.masterAlive && !ClosePosition(g.master))
      done = false;
   for(int i = 0; i < g.count; i++)
      if(g.lv[i].state == LVL_OPEN)
        {
         if(ClosePosition(g.lv[i].ticket))
            g.lv[i].state = LVL_CLOSED;
         else
            done = false;
        }
   return done;
  }

// Closes the grid's positions that are in profit (master included). Returns how many closed.
int GridCloseProfitable(GPGrid &g)
  {
   int n = 0;
   for(int i = -1; i < g.count; i++)
     {
      ulong t = i < 0 ? g.master : g.lv[i].ticket;
      if(i < 0 && !g.masterAlive)
         continue;
      if(i >= 0 && g.lv[i].state != LVL_OPEN)
         continue;
      if(!PositionSelectByTicket(t))
         continue;
      if(PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP) <= 0)
         continue;
      if(ClosePosition(t))
         n++;
     }
   return n;
  }

// Switches Limit <-> Stop. Only allowed before any level has filled.
bool GridSwitchType(GPGrid &g)
  {
   GridRefresh(g);
   if(GridOpenLevels(g) > 0 || !GridDropPending(g))
      return false;
   g.type = g.type == GRID_LIMIT ? GRID_STOP : GRID_LIMIT;
   g.count = 0;
   g.slLocked = false;
   g.lastSL = 0;
   return true;
  }

#endif
