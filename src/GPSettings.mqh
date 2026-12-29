//+------------------------------------------------------------------+
//| GPSettings.mqh - global defaults, per-symbol CSV overrides,       |
//| master/symbol filters. Needs the EA inputs declared first.        |
//+------------------------------------------------------------------+
#ifndef GP_SETTINGS_MQH
#define GP_SETTINGS_MQH

#include "GPMath.mqh"

// CSV columns (comma separated, header row optional, blank cell = global input):
// symbol,stepMode,step,stepMult,minStep,levels,lotStart,lotCalc,lotStep,maxLot,tp,sl
#define GP_CSV_COLS 12

struct GPOverride
  {
   string     symbol;
   GPSettings s;
  };

GPOverride g_overrides[];
long       g_managedMagics[];
string     g_symbolsOnly[];
string     g_symbolsExclude[];

GPSettings DefaultSettings()
  {
   GPSettings s;
   s.stepMode    = InpStepMode;
   s.step        = InpStep;
   s.stepMult    = InpStepMult;
   s.minStep     = InpMinStepPts;
   s.levels      = InpLevels;
   s.lotStart    = InpLotStart;
   s.lotCalc     = InpLotCalc;
   s.lotStep     = InpLotStep;
   s.lotCalcFrom = InpLotCalcFrom;
   s.maxLot      = InpMaxLot;
   s.distUnit    = InpDistUnit;
   s.tpLimit     = InpTpLimit;
   s.tpStop      = InpTpStop;
   s.tp          = InpTp;
   s.sl          = InpSl;
   s.beDist      = InpBeDist;
   s.beProfit    = InpBeProfit;
   s.trailStart  = InpTrailStart;
   s.trailStop   = InpTrailStop;
   s.trailStep   = InpTrailStep;
   return s;
  }

// Fills one override column; returns false when the value is not understood.
bool ApplyOverrideCell(GPSettings &s, const int col, const string cell)
  {
   string v = cell;
   StringTrimLeft(v);
   StringTrimRight(v);
   if(v == "")
      return true;
   string lower = v;
   StringToLower(lower);
   double d = StringToDouble(v);
   switch(col)
     {
      case 1:
         if(lower == "fixed")
            s.stepMode = STEP_FIXED;
         else
            if(lower == "atr")
               s.stepMode = STEP_ATR;
            else
               return false;
         return true;
      case 2:  s.step = d;     return d > 0;
      case 3:  s.stepMult = d; return d > 0;
      case 4:  s.minStep = d;  return d >= 0;
      case 5:  s.levels = (int)d; return d >= 1 && d <= GP_MAX_LEVELS;
      case 6:  s.lotStart = d; return d >= 0;
      case 7:
         if(lower == "geometric")
            s.lotCalc = LOTS_GEOMETRIC;
         else
            if(lower == "arithmetic")
               s.lotCalc = LOTS_ARITHMETIC;
            else
               return false;
         return true;
      case 8:  s.lotStep = d;  return d >= 0;
      case 9:  s.maxLot = d;   return d >= 0;
      case 10: s.tp = d;       return d >= 0;
      case 11: s.sl = d;       return d >= 0;
     }
   return false;
  }

// Loads MQL5\Files\<InpSymbolFile>. A missing file is fine (global inputs everywhere).
void LoadOverrides()
  {
   ArrayResize(g_overrides, 0);
   if(InpSymbolFile == "" || !FileIsExist(InpSymbolFile))
      return;
   int h = FileOpen(InpSymbolFile, FILE_READ | FILE_TXT | FILE_ANSI);
   if(h == INVALID_HANDLE)
     {
      PrintFormat("%scannot open %s (err %d), using global inputs", GP_LOG, InpSymbolFile, GetLastError());
      return;
     }
   int lineNo = 0;
   while(!FileIsEnding(h))
     {
      string line = FileReadString(h);
      lineNo++;
      StringTrimLeft(line);
      StringTrimRight(line);
      if(line == "" || StringGetCharacter(line, 0) == '#')
         continue;
      string cells[];
      int n = StringSplit(line, ',', cells);
      string first = cells[0];
      StringTrimLeft(first);
      StringTrimRight(first);
      StringToLower(first);
      if(first == "symbol")
         continue;
      GPOverride o;
      o.symbol = cells[0];
      StringTrimLeft(o.symbol);
      StringTrimRight(o.symbol);
      o.s = DefaultSettings();
      bool ok = true;
      for(int c = 1; c < MathMin(n, GP_CSV_COLS); c++)
         if(!ApplyOverrideCell(o.s, c, cells[c]))
           {
            PrintFormat("%s%s line %d: bad value '%s' in column %d, line ignored", GP_LOG, InpSymbolFile, lineNo, cells[c], c + 1);
            ok = false;
            break;
           }
      if(!ok || o.symbol == "")
         continue;
      int sz = ArraySize(g_overrides);
      ArrayResize(g_overrides, sz + 1);
      g_overrides[sz] = o;
     }
   FileClose(h);
   PrintFormat("%sloaded %d symbol override(s) from %s", GP_LOG, ArraySize(g_overrides), InpSymbolFile);
  }

// Exact symbol match first, then the longest override name the symbol starts with.
GPSettings ResolveSettings(const string sym)
  {
   int best = -1, bestLen = 0;
   for(int i = 0; i < ArraySize(g_overrides); i++)
     {
      string o = g_overrides[i].symbol;
      if(o == sym)
         return g_overrides[i].s;
      int len = StringLen(o);
      if(StringFind(sym, o) == 0 && len > bestLen)
        {
         best = i;
         bestLen = len;
        }
     }
   if(best >= 0)
      return g_overrides[best].s;
   return DefaultSettings();
  }

void LoadFilters()
  {
   GPParseLongs(InpManagedMagics, g_managedMagics);
   GPParseStrings(InpSymbolsOnly, g_symbolsOnly);
   GPParseStrings(InpSymbolsExclude, g_symbolsExclude);
  }

bool IsManagedMagic(const long magic)
  {
   if(magic == InpMagic)
      return false;
   for(int i = 0; i < ArraySize(g_managedMagics); i++)
      if(g_managedMagics[i] == magic)
         return true;
   return false;
  }

bool SymbolAllowed(const string sym)
  {
   if(ArraySize(g_symbolsOnly) > 0 && !GPSymbolInList(sym, g_symbolsOnly))
      return false;
   return !GPSymbolInList(sym, g_symbolsExclude);
  }

// "" when the inputs are usable, otherwise the reason.
string ValidateInputs()
  {
   if(InpLevels < 1 || InpLevels > GP_MAX_LEVELS)
      return StringFormat("Levels must be 1-%d", GP_MAX_LEVELS);
   if(InpStep <= 0 || InpStepMult <= 0)
      return "Step and step multiplier must be > 0";
   if(InpLotCalc == LOTS_GEOMETRIC && InpLotStep <= 0)
      return "Geometric lot step must be > 0";
   if(InpMaxTotalLots < 0 || InpMaxDDPct < 0 || InpMaxGrids < 1 || InpMaxGrids > GP_MAX_GRIDS)
      return StringFormat("Account safety inputs out of range (max grids 1-%d)", GP_MAX_GRIDS);
   if(InpAtrPeriod < 1)
      return "ATR period must be >= 1";
   long tmp[];
   GPParseLongs(InpManagedMagics, tmp);
   for(int i = 0; i < ArraySize(tmp); i++)
      if(tmp[i] == InpMagic)
         return "Managed magics must not include the EA's own magic";
   return "";
  }

#endif
