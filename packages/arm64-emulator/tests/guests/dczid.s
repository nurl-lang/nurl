// tests/guests/dczid.s — prints DCZID_EL0 as 16 hex digits,
// verified against qemu-aarch64 (both report 0000000000000007).
// Original code.
.text
.globl _start
_start:
    mrs x0, DCZID_EL0
    // write x0 as 16 hex chars to stdout via a buffer
    adr x1, buf
    mov x2, #16
    mov x3, #0
1:  // nibble loop: produce hex ASCII of x0
    lsr x4, x0, #60
    add x4, x4, #48
    cmp x4, #57
    b.ls 2f
    add x4, x4, #39
2:  strb w4, [x1, x3]
    lsl x0, x0, #4
    add x3, x3, #1
    cmp x3, #16
    b.lo 1b
    mov x0, #1
    adr x1, buf
    mov x2, #16
    mov x8, #64
    svc #0
    mov x0, #0
    mov x8, #93
    svc #0
.data
buf: .skip 16
