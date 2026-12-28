// tests/guests/neonmul.s — semantics guest for the vector
// mul/mla/mls family (libcrypto's
// 0x6e7d9419 = mls v25.8h, v0.8h, v29.8h, opc5 10010 U=1 in the
// neon.3same space). Covers mul (opc5 10011 U=0), mla (10010 U=0)
// and mls (10010 U=1) across every element size (16b/8b, 8h/4h,
// 4s/2s) and both Q values, with edge lane values (0, 1, all-ones,
// sign bit, products that wrap the lane width), the accumulate
// forms' destination preload, rd==rn and rd==rm aliasing, the Q=0
// upper-half zeroing rule (destination preloaded with a nonzero
// upper half), and the exact word form. Freestanding; dumps
// raw result bytes. Expected output captured from qemu-aarch64 and
// committed in tests/expected/.
.text
.globl _start
_start:
    adr x19, data
    adr x20, out
    adr x21, zero
    ldr q0, [x19]
    ldr q1, [x19, #16]
    ldr q29, [x19, #64]

    // 1. mul v4.16b, v0.16b, v1.16b — byte products, wraps
    mul v4.16b, v0.16b, v1.16b
    str q4, [x20], #16
    // 2. mla v5.16b — accumulate onto a preloaded destination
    ldr q5, [x19, #32]
    mla v5.16b, v0.16b, v1.16b
    str q5, [x20], #16
    // 3. mls v6.16b — subtract-product onto an all-ones dest
    ldr q6, [x19, #48]
    mls v6.16b, v0.16b, v1.16b
    str q6, [x20], #16
    // 4. mul v7.8b (Q=0) — upper half must zero; dest preloaded
    ldr q7, [x19, #32]
    mul v7.8b, v0.8b, v1.8b
    str q7, [x20], #16
    // 5. mul v8.8h — halfword products
    mul v8.8h, v0.8h, v1.8h
    str q8, [x20], #16
    // 6. mla v9.8h — halfword accumulate
    ldr q9, [x19, #32]
    mla v9.8h, v0.8h, v1.8h
    str q9, [x20], #16
    // 7. mls v10.8h — halfword subtract-product
    ldr q10, [x19, #48]
    mls v10.8h, v0.8h, v1.8h
    str q10, [x20], #16
    // 8. mul v11.4h (Q=0) — upper-half zeroing
    ldr q11, [x19, #32]
    mul v11.4h, v0.4h, v1.4h
    str q11, [x20], #16
    // 9. mul v12.4s — word products, 32-bit wrap
    mul v12.4s, v0.4s, v1.4s
    str q12, [x20], #16
    // 10. mla v13.4s — word accumulate
    ldr q13, [x19, #32]
    mla v13.4s, v0.4s, v1.4s
    str q13, [x20], #16
    // 11. mls v14.4s — word subtract-product
    ldr q14, [x19, #48]
    mls v14.4s, v0.4s, v1.4s
    str q14, [x20], #16
    // 12. mul v15.2s (Q=0) — upper-half zeroing
    ldr q15, [x19, #32]
    mul v15.2s, v0.2s, v1.2s
    str q15, [x20], #16
    // 13. the word form: mls v25.8h, v0.8h, v29.8h
    ldr q25, [x19, #32]
    mls v25.8h, v0.8h, v29.8h
    str q25, [x20], #16
    // 14. mla v26.2s (Q=0) — accumulate + upper-half zeroing
    ldr q26, [x19, #32]
    mla v26.2s, v0.2s, v1.2s
    str q26, [x20], #16
    // 15. rd==rn aliasing: mla v0.16b, v0.16b, v1.16b in place
    mla v0.16b, v0.16b, v1.16b
    str q0, [x20], #16
    // 16. rd==rm aliasing: mul v1.16b, v0.16b, v1.16b in place
    mul v1.16b, v0.16b, v1.16b
    str q1, [x20], #16
    // 17. mls onto a zero destination = lane negate
    ldr q27, [x21]
    mls v27.16b, v0.16b, v1.16b
    str q27, [x20], #16
    // 18. mls v28.4h (Q=0) — subtract-product + upper-half zeroing
    ldr q28, [x19, #32]
    mls v28.4h, v0.4h, v1.4h
    str q28, [x20], #16
    // write(1, out, 288)
    mov x0, #1
    adr x1, out
    mov x2, #288
    mov x8, #64
    svc #0
    mov x0, #0
    mov x8, #93
    svc #0
.data
.balign 16
data:
    // q0: byte lanes 3,5,255,128,0,1,200,100,7,11,13,17,19,23,29,31
    .byte 3, 5, 255, 128, 0, 1, 200, 100, 7, 11, 13, 17, 19, 23, 29, 31
    // q1: byte lanes 255,255,2,2,255,255,3,3,16,16,64,64,255,0,128,1
    .byte 255, 255, 2, 2, 255, 255, 3, 3, 16, 16, 64, 64, 255, 0, 128, 1
    // q2 (data+32): mla/mls destination preload 1..16
    .byte 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16
    // q3 (data+48): all-ones destination preload
    .xword 0xffffffffffffffff, 0xffffffffffffffff
    // q29 (data+64): that word's third source
    .byte 9, 9, 9, 9, 255, 255, 255, 255, 2, 2, 2, 2, 128, 128, 128, 128
zero: .skip 16
out: .skip 288
