// tests/guests/sgaff.s — directed guest for sched_getaffinity (123):
// writes the 32-byte mask buffer and the raw 64-bit return value.
// Reference (qemu-user passes through to the host kernel): mask =
// the host affinity (contiguous 0..11 here), raw return = 8 =
// cpumask_size() in bytes. Byte-exact vs qemu on this host.
.text
.globl _start
_start:
    sub sp, sp, #64
    mov x0, #0
    mov x1, #32
    mov x2, sp
    mov x8, #123
    svc #0
    mov x19, x0
    // write(1, sp, 32) — the mask
    mov x0, #1
    mov x1, sp
    mov x2, #32
    mov x8, #64
    svc #0
    // write(1, &x19storage, 8) — the full return value
    sub sp, sp, #16
    str x19, [sp]
    mov x0, #1
    mov x1, sp
    mov x2, #8
    mov x8, #64
    svc #0
    mov x0, #0
    mov x8, #93
    svc #0
