//+------------------------------------------------------------------+
//| Filters.mqh - Market Filters                                    |
//+------------------------------------------------------------------+
#property copyright "AI Trading System"
#property version   "1.00"

#include "Utils.mqh"

//+------------------------------------------------------------------+
//| News risk enumeration                                            |
//+------------------------------------------------------------------+
enum ENUM_NEWS_RISK
{
   NEWS_OK,
   NEWS_CAUTION,
   NEWS_BLOCK
};

//+------------------------------------------------------------------+
//| NY session mode                                                  |
//+------------------------------------------------------------------+
enum ENUM_NY_MODE
{
   NY_ALLOW,
   NY_CONDITIONAL,
   NY_BLOCK
};

//+------------------------------------------------------------------+
//| Session enumeration                                              |
//+------------------------------------------------------------------+
enum ENUM_SESSION
{
   SESSION_ASIA,
   SESSION_LONDON,
   SESSION_NY,
   SESSION_OTHER
};

//+------------------------------------------------------------------+
//| Filter result structure                                          |
//+------------------------------------------------------------------+
struct SFilterResult
{
   bool isAllowed;
   string reason;  // If blocked, reason
   ENUM_SESSION session;
   ENUM_NEWS_RISK newsRisk;
   double currentSpread;
   double atrM5;
};

//+------------------------------------------------------------------+
//| Market Filters class                                             |
//+------------------------------------------------------------------+
class CFilters
{
private:
   int m_handleATRM5;
   
   // Spread tracking
   double m_spreadHistory[];
   int m_spreadHistorySize;
   double m_spreadAvg;
   
   // ATR M5 tracking
   double m_atrM5History[];
   int m_atrM5HistorySize;
   double m_atrM5Avg;
   
   // Parameters
   double m_atrMinFactor;
   double m_spreadMaxFactor;
   ENUM_NEWS_RISK m_newsRiskInput;
   ENUM_NY_MODE m_nyMode;
   
   // Tester assumptions
   bool m_isTester;
   int m_inputSpreadPoints;
   int m_inputSpreadAvgPoints;
   
public:
   CFilters(double atrMinFactor = 0.60, 
            double spreadMaxFactor = 1.50,
            ENUM_NEWS_RISK newsRisk = NEWS_OK,
            ENUM_NY_MODE nyMode = NY_CONDITIONAL,
            int spreadPoints = 10,
            int spreadAvgPoints = 8)
   {
      m_atrMinFactor = atrMinFactor;
      m_spreadMaxFactor = spreadMaxFactor;
      m_newsRiskInput = newsRisk;
      m_nyMode = nyMode;
      m_inputSpreadPoints = spreadPoints;
      m_inputSpreadAvgPoints = spreadAvgPoints;
      
      m_handleATRM5 = INVALID_HANDLE;
      m_spreadHistorySize = 288; // ~1 day M5
      m_atrM5HistorySize = 288;
      m_spreadAvg = 0.0;
      m_atrM5Avg = 0.0;
      
      ArrayResize(m_spreadHistory, m_spreadHistorySize);
      ArrayResize(m_atrM5History, m_atrM5HistorySize);
      ArrayInitialize(m_spreadHistory, 0.0);
      ArrayInitialize(m_atrM5History, 0.0);
      
      m_isTester = MQLInfoInteger(MQL_TESTER);
   }
   
   ~CFilters()
   {
      if(m_handleATRM5 != INVALID_HANDLE) IndicatorRelease(m_handleATRM5);
   }
   
   bool Initialize()
   {
      m_handleATRM5 = iATR(_Symbol, PERIOD_M5, 14);
      if(m_handleATRM5 == INVALID_HANDLE)
      {
         LogError("Failed to create M5 ATR handle");
         return false;
      }
      return true;
   }
   
   ENUM_SESSION GetSession(datetime time)
   {
      MqlDateTime dt;
      TimeToStruct(TimeGMT(), dt);
      int hour = dt.hour;
      
      // Asia: 00:00-08:00 UTC
      if(hour >= 0 && hour < 8)
         return SESSION_ASIA;
      // London: 08:00-16:00 UTC
      else if(hour >= 8 && hour < 16)
         return SESSION_LONDON;
      // NY: 16:00-00:00 UTC
      else if(hour >= 16)
         return SESSION_NY;
      
      return SESSION_OTHER;
   }
   
   ENUM_NEWS_RISK GetNewsRisk()
   {
      // First check input parameter
      ENUM_NEWS_RISK risk = m_newsRiskInput;
      
      // Try to read from file (optional)
      string filename = "news_risk.json";
      int file = FileOpen(filename, FILE_READ|FILE_TXT|FILE_COMMON);
      if(file != INVALID_HANDLE)
      {
         string content = "";
         while(!FileIsEnding(file))
            content += FileReadString(file);
         FileClose(file);
         
         // Simple parsing
         if(StringFind(content, "\"risk\":\"BLOCK\"") >= 0)
            risk = NEWS_BLOCK;
         else if(StringFind(content, "\"risk\":\"CAUTION\"") >= 0)
            risk = NEWS_CAUTION;
         else if(StringFind(content, "\"risk\":\"OK\"") >= 0)
            risk = NEWS_OK;
      }
      
      return risk;
   }
   
