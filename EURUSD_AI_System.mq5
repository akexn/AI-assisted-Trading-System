//+------------------------------------------------------------------+
//| EURUSD_AI_System.mq5                                             |
//| AI-assisted Trading System Indicator                             |
//+------------------------------------------------------------------+
#property copyright "AI Trading System"
#property version   "1.00"
#property indicator_chart_window
#property indicator_buffers 2
#property indicator_plots   2

//--- BUY signals
#property indicator_label1  "BUY"
#property indicator_type1   DRAW_ARROW
#property indicator_color1  clrLime
#property indicator_style1  STYLE_SOLID
#property indicator_width1  2

//--- SELL signals
#property indicator_label2  "SELL"
#property indicator_type2   DRAW_ARROW
#property indicator_color2  clrRed
#property indicator_style2  STYLE_SOLID
#property indicator_width2  2

//+------------------------------------------------------------------+
//| Includes                                                         |
//+------------------------------------------------------------------+
#include "Utils.mqh"
#include "ContextH4.mqh"
#include "Filters.mqh"
#include "EntryM5.mqh"
#include "AIGate.mqh"
#include "Visualization.mqh"

//+------------------------------------------------------------------+
//| Input parameters                                                 |
//+------------------------------------------------------------------+
// H4 Context
input double InpH4BiasMin = 0.60;              // H4 Bias Minimum
input int    InpATRSMAPeriod = 50;             // ATR SMA Period (H4)

// Market Filters
input double InpATRMinFactor = 0.60;           // ATR M5 Min Factor
input double InpSpreadMaxFactor = 1.50;       // Spread Max Factor
input ENUM_NEWS_RISK InpNewsRisk = NEWS_OK;    // News Risk
input ENUM_NY_MODE InpNYMode = NY_CONDITIONAL; // NY Session Mode
input int    InpSpreadPoints = 10;             // Spread Points (Tester)
input int    InpSpreadAvgPoints = 8;           // Spread Avg Points (Tester)

// M5 Entry
input double InpPullbackATRFactor = 0.5;       // Pullback ATR Factor
input int    InpRSILookback = 10;              // RSI Lookback
input double InpCandleBodyMinPct = 0.5;        // Candle Body Min %

// AI Gate
input ENUM_AI_MODE InpAIMode = AI_MODE_STUB;   // AI Mode
input double InpAIConfidenceMin = 0.60;         // AI Confidence Minimum
input int    InpPollingIntervalMs = 100;       // Polling Interval (ms)
input int    InpAITimeoutSec = 3;              // AI Timeout (sec)

// Visualization
input bool   InpShowInfoPanel = true;          // Show Info Panel
input bool   InpShowSLTP = false;              // Show SL/TP Lines
input ENUM_ALERT_TYPE InpAlertType = ALERT_ALL; // Alert Type
input bool   InpAlertsEnabled = true;          // Alerts Enabled

//+------------------------------------------------------------------+
//| Indicator buffers                                                |
//+------------------------------------------------------------------+
double BuyBuffer[];
double SellBuffer[];

//+------------------------------------------------------------------+
//| Global objects                                                    |
//+------------------------------------------------------------------+
CContextH4* g_contextH4 = NULL;
CFilters* g_filters = NULL;
CEntryM5* g_entryM5 = NULL;
CAIGate* g_aiGate = NULL;
CVisualization* g_visualization = NULL;

//+------------------------------------------------------------------+
//| State tracking (anti-repaint protection)                         |
//+------------------------------------------------------------------+
datetime g_lastClosedBarTime = 0;    // Last processed closed M5 bar
datetime g_lastSignalBarTime = 0;   // Last bar with signal (prevents duplicates)

