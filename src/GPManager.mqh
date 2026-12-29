//+------------------------------------------------------------------+
//| GPManager.mqh - finds masters on every symbol, runs all grids,    |
//| account-wide safety (lot cap, drawdown stop, money targets)       |
//+------------------------------------------------------------------+
#ifndef GP_MANAGER_MQH
#define GP_MANAGER_MQH

#include "GPGrid.mqh"

GPGrid   g_grids[];
bool     g_eaPaused = false;
datetime g_startTime = 0;
string   g_status = "";         // last notable event, shown on the panel
datetime g_capWarnAt = 0;

void SetStatus(const string text)
  {
   g_status = text;
   Print(GP_LOG, text);
  }

int GridCount() { return ArraySize(g_grids); }

int FindGrid(const ulong master)
  {
   for(int i = 0; i < ArraySize(g_grids); i++)
      if(g_grids[i].master == master)
         return i;
   return -1;
  }

void RemoveGrid(const int idx)
  {
   int n = ArraySize(g_grids);
   for(int i = idx; i < n - 1; i++)
      g_grids[i] = g_grids[i + 1];
   ArrayResize(g_grids, n - 1);
   g_stateDirty = true;
  }

double TotalExposure()
  {
   double v = 0;
   for(int i = 0; i < ArraySize(g_grids); i++)
      v += GridExposure(g_grids[i]);
   return v;
  }

double TotalProfit()
  {
   double p = 0;
   for(int i = 0; i < ArraySize(g_grids); i++)
      p += g_grids[i].profit;
   return p;
  }

double DrawdownPct()
  {
   double bal = AccountInfoDouble(ACCOUNT_BALANCE);
   double eq = AccountInfoDouble(ACCOUNT_EQUITY);
   return bal > 0 && eq < bal ? (bal - eq) / bal * 100.0 : 0;
  }

bool NeedsAtr(const GPSettings &s)
  {
   return s.stepMode == STEP_ATR || s.distUnit == DIST_ATR;
  }

// True when a grid should be started for the selected position.
bool IsNewMaster(const ulong ticket)
  {
   if(!IsManagedMagic(PositionGetInteger(POSITION_MAGIC)))
      return false;
   if(!SymbolAllowed(PositionGetString(POSITION_SYMBOL)))
      return false;
   if(FindGrid(ticket) >= 0)
      return false;
   if(!InpAdoptExisting && (datetime)PositionGetInteger(POSITION_TIME) < g_startTime)
      return false;
   return true;
  }

void StartGrid(const ulong ticket)
  {
   string sym = PositionGetString(POSITION_SYMBOL);
   int dir = PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY ? 1 : -1;
   double lot = PositionGetDouble(POSITION_VOLUME);
   double open = PositionGetDouble(POSITION_PRICE_OPEN);
   GPSettings s = ResolveSettings(sym);
   double atr = AtrValue(sym, InpAtrTf, InpAtrPeriod);
   if(atr <= 0 && NeedsAtr(s))
      return; // indicator still loading; try again next pass
   int n = ArraySize(g_grids);
   ArrayResize(g_grids, n + 1);
   GridInit(g_grids[n], ticket, sym, dir, lot, open, atr);
   g_stateDirty = true;
   SetStatus(StringFormat("New %s %s grid on %s (master #%I64u)", dir > 0 ? "BUY" : "SELL",
                          g_grids[n].type == GRID_LIMIT ? "limit" : "stop", sym, ticket));
  }

void DetectMasters()
  {
   if(g_eaPaused)
      return;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong t = PositionGetTicket(i);
      if(t == 0 || !IsNewMaster(t))
         continue;
      if(ArraySize(g_grids) >= InpMaxGrids)
        {
         if(TimeCurrent() - g_capWarnAt > 300)
           {
            g_capWarnAt = TimeCurrent();
            SetStatus(StringFormat("Max grids (%d) reached: new masters are not managed", InpMaxGrids));
           }
         return;
        }
      StartGrid(t);
     }
  }

// Money targets for one grid (0 = off).
bool GridMoneyTargetHit(const GPGrid &g)
  {
   if(InpGridProfitMoney > 0 && g.profit >= InpGridProfitMoney)
      return true;
   return InpGridLossMoney > 0 && g.profit <= -InpGridLossMoney;
  }

// One pass over a grid. Returns true when the grid is finished and can be removed.
bool ProcessGrid(GPGrid &g, double &headroom)
  {
   int before = g.count;
   ENUM_GP_LEVEL_STATE lastState = before > 0 ? g.lv[before - 1].state : LVL_EMPTY;
   GridRefresh(g);
   bool blocked = SymbolBlocked(g.symbol); // market closed etc: no requests, just track state
   if(g.closing)
      return !blocked && GridCloseAll(g);
   if(!g.masterAlive && GridOpenLevels(g) == 0)
      return !blocked && GridDropPending(g);
   if(!g.paused && !g_eaPaused && !blocked)
      GridPlaceNext(g, headroom);
   double sumLots, sumLotPrice, costs, profit;
   GridTotals(g, sumLots, sumLotPrice, costs, profit);
   g.lots = sumLots;
   g.profit = profit;
   g.be = GPBreakeven(sumLots, sumLotPrice, g.dir, costs, MoneyPerPricePerLot(g.symbol));
   if(blocked)
      return false;
   double tp = GridTargetTP(g, sumLots, sumLotPrice, g.be);
   double sl = GridTargetSL(g, g.be);
   if(GridApplyStops(g, sl, tp) == STOPS_CLOSE)
     {
      g.closing = true;
      SetStatus(StringFormat("%s grid #%I64u: price passed its SL/TP, closing", g.symbol, g.master));
     }
   else
      if(GridMoneyTargetHit(g))
        {
         g.closing = true;
         SetStatus(StringFormat("%s grid #%I64u hit its money target (%.2f), closing", g.symbol, g.master, g.profit));
        }
   if(g.count != before || (g.count > 0 && g.lv[g.count - 1].state != lastState) || g.closing)
      g_stateDirty = true;
   return false;
  }

void ProcessGrids()
  {
   double headroom = InpMaxTotalLots > 0 ? InpMaxTotalLots - TotalExposure() : 1e9;
   for(int i = ArraySize(g_grids) - 1; i >= 0; i--)
     {
      if(!ProcessGrid(g_grids[i], headroom))
         continue;
      PrintFormat("%s%s grid #%I64u finished", GP_LOG, g_grids[i].symbol, g_grids[i].master);
      RemoveGrid(i);
     }
  }

void CloseAllGrids(const string reason)
  {
   for(int i = 0; i < ArraySize(g_grids); i++)
      g_grids[i].closing = true;
   g_stateDirty = true;
   SetStatus("Closing all grids: " + reason);
   ProcessGrids();
  }

// Account-wide drawdown stop and money targets.
bool AllGridsClosing()
  {
   for(int i = 0; i < ArraySize(g_grids); i++)
      if(!g_grids[i].closing)
         return false;
   return true;
  }

void CheckAccountSafety()
  {
   if(ArraySize(g_grids) == 0 || AllGridsClosing())
      return;
   double dd = DrawdownPct();
   if(InpMaxDDPct > 0 && dd >= InpMaxDDPct)
     {
      g_eaPaused = true;
      CloseAllGrids(StringFormat("equity drawdown %.1f%% >= %.1f%%; EA paused", dd, InpMaxDDPct));
      if(!MQLInfoInteger(MQL_TESTER))
         Alert(GP_LOG, "drawdown stop hit, all grids closed and the EA paused");
      return;
     }
   double p = TotalProfit();
   if(InpAccProfitMoney > 0 && p >= InpAccProfitMoney)
      CloseAllGrids(StringFormat("account grid profit %.2f reached", p));
   else
      if(InpAccLossMoney > 0 && p <= -InpAccLossMoney)
         CloseAllGrids(StringFormat("account grid loss %.2f reached", p));
  }

