// tests/guests/rorv.s — semantics guest for rotate-right by register
// (RORV, ops 445..446, the word word
// 0x9ac12d4a = ror x10, x10, x1). Covers the X and W forms across
// shift amounts including the masking edges (64→0, 65→1 for X;
// 32→0, 33→1 for W) and the exact word form. Freestanding;
// dumps raw result bytes. Expected output captured from qemu-aarch64
// and committed in tests/expected/.
.text
.globl _start
_start:
    adr x22, val
    adr x21, out
    ldr x19, [x22]                  // x19 = 0x0123456789ABCDEF
    ldr w20, [x22, #8]              // w20 = 0x89ABCDEF (W value)

    // X form: ror x10, x19, x1 for amounts 0,1,4,31,32,63,64,65
    movz x1, #0
    ror x10, x19, x1
    str x10, [x21], #8
    movz x1, #1
    ror x10, x19, x1
    str x10, [x21], #8
    movz x1, #4
    ror x10, x19, x1
    str x10, [x21], #8
    movz x1, #31
    ror x10, x19, x1
    str x10, [x21], #8
    movz x1, #32
    ror x10, x19, x1
    str x10, [x21], #8
    movz x1, #63
    ror x10, x19, x1
    str x10, [x21], #8
    movz x1, #64                     // masks to 0
    ror x10, x19, x1
    str x10, [x21], #8
    movz x1, #65                     // masks to 1
    ror x10, x19, x1
    str x10, [x21], #8

    // W form: ror w10, w20, w1 for amounts 0,1,4,15,31,32,33
    movz w1, #0
    ror w10, w20, w1
    str x10, [x21], #8
    movz w1, #1
    ror w10, w20, w1
    str x10, [x21], #8
    movz w1, #4
    ror w10, w20, w1
    str x10, [x21], #8
    movz w1, #15
    ror w10, w20, w1
    str x10, [x21], #8
    movz w1, #31
    ror w10, w20, w1
    str x10, [x21], #8
    movz w1, #32                     // masks to 0
    ror w10, w20, w1
    str x10, [x21], #8
    movz w1, #33                     // masks to 1
    ror w10, w20, w1
    str x10, [x21], #8

    // the exact word form: ror x10, x10, x1 with x1 = 1
    mov x10, x19
    movz x1, #1
    ror x10, x10, x1
    str x10, [x21], #8

    // write(1, out, 128)
    mov x0, #1
    adr x1, out
    mov x2, #128
    mov x8, #64
    svc #0
    mov x0, #0
    mov x8, #93
    svc #0
.data
.balign 8
val:
    .xword 0x0123456789ABCDEF
    .xword 0x0000000089ABCDEF
out: .skip 128
