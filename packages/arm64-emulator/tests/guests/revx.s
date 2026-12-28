// tests/guests/revx.s — semantics guest for the scalar (integer)
// reverse-bytes family in ex_src1, incl. the appended rev32.x row
// (op 432; libcrypto's 0xdac00863 =
// rev32 x3, x3). Covers rev16.w, the rev32 W-form under its legacy
// mnemonic "rev w", rev32.x, rev64.x, in-place rd==rn (the exact
// word), and the 1-source ZR rules (Rn=31 reads as zero,
// Rd=31 discards). Freestanding; dumps raw result bytes. Expected
// output captured from qemu-aarch64 and committed in
// tests/expected/.
.text
.globl _start
_start:
    adr x19, data
    adr x20, out
    ldr x1, [x19]          // 0x1122334455667788
    ldr x3, [x19, #8]     // 0x0123456789abcdef
    ldr x5, [x19, #16]    // 0xdeadbeefcafebabe

    // 1. rev16 w0, w1 (bytes swapped inside each halfword)
    rev16 w0, w1
    str x0, [x20], #8
    // 2. rev w0, w1 — the rev32 W-form, legacy mnemonic
    rev w0, w1
    str x0, [x20], #8
    // 3. rev32 x0, x1 (bytes swapped inside each 32-bit word)
    rev32 x0, x1
    str x0, [x20], #8
    // 4. rev64 x0, x1 (full 8-byte byteswap)
    rev64 x0, x1
    str x0, [x20], #8
    // 5. the word, in-place: rev32 x3, x3
    rev32 x3, x3
    str x3, [x20], #8
    // 6. Rn=31 reads as ZR: rev32 x0, xzr -> 0
    rev32 x0, xzr
    str x0, [x20], #8
    // 7. Rd=31 discards: rev xzr, x5 leaves x5 unchanged
    rev xzr, x5
    str x5, [x20], #8
    // write(1, out, 56)
    mov x0, #1
    adr x1, out
    mov x2, #56
    mov x8, #64
    svc #0
    mov x0, #0
    mov x8, #93
    svc #0
.data
.balign 8
data:
    .xword 0x1122334455667788
    .xword 0x0123456789abcdef
    .xword 0xdeadbeefcafebabe
out: .skip 56
