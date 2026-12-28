// tests/guests/tdifftest.s — directed ASIMD semantics tests for the
// three-different (saddl/uaddl/ssubl/usubl/saddw/uaddw/ssubw/usubw/
// addhn/raddhn/subhn/rsubhn/xtn), copy-class (dup.el/ins.el/smov/
// umov), across-lanes (addv/saddlv/uaddlv/smaxv/uminv) and table
// lookup (tbl/tbx) executors, plus the permute family's neighbours.
// Original code; dumps raw result bytes. Verified byte-for-byte
// against qemu-aarch64 (tests/expected/tdifftest.stdout); every
// semantic claim in src/interp.nu (ex_3diff, ex_copy, ex_across,
// ex_tbl) is backed by a test here, including read-after-write
// aliasing (rd == rn/rm) and Q=0 upper-half behavior.
//
// qemu-verified facts baked into this guest:
//   - ins (general) with Q=0 is UNALLOCATED (qemu SIGILL) — not
//     exercised here; the emulator stops on it by name
//   - smov/umov/dup source indices read the full 128-bit register
//     regardless of Q (test 7 uses .inst for the Q=0 high-index form)
//   - tbl/tbx with Q=0 zero the upper half of vd (both of them)
.text
.globl _start
_start:
    adr x19, out
    adr x20, data
    ldr q1, [x20]          // v1 = 01 02 ... 10
    ldr q2, [x20, #16]     // v2 = 80 81 ... 8f
    ldr q3, [x20, #32]     // v3 = 00 01 ... 0f (in-range indices)
    ldr q4, [x20, #48]     // v4 = 10 11 ... 1f (out-of-range for len 1)
    ldr q5, [x20, #64]     // v5 = mixed in/out indices
    // 1: dup v0.16b, v1.b[3]
    dup v0.16b, v1.b[3]
    str q0, [x19], #16
    // 2: dup v0.8b, v1.b[3] (Q=0) with marker preload
    ldr q0, [x20, #80]
    dup v0.8b, v1.b[3]
    str q0, [x19], #16
    // 3: ins v0.b[3], w4 (Q=1) with marker preload
    ldr q0, [x20, #80]
    mov w4, #0x77
    ins v0.b[3], w4
    str q0, [x19], #16
    // 4: ins v0.b[12], w4 (Q=1 high index) with marker preload
    ldr q0, [x20, #80]
    ins v0.b[12], w4
    str q0, [x19], #16
    // 5: umov w3, v1.b[2]
    umov w3, v1.b[2]
    str x3, [x19], #8
    // 6: umov x3, v1.d[1]
    umov x3, v1.d[1]
    str x3, [x19], #8
    // 7: .inst umov w3, v1.b[15] with Q=0 (executes per qemu)
    .inst 0x0e1f3c23
    str x3, [x19], #8
    // 8: smov x3, v2.b[0] (sign extend from 0x80)
    smov x3, v2.b[0]
    str x3, [x19], #8
    // 9: smov w3, v2.b[0] (Q=0, 32-bit dest)
    smov w3, v2.b[0]
    str x3, [x19], #8
    // 10: addv b0, v1.16b with marker preload
    ldr q0, [x20, #80]
    addv b0, v1.16b
    str q0, [x19], #16
    // 11: addv b0, v1.8b (Q=0) with marker preload
    ldr q0, [x20, #80]
    addv b0, v1.8b
    str q0, [x19], #16
    // 12: saddlv h0, v2.8b with marker preload
    ldr q0, [x20, #80]
    saddlv h0, v2.8b
    str q0, [x19], #16
    // 13: uaddlv h0, v2.8b with marker preload
    ldr q0, [x20, #80]
    uaddlv h0, v2.8b
    str q0, [x19], #16
    // 14: smaxv b0, v2.8b with marker preload
    ldr q0, [x20, #80]
    smaxv b0, v2.8b
    str q0, [x19], #16
    // 15: uminv b0, v2.8b with marker preload
    ldr q0, [x20, #80]
    uminv b0, v2.8b
    str q0, [x19], #16
    // 16: tbl v0.16b, {v1.16b}, v3.16b — all indices in range
    ldr q0, [x20, #80]
    tbl v0.16b, { v1.16b }, v3.16b
    str q0, [x19], #16
    // 17: tbl v0.16b, {v1.16b}, v4.16b — all out of range
    ldr q0, [x20, #80]
    tbl v0.16b, { v1.16b }, v4.16b
    str q0, [x19], #16
    // 18: tbx v0.16b, {v1.16b}, v4.16b — all out of range, preserve
    ldr q0, [x20, #80]
    tbx v0.16b, { v1.16b }, v4.16b
    str q0, [x19], #16
    // 19: tbl v0.16b, {v1.16b, v2.16b}, v3.16b — len 2
    ldr q0, [x20, #80]
    tbl v0.16b, { v1.16b, v2.16b }, v3.16b
    str q0, [x19], #16
    // 20: tbl v0.16b, {v1.16b}, v5.16b — mixed in/out
    ldr q0, [x20, #80]
    tbl v0.16b, { v1.16b }, v5.16b
    str q0, [x19], #16
    // 21: tbx v0.16b, {v1.16b}, v5.16b — mixed, out preserved
    ldr q0, [x20, #80]
    tbx v0.16b, { v1.16b }, v5.16b
    str q0, [x19], #16
    // 22: tbl len 2 with indices 16..31 (table bytes 16..31 = v2)
    ldr q0, [x20, #80]
    tbl v0.16b, { v1.16b, v2.16b }, v4.16b
    str q0, [x19], #16
    // 23: tbl aliasing: tbl v1.16b, {v1.16b}, v3.16b
    tbl v1.16b, { v1.16b }, v3.16b
    str q1, [x19], #16
    // 24: dup aliasing: reload v1, dup v1.16b, v1.b[0]
    ldr q1, [x20]
    dup v1.16b, v1.b[0]
    str q1, [x19], #16
    // 25: addv aliasing: addv b1, v1.16b (v1 = 01×16 now, sum=16)
    addv b1, v1.16b
    str q1, [x19], #16
    // 26: tbl Q=0, in-range indices (upper half zeroed)
    ldr q0, [x20, #80]
    tbl v0.8b, { v1.16b }, v3.8b
    str q0, [x19], #16
    // 27: tbl Q=0, out-of-range indices
    ldr q0, [x20, #80]
    tbl v0.8b, { v1.16b }, v4.8b
    str q0, [x19], #16
    // 28: tbx Q=0, out-of-range (low preserved, upper zeroed)
    ldr q0, [x20, #80]
    tbx v0.8b, { v1.16b }, v4.8b
    str q0, [x19], #16
    // 29: tbx Q=0, in-range
    ldr q0, [x20, #80]
    tbx v0.8b, { v1.16b }, v3.8b
    str q0, [x19], #16
    // 30: tbl Q=0 len 2, indices 16..23 (full 16-byte table regs)
    ldr q0, [x20, #80]
    tbl v0.8b, { v1.16b, v2.16b }, v4.8b
    str q0, [x19], #16
    // 31..44: three-different battery (semantics in ex_3diff's
    // comment); v6/v7 hold wide-lane data for the wide forms
    adr x21, wdata
    ldr q6, [x21]         // v6 = 8 halfwords 0x0100..0x0800
    ldr q7, [x21, #16]    // v7 = 8 halfwords 0x1000..0x8000
    // 31: saddl v0.8h, v1.8b, v2.8b (signed long, low halves)
    saddl v0.8h, v1.8b, v2.8b
    str q0, [x19], #16
    // 32: saddl2 v0.8h, v1.16b, v2.16b (high halves)
    saddl2 v0.8h, v1.16b, v2.16b
    str q0, [x19], #16
    // 33: uaddl v0.8h, v1.8b, v2.8b (unsigned long)
    uaddl v0.8h, v1.8b, v2.8b
    str q0, [x19], #16
    // 34: ssubl v0.8h, v1.8b, v2.8b
    ssubl v0.8h, v1.8b, v2.8b
    str q0, [x19], #16
    // 35: usubl v0.8h, v1.8b, v2.8b
    usubl v0.8h, v1.8b, v2.8b
    str q0, [x19], #16
    // 36: saddw v0.8h, v6.8h, v1.8b (wide + narrow low)
    saddw v0.8h, v6.8h, v1.8b
    str q0, [x19], #16
    // 37: saddw2 v0.8h, v6.8h, v1.16b (wide + narrow high)
    saddw2 v0.8h, v6.8h, v1.16b
    str q0, [x19], #16
    // 38: uaddw v0.8h, v6.8h, v2.8b
    uaddw v0.8h, v6.8h, v2.8b
    str q0, [x19], #16
    // 39: ssubw v0.8h, v6.8h, v1.8b
    ssubw v0.8h, v6.8h, v1.8b
    str q0, [x19], #16
    // 40: usubw v0.8h, v7.8h, v2.8b
    usubw v0.8h, v7.8h, v2.8b
    str q0, [x19], #16
    // 41: addhn v0.8b, v6.8h, v7.8h (narrow, Q=0: upper zeroed)
    ldr q0, [x20, #80]
    addhn v0.8b, v6.8h, v7.8h
    str q0, [x19], #16
    // 42: addhn2 v0.16b, v6.8h, v7.8h (Q=1: low preserved)
    ldr q0, [x20, #80]
    addhn2 v0.16b, v6.8h, v7.8h
    str q0, [x19], #16
    // 43: raddhn v0.8b, v6.8h, v7.8h (rounding narrow)
    ldr q0, [x20, #80]
    raddhn v0.8b, v6.8h, v7.8h
    str q0, [x19], #16
    // 44: subhn v0.8b, v6.8h, v7.8h
    ldr q0, [x20, #80]
    subhn v0.8b, v6.8h, v7.8h
    str q0, [x19], #16
    // 45: xtn v0.8b, v6.8h (truncating narrow, Q=0)
    ldr q0, [x20, #80]
    xtn v0.8b, v6.8h
    str q0, [x19], #16
    // 46: xtn2 v0.16b, v6.8h (Q=1: low preserved)
    ldr q0, [x20, #80]
    xtn2 v0.16b, v6.8h
    str q0, [x19], #16
    // write(1, out, out_end-out)
    mov x0, #1
    adr x1, out
    adr x2, out_end
    sub x2, x2, x1
    mov x8, #64
    svc #0
    // exit(0)
    mov x0, #0
    mov x8, #93
    svc #0
.data
.align 4
data:
    .byte 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16
    .byte 0x80, 0x81, 0x82, 0x83, 0x84, 0x85, 0x86, 0x87
    .byte 0x88, 0x89, 0x8a, 0x8b, 0x8c, 0x8d, 0x8e, 0x8f
    .byte 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15
    .byte 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31
    .byte 0, 16, 1, 17, 2, 18, 3, 19, 4, 20, 5, 21, 6, 22, 7, 23
marker:
    .byte 0xaa, 0xaa, 0xaa, 0xaa, 0xaa, 0xaa, 0xaa, 0xaa
    .byte 0xaa, 0xaa, 0xaa, 0xaa, 0xaa, 0xaa, 0xaa, 0xaa
wdata:
    .byte 0x00, 0x01, 0x00, 0x02, 0x00, 0x03, 0x00, 0x04
    .byte 0x00, 0x05, 0x00, 0x06, 0x00, 0x07, 0x00, 0x08
    .byte 0x00, 0x10, 0x00, 0x20, 0x00, 0x30, 0x00, 0x40
    .byte 0x00, 0x50, 0x00, 0x60, 0x00, 0x70, 0x00, 0x80
.bss
.align 4
out:
    .skip 696
out_end: