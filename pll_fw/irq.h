/* irq.h - small PRIMASK critical-section helpers for Cortex-M3 code.
 *
 * Host builds (no __arm__) compile to no-ops so the same code can run in the
 * unit tests.  irq_save() returns the previous PRIMASK; irq_restore() only
 * re-enables interrupts if they were enabled before the save.
 */
#ifndef AGM_IRQ_H
#define AGM_IRQ_H

#include <stdint.h>

#if defined(__arm__)

static inline uint32_t irq_save(void)
{
    uint32_t primask;
    __asm__ volatile ("mrs %0, primask" : "=r" (primask));
    __asm__ volatile ("cpsid i" ::: "memory");
    return primask;
}

static inline void irq_restore(uint32_t primask)
{
    if ((primask & 1u) == 0u)
        __asm__ volatile ("cpsie i" ::: "memory");
}

static inline void irq_enable(void)
{
    __asm__ volatile ("cpsie i" ::: "memory");
}

#else

static inline uint32_t irq_save(void) { return 0u; }
static inline void irq_restore(uint32_t primask) { (void)primask; }
static inline void irq_enable(void) { }

#endif

#endif /* AGM_IRQ_H */
