//+------------------------------------------------------------------+
//| GPMarket.mqh - symbol, price, lot, ATR and order helpers          |
//+------------------------------------------------------------------+
#ifndef GP_MARKET_MQH
#define GP_MARKET_MQH

#include <Trade\Trade.mqh>
#include "GPTypes.mqh"

CTrade g_trade;

string g_atrSym[];
int    g_atrHandle[];

#define GP_BLOCK_SEC 60        // pause trading on a symbol after market-closed style errors

string   g_blockSym[];
datetime g_blockUntil[];

// True when the symbol's trade session is open now (symbols without session data count as open).
bool InTradeSession(const string sym)
  {
   datetime now = MQLInfoInteger(MQL_TESTER) ? TimeCurrent() : TimeTradeServer();
   MqlDateTime dt;
   TimeToStruct(now, dt);
   int sec = dt.hour * 3600 + dt.min * 60 + dt.sec;
   bool anySession = false;
   for(int day = 0; day < 7 && !anySession; day++)
     {
      datetime f, t;
      anySession = SymbolInfoSessionTrade(sym, (ENUM_DAY_OF_WEEK)day, 0, f, t);
     }
   if(!anySession)
      return true;
   datetime from, to;
   for(uint i = 0; SymbolInfoSessionTrade(sym, (ENUM_DAY_OF_WEEK)dt.day_of_week, i, from, to); i++)
      if(sec >= (int)from && (sec < (int)to || (int)to == 0))
         return true;
   return false;
  }

// True while no trade requests should be sent for sym (market closed or recent hard error).
bool SymbolBlocked(const string sym)
  {
   if(!InTradeSession(sym))
      return true;
   for(int i = 0; i < ArraySize(g_blockSym); i++)
      if(g_blockSym[i] == sym)
         return TimeCurrent() < g_blockUntil[i];
   return false;
  }

// After a failed request: errors that will keep failing for a while (market closed, trading
// disabled, no connection, request flood) block the symbol instead of retrying every tick.
void NoteTradeFailure(const string sym)
  {
   uint rc = g_trade.ResultRetcode();
   if(rc != TRADE_RETCODE_MARKET_CLOSED && rc != TRADE_RETCODE_TRADE_DISABLED &&
      rc != TRADE_RETCODE_CONNECTION && rc != TRADE_RETCODE_TOO_MANY_REQUESTS)
      return;
   int idx = -1;
   for(int i = 0; i < ArraySize(g_blockSym); i++)
      if(g_blockSym[i] == sym)
         idx = i;
   if(idx < 0)
     {
      idx = ArraySize(g_blockSym);
      ArrayResize(g_blockSym, idx + 1);
      ArrayResize(g_blockUntil, idx + 1);
      g_blockSym[idx] = sym;
     }
   g_blockUntil[idx] = TimeCurrent() + GP_BLOCK_SEC;
  }

double Pt(const string sym)  { return SymbolInfoDouble(sym, SYMBOL_POINT); }
double Bid(const string sym) { return SymbolInfoDouble(sym, SYMBOL_BID); }
double Ask(const string sym) { return SymbolInfoDouble(sym, SYMBOL_ASK); }

// Price a position of direction dir would close at now.
double ExitPrice(const string sym, const int dir) { return dir > 0 ? Bid(sym) : Ask(sym); }
// Price a new order of direction dir would open at now.
double EntryPrice(const string sym, const int dir) { return dir > 0 ? Ask(sym) : Bid(sym); }

double NormPrice(const string sym, const double price)
  {
   int digits = (int)SymbolInfoInteger(sym, SYMBOL_DIGITS);
   double tick = SymbolInfoDouble(sym, SYMBOL_TRADE_TICK_SIZE);
   if(tick <= 0)
      return NormalizeDouble(price, digits);
   return NormalizeDouble(MathRound(price / tick) * tick, digits);
  }

double NormLot(const string sym, const double lot)
  {
   double step = SymbolInfoDouble(sym, SYMBOL_VOLUME_STEP);
   double vmin = SymbolInfoDouble(sym, SYMBOL_VOLUME_MIN);
   double vmax = SymbolInfoDouble(sym, SYMBOL_VOLUME_MAX);
   if(step <= 0)
      step = 0.01;
   double v = MathFloor(lot / step + 1e-9) * step;
   v = MathMax(vmin, MathMin(vmax, v));
   int digits = (int)MathMax(0, MathMin(8, MathCeil(-MathLog10(step))));
   return NormalizeDouble(v, digits);
  }

