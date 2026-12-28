// tests/guests/lane1.s — semantics guest for the ASIMD load/store
// single-structure-to-one-lane family (ld1/ld2/ld3/ld4/st1..st4 lane
// forms, ops 462..464, the word 0x0d400640 =
// ld1 { v0.b }[1], [x18]). Covers every element class (.b/.h/.s/.d),
// register counts 1..4, load and store, lane preservation (each
// register is preloaded with a distinctive 16-byte pattern and
// dumped whole — other lanes and the Q=0 upper 64 must survive),
// post-index immediate and register forms (base register dumped
// after — dumped as deltas from the data labels so the output
// is independent of the load base) and register-index wraparound. (The rn=31 SP base rule is
// covered by the ordinary load/store guests; it is not repeated here
// because reading [sp] would make the output depend on argv/env.)
// Freestanding; expected output captured from qemu-aarch64 and
// committed in tests/expected/.
.text
.globl _start
_start:
    adr x20, pattern
    adr x21, out
    adr x18, srcdata
    adr x19, dstdata
    adr x23, srcdata
    adr x24, dstdata

    // preload v0..v3 with the pattern before every case
    // (macro-expanded inline: ldp q0,q1 / ldp q2,q3)
    // ld1 {v0.b}[1] — the word, Q=0 upper must survive
    ldp q0, q1, [x20]
    ldp q2, q3, [x20, #32]
    ld1 { v0.b }[1], [x18]
    str q0, [x21], #16
    adr x18, srcdata
    adr x19, dstdata

    // ld1 {v0.b}[15] — Q=1 high lane
    ldp q0, q1, [x20]
    ldp q2, q3, [x20, #32]
    ld1 { v0.b }[15], [x18]
    str q0, [x21], #16
    adr x18, srcdata
    adr x19, dstdata

    // ld1 {v0.h}[3]
    ldp q0, q1, [x20]
    ldp q2, q3, [x20, #32]
    ld1 { v0.h }[3], [x18]
    str q0, [x21], #16
    adr x18, srcdata
    adr x19, dstdata

    // ld1 {v0.s}[2]
    ldp q0, q1, [x20]
    ldp q2, q3, [x20, #32]
    ld1 { v0.s }[2], [x18]
    str q0, [x21], #16
    adr x18, srcdata
    adr x19, dstdata

    // ld1 {v0.d}[1]
    ldp q0, q1, [x20]
    ldp q2, q3, [x20, #32]
    ld1 { v0.d }[1], [x18]
    str q0, [x21], #16
    adr x18, srcdata
    adr x19, dstdata

    // ld1 {v0.d}[0]
    ldp q0, q1, [x20]
    ldp q2, q3, [x20, #32]
    ld1 { v0.d }[0], [x18]
    str q0, [x21], #16
    adr x18, srcdata
    adr x19, dstdata

    // ld2 {v0.b,v1.b}[3] — two registers
    ldp q0, q1, [x20]
    ldp q2, q3, [x20, #32]
    ld2 { v0.b, v1.b }[3], [x18]
    str q0, [x21], #16
    str q1, [x21], #16
    adr x18, srcdata
    adr x19, dstdata

    // ld3 {v0.s,v1.s,v2.s}[2] — three registers
    ldp q0, q1, [x20]
    ldp q2, q3, [x20, #32]
    ld3 { v0.s, v1.s, v2.s }[2], [x18]
    str q0, [x21], #16
    str q1, [x21], #16
    str q2, [x21], #16
    adr x18, srcdata
    adr x19, dstdata

    // ld4 {v0.b..v3.b}[5] — four registers
    ldp q0, q1, [x20]
    ldp q2, q3, [x20, #32]
    ld4 { v0.b, v1.b, v2.b, v3.b }[5], [x18]
    str q0, [x21], #16
    str q1, [x21], #16
    str q2, [x21], #16
    str q3, [x21], #16
    adr x18, srcdata
    adr x19, dstdata

    // ld2 {v31.b,v0.b}[0] — register wraparound
    ldp q0, q1, [x20]
    ldp q2, q3, [x20, #32]
    ld2 { v31.b, v0.b }[0], [x18]
    str q31, [x21], #16
    str q0, [x21], #16
    adr x18, srcdata
    adr x19, dstdata

    // st1 {v0.b}[1] — store one lane
    ldp q0, q1, [x20]
    ldp q2, q3, [x20, #32]
    st1 { v0.b }[1], [x19]
    ldr q0, [x19]
    str q0, [x21], #16
    adr x18, srcdata
    adr x19, dstdata

    // st2 {v0.s,v1.s}[1] — store two lanes
    ldp q0, q1, [x20]
    ldp q2, q3, [x20, #32]
    st2 { v0.s, v1.s }[1], [x19]
    ldr q0, [x19]
    str q0, [x21], #16
    adr x18, srcdata
    adr x19, dstdata

    // st4 {v0.d..v3.d}[0] — store 32 bytes
    ldp q0, q1, [x20]
    ldp q2, q3, [x20, #32]
    st4 { v0.d, v1.d, v2.d, v3.d }[0], [x19]
    ldr q0, [x19]
    str q0, [x21], #16
    ldr q1, [x19, #16]
    str q1, [x21], #16
    adr x18, srcdata
    adr x19, dstdata

    // ld1 {v0.b}[1], [x18], #1 — post-index immediate
    ldp q0, q1, [x20]
    ldp q2, q3, [x20, #32]
    ld1 { v0.b }[1], [x18], #1
    str q0, [x21], #16
    sub x22, x18, x23
    str x22, [x21], #8
    adr x18, srcdata
    adr x19, dstdata

    // ld1 {v0.d}[1], [x18], x19 — post-index register
    ldp q0, q1, [x20]
    ldp q2, q3, [x20, #32]
    mov x19, #16
    ld1 { v0.d }[1], [x18], x19
    str q0, [x21], #16
    sub x22, x18, x23
    str x22, [x21], #8
    adr x18, srcdata
    adr x19, dstdata

    // st1 {v0.b}[1], [x19], #1 — store post-index
    ldp q0, q1, [x20]
    ldp q2, q3, [x20, #32]
    st1 { v0.b }[1], [x19], #1
    sub x22, x19, x24
    str x22, [x21], #8
    adr x19, dstdata
    ldr q0, [x19]
    str q0, [x21], #16
    adr x18, srcdata
    adr x19, dstdata

    // write(1, out, 408)
    mov x0, #1
    adr x1, out
    mov x2, #408
    mov x8, #64
    svc #0
    mov x0, #0
    mov x8, #93
    svc #0
.data
.balign 16
pattern:
    .xword 0xFFEEDDCCBBAA9988, 0x7766554433221100
    .xword 0x0123456789ABCDEF, 0xFEDCBA9876543210
srcdata:
    .xword 0x0123456789ABCDEF, 0xFEDCBA9876543210
    .xword 0x0F1E2D3C4B5A6978, 0x8877665544332211
dstdata:
    .xword 0xAAAAAAAAAAAAAAAA, 0xBBBBBBBBBBBBBBBB
    .xword 0xCCCCCCCCCCCCCCCC, 0xDDDDDDDDDDDDDDDD
out: .skip 408
