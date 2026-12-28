// tests/guests/midr2.s — directed guest for the system registers zig
// cc reads at startup (probed on both sides):
// CTR_EL0 = 0x80038003, DCZID_EL0 = 0x7, MIDR_EL1 = 0x000f0510 —
// all byte-exact vs qemu-user 8.2. MIDR_EL1 traps at EL0 on real
// hardware; the fidelity target is the qemu-user reference profile
// (same justification class as AT_HWCAP=0).
.text
.global _start
_start:
    mrs x0, CTR_EL0
    sub sp, sp, #16
    str x0, [sp]
    mov x0, #1
    mov x1, sp
    mov x2, #8
    mov x8, #64
    svc #0
    mrs x0, DCZID_EL0
    str x0, [sp]
    mov x0, #1
    mov x1, sp
    mov x2, #8
    mov x8, #64
    svc #0
    mrs x0, MIDR_EL1
    str x0, [sp]
    mov x0, #1
    mov x1, sp
    mov x2, #8
    mov x8, #64
    svc #0
    mov x0, #0
    mov x8, #93
    svc #0
