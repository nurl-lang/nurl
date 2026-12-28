// tests/guests/baremetal/hello.S — bare-metal aarch64, flat binary at 0x80000
// Prints "hello from bare metal aarch64\n" through the PL011 UART at
// 0x09000000 (DR write transmits a byte), then stops through the test
// finisher at 0x04000000 with exit code 0. Runs under:
//   arm64-emulator --system hello.bin
.section .text
.globl _start
_start:
    movz x19, #0x0900, lsl #16     // x19 = 0x09000000 (PL011 DR)
    movz x18, #0x0400, lsl #16     // x18 = 0x04000000 (test finisher)
    adr  x20, msg
1:
    ldrb w21, [x20]
    cbz  w21, 2f
    strb w21, [x19]
    add  x20, x20, #1
    b    1b
2:
    movz w0, #0
    str  w0, [x18]                 // finisher: exit code 0
3:
    b    3b
msg:
    .asciz "hello from bare metal aarch64\n"