//+------------------------------------------------------------------+
//|                              XAUUSD_ScalpEA_V13.mq5               |
//|    Double Play + News + Dynamic TP + OB/OS Arah Benar + Trail    |
//+------------------------------------------------------------------+
#property copyright "ScalpEA V13 Ultimate"
#property version   "13.00"
#property description "V13: All V12 features + OB/OS direction-aware guard"
#property description "BUY+OB=CANCEL (lawan) | BUY+OS=SAFE (searah/bounce)"
#property description "SELL+OS=CANCEL (lawan) | SELL+OB=SAFE (searah/rejection)"
#include <Trade\Trade.mqh>

// === INPUT PARAMETERS ===
input int    MagicNumber = 20260616;
input double LotSize = 0.01;

// Reversal Play (Default)
input double Reversal_TP = 1.0;        // TP $1 quick scalp (high WR target 90%+)
input double Min_SR_Dist = 1.5;        // Min $2 dari harga (OPTIMIZED - closer entry)
input double Max_SR_Dist = 10.0;        // Max $6 dari harga (OPTIMIZED - faster trigger)

// Trend Following
input double Trend_TP_Min = 3.0;       // TP min $3 untuk trend following
input double Trend_TP_Max = 5.0;       // TP max $5 untuk trend following
input double Trend_RSI_Exit = 65.0;    // Exit trend saat RSI turun di bawah ini

// Pre-Fill Overbought Guard (V7 NEW - CRITICAL!)
input double Prefill_Check_Dist = 1.5; // Cek saat price dalam $1.5 dari entry
input double Prefill_OB_Threshold = 70.0; // Overbought threshold (BUY cancel)
input double Prefill_OS_Threshold = 30.0; // Oversold threshold (SELL cancel)

// Alignment
input int    Min_TF_Align = 3;         // V7: Minimal 2/6 TF (longgar - guard yang filter!)

// RSI Filters
input double RSI_Extreme_High = 80.0;  // Extreme overbought threshold
input double RSI_Extreme_Low = 20.0;   // Extreme oversold threshold
input double RSI_Strong_Uptrend = 75.0; // H1/H4 threshold untuk strong uptrend
input double RSI_Strong_Downtrend = 25.0; // H1/H4 threshold untuk strong downtrend

// Safety
input double Emergency_SL = 8.0;       // Emergency SL $8 (user request)
input double Hard_Stop_Loss = 10.0;    // V8: Force close kalau loss > $10 (anti-slippage)
input double Breakout_Range = 5.0;     // Skip entry kalau range > $5 dalam 5 menit

// Smart Cancel (RESTORED from V1 + Enhanced)
input int    Max_Order_Age = 10;        // Max order age 10 menit (OPTIMIZED - faster rotation)
input double Cancel_Price_Dist = 15.0;   // Cancel kalau price move $5 dari entry (RESTORED)

// Market Condition Filter (NEW)
input double ADX_Min = 23.0;            // Min ADX untuk entry (skip kalau < 20)

// Time Filter (NEW - Best Hours Only)
input int    Start_Hour = 22;           // Server time 22:00 = WIB 19:00
input int    End_Hour = 2;              // Server time 02:00 = WIB 23:00

// Bounce
input int    Max_Bounce_Count = 3;     // Max 3x bounce per cycle
input int    Total_Timeout_Min = 15;   // Total timeout 15 menit

// Analysis
input int    SR_Lookback = 20;         // Lookback untuk S/R


// Pullback Detection (NEW in V5)
input bool   Use_Pullback_Entry = true;   // Enable pullback entry
input double Pullback_Fib_50 = 50.0;      // Fibonacci 50% level
input double Pullback_Fib_618 = 61.8;     // Fibonacci 61.8% level
input int    Swing_Lookback = 20;         // Lookback untuk swing high/low
input double Min_Pullback_Pct = 30.0;     // Min 30% retracement untuk pullback

// M1 Bounce Confirmation (NEW in V5)
input bool   Use_M1_Confirm = true;       // Enable M1 confirmation
input double M1_RSI_Oversold = 30.0;      // M1 RSI oversold threshold
input double M1_RSI_Overbought = 70.0;    // M1 RSI overbought threshold
input int    M1_Confirm_Candles = 3;      // Last N candles untuk konfirmasi

// Adaptive Entry (NEW in V5)
input int    Min_TF_Align_Strict = 3;     // V7: Strict 3/6 (longgar - guard filter)
input int    Min_TF_Align_Pullback = 2;   // V7: Pullback 2/6 (longgar - guard filter)

// V10 Trend Rider - Dynamic Exit (NEW!)
input double Min_Profit_For_RSI_Exit = 1.0;  // Min profit $1 sebelum RSI exit aktif
input double Exit_RSI_Buy = 40.0;            // Close BUY kalau M1 RSI < 40 (momentum mati)
input double Exit_RSI_Sell = 60.0;           // Close SELL kalau M1 RSI > 60 (momentum mati)
input double Trail_Activation_Profit = 3.0;  // Aktifkan trailing setelah profit $3
input double Trail_Lock_Percent = 70.0;      // Kunci 70% dari max profit (profit $10 → lock $7)

// V12 Double Play - Layering Orders (NEW!)
input bool   Enable_Double_Play = true;      // Aktifkan double play (2 order sekaligus)
input double Second_Order_Dist = 2.0;        // Jarak order kedua dari order pertama ($2)
input double Second_Order_Lot = 0.01;        // Lot size order kedua (bisa lebih besar)

// V12 News Filter - Economic Calendar (NEW!)
input bool   Enable_News_Filter = true;      // Aktifkan news filter
input int    News_Minutes_Before = 30;       // Skip entry X menit SEBELUM news
input int    News_Minutes_After = 30;        // Skip entry X menit SESUDAH news
input string News_Countries = "US";          // Filter news dari negara (comma-separated)
input int    News_Min_Impact = 2;            // Min impact level (1=Low, 2=Medium, 3=High)

// === GLOBAL VARIABLES ===
CTrade trade;
datetime last_check = 0;
int check_interval = 5;

// Bounce tracking
struct BounceTrack {
   ulong main_ticket;
   int bounce_count;
   datetime cycle_start;
   string main_direction;
   double main_entry;
   bool cycle_active;
};

BounceTrack current_cycle;

// V12 Double Play - Second order tracking
ulong second_order_ticket = 0;  // Ticket untuk order kedua (layering)
bool double_play_active = false;  // Flag apakah double play sedang aktif

// V12 News Filter - Tracking
datetime next_news_time = 0;     // Waktu news berikutnya
string next_news_name = "";      // Nama news berikutnya
int next_news_impact = 0;        // Impact level news berikutnya

// Performance tracking
struct TradeRecord {
   datetime open_time;
   datetime close_time;
   string direction;
   double entry_price;
   double exit_price;
   double pnl;
   string mode;  // REVERSAL, TREND_FOLLOW, BOUNCE
   string exit_reason;  // TP, SL, TIMEOUT, RSI_EXIT, SMART_CANCEL
};

TradeRecord trade_history[];
int trade_count = 0;

// Mode tracking
string current_mode = "IDLE";  // REVERSAL, TREND_FOLLOW, IDLE

ENUM_TIMEFRAMES tf_array[];
string tf_names[];

// Trend constants for Dynamic TP calculation
#define TREND_BULLISH  1
#define TREND_BEARISH -1
#define TREND_NEUTRAL  0

// Trend tracking array for each timeframe
int tf_trend[6];  // 0=M1, 1=M5, 2=M15, 3=H1, 4=H4, 5=D1

//+------------------------------------------------------------------+
int OnInit()
{
   trade.SetExpertMagicNumber(MagicNumber);
   trade.SetDeviationInPoints(50);
   trade.SetTypeFilling(ORDER_FILLING_RETURN);
   
   ArrayResize(tf_array, 6);
   ArrayResize(tf_names, 6);
   tf_array[0] = PERIOD_M1;  tf_names[0] = "M1";
   tf_array[1] = PERIOD_M5;  tf_names[1] = "M5";
   tf_array[2] = PERIOD_M15; tf_names[2] = "M15";
   tf_array[3] = PERIOD_H1;  tf_names[3] = "H1";
   tf_array[4] = PERIOD_H4;  tf_names[4] = "H4";
   tf_array[5] = PERIOD_D1;  tf_names[5] = "D1";
   
   current_cycle.main_ticket = 0;
   current_cycle.bounce_count = 0;
   current_cycle.cycle_start = 0;
   current_cycle.main_direction = "";
   current_cycle.main_entry = 0;
   current_cycle.cycle_active = false;
   
   // V12: Initialize news filter
   next_news_time = 0;
   next_news_name = "";
   next_news_impact = 0;
   
   ArrayResize(trade_history, 100);
   trade_count = 0;
   
   Print("=== XAUUSD Scalp EA V13 - Ultimate Edition ===");
   Print("V13-FRESH: Double Play + News Filter + Dynamic TP + OB/OS direction-aware");
   Print("Balance: $", AccountInfoDouble(ACCOUNT_BALANCE));
   Print("DOUBLE PLAY: ", (Enable_Double_Play ? "ENABLED" : "DISABLED"), " | Second order distance: $", Second_Order_Dist);
   Print("NEWS FILTER: ", (Enable_News_Filter ? "ENABLED" : "DISABLED"), " | Skip ", News_Minutes_Before, "min before & ", News_Minutes_After, "min after");
   Print("DYNAMIC TP: Weak=$", Reversal_TP, " | Medium=$", DoubleToString(Reversal_TP*1.5,2), " | Strong=$", DoubleToString(Reversal_TP*2.0,2));
   Print("OB/OS GUARD: BUY+OB=CANCEL (lawan) | BUY+OS=SAFE (searah/bounce)");
   Print("             SELL+OS=CANCEL (lawan) | SELL+OB=SAFE (searah/rejection)");
   Print("Trailing Lock: Aktif setelah profit $", Trail_Activation_Profit, " | Kunci ", DoubleToString(Trail_Lock_Percent, 0), "%");
   Print("SL: $", Emergency_SL, " (FIXED) | Hard Stop: $", Hard_Stop_Loss);
   Print("7 LAYERS: PreFill(direction-aware) + SafetyNet + HardStop + TrailingLock + DoublePlay + NewsFilter + DynamicTP");
   
   return(INIT_SUCCEEDED);
}

//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   Print("=== EA Stopped ===");
   PrintPerformanceMetrics();
}

//+------------------------------------------------------------------+
void OnTick()
{
   // V7: Pre-fill guard jalan SETIAP TICK (jangan di-throttle!)
   // Ini harus cek terus sebelum order fill
   PreFillOverboughtCheck();
   
   // V7 FIX: Safety SL juga SETIAP TICK (critical - jangan tunggu 5 detik!)
   // Kalau position fill tanpa SL, langsung set dalam hitungan tick
   SafetyNetSL();
   
   // V8 NEW: HARD STOP LOSS - Kill switch anti-slippage
   // Kalau loss > threshold, force close at market (bukan SL bypass)
   HardStopLoss();
   
   // V10 NEW: TREND RIDER EXIT - Dynamic exit based on momentum
   // Hold position selama RSI masih kuat, close hanya kalau momentum mati
   TrendRiderExit();
   
   // V10 NEW: TRAILING PROFIT LOCK - Kunci profit, jangan sampai hilang!
   // Setelah profit > threshold, aktifkan trailing stop (SL bergerak maju)
   TrailingProfitLock();
   
   // Entry logic tetap di-throttle 5 detik
   if(TimeCurrent() - last_check < check_interval)
      return;
   last_check = TimeCurrent();
   
   // Time filter - DISABLED (testing robustness without time filter)
   // if(!IsTradingTime())
   //    return;
   
   // V12 NEW: NEWS FILTER - Skip entry saat high-impact news
   if(!NewsFilterCheck())
      return;
   
   // Smart Cancel - cek dan cancel orders yang tidak optimal (RESTORED)
   SmartCancel();
   
   CheckCycleTimeout();
   UpdateTFTrend();  // V12: Update trend for each TF before calculating dynamic TP
   SetTPOnFill();
   MonitorTrendExit();
   TrackClosedTrades();
   
   if(HasOpenPosition())
      return;
   
   if(HasPendingOrder())
   {
      if(!current_cycle.cycle_active)
      {
         ulong ticket = GetPendingTicket();
         if(ticket > 0)
         {
            current_cycle.main_ticket = ticket;
            current_cycle.cycle_start = TimeCurrent();
            current_cycle.cycle_active = true;
            current_cycle.bounce_count = 0;
            
            if(OrderSelect(ticket))
            {
               ENUM_ORDER_TYPE type = (ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE);
               current_cycle.main_direction = (type == ORDER_TYPE_BUY_LIMIT) ? "BUY" : "SELL";
               current_cycle.main_entry = OrderGetDouble(ORDER_PRICE_OPEN);
            }
         }
      }
      return;
   }
   
   if(current_cycle.cycle_active && current_cycle.main_ticket > 0)
   {
      Print("=== MAIN ORDER CANCELLED ===");
      if(current_cycle.bounce_count < Max_Bounce_Count)
         PlaceBounceOrder();
      else
      {
         Print("Max bounce reached, cycle end");
         ResetCycle();
      }
   }
   
   if(!current_cycle.cycle_active)
      AnalyzeAndPlaceMain();
}

//+------------------------------------------------------------------+
// Time Filter - Only trade during best hours (NEW)
bool IsTradingTime()
{
   MqlDateTime time_struct;
   TimeToStruct(TimeCurrent(), time_struct);
   int current_hour = time_struct.hour;
   
   // Handle overnight (22:00 - 02:00)
   if(Start_Hour > End_Hour)
   {
      // Trading window crosses midnight
      if(current_hour >= Start_Hour || current_hour < End_Hour)
         return true;
   }
   else
   {
      // Trading window same day
      if(current_hour >= Start_Hour && current_hour < End_Hour)
         return true;
   }
   
   return false;
}

//+------------------------------------------------------------------+
// Smart Cancel - Cancel orders yang tidak optimal (RESTORED from V1 + Enhanced)
void SmartCancel()
{
   datetime now = TimeCurrent();
   
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      ulong ticket = OrderGetTicket(i);
      if(OrderGetString(ORDER_SYMBOL) != _Symbol)
         continue;
      
      double order_price = OrderGetDouble(ORDER_PRICE_OPEN);
      double current_bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
      double current_ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
      double distance = MathAbs(current_bid - order_price);
      
      datetime setup_time = (datetime)OrderGetInteger(ORDER_TIME_SETUP);
      int age_min = (int)((now - setup_time) / 60);
      
      bool should_cancel = false;
      string reason = "";
      
      // 1. Cancel kalau distance exceed Max_SR_Dist (NEW)
      if(distance > Max_SR_Dist)
      {
         should_cancel = true;
         reason = StringFormat("distance $%.2f > max $%.2f", distance, Max_SR_Dist);
      }
      
      // 2. Cancel kalau age > Max_Order_Age (NEW)
      if(age_min > Max_Order_Age)
      {
         should_cancel = true;
         reason = StringFormat("age %d min > %d min", age_min, Max_Order_Age);
      }
      
      // 3. Cancel kalau price move > Cancel_Price_Dist (RESTORED from V1)
      ENUM_ORDER_TYPE type = (ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE);
      if(type == ORDER_TYPE_BUY_LIMIT)
      {
         double price_move = order_price - current_ask;
         if(price_move > Cancel_Price_Dist)
         {
            should_cancel = true;
            reason = StringFormat("price dropped $%.2f below entry", price_move);
         }
      }
      else if(type == ORDER_TYPE_SELL_LIMIT)
      {
         double price_move = current_bid - order_price;
         if(price_move > Cancel_Price_Dist)
         {
            should_cancel = true;
            reason = StringFormat("price rose $%.2f above entry", price_move);
         }
      }
      
      if(should_cancel)
      {
         Print("SMART CANCEL #", ticket, ": ", reason);
         trade.OrderDelete(ticket);
      }
   }
}

//+------------------------------------------------------------------+
void CheckCycleTimeout()
{
   if(!current_cycle.cycle_active)
      return;
   
   int elapsed = (int)((TimeCurrent() - current_cycle.cycle_start) / 60);
   if(elapsed > Total_Timeout_Min)
   {
      Print("=== CYCLE TIMEOUT === (", elapsed, " min)");
      ulong ticket = GetPendingTicket();
      if(ticket > 0)
      {
         Print("Cancel pending #", ticket);
         trade.OrderDelete(ticket);
      }
      ResetCycle();
   }
}

//+------------------------------------------------------------------+
void MonitorTrendExit()
{
   if(current_mode != "TREND_FOLLOW")
      return;

   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(!PositionSelectByTicket(ticket))
         continue;

      if(PositionGetString(POSITION_SYMBOL) != _Symbol)
         continue;

      // BUG FIX: Hanya close kalau PROFIT (jangan close di loss!)
      double profit = PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
      if(profit <= 0)
         continue;  // Skip kalau masih loss/flat - biarkan TP/SL yang handle
      
      double m1_rsi = GetRSI(PERIOD_M1);

      if(m1_rsi < Trend_RSI_Exit)
      {
         Print("=== TREND EXIT (PROFIT) ===");
         Print("RSI turun ke ", DoubleToString(m1_rsi, 1), " < ", DoubleToString(Trend_RSI_Exit, 1));
         Print("Profit: $", DoubleToString(profit, 2), " - Locking profit!");
         trade.PositionClose(ticket);
      }
   }
}

//+------------------------------------------------------------------+
void TrackClosedTrades()
{
   // Track trades yang baru close untuk performance metrics
}

//+------------------------------------------------------------------+
void PrintPerformanceMetrics()
{
   int wins = 0, losses = 0;
   double total_pnl = 0;
   int reversal_count = 0, trend_count = 0, bounce_count = 0;
   
   for(int i = 0; i < trade_count; i++)
   {
      if(trade_history[i].pnl > 0)
         wins++;
      else
         losses++;
      
      total_pnl += trade_history[i].pnl;
      
      if(trade_history[i].mode == "REVERSAL")
         reversal_count++;
      else if(trade_history[i].mode == "TREND_FOLLOW")
         trend_count++;
      else if(trade_history[i].mode == "BOUNCE")
         bounce_count++;
   }
   
   Print("=== PERFORMANCE METRICS ===");
   Print("Total Trades: ", trade_count);
   Print("Wins: ", wins, " | Losses: ", losses);
   if(trade_count > 0)
      Print("Win Rate: ", DoubleToString((double)wins / trade_count * 100, 1), "%");
   Print("Total PnL: $", DoubleToString(total_pnl, 2));
   Print("Reversal: ", reversal_count, " | Trend: ", trend_count, " | Bounce: ", bounce_count);
}