   void UpdateSpread()
   {
      double spread = 0.0;
      
      if(m_isTester)
      {
         // Use input assumptions in tester
         spread = m_inputSpreadPoints * GetPoint();
         m_spreadAvg = m_inputSpreadAvgPoints * GetPoint();
      }
      else
      {
         // Real spread
         long spreadPoints = SymbolInfoInteger(_Symbol, SYMBOL_SPREAD);
         spread = spreadPoints * GetPoint();
         
         // Update rolling average
         ArrayCopy(m_spreadHistory, m_spreadHistory, 0, 1, m_spreadHistorySize - 1);
         m_spreadHistory[m_spreadHistorySize - 1] = spread;
         
         // Calculate average
         double sum = 0.0;
         int count = 0;
         for(int i = 0; i < m_spreadHistorySize; i++)
         {
            if(m_spreadHistory[i] > 0.0)
            {
               sum += m_spreadHistory[i];
               count++;
            }
         }
         if(count > 0)
            m_spreadAvg = sum / count;
         else
            m_spreadAvg = spread; // Fallback
      }
   }
   
   void UpdateATRM5()
   {
      double atr[];
      ArraySetAsSeries(atr, true);
      
      if(CopyBuffer(m_handleATRM5, 0, 1, m_atrM5HistorySize + 5, atr) >= m_atrM5HistorySize)
      {
         // Update history
         for(int i = 0; i < m_atrM5HistorySize; i++)
            m_atrM5History[i] = atr[i];
         
         // Calculate average
         double sum = 0.0;
         for(int i = 0; i < m_atrM5HistorySize; i++)
            sum += m_atrM5History[i];
         m_atrM5Avg = sum / m_atrM5HistorySize;
      }
   }
   
   SFilterResult CheckFilters()
   {
      SFilterResult result;
      ZeroMemory(result);
      
      UpdateSpread();
      UpdateATRM5();
      
      // Get current ATR M5
      double atr[];
      ArraySetAsSeries(atr, true);
      if(CopyBuffer(m_handleATRM5, 0, 1, 1, atr) < 1)
      {
         result.isAllowed = false;
         result.reason = "ATR data unavailable";
         return result;
      }
      result.atrM5 = atr[0];
      result.currentSpread = m_isTester ? (m_inputSpreadPoints * GetPoint()) : 
                            (SymbolInfoInteger(_Symbol, SYMBOL_SPREAD) * GetPoint());
      
      // Volatility filter
      if(m_atrM5Avg > 0.0 && result.atrM5 < m_atrMinFactor * m_atrM5Avg)
      {
         result.isAllowed = false;
         result.reason = "Low volatility (ATR < " + DoubleToString(m_atrMinFactor, 2) + "x avg)";
         return result;
      }
      
      // Spread filter
      if(m_spreadAvg > 0.0 && result.currentSpread > m_spreadMaxFactor * m_spreadAvg)
      {
         result.isAllowed = false;
         result.reason = "High spread (" + DoubleToString(result.currentSpread/GetPoint(), 1) + 
                        " > " + DoubleToString(m_spreadMaxFactor, 2) + "x avg)";
         return result;
      }
      
      // Session filter
      result.session = GetSession(TimeCurrent());
      if(result.session == SESSION_ASIA)
      {
         result.isAllowed = false;
         result.reason = "Asia session (blocked)";
         return result;
      }
      
      if(result.session == SESSION_NY)
      {
         if(m_nyMode == NY_BLOCK)
         {
            result.isAllowed = false;
            result.reason = "NY session (blocked)";
            return result;
         }
         // NY_CONDITIONAL and NY_ALLOW continue
      }
      
      // News risk filter
      result.newsRisk = GetNewsRisk();
      if(result.newsRisk == NEWS_BLOCK)
      {
         result.isAllowed = false;
         result.reason = "News risk: BLOCK";
         return result;
      }
      
      // All filters passed
      result.isAllowed = true;
      result.reason = "OK";
      return result;
   }
   
   string GetSessionString(ENUM_SESSION session)
   {
      switch(session)
      {
         case SESSION_ASIA: return "Asia";
         case SESSION_LONDON: return "London";
         case SESSION_NY: return "NY";
         default: return "Other";
      }
   }
   
   string GetNewsRiskString(ENUM_NEWS_RISK risk)
   {
      switch(risk)
      {
         case NEWS_OK: return "OK";
         case NEWS_CAUTION: return "CAUTION";
         case NEWS_BLOCK: return "BLOCK";
         default: return "UNKNOWN";
      }
   }
};

