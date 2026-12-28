// tests/guests/baremetal/fin7.S — bare-metal aarch64, flat binary at 0x80000
// Stops through the test finisher at 0x04000000 with exit code 7,
// proving the finisher's exit-code path. Runs under:
//   arm64-emulator --system fin7.bin   → process exit code 7
.section .text
.globl _start
_start:
    movz x18, #0x0400, lsl #16     // x18 = 0x04000000 (test finisher)
    movz w0, #7
    str  w0, [x18]                 // finisher: exit code 7
1:
    b    1b