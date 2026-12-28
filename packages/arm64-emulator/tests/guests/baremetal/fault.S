// tests/guests/baremetal/fault.S — bare-metal aarch64, flat binary at 0x80000
// Stores to 0x10000000, which is beyond the default 128 MiB RAM window
// and outside both device pages: the emulator must stop with a named
// memory fault (not a crash) and exit 1. Runs under:
//   arm64-emulator --system fault.bin
.section .text
.globl _start
_start:
    movz x19, #0x1000, lsl #16     // x19 = 0x10000000 (unmapped)
    movz w0, #1
    str  w0, [x19]                 // unmapped store → named fault
1:
    b    1b