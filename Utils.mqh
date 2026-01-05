//+------------------------------------------------------------------+
//| Utils.mqh - Utility functions for AI Trading System              |
//+------------------------------------------------------------------+
#property copyright "AI Trading System"
#property version   "1.00"

//+------------------------------------------------------------------+
//| Simple JSON builder (minimal, for feature vector)               |
//+------------------------------------------------------------------+
class CJsonBuilder
{
private:
   string m_json;
   
public:
   void Reset() { m_json = ""; }
   
   void AddString(string key, string value)
   {
      if(StringLen(m_json) > 0) m_json += ",";
      m_json += "\"" + key + "\":\"" + value + "\"";
   }
   
   void AddNumber(string key, double value)
   {
      if(StringLen(m_json) > 0) m_json += ",";
      m_json += "\"" + key + "\":" + DoubleToString(value, 4);
   }
   
   void AddBool(string key, bool value)
   {
      if(StringLen(m_json) > 0) m_json += ",";
      m_json += "\"" + key + "\":" + (value ? "true" : "false");
   }
   
   string GetJson() { return "{" + m_json + "}"; }
};

//+------------------------------------------------------------------+
//| Simple JSON parser (minimal, for AI response)                   |
//+------------------------------------------------------------------+
class CJsonParser
{
public:
   static double GetDouble(string json, string key)
   {
      string pattern = "\"" + key + "\":";
      int pos = StringFind(json, pattern);
      if(pos < 0) return 0.0;
      
      pos += StringLen(pattern);
      int end = pos;
      while(end < StringLen(json) && json[end] != ',' && json[end] != '}') end++;
      
      string value = StringSubstr(json, pos, end - pos);
      StringReplace(value, " ", "");
      return StringToDouble(value);
   }
   
   static bool GetBool(string json, string key)
   {
      string pattern = "\"" + key + "\":";
      int pos = StringFind(json, pattern);
      if(pos < 0) return false;
      
      pos += StringLen(pattern);
      int end = pos;
      while(end < StringLen(json) && json[end] != ',' && json[end] != '}') end++;
      
      string value = StringSubstr(json, pos, end - pos);
      StringReplace(value, " ", "");
      return (StringFind(value, "true") >= 0);
   }
   
   static string GetString(string json, string key)
   {
      string pattern = "\"" + key + "\":\"";
      int pos = StringFind(json, pattern);
      if(pos < 0) return "";
      
      pos += StringLen(pattern);
      int end = pos;
      while(end < StringLen(json) && json[end] != '"') end++;
      
      return StringSubstr(json, pos, end - pos);
   }
};

//+------------------------------------------------------------------+
//| Math helpers                                                     |
//+------------------------------------------------------------------+
double Normalize(double value, double min_val, double max_val)
{
   if(max_val == min_val) return 0.0;
   double normalized = (value - min_val) / (max_val - min_val);
   if(normalized < 0.0) return 0.0;
   if(normalized > 1.0) return 1.0;
   return normalized;
}

double Clamp(double value, double min_val, double max_val)
{
   if(value < min_val) return min_val;
   if(value > max_val) return max_val;
   return value;
}

//+------------------------------------------------------------------+
//| Bar detector - checks if new closed bar appeared                |
//+------------------------------------------------------------------+
bool IsNewClosedBar(datetime &lastBarTime, datetime currentBarTime)
{
   if(currentBarTime != lastBarTime)
   {
      lastBarTime = currentBarTime;
      return true;
   }
   return false;
}

//+------------------------------------------------------------------+
//| Get point value for symbol                                      |
//+------------------------------------------------------------------+
double GetPoint()
{
   return SymbolInfoDouble(_Symbol, SYMBOL_POINT);
}

//+------------------------------------------------------------------+
//| Convert points to pips (for display)                            |
//+------------------------------------------------------------------+
int PointsToPips(double points)
{
   int digits = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
   if(digits == 3 || digits == 5) return (int)(points / 10.0);
   return (int)points;
}

//+------------------------------------------------------------------+
//| Logging helper                                                   |
//+------------------------------------------------------------------+
void LogInfo(string message)
{
   Print("[AI_System] ", message);
}

void LogError(string message)
{
   Print("[AI_System ERROR] ", message);
}

