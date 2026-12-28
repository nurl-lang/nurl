// tests/guests/scshift.s — semantics guest for the appended scalar
// d-form shift-by-immediate row (op 404, with libcrypto's
// ushr d31, d31, #8 = 0x7f7807ff). Covers every
// scalar opcode (sshr/ushr, ssra/usra, srshr/urshr, srsra/ursra,
// sri, shl/sli, sqshlu, sqshl/uqshl) with edge shift amounts
// (1, full width 64, saturating ranges), negative lane values
// (sign extension and arithmetic shift), the insert forms'
// destination-bit preservation, rd==rn aliasing, and the upper-half
// zeroing rule (destination preloaded with a nonzero upper half).
// Freestanding; dumps raw result bytes. Expected output captured
// from qemu-aarch64 and committed in tests/expected/.
.text
.globl _start
_start:
    adr x19, data
    adr x20, out
    // data: q0 = 0x8000000000000001 (negative, low bit set)
    //       q1 = 0x7fffffffffffffff (max positive)
    //       q2 = 0xffffffffffffffff (all ones, = -1 signed)
    //       q3 = 0x0123456789abcdef
    ldr q0, [x19]
    ldr q1, [x19, #16]
    ldr q2, [x19, #32]
    ldr q3, [x19, #48]

    // 1. ushr d4, d0, #1  (logical right, low bit drops out)
    ushr d4, d0, #1
    str q4, [x20], #16
    // 2. ushr d5, d0, #64 (full width -> 0)
    ushr d5, d0, #64
    str q5, [x20], #16
    // 3. sshr d6, d0, #8  (arithmetic right of a negative value)
    sshr d6, d0, #8
    str q6, [x20], #16
    // 4. sshr d7, d1, #63 (max positive >> 63)
    sshr d7, d1, #63
    str q7, [x20], #16
    // 5. shl d8, d3, #1   (left shift)
    shl d8, d3, #1
    str q8, [x20], #16
    // 6. shl d9, d3, #63  (left shift full-1)
    shl d9, d3, #63
    str q9, [x20], #16
    // 7. sli d10, d3, #8  (shift-left-insert: low 8 bits of dest
    //    kept; dest preloaded with all-ones from data+32)
    ldr q10, [x19, #32]
    sli d10, d3, #8
    str q10, [x20], #16
    // 8. sri d11, d3, #8  (shift-right-insert: high 8 bits of dest
    //    kept; dest preloaded with all-ones)
    ldr q11, [x19, #32]
    sri d11, d3, #8
    str q11, [x20], #16
    // 9. ssra d12, d0, #4 (arithmetic right accumulate; dest
    //    preloaded with 0x7fffffffffffffff from data+16)
    ldr q12, [x19, #16]
    ssra d12, d0, #4
    str q12, [x20], #16
    // 10. usra d13, d0, #4 (logical right accumulate; dest
    //    preloaded from data+16)
    ldr q13, [x19, #16]
    usra d13, d0, #4
    str q13, [x20], #16
    // 11. srshr d14, d0, #1 (rounding right shift of negative)
    srshr d14, d0, #1
    str q14, [x20], #16
    // 12. urshr d15, d3, #4 (rounding logical right)
    urshr d15, d3, #4
    str q15, [x20], #16
    // 13. srsra d16, d0, #1 (rounding accumulate, signed; dest
    //    preloaded from data+16)
    ldr q16, [x19, #16]
    srsra d16, d0, #1
    str q16, [x20], #16
    // 14. ursra d17, d3, #4 (rounding accumulate, unsigned; dest
    //    preloaded from data+16)
    ldr q17, [x19, #16]
    ursra d17, d3, #4
    str q17, [x20], #16
    // 15. sqshl d18, d1, #1 (signed saturating left: max positive << 1
    //     saturates to 0x7fffffffffffffff)
    sqshl d18, d1, #1
    str q18, [x20], #16
    // 16. sqshl d19, d0, #1 (negative << 1 saturates low)
    sqshl d19, d0, #1
    str q19, [x20], #16
    // 17. uqshl d21, d2, #1 (unsigned saturating left: all-ones << 1
    //     saturates to all-ones)
    uqshl d21, d2, #1
    str q21, [x20], #16
    // 18. sqshlu d22, d0, #1 (signed->unsigned saturating left of a
    //     negative value clamps to 0)
    sqshlu d22, d0, #1
    str q22, [x20], #16
    // 19. sqshlu d23, d1, #1 (positive large << 1 saturates to
    //     unsigned max)
    sqshlu d23, d1, #1
    str q23, [x20], #16
    // 20. rd==rn aliasing: ushr d0, d0, #8 in place
    ushr d0, d0, #8
    str q0, [x20], #16
    // 21. upper-half zeroing: preload d24 with a full 128-bit
    //     pattern, then shift only the low d
    ldr q24, [x19, #64]
    ushr d24, d24, #8
    str q24, [x20], #16
    // write(1, out, len)
    mov x0, #1
    adr x1, out
    mov x2, #336
    mov x8, #64
    svc #0
    mov x0, #0
    mov x8, #93
    svc #0
.data
.balign 16
data:
    .xword 0x8000000000000001, 0x1111111111111111  // q0 (low, high)
    .xword 0x7fffffffffffffff, 0x2222222222222222  // q1
    .xword 0xffffffffffffffff, 0x3333333333333333  // q2
    .xword 0x0123456789abcdef, 0x4444444444444444  // q3
    .xword 0xdeadbeefcafebabe, 0x5555555555555555  // q24 preload
out: .skip 352