//--- re-adopting grid orders the state does not know about ----------------
// Orders/positions with the EA magic carry the comment "GP|<master>|<level>". After a crash,
// a lost state file or a fill racing a delete, they are attached back to their grid here.

bool IsTrackedTicket(const ulong ticket, const ulong id)
  {
   for(int i = 0; i < ArraySize(g_grids); i++)
     {
      if(g_grids[i].master == ticket)
         return true;
      for(int k = 0; k < g_grids[i].count; k++)
        {
         ulong t = g_grids[i].lv[k].ticket;
         if(t == ticket || (id != 0 && t == id))
            return true;
        }
     }
   return false;
  }

bool ParseGridComment(const string comment, ulong &master, int &level)
  {
   string f[];
   if(StringSplit(comment, '|', f) != 3 || f[0] != "GP")
      return false;
   master = (ulong)StringToInteger(f[1]);
   level = (int)StringToInteger(f[2]);
   return master != 0 && level >= 1 && level <= GP_MAX_LEVELS;
  }

// Grid for master (created from the orphan if needed); -1 while ATR is not ready.
int GridForOrphan(const ulong master, const string sym, const int dir, const double lot, const double price)
  {
   int gi = FindGrid(master);
   if(gi >= 0)
      return gi;
   double atr = AtrValue(sym, InpAtrTf, InpAtrPeriod);
   if(atr <= 0 && NeedsAtr(ResolveSettings(sym)))
      return -1;
   bool alive = PositionSelectByTicket(master);
   double mLot = alive ? PositionGetDouble(POSITION_VOLUME) : lot;
   double mOpen = alive ? PositionGetDouble(POSITION_PRICE_OPEN) : price;
   gi = ArraySize(g_grids);
   ArrayResize(g_grids, gi + 1);
   GridInit(g_grids[gi], master, sym, dir, mLot, mOpen, atr);
   g_grids[gi].masterAlive = alive;
   return gi;
  }

void AttachLevel(GPGrid &g, const int level, const ulong ticket, const ENUM_GP_LEVEL_STATE state,
                 const double price, const double lot, const double openPrice)
  {
   int i = level - 1;
   if(i < g.count && (g.lv[i].state == LVL_OPEN || g.lv[i].state == LVL_PENDING))
      i = g.count; // slot taken: append
   if(i >= GP_MAX_LEVELS)
      return;
   for(int k = g.count; k < i; k++)
     {
      g.lv[k].state = LVL_CLOSED;
      g.lv[k].ticket = 0;
      g.lv[k].price = price;
      g.lv[k].lot = 0;
     }
   g.lv[i].state = state;
   g.lv[i].ticket = ticket;
   g.lv[i].price = price;
   g.lv[i].lot = lot;
   g.lv[i].openPrice = openPrice;
   g.lv[i].missingSince = 0;
   g.count = MathMax(g.count, i + 1);
   g_stateDirty = true;
   PrintFormat("%s%s re-attached #%I64u as level %d of grid #%I64u", GP_LOG, g.symbol, ticket, i + 1, g.master);
  }

