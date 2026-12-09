#include <stdint.h>

extern uint32_t __stack_top__;
extern uint32_t __bss_start__;
extern uint32_t __bss_end__;
extern void Reset_Handler(void);
extern int main(void);

static void Default_Handler(void)
{
    __asm__ volatile ("cpsid i" ::: "memory");
    for (;;) {
        __asm__ volatile ("nop");
    }
}

/* IRQ 10 is the MCU UART.  A driver may provide a strong override. */
__attribute__((weak)) void UART_IRQHandler(void)
{
    Default_Handler();
}

typedef void (*handler_t)(void);
struct vector_table {
    const uint32_t *initial_sp;
    handler_t reset;
    handler_t exceptions[14];
    handler_t interrupts[32];
};

#define D Default_Handler
__attribute__((section(".vectors"), used, aligned(256)))
const struct vector_table vectors = {
    .initial_sp = &__stack_top__,
    .reset = Reset_Handler,
    .exceptions = {
        D, D, D, D, D, 0, 0, 0, 0, D, D, 0, D, D
    },
    .interrupts = {
        D, D, D, D, D, D, D, D,
        D, D, UART_IRQHandler, D, D, D, D, D,
        D, D, D, D, D, D, D, D,
        D, D, D, D, D, D, D, D
    }
};
#undef D

void startup(void)
{
    /* PRIMASK stays set for polling-only applications; interrupt drivers
     * such as mcu_uart_init() clear it after configuring their peripheral. */
    *(volatile uint32_t *)0xE000E010u = 0u; /* Disable inherited SysTick. */
    *(volatile uint32_t *)0xE000E180u = UINT32_MAX; /* NVIC ICER0. */
    *(volatile uint32_t *)0xE000E280u = UINT32_MAX; /* NVIC ICPR0. */
    *(volatile uint32_t *)0xE000ED08u = (uint32_t)(uintptr_t)&vectors;
    __asm__ volatile ("dsb\n\tisb" ::: "memory");

    /* Initialized .data is already loaded inline at its runtime address. */
    for (uint32_t *p = &__bss_start__; p < &__bss_end__; ++p) {
        *p = 0u;
    }
    (void)main();
    Default_Handler();
}
