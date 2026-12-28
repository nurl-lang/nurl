// tests/guests/neontest.s — directed NEON hazard tests, verified
// byte-for-byte against qemu-aarch64: uminp pairwise mins (distinct
// and self-assign rd==rn==rm forms), the cmeq+shrn+fmov zero-detect
// chain with zeros in the lower and upper half, and ldp q pair with
// pre-index writeback. Original code; dumps raw result bytes.
.text
.globl _start
_start:
    adr x19, buf
    adr x20, out
    // test 1: cmeq + shrn + fmov chain with zero at byte 8 of v1
    // load 16 bytes: bytes 0-7 = 0x41, byte 8 = 0, bytes 9-15 = 0x42
    mov w0, #0x41
    mov x1, #0
1:  strb w0, [x19, x1]
    add x1, x1, #1
    cmp x1, #8
    b.lo 1b
    strb wzr, [x19, #8]
    mov w0, #0x42
    mov x1, #9
2:  strb w0, [x19, x1]
    add x1, x1, #1
    cmp x1, #16
    b.lo 2b
    ldr q1, [x19]
    cmeq v0.16b, v1.16b, #0
    shrn v0.8b, v0.8h, #4
    fmov x3, d0
    str x3, [x20], #8
    // test 2: same but zero at byte 3 (lower half)
    mov w0, #0x41
    mov x1, #0
3:  strb w0, [x19, x1]
    add x1, x1, #1
    cmp x1, #16
    b.lo 3b
    strb wzr, [x19, #3]
    ldr q1, [x19]
    cmeq v0.16b, v1.16b, #0
    shrn v0.8b, v0.8h, #4
    fmov x3, d0
    str x3, [x20], #8
    // test 3: uminp v0.16b, v1.16b, v2.16b with known values
    // v1 = bytes 0..15 = 5,3,8,1,9,2,7,4,6,0,11,10,13,12,15,14
    // v2 = bytes 0..15 = 20,21,22,23,24,25,26,27,28,29,30,31,32,33,34,35
    adr x21, v1data
    adr x22, v2data
    ldr q1, [x21]
    ldr q2, [x22]
    uminp v0.16b, v1.16b, v2.16b
    str q0, [x20], #16
    // test 4: uminp v0.16b, v0.16b, v0.16b (self) on the result
    uminp v0.16b, v0.16b, v0.16b
    str q0, [x20], #16
    // test 5: ldp q1, q2, [x1, #0x20]! — pair load with pre-index
    adr x23, pdata
    mov x24, x23
    ldp q1, q2, [x24, #0x20]!
    str q1, [x20], #16
    str q2, [x20], #16
    sub x24, x24, x23
    str x24, [x20], #8        // how far the writeback moved it
    // write(1, out, 88)
    mov x0, #1
    adr x1, out
    mov x2, #88
    mov x8, #64
    svc #0
    mov x0, #0
    mov x8, #93
    svc #0
.data
    .balign 16
buf: .skip 16
v1data: .byte 5,3,8,1,9,2,7,4,6,0,11,10,13,12,15,14
v2data: .byte 20,21,22,23,24,25,26,27,28,29,30,31,32,33,34,35
pdata: .byte 1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16
       .byte 17,18,19,20,21,22,23,24,25,26,27,28,29,30,31,32
       .byte 33,34,35,36,37,38,39,40,41,42,43,44,45,46,47,48
       .byte 49,50,51,52,53,54,55,56,57,58,59,60,61,62,63,64
out: .skip 96
