/*
 * mcu_uart.h — interrupt-driven TX for the AGM hard Cortex-M3 UART (PL011).
 *
 * The driver owns UART 0x40017000, IRQ 10, a compile-time ring buffer, and a
 * TX-watermark interrupt.  The ISR fills the UART TX FIFO until TXFF or
 * MCU_UART_TX_BATCH bytes, whichever comes first.  It does not assume the FIFO
 * depth: the IFLS watermark is a fraction (1/8), and TXFF stops the fill.
 *
 * Configuration:
 *   MCU_UART_TX_RING_SIZE  ring bytes, power of two, default 256
 *   MCU_UART_TX_BATCH      max bytes written per ISR, default 16
 *   MCU_UART_RX_RING_SIZE  ring bytes, power of two, default 256
 *
 * API:
 *   mcu_uart_init()                 configure 115200 8N1, NVIC IRQ10, ring
 *   mcu_uart_init_baud(baud)        configure an explicit baud rate
 *   mcu_uart_write(data, len)       enqueue what fits; returns 0..len
 *   mcu_uart_write_frame(data, len) all-or-nothing; returns len or 0
 *   mcu_uart_pending()              bytes still queued
 *   mcu_uart_read(data, len)        dequeue received bytes; returns count
 *   mcu_uart_rx_pending()           received bytes waiting
 *
 * The write APIs are non-blocking and require mcu_uart_init() first.  The
 * usable TX ring capacity is MCU_UART_TX_RING_SIZE - 1 (255 by default).
 * write_frame returns 0 without enqueueing anything if len exceeds the free
 * ring space; NULL data and zero length also return 0.  Both writes share the
 * enqueue and FIFO-prime path.  Call writes from a single producer context.
 * write_frame queues bytes unchanged; it adds no wire framing.
 * The ISR drains the RX FIFO into MCU_UART_RX_RING_SIZE and drops bytes when
 * that ring is full.  mcu_uart_read() is the single consumer.
 * The driver enables interrupts; the startup vector table maps IRQ10 to the
 * weak UART_IRQHandler, which this driver overrides.
 */
#ifndef MCU_UART_H
#define MCU_UART_H

#include <stddef.h>
#include <stdint.h>

#ifndef MCU_UART_TX_RING_SIZE
#define MCU_UART_TX_RING_SIZE 256u
#endif

#ifndef MCU_UART_TX_BATCH
#define MCU_UART_TX_BATCH 16u
#endif

#ifndef MCU_UART_RX_RING_SIZE
#define MCU_UART_RX_RING_SIZE 256u
#endif

void mcu_uart_init(void);
void mcu_uart_init_baud(uint32_t baud);
size_t mcu_uart_write(const uint8_t *data, size_t len);
size_t mcu_uart_write_frame(const uint8_t *data, size_t len);
size_t mcu_uart_pending(void);
size_t mcu_uart_read(uint8_t *data, size_t len);
size_t mcu_uart_rx_pending(void);

#endif /* MCU_UART_H */
