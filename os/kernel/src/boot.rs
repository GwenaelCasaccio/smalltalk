//! Entry from a Multiboot (version 1) loader: QEMU `-kernel`, GRUB `multiboot`. The loader starts
//! `_start32` in 32-bit protected mode, paging off, with the magic number in `eax` and the
//! Multiboot information in `ebx`. The code below identity-maps the first 4 GiB with 2 MiB pages,
//! enters long mode and calls `kernel_main(magic, info)` on an 8 MiB stack.
//!
//! The header uses the "a.out kludge" (flag 16): the loader takes the load addresses from the
//! header instead of reading the ELF file, which lets QEMU load this 64-bit ELF file (it only
//! loads 32-bit ELF files otherwise). `linker.ld` keeps the file layout equal to the memory
//! layout. It also asks for a linear frame buffer (flag 4), which GRUB sets up with VBE (BIOS)
//! or GOP (UEFI) and describes in the Multiboot information (`fb.rs`).

core::arch::global_asm!(
    r#"
    .set MB_MAGIC, 0x1BADB002
    /* page-aligned modules, memory information, video mode, a.out kludge */
    .set MB_FLAGS, 0x00010007

    .section .multiboot, "a"
    .balign 4
mb_header:
    .long MB_MAGIC
    .long MB_FLAGS
    .long -(MB_MAGIC + MB_FLAGS)
    .long mb_header
    .long __load_start
    .long __load_end
    .long __bss_end
    .long _start32
    /* linear frame buffer, 1024 x 768 x 32 (a preference: GRUB picks the closest mode; QEMU
       -kernel ignores it, the kernel then programs the Bochs adapter) */
    .long 0
    .long 1024
    .long 768
    .long 32

    .section .boot, "ax"
    .code32
    .global _start32
_start32:
    cli
    cld
    mov $boot_stack_top, %esp
    mov %eax, %edi
    mov %ebx, %esi

    /* PML4[0] -> PDPT; PDPT[0..4] -> PD 0..3; each PD entry a 2 MiB page (present, writable,
       huge): the first 4 GiB, identity-mapped (devices' memory included) */
    mov $boot_pdpt, %eax
    or $3, %eax
    mov %eax, boot_pml4
    xor %ecx, %ecx
1:
    mov %ecx, %eax
    shl $12, %eax
    add $boot_pd, %eax
    or $3, %eax
    mov %eax, boot_pdpt(,%ecx,8)
    inc %ecx
    cmp $4, %ecx
    jne 1b

    xor %ecx, %ecx
2:
    mov %ecx, %eax
    shl $21, %eax
    or $0x83, %eax
    mov %eax, boot_pd(,%ecx,8)
    mov %ecx, %eax
    shr $11, %eax
    mov %eax, boot_pd+4(,%ecx,8)
    inc %ecx
    cmp $2048, %ecx
    jne 2b

    /* PAE, then long mode (EFER.LME), then paging */
    mov %cr4, %eax
    or $0x20, %eax
    mov %eax, %cr4
    mov $boot_pml4, %eax
    mov %eax, %cr3
    mov $0xC0000080, %ecx
    rdmsr
    or $0x100, %eax
    wrmsr
    mov %cr0, %eax
    or $0x80000001, %eax
    mov %eax, %cr0

    lgdt boot_gdt_ptr
    ljmp $0x08, $start64

    .code64
start64:
    mov $0x10, %ax
    mov %ax, %ds
    mov %ax, %es
    mov %ax, %ss
    xor %ax, %ax
    mov %ax, %fs
    mov %ax, %gs
    movabs $kernel_stack_top, %rsp
    xor %rbp, %rbp
    mov %edi, %edi
    mov %esi, %esi
    call kernel_main
3:
    cli
    hlt
    jmp 3b

    .section .rodata
    .balign 8
boot_gdt:
    .quad 0
    .quad 0x00AF9A000000FFFF
    .quad 0x00CF92000000FFFF
boot_gdt_end:
boot_gdt_ptr:
    .word boot_gdt_end - boot_gdt - 1
    .quad boot_gdt

    .section .bss
    .balign 4096
boot_pml4:
    .skip 4096
boot_pdpt:
    .skip 4096
boot_pd:
    .skip 4096 * 4
    .balign 16
    .skip 16384
boot_stack_top:
    .balign 16
    .skip 8 * 1024 * 1024
kernel_stack_top:
"#,
    options(att_syntax)
);
