// tests/guests/pingpong.s — two guest threads running a
// deterministic futex ping-pong, plus eventfd2 counter semantics and the
// clone tid/TLS mechanics (CLONE_SETTLS → tpidr_el0, CLONE_PARENT_SETTID
// birth write, CLONE_CHILD_CLEARTID exit clear + futex wake).
//
// Protocol (race-free under preemption — the futex word IS the lock):
//   turn starts 0. Parent iteration: counter++; turn=1; WAKE(turn,1);
//   WAIT(turn, val=1) — sleeps while turn==1. Child iteration:
//   WAIT(turn, val=0) — sleeps while turn==0; counter++; turn=0;
//   WAKE(turn,1). The WAIT value check makes wakeups lossless, so the
//   increments strictly alternate P,C,P,C,... — final counter = 2*N = 10.
// N = 5. On success: write(1, "OK\n", 3) and exit_group(10).
// Distinct exit codes 11..18 name the failing step; the child records
// 21..23 in child_err (reported by the parent as exit 17) and still
// runs the full protocol so a failure can never deadlock the parent.
//
// The clone tid word uses the glibc pattern: the SAME address is passed
// as parent_tidptr and child_tidptr, so the PARENT_SETTID birth write
// publishes the tid and the CLEARTID exit clear (0 + futex wake) is the
// transition pthread_join-style waiting relies on.
//
// Byte-exact reference: qemu-aarch64 (real host threads, same
// deterministic protocol) — stdout "OK\n", exit code 10.

.section .text
.globl _start
_start:
    movz x19, #0                  // loop counter (reused later)
    movz x20, #0                  // child tid (set after clone)

    // parent_tid_val = gettid() — the child checks its tid differs
    movz x8, #178
    svc  #0
    adr  x10, parent_tid_val
    str  w0, [x10]

    // fd = eventfd2(0, EFD_CLOEXEC|EFD_NONBLOCK = 0x80800)
    movz x0, #0
    movz x1, #8, lsl #16          // 0x80000 = EFD_CLOEXEC
    movz x2, #0x800               // EFD_NONBLOCK
    add  x1, x1, x2
    movz x8, #19
    svc  #0
    cmp  x0, #0
    b.lt fail11
    mov  x19, x0                  // x19 = efd

    // write(efd, &efdval, 8) must return 8 (counter 0 → 5)
    mov  x0, x19
    adr  x1, efdval
    movz x2, #8
    movz x8, #64
    svc  #0
    cmp  x0, #8
    b.ne fail12

    // read(efd, &buf8, 8) must return 8 and deliver the value 5
    mov  x0, x19
    adr  x1, buf8
    movz x2, #8
    movz x8, #63
    svc  #0
    cmp  x0, #8
    b.ne fail13
    adr  x10, buf8
    ldr  x11, [x10]
    cmp  x11, #5
    b.ne fail13

    // read again at counter 0 with EFD_NONBLOCK → -EAGAIN (-11)
    mov  x0, x19
    adr  x1, buf8
    movz x2, #8
    movz x8, #63
    svc  #0
    mov  x11, #-11
    cmp  x0, x11
    b.ne fail14

    // clone(flags, child_stack_top, &tid_word, &tls_slot, &tid_word)
    // flags = CLONE_VM|CLONE_FS|CLONE_FILES|CLONE_SIGHAND|CLONE_THREAD|
    //         CLONE_SYSVSEM|CLONE_SETTLS|CLONE_PARENT_SETTID|
    //         CLONE_CHILD_CLEARTID = 0x3D0F00
    movz x0, #0xF00
    movz x1, #0x3D, lsl #16
    add  x0, x0, x1
    adr  x1, child_stack_top
    adr  x2, tid_word             // parent_tidptr
    adr  x3, tls_slot             // tls (CLONE_SETTLS)
    adr  x4, tid_word             // child_tidptr (same address — glibc)
    movz x8, #220
    svc  #0
    cmp  x0, #0
    b.eq child_path
    b.lt fail15
    // parent: x0 = child tid; the PARENT_SETTID birth write must be
    // visible at *tid_word already (shared window)
    mov  x20, x0
    adr  x10, tid_word
    ldr  w11, [x10]
    cmp  w11, w0
    b.ne fail15

    // ── parent ping-pong loop, N = 5 ──
    movz x19, #5
parent_loop:
    // counter++
    adr  x10, counter
    ldr  x11, [x10]
    add  x11, x11, #1
    str  x11, [x10]
    // turn = 1
    adr  x10, turn
    movz w11, #1
    str  w11, [x10]
    // futex(&turn, FUTEX_WAKE=1, 1, NULL)
    adr  x0, turn
    movz x1, #1
    movz x2, #1
    movz x3, #0
    movz x8, #98
    svc  #0
    // futex(&turn, FUTEX_WAIT=0, val=1, NULL) — sleep while turn==1
    adr  x0, turn
    movz x1, #0
    movz x2, #1
    movz x3, #0
    movz x8, #98
    svc  #0
    sub  x19, x19, #1
    cbnz x19, parent_loop

    // join: futex(&tid_word, FUTEX_WAIT, val=child_tid, NULL) — returns
    // 0 when the exit-time clear wakes us, or -EAGAIN if the child
    // already exited and cleared the word; both are success
    adr  x0, tid_word
    movz x1, #0
    mov  x2, x20
    movz x3, #0
    movz x8, #98
    svc  #0

    // counter must be exactly 2*N = 10
    adr  x10, counter
    ldr  x11, [x10]
    cmp  x11, #10
    b.ne fail16
    // the child recorded no failure
    adr  x10, child_err
    ldr  w11, [x10]
    cbnz w11, fail17
    // the CLEARTID exit clear must have zeroed the tid word
    adr  x10, tid_word
    ldr  w11, [x10]
    cbnz w11, fail18

    // write(1, "OK\n", 3)
    movz x0, #1
    adr  x1, msg_ok
    movz x2, #3
    movz x8, #64
    svc  #0
    // exit_group(10)
    movz x0, #10
    movz x8, #94
    svc  #0
1:  b    1b

// ── child path (clone returned 0) ────────────────────────────────
child_path:
    // check 1: CLONE_SETTLS — tpidr_el0 must be &tls_slot
    mrs  x5, tpidr_el0
    adr  x6, tls_slot
    cmp  x5, x6
    b.eq c1ok
    movz w11, #21
    adr  x10, child_err
    str  w11, [x10]
c1ok:
    // check 2: gettid() must equal the tid published at *tid_word
    movz x8, #178
    svc  #0
    mov  x7, x0                   // x7 = this thread's tid
    adr  x10, tid_word
    ldr  w11, [x10]
    cmp  w11, w7
    b.eq c2ok
    movz w11, #22
    adr  x10, child_err
    str  w11, [x10]
c2ok:
    // check 3: the child tid must differ from the parent's
    adr  x10, parent_tid_val
    ldr  w11, [x10]
    cmp  w11, w7
    b.ne c3ok
    movz w11, #23
    adr  x10, child_err
    str  w11, [x10]
c3ok:
    // ── child ping-pong loop, N = 5 (always runs: keeps the
    //    protocol alive so a recorded failure cannot deadlock) ──
    movz x19, #5
child_loop:
    // futex(&turn, FUTEX_WAIT=0, val=0, NULL) — sleep while turn==0
    adr  x0, turn
    movz x1, #0
    movz x2, #0
    movz x3, #0
    movz x8, #98
    svc  #0
    // counter++
    adr  x10, counter
    ldr  x11, [x10]
    add  x11, x11, #1
    str  x11, [x10]
    // turn = 0
    adr  x10, turn
    str  wzr, [x10]
    // futex(&turn, FUTEX_WAKE=1, 1, NULL)
    adr  x0, turn
    movz x1, #1
    movz x2, #1
    movz x3, #0
    movz x8, #98
    svc  #0
    sub  x19, x19, #1
    cbnz x19, child_loop

    // thread exit: exit(0) — the CLEARTID path zeroes *tid_word and
    // futex-wakes it (the parent's join)
    movz x0, #0
    movz x8, #93
    svc  #0
2:  b    2b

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
    movz x8, #94                  // exit_group: stop everything
    svc  #0
3:  b    3b

.section .data
.balign 8
counter:   .xword 0
turn:      .word  0
tid_word:  .word  0               // parent_tidptr == child_tidptr
child_err: .word  0
parent_tid_val: .word 0
tls_slot:  .xword 0
buf8:      .xword 0
efdval:    .xword 5
msg_ok:    .ascii "OK\n"
.balign 16
child_stack: .zero 4096
child_stack_top:

.section .bss
.balign 8
