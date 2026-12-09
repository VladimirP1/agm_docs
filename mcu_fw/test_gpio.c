#include <stdint.h>

#define REG(a)      (*(volatile uint32_t *)(a))
#define RES         ((volatile uint32_t *)0x1FFF0800u)

#define SYSCTL      0x40016000u
#define FAB_CNT     0x60000008u
#define GPIO_DRIVE  0x60000010u

#define GPIO0       0x40012000u
#define GPIO1       0x40013000u
#define GPIO2       0x40014000u

#define NVIC_ISER0  0xE000E100u
#define NVIC_ICER0  0xE000E180u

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
    REG(GPIO0 + 0x41C) = 0xFFu;
    REG(GPIO1 + 0x41C) = 0xFFu;
    REG(GPIO2 + 0x41C) = 0xFFu;
    REG(NVIC_ICER0) = 0xFFFFFFFFu;
}

static void set_vector(uint32_t irq)
{
    ((volatile uint32_t *)0x1FFF0000u)[16u + irq] =
        ((uint32_t)irq_handler) | 1u;
    __asm__ volatile ("dsb\n\tisb" ::: "memory");
}

static uint32_t gpio_irq(uint32_t base, uint32_t irq, uint32_t drive_bit)
{
    REG(base + 0x41C) = 0xFFu;
    REG(base + 0x400) = 0x00u;   /* input */
    REG(base + 0x404) = 0x00u;   /* edge */
    REG(base + 0x408) = 0x01u;   /* both edges, pin 0 */
    REG(base + 0x410) = 0x01u;   /* interrupt enable, pin 0 */

    set_vector(irq);
    last_ipsr = 0;
    irq_count = 0;
    REG(NVIC_ISER0) = 1u << irq;
    __asm__ volatile ("cpsie i" ::: "memory");

    REG(GPIO_DRIVE) = drive_bit;   /* fabric drives the MCU GPIO input */
    wait_fabric(100000u);
    REG(GPIO_DRIVE) = 0u;
    wait_fabric(100000u);

    REG(NVIC_ICER0) = 1u << irq;
    return last_ipsr;
}

int main(void)
{
    uint32_t s = REG(SYSCTL);
    s |= 1u;
    REG(SYSCTL) = s;
    __asm__ volatile ("dsb\n\tisb" ::: "memory");

    for (uint32_t i = 0; i < 16u; i++)
        RES[i] = 0u;
    RES[0] = 0x4750494Fu;        /* "GPIO" */

    RES[1] = gpio_irq(GPIO0, 11u, 0x000001u);
    RES[2] = REG(GPIO0 + 0x414) & 0xFFu;
    RES[3] = gpio_irq(GPIO1, 12u, 0x000100u);
    RES[4] = REG(GPIO1 + 0x414) & 0xFFu;
    RES[5] = gpio_irq(GPIO2, 9u, 0x010000u);
    RES[6] = REG(GPIO2 + 0x414) & 0xFFu;

    RES[7] = 0xD0DEu;
    for (;;) {
    }
}
