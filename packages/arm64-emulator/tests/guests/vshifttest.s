// tests/guests/vshifttest.s — ASIMD variable-shift 3same family
// (sshl/ushl opc5=8, sqshl/uqshl=9, srshl/urshl=10, sqrshl/uqrshl=11;
// U selects unsigned) plus the Q=0 upper-half zeroing rule for 3same
// ops. Freestanding; dumps raw result bytes. Expected output was
// captured from qemu-aarch64 and committed in tests/expected/.
//
// Semantics proven by this guest (see src/interp.nu vshift_lane):
//   - the shift amount is the SIGNED LOW BYTE of the amount lane
//     (a halfword amount of 255 acts as -1, 256 as 0, 257 as 1)
//   - amt >= 0: left shift, wrapping (opc5 8/10) or saturating (9/11);
//     amounts >= the lane width give 0 (wrapping) or sign saturation
//     (saturating, val==0 gives 0)
//   - amt < 0: right shift by -amt, arithmetic (U=0) or logical (U=1),
//     with +1<<(s-1) rounding for opc5 10/11; s >= width gives the sign
//     pattern (signed non-rounding) or 0 (all other forms), except
//     unsigned rounding at s == width which gives 1 for lanes >= half
//   - Q=0 forms zero the upper half of the destination
.text
.globl _start
_start:
    adr x19, out
    adr x20, data
    ldr q1, [x20]         // v1 = byte values
    ldr q2, [x20, #16]    // v2 = byte amounts
    ldr q3, [x20, #32]    // v3 = halfword values
    ldr q4, [x20, #48]    // v4 = halfword amounts
    // 1..8: the eight ops on .16b with byte amounts
    sshl v0.16b, v1.16b, v2.16b
    str q0, [x19], #16
    ushl v0.16b, v1.16b, v2.16b
    str q0, [x19], #16
    sqshl v0.16b, v1.16b, v2.16b
    str q0, [x19], #16
    uqshl v0.16b, v1.16b, v2.16b
    str q0, [x19], #16
    srshl v0.16b, v1.16b, v2.16b
    str q0, [x19], #16
    urshl v0.16b, v1.16b, v2.16b
    str q0, [x19], #16
    sqrshl v0.16b, v1.16b, v2.16b
    str q0, [x19], #16
    uqrshl v0.16b, v1.16b, v2.16b
    str q0, [x19], #16
    // 9..12: halfword lanes (amount = signed low byte of the halfword)
    sshl v0.8h, v3.8h, v4.8h
    str q0, [x19], #16
    ushl v0.8h, v3.8h, v4.8h
    str q0, [x19], #16
    sqshl v0.8h, v3.8h, v4.8h
    str q0, [x19], #16
    srshl v0.8h, v3.8h, v4.8h
    str q0, [x19], #16
    // 13: word lanes; 14: dword lanes
    ldr q5, [x20, #64]
    ldr q6, [x20, #80]
    sshl v0.4s, v5.4s, v6.4s
    str q0, [x19], #16
    ldr q7, [x20, #96]
    ldr q8, [x20, #112]
    sshl v0.2d, v7.2d, v8.2d
    str q0, [x19], #16
    // 15..16: Q=0 forms must zero the upper half (marker preload)
    ldr q0, [x20, #128]
    sshl v0.8b, v1.8b, v2.8b
    str q0, [x19], #16
    ldr q0, [x20, #128]
    sqshl v0.4h, v3.4h, v4.4h
    str q0, [x19], #16
    // 17..22: edge cases — saturating left with amount >= width and
    // val == 0 vs nonzero; rounding right at s == width / s > width
    ldr q9, [x20, #144]   // edge values
    ldr q10, [x20, #160]  // edge amounts
    sqshl v0.16b, v9.16b, v10.16b
    str q0, [x19], #16
    uqshl v0.16b, v9.16b, v10.16b
    str q0, [x19], #16
    sqrshl v0.16b, v9.16b, v10.16b
    str q0, [x19], #16
    uqrshl v0.16b, v9.16b, v10.16b
    str q0, [x19], #16
    srshl v0.16b, v9.16b, v10.16b
    str q0, [x19], #16
    urshl v0.16b, v9.16b, v10.16b
    str q0, [x19], #16
    // 23..24: Q=0 upper-half zeroing for the pre-existing 3same add
    ldr q0, [x20, #128]
    add v0.8b, v1.8b, v2.8b
    str q0, [x19], #16
    ldr q0, [x20, #128]
    add v0.4h, v3.4h, v4.4h
    str q0, [x19], #16
    // write(1, out, out_end-out)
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
data:
    // v1 values (16 bytes): mixed signs/magnitudes
    .byte 0x81, 0x7f, 0x01, 0xff, 0x40, 0xc0, 0x55, 0xaa
    .byte 0x08, 0x10, 0x80, 0x00, 0x7f, 0x80, 0xff, 0x01
    // v2 byte amounts: 1,2,7,8,9,15,127,-1,-2,-7,-8,-9,-128,0,3,-3
    .byte 1, 2, 7, 8, 9, 15, 127, 0xff
    .byte 0xfe, 0xf9, 0xf8, 0xf7, 0x80, 0, 3, 0xfd
    // v3 halfword values
    .byte 0x01, 0x80, 0xff, 0x7f, 0x00, 0x40, 0xff, 0xbf
    .byte 0x34, 0x12, 0x00, 0x80, 0xff, 0xff, 0x01, 0x00
    // v4 halfword amounts: 1, 8, 15, 16, 17, 255, 256, 257
    .byte 0x01, 0x00, 0x08, 0x00, 0x0f, 0x00, 0x10, 0x00
    .byte 0x11, 0x00, 0xff, 0x00, 0x00, 0x01, 0x01, 0x01
    // v5 word values
    .byte 0x01, 0x00, 0x00, 0x80, 0xff, 0xff, 0xff, 0x7f
    .byte 0x00, 0x00, 0x00, 0x40, 0xff, 0xff, 0xff, 0xbf
    // v6 word amounts: 1, 31, 32, 33
    .byte 0x01, 0x00, 0x00, 0x00, 0x1f, 0x00, 0x00, 0x00
    .byte 0x20, 0x00, 0x00, 0x00, 0x21, 0x00, 0x00, 0x00
    // v7 dword values
    .byte 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x80
    .byte 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0x7f
    // v8 dword amounts: 1, 63
    .byte 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
    .byte 0x3f, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
    // marker (Q=0 preload)
    .byte 0xaa, 0xaa, 0xaa, 0xaa, 0xaa, 0xaa, 0xaa, 0xaa
    .byte 0xaa, 0xaa, 0xaa, 0xaa, 0xaa, 0xaa, 0xaa, 0xaa
    // v9 edge values: 0, 1, -1, 2, 127, -128, 100, 0, 55, -1, 0, 1, 200, 0, 0, 255
    .byte 0x00, 0x01, 0xff, 0x02, 0x7f, 0x80, 0x64, 0x00
    .byte 0x37, 0xff, 0x00, 0x01, 0xc8, 0x00, 0x00, 0xff
    // v10 edge amounts: 8, 8, 8, 100, 8, 8, -8, -8, -8, -128, -128, -1, -8, 127, -128, -8
    .byte 0x08, 0x08, 0x08, 0x64, 0x08, 0x08, 0xf8, 0xf8
    .byte 0xf8, 0x80, 0x80, 0xff, 0xf8, 0x7f, 0x80, 0xf8
.bss
.align 4
out: .skip 384
out_end: