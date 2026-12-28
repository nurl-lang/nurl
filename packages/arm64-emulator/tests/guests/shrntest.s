// tests/guests/shrntest.s — shrn narrowing self-assign hazard test,
// verified byte-for-byte against qemu-aarch64: cmeq mask, shrn with
// rd==rn (must snapshot sources before the half-zeroing), fmov d0,
// and shrn to a distinct destination register. Original code.
.text
.globl _start
_start:
    adr x19, buf
    adr x20, out
    // buf: bytes 0-7 = 0x41, byte 8 = 0, bytes 9-15 = 0x42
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
    str q0, [x20], #16        // dump cmeq mask
    shrn v0.8b, v0.8h, #4
    str q0, [x20], #16        // dump shrn result (full 16 bytes)
    fmov x3, d0
    str x3, [x20], #8         // dump fmov result
    // also test shrn with distinct regs: shrn v2.8b, v0.8h, #4 (v0 = cmeq mask reloaded)
    ldr q1, [x19]
    cmeq v0.16b, v1.16b, #0
    shrn v2.8b, v0.8h, #4
    str q2, [x20], #16        // dump shrn to DISTINCT reg
    mov x0, #1
    adr x1, out
    mov x2, #56
    mov x8, #64
    svc #0
    mov x0, #0
    mov x8, #93
    svc #0
.data
    .balign 16
buf: .skip 16
out: .skip 64
