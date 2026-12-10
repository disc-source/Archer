// The per-architecture hooks kernel.c needs; each arch implements them in arch.c.
#pragma once

typedef unsigned char u8;
typedef unsigned int u32;
typedef unsigned long long u64;
typedef unsigned long uintptr;

void arch_putc(char c);
u64 arch_cycles(void);