//+------------------------------------------------------------------+
void PlaceBounceOrder()
{
   double m1_rsi = GetRSI(PERIOD_M1);
   double h1_rsi = GetRSI(PERIOD_H1);
   double h4_rsi = GetRSI(PERIOD_H4);
   
   Print("=== BOUNCE ANALYSIS ===");
   Print("M1 RSI: ", DoubleToString(m1_rsi, 1), " | H1 RSI: ", DoubleToString(h1_rsi, 1), " | H4 RSI: ", DoubleToString(h4_rsi, 1));
   
   // RSI Filter
   if(m1_rsi > RSI_Extreme_High || m1_rsi < RSI_Extreme_Low)
   {
      Print("RSI FILTER: M1 RSI extreme, skip bounce");
      current_cycle.bounce_count++;
      return;
   }
   
   // Check trend following mode
   bool strong_uptrend = (m1_rsi > RSI_Extreme_High && h1_rsi > RSI_Strong_Uptrend && h4_rsi > RSI_Strong_Uptrend);
   bool strong_downtrend = (m1_rsi < RSI_Extreme_Low && h1_rsi < RSI_Strong_Downtrend && h4_rsi < RSI_Strong_Downtrend);
   
   string bounce_dir = "";
   
   if(strong_uptrend && !TrendExhausted("BUY"))
   {
      bounce_dir = "BUY";
      Print("BOUNCE MODE: TREND FOLLOW (BUY)");
   }
   else if(strong_downtrend && !TrendExhausted("SELL"))
   {
      bounce_dir = "SELL";
      Print("BOUNCE MODE: TREND FOLLOW (SELL)");
   }
   else
   {
      bounce_dir = (current_cycle.main_direction == "BUY") ? "SELL" : "BUY";
      Print("BOUNCE MODE: REVERSAL (", bounce_dir, ")");
   }
   
   // Momentum filter untuk bounce
   if(bounce_dir == "SELL" && (h1_rsi > RSI_Strong_Uptrend || h4_rsi > RSI_Strong_Uptrend))
   {
      Print("MOMENTUM FILTER: H1/H4 bullish, skip SELL bounce");
      current_cycle.bounce_count++;
      return;
   }
   
   if(bounce_dir == "BUY" && (h1_rsi < RSI_Strong_Downtrend || h4_rsi < RSI_Strong_Downtrend))
   {
      Print("MOMENTUM FILTER: H1/H4 bearish, skip BUY bounce");
      current_cycle.bounce_count++;
      return;
   }
   
   // ADX Filter untuk bounce (NEW)
   if(!IsMarketTrending())
   {
      Print("ADX FILTER: Market sideways, skip bounce");
      current_cycle.bounce_count++;
      return;
   }
   
   int bull_count = 0, bear_count = 0;
   double support = 0, resistance = 0;
   
   if(!AnalyzeMarket(bull_count, bear_count, support, resistance))
   {
      Print("Market analysis failed, skip bounce");
      return;
   }
   
   bool can_bounce = false;
   double entry_price = 0;
   
   if(bounce_dir == "SELL" && bear_count >= Min_TF_Align && resistance > 0)
   {
      double price = SymbolInfoDouble(_Symbol, SYMBOL_BID);
      double dist = resistance - price;
      if(dist >= Min_SR_Dist && dist <= Max_SR_Dist)
      {
         entry_price = resistance;
         can_bounce = true;
      }
   }
   else if(bounce_dir == "BUY" && bull_count >= Min_TF_Align && support > 0)
   {
      double price = SymbolInfoDouble(_Symbol, SYMBOL_BID);
      double dist = price - support;
      if(dist >= Min_SR_Dist && dist <= Max_SR_Dist)
      {
         entry_price = support;
         can_bounce = true;
      }
   }
   
   if(!can_bounce)
   {
      Print("Bounce #", (current_cycle.bounce_count + 1), " - No valid setup");
      current_cycle.bounce_count++;
      return;
   }
   
   current_cycle.bounce_count++;
   Print("=== BOUNCE #", current_cycle.bounce_count, " ===");
   Print("Direction: ", bounce_dir, " | Entry: $", DoubleToString(entry_price, 2));
   
   if(PlaceLimitOrder(bounce_dir, entry_price, "BOUNCE"))
   {
      current_cycle.main_ticket = GetPendingTicket();
      current_cycle.main_direction = bounce_dir;
      current_cycle.main_entry = entry_price;
   }
}

//+------------------------------------------------------------------+
void ResetCycle()
{
   current_cycle.main_ticket = 0;
   current_cycle.bounce_count = 0;
   current_cycle.cycle_start = 0;
   current_cycle.main_direction = "";
   current_cycle.main_entry = 0;
   current_cycle.cycle_active = false;
   current_mode = "IDLE";
   
   // V12: Reset double play state
   second_order_ticket = 0;
   double_play_active = false;
}

//+------------------------------------------------------------------+
// Market Condition Filter - ADX (NEW)
bool IsMarketTrending()
{
   int adx_handle = iADX(_Symbol, PERIOD_M15, 14);
   if(adx_handle == INVALID_HANDLE)
   {
      Print("ADX indicator failed, assume trending");
      return true;
   }
   
   double adx_buffer[];
   if(CopyBuffer(adx_handle, 0, 0, 1, adx_buffer) < 1)
   {
      Print("ADX copy failed, assume trending");
      IndicatorRelease(adx_handle);
      return true;
   }
   
   double adx_value = adx_buffer[0];
   IndicatorRelease(adx_handle);
   
   if(adx_value < ADX_Min)
   {
      Print("ADX FILTER: ", DoubleToString(adx_value, 1), " < ", DoubleToString(ADX_Min, 1), " (sideways)");
      return false;
   }
   
   return true;
}

//+------------------------------------------------------------------+
//+------------------------------------------------------------------+
// V5 NEW: Swing High/Low Detection
//+------------------------------------------------------------------+
double GetSwingHigh(int lookback = 20)
{
   double highest = 0;
   for(int i = 1; i <= lookback; i++)
   {
      double h = iHigh(_Symbol, PERIOD_M5, i);
      if(h > highest) highest = h;
   }
   return highest;
}

double GetSwingLow(int lookback = 20)
{
   double lowest = 999999;
   for(int i = 1; i <= lookback; i++)
   {
      double l = iLow(_Symbol, PERIOD_M5, i);
      if(l < lowest) lowest = l;
   }
   return lowest;
}

//+------------------------------------------------------------------+
// V5 NEW: Pullback Detection
// Returns: 0 = no pullback, 1 = pullback BUY zone, 2 = pullback SELL zone
//+------------------------------------------------------------------+
int DetectPullback()
{
   if(!Use_Pullback_Entry) return 0;
   
   double swing_high = GetSwingHigh(Swing_Lookback);
   double swing_low = GetSwingLow(Swing_Lookback);
   double price = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   
   if(swing_high <= swing_low) return 0;
   
   double range = swing_high - swing_low;
   double retracement_up = (price - swing_low) / range * 100.0;
   double retracement_down = (swing_high - price) / range * 100.0;
   
   // Pullback BUY zone: price retraced 30-61.8% from swing high
   // (price dropped from high, now in pullback zone ready to bounce up)
   if(retracement_down >= Min_Pullback_Pct && retracement_down <= Pullback_Fib_618)
   {
      // Check if we're near Fib 50% or 61.8%
      double fib_50_level = swing_high - (range * Pullback_Fib_50 / 100.0);
      double fib_618_level = swing_high - (range * Pullback_Fib_618 / 100.0);
      
      if(MathAbs(price - fib_50_level) < 1.0 || MathAbs(price - fib_618_level) < 1.0)
      {
         Print("PULLBACK BUY ZONE: Retracement ", DoubleToString(retracement_down, 1), 
               "% | Fib50: $", DoubleToString(fib_50_level, 2), 
               " | Fib618: $", DoubleToString(fib_618_level, 2));
         return 1; // BUY pullback zone
      }
   }
   
   // Pullback SELL zone: price retraced 30-61.8% from swing low
   // (price bounced from low, now in pullback zone ready to drop)
   if(retracement_up >= Min_Pullback_Pct && retracement_up <= Pullback_Fib_618)
   {
      double fib_50_level = swing_low + (range * Pullback_Fib_50 / 100.0);
      double fib_618_level = swing_low + (range * Pullback_Fib_618 / 100.0);
      
      if(MathAbs(price - fib_50_level) < 1.0 || MathAbs(price - fib_618_level) < 1.0)
      {
         Print("PULLBACK SELL ZONE: Retracement ", DoubleToString(retracement_up, 1),
               "% | Fib50: $", DoubleToString(fib_50_level, 2),
               " | Fib618: $", DoubleToString(fib_618_level, 2));
         return 2; // SELL pullback zone
      }
   }
   
   return 0; // No pullback detected
}

//+------------------------------------------------------------------+
// V5 NEW: M1 Bounce Confirmation
// Returns: true if M1 shows bounce signal (RSI turning from oversold/overbought)
//+------------------------------------------------------------------+
bool ConfirmM1Bounce(string direction)
{
   if(!Use_M1_Confirm) return true; // Skip confirmation if disabled
   
   double m1_rsi = GetRSI(PERIOD_M1);
   double prev_rsi = GetRSI(PERIOD_M1, 1);
   
   // BUY confirmation: M1 RSI was oversold, now bouncing up
   if(direction == "BUY")
   {
      if(prev_rsi < M1_RSI_Oversold && m1_rsi > prev_rsi)
      {
         Print("M1 BOUNCE CONFIRMED (BUY): RSI ", DoubleToString(prev_rsi, 1), 
               " -> ", DoubleToString(m1_rsi, 1));
         return true;
      }
      // Also accept if RSI crossed above 30
      if(prev_rsi <= 30 && m1_rsi > 30)
      {
         Print("M1 RSI CROSS UP (BUY): ", DoubleToString(prev_rsi, 1), 
               " -> ", DoubleToString(m1_rsi, 1));
         return true;
      }
      return false;
   }
   
   // SELL confirmation: M1 RSI was overbought, now bouncing down
   if(direction == "SELL")
   {
      if(prev_rsi > M1_RSI_Overbought && m1_rsi < prev_rsi)
      {
         Print("M1 BOUNCE CONFIRMED (SELL): RSI ", DoubleToString(prev_rsi, 1), 
               " -> ", DoubleToString(m1_rsi, 1));
         return true;
      }
      // Also accept if RSI crossed below 70
      if(prev_rsi >= 70 && m1_rsi < 70)
      {
         Print("M1 RSI CROSS DOWN (SELL): ", DoubleToString(prev_rsi, 1), 
               " -> ", DoubleToString(m1_rsi, 1));
         return true;
      }
      return false;
   }
   
   return false;
}

