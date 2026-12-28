// tests/guests/memory.s — str/ldr/ldp/stp/ldrb/ldrh/ldrsb/ldrsw and
// pre/post-index round-trips; exits with a checksum.
// Hand-computed expectation (buf is 32 zeroed bytes in .data):
//   stp x0,x1 -> [buf]=65,[buf+8]=66; ldp -> x2=65,x3=66; x4=131
//   strb/ldrb 131 -> x4=262
//   strh/ldrh 0x1234=4660 -> x4=4922
//   strb/ldrsb 0x80=-128 -> x4=4794
//   str w/ldrsw 0xFFFFFF9C=-100 -> x4=4694
//   ldr post #8 -> 65 (x10=buf+8)   -> x4=4759
//   ldr pre #-8! -> 65 (x10=buf)     -> x4=4824
//   ldr #8 -> 66                     -> x4=4890
//   exit(4890) -> 4890 & 0xff = 26
// Expect: exit code 26, no stdout.

    .global _start
    .text
_start:
    adr x10, buf
    movz x0, #65
    movz x1, #66
    stp x0, x1, [x10]
    ldp x2, x3, [x10]
    add x4, x2, x3          // 131
    strb w4, [x10, #16]
    ldrb w5, [x10, #16]
    add x4, x4, x5          // 262
    movz x6, #0x1234
    strh w6, [x10, #18]
    ldrh w7, [x10, #18]
    add x4, x4, x7          // 4922
    movz x8, #0x80
    strb w8, [x10, #20]
    ldrsb x9, [x10, #20]
    add x4, x4, x9          // 4794
    movz w11, #0xFF9C
    movk w11, #0xFFFF, lsl #16
    str w11, [x10, #24]
    ldrsw x12, [x10, #24]
    add x4, x4, x12         // 4694
    ldr x13, [x10], #8      // post-index
    add x4, x4, x13         // 4759
    ldr x14, [x10, #-8]!    // pre-index
    add x4, x4, x14         // 4824
    ldr x15, [x10, #8]
    add x4, x4, x15         // 4890
    add x0, x4, xzr
    movz x8, #93
    svc #0

    .data
    .align 4
buf:
    .zero 32
