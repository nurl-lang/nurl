.text
.globl _start
_start:
    // v0 = bytes 00..0f, v1 = bytes 10..1f
    adr x5, src
    ld1 {v0.16b}, [x5]
    add x6, x5, #16
    ld1 {v1.16b}, [x6]
    ext v2.16b, v0.16b, v1.16b, #4
    ext v3.8b, v0.8b, v1.8b, #3
    // in-place: rd == rn == rm
    ext v0.16b, v0.16b, v0.16b, #8
    adr x5, buf
    str q2, [x5], #16
    str q3, [x5], #16
    str q0, [x5], #16
    mov x0, #1
    adr x1, buf
    mov x2, #48
    mov x8, #64
    svc #0
    mov x0, #0
    mov x8, #93
    svc #0
.data
src: .byte 0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15
     .byte 16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31
buf: .skip 48
