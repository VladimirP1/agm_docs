#include <stdint.h>

#define REG(a)      (*(volatile uint32_t *)(a))
#define RES         ((volatile uint32_t *)0x1FFF0800u)

#define SYSCTL      0x40016000u
#define FAB_CNT     0x60000008u
#define CAP_CNT     0x60000018u
#define CAP_DELTA   0x6000001Cu
#define CAP_CLEAR   0x60000020u

#define UART        0x40017000u

static void wait_fabric(uint32_t ticks)
{
    uint32_t start = REG(FAB_CNT);
    while ((uint32_t)(REG(FAB_CNT) - start) < ticks) {
    }
}

int main(void)
{
    uint32_t s = REG(SYSCTL);
    s |= 1u;
    REG(SYSCTL) = s;
    __asm__ volatile ("dsb\n\tisb" ::: "memory");

    for (uint32_t i = 0; i < 16u; i++)
        RES[i] = 0u;
    RES[0] = 0x55415254u;          /* "UART" */

    REG(UART + 0x30) = 0u;
    REG(UART + 0x38) = 0u;
    REG(UART + 0x44) = 0x7FFu;
    REG(UART + 0x24) = 1u;         /* IBRD */
    REG(UART + 0x28) = 0u;         /* FBRD */
    REG(UART + 0x2C) = 0x70u;      /* 8N1, FIFO */
    REG(UART + 0x30) = 0x301u;     /* UARTEN | TXE | RXE */

    REG(CAP_CLEAR) = 1u;
    for (uint32_t i = 0; i < 8u; i++)
        REG(UART + 0x00) = 0x00u;  /* frames of 0x00: one rising edge per stop bit */

    wait_fabric(5000000u);         /* 100 ms */

    RES[1] = REG(CAP_CNT);
    RES[2] = REG(CAP_DELTA);
    RES[3] = REG(UART + 0x18);     /* FR */
    RES[4] = REG(UART + 0x24);     /* IBRD readback */
    RES[5] = 0xD0DEu;

    for (;;) {
    }
}
