// tests/guests/carry.s — semantics guest for the appended
// add/subtract-with-carry rows (ops 426..430, the
// libcrypto's adcs x20, x20, x11 = 0xba0b0294).
// Covers adc.w, adcs, adcs.w, sbcs, sbcs.w with carry-in 0 and 1
// (set predictably via cmp), carry-out, borrow, signed overflow in
// both directions, zero results, W-form upper-half zeroing, and
// the S=0 form (adc.w) leaving NZCV untouched — all flags observed
// through csel. Freestanding; dumps raw result bytes. Expected
// output captured from qemu-aarch64, committed in tests/expected/.
.text
.globl _start
_start:
    adr x19, data
    adr x20, out
    ldr x21, [x19]         // 0xffffffffffffffff
    ldr x22, [x19, #8]     // 0x7fffffffffffffff
    ldr x23, [x19, #16]    // 0x8000000000000000
    ldr x24, [x19, #24]    // 0x00000000ffffffff
    mov x25, #0xffffffff   // all-ones marker for csel dumps

    // 1. adcs x: carry-out + zero. cmp sets C=1 (5 >= 3);
    //    adcs x0, x21, xzr -> 0xffff... + 0 + 1 = 0, C=1, Z=1
    mov x1, #5
    mov x2, #3
    cmp x1, x2
    adcs x0, x21, xzr
    str x0, [x20], #8
    csel x3, x25, xzr, eq
    str x3, [x20], #8      // Z flag
    csel x3, x25, xzr, cs
    str x3, [x20], #8      // C flag
    // 2. adcs x: signed overflow positive. C=0 (3 < 5);
    //    adcs x0, x22, xzr -> 0x7fff... + 0 + 0... use cin=1:
    mov x1, #3
    mov x2, #5
    cmp x1, x2              // C=0
    mov x4, #1
    adcs x0, x22, x4        // 0x7fff... + 1 + 0 = 0x8000... V=1 N=1
    str x0, [x20], #8
    csel x3, x25, xzr, vs
    str x3, [x20], #8      // V flag
    csel x3, x25, xzr, mi
    str x3, [x20], #8      // N flag
    // 3. adcs x: plain, no flags. C=1; adcs x0, x1, x2 with small
    //    values: 5 + 7 + 1 = 13
    mov x1, #7
    mov x2, #5
    cmp x2, x1              // C=1 (5 >= 7? no! 5 < 7 -> C=0)
    // fix: cmp x7, x8 with 9 >= 4 -> C=1
    mov x7, #9
    mov x8, #4
    cmp x7, x8
    mov x1, #5
    mov x2, #7
    adcs x0, x1, x2         // 5 + 7 + 1 = 13
    str x0, [x20], #8
    csel x3, x25, xzr, eq
    str x3, [x20], #8      // Z=0 -> 0
    csel x3, x25, xzr, cs
    str x3, [x20], #8      // C=0 -> 0
    // 4. sbcs x: borrow. C=0 (3 < 5); sbcs x0, xzr, xzr ->
    //    0 - 0 - (1-0) = -1, C=0, N=1
    mov x1, #3
    mov x2, #5
    cmp x1, x2
    sbcs x0, xzr, xzr
    str x0, [x20], #8
    csel x3, x25, xzr, cc
    str x3, [x20], #8      // C=0 -> all-ones
    csel x3, x25, xzr, mi
    str x3, [x20], #8      // N=1 -> all-ones
    // 5. sbcs x: no borrow, zero. C=1 (9 >= 4);
    //    sbcs x0, x1, x1 -> 5 - 5 - 0 = 0, C=1, Z=1
    mov x7, #9
    mov x8, #4
    cmp x7, x8
    mov x1, #5
    sbcs x0, x1, x1
    str x0, [x20], #8
    csel x3, x25, xzr, eq
    str x3, [x20], #8
    csel x3, x25, xzr, cs
    str x3, [x20], #8
    // 6. sbcs x: signed overflow negative. C=1;
    //    sbcs x0, x23, x4 -> 0x8000... - 1 - 0 = 0x7fff... V=1
    mov x7, #9
    mov x8, #4
    cmp x7, x8
    mov x4, #1
    sbcs x0, x23, x4
    str x0, [x20], #8
    csel x3, x25, xzr, vs
    str x3, [x20], #8
    csel x3, x25, xzr, pl
    str x3, [x20], #8      // N=0 -> all-ones
    // 7. adcs.w: carry-out + upper-half zeroing. C=1;
    //    adcs w0, w24, wzr -> 0xffffffff + 0 + 1 = 0x100000000
    //    -> w0 = 0, C=1, Z=1, upper half of x0 zeroed
    mov x7, #9
    mov x8, #4
    cmp x7, x8
    mov x0, #0xffffffff
    lsl x0, x0, #32         // x0 = 0xffffffff00000000 (upper junk)
    adcs w0, w24, wzr
    str x0, [x20], #8       // full x0: expect 0 (upper zeroed)
    csel x3, x25, xzr, cs
    str x3, [x20], #8
    // 8. adcs.w: signed overflow 32. C=0;
    //    adcs w0, w9, w4 -> 0x7fffffff + 1 + 0 = 0x80000000 V=1 N=1
    mov x1, #3
    mov x2, #5
    cmp x1, x2
    mov x4, #1
    mov w9, #0x7fffffff     // w22 is the low half of a 64-bit value
    adcs w0, w9, w4
    str x0, [x20], #8       // expect 0x0000000080000000
    csel x3, x25, xzr, vs
    str x3, [x20], #8
    // 9. sbcs.w: borrow. C=0; sbcs w0, wzr, wzr -> 0 - 0 - 1 =
    //    0xffffffff, C=0, N=1
    mov x1, #3
    mov x2, #5
    cmp x1, x2
    sbcs w0, wzr, wzr
    str x0, [x20], #8       // expect 0x00000000ffffffff
    csel x3, x25, xzr, cc
    str x3, [x20], #8
    // 10. sbcs.w: signed overflow. C=1;
    //     sbcs w0, w9, w4 -> 0x80000000 - 1 - 0 = 0x7fffffff V=1
    mov x7, #9
    mov x8, #4
    cmp x7, x8
    mov x4, #1
    mov w9, #0x80000000
    sbcs w0, w9, w4
    str x0, [x20], #8       // expect 0x000000007fffffff
    csel x3, x25, xzr, vs
    str x3, [x20], #8
    // 11. adc.w (S=0) must NOT touch flags. Set C=1, Z=0 via cmp,
    //     then adc w0, w1, w2, then observe C and Z still as set.
    mov x7, #9
    mov x8, #4
    cmp x7, x8              // C=1, Z=0, N=0, V=0
    mov x1, #5
    mov x2, #7
    adc w0, w1, w2          // 5 + 7 + 1 = 13, no flags
    str x0, [x20], #8
    csel x3, x25, xzr, cs
    str x3, [x20], #8      // C still 1 -> all-ones
    csel x3, x25, xzr, eq
    str x3, [x20], #8      // Z still 0 -> 0
    // write(1, out, len)
    mov x0, #1
    adr x1, out
    mov x2, #232
    mov x8, #64
    svc #0
    mov x0, #0
    mov x8, #93
    svc #0
.data
.balign 16
data:
    .xword 0xffffffffffffffff
    .xword 0x7fffffffffffffff
    .xword 0x8000000000000000
    .xword 0x00000000ffffffff
out: .skip 512
