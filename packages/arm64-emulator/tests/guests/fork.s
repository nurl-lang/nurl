// tests/guests/fork.s — fork/wait4/pipe guest.
// pipe2 + clone(SIGCHLD) fork; the child writes "C" to the pipe and
// exit_group(7); the parent wait4s (expects the child pid back and
// status 7<<8), reads the pipe (expects "C"), writes "P\n" to stdout
// and exit_group(42). Any failed check exits 1 with no output.
// Byte-exact vs qemu-aarch64 (real fork/pipe/wait4).
.section .text
.globl _start
_start:
    sub sp, sp, #32
    // pipe2(sp, 0)
    add x0, sp, #0
    movz x1, #0
    movz x8, #59
    svc #0
    ldr w19, [sp]           // rfd
    ldr w20, [sp, #4]       // wfd
    // clone(SIGCHLD, 0, 0, 0, 0) — fork
    movz x0, #17
    movz x1, #0
    movz x2, #0
    movz x3, #0
    movz x4, #0
    movz x8, #220
    svc #0
    cbnz x0, 1f
    // ── child ────────────────────────────────────────────────
    add x0, x20, #0         // fd = wfd
    adr x1, chmsg
    movz x2, #1
    movz x8, #64            // write
    svc #0
    movz x0, #7
    movz x8, #94            // exit_group
    svc #0
1:  // ── parent ───────────────────────────────────────────────
    add x21, x0, #0         // child pid
    str xzr, [sp, #16]      // zero the status slot
    // wait4(child, sp+16, 0, 0)
    add x0, x21, #0
    add x1, sp, #16
    movz x2, #0
    movz x3, #0
    movz x8, #260
    svc #0
    subs xzr, x0, x21       // returned the child pid?
    b.ne 9f
    ldr x22, [sp, #16]      // status must be 7<<8
    movz x23, #0x700
    subs xzr, x22, x23
    b.ne 9f
    // read(rfd, sp+24, 1) — the child wrote "C" before exiting
    add x0, x19, #0
    add x1, sp, #24
    movz x2, #1
    movz x8, #63
    svc #0
    movz x24, #1
    subs xzr, x0, x24
    b.ne 9f
    ldrb w25, [sp, #24]
    movz x26, #67           // 'C'
    subs xzr, x25, x26
    b.ne 9f
    // write(1, pmsg, 2)
    movz x0, #1
    adr x1, pmsg
    movz x2, #2
    movz x8, #64
    svc #0
    movz x0, #42
    movz x8, #94            // exit_group
    svc #0
9:  // ── any check failed ──────────────────────────────────────
    movz x0, #1
    movz x8, #94
    svc #0
chmsg:
    .byte 67
pmsg:
    .ascii "P\n"
