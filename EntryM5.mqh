//+------------------------------------------------------------------+
//| EntryM5.mqh - M5 Entry Engine                                    |
//+------------------------------------------------------------------+
#property copyright "AI Trading System"
#property version   "1.00"

#include "Utils.mqh"
#include "ContextH4.mqh"

//+------------------------------------------------------------------+
//| Entry signal type                                                |
//+------------------------------------------------------------------+
enum ENUM_ENTRY_SIGNAL
{
   ENTRY_NONE,
   ENTRY_BUY,
   ENTRY_SELL
};

//+------------------------------------------------------------------+
//| Entry result structure                                           |
//+------------------------------------------------------------------+
struct SEntryResult
{
   ENUM_ENTRY_SIGNAL signal;
   bool isValid;
   double entryPrice;
   double recommendedSL;
   double recommendedTP;
};

//+------------------------------------------------------------------+
//| M5 Entry Engine class                                            |
//+------------------------------------------------------------------+
class CEntryM5
{
private:
   int m_handleEMA20;
   int m_handleEMA50;
   int m_handleRSI;
   int m_handleATR;
   
   // Parameters
   double m_pullbackATRFactor;  // Distance to EMA in ATR units
   int m_rsiLookback;           // Bars to check RSI history
   double m_candleBodyMinPct;   // Min body % of range
   
public:
   CEntryM5(double pullbackATRFactor = 0.5, 
            int rsiLookback = 10,
            double candleBodyMinPct = 0.5)
   {
      m_pullbackATRFactor = pullbackATRFactor;
      m_rsiLookback = rsiLookback;
      m_candleBodyMinPct = candleBodyMinPct;
      
      m_handleEMA20 = INVALID_HANDLE;
      m_handleEMA50 = INVALID_HANDLE;
      m_handleRSI = INVALID_HANDLE;
      m_handleATR = INVALID_HANDLE;
   }
   
   ~CEntryM5()
   {
      if(m_handleEMA20 != INVALID_HANDLE) IndicatorRelease(m_handleEMA20);
      if(m_handleEMA50 != INVALID_HANDLE) IndicatorRelease(m_handleEMA50);
      if(m_handleRSI != INVALID_HANDLE) IndicatorRelease(m_handleRSI);
      if(m_handleATR != INVALID_HANDLE) IndicatorRelease(m_handleATR);
   }
   
   bool Initialize()
   {
      m_handleEMA20 = iMA(_Symbol, PERIOD_M5, 20, 0, MODE_EMA, PRICE_CLOSE);
      m_handleEMA50 = iMA(_Symbol, PERIOD_M5, 50, 0, MODE_EMA, PRICE_CLOSE);
      m_handleRSI = iRSI(_Symbol, PERIOD_M5, 14, PRICE_CLOSE);
      m_handleATR = iATR(_Symbol, PERIOD_M5, 14);
      
      if(m_handleEMA20 == INVALID_HANDLE || 
         m_handleEMA50 == INVALID_HANDLE ||
         m_handleRSI == INVALID_HANDLE ||
         m_handleATR == INVALID_HANDLE)
      {
         LogError("Failed to create M5 indicator handles");
         return false;
      }
      return true;
   }
   
   SEntryResult CheckEntry(const SH4Context &h4Context)
   {
      SEntryResult result;
      ZeroMemory(result);
      result.signal = ENTRY_NONE;
      result.isValid = false;
      
      // H4 must allow trading
      if(!h4Context.isTradeAllowed)
         return result;
      
      // Get M5 data (shift=1 = last closed bar, NO REPAINT)
      // All decisions based on closed bars only
      double ema20[], ema50[], rsi[], atr[];
      double open[], high[], low[], close[];
      
      ArraySetAsSeries(ema20, true);
      ArraySetAsSeries(ema50, true);
      ArraySetAsSeries(rsi, true);
      ArraySetAsSeries(atr, true);
      ArraySetAsSeries(open, true);
      ArraySetAsSeries(high, true);
      ArraySetAsSeries(low, true);
      ArraySetAsSeries(close, true);
      
      if(CopyBuffer(m_handleEMA20, 0, 1, 3, ema20) < 3) return result;
      if(CopyBuffer(m_handleEMA50, 0, 1, 3, ema50) < 3) return result;
      if(CopyBuffer(m_handleRSI, 0, 1, m_rsiLookback + 2, rsi) < m_rsiLookback + 2) return result;
      if(CopyBuffer(m_handleATR, 0, 1, 1, atr) < 1) return result;
      if(CopyOpen(_Symbol, PERIOD_M5, 1, 3, open) < 3) return result;
      if(CopyHigh(_Symbol, PERIOD_M5, 1, 3, high) < 3) return result;
      if(CopyLow(_Symbol, PERIOD_M5, 1, 3, low) < 3) return result;
      if(CopyClose(_Symbol, PERIOD_M5, 1, 3, close) < 3) return result;
      
      double currentATR = atr[0];
      double pullbackDistance = m_pullbackATRFactor * currentATR;
      
      // Check BUY conditions
      if(h4Context.regime == REGIME_TREND_UP)
      {
         // Price near EMA20 or EMA50
         double distToEMA20 = MathAbs(close[0] - ema20[0]);
         double distToEMA50 = MathAbs(close[0] - ema50[0]);
         
         bool nearEMA = (distToEMA20 <= pullbackDistance) || (distToEMA50 <= pullbackDistance);
         
         if(nearEMA)
         {
            // RSI: was >50, then pullback to 40-45, now turning up
            bool rsiWasAbove50 = false;
            for(int i = 2; i < m_rsiLookback + 2 && i < ArraySize(rsi); i++)
            {
               if(rsi[i] > 50.0)
               {
                  rsiWasAbove50 = true;
                  break;
               }
            }
            
            bool rsiInPullback = (rsi[0] >= 40.0 && rsi[0] <= 45.0);
            bool rsiTurningUp = (rsi[0] > rsi[1]);
            
            if(rsiWasAbove50 && rsiInPullback && rsiTurningUp)
            {
               // Candle confirmation: Close > High of previous, body >= 50% of range
               double candleRange = high[0] - low[0];
               double candleBody = MathAbs(close[0] - open[0]);
               bool bodyOK = (candleRange > 0.0 && candleBody >= m_candleBodyMinPct * candleRange);
               bool closeAbovePrevHigh = (close[0] > high[1]);
               
               if(bodyOK && closeAbovePrevHigh)
               {
                  result.signal = ENTRY_BUY;
                  result.isValid = true;
                  result.entryPrice = close[0];
                  result.recommendedSL = low[0] - 0.5 * currentATR; // Below recent low
                  result.recommendedTP = result.entryPrice + 2.0 * currentATR; // 2:1 RR
               }
            }
         }
      }
      
      // Check SELL conditions (mirror)
      if(h4Context.regime == REGIME_TREND_DOWN)
      {
         // Price near EMA20 or EMA50
         double distToEMA20 = MathAbs(close[0] - ema20[0]);
         double distToEMA50 = MathAbs(close[0] - ema50[0]);
         
         bool nearEMA = (distToEMA20 <= pullbackDistance) || (distToEMA50 <= pullbackDistance);
         
         if(nearEMA)
         {
            // RSI: was <50, then bounce to 55-60, now turning down
            bool rsiWasBelow50 = false;
            for(int i = 2; i < m_rsiLookback + 2 && i < ArraySize(rsi); i++)
            {
               if(rsi[i] < 50.0)
               {
                  rsiWasBelow50 = true;
                  break;
               }
            }
            
            bool rsiInBounce = (rsi[0] >= 55.0 && rsi[0] <= 60.0);
            bool rsiTurningDown = (rsi[0] < rsi[1]);
            
            if(rsiWasBelow50 && rsiInBounce && rsiTurningDown)
            {
               // Candle confirmation: Close < Low of previous, body >= 50% of range
               double candleRange = high[0] - low[0];
               double candleBody = MathAbs(close[0] - open[0]);
               bool bodyOK = (candleRange > 0.0 && candleBody >= m_candleBodyMinPct * candleRange);
               bool closeBelowPrevLow = (close[0] < low[1]);
               
               if(bodyOK && closeBelowPrevLow)
               {
                  result.signal = ENTRY_SELL;
                  result.isValid = true;
                  result.entryPrice = close[0];
                  result.recommendedSL = high[0] + 0.5 * currentATR; // Above recent high
                  result.recommendedTP = result.entryPrice - 2.0 * currentATR; // 2:1 RR
               }
            }
         }
      }
      
      return result;
   }
};