//+------------------------------------------------------------------+
//| Custom indicator initialization function                         |
//+------------------------------------------------------------------+
int OnInit()
{
   // Set indicator buffers
   SetIndexBuffer(0, BuyBuffer, INDICATOR_DATA);
   SetIndexBuffer(1, SellBuffer, INDICATOR_DATA);
   
   // Set arrow codes
   PlotIndexSetInteger(0, PLOT_ARROW, 233);
   PlotIndexSetInteger(1, PLOT_ARROW, 234);
   
   // Initialize arrays
   ArraySetAsSeries(BuyBuffer, true);
   ArraySetAsSeries(SellBuffer, true);
   ArrayInitialize(BuyBuffer, EMPTY_VALUE);
   ArrayInitialize(SellBuffer, EMPTY_VALUE);
   
   // Create modules
   g_contextH4 = new CContextH4(InpH4BiasMin, InpATRSMAPeriod);
   g_filters = new CFilters(InpATRMinFactor, InpSpreadMaxFactor, 
                            InpNewsRisk, InpNYMode,
                            InpSpreadPoints, InpSpreadAvgPoints);
   g_entryM5 = new CEntryM5(InpPullbackATRFactor, InpRSILookback, InpCandleBodyMinPct);
   g_aiGate = new CAIGate(InpAIMode, InpAIConfidenceMin, 
                         InpPollingIntervalMs, InpAITimeoutSec);
   g_visualization = new CVisualization("AI_System", InpShowInfoPanel, 
                                       InpShowSLTP, InpAlertType, InpAlertsEnabled);
   
   // Initialize modules
   if(!g_contextH4.Initialize())
   {
      LogError("Failed to initialize H4 Context");
      return INIT_FAILED;
   }
   
   if(!g_filters.Initialize())
   {
      LogError("Failed to initialize Filters");
      return INIT_FAILED;
   }
   
   if(!g_entryM5.Initialize())
   {
      LogError("Failed to initialize M5 Entry");
      return INIT_FAILED;
   }
   
   g_visualization.Initialize();
   
   LogInfo("AI Trading System initialized");
   return INIT_SUCCEEDED;
}

//+------------------------------------------------------------------+
//| Custom indicator deinitialization function                       |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   if(g_visualization != NULL)
   {
      g_visualization.Deinitialize();
      delete g_visualization;
   }
   
   if(g_aiGate != NULL) delete g_aiGate;
   if(g_entryM5 != NULL) delete g_entryM5;
   if(g_filters != NULL) delete g_filters;
   if(g_contextH4 != NULL) delete g_contextH4;
   
   ObjectsDeleteAll(0, "AI_System_");
   LogInfo("AI Trading System deinitialized");
}

