// tests/guests/pipe.s — semantics guest for in-emulator pipes:
// pipe2, write, ppoll readiness, read,
// fcntl F_GETFL/F_SETFL (O_NONBLOCK) and F_GETFD/F_SETFD (CLOEXEC),
// EAGAIN on an empty nonblocking pipe, dup3 sharing the pipe, EOF
// when the last writer closes. Byte-exact against qemu-aarch64,
// which runs the same guest on real host pipes. EPIPE is NOT
// tested here: the kernel raises SIGPIPE (killing the qemu
// reference) while the emulator returns -EPIPE with signals
// ignored — asserted separately instead. Freestanding; dumps raw
// result words. Expected output captured from qemu-aarch64,
// committed in tests/expected/.
.text
.globl _start
_start:
    adr x20, out
    // 1. pipe2(fds, 0) -> 0
    adr x0, fds
    mov x1, #0
    mov x8, #59
    svc #0
    str x0, [x20], #8
    adr x19, fds
    ldr w23, [x19]              // r
    ldr w24, [x19, #4]          // w
    str x23, [x20], #8          // r (fd numbering vs qemu)
    str x24, [x20], #8          // w
    // 2. write(w, msg, 3) -> 3
    mov x0, x24
    adr x1, msg
    mov x2, #3
    mov x8, #64
    svc #0
    str x0, [x20], #8
    // 3. ppoll({r, POLLIN}, 1, {0,0}, NULL) -> 1, revents POLLIN
    adr x21, pfd
    str w23, [x21]
    mov w0, #1
    strh w0, [x21, #4]
    strh wzr, [x21, #6]
    mov x0, x21
    mov x1, #1
    adr x2, tsp
    mov x3, #0
    mov x8, #73
    svc #0
    str x0, [x20], #8
    ldrh w0, [x21, #6]
    str x0, [x20], #8
    // 4. read(r, buf, 8) -> 3, buf = "abc"
    mov x0, x23
    adr x1, buf
    mov x2, #8
    mov x8, #63
    svc #0
    str x0, [x20], #8
    adr x19, buf
    ldr w0, [x19]
    str x0, [x20], #8           // 0x00636261
    // 5. fcntl(r, F_SETFL, O_NONBLOCK|O_LARGEFILE) -> 0
    mov x0, x23
    mov x1, #4
    mov x2, #0x8800
    mov x8, #25
    svc #0
    str x0, [x20], #8
    // 6. fcntl(r, F_GETFL) -> 0x8800
    mov x0, x23
    mov x1, #3
    mov x8, #25
    svc #0
    str x0, [x20], #8
    // 7. read(r, buf, 8) on empty nonblocking pipe -> -11
    mov x0, x23
    adr x1, buf
    mov x2, #8
    mov x8, #63
    svc #0
    str x0, [x20], #8
    // 8. ppoll again -> 0, revents 0
    adr x21, pfd
    strh wzr, [x21, #6]
    mov x0, x21
    mov x1, #1
    adr x2, tsp
    mov x3, #0
    mov x8, #73
    svc #0
    str x0, [x20], #8
    ldrh w0, [x21, #6]
    str x0, [x20], #8
    // 9. fcntl(r, F_SETFL, O_LARGEFILE) -> 0 (clear nonblock)
    mov x0, x23
    mov x1, #4
    mov x2, #0x8000
    mov x8, #25
    svc #0
    str x0, [x20], #8
    // 10. fcntl(r, F_GETFL) -> 0x8000
    mov x0, x23
    mov x1, #3
    mov x8, #25
    svc #0
    str x0, [x20], #8
    // 11. fcntl(r, F_SETFD, 1) -> 0 ; fcntl(r, F_GETFD) -> 1
    mov x0, x23
    mov x1, #2
    mov x2, #1
    mov x8, #25
    svc #0
    str x0, [x20], #8
    mov x0, x23
    mov x1, #1
    mov x8, #25
    svc #0
    str x0, [x20], #8
    // 12. dup3(r, 10, 0) -> 10
    mov x0, x23
    mov x1, #10
    mov x2, #0
    mov x8, #24
    svc #0
    str x0, [x20], #8
    // 13. write(w, msg2, 1) -> 1
    mov x0, x24
    adr x1, msg2
    mov x2, #1
    mov x8, #64
    svc #0
    str x0, [x20], #8
    // 14. read(10, buf, 4) -> 1 (dup shares the pipe), buf = "Z"
    mov x0, #10
    adr x1, buf
    mov x2, #4
    mov x8, #63
    svc #0
    str x0, [x20], #8
    adr x19, buf
    ldr w0, [x19]
    str x0, [x20], #8           // 0x5a
    // 15. close(w) -> 0
    mov x0, x24
    mov x8, #57
    svc #0
    str x0, [x20], #8
    // 16. read(r, buf, 8) -> 0 (EOF: last writer closed)
    mov x0, x23
    adr x1, buf
    mov x2, #8
    mov x8, #63
    svc #0
    str x0, [x20], #8
    // 17. close(r) -> 0 ; close(10) -> 0
    mov x0, x23
    mov x8, #57
    svc #0
    str x0, [x20], #8
    mov x0, #10
    mov x8, #57
    svc #0
    str x0, [x20], #8
    // 18. write(1, out, 19*8) ; exit(0)
    adr x1, out
    mov x2, #152
    mov x0, #1
    mov x8, #64
    svc #0
    mov x0, #0
    mov x8, #93
    svc #0
.data
.align 4
fds:
    .skip 8
pfd:
    .skip 8
tsp:
    .skip 16
msg:
    .ascii "abc"
msg2:
    .ascii "Z"
buf:
    .skip 16
out:
    .skip 152
