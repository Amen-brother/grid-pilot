//+------------------------------------------------------------------+
//| GPTests.mq5 - unit tests for GPMath.mqh. Run in the Strategy      |
//| Tester (any symbol, 1 day): results go to the tester journal and  |
//| init fails when any test fails.                                   |
//+------------------------------------------------------------------+
#property version "1.00"

#include "GPMath.mqh"

int g_fail = 0, g_pass = 0;

void Check(const string name, const bool ok)
  {
   if(ok)
      g_pass++;
   else
     {
      g_fail++;
      Print("FAIL: ", name);
     }
  }

void Near(const string name, const double got, const double want)
  {
   bool ok = MathAbs(got - want) < 1e-9;
   if(!ok)
      PrintFormat("FAIL: %s got %.10f want %.10f", name, got, want);
   ok ? g_pass++ : g_fail++;
  }

GPSettings Base()
  {
   GPSettings s;
   s.stepMode = STEP_FIXED;
   s.step = 100;
   s.stepMult = 1.0;
   s.minStep = 0;
   s.levels = 5;
   s.lotStart = 0;
   s.lotCalc = LOTS_GEOMETRIC;
   s.lotStep = 2.0;
   s.lotCalcFrom = 2;
   s.maxLot = 0;
   s.distUnit = DIST_POINTS;
   s.tpLimit = TPL_AGGRESSIVE;
   s.tpStop = TPS_AUTO;
   s.tp = 100;
   s.sl = 0;
   s.beDist = 0;
   s.beProfit = 0;
   s.trailStart = 0;
   s.trailStop = 0;
   s.trailStep = 0;
   return s;
  }

void TestLots()
  {
   GPSettings s = Base();
   Near("geometric L1 uses master lot", GPLevelLot(s, 0.1, 1), 0.1);
   Near("geometric L2 doubles", GPLevelLot(s, 0.1, 2), 0.2);
   Near("geometric L4", GPLevelLot(s, 0.1, 4), 0.8);
   s.lotCalcFrom = 4;
   Near("increase starts at level 4: L3 flat", GPLevelLot(s, 0.1, 3), 0.1);
   Near("increase starts at level 4: L4", GPLevelLot(s, 0.1, 4), 0.2);
   s = Base();
   s.lotCalc = LOTS_ARITHMETIC;
   s.lotStep = 0.05;
   Near("arithmetic L3", GPLevelLot(s, 0.1, 3), 0.2);
   s = Base();
   s.lotStart = 0.02;
   Near("lot start overrides master", GPLevelLot(s, 0.5, 1), 0.02);
   s = Base();
   s.maxLot = 0.3;
   Near("max lot caps", GPLevelLot(s, 0.1, 5), 0.3);
  }

void TestSteps()
  {
   GPSettings s = Base();
   Near("fixed step", GPStepDistance(s, 1, 0.001, 5.0), 0.1);
   s.stepMult = 1.5;
   Near("fixed step multiplied at k=3", GPStepDistance(s, 3, 0.001, 5.0), 0.225);
   s = Base();
   s.stepMode = STEP_ATR;
   s.step = 0.5;
   Near("atr step", GPStepDistance(s, 1, 0.001, 4.0), 2.0);
   s.minStep = 3000;
   Near("atr step floored by min step", GPStepDistance(s, 1, 0.001, 4.0), 3.0);
   Check("limit buy levels go down", GPLevelSide(GRID_LIMIT, 1) == -1);
   Check("limit sell levels go up", GPLevelSide(GRID_LIMIT, -1) == 1);
   Check("stop buy levels go up", GPLevelSide(GRID_STOP, 1) == 1);
   Check("buy limit crossed when ask at/below level", GPLevelCrossed(-1, 99.0, 100.0));
   Check("buy limit not crossed above level", !GPLevelCrossed(-1, 101.0, 100.0));
   Check("buy stop crossed above level", GPLevelCrossed(1, 101.0, 100.0));
  }

void TestPrices()
  {
   // buy 1 lot @100 + 1 lot @90 -> BE 95
   Near("breakeven no costs", GPBreakeven(2, 190, 1, 0, 100), 95);
   // -10 money of swap at 100 money/price/lot -> BE moves up 0.05 for a buy
   Near("breakeven buy with costs", GPBreakeven(2, 190, 1, -10, 100), 95.05);
   Near("breakeven sell with costs", GPBreakeven(2, 190, -1, -10, 100), 94.95);
   Near("breakeven empty", GPBreakeven(0, 0, 1, 0, 100), 0);
   // master 1 lot, tp 10 -> grid (1@100, 1@90) needs price 100 to earn 10*1
   Near("conservative TP buy", GPConservativeTP(2, 190, 1, 1, 10), 100);
   Near("conservative TP sell", GPConservativeTP(2, 210, -1, 1, 10), 100);
  }

void TestStops()
  {
   Near("better SL buy", GPBetterSL(1, 90, 95), 95);
   Near("better SL sell", GPBetterSL(-1, 110, 105), 105);
   Near("better SL with none", GPBetterSL(1, 0, 95), 95);
   Near("no protective SL below trigger", GPProtectiveSL(1, 101, 100, 2, 0.5, 0, 0), 0);
   Near("breakeven SL buy", GPProtectiveSL(1, 102, 100, 2, 0.5, 0, 0), 100.5);
   Near("breakeven SL sell", GPProtectiveSL(-1, 98, 100, 2, 0.5, 0, 0), 99.5);
   Near("trailing beats breakeven", GPProtectiveSL(1, 110, 100, 2, 0.5, 3, 4), 106);
   Near("trailing before start", GPProtectiveSL(1, 102, 100, 0, 0, 3, 1), 0);
  }

void TestParsing()
  {
   long m[];
   Check("parse magics count", GPParseLongs(" 0, 1001 ,,2002", m) == 3);
   Check("parse magics values", m[0] == 0 && m[1] == 1001 && m[2] == 2002);
   Check("parse empty", GPParseLongs("", m) == 0);
   string syms[];
   GPParseStrings("XAUUSD, EURUSD", syms);
   Check("prefix match", GPSymbolInList("XAUUSDm", syms));
   Check("no match", !GPSymbolInList("GBPUSD", syms));
  }

int OnInit()
  {
   TestLots();
   TestSteps();
   TestPrices();
   TestStops();
   TestParsing();
   PrintFormat("GPTests: %d passed, %d failed", g_pass, g_fail);
   return g_fail == 0 ? INIT_SUCCEEDED : INIT_FAILED;
  }

void OnTick() {}