//+------------------------------------------------------------------+
// V5 NEW: Adaptive Entry Check
// Returns: true if entry conditions met (strict 4/6 OR adaptive 3/6 + pullback)
//+------------------------------------------------------------------+
bool CheckAdaptiveEntry(int bull_count, int bear_count, int pullback_zone, string &entry_mode)
{
   // STRICT MODE: 4/6 TF aligned = high confidence, entry tanpa pullback
   if(bull_count >= Min_TF_Align_Strict)
   {
      entry_mode = "STRICT_BUY";
      return true;
   }
   if(bear_count >= Min_TF_Align_Strict)
   {
      entry_mode = "STRICT_SELL";
      return true;
   }
   
   // ADAPTIVE MODE: 3/6 TF aligned + pullback zone = entry
   if(bull_count >= Min_TF_Align_Pullback && pullback_zone == 1)
   {
      entry_mode = "PULLBACK_BUY";
      return true;
   }
   if(bear_count >= Min_TF_Align_Pullback && pullback_zone == 2)
   {
      entry_mode = "PULLBACK_SELL";
      return true;
   }
   
   entry_mode = "NO_ENTRY";
   return false;
}

// ============================================================
// V5 ENHANCED: ENTRY QUALITY FILTERS
// ============================================================

// Check rejection candle (pin bar, hammer, shooting star)
bool RejectionCandleDetected(string direction)
{
   double open_m1 = iOpen(_Symbol, PERIOD_M1, 0);
   double high_m1 = iHigh(_Symbol, PERIOD_M1, 0);
   double low_m1 = iLow(_Symbol, PERIOD_M1, 0);
   double close_m1 = iClose(_Symbol, PERIOD_M1, 0);
   
   double body = MathAbs(close_m1 - open_m1);
   double total_range = high_m1 - low_m1;
   
   if(total_range < 0.5) return false;
   
   if(direction == "BUY")
   {
      double lower_wick = MathMin(open_m1, close_m1) - low_m1;
      double upper_wick = high_m1 - MathMax(open_m1, close_m1);
      
      if(lower_wick > body * 2.0 && upper_wick < body * 0.5)
      {
         Print("REJECTION CANDLE: Hammer detected");
         return true;
      }
   }
   else if(direction == "SELL")
   {
      double upper_wick = high_m1 - MathMax(open_m1, close_m1);
      double lower_wick = MathMin(open_m1, close_m1) - low_m1;
      
      if(upper_wick > body * 2.0 && lower_wick < body * 0.5)
      {
         Print("REJECTION CANDLE: Shooting star detected");
         return true;
      }
   }
   
   return false;
}

// Validate S/R strength
bool IsSRStrong(double level, int lookback = 20)
{
   int touch_count = 0;
   double tolerance = 0.5;
   
   for(int i = 1; i <= lookback; i++)
   {
      double high = iHigh(_Symbol, PERIOD_M5, i);
      double low = iLow(_Symbol, PERIOD_M5, i);
      
      if(MathAbs(high - level) < tolerance || MathAbs(low - level) < tolerance)
         touch_count++;
   }
   
   if(touch_count >= 2)
   {
      Print("STRONG S/R: $", DoubleToString(level, 2), " tested ", touch_count, "x");
      return true;
   }
   
   return false;
}

// Spread filter
bool SpreadOK()
{
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double spread = ask - bid;
   
   if(spread > 0.50)
   {
      Print("SPREAD TOO WIDE: $", DoubleToString(spread, 2), " > $0.50");
      return false;
   }
   
   return true;
}

// Momentum divergence
bool MomentumDivergence(string direction)
{
   if(direction == "BUY")
   {
      double low1 = iLow(_Symbol, PERIOD_M5, 1);
      double low2 = iLow(_Symbol, PERIOD_M5, 5);
      double rsi1 = GetRSI(PERIOD_M5, 1);
      double rsi2 = GetRSI(PERIOD_M5, 5);
      
      if(low1 < low2 && rsi1 > rsi2)
      {
         Print("BULLISH DIVERGENCE detected");
         return true;
      }
   }
   else if(direction == "SELL")
   {
      double high1 = iHigh(_Symbol, PERIOD_M5, 1);
      double high2 = iHigh(_Symbol, PERIOD_M5, 5);
      double rsi1 = GetRSI(PERIOD_M5, 1);
      double rsi2 = GetRSI(PERIOD_M5, 5);
      
      if(high1 > high2 && rsi1 < rsi2)
      {
         Print("BEARISH DIVERGENCE detected");
         return true;
      }
   }
   
   return false;
}

   void AnalyzeAndPlaceMain()
   {
   // ADX Filter - skip entry di sideways market
   if(!IsMarketTrending())
     return;
   
   // V5 ENHANCED: Spread filter - skip kalau spread terlalu lebar
   if(!SpreadOK())
     return;

   int bull_count = 0, bear_count = 0;
   double support = 0, resistance = 0;
   
   if(!AnalyzeMarket(bull_count, bear_count, support, resistance))
      return;
   
   double price = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double m1_rsi = GetRSI(PERIOD_M1);
   double h1_rsi = GetRSI(PERIOD_H1);
   double h4_rsi = GetRSI(PERIOD_H4);
   
   // V5 NEW: Pullback Detection
   int pullback_zone = DetectPullback();
   
   Print("=== MARKET ANALYSIS ===");
   Print("Bias: ", bull_count, "B/", bear_count, "S | Price: $", DoubleToString(price, 2));
   Print("RSI - M1: ", DoubleToString(m1_rsi, 1), " | H1: ", DoubleToString(h1_rsi, 1), " | H4: ", DoubleToString(h4_rsi, 1));
   if(pullback_zone == 1) Print("PULLBACK: BUY zone detected (Fibonacci retracement)");
   else if(pullback_zone == 2) Print("PULLBACK: SELL zone detected (Fibonacci retracement)");
   
   // Detect strong trend modes
   bool strong_uptrend = (m1_rsi > RSI_Extreme_High && h1_rsi > RSI_Strong_Uptrend && h4_rsi > RSI_Strong_Uptrend);
   bool strong_downtrend = (m1_rsi < RSI_Extreme_Low && h1_rsi < RSI_Strong_Downtrend && h4_rsi < RSI_Strong_Downtrend);
   
   // ============================================================
   // MODE 1: STRONG UPTREND (Follow Trend) - ENHANCED
   // ============================================================
   if(strong_uptrend)
   {
      Print("=== MODE 1: STRONG UPTREND ===");
      if(TrendExhausted("BUY"))
      {
         Print("TREND EXHAUSTED: 2x rejection, skip");
         return;
      }

      if(BreakoutDetected())
      {
         Print("BREAKOUT DETECTED: Too volatile, skip");
         return;
      }

      // V5 ENHANCED: S/R strength validation
      if(!IsSRStrong(support))
      {
         Print("WEAK SUPPORT: Not tested enough, skip");
         return;
      }

      double dist = price - support;
      if(dist >= Min_SR_Dist && dist <= Max_SR_Dist)
      {
         current_mode = "TREND_FOLLOW";
         Print("=== MAIN ORDER ===");
         Print("BUY LIMIT @ $", DoubleToString(support, 2), " (TREND FOLLOW, TP $", DoubleToString(Trend_TP_Min, 1), "-", DoubleToString(Trend_TP_Max, 1), ")");
         PlaceLimitOrder("BUY", support, "TREND_FOLLOW");
      }
      else
      {
         Print("Support too ", (dist < Min_SR_Dist ? "close" : "far"), " ($", DoubleToString(dist, 2), ")");
      }
      return;
   }
   
   // ============================================================
   // MODE 2: STRONG DOWNTREND (Follow Trend) - ENHANCED
   // ============================================================
   if(strong_downtrend)
   {
      Print("=== MODE 2: STRONG DOWNTREND ===");
      if(TrendExhausted("SELL"))
      {
         Print("TREND EXHAUSTED: 2x rejection, skip");
         return;
      }

      if(BreakoutDetected())
      {
         Print("BREAKOUT DETECTED: Too volatile, skip");
         return;
      }

      // V5 ENHANCED: S/R strength validation
      if(!IsSRStrong(resistance))
      {
         Print("WEAK RESISTANCE: Not tested enough, skip");
         return;
      }

      double dist = resistance - price;
      if(dist >= Min_SR_Dist && dist <= Max_SR_Dist)
      {
         current_mode = "TREND_FOLLOW";
         Print("=== MAIN ORDER ===");
         Print("SELL LIMIT @ $", DoubleToString(resistance, 2), " (TREND FOLLOW, TP $", DoubleToString(Trend_TP_Min, 1), "-", DoubleToString(Trend_TP_Max, 1), ")");
         PlaceLimitOrder("SELL", resistance, "TREND_FOLLOW");
      }
      else
      {
         Print("Resistance too ", (dist < Min_SR_Dist ? "close" : "far"), " ($", DoubleToString(dist, 2), ")");
      }
      return;
   }
   
   // ============================================================
   // MODE 3: REVERSAL PLAY (V4 Logic - Strict 4/6 TF)
   // ============================================================
   current_mode = "REVERSAL";
   
   // RSI Reversal Confirmation (V4)
   double prev_rsi = GetRSI(PERIOD_M1, 1);
   bool reversal_confirmed = false;
   
   if(m1_rsi > RSI_Extreme_High)
   {
      if(prev_rsi > m1_rsi)
      {
         Print("RSI REVERSAL CONFIRMED: ", DoubleToString(prev_rsi, 1), " -> ", DoubleToString(m1_rsi, 1));
         reversal_confirmed = true;
      }
      else
      {
         Print("RSI still rising, wait for reversal");
         return;
      }
   }
   else if(m1_rsi < RSI_Extreme_Low)
   {
      if(prev_rsi < m1_rsi)
      {
         Print("RSI REVERSAL CONFIRMED: ", DoubleToString(prev_rsi, 1), " -> ", DoubleToString(m1_rsi, 1));
         reversal_confirmed = true;
      }
      else
      {
         Print("RSI still falling, wait for reversal");
         return;
      }
   }
   
   if(BreakoutDetected())
   {
      Print("BREAKOUT DETECTED: Too volatile, skip");
      return;
   }

   // V5 ENHANCED: Rejection candle confirmation for reversal
   bool has_rejection = false;
   if(m1_rsi > RSI_Extreme_High)
      has_rejection = RejectionCandleDetected("SELL");
   else if(m1_rsi < RSI_Extreme_Low)
      has_rejection = RejectionCandleDetected("BUY");

   bool aligned_bull = (bull_count >= Min_TF_Align);
   bool aligned_bear = (bear_count >= Min_TF_Align);
   
   // ============================================================
   // MODE 4: ADAPTIVE PULLBACK ENTRY (V5 NEW)
   // If not strict aligned but pullback zone detected + M1 bounce
   // ============================================================
   if(!aligned_bull && !aligned_bear)
   {
      // Try adaptive entry with pullback
      string entry_mode = "";
      bool adaptive_ok = CheckAdaptiveEntry(bull_count, bear_count, pullback_zone, entry_mode);
      
      if(!adaptive_ok)
      {
         Print("No alignment (", bull_count, "B/", bear_count, "S) and no pullback zone, skip");
         return;
      }
      
      // Adaptive mode needs M1 bounce confirmation
      if(entry_mode == "PULLBACK_BUY")
      {
         if(h1_rsi < RSI_Strong_Downtrend || h4_rsi < RSI_Strong_Downtrend)
         {
            Print("PULLBACK BUY: H1/H4 bearish, skip");
            return;
         }

         if(!ConfirmM1Bounce("BUY"))
         {
            Print("PULLBACK BUY: M1 bounce not confirmed yet, wait");
            return;
         }

         // V5 ENHANCED: S/R strength validation
         if(!IsSRStrong(support))
         {
            Print("PULLBACK BUY: Weak support, skip");
            return;
         }

         double dist = price - support;
         if(dist >= Min_SR_Dist && dist <= Max_SR_Dist)
         {
            current_mode = "PULLBACK";
            Print("=== ADAPTIVE ORDER (V5) ===");
            Print("BUY LIMIT @ $", DoubleToString(support, 2), " (PULLBACK, TP $", DoubleToString(Reversal_TP, 1), ")");
            Print("Mode: ", entry_mode, " | 3/6 TF + Fib zone + M1 bounce");
            PlaceLimitOrder("BUY", support, "PULLBACK");
         }
         else
         {
            Print("Support too ", (dist < Min_SR_Dist ? "close" : "far"), " ($", DoubleToString(dist, 2), ")");
         }
         return;
      }
      
      if(entry_mode == "PULLBACK_SELL")
      {
         if(h1_rsi > RSI_Strong_Uptrend || h4_rsi > RSI_Strong_Uptrend)
         {
            Print("PULLBACK SELL: H1/H4 bullish, skip");
            return;
         }

         if(!ConfirmM1Bounce("SELL"))
         {
            Print("PULLBACK SELL: M1 bounce not confirmed yet, wait");
            return;
         }

         // V5 ENHANCED: S/R strength validation
         if(!IsSRStrong(resistance))
         {
            Print("PULLBACK SELL: Weak resistance, skip");
            return;
         }

         double dist = resistance - price;
         if(dist >= Min_SR_Dist && dist <= Max_SR_Dist)
         {
            current_mode = "PULLBACK";
            Print("=== ADAPTIVE ORDER (V5) ===");
            Print("SELL LIMIT @ $", DoubleToString(resistance, 2), " (PULLBACK, TP $", DoubleToString(Reversal_TP, 1), ")");
            Print("Mode: ", entry_mode, " | 3/6 TF + Fib zone + M1 bounce");
            PlaceLimitOrder("SELL", resistance, "PULLBACK");
         }
         else
         {
            Print("Resistance too ", (dist < Min_SR_Dist ? "close" : "far"), " ($", DoubleToString(dist, 2), ")");
         }
         return;
      }
   }
   
   // ============================================================
   // MODE 5: STANDARD REVERSAL (V4 Logic - aligned)
   // ============================================================
   if(aligned_bear)
   {
      if(h1_rsi > RSI_Strong_Uptrend || h4_rsi > RSI_Strong_Uptrend)
      {
         Print("MOMENTUM FILTER: H1/H4 bullish, skip SELL");
         return;
      }
      
      double dist = resistance - price;
      if(dist >= Min_SR_Dist && dist <= Max_SR_Dist)
      {
         Print("=== MAIN ORDER ===");
         Print("SELL LIMIT @ $", DoubleToString(resistance, 2), " (REVERSAL, TP $", DoubleToString(Reversal_TP, 1), ")");
         PlaceLimitOrder("SELL", resistance, "REVERSAL");
      }
      else
      {
         Print("Resistance too ", (dist < Min_SR_Dist ? "close" : "far"), " ($", DoubleToString(dist, 2), ")");
      }
   }
   else if(aligned_bull)
   {
      if(h1_rsi < RSI_Strong_Downtrend || h4_rsi < RSI_Strong_Downtrend)
      {
         Print("MOMENTUM FILTER: H1/H4 bearish, skip BUY");
         return;
      }
      
      double dist = price - support;
      if(dist >= Min_SR_Dist && dist <= Max_SR_Dist)
      {
         Print("=== MAIN ORDER ===");
         Print("BUY LIMIT @ $", DoubleToString(support, 2), " (REVERSAL, TP $", DoubleToString(Reversal_TP, 1), ")");
         PlaceLimitOrder("BUY", support, "REVERSAL");
      }
      else
      {
         Print("Support too ", (dist < Min_SR_Dist ? "close" : "far"), " ($", DoubleToString(dist, 2), ")");
      }
   }
}


