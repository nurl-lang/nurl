/* unikernel/boot/link.ld — the guest's address space.
 *
 * Loaded at 1 MiB, identity-mapped, small code model. The alternative
 * pairing is a high-half kernel with -mcmodel=kernel; picking one and
 * saying so matters, because mixing them yields either relocation
 * errors or silently wrong addresses (see the plan's B1 notes).
 *
 * The two handover headers go FIRST and are KEEP'd: they are how a
 * loader finds the 32-bit entry point, they are referenced by nothing,
 * and --gc-sections would otherwise drop the sections that make this
 * file bootable.
 *
 * The Multiboot2 header is first of the two because a bootloader
 * scans only the first 32 KiB of the FILE for it and gives up
 * quietly if it is not there — a placement that is a link-script
 * detail here and an unbootable USB stick on the other end. The PVH
 * note has no such rule (a hypervisor walks PT_NOTE) so it follows.
 */
ENTRY(_pvh_start)

SECTIONS
{
    . = 1M;

    .multiboot2 : { KEEP(*(.multiboot2)) }

    .note.Xen : { KEEP(*(.note.Xen)) }

    .text : ALIGN(4096) {
        *(.text.boot)
        *(.text .text.*)
    }

    .rodata : ALIGN(4096) { *(.rodata .rodata.*) }

    /* Everything below this line is code and constants, and is mapped
     * read-only once the page tables can be split (pf_protect_image). */
    .data : ALIGN(4096) { __data_start = .; *(.data .data.*) }

    /* The TLS image. There is no dynamic loader and no auxv here, so
     * the thread-pointer setup reads these symbols instead of walking
     * a PT_TLS program header — same layout, one less indirection. */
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

    /* Everything above ends here; everything after it is the heap.
     * The allocator's upper bound is NOT a constant in this file — it
     * comes from the memory map the hypervisor hands over, because a
     * guessed one is a guest that corrupts itself on a machine with
     * less RAM than the guess. */
    . = ALIGN(2M);
    __heap_start = .;

    /DISCARD/ : { *(.comment) *(.note.GNU-stack) *(.eh_frame) }
}
