.text
.globl _start
_start:
    // pre-fill all with 0xff so we can see zeroing/RMW behavior
    movi v0.16b, #0xff
    movi v1.16b, #0xff
    movi v2.16b, #0xff
    movi v3.16b, #0xff
    movi v4.16b, #0xff
    movi v5.16b, #0xff
    movi v6.16b, #0xff
    movi v7.16b, #0xff
    movi v8.16b, #0xff
    movi v9.16b, #0xff
    movi v10.16b, #0xff
    movi v11.16b, #0xff
    movi v12.16b, #0xff
    movi v13.16b, #0xff
    movi v14.16b, #0xff
    movi v15.16b, #0xff
    movi v16.16b, #0xff
    movi v0.4s, #0xc
    movi v1.2s, #0x1
    movi v2.2s, #0x80, lsl #16
    movi v3.2s, #0x80, lsl #24
    mvni v4.4s, #0x3
    mvni v5.2s, #0x0
    mvni v6.2s, #0x80, lsl #16
    mvni v7.2s, #0x7f, msl #16
    movi v8.2s, #0x7, msl #16
    movi v9.2s, #0x3, msl #8
    movi d10, #0
    movi v11.16b, #0x1
    movi v12.16b, #0x20
    bic v13.8h, #0xf0
    bic v14.8h, #0xf, lsl #8
    adr x5, buf
    str q0, [x5], #16
    str q1, [x5], #16
    str q2, [x5], #16
    str q3, [x5], #16
    str q4, [x5], #16
    str q5, [x5], #16
    str q6, [x5], #16
    str q7, [x5], #16
    str q8, [x5], #16
    str q9, [x5], #16
    str q10, [x5], #16
    str q11, [x5], #16
    str q12, [x5], #16
    str q13, [x5], #16
    str q14, [x5], #16
    mov x0, #1
    adr x1, buf
    mov x2, #240
    mov x8, #64
    svc #0
    mov x0, #0
    mov x8, #93
    svc #0
.data
buf: .skip 272
