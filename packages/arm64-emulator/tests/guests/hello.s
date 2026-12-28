// tests/guests/hello.s — write(1, msg, 16) then exit(0)
// Expect: stdout "hello, aarch64!\n", exit code 0.

    .global _start
    .text
_start:
    movz x0, #1          // fd = stdout
    adr x1, msg          // buf
    movz x2, #16         // count
    movz x8, #64         // write
    svc #0
    movz x0, #0
    movz x8, #93         // exit
    svc #0
msg:
    .ascii "hello, aarch64!\n"
