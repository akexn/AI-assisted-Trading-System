//+------------------------------------------------------------------+
//| Visualization.mqh - Visualization and Alerts                     |
//+------------------------------------------------------------------+
#property copyright "AI Trading System"
#property version   "1.00"

#include "ContextH4.mqh"
#include "Filters.mqh"
#include "AIGate.mqh"
#include "EntryM5.mqh"

//+------------------------------------------------------------------+
//| Alert type                                                        |
//+------------------------------------------------------------------+
enum ENUM_ALERT_TYPE
{
   ALERT_NONE,
   ALERT_POPUP,
   ALERT_PUSH,
   ALERT_SOUND,
   ALERT_ALL
};

//+------------------------------------------------------------------+
//| Visualization class                                              |
//+------------------------------------------------------------------+
class CVisualization
{
private:
   string m_indicatorName;
   bool m_showInfoPanel;
   bool m_showSLTP;
   ENUM_ALERT_TYPE m_alertType;
   bool m_alertsEnabled;
   
   // Info panel labels
   string m_labelPrefix;
   int m_panelX;
   int m_panelY;
   
   datetime m_lastSignalBarTime;
   
public:
   CVisualization(string indicatorName = "AI_System",
                  bool showInfoPanel = true,
                  bool showSLTP = false,
                  ENUM_ALERT_TYPE alertType = ALERT_ALL,
                  bool alertsEnabled = true)
   {
      m_indicatorName = indicatorName;
      m_showInfoPanel = showInfoPanel;
      m_showSLTP = showSLTP;
      m_alertType = alertType;
      m_alertsEnabled = alertsEnabled;
      m_labelPrefix = m_indicatorName + "_Label_";
      m_panelX = 10;
      m_panelY = 30;
      m_lastSignalBarTime = 0;
   }
   
   void Initialize()
   {
      if(m_showInfoPanel)
         CreateInfoPanel();
   }
   
   void Deinitialize()
   {
      DeleteInfoPanel();
   }
   
   void CreateInfoPanel()
   {
      DeleteInfoPanel(); // Cleanup first
      
      int yOffset = 0;
      int lineHeight = 20;
      
      CreateLabel("H4Trend", "H4 Trend: -", m_panelX, m_panelY + yOffset);
      yOffset += lineHeight;
      CreateLabel("H4Bias", "H4 Bias: -", m_panelX, m_panelY + yOffset);
      yOffset += lineHeight;
      CreateLabel("Session", "Session: -", m_panelX, m_panelY + yOffset);
      yOffset += lineHeight;
      CreateLabel("NewsRisk", "News Risk: -", m_panelX, m_panelY + yOffset);
      yOffset += lineHeight;
      CreateLabel("AIConfidence", "AI Confidence: -", m_panelX, m_panelY + yOffset);
      yOffset += lineHeight;
      CreateLabel("LastSignal", "Last Signal: -", m_panelX, m_panelY + yOffset);
   }
   
   void DeleteInfoPanel()
   {
      ObjectsDeleteAll(0, m_labelPrefix);
   }
   
