// tests/guests/tmpconf.s — confinement assertions for the writable
// guest /tmp area (--tmp DIR). OURS-ONLY guest: qemu-user has no
// confinement to compare against, so tests/tmpfs.sh asserts the exit
// code directly instead of diffing against a qemu capture. Each bit
// of the exit code records one correct refusal:
//   bit0: openat("/etc/passwd", O_WRONLY|O_CREAT|O_TRUNC) == -30 EROFS
//         (the root area stays read-only)
//   bit1: openat("/../../etc/passwd", O_RDONLY) == -13 EACCES
//         (`..` above the guest root is refused)
//   bit2: openat("/tmp/../../x", O_RDONLY) == -13 EACCES
//         (the same inside the /tmp area)
//   bit3: openat("/tmp/lnk", O_RDONLY) == -2 ENOENT, where lnk is a
//         host symlink to /etc/passwd created by tmpfs.sh — a link
//         inside the area never reaches outside it (the target is
//         re-walked under the area root, where etc/passwd is absent)
// Exit code = number of correct refusals (want 4).
.text
.globl _start
_start:
    mov x19, #0
    mov x20, #1
    mov x21, #2
    mov x22, #4
    mov x23, #8
    // bit0: root-area write refused with EROFS
    adr x1, p_etc
    mov x0, #-100
    mov x2, #0x242
    mov x3, #0x180
    mov x8, #56
    svc #0
    cmp x0, #-30
    csel x1, x20, xzr, eq
    orr x19, x19, x1
    // bit1: .. above the guest root refused with EACCES
    adr x1, p_escape
    mov x0, #-100
    mov x2, #0
    mov x8, #56
    svc #0
    cmp x0, #-13
    csel x1, x21, xzr, eq
    orr x19, x19, x1
    // bit2: .. above the /tmp area root refused with EACCES
    adr x1, p_tescape
    mov x0, #-100
    mov x2, #0
    mov x8, #56
    svc #0
    cmp x0, #-13
    csel x1, x22, xzr, eq
    orr x19, x19, x1
    // bit3: symlink inside the area cannot escape (ENOENT)
    adr x1, p_lnk
    mov x0, #-100
    mov x2, #0
    mov x8, #56
    svc #0
    cmp x0, #-2
    csel x1, x23, xzr, eq
    orr x19, x19, x1
    // exit(popcount-ish: bits 0..3 set → 15; tmpfs.sh wants 15)
    mov x0, x19
    mov x8, #93
    svc #0
.data
.align 4
p_etc:
    .asciz "/etc/passwd"
p_escape:
    .asciz "/../../etc/passwd"
p_tescape:
    .asciz "/tmp/../../x"
p_lnk:
    .asciz "/tmp/lnk"