//+------------------------------------------------------------------+
//| Custom indicator iteration function                              |
//+------------------------------------------------------------------+
int OnCalculate(const int rates_total,
                const int prev_calculated,
                const datetime &time[],
                const double &open[],
                const double &high[],
                const double &low[],
                const double &close[],
                const long &tick_volume[],
                const long &volume[],
                const int &spread[])
{
   ArraySetAsSeries(time, true);
   ArraySetAsSeries(open, true);
   ArraySetAsSeries(high, true);
   ArraySetAsSeries(low, true);
   ArraySetAsSeries(close, true);
   
   // Minimum bars required
   if(rates_total < 300) return 0;
   
   // CRITICAL: All decisions on closed bars only (shift=1 = last closed bar)
   // Never use shift=0 (current forming bar) for signal generation
   int closedBarShift = 1;
   
   // Detect new closed M5 bar
   if(closedBarShift >= ArraySize(time)) return prev_calculated;
   datetime currentBarTime = time[closedBarShift];
   bool isNewBar = IsNewClosedBar(g_lastClosedBarTime, currentBarTime);
   
   // Only process on new closed bar (anti-repaint)
   if(!isNewBar && prev_calculated > 0)
   {
      // Update visualization only (no signal processing)
      if(g_visualization != NULL && InpShowInfoPanel)
      {
         // Use cached context (already calculated)
         SH4Context h4Ctx = g_contextH4.GetContext();
         SFilterResult filterRes = g_filters.CheckFilters();
         SAIResponse aiResp;
         ZeroMemory(aiResp);
         SEntryResult entryRes;
         ZeroMemory(entryRes);
         g_visualization.UpdateInfoPanel(h4Ctx, filterRes, aiResp, entryRes);
      }
      return rates_total;
   }
   
   // Safety check: ensure all modules are initialized
   if(g_contextH4 == NULL || g_filters == NULL || g_entryM5 == NULL || 
      g_aiGate == NULL || g_visualization == NULL)
   {
      LogError("Modules not initialized");
      return prev_calculated;
   }
   
   // Update H4 context
   if(!g_contextH4.Update())
   {
      LogError("Failed to update H4 context");
      return prev_calculated;
   }
   
   SH4Context h4Context = g_contextH4.GetContext();
   
   // Check market filters
   SFilterResult filterResult = g_filters.CheckFilters();
   
   // Check M5 entry
   SEntryResult entryResult = g_entryM5.CheckEntry(h4Context);
   
   // Initialize buffers if needed
   if(ArraySize(BuyBuffer) < rates_total)
   {
      ArrayResize(BuyBuffer, rates_total);
      ArrayResize(SellBuffer, rates_total);
      ArrayInitialize(BuyBuffer, EMPTY_VALUE);
      ArrayInitialize(SellBuffer, EMPTY_VALUE);
   }
   
   // Clear current closed bar signals (shift=1 = last closed bar)
   // This ensures no repaint - signal is set only once per closed bar
   int signalShift = closedBarShift;
   if(signalShift < ArraySize(BuyBuffer) && signalShift < ArraySize(SellBuffer))
   {
      BuyBuffer[signalShift] = EMPTY_VALUE;
      SellBuffer[signalShift] = EMPTY_VALUE;
   }
   
   // Process signal only if all gates pass
   bool allGatesOK = h4Context.isTradeAllowed && 
                     filterResult.isAllowed && 
                     entryResult.isValid;
   
   if(allGatesOK)
   {
      // Check AI gate
      SAIResponse aiResponse = g_aiGate.ProcessRequest(h4Context, filterResult, entryResult);
      
      if(g_aiGate.IsTradeAllowed(aiResponse))
      {
         // CRITICAL: Prevent duplicate signals on same bar
         // This ensures 1 signal = 1 event, even on history recalculation
         if(currentBarTime != g_lastSignalBarTime)
         {
            g_lastSignalBarTime = currentBarTime;
            
            // Draw signal on buffer (shift=1 = last closed bar, NO REPAINT)
            if(entryResult.signal == ENTRY_BUY && signalShift < ArraySize(BuyBuffer) && signalShift < ArraySize(low))
            {
               BuyBuffer[signalShift] = low[signalShift] - 10 * GetPoint(); // Arrow below bar
            }
            else if(entryResult.signal == ENTRY_SELL && signalShift < ArraySize(SellBuffer) && signalShift < ArraySize(high))
            {
               SellBuffer[signalShift] = high[signalShift] + 10 * GetPoint(); // Arrow above bar
            }
            
            // Draw visualization objects (on closed bar, no repaint)
            if(g_visualization != NULL)
            {
               g_visualization.DrawSignal(signalShift, entryResult.signal, close[signalShift]);
               
               // Use AI-recommended SL/TP if available, otherwise use entry engine defaults
               double sl = entryResult.recommendedSL;
               double tp = entryResult.recommendedTP;
               if(aiResponse.isValid && aiResponse.recommendedSL_ATR > 0)
               {
                  int atrHandle = iATR(_Symbol, PERIOD_M5, 14);
                  double atr[];
                  ArraySetAsSeries(atr, true);
                  if(CopyBuffer(atrHandle, 0, 1, 1, atr) >= 1)
                  {
                     if(entryResult.signal == ENTRY_BUY)
                     {
                        sl = entryResult.entryPrice - aiResponse.recommendedSL_ATR * atr[0];
                        tp = entryResult.entryPrice + aiResponse.recommendedTP_ATR * atr[0];
                     }
                     else
                     {
                        sl = entryResult.entryPrice + aiResponse.recommendedSL_ATR * atr[0];
                        tp = entryResult.entryPrice - aiResponse.recommendedTP_ATR * atr[0];
                     }
                  }
                  IndicatorRelease(atrHandle);
               }
               
               g_visualization.DrawSLTP(signalShift, entryResult.entryPrice, sl, tp);
               
               // Calculate SL/TP in points for alert
               double slPoints = MathAbs(entryResult.entryPrice - sl) / GetPoint();
               double tpPoints = MathAbs(tp - entryResult.entryPrice) / GetPoint();
               
               g_visualization.SendAlert(entryResult.signal, h4Context, aiResponse, slPoints, tpPoints);
            }
         }
      }
   }
   
   // Update info panel
   if(g_visualization != NULL && InpShowInfoPanel)
   {
      SAIResponse aiResp = g_aiGate.ProcessRequest(h4Context, filterResult, entryResult);
      g_visualization.UpdateInfoPanel(h4Context, filterResult, aiResp, entryResult);
   }
   
   return rates_total;
}

