// tests/guests/vechazard.s — self-checking guest for the vector
// read-after-write hazard class: executors that write rd while reading
// rn/rm must snapshot their sources first, because rd may alias a
// source register and a write would corrupt lanes not yet read.
//
// The guest runs a strlen-style vector scan (ldp q pair with
// pre-index writeback, uminp pairwise mins including the self-assign
// form uminp v0,v0,v0, cmeq #0, fmov, shrn narrowing including the
// self-assign form, rbit/clz index extraction) over 32-byte blocks
// with a single zero byte at every position 0..31, plus a shrn2 (Q=1)
// self-assign case. Each computed index is compared against the known
// zero position; mismatches are counted. All-pass prints
// "VECHAZARD MATCH" and exits 0; any mismatch prints
// "VECHAZARD FAIL" and exits 1.
//
// The scan structure mirrors the classic word-at-a-time strlen
// technique; all code here is original to this test.

.text
.globl _start
_start:
    adr x19, blk              // 32-byte scan block (32-aligned)
    mov x21, #0               // fail counter
    mov x22, #0               // pos 0..31
1:  // build block: 32 nonzero bytes, zero at pos x22
    mov x23, #0
2:  cmp x23, #32
    b.hs 3f
    mov w0, #0x41
    add w0, w0, w22
    and w0, w0, #0x7f
    orr w0, w0, #0x20         // nonzero fill
    cmp x23, x22
    b.ne 4f
    mov w0, #0                // the zero byte
4:  strb w0, [x19, x23]
    add x23, x23, #1
    b 2b
3:  // scan the block with the vector loop; x0 = computed index
    mov x0, x19
    bl vscan
    cmp x0, x22
    b.eq 5f
    add x21, x21, #1
5:  add x22, x22, #1
    cmp x22, #32
    b.lo 1b
    // shrn2 (Q=1) self-assign hazard: narrow into the upper half with
    // rd==rn. Source: 4 words, word 3 all zero → cmeq .4s mask word 3
    // = 0xffffffff; shrn2 #8 → dest halfword 7 = 0xffff, low half 0.
    adr x19, blk
    mov w0, #0x41
    mov x1, #0
6:  strb w0, [x19, x1]
    add x1, x1, #1
    cmp x1, #12
    b.lo 6b
    strb wzr, [x19, #12]      // bytes 12..15 = 0 (word 3 all zero)
    strb wzr, [x19, #13]
    strb wzr, [x19, #14]
    strb wzr, [x19, #15]
    ldr q1, [x19]
    cmeq v0.4s, v1.4s, #0     // v0 word 3 = 0xffffffff
    shrn2 v0.8h, v0.4s, #8    // Q=1 self-assign narrow: rd==rn hazard
    stur q0, [x19, #0]        // dump v0 over blk
    ldr x4, [x19, #0]         // low word must be zero
    cbnz x4, 7f
    ldr x4, [x19, #8]         // high word must be 0xffff<<48
    mov x5, #0xffff
    lsl x5, x5, #48
    cmp x4, x5
    b.eq 8f
7:  add x21, x21, #1
8:  // report
    cmp x21, #0
    b.ne 9f
    adr x1, msgok
    mov x2, #16
    b 10f
9:  adr x1, msgfail
    mov x2, #15
10: mov x0, #1
    mov x8, #64
    svc #0
    cmp x21, #0
    b.ne 11f
    mov x0, #0
    b 12f
11: mov x0, #1
12: mov x8, #93
    svc #0

// vscan: x0 = 32-aligned block address containing exactly one zero
// byte in [0,32). Returns x0 = index of the zero byte (0..31).
// Clobbers x1-x5, v0-v2.
vscan:
    sub x1, x0, #32           // pre-index base
vloop:
    ldp q1, q2, [x1, #32]!    // x1 = block start; q1/q2 = the 32 bytes
    uminp v0.16b, v1.16b, v2.16b
    uminp v0.16b, v0.16b, v0.16b   // self-assign: rd==rn==rm hazard
    cmeq v0.8b, v0.8b, #0
    fmov x3, d0               // min-mask low 64 bits
    cbz x3, vloop             // no zero in this block → next
    cmeq v0.16b, v1.16b, #0   // v0 = q1 zero mask
    mov x5, #0                // base offset within the block
    cbnz w3, vidx             // min-mask low 32 → zero in q1 half
    cmeq v0.16b, v2.16b, #0   // else q2 mask
    mov x5, #16
vidx:
    shrn v0.8b, v0.8h, #4     // self-assign narrow: rd==rn hazard
    fmov x3, d0
    rbit x3, x3
    clz x2, x3
    add x0, x5, x2, lsr #2    // index = base + bitpos/4
    ret

.data
    .balign 32
blk: .skip 32
msgok:   .ascii "VECHAZARD MATCH\n"
msgfail: .ascii "VECHAZARD FAIL\n"
