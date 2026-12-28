// tests/guests/littest.s — load/store literal, prefetch (no-op hint,
// must never fault) and the register-offset addressing matrix.
// Freestanding; dumps raw result bytes. Expected output captured
// from qemu-aarch64 (tests/expected/littest.stdout).
//
// Addressing errors cannot cancel: every register-offset store is
// read back with an immediate-offset load (and vice versa), so a
// wrong effective address changes the loaded byte.
.text
.globl _start
_start:
    adr x19, out
    adr x20, pool_fwd
    // ── A: literal loads, forward ──────────────────────────────
    ldr x0, pool_fwd          // 64-bit
    str x0, [x19], #8
    ldr w1, pool_fwd+8        // 32-bit, upper half zeroed
    str x1, [x19], #8
    ldr x1, pool_fwd+16       // 32-bit sign-extending (0x89abcdef)
    str x1, [x19], #8
    ldr q3, marker            // preload 0xaa everywhere
    ldr s3, pool_fwd+8        // 32-bit FP load: upper 96 bits zero?
    str q3, [x19], #16
    ldr q4, marker
    ldr d4, pool_fwd          // 64-bit FP load: upper 64 bits zero?
    str q4, [x19], #16
    ldr q5, pool_fwd+32       // 128-bit FP load
    str q5, [x19], #16
    // ── A2: literal loads, backward ────────────────────────────
    b after_bwd
pool_bwd:
    .quad 0x1122334455667788
    .word 0x89abcdef