// Minimum distance from the market for stops and pending orders.
double StopsDist(const string sym)
  {
   long lvl = MathMax(SymbolInfoInteger(sym, SYMBOL_TRADE_STOPS_LEVEL),
                      SymbolInfoInteger(sym, SYMBOL_TRADE_FREEZE_LEVEL));
   return lvl * Pt(sym);
  }

// Account money per 1.0 price move per 1 lot.
double MoneyPerPricePerLot(const string sym)
  {
   double tv = SymbolInfoDouble(sym, SYMBOL_TRADE_TICK_VALUE);
   double ts = SymbolInfoDouble(sym, SYMBOL_TRADE_TICK_SIZE);
   return ts > 0 ? tv / ts : 0;
  }

bool SamePrice(const string sym, const double a, const double b)
  {
   double tick = SymbolInfoDouble(sym, SYMBOL_TRADE_TICK_SIZE);
   if(tick <= 0)
      tick = Pt(sym);
   return MathAbs(a - b) < tick * 0.5;
  }

// Position ticket whose identifier is id (an order ticket), 0 if none is open.
ulong FindPositionById(const ulong id)
  {
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong t = PositionGetTicket(i);
      if(t != 0 && (ulong)PositionGetInteger(POSITION_IDENTIFIER) == id)
         return t;
     }
   return 0;
  }

// True when the position opened by order `id` has any deals (it was filled at some point).
bool PositionHadDeals(const ulong id)
  {
   return HistorySelectByPosition(id) && HistoryDealsTotal() > 0;
  }

// Position id created by the last CTrade market order.
ulong LastResultPositionId()
  {
   ulong deal = g_trade.ResultDeal();
   if(deal != 0 && HistoryDealSelect(deal))
      return (ulong)HistoryDealGetInteger(deal, DEAL_POSITION_ID);
   return g_trade.ResultOrder();
  }

// Latest closed-bar ATR for sym; 0 while the indicator is not ready.
double AtrValue(const string sym, const ENUM_TIMEFRAMES tf, const int period)
  {
   int idx = -1;
   for(int i = 0; i < ArraySize(g_atrSym); i++)
      if(g_atrSym[i] == sym)
        {
         idx = i;
         break;
        }
   if(idx < 0)
     {
      int h = iATR(sym, tf, period);
      if(h == INVALID_HANDLE)
        {
         PrintFormat("%sATR unavailable for %s (err %d)", GP_LOG, sym, GetLastError());
         return 0;
        }
      idx = ArraySize(g_atrSym);
      ArrayResize(g_atrSym, idx + 1);
      ArrayResize(g_atrHandle, idx + 1);
      g_atrSym[idx] = sym;
      g_atrHandle[idx] = h;
     }
   double buf[];
   if(CopyBuffer(g_atrHandle[idx], 0, 1, 1, buf) != 1)
      return 0;
   return buf[0];
  }

void ReleaseAtr()
  {
   for(int i = 0; i < ArraySize(g_atrHandle); i++)
      IndicatorRelease(g_atrHandle[i]);
   ArrayResize(g_atrSym, 0);
   ArrayResize(g_atrHandle, 0);
  }

bool ClosePosition(const ulong ticket)
  {
   if(!PositionSelectByTicket(ticket))
      return true;
   string sym = PositionGetString(POSITION_SYMBOL);
   g_trade.SetTypeFillingBySymbol(sym);
   if(g_trade.PositionClose(ticket))
      return true;
   PrintFormat("%sclose #%I64u failed: %d %s", GP_LOG, ticket, g_trade.ResultRetcode(), g_trade.ResultRetcodeDescription());
   NoteTradeFailure(sym);
   return false;
  }

bool DeleteOrder(const ulong ticket)
  {
   if(!OrderSelect(ticket))
      return true;
   string sym = OrderGetString(ORDER_SYMBOL);
   if(g_trade.OrderDelete(ticket))
      return true;
   PrintFormat("%sdelete order #%I64u failed: %d %s", GP_LOG, ticket, g_trade.ResultRetcode(), g_trade.ResultRetcodeDescription());
   NoteTradeFailure(sym);
   return false;
  }

#endif
