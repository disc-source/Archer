/* Loaded at 1 MiB by QEMU's PVH loader. Everything stays below 2 GiB, so the
   32-bit boot code can use absolute addresses. QEMU zeroes .bss when loading. */
ENTRY(_start32)

SECTIONS
{
    . = 0x100000;
    .note.pvh : { KEEP(*(.note.pvh)) }
    .text : ALIGN(16) { KEEP(*(.text.boot)) *(.text .text.*) }
    .rodata : ALIGN(16) { *(.rodata .rodata.*) }
    .data : ALIGN(16) { *(.data .data.*) }
    .bss (NOLOAD) : ALIGN(4096) { *(.bss .bss.* COMMON) }
    . = ALIGN(16);
    . += 0x10000;
    __stack_top = .;
}
