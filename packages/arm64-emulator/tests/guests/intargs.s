// tests/guests/intargs.s — int arguments whose upper half is not the sign:
// `mov w0, #-100` leaves zeros above AT_FDCWD, and Linux reads the low half
// only. With it the 32-bit adds of an extended register, the flags too.
// Exit code: one bit for each answer that is right (want 255).

    .global _start
    .text
_start:
    mov x19, #0
    // names that are not there: ENOENT, and not EBADF
    mov w0, #-100
    adr x1, name
    mov w2, #0
    mov x8, #48             // faccessat
    svc #0
    mov x20, #1
    bl enoent
    mov w0, #-100
    adr x1, name
    adr x2, buf
    mov w3, #0
    mov x8, #79             // newfstatat
    svc #0
    mov x20, #2
    bl enoent
    mov w0, #-100
    adr x1, name
    mov w2, #0
    mov x8, #56             // openat
    svc #0
    mov x20, #4
    bl enoent
    // garbage above a descriptor: writing nothing to 1 is 0
    movz x0, #1
    movk x0, #0x1234, lsl #32
    adr x1, name
    mov x2, #0
    mov x8, #64             // write
    svc #0
    cmp x0, #0
    cset x9, eq
    orr x19, x19, x9, lsl #3
    // a wait for another value than the word's is EAGAIN; for the word's own,
    // its sign above it, the time runs out: ETIMEDOUT
    adr x0, word
    mov w1, #128
    mov x2, #-1
    adr x3, moment
    mov x8, #98             // futex
    svc #0
    cmn x0, #110
    cset x9, eq
    orr x19, x19, x9, lsl #4
    // 0xffffffff + the byte 1 of 0x301: 0, carry, no overflow
    mov w10, #-1
    mov w11, #0x301
    adds w12, w10, w11, uxtb
    ccmp x12, #0, #0, cs
    cset x9, eq
    orr x19, x19, x9, lsl #5
    // 4 + the byte -1 shifted by 2: 0
    mov w10, #4
    mov w11, #0xff
    cmn w10, w11, sxtb #2
    cset x9, eq
    orr x19, x19, x9, lsl #6
    // a length is unsigned: 0xfffffff8 is a long one. Linux answers with the
    // size of its mask; qemu-aarch64 crashes here, so 255 is not from it
    mov x0, #0
    mov w1, #-8
    adr x2, buf
    mov x8, #123            // sched_getaffinity
    svc #0
    cmp x0, #0
    cset x9, gt
    orr x19, x19, x9, lsl #7
    mov x0, x19
    mov x8, #93
    svc #0

enoent:
    cmn x0, #2
    csel x9, x20, xzr, eq
    orr x19, x19, x9
    ret

name:
    .asciz "no-such-name-here"
    .balign 8
moment:
    .quad 0, 1000000
word:
    .word -1

    .data
    .balign 8
buf:
    .skip 1024
