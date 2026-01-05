//+------------------------------------------------------------------+
//| AIGate.mqh - AI Decision Gate                                    |
//+------------------------------------------------------------------+
#property copyright "AI Trading System"
#property version   "1.00"

#include "Utils.mqh"
#include "ContextH4.mqh"
#include "Filters.mqh"

//+------------------------------------------------------------------+
//| AI Mode                                                          |
//+------------------------------------------------------------------+
enum ENUM_AI_MODE
{
   AI_MODE_FILE,           // Real file-based AI
   AI_MODE_STUB            // Deterministic stub for tester/history
};

//+------------------------------------------------------------------+
//| AI Response structure                                            |
//+------------------------------------------------------------------+
struct SAIResponse
{
   double confidence;      // 0.0 .. 1.0
   bool allowTrade;
   double recommendedSL_ATR;
   double recommendedTP_ATR;
   bool isValid;
};

//+------------------------------------------------------------------+
//| AI Decision Gate class                                           |
//+------------------------------------------------------------------+
class CAIGate
{
private:
   ENUM_AI_MODE m_mode;
   double m_confidenceMin;
   int m_pollingIntervalMs;
   int m_timeoutSec;
   int m_requestCounter;
   
public:
   CAIGate(ENUM_AI_MODE mode = AI_MODE_STUB,
           double confidenceMin = 0.60,
           int pollingIntervalMs = 100,
           int timeoutSec = 3)
   {
      m_mode = mode;
      m_confidenceMin = confidenceMin;
      m_pollingIntervalMs = pollingIntervalMs;
      m_timeoutSec = timeoutSec;
      m_requestCounter = 0;
   }
   
   string BuildFeatureJson(const SH4Context &h4Context, 
                           const SFilterResult &filterResult,
                           const SEntryResult &entryResult)
   {
      CJsonBuilder json;
      json.Reset();
      
      // H4 data
      string trendStr = (h4Context.regime == REGIME_TREND_UP) ? "up" : 
                       (h4Context.regime == REGIME_TREND_DOWN) ? "down" : "range";
      json.AddString("h4_trend", trendStr);
      json.AddNumber("h4_bias", h4Context.bias);
      json.AddNumber("atr_h4", h4Context.atr);
      
      // M5 data
      json.AddNumber("atr_m5", filterResult.atrM5);
      json.AddNumber("ema_distance", MathAbs(h4Context.ema50 - h4Context.ema200));
      
      // Get RSI for feature
      int rsiHandle = iRSI(_Symbol, PERIOD_M5, 14, PRICE_CLOSE);
      double rsi[];
      ArraySetAsSeries(rsi, true);
      if(CopyBuffer(rsiHandle, 0, 1, 1, rsi) >= 1)
         json.AddNumber("rsi", rsi[0]);
      else
         json.AddNumber("rsi", 50.0);
      IndicatorRelease(rsiHandle);
      
      // Session
      string sessionStr = "Other";
      switch(filterResult.session)
      {
         case SESSION_ASIA: sessionStr = "Asia"; break;
         case SESSION_LONDON: sessionStr = "London"; break;
         case SESSION_NY: sessionStr = "NY"; break;
      }
      json.AddString("session", sessionStr);
      
      // Spread
      json.AddNumber("spread", filterResult.currentSpread);
      
      // News risk
      string newsStr = "OK";
      switch(filterResult.newsRisk)
      {
         case NEWS_OK: newsStr = "OK"; break;
         case NEWS_CAUTION: newsStr = "CAUTION"; break;
         case NEWS_BLOCK: newsStr = "BLOCK"; break;
      }
      json.AddString("news_risk", newsStr);
      
      return json.GetJson();
   }
   
   string GenerateRequestId()
   {
      datetime barTime = iTime(_Symbol, PERIOD_M5, 1);
      m_requestCounter++;
      return _Symbol + "_" + TimeToString(barTime, TIME_DATE|TIME_SECONDS) + "_" + 
             IntegerToString(m_requestCounter);
   }
   
   bool WriteRequest(string requestId, string featureJson)
   {
      string filename = "ai_req_" + requestId + ".json";
      int file = FileOpen(filename, FILE_WRITE|FILE_TXT|FILE_COMMON);
      if(file == INVALID_HANDLE)
      {
         LogError("Failed to open request file: " + filename);
         return false;
      }
      
      FileWriteString(file, featureJson);
      FileClose(file);
      return true;
   }
   