   void CreateLabel(string suffix, string text, int x, int y)
   {
      string name = m_labelPrefix + suffix;
      ObjectCreate(0, name, OBJ_LABEL, 0, 0, 0);
      ObjectSetInteger(0, name, OBJPROP_XDISTANCE, x);
      ObjectSetInteger(0, name, OBJPROP_YDISTANCE, y);
      ObjectSetInteger(0, name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetString(0, name, OBJPROP_TEXT, text);
      ObjectSetString(0, name, OBJPROP_FONT, "Arial");
      ObjectSetInteger(0, name, OBJPROP_FONTSIZE, 9);
      ObjectSetInteger(0, name, OBJPROP_COLOR, clrWhite);
   }
   
   void UpdateLabel(string suffix, string text)
   {
      string name = m_labelPrefix + suffix;
      if(ObjectFind(0, name) >= 0)
         ObjectSetString(0, name, OBJPROP_TEXT, text);
   }
   
   void UpdateInfoPanel(const SH4Context &h4Context,
                       const SFilterResult &filterResult,
                       const SAIResponse &aiResponse,
                       const SEntryResult &entryResult)
   {
      if(!m_showInfoPanel) return;
      
      // Get regime string
      string regimeStr = "UNKNOWN";
      switch(h4Context.regime)
      {
         case REGIME_TREND_UP: regimeStr = "UP"; break;
         case REGIME_TREND_DOWN: regimeStr = "DOWN"; break;
         case REGIME_RANGE: regimeStr = "RANGE"; break;
      }
      
      UpdateLabel("H4Trend", "H4 Trend: " + regimeStr);
      UpdateLabel("H4Bias", "H4 Bias: " + DoubleToString(h4Context.bias, 2));
      
      // Get session string
      string sessionStr = "Other";
      switch(filterResult.session)
      {
         case SESSION_ASIA: sessionStr = "Asia"; break;
         case SESSION_LONDON: sessionStr = "London"; break;
         case SESSION_NY: sessionStr = "NY"; break;
      }
      
      UpdateLabel("Session", "Session: " + sessionStr + " (UTC)");
      
      // Get news risk string
      string newsStr = "OK";
      switch(filterResult.newsRisk)
      {
         case NEWS_OK: newsStr = "OK"; break;
         case NEWS_CAUTION: newsStr = "CAUTION"; break;
         case NEWS_BLOCK: newsStr = "BLOCK"; break;
      }
      
      UpdateLabel("NewsRisk", "News Risk: " + newsStr);
      
      if(aiResponse.isValid)
         UpdateLabel("AIConfidence", "AI Confidence: " + DoubleToString(aiResponse.confidence, 2));
      else
         UpdateLabel("AIConfidence", "AI Confidence: N/A");
      
      string signalStr = "None";
      if(entryResult.signal == ENTRY_BUY)
         signalStr = "BUY";
      else if(entryResult.signal == ENTRY_SELL)
         signalStr = "SELL";
      UpdateLabel("LastSignal", "Last Signal: " + signalStr);
   }
   
   void DrawSignal(int shift, ENUM_ENTRY_SIGNAL signal, double price)
   {
      datetime barTime = iTime(_Symbol, PERIOD_M5, shift);
      
      if(signal == ENTRY_BUY)
      {
         string name = m_indicatorName + "_BUY_" + TimeToString(barTime);
         ObjectCreate(0, name, OBJ_ARROW_UP, 0, barTime, price);
         ObjectSetInteger(0, name, OBJPROP_COLOR, clrLime);
         ObjectSetInteger(0, name, OBJPROP_WIDTH, 2);
         ObjectSetInteger(0, name, OBJPROP_ARROWCODE, 233);
      }
      else if(signal == ENTRY_SELL)
      {
         string name = m_indicatorName + "_SELL_" + TimeToString(barTime);
         ObjectCreate(0, name, OBJ_ARROW_DOWN, 0, barTime, price);
         ObjectSetInteger(0, name, OBJPROP_COLOR, clrRed);
         ObjectSetInteger(0, name, OBJPROP_WIDTH, 2);
         ObjectSetInteger(0, name, OBJPROP_ARROWCODE, 234);
      }
   }
   
   void DrawSLTP(int shift, double entryPrice, double sl, double tp)
   {
      if(!m_showSLTP) return;
      
      datetime barTime = iTime(_Symbol, PERIOD_M5, shift);
      
      // Draw horizontal lines for SL and TP
      string slName = m_indicatorName + "_SL_" + TimeToString(barTime);
      string tpName = m_indicatorName + "_TP_" + TimeToString(barTime);
      
      ObjectCreate(0, slName, OBJ_HLINE, 0, 0, sl);
      ObjectSetInteger(0, slName, OBJPROP_COLOR, clrOrange);
      ObjectSetInteger(0, slName, OBJPROP_STYLE, STYLE_DOT);
      ObjectSetInteger(0, slName, OBJPROP_WIDTH, 1);
      
      ObjectCreate(0, tpName, OBJ_HLINE, 0, 0, tp);
      ObjectSetInteger(0, tpName, OBJPROP_COLOR, clrAqua);
      ObjectSetInteger(0, tpName, OBJPROP_STYLE, STYLE_DOT);
      ObjectSetInteger(0, tpName, OBJPROP_WIDTH, 1);
   }
   
   void SendAlert(ENUM_ENTRY_SIGNAL signal,
                 const SH4Context &h4Context,
                 const SAIResponse &aiResponse,
                 double slPoints,
                 double tpPoints)
   {
      if(!m_alertsEnabled) return;
      
      datetime barTime = iTime(_Symbol, PERIOD_M5, 1);
      if(barTime == m_lastSignalBarTime) return; // Prevent duplicate alerts
      m_lastSignalBarTime = barTime;
      
      string signalStr = (signal == ENTRY_BUY) ? "BUY" : "SELL";
      string h4TrendStr = (h4Context.regime == REGIME_TREND_UP) ? "UP" : 
                         (h4Context.regime == REGIME_TREND_DOWN) ? "DOWN" : "RANGE";
      string aiConfStr = aiResponse.isValid ? DoubleToString(aiResponse.confidence, 2) : "N/A";
      
      int slPips = PointsToPips(slPoints);
      int tpPips = PointsToPips(tpPoints);
      
      string message = StringFormat("%s M5 %s | H4 %s | AI %s | SL %dp | TP %dp",
                                    _Symbol, signalStr, h4TrendStr, aiConfStr, slPips, tpPips);
      
      if(m_alertType == ALERT_POPUP || m_alertType == ALERT_ALL)
         Alert(message);
      
      if(m_alertType == ALERT_PUSH || m_alertType == ALERT_ALL)
         SendNotification(message);
      
      if(m_alertType == ALERT_SOUND || m_alertType == ALERT_ALL)
         PlaySound("alert.wav");
   }
};

