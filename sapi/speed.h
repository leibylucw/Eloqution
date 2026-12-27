#ifndef RELOQ_SAPI_SPEED_H
#define RELOQ_SAPI_SPEED_H
#include <stdint.h>
/* SAPI5IBMTTS uses ECI 60 + 10*(SAPI rate + XML adjustment), bounded by
 * ECI's 0..250 range. Clamp after combining controls, not at SAPI +10. */
static int sapi_native_speed(int32_t rate,int32_t adjustment,int boost)
{
    int64_t native=60+10*((int64_t)rate+adjustment);
    if(native<0)native=0;if(native>250)native=250;
    if(boost){native=(8*native+2)/5;if(native>250)native=250;}
    return (int)native;
}
/* The combined SAPI rate on ReLoq's universal 0..100 scale: -10..10 covers it
 * in steps of five, which is also how NVDA's SAPI5 driver sends its rate. */
static inline int sapi_rate_percent(int32_t rate,int32_t adjustment)
{
    int64_t percent=50+5*((int64_t)rate+adjustment);
    return percent<0?0:percent>100?100:(int)percent;
}
#endif
