// /tmp/misc2probe.s — semantics probe for the ASIMD 2misc
// compare-with-zero family (cmgt/cmge/cmeq/cmle/cmlt #0) and abs/neg,
// all lane sizes plus Q=0 forms. Dumps raw result bytes.
.text
.globl _start
_start:
    adr x19, out
    adr x20, data
    ldr q1, [x20]         // byte values
    ldr q3, [x20, #16]    // halfword values
    ldr q5, [x20, #32]    // word values
    ldr q7, [x20, #48]    // dword values
    // .16b: the five compares + abs + neg
    cmeq v0.16b, v1.16b, #0
    str q0, [x19], #16
    cmgt v0.16b, v1.16b, #0
    str q0, [x19], #16
    cmge v0.16b, v1.16b, #0
    str q0, [x19], #16
    cmle v0.16b, v1.16b, #0
    str q0, [x19], #16
    cmlt v0.16b, v1.16b, #0
    str q0, [x19], #16
    abs v0.16b, v1.16b
    str q0, [x19], #16
    neg v0.16b, v1.16b
    str q0, [x19], #16
    // .8h: same seven
    cmeq v0.8h, v3.8h, #0
    str q0, [x19], #16
    cmgt v0.8h, v3.8h, #0
    str q0, [x19], #16
    cmge v0.8h, v3.8h, #0
    str q0, [x19], #16
    cmle v0.8h, v3.8h, #0
    str q0, [x19], #16
    cmlt v0.8h, v3.8h, #0
    str q0, [x19], #16
    abs v0.8h, v3.8h
    str q0, [x19], #16
    neg v0.8h, v3.8h
    str q0, [x19], #16
    // .4s: cmgt, cmlt, abs, neg (includes 0x80000000)
    cmgt v0.4s, v5.4s, #0
    str q0, [x19], #16
    cmlt v0.4s, v5.4s, #0
    str q0, [x19], #16
    abs v0.4s, v5.4s
    str q0, [x19], #16
    neg v0.4s, v5.4s
    str q0, [x19], #16
    // .2d: cmgt, cmlt, abs, neg (includes 0x8000000000000000)
    cmgt v0.2d, v7.2d, #0
    str q0, [x19], #16
    cmlt v0.2d, v7.2d, #0
    str q0, [x19], #16
    abs v0.2d, v7.2d
    str q0, [x19], #16
    neg v0.2d, v7.2d
    str q0, [x19], #16
    // Q=0 forms with marker preload (upper half must zero)
    ldr q0, [x20, #64]
    cmeq v0.8b, v1.8b, #0
    str q0, [x19], #16
    ldr q0, [x20, #64]
    cmgt v0.8b, v1.8b, #0
    str q0, [x19], #16
    ldr q0, [x20, #64]
    cmlt v0.8b, v1.8b, #0
    str q0, [x19], #16
    ldr q0, [x20, #64]
    abs v0.8b, v1.8b
    str q0, [x19], #16
    ldr q0, [x20, #64]
    neg v0.8b, v1.8b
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
    // v1 byte values: 0, 1, -1, -128, 127, 64, -64, 85, -86, 8, 16, -127, 0, -1, 127, -128
    .byte 0x00, 0x01, 0xff, 0x80, 0x7f, 0x40, 0xc0, 0x55
    .byte 0xaa, 0x08, 0x10, 0x81, 0x00, 0xff, 0x7f, 0x80
    // v3 halfword values: 0, 1, -1, -32768, 32767, 16384, -16384, 0x1234
    .byte 0x00, 0x00, 0x01, 0x00, 0xff, 0xff, 0x00, 0x80
    .byte 0xff, 0x7f, 0x00, 0x40, 0x00, 0xc0, 0x34, 0x12
    // v5 word values: 0, 1, -1, 0x80000000
    .byte 0x00, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00
    .byte 0xff, 0xff, 0xff, 0xff, 0x00, 0x00, 0x00, 0x80
    // v7 dword values: 0, 0x8000000000000000
    .byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
    .byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x80
    // marker
    .byte 0xaa, 0xaa, 0xaa, 0xaa, 0xaa, 0xaa, 0xaa, 0xaa
    .byte 0xaa, 0xaa, 0xaa, 0xaa, 0xaa, 0xaa, 0xaa, 0xaa
.bss
.align 4
out: .skip 432
out_end: