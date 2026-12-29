//+------------------------------------------------------------------+
//| GPState.mqh - saves grids to MQL5\Files so a restart resumes them |
//| Lines: E|eaPaused   G|grid fields   L|level fields                |
//+------------------------------------------------------------------+
#ifndef GP_STATE_MQH
#define GP_STATE_MQH

#include "GPManager.mqh"

#define GP_SAVE_EVERY_SEC 2

datetime g_lastSave = 0;

string StateFile()
  {
   return StringFormat("GridPilot_%I64d.state", AccountInfoInteger(ACCOUNT_LOGIN));
  }

string D(const double v) { return DoubleToString(v, 8); }

void WriteGrid(const int h, const GPGrid &g)
  {
   FileWriteString(h, StringFormat("G|%I64u|%s|%d|%d|%d|%d|%d|%s|%s|%s|%s|%I64d|%d\n",
                   g.master, g.symbol, g.dir, (int)g.type, (int)g.paused, (int)g.closing, (int)g.slLocked,
                   D(g.lastSL), D(g.atr), D(g.masterLot), D(g.masterOpen), (long)g.created, g.count));
   for(int i = 0; i < g.count; i++)
      FileWriteString(h, StringFormat("L|%s|%s|%I64u|%d|%s\n", D(g.lv[i].price), D(g.lv[i].lot),
                      g.lv[i].ticket, (int)g.lv[i].state, D(g.lv[i].openPrice)));
  }

void SaveState(const bool force)
  {
   bool due = g_saveNow || (g_stateDirty && TimeCurrent() - g_lastSave >= GP_SAVE_EVERY_SEC);
   if(!force && !due)
      return;
   // Write a temp file and swap it in, so a crash mid-write never leaves a half file.
   string tmp = StateFile() + ".tmp";
   int h = FileOpen(tmp, FILE_WRITE | FILE_TXT | FILE_ANSI);
   if(h == INVALID_HANDLE)
     {
      PrintFormat("%scannot save state (err %d)", GP_LOG, GetLastError());
      return;
     }
   FileWriteString(h, StringFormat("E|%d\n", (int)g_eaPaused));
   for(int i = 0; i < ArraySize(g_grids); i++)
      WriteGrid(h, g_grids[i]);
   FileClose(h);
   if(!FileMove(tmp, 0, StateFile(), FILE_REWRITE))
     {
      PrintFormat("%scannot replace state file (err %d)", GP_LOG, GetLastError());
      return;
     }
   g_stateDirty = false;
   g_saveNow = false;
   g_lastSave = TimeCurrent();
  }

bool ParseGridLine(const string &f[], GPGrid &g)
  {
   if(ArraySize(f) < 14)
      return false;
   g.master     = (ulong)StringToInteger(f[1]);
   g.symbol     = f[2];
   g.dir        = (int)StringToInteger(f[3]) >= 0 ? 1 : -1;
   g.type       = (ENUM_GP_GRID_TYPE)StringToInteger(f[4]);
   g.paused     = StringToInteger(f[5]) != 0;
   g.closing    = StringToInteger(f[6]) != 0;
   g.slLocked   = StringToInteger(f[7]) != 0;
   g.lastSL     = StringToDouble(f[8]);
   g.atr        = StringToDouble(f[9]);
   g.masterLot  = StringToDouble(f[10]);
   g.masterOpen = StringToDouble(f[11]);
   g.created    = (datetime)StringToInteger(f[12]);
   g.count      = 0;
   g.masterAlive = true;
   g.capped     = false;
   g.be         = g.masterOpen;
   g.profit     = 0;
   g.lots       = g.masterLot;
   g.retryAt    = 0;
   g.stopsRetryAt = 0;
   g.s          = ResolveSettings(g.symbol);
   if(g.master == 0 || g.symbol == "")
      return false;
   if(!SymbolSelect(g.symbol, true)) // keep the grid anyway: its orders still need managing
      PrintFormat("%scould not add %s to Market Watch (err %d)", GP_LOG, g.symbol, GetLastError());
   return true;
  }

bool ParseLevelLine(const string &f[], GPGrid &g)
  {
   if(ArraySize(f) < 6 || g.count >= GP_MAX_LEVELS)
      return false;
   int i = g.count;
   g.lv[i].price        = StringToDouble(f[1]);
   g.lv[i].lot          = StringToDouble(f[2]);
   g.lv[i].ticket       = (ulong)StringToInteger(f[3]);
   g.lv[i].state        = (ENUM_GP_LEVEL_STATE)StringToInteger(f[4]);
   g.lv[i].openPrice    = StringToDouble(f[5]);
   g.lv[i].missingSince = 0;
   g.count++;
   return true;
  }

// Restores grids saved by a previous run. Grids whose positions are gone finish on the next pass.
void LoadState()
  {
   ArrayResize(g_grids, 0);
   if(MQLInfoInteger(MQL_TESTER) || !FileIsExist(StateFile()))
      return;
   int h = FileOpen(StateFile(), FILE_READ | FILE_TXT | FILE_ANSI);
   if(h == INVALID_HANDLE)
     {
      PrintFormat("%scannot read state (err %d); starting fresh", GP_LOG, GetLastError());
      return;
     }
   int cur = -1;
   while(!FileIsEnding(h))
     {
      string line = FileReadString(h);
      string f[];
      if(StringSplit(line, '|', f) < 2)
         continue;
      if(f[0] == "E")
         g_eaPaused = StringToInteger(f[1]) != 0;
      else
         if(f[0] == "G")
           {
            int n = ArraySize(g_grids);
            ArrayResize(g_grids, n + 1);
            if(ParseGridLine(f, g_grids[n]))
               cur = n;
            else
              {
               ArrayResize(g_grids, n);
               cur = -1;
              }
           }
         else
            if(f[0] == "L" && cur >= 0)
               ParseLevelLine(f, g_grids[cur]);
     }
   FileClose(h);
   PrintFormat("%srestored %d grid(s)%s", GP_LOG, ArraySize(g_grids), g_eaPaused ? ", EA paused" : "");
  }

#endif
