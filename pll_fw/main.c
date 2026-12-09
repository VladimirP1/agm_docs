#include <stdint.h>
#include "mcu_uart.h"
#define REG(a) (*(volatile uint32_t *)(a))
#define SYSCTL 0x40016000u
#define AHB 0x60000000u
int main(void)
{
    uint32_t s = REG(SYSCTL);
    s |= 1u;
    REG(SYSCTL) = s;
    __asm__ volatile ("dsb\n\tisb" ::: "memory");
    mcu_uart_init();
    const char msg[] = "PLL100 OK\n";
    mcu_uart_write((const uint8_t *)msg, sizeof(msg) - 1u);
    uint32_t led = 0;
    uint32_t last = REG(AHB + 0x08u);
    for (;;) {
        uint32_t now = REG(AHB + 0x08u);
        if ((uint32_t)(now - last) >= 50000000u) {
            last += 50000000u;
            led ^= 1u;
            REG(AHB + 0x0Cu) = led;
        }
    }
}
