// tests/guests/repltest.s — ASIMD replicate loads (ld1r/ld2r/ld3r/
// ld4r), no-offset / post-index immediate / post-index register.
// Freestanding; dumps raw result bytes. Expected output captured
// from qemu-aarch64 (tests/expected/repltest.stdout).
//
// Covers: every element size (b/h/s/d) x Q (0/1) x register count
// (1..4), replication into all lanes, Q=0 upper-half zeroing, and
// the post-index writeback (immediate amount = nregs*esize, register
// amount = full Xm including negative values).
.text
.globl _start
_start:
    adr x19, out
    adr x20, pool
    // ── A: no-offset, every size x Q x nregs ────────────────────
    mov x10, x20
    ld1r { v0.16b }, [x10]
    str q0, [x19], #16
    ld1r { v1.8b }, [x10]
    str q1, [x19], #16
    ld1r { v2.8h }, [x10]
    str q2, [x19], #16
    ld1r { v3.4h }, [x10]
    str q3, [x19], #16
    ld1r { v4.4s }, [x10]
    str q4, [x19], #16
    ld1r { v5.2s }, [x10]
    str q5, [x19], #16
    ld1r { v6.2d }, [x10]
    str q6, [x19], #16
    ld1r { v7.1d }, [x10]
    str q7, [x19], #16
    ld2r { v8.16b, v9.16b }, [x10]
    str q8, [x19], #16
    str q9, [x19], #16
    ld2r { v10.4s, v11.4s }, [x10]
    str q10, [x19], #16
    str q11, [x19], #16
    ld3r { v12.8h, v13.8h, v14.8h }, [x10]
    str q12, [x19], #16
    str q13, [x19], #16
    str q14, [x19], #16
    ld4r { v15.2d, v16.2d, v17.2d, v18.2d }, [x10]
    str q15, [x19], #16
    str q16, [x19], #16
    str q17, [x19], #16
    str q18, [x19], #16
    // ── B: Q=0 upper-half zeroing (marker preload) ──────────────
    adr x11, marker
    ldr q0, [x11]
    ld1r { v0.8b }, [x10]
    str q0, [x19], #16
    ldr q1, [x11]
    ld1r { v1.1d }, [x10]
    str q1, [x19], #16
    // ── C: post-index immediate (amount = nregs*esize) ──────────
    mov x10, x20
    ld1r { v0.16b }, [x10], #1
    str q0, [x19], #16
    str x10, [x19], #8        // x10 = pool+1
    ld2r { v1.4s, v2.4s }, [x10], #8
    str q1, [x19], #16
    str q2, [x19], #16
    str x10, [x19], #8        // x10 = pool+9
    ld4r { v3.2d, v4.2d, v5.2d, v6.2d }, [x10], #32
    str q3, [x19], #16
    str x10, [x19], #8        // x10 = pool+41
    // ── D: post-index register (amount = full Xm) ───────────────
    mov x10, x20
    movz x12, #16
    ld1r { v0.2d }, [x10], x12
    str q0, [x19], #16
    str x10, [x19], #8        // x10 = pool+16
    mov x12, #-8
    ld1r { v1.4s }, [x10], x12
    str q1, [x19], #16
    str x10, [x19], #8        // x10 = pool+8
    movz x12, #3
    ld3r { v2.8h, v3.8h, v4.8h }, [x10], x12
    str q2, [x19], #16
    str x10, [x19], #8        // x10 = pool+11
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
pool:
    .byte 0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08
    .byte 0x11, 0x12, 0x13, 0x14, 0x15, 0x16, 0x17, 0x18
    .byte 0x21, 0x22, 0x23, 0x24, 0x25, 0x26, 0x27, 0x28
    .byte 0x31, 0x32, 0x33, 0x34, 0x35, 0x36, 0x37, 0x38
    .byte 0x41, 0x42, 0x43, 0x44, 0x45, 0x46, 0x47, 0x48
    .byte 0x51, 0x52, 0x53, 0x54, 0x55, 0x56, 0x57, 0x58
    .byte 0x61, 0x62, 0x63, 0x64, 0x65, 0x66, 0x67, 0x68
    .byte 0x71, 0x72, 0x73, 0x74, 0x75, 0x76, 0x77, 0x78
.bss
.align 4
out: .skip 512
out_end: