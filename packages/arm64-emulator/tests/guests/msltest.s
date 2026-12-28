.text
.globl _start
_start:
    movi v0.4s, #0x7, msl #16
    movi v1.4s, #0x7, lsl #16
    movi v2.4s, #0x3, msl #8
    movi v3.4s, #0xff, msl #16
    movi v4.4s, #0x7f, msl #16
    // store all to memory
    adr x5, buf
    str q0, [x5], #16
    str q1, [x5], #16
    str q2, [x5], #16
    str q3, [x5], #16
    str q4, [x5], #16
    // write(1, buf, 80)
    mov x0, #1
    adr x1, buf
    mov x2, #80
    mov x8, #64
    svc #0
    mov x0, #0
    mov x8, #93
    svc #0
.data
buf: .skip 80
