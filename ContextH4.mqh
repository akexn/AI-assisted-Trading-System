//+------------------------------------------------------------------+
//| ContextH4.mqh - H4 Context Engine                               |
//+------------------------------------------------------------------+
#property copyright "AI Trading System"
#property version   "1.00"

#include "Utils.mqh"

//+------------------------------------------------------------------+
//| Market regime enumeration                                        |
//+------------------------------------------------------------------+
enum ENUM_MARKET_REGIME
{
   REGIME_TREND_UP,
   REGIME_TREND_DOWN,
   REGIME_RANGE
};

//+------------------------------------------------------------------+
//| H4 Context structure                                             |
//+------------------------------------------------------------------+
struct SH4Context
{
   ENUM_MARKET_REGIME regime;
   double bias;              // 0.0 .. 1.0
   double ema50;
   double ema200;
   double atr;
   bool   isTradeAllowed;    // bias >= min && regime != RANGE
};

//+------------------------------------------------------------------+
//| H4 Context Engine class                                          |
//+------------------------------------------------------------------+
class CContextH4
{
private:
   int m_handleEMA50;
   int m_handleEMA200;
   int m_handleATR;
   
   datetime m_lastH4BarTime;
   SH4Context m_context;
   
   // Parameters
   double m_biasMin;
   int m_atrSmaPeriod;
   
   // ATR SMA buffer for normalization
   double m_atrSmaBuffer[];
   
public:
   CContextH4(double biasMin = 0.60, int atrSmaPeriod = 50)
   {
      m_biasMin = biasMin;
      m_atrSmaPeriod = atrSmaPeriod;
      m_lastH4BarTime = 0;
      m_handleEMA50 = INVALID_HANDLE;
      m_handleEMA200 = INVALID_HANDLE;
      m_handleATR = INVALID_HANDLE;
      
      ZeroMemory(m_context);
   }
   
   ~CContextH4()
   {
      if(m_handleEMA50 != INVALID_HANDLE) IndicatorRelease(m_handleEMA50);
      if(m_handleEMA200 != INVALID_HANDLE) IndicatorRelease(m_handleEMA200);
      if(m_handleATR != INVALID_HANDLE) IndicatorRelease(m_handleATR);
   }
   
   bool Initialize()
   {
      m_handleEMA50 = iMA(_Symbol, PERIOD_H4, 50, 0, MODE_EMA, PRICE_CLOSE);
      m_handleEMA200 = iMA(_Symbol, PERIOD_H4, 200, 0, MODE_EMA, PRICE_CLOSE);
      m_handleATR = iATR(_Symbol, PERIOD_H4, 14);
      
      if(m_handleEMA50 == INVALID_HANDLE || 
         m_handleEMA200 == INVALID_HANDLE || 
         m_handleATR == INVALID_HANDLE)
      {
         LogError("Failed to create H4 indicator handles");
         return false;
      }
      
      ArraySetAsSeries(m_atrSmaBuffer, true);
      return true;
   }
   
   bool Update()
   {
      datetime h4BarTime = iTime(_Symbol, PERIOD_H4, 1);
      
      // Only recalculate if H4 bar changed (determinism + performance)
      if(h4BarTime == m_lastH4BarTime && m_lastH4BarTime != 0)
         return true; // Use cached context
      
      m_lastH4BarTime = h4BarTime;
      
      // Get indicator values (shift=1 = last closed H4 bar, NO REPAINT)
      double ema50[], ema200[], atr[];
      ArraySetAsSeries(ema50, true);
      ArraySetAsSeries(ema200, true);
      ArraySetAsSeries(atr, true);
      
      if(CopyBuffer(m_handleEMA50, 0, 1, 3, ema50) < 3) return false;
      if(CopyBuffer(m_handleEMA200, 0, 1, 3, ema200) < 3) return false;
      if(CopyBuffer(m_handleATR, 0, 1, m_atrSmaPeriod + 5, atr) < m_atrSmaPeriod + 5) return false;
      
      m_context.ema50 = ema50[0];
      m_context.ema200 = ema200[0];
      m_context.atr = atr[0];
      
      // Calculate ATR SMA for normalization
      double atrSum = 0.0;
      for(int i = 0; i < m_atrSmaPeriod; i++)
         atrSum += atr[i];
      double atrSma = atrSum / m_atrSmaPeriod;
      
      // Determine regime
      double emaDistance = ema50[0] - ema200[0];
      double ema50Slope = ema50[0] - ema50[1];
      
      // Check structure (simplified: higher highs/lower lows on last 3 bars)
      double high[], low[];
      ArraySetAsSeries(high, true);
      ArraySetAsSeries(low, true);
      
      if(CopyHigh(_Symbol, PERIOD_H4, 1, 3, high) < 3) return false;
      if(CopyLow(_Symbol, PERIOD_H4, 1, 3, low) < 3) return false;
      
      bool hasHigherHigh = (high[0] > high[1] && high[1] > high[2]);
      bool hasLowerLow = (low[0] < low[1] && low[1] < low[2]);
      
      // Classify regime
      if(emaDistance > 0 && ema50Slope > 0 && hasHigherHigh)
         m_context.regime = REGIME_TREND_UP;
      else if(emaDistance < 0 && ema50Slope < 0 && hasLowerLow)
         m_context.regime = REGIME_TREND_DOWN;
      else
         m_context.regime = REGIME_RANGE;
      
      // Calculate H4_Bias
      double emaDistanceNorm = MathAbs(emaDistance) / (m_context.atr > 0 ? m_context.atr : 1.0);
      double ema50SlopeNorm = MathAbs(ema50Slope) / (m_context.atr > 0 ? m_context.atr : 1.0);
      double atrRegimeNorm = (atrSma > 0) ? (m_context.atr / atrSma) : 1.0;
      
      // Weighted combination (weights can be tuned)
      double bias = 0.0;
      bias += 0.4 * Clamp(emaDistanceNorm, 0.0, 2.0) / 2.0;  // Normalize to [0..1]
      bias += 0.3 * Clamp(ema50SlopeNorm, 0.0, 1.0);
      bias += 0.3 * Clamp(atrRegimeNorm, 0.0, 2.0) / 2.0;
      
      m_context.bias = Clamp(bias, 0.0, 1.0);
      
      // Trade allowed if bias >= min and not in range
      m_context.isTradeAllowed = (m_context.bias >= m_biasMin && 
                                   m_context.regime != REGIME_RANGE);
      
      return true;
   }
   
   SH4Context GetContext() { return m_context; }
   
   string GetRegimeString()
   {
      switch(m_context.regime)
      {
         case REGIME_TREND_UP: return "UP";
         case REGIME_TREND_DOWN: return "DOWN";
         case REGIME_RANGE: return "RANGE";
         default: return "UNKNOWN";
      }
   }
};

