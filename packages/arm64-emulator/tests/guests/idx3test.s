// tests/guests/idx3test.s — semantics guest for the appended scalar
// pre/post load rows (ops 398..403, ): ldrh.pre (the
// libcrypto's), ldrsb.x post/pre, ldrsh.pre (x form),
// ldrsh.w post/pre. Exercises positive and negative immediates, the
// writeback ordering (pre: writeback first, access at base+imm;
// post: access at base, then writeback), sign extension into x vs w
// destinations (w zeroes the upper half), and the Rn=31 (SP) base.
// Freestanding; dumps raw result bytes. Expected output captured
// from qemu-aarch64 and committed in tests/expected/.
.text
.globl _start
_start:
    adr x19, buf
    adr x20, out
    // buf: 16 bytes 0x80 0x7f 0xff 0x01 0x55 0xaa ... (sign-bit patterns)
    mov x0, #0x80
    strb w0, [x19]
    mov x0, #0x7f
    strb w0, [x19, #1]
    mov x0, #0xff
    strb w0, [x19, #2]
    mov x0, #0x01
    strb w0, [x19, #3]
    mov x0, #0x55
    strb w0, [x19, #4]
    mov x0, #0xaa
    strb w0, [x19, #5]
    mov x0, #0x00
    strb w0, [x19, #6]
    mov x0, #0xc3
    strb w0, [x19, #7]
    // halfwords at buf+8: 0x8001 (negative), 0x7fff (positive)
    mov x0, #0x8001
    strh w0, [x19, #8]
    mov x0, #0x7fff
    strh w0, [x19, #10]

    // 1. ldrh.pre positive imm: x21 = buf+8; ldrh w0, [x21, #2]!
    //    -> writeback x21 = buf+10, load halfword at buf+10 = 0x7fff
    add x21, x19, #8
    ldrh w0, [x21, #2]!
    sub x22, x21, x19
    str x22, [x20], #8        // dump writeback pointer (offset from buf)
    str w0, [x20], #4         // dump loaded value
    // 2. ldrh.pre negative imm: x21 = buf+10; ldrh w1, [x21, #-2]!
    //    -> writeback x21 = buf+8, load halfword at buf+8 = 0x8001
    add x21, x19, #10
    ldrh w1, [x21, #-2]!
    sub x22, x21, x19
    str x22, [x20], #8
    str w1, [x20], #4
    // 3. ldrsb.x post: x21 = buf; ldrsb x2, [x21], #1
    //    -> load byte at buf = 0x80 (sign-extends to 0xffffffffffffff80),
    //       then writeback x21 = buf+1
    mov x21, x19
    ldrsb x2, [x21], #1
    sub x22, x21, x19
    str x22, [x20], #8
    str x2, [x20], #8         // full 64-bit dump proves x-form extension
    // 4. ldrsb.x pre negative: x21 = buf+6; ldrsb x3, [x21, #-6]!
    //    -> writeback x21 = buf, load byte at buf = 0x80
    add x21, x19, #6
    ldrsb x3, [x21, #-6]!
    sub x22, x21, x19
    str x22, [x20], #8
    str x3, [x20], #8
    // 5. ldrsb.x pre positive on 0x7f (positive byte): x21 = buf;
    //    ldrsb x4, [x21, #1]! -> writeback buf+1, load 0x7f
    mov x21, x19
    ldrsb x4, [x21, #1]!
    sub x22, x21, x19
    str x22, [x20], #8
    str x4, [x20], #8
    // 6. ldrsh.pre x form on negative halfword: x21 = buf+8;
    //    ldrsh x5, [x21, #2]! -> writeback buf+10, load 0x7fff (positive)
    add x21, x19, #8
    ldrsh x5, [x21, #2]!
    sub x22, x21, x19
    str x22, [x20], #8
    str x5, [x20], #8
    // 7. ldrsh.pre x form negative imm onto 0x8001: x21 = buf+10;
    //    ldrsh x6, [x21, #-2]! -> writeback buf+8, load 0x8001 -> sext
    add x21, x19, #10
    ldrsh x6, [x21, #-2]!
    sub x22, x21, x19
    str x22, [x20], #8
    str x6, [x20], #8         // expect 0xffffffffffff8001
    // 8. ldrsh.w post: x21 = buf+8; ldrsh w7, [x21], #2
    //    -> load halfword at buf+8 = 0x8001 into W (sext to 32:
    //       0xffff8001, upper 32 zeroed), then writeback buf+10
    add x21, x19, #8
    ldrsh w7, [x21], #2
    sub x22, x21, x19
    str x22, [x20], #8
    str x7, [x20], #8         // full 64-bit dump proves upper-half zeroing
    // 9. ldrsh.w pre positive: x21 = buf+8; ldrsh w8, [x21, #2]!
    //    -> writeback buf+10, load 0x7fff into W
    add x21, x19, #8
    ldrsh w8, [x21, #2]!
    sub x22, x21, x19
    str x22, [x20], #8
    str x8, [x20], #8         // expect 0x000000000000ff... 0x7fff
    // 10. SP base: set sp to buf+16 area, ldrh.pre via sp
    //     (Rn=31 means SP in every load/store form)
    sub sp, x19, #16
    add sp, sp, #24          // sp = buf+8
    ldrh w9, [sp, #2]!       // writeback sp = buf+10, load 0x7fff
    str w9, [x20], #4
    mov x10, sp
    sub x10, x10, x19        // sp - buf = 10
    str x10, [x20], #8
    add sp, x19, #16         // restore sp above buf
    // write(1, out, len)
    mov x0, #1
    adr x1, out
    mov x2, #148
    mov x8, #64
    svc #0
    mov x0, #0
    mov x8, #93
    svc #0
.data
.balign 16
buf: .skip 32
out: .skip 128