   SAIResponse ReadResponse(string requestId)
   {
      SAIResponse response;
      ZeroMemory(response);
      response.isValid = false;
      
      string filename = "ai_resp_" + requestId + ".json";
      
      int file = FileOpen(filename, FILE_READ|FILE_TXT|FILE_COMMON);
      if(file == INVALID_HANDLE)
         return response;
      
      string content = "";
      while(!FileIsEnding(file))
         content += FileReadString(file);
      FileClose(file);
      
      if(StringLen(content) == 0)
         return response;
      
      // Parse JSON response
      response.confidence = CJsonParser::GetDouble(content, "confidence");
      response.allowTrade = CJsonParser::GetBool(content, "allow_trade");
      response.recommendedSL_ATR = CJsonParser::GetDouble(content, "recommended_sl_atr");
      response.recommendedTP_ATR = CJsonParser::GetDouble(content, "recommended_tp_atr");
      response.isValid = true;
      
      return response;
   }
   
   SAIResponse PollForResponse(string requestId)
   {
      SAIResponse response;
      ZeroMemory(response);
      response.isValid = false;
      
      int maxAttempts = (m_timeoutSec * 1000) / m_pollingIntervalMs;
      int attempts = 0;
      
      while(attempts < maxAttempts)
      {
         response = ReadResponse(requestId);
         if(response.isValid)
            return response;
         
         Sleep(m_pollingIntervalMs);
         attempts++;
      }
      
      // Timeout
      LogInfo("AI response timeout for request: " + requestId);
      return response;
   }
   
   SAIResponse GetStubResponse(const SH4Context &h4Context, 
                               const SFilterResult &filterResult,
                               const SEntryResult &entryResult)
   {
      SAIResponse response;
      ZeroMemory(response);
      
      // Deterministic scoring based on features
      double score = 0.0;
      
      // H4 bias contributes
      score += 0.3 * h4Context.bias;
      
      // ATR regime (normalized)
      double atrNorm = (filterResult.atrM5 > 0 && h4Context.atr > 0) ? 
                       (filterResult.atrM5 / h4Context.atr) : 1.0;
      score += 0.2 * Clamp(atrNorm, 0.0, 2.0) / 2.0;
      
      // News risk
      if(filterResult.newsRisk == NEWS_OK)
         score += 0.2;
      else if(filterResult.newsRisk == NEWS_CAUTION)
         score += 0.1;
      
      // Session
      if(filterResult.session == SESSION_LONDON)
         score += 0.15;
      else if(filterResult.session == SESSION_NY)
         score += 0.1;
      
      // Spread (lower is better)
      double spreadNorm = 1.0;
      if(filterResult.currentSpread > 0)
      {
         // Assume normal spread ~10 points, penalize if >20
         double normalSpread = 10.0 * GetPoint();
         spreadNorm = Clamp(normalSpread / filterResult.currentSpread, 0.0, 1.0);
      }
      score += 0.15 * spreadNorm;
      
      response.confidence = Clamp(score, 0.0, 1.0);
      response.allowTrade = (response.confidence >= m_confidenceMin);
      response.recommendedSL_ATR = 1.2;
      response.recommendedTP_ATR = 2.3;
      response.isValid = true;
      
      return response;
   }
   
   SAIResponse ProcessRequest(const SH4Context &h4Context,
                              const SFilterResult &filterResult,
                              const SEntryResult &entryResult)
   {
      if(m_mode == AI_MODE_STUB)
      {
         return GetStubResponse(h4Context, filterResult, entryResult);
      }
      
      // File-based mode
      string featureJson = BuildFeatureJson(h4Context, filterResult, entryResult);
      string requestId = GenerateRequestId();
      
      if(!WriteRequest(requestId, featureJson))
      {
         LogError("Failed to write AI request");
         SAIResponse error;
         ZeroMemory(error);
         error.isValid = false;
         return error;
      }
      
      SAIResponse response = PollForResponse(requestId);
      
      // Cleanup files (optional, can be done periodically)
      // FileDelete("ai_req_" + requestId + ".json", FILE_COMMON);
      // FileDelete("ai_resp_" + requestId + ".json", FILE_COMMON);
      
      return response;
   }
   
   bool IsTradeAllowed(const SAIResponse &aiResponse)
   {
      if(!aiResponse.isValid)
         return false;
      
      if(!aiResponse.allowTrade)
         return false;
      
      if(aiResponse.confidence < m_confidenceMin)
         return false;
      
      return true;
   }
};

