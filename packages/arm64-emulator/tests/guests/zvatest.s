// tests/guests/zvatest.s — dc zva block-size test, verified
// byte-for-byte against qemu-aarch64: fills a 1024-byte buffer with
// 0xAA, issues dc zva at buf+128 and buf+576, dumps the buffer.
// With DCZID_EL0 DZPS=7 (512-byte blocks, matching qemu) both
// addresses zero their 512-byte aligned blocks. Original code.
.text
.globl _start
_start:
    // fill 1024 bytes with 0xAA
    adr x19, buf
    mov x20, #0
1:  mov w0, #0xAA
    strb w0, [x19, x20]
    add x20, x20, #1
    cmp x20, #1024
    b.lo 1b
    // dc zva at buf+128 (64-byte aligned)
    add x0, x19, #128
    dc zva, x0
    // also dc zva at buf+512+64 (another aligned address)
    add x0, x19, #576
    dc zva, x0
    // dump all 1024 bytes
    mov x0, #1
    mov x1, x19
    mov x2, #1024
    mov x8, #64
    svc #0
    mov x0, #0
    mov x8, #93
    svc #0
.data
buf: .skip 1024
