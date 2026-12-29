//+------------------------------------------------------------------+
//| GPPanel.mqh - account panel on the host chart + breakeven lines   |
//| on every open chart of a grid's symbol                            |
//+------------------------------------------------------------------+
#ifndef GP_PANEL_MQH
#define GP_PANEL_MQH

#include "GPManager.mqh"

#define GPP          "GPP_"
#define GPBE         "GPBE_"
#define GPP_ROWS     10
#define GPP_W        660
#define GPP_ROW_H    22
#define GPP_TOP_H    72
#define GPP_REFRESH_MS 500

#define GPP_BG       C'24,26,32'
#define GPP_BORDER   C'70,74,86'
#define GPP_TEXT     C'210,212,220'
#define GPP_DIM      C'140,144,156'
#define GPP_BTN      C'52,56,68'
#define GPP_GREEN    C'0,150,90'
#define GPP_RED      C'190,50,50'
#define GPP_AMBER    C'215,150,30'

ulong g_rowMaster[GPP_ROWS];
bool  g_panelOn = false;
bool  g_panelMin = false;
uint  g_panelLastMs = 0;

int ColX(const int c)
  {
   static const int xs[] = {10, 100, 148, 198, 244, 300, 392, 462, 512, 558, 604};
   return InpPanelX + xs[c];
  }

