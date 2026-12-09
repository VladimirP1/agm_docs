#include <stdint.h>

#define REG(a)      (*(volatile uint32_t *)(a))
#define RES         ((volatile uint32_t *)0x1FFF0800u)

#define SYSCTL      0x40016000u
#define FABRIC      0x60000000u
#define FAB_CNT     (FABRIC + 0x08u)

#define T0          0x40010000u
#define T1          0x40011000u
#define UART        0x40017000u

#define NVIC_ISER0  0xE000E100u
#define NVIC_ICER0  0xE000E180u
#define NVIC_IPR    0xE000E400u
#define VTOR        0xE000ED08u

volatile uint32_t last_ipsr;
volatile uint32_t irq_count;

static void wait_fabric(uint32_t ticks)
{
    uint32_t start = REG(FAB_CNT);
    while ((uint32_t)(REG(FAB_CNT) - start) < ticks) {
    }
}

void irq_handler(void)
{
    uint32_t ipsr;
    __asm__ volatile ("mrs %0, ipsr" : "=r" (ipsr));
    last_ipsr = ipsr;
    irq_count++;
    if (ipsr == 20u) REG(T0 + 0x0C) = 1u;      /* Timer0 IRQ4 */
    if (ipsr == 21u) REG(T1 + 0x0C) = 1u;      /* Timer1 IRQ5 */
    if (ipsr == 26u) REG(UART + 0x44) = 0x7FFu;/* UART IRQ10 */
    REG(NVIC_ICER0) = 0xFFFFFFFFu;             /* stop storms */
}

static void set_vector(uint32_t irq)
{
    ((volatile uint32_t *)0x1FFF0000u)[16u + irq] =
        ((uint32_t)irq_handler) | 1u;
    __asm__ volatile ("dsb\n\tisb" ::: "memory");
}

static uint32_t timer_measure(uint32_t base, uint32_t *v0p, uint32_t *fdelta)
{
    REG(base + 0x08) = 0x02u;          /* free-running, 32-bit, no IRQ */
    REG(base + 0x00) = 0xFFFFFFFFu;
    REG(base + 0x08) = 0x82u;          /* enable */

    uint32_t f0 = REG(FAB_CNT);
    uint32_t v0 = REG(base + 0x04);
    wait_fabric(5000000u);             /* 100 ms at 50 MHz */
    uint32_t f1 = REG(FAB_CNT);
    uint32_t v1 = REG(base + 0x04);
    REG(base + 0x08) = 0x02u;          /* stop */

    *v0p = v0;
    *fdelta = (uint32_t)(f1 - f0);
    return v1;
}

static uint32_t timer_irq(uint32_t base, uint32_t irq)
{
    REG(base + 0x0C) = 1u;
    REG(base + 0x08) = 0x42u;          /* periodic, 32-bit, IRQ masked */
    REG(base + 0x00) = 500000u;
    REG(base + 0x08) = 0x62u;          /* periodic, IntEnable, 32-bit */

    set_vector(irq);
    last_ipsr = 0;
    irq_count = 0;
    REG(NVIC_ISER0) = 1u << irq;
    REG(base + 0x08) = 0xE2u;          /* enable */
    __asm__ volatile ("cpsie i" ::: "memory");
    wait_fabric(1000000u);             /* 20 ms */
    REG(NVIC_ICER0) = 1u << irq;
    REG(base + 0x08) = 0x62u;          /* stop */
    return last_ipsr;
}

static uint32_t uart_irq(void)
{
    REG(UART + 0x30) = 0u;
    REG(UART + 0x38) = 0u;
    REG(UART + 0x44) = 0x7FFu;
    REG(UART + 0x24) = 27u;            /* IBRD */
    REG(UART + 0x28) = 8u;             /* FBRD */
    REG(UART + 0x2C) = 0x70u;          /* 8N1, FIFO */
    REG(UART + 0x30) = 0x301u;         /* UARTEN | TXE | RXE */

    set_vector(10u);
    last_ipsr = 0;
    irq_count = 0;
    REG(UART + 0x38) = 0x20u;          /* TXIM */
    REG(NVIC_ISER0) = 1u << 10;
    REG(UART + 0x00) = 'A';
    __asm__ volatile ("cpsie i" ::: "memory");
    wait_fabric(100000u);              /* 2 ms */
    REG(NVIC_ICER0) = 1u << 10;
    REG(UART + 0x38) = 0u;
    return last_ipsr;
}

int main(void)
{
    uint32_t s = REG(SYSCTL);
    s |= 1u;
    REG(SYSCTL) = s;
    __asm__ volatile ("dsb\n\tisb" ::: "memory");

    for (uint32_t i = 0; i < 32u; i++)
        RES[i] = 0u;
    RES[0] = 0x54455354u;              /* "TEST" */

    REG(NVIC_IPR + 4u) = 0xFFu;
    RES[1] = REG(NVIC_IPR + 4u) & 0xFFu;
    REG(NVIC_IPR + 4u) = 0x00u;
    RES[2] = REG(NVIC_IPR + 4u) & 0xFFu;
    REG(NVIC_IPR + 10u) = 0xFFu;
    RES[3] = REG(NVIC_IPR + 10u) & 0xFFu;

    uint32_t v0, fd;
    uint32_t v1 = timer_measure(T0, &v0, &fd);
    RES[4] = v0;
    RES[5] = v1;
    RES[6] = fd;

    v1 = timer_measure(T1, &v0, &fd);
    RES[7] = v0;
    RES[8] = v1;
    RES[9] = fd;

    RES[10] = timer_irq(T0, 4u);
    RES[11] = irq_count;
    RES[12] = timer_irq(T1, 5u);
    RES[13] = irq_count;

    RES[14] = uart_irq();
    RES[15] = irq_count;

    RES[16] = 0xD0DEu;                 /* done */
    for (;;) {
    }
}
