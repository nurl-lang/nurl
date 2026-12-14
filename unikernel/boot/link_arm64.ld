/* unikernel/boot/link_arm64.ld — the guest's address space, AArch64.
 *
 * QEMU's virt machine puts RAM at 0x4000_0000 and, for a bare-metal
 * ELF -kernel, the device tree at the very start of it (the virt
 * board doc states the DTB is limited to 1 MiB). The image therefore
 * links 2 MiB in: clear of the DTB with room to spare, and 2 MiB-
 * aligned so the identity map's block entries line up with the
 * sections.
 *
 * Same section contract as the x86_64 script — the TLS image bounds,
 * __bss_start/__bss_end for the boot code's clear, __heap_start as
 * the floor of the allocator's arena. The ceiling comes from the
 * device tree's /memory node, never from a guess.
 */
ENTRY(_arm64_start)

SECTIONS
{
    . = 0x40200000;

    .text : ALIGN(4096) {
        *(.text.boot)
        *(.text .text.*)
    }

    .rodata : ALIGN(4096) { *(.rodata .rodata.*) }

    .data : ALIGN(4096) { *(.data .data.*) }

    /* The symbols must bound the PT_TLS segment EXACTLY: the thread-
     * pointer setup copies [start, end) and zeroes up to memsz_end, and
     * the linker addresses every __thread variable relative to the
     * segment it emitted. With no initialised TLS the .tdata section is
     * empty and dropped, and `.` does not move for it — .tbss used to
     * start 0x30 bytes BELOW __tls_image_start, so the measured image
     * was short and the lowest __thread variables lived outside the
     * thread's block, on top of whatever .bss came before it. Aligning
     * `.` first puts both sections, and the symbols, at one address;
     * ALIGN(64) on .tbss makes the segment's p_align the 64 the setup
     * rounds to. build_unikernel*.sh checks the result (check_tls). */
    . = ALIGN(64);
    .tdata : ALIGN(64) {
        __tls_image_start = .;
        *(.tdata .tdata.*)
        __tls_image_end = .;
    }
    .tbss : ALIGN(64) {
        *(.tbss .tbss.*)
        *(.tcommon)
        __tls_memsz_end = .;
    }

    .bss : ALIGN(4096) {
        __bss_start = .;
        *(.bss .bss.*)
        *(COMMON)
        __bss_end = .;
    }

    . = ALIGN(2M);
    __heap_start = .;

    /* What the image header tells a loader to reserve: everything from
     * the first byte of the image through .bss, so the program's
     * zero-initialised data is memory the loader has kept for it
     * rather than memory it happens not to have used yet. */
    __image_size = . - 0x40200000;

    /DISCARD/ : { *(.comment) *(.note.GNU-stack) *(.eh_frame) }
}
