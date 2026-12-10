// Entry for QEMU `-kernel kernel.elf` on x86_64, booted through PVH: QEMU finds the
// XEN_ELFNOTE_PHYS32_ENTRY note and starts _start32 in 32-bit protected mode with
// paging off. We identity-map the first 1 GiB with 2 MiB pages, enable long mode and
// SSE, load a 64-bit GDT and call kernel_main.

    .section .note.pvh, "a"
    .p2align 2
    .long 4                         // name size ("Xen\0")
    .long 4                         // descriptor size
    .long 18                        // XEN_ELFNOTE_PHYS32_ENTRY
    .asciz "Xen"
    .long _start32

    .section .text.boot, "ax"
    .code32
    .global _start32
_start32:
    cli
    mov     $__stack_top, %esp

    // PML4[0] -> PDPT, PDPT[0] -> PD, PD[i] -> 2 MiB page i (present, writable, huge).
    mov     $pdpt, %eax
    or      $0x3, %eax
    mov     %eax, pml4
    mov     $pd, %eax
    or      $0x3, %eax
    mov     %eax, pdpt
    xor     %ecx, %ecx
1:  mov     %ecx, %eax
    shl     $21, %eax
    or      $0x83, %eax
    mov     %eax, pd(,%ecx,8)
    inc     %ecx
    cmp     $512, %ecx
    jne     1b

    mov     $pml4, %eax
    mov     %eax, %cr3

    mov     %cr4, %eax
    or      $((1 << 5) | (1 << 9) | (1 << 10)), %eax   // PAE, OSFXSR, OSXMMEXCPT
    mov     %eax, %cr4

    mov     $0xC0000080, %ecx       // EFER
    rdmsr
    or      $(1 << 8), %eax         // LME
    wrmsr

    mov     %cr0, %eax
    and     $~(1 << 2), %eax        // clear EM
    or      $((1 << 31) | (1 << 1) | 1), %eax   // PG, MP, PE
    mov     %eax, %cr0

    lgdt    gdt_ptr
    ljmp    $0x08, $_start64

    .code64
_start64:
    mov     $0x10, %ax
    mov     %ax, %ds
    mov     %ax, %es
    mov     %ax, %ss
    mov     %ax, %fs
    mov     %ax, %gs
    mov     $__stack_top, %rsp
    xor     %rbp, %rbp
    call    kernel_main
2:  hlt
    jmp     2b

    .section .rodata
    .p2align 3
gdt:
    .quad 0
    .quad 0x00AF9A000000FFFF        // 0x08: 64-bit code
    .quad 0x00CF92000000FFFF        // 0x10: data
gdt_end:
gdt_ptr:
    .word gdt_end - gdt - 1
    .long gdt

    .section .bss
    .p2align 12
pml4:   .skip 4096
pdpt:   .skip 4096
pd:     .skip 4096
