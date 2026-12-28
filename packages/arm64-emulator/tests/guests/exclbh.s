// tests/guests/exclbh.s — semantics guest for the byte/halfword
// load/store-exclusive + acquire/release family (ops 433..444,
// among them 0x08dffd08 = ldarb w8,[x8]).
// Covers all 12 forms: ldxrb/ldxrh/ldaxrb/ldaxrh/ldarb/ldarh loads
// (zero-extension into the W destination checked by storing the full
// X register), stlrb/stlrh stores (low byte/half written, neighbors
// untouched), stxrb/stxrh/stlxrb/stlxrh (store + status register
// forced to 0 from a preloaded nonzero). Freestanding; dumps raw
// result bytes. Expected output captured from qemu-aarch64 and
// committed in tests/expected/.
.text
.globl _start
_start:
    adr x19, data
    adr x20, slot
    adr x21, out
    mov x8, x19                    // the word form's base register

    // 1-3. byte loads (zero-extension checked via full X store)
    ldxrb w0, [x19]
    str x0, [x21], #8
    ldaxrb w0, [x19]
    str x0, [x21], #8
    ldarb w8, [x8]                  // the exact word form
    str x8, [x21], #8
    // 4-6. halfword loads
    ldxrh w0, [x19]
    str x0, [x21], #8
    ldaxrh w0, [x19]
    str x0, [x21], #8
    ldarh w0, [x19]
    str x0, [x21], #8
    // 7. stlrb: low byte written, neighbors untouched
    movz w5, #0xCCDD
    movk w5, #0xAABB, lsl #16       // w5 = 0xAABBCCDD
    ldr x7, [x19, #8]               // 0x1111111111111111
    str x7, [x20]
    stlrb w5, [x20]
    ldr x6, [x20]
    str x6, [x21], #8
    // 8. stlrh: low half written
    str x7, [x20]
    stlrh w5, [x20]
    ldr x6, [x20]
    str x6, [x21], #8
    // 9-12. stxr/stlxr byte+half: store + status forced to 0.
    // Each store-exclusive is preceded by the matching load-exclusive
    // to the SAME address — real hardware (and qemu) fails a stxr
    // whose exclusive reservation was not set (status 1, no store);
    // our model always succeeds (README.md, What does not),
    // so the guest exercises the success path real code takes.
    movz w9, #0xFFFF
    movk w9, #0xFFFF, lsl #16       // w9 = 0xFFFFFFFF (preloaded status)
    str x7, [x20]
    ldxrb w10, [x20]                // set the reservation
    stxrb w9, w5, [x20]
    str x9, [x21], #8               // status must be 0
    ldr x6, [x20]
    str x6, [x21], #8               // memory: low byte written
    movz w9, #0xFFFF
    movk w9, #0xFFFF, lsl #16
    str x7, [x20]
    ldxrb w10, [x20]
    stlxrb w9, w5, [x20]
    str x9, [x21], #8
    ldr x6, [x20]
    str x6, [x21], #8
    movz w9, #0xFFFF
    movk w9, #0xFFFF, lsl #16
    str x7, [x20]
    ldxrh w10, [x20]
    stxrh w9, w5, [x20]
    str x9, [x21], #8
    ldr x6, [x20]
    str x6, [x21], #8
    movz w9, #0xFFFF
    movk w9, #0xFFFF, lsl #16
    str x7, [x20]
    ldxrh w10, [x20]
    stlxrh w9, w5, [x20]
    str x9, [x21], #8
    ldr x6, [x20]
    str x6, [x21], #8
    // write(1, out, 128)
    mov x0, #1
    adr x1, out
    mov x2, #128
    mov x8, #64
    svc #0
    mov x0, #0
    mov x8, #93
    svc #0
.data
.balign 8
data:
    .byte 0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08
    .xword 0x1111111111111111
slot: .skip 8
out: .skip 128
