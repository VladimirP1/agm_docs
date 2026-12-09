/*
 * mcu_uart.c — interrupt-driven TX for the AGM hard Cortex-M3 UART (PL011).
 *
 * Single producer (mcu_uart_write) / single consumer (UART_IRQHandler) ring.
 * The ISR fills until UART_FR.TXFF or MCU_UART_TX_BATCH; the FIFO depth is
 * deliberately not assumed.  IFLS TX watermark is 1/8, so the trigger scales
 * with whatever depth the UART actually has.
 */
#include "mcu_uart.h"
#include "irq.h"

#if (MCU_UART_TX_RING_SIZE == 0u) || ((MCU_UART_TX_RING_SIZE & (MCU_UART_TX_RING_SIZE - 1u)) != 0u)
#error "MCU_UART_TX_RING_SIZE must be a power of two"
#endif
#if MCU_UART_TX_RING_SIZE > 65536u
#error "MCU_UART_TX_RING_SIZE must fit the 16-bit head/tail indices"
#endif
#if MCU_UART_TX_BATCH == 0u
#error "MCU_UART_TX_BATCH must be nonzero"
#endif

#if (MCU_UART_RX_RING_SIZE == 0u) || ((MCU_UART_RX_RING_SIZE & (MCU_UART_RX_RING_SIZE - 1u)) != 0u)
#error "MCU_UART_RX_RING_SIZE must be a power of two"
#endif
#if MCU_UART_RX_RING_SIZE > 65536u
#error "MCU_UART_RX_RING_SIZE must fit the 16-bit head/tail indices"
#endif

#define UART_BASE       0x40017000u
#define UART_DR         (UART_BASE + 0x00u)
#define UART_FR         (UART_BASE + 0x18u)
#define UART_IBRD       (UART_BASE + 0x24u)
#define UART_FBRD       (UART_BASE + 0x28u)
#define UART_LCR_H      (UART_BASE + 0x2Cu)
#define UART_CR         (UART_BASE + 0x30u)
#define UART_IFLS       (UART_BASE + 0x34u)
#define UART_IMSC       (UART_BASE + 0x38u)
#define UART_MIS        (UART_BASE + 0x40u)
#define UART_ICR        (UART_BASE + 0x44u)

#define UART_FR_RXFE    (1u << 4)
#define UART_FR_TXFF    (1u << 5)
#define UART_RXIM       (1u << 4)   /* RX interrupt mask / MIS / ICR bit */
#define UART_RTIM       (1u << 6)   /* RX timeout interrupt */
#define UART_TXIM       (1u << 5)   /* TX interrupt mask / MIS / ICR bit */

#define NVIC_ISER0      0xE000E100u
#define NVIC_ICPR0      0xE000E280u
#define NVIC_IPR_BASE   0xE000E400u
#define UART_IRQ        10u

#define RING_MASK       (MCU_UART_TX_RING_SIZE - 1u)
#define RX_RING_MASK    (MCU_UART_RX_RING_SIZE - 1u)

static volatile uint8_t  ring[MCU_UART_TX_RING_SIZE];
static volatile uint16_t head;
static volatile uint16_t tail;

static volatile uint8_t  rx_ring[MCU_UART_RX_RING_SIZE];
static volatile uint16_t rx_head;
static volatile uint16_t rx_tail;

static inline uint32_t reg_read(uint32_t addr)
{
    return *(volatile uint32_t *)(uintptr_t)addr;
}

static inline void reg_write(uint32_t addr, uint32_t value)
{
    *(volatile uint32_t *)(uintptr_t)addr = value;
}

/* Move ring bytes into the UART TX FIFO until TXFF or the batch cap.  Called
 * with interrupts disabled from both the producer and the ISR.  A TX interrupt
 * only asserts after the FIFO has crossed its watermark downward, so the first
 * write must prime the FIFO directly; this function does that. */
static void tx_fill(void)
{
    uint16_t h = head;
    uint16_t t = tail;
    uint32_t pending = (uint32_t)((uint16_t)(h - t) & RING_MASK);
    uint32_t limit = pending < MCU_UART_TX_BATCH ? pending : MCU_UART_TX_BATCH;

    /* TXFF is checked per byte because the FIFO depth is not assumed. */
    while (limit != 0u && (reg_read(UART_FR) & UART_FR_TXFF) == 0u) {
        reg_write(UART_DR, ring[t]);
        t = (uint16_t)((t + 1u) & RING_MASK);
        limit--;
    }
    tail = t;

    /* Only touch IMSC when the armed state actually changes. */
    {
        uint32_t imsc = reg_read(UART_IMSC);
        if (t == h) {
            if ((imsc & UART_TXIM) != 0u)
                reg_write(UART_IMSC, imsc & ~UART_TXIM);
        } else if ((imsc & UART_TXIM) == 0u) {
            reg_write(UART_IMSC, imsc | UART_TXIM);
        }
    }
}