//+------------------------------------------------------------------+
bool AnalyzeMarket(int &bull_count, int &bear_count, double &support, double &resistance)
{
   bull_count = 0;
   bear_count = 0;
   
   for(int i = 0; i < 6; i++)
   {
      string trend = GetTrend(tf_array[i]);
      if(trend == "BULLISH")
         bull_count++;
      else if(trend == "BEARISH")
         bear_count++;
   }
   
   support = GetSupport();
   resistance = GetResistance();
   
   return (support > 0 && resistance > 0);
}

//+------------------------------------------------------------------+
string GetTrend(ENUM_TIMEFRAMES tf)
{
   double closes[];
   if(CopyClose(_Symbol, tf, 0, 50, closes) < 20)
      return "NEUTRAL";
   
   double recent_avg = 0, old_avg = 0;
   for(int i = 0; i < 10; i++)
   {
      recent_avg += closes[ArraySize(closes) - 10 + i];
      old_avg += closes[i];
   }
   recent_avg /= 10;
   old_avg /= 10;
   
   if(recent_avg > old_avg * 1.0005)
      return "BULLISH";
   else if(recent_avg < old_avg * 0.9995)
      return "BEARISH";
   
   return "NEUTRAL";
}

//+------------------------------------------------------------------+
double GetRSI(ENUM_TIMEFRAMES tf, int shift = 0)
{
   double closes[];
   if(CopyClose(_Symbol, tf, shift, 16, closes) < 15)
      return 50;
   
   int period = 14;
   double gains = 0, losses = 0;
   
   for(int i = ArraySize(closes) - period; i < ArraySize(closes); i++)
   {
      double delta = closes[i] - closes[i-1];
      if(delta > 0)
         gains += delta;
      else
         losses += MathAbs(delta);
   }
   
   if(losses == 0)
      return 100;
   
   double avg_gain = gains / period;
   double avg_loss = losses / period;
   double rs = avg_gain / avg_loss;
   
   return 100 - (100 / (1 + rs));
}

//+------------------------------------------------------------------+
double GetSupport()
{
   double lows[];
   if(CopyLow(_Symbol, PERIOD_M1, 0, SR_Lookback, lows) < SR_Lookback)
      return 0;
   
   double min_low = lows[0];
   for(int i = 1; i < ArraySize(lows); i++)
   {
      if(lows[i] < min_low)
         min_low = lows[i];
   }
   
   return min_low;
}

//+------------------------------------------------------------------+
double GetResistance()
{
   double highs[];
   if(CopyHigh(_Symbol, PERIOD_M1, 0, SR_Lookback, highs) < SR_Lookback)
      return 0;
   
   double max_high = highs[0];
   for(int i = 1; i < ArraySize(highs); i++)
   {
      if(highs[i] > max_high)
         max_high = highs[i];
   }
   
   return max_high;
}

//+------------------------------------------------------------------+
bool TrendExhausted(string direction)
{
   if(direction == "BUY")
   {
      double high1 = iHigh(_Symbol, PERIOD_M1, 1);
      double high2 = iHigh(_Symbol, PERIOD_M1, 3);
      double high3 = iHigh(_Symbol, PERIOD_M1, 5);
      
      int rejections = 0;
      if(MathAbs(high1 - high2) < 1.0) rejections++;
      if(MathAbs(high2 - high3) < 1.0) rejections++;
      
      return (rejections >= 2);
   }
   else if(direction == "SELL")
   {
      double low1 = iLow(_Symbol, PERIOD_M1, 1);
      double low2 = iLow(_Symbol, PERIOD_M1, 3);
      double low3 = iLow(_Symbol, PERIOD_M1, 5);
      
      int rejections = 0;
      if(MathAbs(low1 - low2) < 1.0) rejections++;
      if(MathAbs(low2 - low3) < 1.0) rejections++;
      
      return (rejections >= 2);
   }
   
   return false;
}

//+------------------------------------------------------------------+
bool BreakoutDetected()
{
   double highest = iHigh(_Symbol, PERIOD_M1, 0);
   double lowest = iLow(_Symbol, PERIOD_M1, 5);
   double range = highest - lowest;
   
   return (range > Breakout_Range);
}

//+------------------------------------------------------------------+
bool HasOpenPosition()
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(PositionSelectByTicket(ticket))
      {
         if(PositionGetString(POSITION_SYMBOL) == _Symbol)
            return true;
      }
   }
   return false;
}

