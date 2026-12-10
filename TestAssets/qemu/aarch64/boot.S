// Entry for QEMU `-M virt -kernel kernel.elf`: QEMU loads the ELF and starts every
// core at _start in EL1. Core 0 enables FP/SIMD, sets up a stack, clears .bss and
// calls kernel_main; the others park.

    .section .text.boot, "ax"
    .global _start
_start:
    mrs     x0, mpidr_el1
    and     x0, x0, #0xff
    cbnz    x0, park

    mov     x0, #(3 << 20)          // CPACR_EL1.FPEN: don't trap FP/SIMD
    msr     cpacr_el1, x0
    isb

    ldr     x0, =__stack_top
    mov     sp, x0

    ldr     x1, =__bss_start
    ldr     x2, =__bss_end
1:  cmp     x1, x2
    b.hs    2f
    str     xzr, [x1], #8
    b       1b

2:  bl      kernel_main

park:
    wfe
    b       park
