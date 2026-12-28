// tests/guests/sgaff.s — directed guest for sched_getaffinity (123). The mask
// is the host's, so what is written does not name it: three 64-bit words that
// are 1 when the answer is a whole number of 64-bit words, when it is not
// more than there was room for, and when the mask names a processor.
.text
.globl _start
_start:
    sub sp, sp, #64
    stp xzr, xzr, [sp]
    stp xzr, xzr, [sp, #16]
    mov x0, #0
    mov x1, #32
    mov x2, sp
    mov x8, #123
    svc #0
    ands x9, x0, #7
    ccmp x0, #0, #4, eq
    cset x10, gt
    cmp x0, #32
    cset x11, ls
    ldp x12, x13, [sp]
    ldp x14, x15, [sp, #16]
    orr x12, x12, x13
    orr x12, x12, x14
    orr x12, x12, x15
    cmp x12, #0
    cset x12, ne
    stp x10, x11, [sp]
    str x12, [sp, #16]
    mov x0, #1
    mov x1, sp
    mov x2, #24
    mov x8, #64
    svc #0
    mov x0, #0
    mov x8, #93
    svc #0