//+------------------------------------------------------------------+
bool HasPendingOrder()
{
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      ulong ticket = OrderGetTicket(i);
      if(OrderGetString(ORDER_SYMBOL) == _Symbol)
         return true;
   }
   return false;
}

//+------------------------------------------------------------------+
ulong GetPendingTicket()
{
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      ulong ticket = OrderGetTicket(i);
      if(OrderGetString(ORDER_SYMBOL) == _Symbol)
         return ticket;
   }
   return 0;
}

//+------------------------------------------------------------------+
bool PlaceLimitOrder(string direction, double entry_price, string mode)
{
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   int digits = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
   
   entry_price = NormalizeDouble(entry_price, digits);
   
   Print("Place ", direction, " LIMIT @ $", DoubleToString(entry_price, digits), " (", mode, ")");
   Print("BID: $", DoubleToString(bid, digits), " | ASK: $", DoubleToString(ask, digits));
   
   if(direction == "BUY")
   {
      if(entry_price >= ask)
      {
         Print("SKIP: BUY >= ASK");
         return false;
      }
      double dist = ask - entry_price;
      if(dist < Min_SR_Dist)
      {
         Print("SKIP: distance $", DoubleToString(dist, digits), " < min $", DoubleToString(Min_SR_Dist, digits));
         return false;
      }
   }
   else if(direction == "SELL")
   {
      if(entry_price <= bid)
      {
         Print("SKIP: SELL <= BID");
         return false;
      }
      double dist = entry_price - bid;
      if(dist < Min_SR_Dist)
      {
         Print("SKIP: distance $", DoubleToString(dist, digits), " < min $", DoubleToString(Min_SR_Dist, digits));
         return false;
      }
   }
   
   double tp_price = 0;
   if(mode == "TREND_FOLLOW")
   {
      // Adaptive TP untuk trend following
      if(direction == "BUY")
         tp_price = NormalizeDouble(entry_price + Trend_TP_Min, digits);
      else
         tp_price = NormalizeDouble(entry_price - Trend_TP_Min, digits);
   }
   else
   {
      // Fixed TP untuk reversal dan bounce
      if(direction == "BUY")
         tp_price = NormalizeDouble(entry_price + Reversal_TP, digits);
      else
         tp_price = NormalizeDouble(entry_price - Reversal_TP, digits);
   }
   
   // Emergency SL
   double sl_price = 0;
   if(Emergency_SL > 0)
   {
      if(direction == "BUY")
         sl_price = NormalizeDouble(entry_price - Emergency_SL, digits);
      else
         sl_price = NormalizeDouble(entry_price + Emergency_SL, digits);
   }
   
   MqlTradeRequest request = {};
   MqlTradeResult result = {};
   
   request.action    = TRADE_ACTION_PENDING;
   request.symbol    = _Symbol;
   request.volume    = LotSize;
   request.type      = (direction == "BUY") ? ORDER_TYPE_BUY_LIMIT : ORDER_TYPE_SELL_LIMIT;
   request.price     = entry_price;
   request.stoplimit = 0;
   request.sl        = sl_price;
   request.tp        = tp_price;
   request.deviation = 50;
   request.magic     = MagicNumber;
   request.comment   = mode;
   request.type_time = ORDER_TIME_GTC;
   request.type_filling = ORDER_FILLING_RETURN;
   
   Print("Send: ", EnumToString(request.type), " @ $", DoubleToString(entry_price, digits), 
         " | TP: $", DoubleToString(tp_price, digits),
         " | SL: $", DoubleToString(sl_price, digits));
   
   if(OrderSend(request, result))
   {
      if(result.retcode == TRADE_RETCODE_PLACED || result.retcode == TRADE_RETCODE_DONE)
      {
         Print("OK: #", result.order);
         
         // V12 DOUBLE PLAY: Place second order kalau enabled dan mode bukan BOUNCE
         if(Enable_Double_Play && !double_play_active && mode != "BOUNCE")
         {
            double second_entry = 0;
            if(direction == "BUY")
               second_entry = entry_price - Second_Order_Dist;  // Layer down
            else
               second_entry = entry_price + Second_Order_Dist;  // Layer up
            
            // Cek apakah second entry masih dalam range valid
            double current_price = (direction == "BUY") ? ask : bid;
            double dist_second = MathAbs(current_price - second_entry);
            
            if(dist_second >= Min_SR_Dist && dist_second <= Max_SR_Dist)
            {
               Print("=== DOUBLE PLAY: Second Order ===");
               if(PlaceSecondOrder(direction, second_entry, mode))
               {
                  double_play_active = true;
                  Print("DOUBLE PLAY ACTIVE: 2 orders placed");
               }
            }
            else
            {
               Print("DOUBLE PLAY SKIP: Second order distance invalid ($", DoubleToString(dist_second,2), ")");
            }
         }
         
         return true;
      }
   }
   
   Print("FAILED: ", result.retcode, " - ", result.comment);
   return false;
}

//+------------------------------------------------------------------+
//| Place Second Order - Double Play Layering                        |
//+------------------------------------------------------------------+
bool PlaceSecondOrder(string direction, double entry_price, string mode)
{
   int digits = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
   entry_price = NormalizeDouble(entry_price, digits);
   
   Print("SECOND ORDER: ", direction, " LIMIT @ $", DoubleToString(entry_price, digits));
   
   double tp_price = 0;
   if(mode == "TREND_FOLLOW")
   {
      if(direction == "BUY")
         tp_price = NormalizeDouble(entry_price + Trend_TP_Min, digits);
      else
         tp_price = NormalizeDouble(entry_price - Trend_TP_Min, digits);
   }
   else
   {
      if(direction == "BUY")
         tp_price = NormalizeDouble(entry_price + Reversal_TP, digits);
      else
         tp_price = NormalizeDouble(entry_price - Reversal_TP, digits);
   }
   
   // Emergency SL
   double sl_price = 0;
   if(Emergency_SL > 0)
   {
      if(direction == "BUY")
         sl_price = NormalizeDouble(entry_price - Emergency_SL, digits);
      else
         sl_price = NormalizeDouble(entry_price + Emergency_SL, digits);
   }
   
   MqlTradeRequest request = {};
   MqlTradeResult result = {};
   
   request.action    = TRADE_ACTION_PENDING;
   request.symbol    = _Symbol;
   request.volume    = Second_Order_Lot;  // Bisa beda lot size
   request.type      = (direction == "BUY") ? ORDER_TYPE_BUY_LIMIT : ORDER_TYPE_SELL_LIMIT;
   request.price     = entry_price;
   request.stoplimit = 0;
   request.sl        = sl_price;
   request.tp        = tp_price;
   request.deviation = 50;
   request.magic     = MagicNumber;
   request.comment   = mode + "_2ND";  // Tandai sebagai second order
   request.type_time = ORDER_TIME_GTC;
   request.type_filling = ORDER_FILLING_RETURN;
   
   Print("SECOND: Send ", EnumToString(request.type), " @ $", DoubleToString(entry_price, digits), 
         " | TP: $", DoubleToString(tp_price, digits),
         " | SL: $", DoubleToString(sl_price, digits),
         " | Lot: ", DoubleToString(Second_Order_Lot, 2));
   
   if(OrderSend(request, result))
   {
      if(result.retcode == TRADE_RETCODE_PLACED || result.retcode == TRADE_RETCODE_DONE)
      {
         second_order_ticket = result.order;
         Print("SECOND ORDER OK: #", result.order);
         return true;
      }
   }
   
   Print("SECOND ORDER FAILED: ", result.retcode, " - ", result.comment);
   return false;
}

//+------------------------------------------------------------------+
//| Update Trend for Each Timeframe (V12 NEW!)                      |
//+------------------------------------------------------------------+
void UpdateTFTrend()
{
   for(int i = 0; i < 6; i++)
   {
      double rsi = GetRSI(tf_array[i]);
      
      // Determine trend based on RSI
      if(rsi > 55)
         tf_trend[i] = TREND_BULLISH;
      else if(rsi < 45)
         tf_trend[i] = TREND_BEARISH;
      else
         tf_trend[i] = TREND_NEUTRAL;
   }
}

//+------------------------------------------------------------------+
//| Calculate Dynamic TP Based on Trend Strength (V12 NEW!)         |
//+------------------------------------------------------------------+
double CalculateDynamicTP()
{
   // Count bullish and bearish TFs
   int bullish_count = 0;
   int bearish_count = 0;
   
   for(int i = 0; i < 6; i++)
   {
      if(tf_trend[i] == TREND_BULLISH)
         bullish_count++;
      else if(tf_trend[i] == TREND_BEARISH)
         bearish_count++;
   }
   
   int aligned_count = MathMax(bullish_count, bearish_count);
   
   // Get ADX for trend strength
   int adx_handle = iADX(_Symbol, PERIOD_M15, 14);
   double adx_value = 0;
   if(adx_handle != INVALID_HANDLE)
   {
      double adx_buffer[];
      if(CopyBuffer(adx_handle, 0, 0, 1, adx_buffer) > 0)
         adx_value = adx_buffer[0];
      IndicatorRelease(adx_handle);
   }
   
   // Get RSI for momentum
   double rsi_value = GetRSI(PERIOD_M15);
   
   // Calculate TP based on strength
   double tp_multiplier = 1.0;
   
   // Strong trend: 4+ TFs aligned + ADX > 25 + RSI in trend zone
   if(aligned_count >= 4 && adx_value > 25)
   {
      if((bullish_count >= 4 && rsi_value > 55) || (bearish_count >= 4 && rsi_value < 45))
      {
         tp_multiplier = 2.0;  // 2x TP untuk strong trend
         Print("DYNAMIC TP: Strong trend detected! ", aligned_count, "/6 TFs aligned, ADX=", DoubleToString(adx_value, 1), ", RSI=", DoubleToString(rsi_value, 1), " -> TP x2");
      }
   }
   // Medium trend: 3 TFs aligned + ADX > 20
   else if(aligned_count >= 3 && adx_value > 20)
   {
      tp_multiplier = 1.5;  // 1.5x TP untuk medium trend
      Print("DYNAMIC TP: Medium trend detected! ", aligned_count, "/6 TFs aligned, ADX=", DoubleToString(adx_value, 1), " -> TP x1.5");
   }
   // Weak trend: default TP
   else
   {
      Print("DYNAMIC TP: Weak trend, using default TP");
   }
   
   return Reversal_TP * tp_multiplier;
}

//+------------------------------------------------------------------+
void SetTPOnFill()
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(!PositionSelectByTicket(ticket))
         continue;

      if(PositionGetString(POSITION_SYMBOL) != _Symbol)
         continue;

      double price_open = PositionGetDouble(POSITION_PRICE_OPEN);
      ENUM_POSITION_TYPE type = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
      
      // Check dan set TP kalau belum ada
      double current_tp = PositionGetDouble(POSITION_TP);
      double new_tp = current_tp;
      if(current_tp == 0)
      {
         // V12: Use dynamic TP based on trend strength
         double dyn_tp = CalculateDynamicTP();
         new_tp = (type == POSITION_TYPE_BUY) ? (price_open + dyn_tp) : (price_open - dyn_tp);
         new_tp = NormalizeDouble(new_tp, 2);
         Print("V12 Dynamic TP set: $", DoubleToString(dyn_tp, 2), " for position #", ticket);
      }
      
      // BUG FIX: Check dan set SL kalau belum ada (CRITICAL!)
      double current_sl = PositionGetDouble(POSITION_SL);
      double new_sl = current_sl;
      if(current_sl == 0 && Emergency_SL > 0)
      {
         new_sl = (type == POSITION_TYPE_BUY) ? (price_open - Emergency_SL) : (price_open + Emergency_SL);
         new_sl = NormalizeDouble(new_sl, 2);
         Print("CRITICAL: Position #", ticket, " has NO SL! Setting SL to $", DoubleToString(new_sl, 2));
      }
      
      // Kalau ada perubahan, modify position
      if(current_tp == 0 || (current_sl == 0 && Emergency_SL > 0))
      {
         MqlTradeRequest request = {};
         MqlTradeResult result = {};

         request.action   = TRADE_ACTION_SLTP;
         request.position = ticket;
         request.tp       = new_tp;
         request.sl       = new_sl;

         if(OrderSend(request, result))
         {
            if(current_tp == 0)
               Print("TP set: #", ticket, " -> $", DoubleToString(new_tp, 2));
            if(current_sl == 0 && Emergency_SL > 0)
               Print("SL set: #", ticket, " -> $", DoubleToString(new_sl, 2));
         }
      }
   }
}

//+------------------------------------------------------------------+
// TREND RIDER EXIT - Dynamic exit based on momentum (V10 CRITICAL!)
// Hold position selama RSI masih kuat, close hanya kalau momentum mati
// Cek SETIAP TICK untuk maximize profit
void TrendRiderExit()
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(!PositionSelectByTicket(ticket)) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if(PositionGetInteger(POSITION_MAGIC) != MagicNumber) continue;
      
      double profit = PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
      ENUM_POSITION_TYPE type = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
      
      // Hanya aktif kalau sudah profit >= Min_Profit_For_RSI_Exit
      if(profit < Min_Profit_For_RSI_Exit) continue;
      
      // Cek M1 RSI untuk momentum
      double m1_rsi = GetRSI(PERIOD_M1);
      bool should_close = false;
      string reason = "";
      
      // BUY: close kalau M1 RSI < Exit_RSI_Buy (momentum beli melemah)
      if(type == POSITION_TYPE_BUY && m1_rsi < Exit_RSI_Buy)
      {
         should_close = true;
         reason = "M1 RSI " + DoubleToString(m1_rsi, 1) + " < " + DoubleToString(Exit_RSI_Buy, 0) + " (momentum dead)";
      }
      
      // SELL: close kalau M1 RSI > Exit_RSI_Sell (momentum jual melemah)
      if(type == POSITION_TYPE_SELL && m1_rsi > Exit_RSI_Sell)
      {
         should_close = true;
         reason = "M1 RSI " + DoubleToString(m1_rsi, 1) + " > " + DoubleToString(Exit_RSI_Sell, 0) + " (momentum dead)";
      }
      
      if(should_close)
      {
         Print("=== TREND RIDER EXIT === #", ticket);
         Print("Profit: $", DoubleToString(profit, 2), " | ", reason);
         Print("Momentum died - lock profit!");
         trade.PositionClose(ticket);
         ResetCycle();
         return;
      }
      else
      {
         // RSI masih kuat, HOLD position
         if(TimeCurrent() % 30 == 0)  // Print setiap 30 detik
         {
            Print("TREND RIDER HOLD #", ticket, " | Profit: $", DoubleToString(profit, 2), 
                  " | M1 RSI: ", DoubleToString(m1_rsi, 1), " (still strong, riding...)");
         }
      }
   }
}

//+------------------------------------------------------------------+
// TRAILING PROFIT LOCK - Kunci profit yang sudah didapat (V10 CRITICAL!)
// Setelah profit > threshold, aktifkan trailing stop (SL bergerak maju)
// Contoh: profit $10 → lock $7 (70%), profit $100 → lock $70
// SL hanya maju, tidak pernah mundur!
void TrailingProfitLock()
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(!PositionSelectByTicket(ticket)) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if(PositionGetInteger(POSITION_MAGIC) != MagicNumber) continue;
      
      double profit = PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
      ENUM_POSITION_TYPE type = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
      
      // Hanya aktif kalau profit sudah mencapai threshold
      if(profit < Trail_Activation_Profit) continue;
      
      double current_sl = PositionGetDouble(POSITION_SL);
      double current_price = PositionGetDouble(POSITION_PRICE_CURRENT);
      double entry_price = PositionGetDouble(POSITION_PRICE_OPEN);
      
      // Hitung trail distance = 70% dari current profit
      double trail_distance = profit * (Trail_Lock_Percent / 100.0);
      double new_sl = 0;
      
      if(type == POSITION_TYPE_BUY)
      {
         // BUY: SL di bawah current price
         new_sl = NormalizeDouble(current_price - trail_distance, 2);
         
         // Hanya modify kalau new_sl > current_sl (SL hanya maju)
         if(new_sl > current_sl + 0.01)
         {
            Print("=== TRAILING LOCK === #", ticket);
            Print("Profit: $", DoubleToString(profit, 2), " | Lock: $", DoubleToString(trail_distance, 2), " (", DoubleToString(Trail_Lock_Percent, 0), "%)");
            Print("Move SL: $", DoubleToString(current_sl, 2), " → $", DoubleToString(new_sl, 2));
            trade.PositionModify(ticket, new_sl, PositionGetDouble(POSITION_TP));
         }
      }
      else if(type == POSITION_TYPE_SELL)
      {
         // SELL: SL di atas current price
         new_sl = NormalizeDouble(current_price + trail_distance, 2);
         
         // Hanya modify kalau new_sl < current_sl (SL hanya maju)
         if(new_sl < current_sl - 0.01)
         {
            Print("=== TRAILING LOCK === #", ticket);
            Print("Profit: $", DoubleToString(profit, 2), " | Lock: $", DoubleToString(trail_distance, 2), " (", DoubleToString(Trail_Lock_Percent, 0), "%)");
            Print("Move SL: $", DoubleToString(current_sl, 2), " → $", DoubleToString(new_sl, 2));
            trade.PositionModify(ticket, new_sl, PositionGetDouble(POSITION_TP));
         }
      }
   }
}

//+------------------------------------------------------------------+
// HARD STOP LOSS - Kill switch anti-slippage (V8 CRITICAL!)
// Cek SETIAP TICK: kalau floating loss > Hard_Stop_Loss -> force close
// Ini bypass slippage karena kita close at market price langsung
void HardStopLoss()
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(!PositionSelectByTicket(ticket)) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if(PositionGetInteger(POSITION_MAGIC) != MagicNumber) continue;
      
      double profit = PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
      
      // Force close kalau loss melebihi batas
      if(profit < -Hard_Stop_Loss)
      {
         Print("!!! HARD STOP LOSS !!! #", ticket, " loss $", DoubleToString(profit, 2), 
               " > -$", DoubleToString(Hard_Stop_Loss, 1));
         Print("Force close at market - bypass slippage!");
         trade.PositionClose(ticket);
         ResetCycle();
         return;
      }
   }
}

//+------------------------------------------------------------------+
// SAFETY NET SL - FIXED, tidak pernah pindah (V7 CRITICAL!)
// Cek SETIAP TICK: kalau ada position TANPA SL, langsung set SL $8 FIXED
// Sekali set, tidak berubah, tidak trailing, tidak adjust
void SafetyNetSL()
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(!PositionSelectByTicket(ticket)) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if(PositionGetInteger(POSITION_MAGIC) != MagicNumber) continue;
      
      double current_sl = PositionGetDouble(POSITION_SL);
      double current_tp = PositionGetDouble(POSITION_TP);
      double price_open = PositionGetDouble(POSITION_PRICE_OPEN);
      ENUM_POSITION_TYPE type = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
      
      // Hanya set kalau SL = 0 (tidak ada SL sama sekali)
      if(current_sl > 0) continue;  // Sudah ada SL, JANGAN sentuh!
      
      double new_sl = 0;
      if(type == POSITION_TYPE_BUY)
         new_sl = NormalizeDouble(price_open - Emergency_SL, 2);
      else
         new_sl = NormalizeDouble(price_open + Emergency_SL, 2);
      
      // Pastikan TP ikut di-set juga kalau belum ada
      double new_tp = current_tp;
      if(current_tp == 0)
      {
         if(type == POSITION_TYPE_BUY)
            new_tp = NormalizeDouble(price_open + Reversal_TP, 2);
         else
            new_tp = NormalizeDouble(price_open - Reversal_TP, 2);
      }
      
      MqlTradeRequest request = {};
      MqlTradeResult result = {};
      request.action   = TRADE_ACTION_SLTP;
      request.position = ticket;
      request.tp       = new_tp;
      request.sl       = new_sl;
      
      if(OrderSend(request, result))
      {
         Print("SAFETY NET: Position #", ticket, " SL set FIXED $", 
               DoubleToString(Emergency_SL, 1), " from entry @ $", 
               DoubleToString(price_open, 2), " -> SL $", DoubleToString(new_sl, 2));
      }
      else
      {
         Print("SAFETY NET FAILED: #", ticket, " retcode=", result.retcode, 
               " - ", result.comment);
      }
   }
}

//+------------------------------------------------------------------+
//| NEWS FILTER - Check Economic Calendar (V12 NEW!)                 |
//+------------------------------------------------------------------+
bool NewsFilterCheck()
{
   if(!Enable_News_Filter)
      return true;  // Filter disabled, allow entry
   
   datetime current_time = TimeCurrent();
   
   // Cek apakah kita sudah punya next news info
   if(next_news_time > 0)
   {
      // Hitung jarak ke news
      long seconds_to_news = (long)(next_news_time - current_time);
      long minutes_to_news = seconds_to_news / 60;
      
      // Skip kalau terlalu dekat dengan news (before)
      if(minutes_to_news >= 0 && minutes_to_news <= News_Minutes_Before)
      {
         Print("=== NEWS FILTER: SKIP ENTRY ===");
         Print("News: ", next_news_name, " in ", minutes_to_news, " minutes");
         Print("Impact: ", (next_news_impact == 3 ? "HIGH" : (next_news_impact == 2 ? "MEDIUM" : "LOW")));
         Print("Wait ", News_Minutes_Before, " min before news");
         return false;
      }
      
      // Skip kalau baru saja news (after)
      long seconds_after_news = (long)(current_time - next_news_time);
      long minutes_after_news = seconds_after_news / 60;
      if(minutes_after_news >= 0 && minutes_after_news <= News_Minutes_After)
      {
         Print("=== NEWS FILTER: SKIP ENTRY ===");
         Print("News: ", next_news_name, " was ", minutes_after_news, " minutes ago");
         Print("Wait ", News_Minutes_After, " min after news");
         return false;
      }
   }
   
   // Refresh news info setiap 5 menit (untuk efisiensi)
   static datetime last_news_check = 0;
   if(current_time - last_news_check < 300)  // 5 menit
      return true;
   last_news_check = current_time;
   
   // Get calendar events untuk next 2 jam
   datetime time_from = current_time;
   datetime time_to = current_time + 7200;  // +2 jam
   
   int calendar_id = -1;
   MqlCalendarValue values[];
   
   // Filter countries
   string countries[];
   StringSplit(News_Countries, ',', countries);
   
   bool found_news = false;
   
   for(int c = 0; c < ArraySize(countries); c++)
   {
      string country = countries[c];
      StringTrimLeft(country);
      StringTrimRight(country);
      
      // Get calendar events
      if(CalendarValueHistory(values, time_from, time_to, country) > 0)
      {
         // Cari news dengan impact >= threshold
         for(int i = 0; i < ArraySize(values); i++)
         {
            int impact = (int)values[i].impact_type;
            
            if(impact >= News_Min_Impact)
            {
               // Found high-impact news!
               next_news_time = values[i].time;
               // FIX: event_name tidak ada di MqlCalendarValue, lookup via event_id
               MqlCalendarEvent cal_event;
               if(CalendarEventById(values[i].event_id, cal_event))
                  next_news_name = cal_event.name;
               else
                  next_news_name = "Event #" + IntegerToString(values[i].event_id);
               next_news_impact = impact;
               found_news = true;
               
               Print("=== NEWS ALERT ===");
               Print("Next: ", next_news_name);
               Print("Time: ", TimeToString(next_news_time, TIME_DATE|TIME_MINUTES));
               Print("Impact: ", (impact == 3 ? "HIGH" : (impact == 2 ? "MEDIUM" : "LOW")));
               Print("Country: ", country);
               Print("Skip window: ", News_Minutes_Before, "min before & ", News_Minutes_After, "min after");
               
               // Cek apakah terlalu dekat sekarang
               long seconds_to_news = (long)(next_news_time - current_time);
               long minutes_to_news = seconds_to_news / 60;
               
               if(minutes_to_news >= 0 && minutes_to_news <= News_Minutes_Before)
               {
                  Print("WARNING: News in ", minutes_to_news, " minutes - SKIP ENTRY NOW!");
                  return false;
               }
               
               break;  // Found first news, stop searching
            }
         }
         
         if(found_news)
            break;
      }
   }
   
   if(!found_news)
   {
      // No news found, reset
      next_news_time = 0;
      next_news_name = "";
      next_news_impact = 0;
   }
   
   return true;  // No news conflict, allow entry
}

//+------------------------------------------------------------------+
// PRE-FILL OVERBOUGHT GUARD (V7 CRITICAL!)
// Cek kondisi market TERUS-MENERUS sebelum order fill
// Kalau 2/3 TF overbought (BUY) atau oversold (SELL) -> CANCEL
void PreFillOverboughtCheck()
{
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      ulong ticket = OrderGetTicket(i);
      if(ticket == 0) continue;
      if(OrderGetInteger(ORDER_MAGIC) != MagicNumber) continue;
      if(OrderGetString(ORDER_SYMBOL) != _Symbol) continue;
      
      double order_price = OrderGetDouble(ORDER_PRICE_OPEN);
      ENUM_ORDER_TYPE type = (ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE);
      double current_ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
      double current_bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
      
      // Hitung jarak price ke entry
      double distance = 0;
      if(type == ORDER_TYPE_BUY_LIMIT)
         distance = current_ask - order_price;
      else if(type == ORDER_TYPE_SELL_LIMIT)
         distance = order_price - current_bid;
      
      // Hanya cek kalau price SUDAH DEKAT (dalam Prefill_Check_Dist)
      if(distance > Prefill_Check_Dist || distance < 0)
         continue;
      
      // RSI dari 3 timeframe
      double m5_rsi  = GetRSI(PERIOD_M5);
      double m15_rsi = GetRSI(PERIOD_M15);
      double h1_rsi  = GetRSI(PERIOD_H1);
      
      int ob_count = 0;
      int os_count = 0;
      
      if(m5_rsi > Prefill_OB_Threshold) ob_count++;
      if(m15_rsi > Prefill_OB_Threshold) ob_count++;
      if(h1_rsi > Prefill_OB_Threshold) ob_count++;
      
      if(m5_rsi < Prefill_OS_Threshold) os_count++;
      if(m15_rsi < Prefill_OS_Threshold) os_count++;
      if(h1_rsi < Prefill_OS_Threshold) os_count++;
      
      // V13: DIRECTION-AWARE OB/OS GUARD
      // BUY + OB = CANCEL (momentum LAWAN - mau beli tapi harga sudah jenuh beli)
      // BUY + OS = SAFE (momentum SEARAH - mau beli saat oversold = bounce opportunity)
      // SELL + OS = CANCEL (momentum LAWAN - mau jual tapi harga sudah jenuh jual)
      // SELL + OB = SAFE (momentum SEARAH - mau jual saat overbought = rejection opportunity)
      
      if(type == ORDER_TYPE_BUY_LIMIT)
      {
         // BUY: cancel kalau 2/3 TF overbought (MOMENTUM LAWAN)
         if(ob_count >= 2)
         {
            Print("=== PRE-FILL GUARD: CANCEL BUY #", ticket, " ===");
            Print("Dist $", DoubleToString(distance,2), " | M5=", DoubleToString(m5_rsi,1),
                  " M15=", DoubleToString(m15_rsi,1), " H1=", DoubleToString(h1_rsi,1));
            Print(ob_count, "/3 TF overbought - MOMENTUM LAWAN (BUY vs OB)!");
            trade.OrderDelete(ticket);
            if(ticket == second_order_ticket)
            {
               second_order_ticket = 0;
               Print("Second order cancelled by PreFill guard");
            }
            continue;
         }
         // BUY + OS = SEARAH (bounce opportunity) - SAFE, jangan cancel!
         else if(os_count >= 2)
         {
            Print("=== PRE-FILL GUARD: BUY #", ticket, " SAFE ===");
            Print("Dist $", DoubleToString(distance,2), " | M5=", DoubleToString(m5_rsi,1),
                  " M15=", DoubleToString(m15_rsi,1), " H1=", DoubleToString(h1_rsi,1));
            Print(os_count, "/3 TF oversold - MOMENTUM SEARAH (BUY saat OS = bounce)!");
         }
      }
      
      if(type == ORDER_TYPE_SELL_LIMIT)
      {
         // SELL: cancel kalau 2/3 TF oversold (MOMENTUM LAWAN)
         if(os_count >= 2)
         {
            Print("=== PRE-FILL GUARD: CANCEL SELL #", ticket, " ===");
            Print("Dist $", DoubleToString(distance,2), " | M5=", DoubleToString(m5_rsi,1),
                  " M15=", DoubleToString(m15_rsi,1), " H1=", DoubleToString(h1_rsi,1));
            Print(os_count, "/3 TF oversold - MOMENTUM LAWAN (SELL vs OS)!");
            trade.OrderDelete(ticket);
            if(ticket == second_order_ticket)
            {
               second_order_ticket = 0;
               Print("Second order cancelled by PreFill guard");
            }
            continue;
         }
         // SELL + OB = SEARAH (rejection opportunity) - SAFE, jangan cancel!
         else if(ob_count >= 2)
         {
            Print("=== PRE-FILL GUARD: SELL #", ticket, " SAFE ===");
            Print("Dist $", DoubleToString(distance,2), " | M5=", DoubleToString(m5_rsi,1),
                  " M15=", DoubleToString(m15_rsi,1), " H1=", DoubleToString(h1_rsi,1));
            Print(ob_count, "/3 TF overbought - MOMENTUM SEARAH (SELL saat OB = rejection)!");
         }
      }
   }
}
//+------------------------------------------------------------------+
