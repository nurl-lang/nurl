// tests/guests/scvtf.s — semantics guest for the integer->scalar-FP
// converts (SCVTF/UCVTF, ops 449..456,
// the word 0x1e620100 = scvtf d0, w8). All 8 forms across
// zeros, signs, extrema (i64/u64 min/max), RNE ties (2^24+1, 2^53+1,
// 2^64-2^11) and exactness boundaries. Freestanding; dumps raw result
// bits. Expected output captured from qemu-aarch64 and committed in
// tests/expected/.
.text
.globl _start
_start:
    adr x22, src
    adr x21, out
    ldr w19, [x22], #4            // scvtf.s.w 0
    scvtf s0, w19
    str s0, [x21]
    add x21, x21, #4
    ldr w19, [x22], #4            // scvtf.s.w 1
    scvtf s0, w19
    str s0, [x21]
    add x21, x21, #4
    ldr w19, [x22], #4            // scvtf.s.w -1
    scvtf s0, w19
    str s0, [x21]
    add x21, x21, #4
    ldr w19, [x22], #4            // scvtf.s.w 2^31-1
    scvtf s0, w19
    str s0, [x21]
    add x21, x21, #4
    ldr w19, [x22], #4            // scvtf.s.w -2^31
    scvtf s0, w19
    str s0, [x21]
    add x21, x21, #4
    ldr w19, [x22], #4            // scvtf.s.w 2^24+1 tie
    scvtf s0, w19
    str s0, [x21]
    add x21, x21, #4
    ldr w19, [x22], #4            // scvtf.s.w 2^24+3 tie
    scvtf s0, w19
    str s0, [x21]
    add x21, x21, #4
    ldr w19, [x22], #4            // scvtf.d.w -1
    scvtf d0, w19
    str d0, [x21]
    add x21, x21, #8
    ldr w19, [x22], #4            // scvtf.d.w 2^31-1
    scvtf d0, w19
    str d0, [x21]
    add x21, x21, #8
    ldr w19, [x22], #4            // scvtf.d.w -2^31
    scvtf d0, w19
    str d0, [x21]
    add x21, x21, #8
    ldr x19, [x22], #8            // scvtf.s.x i64max
    scvtf s0, x19
    str s0, [x21]
    add x21, x21, #4
    ldr x19, [x22], #8            // scvtf.s.x i64min
    scvtf s0, x19
    str s0, [x21]
    add x21, x21, #4
    ldr x19, [x22], #8            // scvtf.s.x -3
    scvtf s0, x19
    str s0, [x21]
    add x21, x21, #4
    ldr x19, [x22], #8            // scvtf.s.x 2^24+1 tie
    scvtf s0, x19
    str s0, [x21]
    add x21, x21, #4
    ldr x19, [x22], #8            // scvtf.d.x i64max -> 2^63
    scvtf d0, x19
    str d0, [x21]
    add x21, x21, #8
    ldr x19, [x22], #8            // scvtf.d.x i64min
    scvtf d0, x19
    str d0, [x21]
    add x21, x21, #8
    ldr x19, [x22], #8            // scvtf.d.x 2^53+1 tie
    scvtf d0, x19
    str d0, [x21]
    add x21, x21, #8
    ldr x19, [x22], #8            // scvtf.d.x -1
    scvtf d0, x19
    str d0, [x21]
    add x21, x21, #8
    ldr w19, [x22], #4            // ucvtf.s.w 2^32-1
    ucvtf s0, w19
    str s0, [x21]
    add x21, x21, #4
    ldr w19, [x22], #4            // ucvtf.s.w 2^31
    ucvtf s0, w19
    str s0, [x21]
    add x21, x21, #4
    ldr w19, [x22], #4            // ucvtf.s.w 2^24+1 tie
    ucvtf s0, w19
    str s0, [x21]
    add x21, x21, #4
    ldr w19, [x22], #4            // ucvtf.d.w 2^32-1 exact
    ucvtf d0, w19
    str d0, [x21]
    add x21, x21, #8
    ldr w19, [x22], #4            // ucvtf.d.w 2^31 exact
    ucvtf d0, w19
    str d0, [x21]
    add x21, x21, #8
    ldr x19, [x22], #8            // ucvtf.s.x 2^64-1 -> 2^64
    ucvtf s0, x19
    str s0, [x21]
    add x21, x21, #4
    ldr x19, [x22], #8            // ucvtf.s.x 2^63
    ucvtf s0, x19
    str s0, [x21]
    add x21, x21, #4
    ldr x19, [x22], #8            // ucvtf.d.x 2^64-1 -> 2^64
    ucvtf d0, x19
    str d0, [x21]
    add x21, x21, #8
    ldr x19, [x22], #8            // ucvtf.d.x 2^64-2^10 RNE tie -> 2^64
    ucvtf d0, x19
    str d0, [x21]
    add x21, x21, #8
    ldr x19, [x22], #8            // ucvtf.d.x 2^64-2^11 exact (1 ulp below)
    ucvtf d0, x19
    str d0, [x21]
    add x21, x21, #8
    ldr x19, [x22], #8            // ucvtf.d.x 2^64-2^12 exact (2 ulps below)
    ucvtf d0, x19
    str d0, [x21]
    add x21, x21, #8
    // write(1, out, 168)
    mov x0, #1
    adr x1, out
    mov x2, #168
    mov x8, #64
    svc #0
    mov x0, #0
    mov x8, #93
    svc #0
.data
.balign 8
src:
    .word 0x00000000             // scvtf.s.w 0
    .word 0x00000001             // scvtf.s.w 1
    .word 0xffffffff             // scvtf.s.w -1
    .word 0x7fffffff             // scvtf.s.w 2^31-1
    .word 0x80000000             // scvtf.s.w -2^31
    .word 0x01000001             // scvtf.s.w 2^24+1 tie
    .word 0x01000003             // scvtf.s.w 2^24+3 tie
    .word 0xffffffff             // scvtf.d.w -1
    .word 0x7fffffff             // scvtf.d.w 2^31-1
    .word 0x80000000             // scvtf.d.w -2^31
    .xword 0x7fffffffffffffff         // scvtf.s.x i64max
    .xword 0x8000000000000000         // scvtf.s.x i64min
    .xword 0xfffffffffffffffd         // scvtf.s.x -3
    .xword 0x0000000001000001         // scvtf.s.x 2^24+1 tie
    .xword 0x7fffffffffffffff         // scvtf.d.x i64max -> 2^63
    .xword 0x8000000000000000         // scvtf.d.x i64min
    .xword 0x0020000000000001         // scvtf.d.x 2^53+1 tie
    .xword 0xffffffffffffffff         // scvtf.d.x -1
    .word 0xffffffff             // ucvtf.s.w 2^32-1
    .word 0x80000000             // ucvtf.s.w 2^31
    .word 0x01000001             // ucvtf.s.w 2^24+1 tie
    .word 0xffffffff             // ucvtf.d.w 2^32-1 exact
    .word 0x80000000             // ucvtf.d.w 2^31 exact
    .xword 0xffffffffffffffff         // ucvtf.s.x 2^64-1 -> 2^64
    .xword 0x8000000000000000         // ucvtf.s.x 2^63
    .xword 0xffffffffffffffff         // ucvtf.d.x 2^64-1 -> 2^64
    .xword 0xfffffffffffffc00         // ucvtf.d.x 2^64-2^10 RNE tie
    .xword 0xfffffffffffff800         // ucvtf.d.x 2^64-2^11 exact
    .xword 0xfffffffffffff000         // ucvtf.d.x 2^64-2^12 exact
out: .skip 168
