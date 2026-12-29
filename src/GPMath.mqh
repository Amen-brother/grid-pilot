//+------------------------------------------------------------------+
//| GPMath.mqh - pure grid arithmetic (no terminal calls, testable)   |
//+------------------------------------------------------------------+
#ifndef GP_MATH_MQH
#define GP_MATH_MQH

#include "GPTypes.mqh"

// Lot for grid level k (1-based; the master is level 0), before broker normalisation.
double GPLevelLot(const GPSettings &s, const double masterLot, const int k)
  {
   double lot = s.lotStart > 0 ? s.lotStart : masterLot;
   int from = MathMax(2, s.lotCalcFrom);
   for(int i = from; i <= k; i++)
      lot = (s.lotCalc == LOTS_GEOMETRIC) ? lot * s.lotStep : lot + s.lotStep;
   if(s.maxLot > 0 && lot > s.maxLot)
      lot = s.maxLot;
   return lot;
  }

// Price distance between level k-1 and level k (k is 1-based).
double GPStepDistance(const GPSettings &s, const int k, const double point, const double atr)
  {
   double mult = MathPow(s.stepMult > 0 ? s.stepMult : 1.0, k - 1);
   if(s.stepMode == STEP_FIXED)
      return s.step * mult * point;
   return MathMax(atr * s.step * mult, s.minStep * point);
  }

// Which way a new level sits from the previous one: +1 above, -1 below.
int GPLevelSide(const ENUM_GP_GRID_TYPE type, const int dir)
  {
   return type == GRID_LIMIT ? -dir : dir;
  }

// True when the market price has reached or passed a level that is still to be placed.
bool GPLevelCrossed(const int side, const double marketPrice, const double levelPrice)
  {
   return side * (marketPrice - levelPrice) >= 0;
  }

// Price where the grid's net profit is zero. costMoney = swaps/commissions (usually negative).
double GPBreakeven(const double sumLots, const double sumLotPrice, const int dir,
                   const double costMoney, const double moneyPerPricePerLot)
  {
   if(sumLots <= 0)
      return 0;
   double adj = moneyPerPricePerLot > 0 ? costMoney / moneyPerPricePerLot : 0;
   return (sumLotPrice - dir * adj) / sumLots;
  }

// Common TP at which the whole grid earns what the master alone would at its TP distance.
double GPConservativeTP(const double sumLots, const double sumLotPrice, const int dir,
                        const double masterLot, const double tpDist)
  {
   if(sumLots <= 0)
      return 0;
   return (sumLotPrice + dir * masterLot * tpDist) / sumLots;
  }

// The more protective of two stop losses (0 = none).
double GPBetterSL(const int dir, const double a, const double b)
  {
   if(a <= 0)
      return b;
   if(b <= 0)
      return a;
   return dir > 0 ? MathMax(a, b) : MathMin(a, b);
  }

// Stop loss once breakeven / trailing are active; 0 when neither applies yet.
double GPProtectiveSL(const int dir, const double price, const double be,
                      const double beDist, const double beProfit,
                      const double trailStart, const double trailStop)
  {
   if(be <= 0)
      return 0;
   double gain = dir * (price - be);
   double sl = 0;
   if(beDist > 0 && gain >= beDist)
      sl = be + dir * beProfit;
   if(trailStop > 0 && gain >= trailStart)
      sl = GPBetterSL(dir, sl, price - dir * trailStop);
   return sl;
  }

// "0, 1001,2002" -> {0,1001,2002}. Returns the number of values parsed.
int GPParseLongs(const string text, long &out[])
  {
   ArrayResize(out, 0);
   string parts[];
   int n = StringSplit(text, ',', parts);
   for(int i = 0; i < n; i++)
     {
      string p = parts[i];
      StringTrimLeft(p);
      StringTrimRight(p);
      if(p == "")
         continue;
      int sz = ArraySize(out);
      ArrayResize(out, sz + 1);
      out[sz] = StringToInteger(p);
     }
   return ArraySize(out);
  }

int GPParseStrings(const string text, string &out[])
  {
   ArrayResize(out, 0);
   string parts[];
   int n = StringSplit(text, ',', parts);
   for(int i = 0; i < n; i++)
     {
      string p = parts[i];
      StringTrimLeft(p);
      StringTrimRight(p);
      if(p == "")
         continue;
      int sz = ArraySize(out);
      ArrayResize(out, sz + 1);
      out[sz] = p;
     }
   return ArraySize(out);
  }

// Symbol list match: exact, or the listed name is a prefix (XAUUSD matches XAUUSDm).
bool GPSymbolInList(const string symbol, const string &list[])
  {
   for(int i = 0; i < ArraySize(list); i++)
      if(StringFind(symbol, list[i]) == 0)
         return true;
   return false;
  }

#endif
