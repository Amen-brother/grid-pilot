//+------------------------------------------------------------------+
//| GPTesterSim.mqh - Strategy Tester only: opens "manual" masters    |
//| (magic 0) on the test symbol so the grid engine has work to do.   |
//+------------------------------------------------------------------+
#ifndef GP_TESTER_SIM_MQH
#define GP_TESTER_SIM_MQH

#include "GPManager.mqh"

bool SimHasMaster()
  {
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong t = PositionGetTicket(i);
      if(t != 0 && PositionGetInteger(POSITION_MAGIC) == 0 && PositionGetString(POSITION_SYMBOL) == _Symbol)
         return true;
     }
   for(int i = 0; i < GridCount(); i++)
      if(g_grids[i].symbol == _Symbol)
         return true;
   return false;
  }

void TesterSimMasters()
  {
   if(!InpTestSimMasters || !MQLInfoInteger(MQL_TESTER) || g_eaPaused)
      return;
   static datetime last = 0;
   static int n = 0;
   if(TimeCurrent() - last < InpTestEverySec || SimHasMaster())
      return;
   last = TimeCurrent(); // also on failure, so a closed market isn't hammered every tick
   CTrade manual;
   manual.SetExpertMagicNumber(0);
   manual.SetTypeFillingBySymbol(_Symbol);
   bool buy = n % 2 == 0;
   n++;
   if(buy)
      manual.Buy(InpTestLot, _Symbol, 0, 0, 0, "sim master");
   else
      manual.Sell(InpTestLot, _Symbol, 0, 0, 0, "sim master");
  }

#endif
