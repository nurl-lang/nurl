// tests/guests/shimmtest.s — ASIMD shift-by-immediate family:
// sshr/ushr (incl. full-width shifts), ssra/usra, srshr/urshr,
// srsra/ursra, sri, shl/sli, sqshlu, sqshl/uqshl, shrn/sqshrun,
// rshrn/sqrshrun, sqshrn/uqshrn, sqrshrn/uqrshrn, sshll/ushll,
// Q=0 and Q=1 ("2") forms. Freestanding; dumps raw result bytes.
// Expected output captured from qemu-aarch64
// (tests/expected/shimmtest.stdout). Every dest is preloaded with
// the 0xaa marker so writes, preserves and zeroing are all visible.
.text
.globl _start
_start:
    adr x19, out
    adr x20, vA
    adr x21, vB
    adr x22, vC
    adr x23, vD
    adr x24, marker
    ldr q1, [x20]          // v1 = byte lanes
    ldr q2, [x21]          // v2 = halfword lanes
    ldr q3, [x22]          // v3 = word lanes
    ldr q4, [x23]          // v4 = dword lanes
    // ── plain right shifts ──────────────────────────────────────
    ldr q0, [x24]
    sshr v0.16b, v1.16b, #3
    str q0, [x19], #16
    ldr q0, [x24]
    ushr v0.16b, v1.16b, #8      // full width (byte)
    str q0, [x19], #16
    ldr q0, [x24]
    sshr v0.2d, v4.2d, #64       // full width (dword)
    str q0, [x19], #16
    ldr q0, [x24]
    ushr v0.4s, v3.4s, #32       // full width (word)
    str q0, [x19], #16
    // ── right shift accumulate ──────────────────────────────────
    ldr q0, [x24]
    ssra v0.16b, v1.16b, #3
    str q0, [x19], #16
    ldr q0, [x24]
    usra v0.8h, v2.8h, #5
    str q0, [x19], #16
    ldr q29, [x24]               // the curl stop word:
    ldr q30, [x23]               // usra v29.2d, v30.2d, #47
    usra v29.2d, v30.2d, #47
    str q29, [x19], #16
    // ── rounding right shifts ──────────────────────────────────
    ldr q0, [x24]
    srshr v0.16b, v1.16b, #3
    str q0, [x19], #16
    ldr q0, [x24]
    urshr v0.8h, v2.8h, #9
    str q0, [x19], #16
    ldr q0, [x24]
    srsra v0.4s, v3.4s, #7
    str q0, [x19], #16
    ldr q0, [x24]
    ursra v0.2d, v4.2d, #13
    str q0, [x19], #16
    // ── insert forms ────────────────────────────────────────────
    ldr q0, [x24]
    sri v0.16b, v1.16b, #3
    str q0, [x19], #16
    ldr q0, [x24]
    shl v0.16b, v1.16b, #3
    str q0, [x19], #16
    ldr q0, [x24]
    sli v0.8h, v2.8h, #5
    str q0, [x19], #16
    // ── saturating left ─────────────────────────────────────────
    ldr q0, [x24]
    sqshlu v0.16b, v1.16b, #2
    str q0, [x19], #16
    ldr q0, [x24]
    sqshl v0.16b, v1.16b, #2
    str q0, [x19], #16
    ldr q0, [x24]
    uqshl v0.8h, v2.8h, #3
    str q0, [x19], #16
    // ── narrowing (Q=0 writes low half + zeroes upper;
    //    Q=1 "2" forms write high half, preserve low) ────────────
    ldr q0, [x24]
    shrn v0.8b, v2.8h, #4
    str q0, [x19], #16
    ldr q0, [x24]
    shrn2 v0.16b, v2.8h, #4
    str q0, [x19], #16
    ldr q0, [x24]
    sqshrun v0.8b, v2.8h, #4
    str q0, [x19], #16
    ldr q0, [x24]
    sqshrun2 v0.16b, v2.8h, #4
    str q0, [x19], #16
    ldr q0, [x24]
    rshrn v0.8b, v2.8h, #4
    str q0, [x19], #16
    ldr q0, [x24]
    sqrshrun v0.8b, v2.8h, #4
    str q0, [x19], #16
    ldr q0, [x24]
    sqshrn v0.8b, v2.8h, #4
    str q0, [x19], #16
    ldr q0, [x24]
    uqshrn v0.8b, v2.8h, #4
    str q0, [x19], #16
    ldr q0, [x24]
    sqrshrn v0.8b, v2.8h, #4
    str q0, [x19], #16
    ldr q0, [x24]
    uqrshrn v0.8b, v2.8h, #4
    str q0, [x19], #16
    ldr q0, [x24]
    shrn v0.2s, v4.2d, #17       // from dword source, Q=0
    str q0, [x19], #16
    ldr q0, [x24]
    shrn2 v0.4s, v4.2d, #17      // from dword source, Q=1
    str q0, [x19], #16
    // ── long left shifts (dest always full 16 bytes;
    //    Q selects the source half) ─────────────────────────────
    ldr q0, [x24]
    sshll v0.8h, v1.8b, #3       // Q=0: src low half
    str q0, [x19], #16
    ldr q0, [x24]
    sshll2 v0.8h, v1.16b, #3     // Q=1: src high half
    str q0, [x19], #16
    ldr q0, [x24]
    ushll v0.4s, v2.4h, #5       // Q=0
    str q0, [x19], #16
    ldr q0, [x24]
    ushll2 v0.4s, v2.8h, #5      // Q=1
    str q0, [x19], #16
    ldr q0, [x24]
    sshll v0.2d, v3.2s, #7       // Q=0 from word source
    str q0, [x19], #16
    // ── write(1, out, out_end-out); exit(0) ─────────────────────
    mov x0, #1
    adr x1, out
    adr x2, out_end
    sub x2, x2, x1
    mov x8, #64
    svc #0
    mov x0, #0
    mov x8, #93
    svc #0
.data
.align 4
vA: .byte 0x80, 0x7f, 0x01, 0xff, 0x40, 0xc0, 0x55, 0xaa
    .byte 0x08, 0x10, 0x80, 0x00, 0x7f, 0x80, 0xff, 0x01
vB: .byte 0x01, 0x80, 0xff, 0x7f, 0x00, 0x40, 0xff, 0xbf
    .byte 0x34, 0x12, 0x00, 0x80, 0xff, 0xff, 0x01, 0x00
vC: .byte 0x01, 0x00, 0x00, 0x80, 0xff, 0xff, 0xff, 0x7f
    .byte 0x00, 0x00, 0x00, 0x40, 0xff, 0xff, 0xff, 0xbf
vD: .byte 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x80
    .byte 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0x7f
marker:
    .byte 0xaa, 0xaa, 0xaa, 0xaa, 0xaa, 0xaa, 0xaa, 0xaa
    .byte 0xaa, 0xaa, 0xaa, 0xaa, 0xaa, 0xaa, 0xaa, 0xaa
.bss
.align 4
out: .skip 544
out_end: