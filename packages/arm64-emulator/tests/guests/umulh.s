// tests/guests/umulh.s — semantics guest for umulh/smulh (the
// multiply-high pair in ex_mull). Lock for a real bug found via
// glibc's __gen_tempname (mkstemp): umulh64 shifted signed i values
// with NURL's ARITHMETIC >>, so any intermediate with bit 63 set
// sign-extended and corrupted the high word (off by 2^20 for the
// magic-division pair below) — mkstemp then computed a wild
// letters[index] and faulted, probabilistically, on half of all
// random inputs. Cases cover: the proven bug pair (mid bit 63),
// ll bit 63, the lh+hl carry (c1), max*max, zeros, and smulh with
// negative operands in both positions. Freestanding; dumps the raw
// 16-byte (umulh, smulh) result pairs. Expected output captured
// from qemu-aarch64, committed in tests/expected/.
.text
.globl _start
_start:
    adr x19, data
    adr x20, out
    mov x22, #0
1:
    ldr x0, [x19]
    ldr x1, [x19, #8]
    add x19, x19, #16
    umulh x2, x0, x1
    str x2, [x20]
    smulh x3, x0, x1
    str x3, [x20, #8]
    add x20, x20, #16
    add x22, x22, #1
    cmp x22, #16
    b.ne 1b
    // write(1, out, 256)
    adr x1, out
    mov x2, #256
    mov x0, #1
    mov x8, #64
    svc #0
    // exit(0)
    mov x0, #0
    mov x8, #93
    svc #0
.data
.align 4
data:
    .quad 0x9fe1020ff57dd24, 0x8421084210842109  // the proven bug pair
    .quad 0xffffffffffffffff, 0xffffffffffffffff  // max*max (c1 carry)
    .quad 0x8000000000000000, 0x8000000000000000
    .quad 0xffffffff, 0xffffffff                  // ll bit 63
    .quad 0xffffffff, 0x80000001                  // ll bit 63
    .quad 0x100000000, 0xffffffff
    .quad 0xdeadbeefcafebabe, 0x1234567890abcdef // mid bit 63
    .quad 0x0000000000000001, 0xffffffffffffffff
    .quad 0x0000000000000000, 0xffffffffffffffff  // zero a
    .quad 0xffffffffffffffff, 0x0000000000000000  // zero b
    .quad 0xffffffffffffffff, 0x0000000000000001  // smulh(-1, 1)
    .quad 0x0000000000000001, 0xffffffffffffffff  // smulh(1, -1)
    .quad 0xfffffffffffffffe, 0x0000000000000003  // smulh(-2, 3)
    .quad 0x8000000000000000, 0xffffffffffffffff  // smulh(MIN, -1)
    .quad 0xffffffffffffffff, 0xffffffffffffffff  // smulh(-1, -1)
    .quad 0x7fffffffffffffff, 0x7fffffffffffffff
out:
    .skip 256
