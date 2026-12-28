// tests/guests/satsub.s — directed guest for the ASIMD saturating
// subtract family sqsub/uqsub (neon.3same opc5 5; U selects signed /
// unsigned — the zig cc word 0x2ea02c20 = uqsub v0.2s,
// v1.2s, v0.2s). Cases: normal subtract, unsigned floor at 0,
// signed positive and negative saturation, every element size
// (.16b/.8h/.2s/.4s/.2d — .d included, unlike the mul family), the
// Q=0 upper-64 zeroing rule (each Q=0 destination is preloaded via
// a full 16-byte load whose upper half carries a distinctive
// pattern; the dump must show it zeroed), the w=64 path where the
// true difference exceeds 64 bits, and rd == rm aliasing. Freest--
// standing; dumps raw values only (no addresses), so the output is
// independent of the load base and argv/env. Expected output
// captured from qemu-aarch64 and committed in tests/expected/.
.text
.globl _start
_start:
    adr x20, vals
    adr x21, out

    // 1. uqsub .2s: normal lanes
    ldr q0, [x20, #0]
    ldr q1, [x20, #16]
    uqsub v0.2s, v0.2s, v1.2s
    str q0, [x21], #16
    // 2. uqsub .2s: unsigned floor at 0
    ldr q0, [x20, #32]
    ldr q1, [x20, #48]
    uqsub v0.2s, v0.2s, v1.2s
    str q0, [x21], #16
    // 3. sqsub .2s: normal (mixed signs)
    ldr q0, [x20, #64]
    ldr q1, [x20, #80]
    sqsub v0.2s, v0.2s, v1.2s
    str q0, [x21], #16
    // 4. sqsub .2s: positive saturation
    ldr q0, [x20, #96]
    ldr q1, [x20, #112]
    sqsub v0.2s, v0.2s, v1.2s
    str q0, [x21], #16
    // 5. sqsub .2s: negative saturation
    ldr q0, [x20, #128]
    ldr q1, [x20, #144]
    sqsub v0.2s, v0.2s, v1.2s
    str q0, [x21], #16
    // 6. uqsub .2d: w=64, floor and full-width subtract
    ldr q0, [x20, #160]
    ldr q1, [x20, #176]
    uqsub v0.2d, v0.2d, v1.2d
    str q0, [x21], #16
    // 7. sqsub .2d: positive saturation at w=64
    ldr q0, [x20, #192]
    ldr q1, [x20, #208]
    sqsub v0.2d, v0.2d, v1.2d
    str q0, [x21], #16
    // 8. sqsub .2d: negative saturation at w=64
    ldr q0, [x20, #224]
    ldr q1, [x20, #240]
    sqsub v0.2d, v0.2d, v1.2d
    str q0, [x21], #16
    // 9. sqsub .2d: normal at w=64
    ldr q0, [x20, #256]
    ldr q1, [x20, #272]
    sqsub v0.2d, v0.2d, v1.2d
    str q0, [x21], #16
    // 10. uqsub .8h: floor and normal
    ldr q0, [x20, #288]
    ldr q1, [x20, #304]
    uqsub v0.8h, v0.8h, v1.8h
    str q0, [x21], #16
    // 11. sqsub .16b: both saturation directions + normal
    ldr q0, [x20, #320]
    ldr q1, [x20, #336]
    sqsub v0.16b, v0.16b, v1.16b
    str q0, [x21], #16
    // 12. uqsub .4s (Q=1): four lanes
    ldr q0, [x20, #352]
    ldr q1, [x20, #368]
    uqsub v0.4s, v0.4s, v1.4s
    str q0, [x21], #16
    // 13. aliasing: rd == rm (result lands in v1)
    ldr q0, [x20, #0]
    ldr q1, [x20, #16]
    uqsub v1.2s, v0.2s, v1.2s
    str q1, [x21], #16

    mov x0, #1
    adr x1, out
    mov x2, #208
    mov x8, #64
    svc #0
    mov x0, #0
    mov x8, #93
    svc #0
.data
.balign 16
vals:
    // 1: A lo=[5, 0xFFFFFFFF] hi=pattern; B lo=[3, 1]
    .word 5, 0xFFFFFFFF, 0xAAAAAAAA, 0xBBBBBBBB
    .word 3, 1, 0xCCCCCCCC, 0xDDDDDDDD
    // 2: A lo=[1, 0]; B lo=[2, 0xFFFFFFFF]
    .word 1, 0, 0xAAAAAAAA, 0xBBBBBBBB
    .word 2, 0xFFFFFFFF, 0xCCCCCCCC, 0xDDDDDDDD
    // 3: A lo=[5, -5]; B lo=[3, 3]
    .word 5, 0xFFFFFFFB, 0xAAAAAAAA, 0xBBBBBBBB
    .word 3, 3, 0xCCCCCCCC, 0xDDDDDDDD
    // 4: A lo=[MAX, MAX]; B lo=[-1, -100]
    .word 0x7FFFFFFF, 0x7FFFFFFF, 0xAAAAAAAA, 0xBBBBBBBB
    .word 0xFFFFFFFF, 0xFFFFFF9C, 0xCCCCCCCC, 0xDDDDDDDD
    // 5: A lo=[MIN, MIN]; B lo=[1, 1]
    .word 0x80000000, 0x80000000, 0xAAAAAAAA, 0xBBBBBBBB
    .word 1, 1, 0xCCCCCCCC, 0xDDDDDDDD
    // 6: A=[2^64-1, 5]; B=[1, 10]
    .xword 0xFFFFFFFFFFFFFFFF, 5
    .xword 1, 10
    // 7: A=[MAX64, MAX64]; B=[-1, -1]
    .xword 0x7FFFFFFFFFFFFFFF, 0x7FFFFFFFFFFFFFFF
    .xword 0xFFFFFFFFFFFFFFFF, 0xFFFFFFFFFFFFFFFF
    // 8: A=[MIN64, MIN64]; B=[1, 1]
    .xword 0x8000000000000000, 0x8000000000000000
    .xword 1, 1
    // 9: A=[10, -10]; B=[3, -3]
    .xword 10, 0xFFFFFFFFFFFFFFF6
    .xword 3, 0xFFFFFFFFFFFFFFFD
    // 10: A h=[1, 2, 0xFFFF, 100]; B h=[2, 1, 1, 200]
    .short 1, 2, 0xFFFF, 100, 0xAAAA, 0xBBBB, 0xCCCC, 0xDDDD
    .short 2, 1, 1, 200, 0xAAAA, 0xBBBB, 0xCCCC, 0xDDDD
    // 11: A b=[0x80, 0x7F, 5, 0xFB]; B b=[1, 0xFF, 10, 3]
    .byte 0x80, 0x7F, 5, 0xFB, 0xAA, 0xBB, 0xCC, 0xDD, 0xAA, 0xBB, 0xCC, 0xDD, 0xAA, 0xBB, 0xCC, 0xDD
    .byte 1, 0xFF, 10, 3, 0xAA, 0xBB, 0xCC, 0xDD, 0xAA, 0xBB, 0xCC, 0xDD, 0xAA, 0xBB, 0xCC, 0xDD
    // 12: A=[5, 0xFFFFFFFF, 1, 7]; B=[3, 1, 2, 7]
    .word 5, 0xFFFFFFFF, 1, 7
    .word 3, 1, 2, 7
out: .skip 208