after_bwd:
    ldr x6, pool_bwd
    str x6, [x19], #8
    ldrsw x7, pool_bwd+8
    str x7, [x19], #8
    // ── B: prfm must never fault, even on wild addresses ────────
    movz x9, #0xffff
    movk x9, #0xffff, lsl #16
    movk x9, #0xffff, lsl #32      // x9 = 0x0000ffffffff0000 (unmapped)
    prfm pldl1keep, [x9]
    prfm pldl1keep, [x9, #8]
    prfm pldl1keep, [x9, x9]
    prfm pldl1keep, [x9, x9, lsl #3]
    prfm pldl1keep, [x9, w9, uxtw]
    prfm pldl1keep, [x9, w9, uxtw #3]
    prfm pldl1keep, [x9, w9, sxtw]
    prfm pldl1keep, [x9, x9, sxtx]
    prfm pldl1keep, [x9, x9, sxtx #3]
    prfm plil2keep, [x9]
    prfm pstl3strm, [x9, #16]
    prfm pldl1keep, pool_fwd       // literal form
    // ── C: register-offset matrix ──────────────────────────────
    adr x10, buf
    // C1: byte. store reg-form, load uoff-form (and vice versa)
    movz w12, #0xab
    movz x11, #3
    strb w12, [x10, x11]           // reg lsl#0 -> buf+3
    ldrb w13, [x10, #3]           // uoff read-back
    str x13, [x19], #8
    strb w12, [x10, #5]           // uoff store -> buf+5
    movz w11, #5
    ldrb w13, [x10, w11, uxtw]    // reg uxtw load
    str x13, [x19], #8
    mov w11, #-2
    strb w12, [x10, w11, sxtw]    // reg sxtw store -> buf-2
    sub x14, x10, #2
    ldrb w13, [x14]               // uoff read-back
    str x13, [x19], #8
    mov x11, #-2
    movz w12, #0x5c              // not what lies there already
    strb w12, [x10, x11, sxtx]   // reg sxtx store -> buf-2
    ldrb w13, [x14]
    str x13, [x19], #8
    // C2: halfword, S=1 scales by 2
    movz w12, #0xbeef
    movz x11, #3
    strh w12, [x10, x11, lsl #1] // -> buf+6
    ldrh w13, [x10, #6]
    str x13, [x19], #8
    strh w12, [x10, #8]
    movz w11, #4
    ldrh w13, [x10, w11, uxtw #1] // uxtw scaled by 2 -> buf+8
    str x13, [x19], #8
    // C3: word, S=1 scales by 4
    movz w12, #0xcafe, lsl #16
    movk w12, #0xbabe
    movz x11, #3
    str w12, [x10, x11, lsl #2]  // -> buf+12
    ldr w13, [x10, #12]
    str x13, [x19], #8
    str w12, [x10, #16]
    movz w11, #4
    ldr w13, [x10, w11, uxtw #2] // -> buf+16
    str x13, [x19], #8
    mov w11, #-3
    str w12, [x10, w11, sxtw #2] // -> buf-12
    sub x14, x10, #12
    ldr w13, [x14]
    str x13, [x19], #8
    // C4: 64-bit, S=1 scales by 8
    adr x12, pool_fwd
    ldr x12, [x12]               // x12 = 0x0102030405060708
    movz x11, #3
    str x12, [x10, x11, lsl #3]  // -> buf+24
    ldr x13, [x10, #24]
    str x13, [x19], #8
    str x12, [x10, #32]
    movz w11, #4
    ldr x13, [x10, w11, uxtw #3] // -> buf+32
    str x13, [x19], #8
    movz x11, #5
    str x12, [x10, x11, sxtx #3] // -> buf+40
    ldr x13, [x10, #40]
    str x13, [x19], #8
    // C5: sign-extending register-offset loads
    movz w12, #0x80
    strb w12, [x10, #50]
    movz x11, #50
    ldrsb x13, [x10, x11]        // -> 0xffffffffffffff80
    str x13, [x19], #8
    ldrsb w13, [x10, x11]        // w form -> 0xffffff80
    str x13, [x19], #8
    movz w12, #0x8001
    strh w12, [x10, #52]
    movz x11, #26
    ldrsh x13, [x10, x11, lsl #1] // -> buf+52, sign-extended half
    str x13, [x19], #8
    movz w12, #0x8000, lsl #16
    movk w12, #0x0001
    str w12, [x10, #56]
    movz x11, #14
    ldrsw x13, [x10, x11, lsl #2] // -> buf+56, sign-extended word
    str x13, [x19], #8
    // C6: FP/SIMD register-offset
    ldr q0, pool_fwd+32
    movz x11, #4
    str q0, [x10, x11, lsl #4]   // -> buf+64
    ldr q1, [x10, #64]
    str q1, [x19], #16
    str q0, [x10, #80]
    movz w11, #5
    ldr q1, [x10, w11, uxtw #4]  // -> buf+80
    str q1, [x19], #16
    ldr d0, pool_fwd
    movz x11, #6
    str d0, [x10, x11, lsl #3]   // -> buf+48... wait 6*8=48
    ldr d1, [x10, #48]
    str q1, [x19], #16
    ldr s0, pool_fwd+8
    movz x11, #7
    str s0, [x10, x11, lsl #2]   // -> buf+28
    ldr s1, [x10, #28]
    str q1, [x19], #16
    // ── C7: smsubl (signed 32x32->64 multiply-subtract-long) ────
    mov w0, #-7
    mov w1, #6
    movz x2, #100
    smsubl x3, w0, w1, x2       // 100 - (-7*6) = 142
    str x3, [x19], #8
    movz w0, #0x4000, lsl #16   // 0x40000000
    mov w1, #4
    movz x2, #5
    smsubl x3, w0, w1, x2       // 5 - 0x100000000 = 0xffffffff00000005
    str x3, [x19], #8
    mov w0, #-1
    mov w1, #-1
    movz x2, #0
    smsubl x3, w0, w1, x2       // 0 - 1 = -1
    str x3, [x19], #8
    // ── C8: ins element from GP (64-bit lane) + across-lanes ────
    // (regression: these panicked with "shift amount out of range"
    // before the bitmask fix)
    movz x5, #0xcdef
    movk x5, #0x89ab, lsl #16
    movk x5, #0x1234, lsl #32
    movk x5, #0x5678, lsl #48   // x5 = 0x5678123489abcdef
    ldr q0, marker
    ins v0.d[1], x5
    str q0, [x19], #16
    ldr q1, pool_fwd+32
    saddlv d2, v1.4s            // widening sum, 64-bit result mask
    str q2, [x19], #16
    addv b3, v1.16b
    str q3, [x19], #16
    umaxv h4, v1.8h
    str q4, [x19], #16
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
marker:
    .byte 0xaa, 0xaa, 0xaa, 0xaa, 0xaa, 0xaa, 0xaa, 0xaa
    .byte 0xaa, 0xaa, 0xaa, 0xaa, 0xaa, 0xaa, 0xaa, 0xaa
pool_fwd:
    .quad 0x0102030405060708   // +0
    .word 0xa1b2c3d4           // +8
    .word 0x89abcdef           // +12
    .word 0xdeadbeef           // +16
    .word 0x0badf00d           // +20
    .quad 0x1122334455667788   // +24
    .quad 0x99aabbccddeeff00   // +32
    .quad 0x0123456789abcdef   // +40
.bss
.align 4
buf: .skip 256
out: .skip 608
out_end: