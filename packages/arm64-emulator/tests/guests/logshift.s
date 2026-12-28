// tests/guests/logshift.s — semantics guest for the appended logical
// shifted-register rows (ops 405..425, with libcrypto's
// and x1, x3, x1, asr #63 = 0x8a81fc61). Covers every appended
// combo once, plus edge cases: ASR of negative values (sign
// extension through the shift), LSR/ASR #0 (identity), the inverted
// (bic/orn/eon/bics) forms, mvn (orn with Rn=ZR), Rn=31 reading ZR,
// W-form upper-half zeroing, and ands/bics NZCV flag setting
// (observed through csel). Freestanding; dumps raw result bytes.
// Expected output captured from qemu-aarch64, committed in
// tests/expected/.
.text
.globl _start
_start:
    adr x19, data
    adr x20, out
    ldr x21, [x19]         // x21 = 0x8000000000000001 (negative)
    ldr x22, [x19, #8]     // x22 = 0x0123456789abcdef
    ldr x23, [x19, #16]    // x23 = 0xffffffffffffffff

    // 1. and.reg.asr — the word: and x0, x21, x22, asr #7
    and x0, x21, x22, asr #7
    str x0, [x20], #8
    // 2. and x0, x21, x22, asr #63 (sign bits only)
    and x0, x21, x22, asr #63
    str x0, [x20], #8
    // 3. orr.reg.asr: orr x0, x21, x22, asr #7
    orr x0, x21, x22, asr #7
    str x0, [x20], #8
    // 4. orn.reg.asr: orn x0, x21, x22, asr #7 (inverted operand)
    orn x0, x21, x22, asr #7
    str x0, [x20], #8
    // 5. orn.reg.lsr: orn x0, x21, x22, lsr #7
    orn x0, x21, x22, lsr #7
    str x0, [x20], #8
    // 6. bic.reg.lsr: bic x0, x21, x22, lsr #7
    bic x0, x21, x22, lsr #7
    str x0, [x20], #8
    // 7. eon.reg: eon x0, x21, x22 (lsl #0)
    eon x0, x21, x22
    str x0, [x20], #8
    // 8. eon.reg.lsr: eon x0, x21, x22, lsr #7
    eon x0, x21, x22, lsr #7
    str x0, [x20], #8
    // 9. eon.reg.asr: eon x0, x21, x22, asr #7
    eon x0, x21, x22, asr #7
    str x0, [x20], #8
    // 10. ands.reg.lsr + flags: ands x0, x21, x22, lsr #7, then
    //     csel x1, x23, xzr, eq -> x1 = all-ones if Z else 0
    ands x0, x21, x22, lsr #7
    str x0, [x20], #8
    csel x1, x23, xzr, eq
    str x1, [x20], #8
    // 11. ands.reg.asr with a zero result -> Z=1: ands x0, x21, x23, asr #63
    //     (x21 asr 63 = all-ones; all-ones & all-ones... use bic-style
    //     zero: ands x0, x22, x23, lsr #64 is invalid; instead:
    //     ands x0, x21, x21, asr #63 -> all-ones & all-ones = all-ones (N=1)
    ands x0, x21, x21, asr #63
    str x0, [x20], #8
    csel x1, x23, xzr, mi        // x1 = all-ones if N else 0
    str x1, [x20], #8
    // 12. bics.reg.lsr: bics x0, x21, x22, lsr #7 + flags
    bics x0, x21, x22, lsr #7
    str x0, [x20], #8
    csel x1, x23, xzr, eq
    str x1, [x20], #8
    // 13. bics.reg.asr: bics x0, x21, x22, asr #7
    bics x0, x21, x22, asr #7
    str x0, [x20], #8
    // 14. ands.reg.asr: ands x0, x21, x22, asr #7
    ands x0, x21, x22, asr #7
    str x0, [x20], #8
    // 15. mvn (orn with Rn=ZR): mvn x0, x22, asr #7
    mvn x0, x22, asr #7
    str x0, [x20], #8
    // 16. Rn=31 reads ZR: bic x0, xzr, x22, lsl #3 -> 0 & ~b = 0
    bic x0, xzr, x22, lsl #3
    str x0, [x20], #8
    // 17. lsr #0 identity: and x0, x21, x22, lsr #0
    and x0, x21, x22, lsr #0
    str x0, [x20], #8
    // 18. asr #0 identity: orr x0, x21, x22, asr #0
    orr x0, x21, x22, asr #0
    str x0, [x20], #8
    // 19. W-form upper-half zeroing: preload x0 upper half, then
    //     and w0, w21, w22, asr #7 (appended and.reg.w.asr? no —
    //     use an appended W combo: orn w0, w21, w22, asr #7)
    mov x0, #0xffffffff
    mov x1, #0xffffffff
    lsl x0, x0, #32              // x0 = 0xffffffff00000000
    orn w0, w21, w22, asr #7     // W write must zero the upper half
    str x0, [x20], #8
    // 20. orn.reg.w.lsr: orn w0, w21, w22, lsr #7
    orn w0, w21, w22, lsr #7
    str x0, [x20], #8            // dump full x0: upper half must be 0
    // 21. eon.reg.w: eon w0, w21, w22 (lsl #0)
    eon w0, w21, w22
    str x0, [x20], #8
    // 22. eon.reg.w.lsr / eon.reg.w.asr
    eon w0, w21, w22, lsr #7
    str x0, [x20], #8
    eon w0, w21, w22, asr #7
    str x0, [x20], #8
    // 23. bic.reg.w.lsr: bic w0, w21, w22, lsr #7
    bic w0, w21, w22, lsr #7
    str x0, [x20], #8
    // 24. bics.reg.w.lsr + flags: bics w0, w21, w22, lsr #7
    bics w0, w21, w22, lsr #7
    str x0, [x20], #8
    csel x1, x23, xzr, eq
    str x1, [x20], #8
    // 25. bics.reg.w.asr: bics w0, w21, w22, asr #7
    bics w0, w21, w22, asr #7
    str x0, [x20], #8
    // 26. ands.reg.w.asr: ands w0, w21, w22, asr #7 + N flag via csel
    ands w0, w21, w22, asr #7
    str x0, [x20], #8
    csel x1, x23, xzr, mi
    str x1, [x20], #8
    // write(1, out, len)
    mov x0, #1
    adr x1, out
    mov x2, #256
    mov x8, #64
    svc #0
    mov x0, #0
    mov x8, #93
    svc #0
.data
.balign 16
data:
    .xword 0x8000000000000001
    .xword 0x0123456789abcdef
    .xword 0xffffffffffffffff
out: .skip 256
