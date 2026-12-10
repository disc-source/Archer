// QEMU `virt` machine: PL011 UART at 0x09000000, generic timer counter for cycles.
#include "../common/arch.h"

#define UART0_DR ((volatile u32 *)0x09000000)
#define UART0_FR ((volatile u32 *)0x09000018)
#define UART_FR_TXFF (1u << 5)

void arch_putc(char c) {
    while (*UART0_FR & UART_FR_TXFF) {
    }
    *UART0_DR = (u32)c;
}

u64 arch_cycles(void) {
    u64 value;
    __asm__ volatile("isb; mrs %0, cntvct_el0" : "=r"(value));
    return value;
}