void AdoptOrphans()
  {
   ulong master;
   int level;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong t = PositionGetTicket(i);
      if(t == 0 || PositionGetInteger(POSITION_MAGIC) != InpMagic)
         continue;
      if(IsTrackedTicket(t, (ulong)PositionGetInteger(POSITION_IDENTIFIER)))
         continue;
      if(!ParseGridComment(PositionGetString(POSITION_COMMENT), master, level))
         continue;
      string sym = PositionGetString(POSITION_SYMBOL);
      int dir = PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY ? 1 : -1;
      double lot = PositionGetDouble(POSITION_VOLUME);
      double open = PositionGetDouble(POSITION_PRICE_OPEN);
      int gi = GridForOrphan(master, sym, dir, lot, open);
      if(gi >= 0)
         AttachLevel(g_grids[gi], level, t, LVL_OPEN, open, lot, open);
     }
   for(int i = OrdersTotal() - 1; i >= 0; i--)
     {
      ulong t = OrderGetTicket(i);
      if(t == 0 || OrderGetInteger(ORDER_MAGIC) != InpMagic || IsTrackedTicket(t, 0))
         continue;
      if(!ParseGridComment(OrderGetString(ORDER_COMMENT), master, level))
         continue;
      ENUM_ORDER_TYPE ot = (ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE);
      int dir = (ot == ORDER_TYPE_BUY_LIMIT || ot == ORDER_TYPE_BUY_STOP) ? 1 : -1;
      string sym = OrderGetString(ORDER_SYMBOL);
      double lot = OrderGetDouble(ORDER_VOLUME_CURRENT);
      double price = OrderGetDouble(ORDER_PRICE_OPEN);
      int gi = GridForOrphan(master, sym, dir, lot, price);
      if(gi < 0)
         continue;
      // A grid holds one pending order at a time; a second one is a duplicate.
      if(GridPendingIndex(g_grids[gi]) >= 0)
        {
         PrintFormat("%s%s deleting duplicate grid order #%I64u", GP_LOG, sym, t);
         DeleteOrder(t);
         continue;
        }
      g_grids[gi].type = (ot == ORDER_TYPE_BUY_LIMIT || ot == ORDER_TYPE_SELL_LIMIT) ? GRID_LIMIT : GRID_STOP;
      AttachLevel(g_grids[gi], level, t, LVL_PENDING, price, lot, 0);
     }
  }

//--- panel actions ---------------------------------------------------

void TogglePauseGrid(const ulong master)
  {
   int i = FindGrid(master);
   if(i < 0)
      return;
   g_grids[i].paused = !g_grids[i].paused;
   if(g_grids[i].paused)
     {
      GridRefresh(g_grids[i]);
      GridDropPending(g_grids[i]);
     }
   g_stateDirty = true;
   SetStatus(StringFormat("%s grid #%I64u %s", g_grids[i].symbol, master, g_grids[i].paused ? "paused" : "resumed"));
  }

void SwitchGridType(const ulong master)
  {
   int i = FindGrid(master);
   if(i < 0)
      return;
   if(!GridSwitchType(g_grids[i]))
     {
      SetStatus("Type can only change before any grid level has filled");
      return;
     }
   g_stateDirty = true;
   SetStatus(StringFormat("%s grid #%I64u is now a %s grid", g_grids[i].symbol, master,
                          g_grids[i].type == GRID_LIMIT ? "limit" : "stop"));
  }

void CloseGridProfitable(const ulong master)
  {
   int i = FindGrid(master);
   if(i < 0)
      return;
   int n = GridCloseProfitable(g_grids[i]);
   g_stateDirty = true;
   SetStatus(StringFormat("%s grid #%I64u: closed %d profitable position(s)", g_grids[i].symbol, master, n));
  }

void CloseGrid(const ulong master)
  {
   int i = FindGrid(master);
   if(i < 0)
      return;
   g_grids[i].closing = true;
   g_stateDirty = true;
   SetStatus(StringFormat("Closing %s grid #%I64u", g_grids[i].symbol, master));
   ProcessGrids();
  }

void TogglePauseEA()
  {
   g_eaPaused = !g_eaPaused;
   for(int i = 0; i < ArraySize(g_grids) && g_eaPaused; i++)
     {
      GridRefresh(g_grids[i]);
      GridDropPending(g_grids[i]);
     }
   g_stateDirty = true;
   SetStatus(g_eaPaused ? "EA paused: no new grids or levels" : "EA resumed");
  }

#endif