void mcu_uart_init_baud(uint32_t baud)
{
    uint32_t div;
    uint32_t ibrd;
    uint32_t rem;
    uint32_t fbrd;

    if (baud == 0u)
        baud = 115200u;
    div = 16u * baud;
    ibrd = 100000000u / div;
    rem = 100000000u % div;
    fbrd = (rem * 64u + div / 2u) / div;
    if (ibrd > 0xFFFFu)
        ibrd = 0xFFFFu;
    if (fbrd > 0x3Fu)
        fbrd = 0x3Fu;

    /* Disable, mask, clear, then program 8N1 at the requested rate. */
    reg_write(UART_CR, 0u);
    reg_write(UART_IMSC, 0u);
    reg_write(UART_ICR, 0x7FFu);
    reg_write(UART_IFLS, (reg_read(UART_IFLS) & ~0x7u) | 0x0u); /* TX 1/8 */
    reg_write(UART_IBRD, ibrd);
    reg_write(UART_FBRD, fbrd);
    reg_write(UART_LCR_H, 0x70u);   /* 8N1, FIFO enable */
    reg_write(UART_CR, 0x301u);     /* UARTEN | TXE | RXE */

    head = 0u;
    tail = 0u;
    rx_head = 0u;
    rx_tail = 0u;

    reg_write(UART_IMSC, UART_RXIM | UART_RTIM);
    reg_write(NVIC_ICPR0, 1u << UART_IRQ);
    *(volatile uint8_t *)(uintptr_t)(NVIC_IPR_BASE + UART_IRQ) = 0x80u;
    reg_write(NVIC_ISER0, 1u << UART_IRQ);

    irq_enable();
}

void mcu_uart_init(void)
{
    mcu_uart_init_baud(115200u);
}

static size_t ring_enqueue(const uint8_t *data, size_t len, int all_or_nothing)
{
    size_t accepted = 0u;

    if (all_or_nothing) {
        uint32_t free_slots = (uint32_t)((uint16_t)(tail - head - 1u) & RING_MASK);
        if (len > free_slots)
            return 0u;
    }

    while (accepted < len) {
        uint16_t next = (uint16_t)((head + 1u) & RING_MASK);
        if (next == tail)
            break;                      /* ring full */
        ring[head] = data[accepted++];
        head = next;
    }
    tx_fill();
    return accepted;
}

size_t mcu_uart_write(const uint8_t *data, size_t len)
{
    size_t accepted;
    uint32_t primask;

    if (data == NULL || len == 0u)
        return 0u;

    primask = irq_save();
    accepted = ring_enqueue(data, len, 0);
    irq_restore(primask);

    return accepted;
}

size_t mcu_uart_write_frame(const uint8_t *data, size_t len)
{
    size_t accepted;
    uint32_t primask;

    if (data == NULL || len == 0u)
        return 0u;

    primask = irq_save();
    accepted = ring_enqueue(data, len, 1);
    irq_restore(primask);

    return accepted;
}

size_t mcu_uart_pending(void)
{
    uint32_t primask = irq_save();
    size_t pending = (size_t)((uint16_t)(head - tail) & RING_MASK);
    irq_restore(primask);
    return pending;
}

size_t mcu_uart_read(uint8_t *data, size_t len)
{
    size_t n = 0u;
    uint32_t primask;

    if (data == NULL || len == 0u)
        return 0u;

    primask = irq_save();
    while (n < len && rx_tail != rx_head) {
        data[n++] = rx_ring[rx_tail];
        rx_tail = (uint16_t)((rx_tail + 1u) & RX_RING_MASK);
    }
    irq_restore(primask);
    return n;
}

size_t mcu_uart_rx_pending(void)
{
    uint32_t primask = irq_save();
    size_t pending = (size_t)((uint16_t)(rx_head - rx_tail) & RX_RING_MASK);
    irq_restore(primask);
    return pending;
}

#if defined(__arm__)
__attribute__((interrupt))
#endif
void UART_IRQHandler(void)
{
    uint32_t mis = reg_read(UART_MIS);

    if ((mis & (UART_RXIM | UART_RTIM)) != 0u) {
        while ((reg_read(UART_FR) & UART_FR_RXFE) == 0u) {
            uint8_t c = (uint8_t)reg_read(UART_DR);
            uint16_t next = (uint16_t)((rx_head + 1u) & RX_RING_MASK);
            if (next != rx_tail) {
                rx_ring[rx_head] = c;
                rx_head = next;
            }
        }
    }
    if ((mis & UART_TXIM) != 0u)
        tx_fill();

    if (mis != 0u) {
        reg_write(UART_ICR, mis);
#if defined(__arm__)
        __asm__ volatile ("dsb" ::: "memory");
#endif
    }
}
