// Replica of glibc 2.44 strcspn's NEON scan iteration (libc 0xa06c0-0xa0714)
// with the exact inputs from the curl URL-parse run:
//   reject = "/?#"  -> table word0 = 0x8000800800000001, words 1..3 = 0
//   block  = "ttp://reg.nurl-l" (aligned), start offset 6 ("reg.nurl-lang.org...")
// Dumps every intermediate vector; diff vs qemu-aarch64.
.text
.globl _start
_start:
    adr x19, table
    adr x20, block
    adr x21, out
    add x0, x20, #6          // start pointer (unaligned, like libc's str)
    ld1 {v4.2d, v5.2d}, [x19]
    str q4, [x21], #16       // dump table low half
    str q5, [x21], #16       // dump table high half
    movi v7.16b, #7
    mov x8, #-1
    ubfiz x5, x0, #2, #4     // (x0 & 0xf) * 4
    bic x6, x0, #15          // aligned block pointer
    lsl x5, x8, x5
    mvn x5, x5               // mask: low (offset*4) bits set
    ldr q0, [x6], #16
    str q0, [x21], #16       // dump block
    ushr v1.16b, v0.16b, #3
    str q1, [x21], #16       // dump v1 = byte>>3 (table index)
    bic v2.16b, v7.16b, v0.16b
    str q2, [x21], #16       // dump v2 = 7-(byte&7) (shift amounts)
    tbl v3.16b, {v4.16b, v5.16b}, v1.16b
    str q3, [x21], #16       // dump tbl output (table bytes)
    sshl v3.16b, v3.16b, v2.16b
    str q3, [x21], #16       // dump sshl output
    cmlt v3.16b, v3.16b, #0
    str q3, [x21], #16       // dump cmlt output (0xff/0x00 per lane)
    shrn v3.8b, v3.8h, #4
    str q3, [x21], #16       // dump shrn output
    fmov x2, d3
    str x2, [x21], #8        // dump status word
    str x5, [x21], #8        // dump mask
    bic x5, x2, x5
    str x5, [x21], #8        // dump masked status
    mov x0, #1
    adr x1, out
    mov x2, #(16*8+24)
    mov x8, #64
    svc #0
    mov x0, #0
    mov x8, #93
    svc #0
.data
.balign 16
table: .xword 0x8000800800000001, 0, 0, 0
block: .ascii "ttp://reg.nurl-l"
.balign 16
out:   .skip 160
