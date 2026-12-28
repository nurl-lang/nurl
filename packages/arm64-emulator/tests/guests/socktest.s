// tests/guests/socktest.s — the socket proxy: a static
// freestanding TCP round-trip guest. Blocking socket to 127.0.0.1:8377
// (a host echo server started by tests/socket.sh), send "PING", recv the
// echo, print it to stdout, read EOF, close; then connect to the CLOSED
// port 8379 and require -ECONNREFUSED (-111). Exit 0 only if every step
// matches; distinct exit codes 11..18 name the failing step. Run under
// qemu-aarch64 with the same servers for the byte-exact reference.
.section .text
.globl _start
_start:
    // fd = socket(AF_INET=2, SOCK_STREAM=1, 0)
    movz x0, #2
    movz x1, #1
    movz x2, #0
    movz x8, #198
    svc  #0
    cmp  x0, #0
    b.lt fail11
    mov  x19, x0              // x19 = fd

    // connect(fd, &sa, 16) — 127.0.0.1:8377
    mov  x0, x19
    adr  x1, sa
    movz x2, #16
    movz x8, #203
    svc  #0
    cmp  x0, #0
    b.lt fail12

    // sendto(fd, msg, 4, 0, NULL, 0) — libc send() lowers to this
    mov  x0, x19
    adr  x1, msg
    movz x2, #4
    movz x3, #0
    movz x4, #0
    movz x5, #0
    movz x8, #206
    svc  #0
    cmp  x0, #4
    b.ne fail13

    // recvfrom(fd, buf, 64, 0, NULL, NULL)
    mov  x0, x19
    adr  x1, buf
    movz x2, #64
    movz x3, #0
    movz x4, #0
    movz x5, #0
    movz x8, #207
    svc  #0
    cmp  x0, #4
    b.ne fail14

    // the echo must be exactly "PING"
    adr  x1, buf
    ldr  w2, [x1]
    adr  x3, msg
    ldr  w4, [x3]
    cmp  w2, w4
    b.ne fail15

    // write(1, buf, 4) — stdout carries the echoed bytes
    movz x0, #1
    adr  x1, buf
    movz x2, #4
    movz x8, #64
    svc  #0

    // second recv: the server closed after the echo → EOF, must return 0
    mov  x0, x19
    adr  x1, buf
    movz x2, #64
    movz x3, #0
    movz x4, #0
    movz x5, #0
    movz x8, #207
    svc  #0
    cmp  x0, #0
    b.ne fail18

    // close(fd)
    mov  x0, x19
    movz x8, #57
    svc  #0
    cmp  x0, #0
    b.ne fail16

    // phase 2: connect to the CLOSED port 8379 → -ECONNREFUSED (-111)
    movz x0, #2
    movz x1, #1
    movz x2, #0
    movz x8, #198
    svc  #0
    cmp  x0, #0
    b.lt fail11
    mov  x19, x0
    mov  x0, x19
    adr  x1, sa2
    movz x2, #16
    movz x8, #203
    svc  #0
    cmn  x0, #111             // x0 == -111 ?
    b.ne fail17
    mov  x0, x19
    movz x8, #57
    svc  #0

    movz x0, #0
    movz x8, #93
    svc  #0

fail11: movz x0, #11
    b    die
fail12: movz x0, #12
    b    die
fail13: movz x0, #13
    b    die
fail14: movz x0, #14
    b    die
fail15: movz x0, #15
    b    die
fail16: movz x0, #16
    b    die
fail17: movz x0, #17
    b    die
fail18: movz x0, #18
    b    die
die:
    movz x8, #93
    svc  #0

.section .data
// sockaddr_in: family u16 LE, port u16 BE, addr u32 BE.
// 8377 = 0x20B9 → BE bytes 20 B9 → LE short 0xB920; 127.0.0.1 → 0x0100007F
sa:  .short 2
     .short 0xB920
     .word  0x0100007F
     .word  0
// 8379 = 0x20BB → LE short 0xBB20
sa2: .short 2
     .short 0xBB20
     .word  0x0100007F
     .word  0
msg: .ascii "PING"
buf: .zero  64
