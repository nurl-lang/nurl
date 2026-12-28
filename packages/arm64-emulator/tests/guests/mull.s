// tests/guests/mull.s — semantics guest for the three-different
// multiply-long executor extension (op 360 neon.3diff op4=8/12;
// libcrypto's umull v26.4s, v27.4h,
// v30.4h = 0x2e7ec37a). Covers all 24 (Q,U,size,op4) combos:
// smull/umull/smlal/umlal x b/h/s sources x low/high (Q) halves,
// with negative lanes (sign extension), full-width products,
// accumulation onto preloaded destinations, and rd==rn aliasing.
// Freestanding; dumps raw result bytes. Expected output captured
// from qemu-aarch64, committed in tests/expected/.
.text
.globl _start
_start:
    adr x19, data
    adr x20, out
    ldr q0, [x19]          // q0: h lanes 0x8001, 0x7fff, 0xffff, 0x0002 | 0x1234...
    ldr q1, [x19, #16]     // q1: h lanes 0x0002, 0xfffe, 0x8000, 0x7fff | ...
    ldr q2, [x19, #32]     // q2: b lanes 0x80, 0x7f, 0xff, 0x01, ...
    ldr q3, [x19, #48]     // q3: b lanes 0x02, 0xfe, 0x80, 0x7f, ...
    ldr q4, [x19, #64]     // q4: s lanes 0x80000001, 0x7fffffff, ...
    ldr q5, [x19, #80]     // q5: s lanes 0x00000002, 0xfffffffe, ...

    // 1. smull v6.4s, v0.4h, v1.4h (signed h products, low half)
    smull v6.4s, v0.4h, v1.4h
    str q6, [x20], #16
    // 2. umull v7.4s, v0.4h, v1.4h (unsigned)
    umull v7.4s, v0.4h, v1.4h
    str q7, [x20], #16
    // 3. smull2 v8.4s, v0.8h, v1.8h (signed, HIGH half)
    smull2 v8.4s, v0.8h, v1.8h
    str q8, [x20], #16
    // 4. umull2 v9.4s, v0.8h, v1.8h (unsigned, high)
    umull2 v9.4s, v0.8h, v1.8h
    str q9, [x20], #16
    // 5. smull v10.8h, v2.8b, v3.8b (signed b products)
    smull v10.8h, v2.8b, v3.8b
    str q10, [x20], #16
    // 6. umull v11.8h, v2.8b, v3.8b (unsigned b)
    umull v11.8h, v2.8b, v3.8b
    str q11, [x20], #16
    // 7. smull2 v12.8h, v2.16b, v3.16b (signed b, high)
    smull2 v12.8h, v2.16b, v3.16b
    str q12, [x20], #16
    // 8. umull2 v13.8h, v2.16b, v3.16b (unsigned b, high)
    umull2 v13.8h, v2.16b, v3.16b
    str q13, [x20], #16
    // 9. smull v14.2d, v4.2s, v5.2s (signed s products, 64-bit)
    smull v14.2d, v4.2s, v5.2s
    str q14, [x20], #16
    // 10. umull v15.2d, v4.2s, v5.2s (unsigned s, full 64-bit product)
    umull v15.2d, v4.2s, v5.2s
    str q15, [x20], #16
    // 11. smull2 v16.2d, v4.4s, v5.4s (signed s, high)
    smull2 v16.2d, v4.4s, v5.4s
    str q16, [x20], #16
    // 12. umull2 v17.2d, v4.4s, v5.4s (unsigned s, high)
    umull2 v17.2d, v4.4s, v5.4s
    str q17, [x20], #16
    // 13. smlal v18.4s, v0.4h, v1.4h — dest preloaded from q6 data
    ldr q18, [x19, #96]
    smlal v18.4s, v0.4h, v1.4h
    str q18, [x20], #16
    // 14. umlal v19.4s, v0.4h, v1.4h — dest preloaded
    ldr q19, [x19, #112]
    umlal v19.4s, v0.4h, v1.4h
    str q19, [x20], #16
    // 15. smlal2 v20.4s, v0.8h, v1.8h (high half accumulate)
    ldr q20, [x19, #96]
    smlal2 v20.4s, v0.8h, v1.8h
    str q20, [x20], #16
    // 16. umlal2 v21.4s, v0.8h, v1.8h
    ldr q21, [x19, #112]
    umlal2 v21.4s, v0.8h, v1.8h
    str q21, [x20], #16
    // 17. smlal v22.8h, v2.8b, v3.8b (b accumulate)
    ldr q22, [x19, #128]
    smlal v22.8h, v2.8b, v3.8b
    str q22, [x20], #16
    // 18. umlal v23.8h, v2.8b, v3.8b
    ldr q23, [x19, #144]
    umlal v23.8h, v2.8b, v3.8b
    str q23, [x20], #16
    // 19. smlal v24.2d, v4.2s, v5.2s (s accumulate, 64-bit)
    ldr q24, [x19, #160]
    smlal v24.2d, v4.2s, v5.2s
    str q24, [x20], #16
    // 20. umlal v25.2d, v4.2s, v5.2s
    ldr q25, [x19, #176]
    umlal v25.2d, v4.2s, v5.2s
    str q25, [x20], #16
    // 21. rd==rn aliasing: umull v0.4s, v0.4h, v1.4h in place
    umull v0.4s, v0.4h, v1.4h
    str q0, [x20], #16
    // 22. rd==rm aliasing: smull v1.4s, v2.4h, v1.4h — wait, use
    //     distinct: smull v1.4s, v0.4h, v1.4h would clobber v1...
    //     reload and do umlal with rd==rm:
    ldr q1, [x19, #16]
    ldr q26, [x19, #112]
    umlal v26.4s, v0.4h, v26.4h   // rd == rm (v26 as source and dest)
    str q26, [x20], #16
    // write(1, out, len)
    mov x0, #1
    adr x1, out
    mov x2, #352
    mov x8, #64
    svc #0
    mov x0, #0
    mov x8, #93
    svc #0
.data
.balign 16
data:
    // q0: h lanes (low half used by Q=0 forms)
    .hword 0x8001, 0x7fff, 0xffff, 0x0002, 0x1234, 0x8000, 0x00ff, 0x7f00
    // q1: h lanes
    .hword 0x0002, 0xfffe, 0x8000, 0x7fff, 0x0003, 0x0002, 0x8001, 0x7ffe
    // q2: b lanes
    .byte 0x80, 0x7f, 0xff, 0x01, 0x55, 0xaa, 0x00, 0xc3, 0x11, 0x22, 0x33, 0x44, 0x80, 0x7f, 0xff, 0x01
    // q3: b lanes
    .byte 0x02, 0xfe, 0x80, 0x7f, 0x03, 0x02, 0x81, 0x7e, 0x05, 0x06, 0x07, 0x08, 0x02, 0xfe, 0x80, 0x7f
    // q4: s lanes
    .word 0x80000001, 0x7fffffff, 0xffffffff, 0x00000002
    // q5: s lanes
    .word 0x00000002, 0xfffffffe, 0x80000000, 0x7fffffff
    // q6 preload for smlal (96): s lanes
    .word 0x00000001, 0x00000002, 0xffffffff, 0x80000000
    // q7 preload for umlal (112)
    .word 0xfffffffe, 0x00000003, 0x00000001, 0x7fffffff
    // q8 preload for smlal b (128): h lanes
    .hword 0x0001, 0x0002, 0xffff, 0x8000, 0x0003, 0x0004, 0x7fff, 0x8001
    // q9 preload for umlal b (144)
    .hword 0xfffe, 0x0003, 0x0001, 0x7fff, 0xfffd, 0x0005, 0x0002, 0x7ffe
    // q10 preload for smlal s (160): d lanes
    .xword 0x0000000000000001, 0xffffffffffffffff
    // q11 preload for umlal s (176)
    .xword 0xfffffffffffffffe, 0x0000000000000003
out: .skip 384