void PStyle(const string n, const int x, const int y)
  {
   ObjectSetInteger(0, n, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(0, n, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, n, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, n, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, n, OBJPROP_HIDDEN, true);
   ObjectSetInteger(0, n, OBJPROP_BACK, false);
  }

void PLabel(const string name, const string text, const int x, const int y, const color clr, const int size = 9)
  {
   string n = GPP + name;
   if(ObjectFind(0, n) < 0)
      ObjectCreate(0, n, OBJ_LABEL, 0, 0, 0);
   PStyle(n, x, y);
   ObjectSetString(0, n, OBJPROP_FONT, "Segoe UI");
   ObjectSetInteger(0, n, OBJPROP_FONTSIZE, size);
   ObjectSetInteger(0, n, OBJPROP_COLOR, clr);
   ObjectSetString(0, n, OBJPROP_TEXT, text);
  }

void PButton(const string name, const string text, const int x, const int y, const int w, const color bg)
  {
   string n = GPP + name;
   if(ObjectFind(0, n) < 0)
      ObjectCreate(0, n, OBJ_BUTTON, 0, 0, 0);
   PStyle(n, x, y);
   ObjectSetInteger(0, n, OBJPROP_XSIZE, w);
   ObjectSetInteger(0, n, OBJPROP_YSIZE, 18);
   ObjectSetInteger(0, n, OBJPROP_BGCOLOR, bg);
   ObjectSetInteger(0, n, OBJPROP_BORDER_COLOR, GPP_BORDER);
   ObjectSetInteger(0, n, OBJPROP_COLOR, clrWhite);
   ObjectSetString(0, n, OBJPROP_FONT, "Segoe UI");
   ObjectSetInteger(0, n, OBJPROP_FONTSIZE, 8);
   ObjectSetString(0, n, OBJPROP_TEXT, text);
   ObjectSetInteger(0, n, OBJPROP_STATE, false);
  }

void PSetText(const string name, const string text)
  {
   string n = GPP + name;
   if(ObjectGetString(0, n, OBJPROP_TEXT) != text)
      ObjectSetString(0, n, OBJPROP_TEXT, text);
  }

void PSetColor(const string name, const color clr, const ENUM_OBJECT_PROPERTY_INTEGER prop = OBJPROP_COLOR)
  {
   string n = GPP + name;
   if((color)ObjectGetInteger(0, n, prop) != clr)
      ObjectSetInteger(0, n, prop, clr);
  }

void PShow(const string name, const bool show)
  {
   string n = GPP + name;
   long want = show ? OBJ_ALL_PERIODS : OBJ_NO_PERIODS;
   if(ObjectGetInteger(0, n, OBJPROP_TIMEFRAMES) != want)
      ObjectSetInteger(0, n, OBJPROP_TIMEFRAMES, want);
  }

string RowObj(const int r, const string col) { return StringFormat("r%d_%s", r, col); }

void CreateRow(const int r)
  {
   int y = InpPanelY + GPP_TOP_H + r * GPP_ROW_H;
   string cols[] = {"sym", "side", "gtype", "lvl", "lots", "be", "pl"};
   for(int c = 0; c < 7; c++)
      PLabel(RowObj(r, cols[c]), "", ColX(c), y + 2, GPP_TEXT);
   PButton(RowObj(r, "pause"), "Pause", ColX(7), y, 46, GPP_BTN);
   PButton(RowObj(r, "type"), "Type", ColX(8), y, 42, GPP_BTN);
   PButton(RowObj(r, "win"), "Win $", ColX(9), y, 42, GPP_GREEN);
   PButton(RowObj(r, "close"), "Close", ColX(10), y, 46, GPP_RED);
  }

void PanelCreate()
  {
   if(MQLInfoInteger(MQL_TESTER) && !MQLInfoInteger(MQL_VISUAL_MODE))
      return;
   string bg = GPP + "bg";
   if(ObjectFind(0, bg) < 0)
      ObjectCreate(0, bg, OBJ_RECTANGLE_LABEL, 0, 0, 0);
   PStyle(bg, InpPanelX, InpPanelY);
   ObjectSetInteger(0, bg, OBJPROP_XSIZE, GPP_W);
   ObjectSetInteger(0, bg, OBJPROP_BGCOLOR, GPP_BG);
   ObjectSetInteger(0, bg, OBJPROP_BORDER_TYPE, BORDER_FLAT);
   ObjectSetInteger(0, bg, OBJPROP_COLOR, GPP_BORDER);

   int x = InpPanelX, y = InpPanelY;
   PLabel("title", "GridPilot", x + 10, y + 6, clrGold, 11);
   PLabel("state", "", x + 90, y + 9, GPP_GREEN);
   PButton("pauseEA", "Pause EA", x + GPP_W - 206, y + 6, 80, GPP_BTN);
   PButton("closeAll", "Close all", x + GPP_W - 120, y + 6, 80, GPP_RED);
   PButton("min", "-", x + GPP_W - 34, y + 6, 24, GPP_BTN);
   PLabel("sum", "", x + 10, y + 30, GPP_TEXT);
   string heads[] = {"Symbol", "Side", "Type", "Levels", "Lots", "Breakeven", "P/L"};
   for(int c = 0; c < 7; c++)
      PLabel("h" + IntegerToString(c), heads[c], ColX(c), y + 52, GPP_DIM, 8);
   for(int r = 0; r < GPP_ROWS; r++)
      CreateRow(r);
   PLabel("more", "", x + 10, y, GPP_DIM, 8);
   PLabel("status", "", x + 10, y, GPP_DIM, 8);
   g_panelOn = true;
   PanelUpdate(true);
  }

void PanelDestroy()
  {
   ObjectsDeleteAll(0, GPP);
   g_panelOn = false;
   ChartRedraw();
  }

void FillRow(const int r, const GPGrid &g)
  {
   int digits = (int)SymbolInfoInteger(g.symbol, SYMBOL_DIGITS);
   int filled = GridOpenLevels(g);
   string lvl = StringFormat("%d/%d%s", filled, g.s.levels, g.capped ? " cap" : "");
   PSetText(RowObj(r, "sym"), g.symbol);
   PSetText(RowObj(r, "side"), g.dir > 0 ? "BUY" : "SELL");
   PSetColor(RowObj(r, "side"), g.dir > 0 ? clrDodgerBlue : clrTomato);
   PSetText(RowObj(r, "gtype"), g.type == GRID_LIMIT ? "Limit" : "Stop");
   PSetText(RowObj(r, "lvl"), lvl);
   PSetColor(RowObj(r, "lvl"), g.capped ? GPP_AMBER : GPP_TEXT);
   PSetText(RowObj(r, "lots"), DoubleToString(g.lots, 2));
   PSetText(RowObj(r, "be"), g.be > 0 ? DoubleToString(g.be, digits) : "-");
   PSetText(RowObj(r, "pl"), StringFormat("%+.2f", g.profit));
   PSetColor(RowObj(r, "pl"), g.profit >= 0 ? GPP_GREEN : clrTomato);
   PSetText(RowObj(r, "pause"), g.closing ? "..." : (g.paused ? "Resume" : "Pause"));
   PSetColor(RowObj(r, "pause"), g.paused ? GPP_AMBER : GPP_BTN, OBJPROP_BGCOLOR);
  }

void ShowRow(const int r, const bool show)
  {
   string cols[] = {"sym", "side", "gtype", "lvl", "lots", "be", "pl", "pause", "type", "win", "close"};
   for(int c = 0; c < ArraySize(cols); c++)
      PShow(RowObj(r, cols[c]), show);
  }

void UpdateHeader()
  {
   string cap = InpMaxTotalLots > 0 ? DoubleToString(InpMaxTotalLots, 2) : "-";
   PSetText("state", g_eaPaused ? "PAUSED" : "running");
   PSetColor("state", g_eaPaused ? GPP_AMBER : GPP_GREEN);
   PSetText("pauseEA", g_eaPaused ? "Resume EA" : "Pause EA");
   PSetText("sum", StringFormat("Grids %d/%d    Lots %.2f / %s    Grid P/L %+.2f    Drawdown %.1f%% (stop %.0f%%)",
                               GridCount(), InpMaxGrids, TotalExposure(), cap, TotalProfit(), DrawdownPct(), InpMaxDDPct));
   PSetText("min", g_panelMin ? "+" : "-");
  }

void PanelUpdate(const bool force = false)
  {
   if(!g_panelOn)
      return;
   uint now = GetTickCount();
   if(!force && now - g_panelLastMs < GPP_REFRESH_MS)
      return;
   g_panelLastMs = now;
   UpdateHeader();
   int n = GridCount();
   int shown = g_panelMin ? 0 : MathMin(n, GPP_ROWS);
   for(int c = 0; c < 7; c++)
      PShow("h" + IntegerToString(c), !g_panelMin);
   for(int r = 0; r < GPP_ROWS; r++)
     {
      bool vis = r < shown;
      g_rowMaster[r] = vis ? g_grids[r].master : 0;
      if(vis)
         FillRow(r, g_grids[r]);
      ShowRow(r, vis);
     }
   int y = InpPanelY + (g_panelMin ? 50 : GPP_TOP_H + shown * GPP_ROW_H + 4);
   bool more = !g_panelMin && n > GPP_ROWS;
   PSetText("more", more ? StringFormat("+%d more grid(s) not shown", n - GPP_ROWS) : "");
   ObjectSetInteger(0, GPP + "more", OBJPROP_YDISTANCE, y);
   if(more)
      y += 16;
   PSetText("status", g_status == "" ? (n == 0 ? "Waiting for a master order on any symbol" : "") : g_status);
   ObjectSetInteger(0, GPP + "status", OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, GPP + "bg", OBJPROP_YSIZE, y - InpPanelY + 22);
   ChartRedraw();
  }

bool Confirm(const string text)
  {
   if(!InpConfirm || MQLInfoInteger(MQL_TESTER))
      return true;
   return MessageBox(text, "GridPilot", MB_OKCANCEL | MB_ICONQUESTION) == IDOK;
  }

void RowAction(const int r, const string action)
  {
   ulong m = g_rowMaster[r];
   int i = FindGrid(m);
   if(m == 0 || i < 0)
      return;
   string who = StringFormat("%s %s grid #%I64u", g_grids[i].symbol, g_grids[i].dir > 0 ? "BUY" : "SELL", m);
   if(action == "pause")
      TogglePauseGrid(m);
   else
      if(action == "type")
         SwitchGridType(m);
      else
         if(action == "win" && Confirm("Close the profitable positions of the " + who + "?"))
            CloseGridProfitable(m);
         else
            if(action == "close" && Confirm("Close every position and order of the " + who + "?"))
               CloseGrid(m);
  }

void PanelOnClick(const string obj)
  {
   if(StringFind(obj, GPP) != 0)
      return;
   string name = StringSubstr(obj, StringLen(GPP));
   if(name == "pauseEA")
      TogglePauseEA();
   else
      if(name == "closeAll")
        {
         if(GridCount() > 0 && Confirm(StringFormat("Close all %d grid(s), including their masters?", GridCount())))
            CloseAllGrids("closed from the panel");
        }
      else
         if(name == "min")
            g_panelMin = !g_panelMin;
         else
            if(StringGetCharacter(name, 0) == 'r')
              {
               string parts[];
               if(StringSplit(StringSubstr(name, 1), '_', parts) == 2)
                 {
                  int r = (int)StringToInteger(parts[0]);
                  if(r >= 0 && r < GPP_ROWS)
                     RowAction(r, parts[1]);
                 }
              }
   ObjectSetInteger(0, obj, OBJPROP_STATE, false);
   PanelUpdate(true);
  }

//--- breakeven lines on every chart showing a grid's symbol ---------------

void BELinesOnChart(const long chart)
  {
   string sym = ChartSymbol(chart);
   for(int i = 0; i < GridCount(); i++)
     {
      if(g_grids[i].symbol != sym || g_grids[i].be <= 0)
         continue;
      string n = GPBE + IntegerToString((long)g_grids[i].master);
      if(ObjectFind(chart, n) < 0)
        {
         ObjectCreate(chart, n, OBJ_HLINE, 0, 0, g_grids[i].be);
         ObjectSetInteger(chart, n, OBJPROP_COLOR, InpBEColor);
         ObjectSetInteger(chart, n, OBJPROP_STYLE, STYLE_DASH);
         ObjectSetInteger(chart, n, OBJPROP_SELECTABLE, false);
         ObjectSetString(chart, n, OBJPROP_TOOLTIP, StringFormat("GridPilot breakeven #%I64u", g_grids[i].master));
        }
      else
         if(!SamePrice(sym, ObjectGetDouble(chart, n, OBJPROP_PRICE), g_grids[i].be))
            ObjectSetDouble(chart, n, OBJPROP_PRICE, g_grids[i].be);
     }
   for(int k = ObjectsTotal(chart, 0, OBJ_HLINE) - 1; k >= 0; k--)
     {
      string n = ObjectName(chart, k, 0, OBJ_HLINE);
      if(StringFind(n, GPBE) != 0)
         continue;
      int gi = FindGrid((ulong)StringToInteger(StringSubstr(n, StringLen(GPBE))));
      if(gi < 0 || g_grids[gi].symbol != sym)
         ObjectDelete(chart, n);
     }
  }

void UpdateBELines()
  {
   if(!InpBELines || (MQLInfoInteger(MQL_TESTER) && !MQLInfoInteger(MQL_VISUAL_MODE)))
      return;
   if(MQLInfoInteger(MQL_TESTER))
     {
      BELinesOnChart(ChartID());
      return;
     }
   for(long c = ChartFirst(); c >= 0; c = ChartNext(c))
      BELinesOnChart(c);
  }

void RemoveBELines()
  {
   if(MQLInfoInteger(MQL_TESTER))
     {
      ObjectsDeleteAll(0, GPBE);
      return;
     }
   for(long c = ChartFirst(); c >= 0; c = ChartNext(c))
      ObjectsDeleteAll(c, GPBE);
  }

#endif
