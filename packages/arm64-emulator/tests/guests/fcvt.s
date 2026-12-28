// tests/guests/fcvt.s — semantics guest for the scalar FP precision
// converts (FCVT S<->D, ops 447..448,
// the word 0x1e624000 = fcvt s0, d0). Covers normals, signed
// zeros, infinities, quiet NaN payload propagation, subnormals,
// round-to-nearest-even ties (1+2^-24 -> 1.0f; 1+3*2^-24 -> the even
// neighbour 1+2*2^-23), double->float overflow (1e300 -> +inf), and
// the float-max boundary (exact max, the overflow midpoint tie ->
// +inf per RNE-even, one double-ulp below -> max). Freestanding;
// dumps raw result bits. Expected output captured from qemu-aarch64
// and committed in tests/expected/.
.text
.globl _start
_start:
    adr x22, dsrc                 // double source bit patterns
    adr x23, ssrc                 // float source bit patterns
    adr x21, out

    // ── fcvt s,d: D source -> S result (4 bytes each, 14 tests) ──
    ldr x19, [x22], #8            // 1.5
    fmov d0, x19
    fcvt s0, d0
    str s0, [x21]
    add x21, x21, #4
    ldr x19, [x22], #8            // 0.1
    fmov d0, x19
    fcvt s0, d0
    str s0, [x21]
    add x21, x21, #4
    ldr x19, [x22], #8            // +0.0
    fmov d0, x19
    fcvt s0, d0
    str s0, [x21]
    add x21, x21, #4
    ldr x19, [x22], #8            // -0.0
    fmov d0, x19
    fcvt s0, d0
    str s0, [x21]
    add x21, x21, #4
    ldr x19, [x22], #8            // +inf
    fmov d0, x19
    fcvt s0, d0
    str s0, [x21]
    add x21, x21, #4
    ldr x19, [x22], #8            // -inf
    fmov d0, x19
    fcvt s0, d0
    str s0, [x21]
    add x21, x21, #4
    ldr x19, [x22], #8            // qNaN (payload propagation)
    fmov d0, x19
    fcvt s0, d0
    str s0, [x21]
    add x21, x21, #4
    ldr x19, [x22], #8            // min double subnormal -> +0
    fmov d0, x19
    fcvt s0, d0
    str s0, [x21]
    add x21, x21, #4
    ldr x19, [x22], #8            // 1+2^-24: exact RNE tie -> 1.0f
    fmov d0, x19
    fcvt s0, d0
    str s0, [x21]
    add x21, x21, #4
    ldr x19, [x22], #8            // 1+3*2^-24: tie -> even 1+2*2^-23
    fmov d0, x19
    fcvt s0, d0
    str s0, [x21]
    add x21, x21, #4
    ldr x19, [x22], #8            // 1e300: overflow -> +inf
    fmov d0, x19
    fcvt s0, d0
    str s0, [x21]
    add x21, x21, #4
    ldr x19, [x22], #8            // float max exactly -> 0x7F7FFFFF
    fmov d0, x19
    fcvt s0, d0
    str s0, [x21]
    add x21, x21, #4
    ldr x19, [x22], #8            // overflow midpoint tie -> +inf
    fmov d0, x19
    fcvt s0, d0
    str s0, [x21]
    add x21, x21, #4
    ldr x19, [x22], #8            // one double-ulp below -> max
    fmov d0, x19
    fcvt s0, d0
    str s0, [x21]
    add x21, x21, #4

    // ── fcvt d,s: S source -> D result (8 bytes each, 8 tests) ──
    ldr w19, [x23], #4            // 1.5f
    fmov s0, w19
    fcvt d0, s0
    str d0, [x21]
    add x21, x21, #8
    ldr w19, [x23], #4            // 0.1f
    fmov s0, w19
    fcvt d0, s0
    str d0, [x21]
    add x21, x21, #8
    ldr w19, [x23], #4            // +0f
    fmov s0, w19
    fcvt d0, s0
    str d0, [x21]
    add x21, x21, #8
    ldr w19, [x23], #4            // -0f
    fmov s0, w19
    fcvt d0, s0
    str d0, [x21]
    add x21, x21, #8
    ldr w19, [x23], #4            // +inf f
    fmov s0, w19
    fcvt d0, s0
    str d0, [x21]
    add x21, x21, #8
    ldr w19, [x23], #4            // qNaN f (payload propagation)
    fmov s0, w19
    fcvt d0, s0
    str d0, [x21]
    add x21, x21, #8
    ldr w19, [x23], #4            // min float subnormal (exact)
    fmov s0, w19
    fcvt d0, s0
    str d0, [x21]
    add x21, x21, #8
    ldr w19, [x23], #4            // float max (exact)
    fmov s0, w19
    fcvt d0, s0
    str d0, [x21]
    add x21, x21, #8

    // write(1, out, 120)
    mov x0, #1
    adr x1, out
    mov x2, #120
    mov x8, #64
    svc #0
    mov x0, #0
    mov x8, #93
    svc #0
.data
.balign 8
dsrc:
    .xword 0x3FF8000000000000    // 1.5
    .xword 0x3FB999999999999A    // 0.1
    .xword 0x0000000000000000    // +0.0
    .xword 0x8000000000000000    // -0.0
    .xword 0x7FF0000000000000    // +inf
    .xword 0xFFF0000000000000    // -inf
    .xword 0x7FF8000000000000    // qNaN
    .xword 0x0000000000000001    // min double subnormal
    .xword 0x3FF0000010000000    // 1 + 2^-24 (RNE tie)
    .xword 0x3FF0000030000000    // 1 + 3*2^-24 (RNE tie)
    .xword 0x7E37E43C8800759C    // 1e300
    .xword 0x47EFFFFFE0000000    // float max exactly
    .xword 0x47EFFFFFF0000000    // overflow midpoint tie
    .xword 0x47EFFFFFEFFFFFFF    // one double-ulp below the tie
ssrc:
    .word 0x3FC00000             // 1.5f
    .word 0x3DCCCCCD             // 0.1f
    .word 0x00000000             // +0f
    .word 0x80000000             // -0f
    .word 0x7F800000             // +inf f
    .word 0x7FC00000             // qNaN f
    .word 0x00000001             // min float subnormal
    .word 0x7F7FFFFF             // float max
out: .skip 120
