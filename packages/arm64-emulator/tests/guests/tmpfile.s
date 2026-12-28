// tests/guests/tmpfile.s — semantics guest for the writable guest /tmp
// area (--tmp DIR, process model). Covers: unlinkat on a missing
// file (ENOENT), openat O_RDWR|O_CREAT|O_TRUNC, write, lseek SEEK_SET,
// read back, openat O_CREAT|O_EXCL on an existing file (EEXIST),
// close, unlinkat on an existing file, and re-create after unlink.
// Only /tmp-area operations appear here so the run is byte-exact
// against qemu-aarch64 (which uses the unconfined host /tmp); the
// root-area confinement refusals (EROFS) are asserted separately in
// tests/tmpfs.sh because qemu has no confinement to compare against.
// Freestanding; dumps raw result bytes. Expected output captured
// from qemu-aarch64, committed in tests/expected/.
.text
.globl _start
_start:
    adr x20, out
    // 1. unlinkat(AT_FDCWD, path, 0) on a missing file -> -2 (ENOENT)
    adr x1, path
    mov x0, #-100
    mov x2, #0
    mov x8, #35
    svc #0
    str x0, [x20], #8
    // 2. fd = openat(AT_FDCWD, path, O_RDWR|O_CREAT|O_TRUNC, 0600)
    adr x1, path
    mov x0, #-100
    mov x2, #0x242
    mov x3, #0x180
    mov x8, #56
    svc #0
    mov x19, x0
    str x0, [x20], #8
    // 3. write(fd, msg, 9) -> 9
    adr x1, msg
    mov x2, #9
    mov x0, x19
    mov x8, #64
    svc #0
    str x0, [x20], #8
    // 4. lseek(fd, 0, SEEK_SET) -> 0
    mov x0, x19
    mov x1, #0
    mov x2, #0
    mov x8, #62
    svc #0
    str x0, [x20], #8
    // 5. read(fd, buf, 9) -> 9
    adr x1, buf
    mov x2, #9
    mov x0, x19
    mov x8, #63
    svc #0
    mov x21, x0
    str x0, [x20], #8
    // 6. openat(O_RDWR|O_CREAT|O_EXCL) on the existing file -> -17
    adr x1, path
    mov x0, #-100
    mov x2, #0xc2
    mov x3, #0x180
    mov x8, #56
    svc #0
    str x0, [x20], #8
    // 7. write(1, buf, x21) — the read-back bytes
    adr x1, buf
    mov x2, x21
    mov x0, #1
    mov x8, #64
    svc #0
    // 8. close(fd) -> 0
    mov x0, x19
    mov x8, #57
    svc #0
    str x0, [x20], #8
    // 9. unlinkat(AT_FDCWD, path, 0) -> 0
    adr x1, path
    mov x0, #-100
    mov x2, #0
    mov x8, #35
    svc #0
    str x0, [x20], #8
    // 10. re-create after unlink: openat(O_RDWR|O_CREAT|O_EXCL) -> fd>=0
    adr x1, path
    mov x0, #-100
    mov x2, #0xc2
    mov x3, #0x180
    mov x8, #56
    svc #0
    mov x19, x0
    str x0, [x20], #8
    // 11. close + unlink the re-created file
    mov x0, x19
    mov x8, #57
    svc #0
    adr x1, path
    mov x0, #-100
    mov x2, #0
    mov x8, #35
    svc #0
    str x0, [x20], #8
    // 12. write(1, out, 80) — the raw result words
    adr x1, out
    mov x2, #80
    mov x0, #1
    mov x8, #64
    svc #0
    // exit(0)
    mov x0, #0
    mov x8, #93
    svc #0
.data
.align 4
path:
    .asciz "/tmp/emu-t1"
msg:
    .ascii "hello tmp"
buf:
    .skip 16
out:
    .skip 80
