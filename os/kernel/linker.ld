/* The kernel at 1 MiB, identity-mapped, in one loadable segment: the Multiboot "a.out kludge"
   header (src/boot.rs) gives the loader the addresses below, so QEMU -kernel accepts this ELF64
   file, and the file layout is the memory layout. */
ENTRY(_start32)

PHDRS
{
    all PT_LOAD FLAGS(7);
}

SECTIONS
{
    . = 0x100000;
    __load_start = .;
    .multiboot : { KEEP(*(.multiboot)) } :all
    .boot : { *(.boot) } :all
    .text : ALIGN(16) { *(.text .text.*) } :all
    .rodata : ALIGN(4096) { *(.rodata .rodata.*) *(.eh_frame*) } :all
    .data : ALIGN(4096) { *(.data .data.*) *(.got .got.*) } :all
    __load_end = .;
    .bss : ALIGN(4096) { *(.bss .bss.*) *(COMMON) } :all
    . = ALIGN(4096);
    __bss_end = .;
    __kernel_end = .;
}
