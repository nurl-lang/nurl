// tests/guests/scvtf2.s — semantics guest for the ASIMD scalar-lane
// integer->FP converts (scvtf/ucvtf s/d forms, ops 457..460,
// among them 0x5e21d800 = scvtf s0, s0).
// Proves the scalar-lane semantics: only the LOW lane of the source
// vector is converted (signed/unsigned, RNE) and the UPPER bits of
// the destination are ZEROED — every source vector carries deliberate
// garbage in its upper lanes and the full 16-byte result is dumped.
// Freestanding; expected output captured from qemu-aarch64 and
// committed in tests/expected/.
.text
.globl _start
_start:
    adr x22, src
    adr x21, out
    ldr q1, [x22], #16           // low=3, garbage upper
    scvtf s0, s1
    str q0, [x21]
    add x21, x21, #16
    ldr q1, [x22], #16           // low=-1
    scvtf s0, s1
    str q0, [x21]
    add x21, x21, #16
    ldr q1, [x22], #16           // low=2^31-1
    scvtf s0, s1
    str q0, [x21]
    add x21, x21, #16
    ldr q1, [x22], #16           // low=-2^31
    scvtf s0, s1
    str q0, [x21]
    add x21, x21, #16
    ldr q1, [x22], #16           // low=2^24+1 tie
    scvtf s0, s1
    str q0, [x21]
    add x21, x21, #16
    ldr q1, [x22], #16           // low64=-3, garbage upper
    scvtf d0, d1
    str q0, [x21]
    add x21, x21, #16
    ldr q1, [x22], #16           // low64=i64max
    scvtf d0, d1
    str q0, [x21]
    add x21, x21, #16
    ldr q1, [x22], #16           // low64=2^53+1 tie
    scvtf d0, d1
    str q0, [x21]
    add x21, x21, #16
    ldr q1, [x22], #16           // low=2^32-1 unsigned
    ucvtf s0, s1
    str q0, [x21]
    add x21, x21, #16
    ldr q1, [x22], #16           // low=2^31 unsigned
    ucvtf s0, s1
    str q0, [x21]
    add x21, x21, #16
    ldr q1, [x22], #16           // low64=2^64-1 unsigned
    ucvtf d0, d1
    str q0, [x21]
    add x21, x21, #16
    ldr q1, [x22], #16           // low64=2^64-2^10 tie
    ucvtf d0, d1
    str q0, [x21]
    add x21, x21, #16
    // write(1, out, 192)
    mov x0, #1
    adr x1, out
    mov x2, #192
    mov x8, #64
    svc #0
    mov x0, #0
    mov x8, #93
    svc #0
.data
.balign 16
src:
    .word 0x00000003, 0xaaaaaaaa, 0xbbbbbbbb, 0xcccccccc   // low=3, garbage upper
    .word 0xffffffff, 0xaaaaaaaa, 0xbbbbbbbb, 0xcccccccc   // low=-1
    .word 0x7fffffff, 0xaaaaaaaa, 0xbbbbbbbb, 0xcccccccc   // low=2^31-1
    .word 0x80000000, 0xaaaaaaaa, 0xbbbbbbbb, 0xcccccccc   // low=-2^31
    .word 0x01000001, 0xaaaaaaaa, 0xbbbbbbbb, 0xcccccccc   // low=2^24+1 tie
    .xword 0xfffffffffffffffd, 0xdeadbeefcafebabe // low64=-3, garbage upper
    .xword 0x7fffffffffffffff, 0xdeadbeefcafebabe // low64=i64max
    .xword 0x0020000000000001, 0xdeadbeefcafebabe // low64=2^53+1 tie
    .word 0xffffffff, 0xaaaaaaaa, 0xbbbbbbbb, 0xcccccccc   // low=2^32-1 unsigned
    .word 0x80000000, 0xaaaaaaaa, 0xbbbbbbbb, 0xcccccccc   // low=2^31 unsigned
    .xword 0xffffffffffffffff, 0xdeadbeefcafebabe // low64=2^64-1 unsigned
    .xword 0xfffffffffffffc00, 0xdeadbeefcafebabe // low64=2^64-2^10 tie
out: .skip 192
