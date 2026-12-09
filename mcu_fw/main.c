#include <stdint.h>
#include "mcu_uart.h"

#define REG32(a) (*(volatile uint32_t *)(a))
#define SYSCTL   0x40016000u
#define AHB      0x60000000u

#define AHB_ID       (AHB + 0x00u)
#define AHB_COUNTER  (AHB + 0x08u)
#define AHB_LED      (AHB + 0x0Cu)

/* 100 ms per character; '-' = off, '.' = on. */
static const char pattern[] = "----.-.----";
#define PATTERN_LEN ((uint32_t)(sizeof(pattern) - 1u))
#define SLOT_TICKS  5000000u        /* 100 ms at 50 MHz */

static void delay_ticks(uint32_t ticks)
{
    uint32_t start = REG32(AHB_COUNTER);
    while ((uint32_t)(REG32(AHB_COUNTER) - start) < ticks) {
    }
}

int main(void)
{
    uint32_t s = REG32(SYSCTL);
    s |= 1u;                       /* EXTAHBEN */
    REG32(SYSCTL) = s;
    __asm__ volatile ("dsb\n\tisb" ::: "memory");

    mcu_uart_init();
    const char banner[] = "MCU BLINK id=";
    mcu_uart_write((const uint8_t *)banner, sizeof(banner) - 1u);

    uint32_t id = REG32(AHB_ID);
    char hex[9];
    for (int i = 0; i < 8; i++) {
        uint32_t nib = (id >> (28 - 4 * i)) & 0xFu;
        hex[i] = (char)(nib < 10 ? '0' + nib : 'a' + nib - 10);
    }
    hex[8] = '\n';
    mcu_uart_write((const uint8_t *)hex, 9);

    uint32_t idx = 0;
    for (;;) {
        uint32_t on = (pattern[idx] == '-') ? 1u : 0u;
        REG32(AHB_LED) = on;
        delay_ticks(SLOT_TICKS);
        if (++idx == PATTERN_LEN)
            idx = 0;
    }
}
