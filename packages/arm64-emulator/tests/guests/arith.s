// tests/guests/arith.s — add/sub/mul/udiv/sdiv/branches/csel.
// Hand-computed expectation:
//   x3 = 7*6 = 42; x5 = 42/5 = 8; x6 = 8+100-8 = 100
//   x9 = ~5 = -6; x10 = -6/6 = -1; x6 = 100 + (-1) = 99
//   subs xzr, x6, #99 -> Z=1; b.eq skips movz x0,#1
//   csel x0, x6, x1, eq -> x0 = 99
//   loop x7: 3->2->1->0 (cbnz); x0 = 99 + 0 = 99
// Expect: exit code 99, no stdout.

    .global _start
    .text
_start:
    movz x1, #7
    movz x2, #6
    madd x3, x1, x2, xzr   // x3 = 42 (mul alias)
    movz x4, #5
    udiv x5, x3, x4        // x5 = 8
    add x6, x5, #100       // x6 = 108
    sub x6, x6, #8         // x6 = 100
    movn x9, #5            // x9 = -6
    sdiv x10, x9, x2       // x10 = -1
    add x6, x6, x10        // x6 = 99 (shifted register, lsl #0)
    subs xzr, x6, #99      // Z = 1
    b.eq 1f
    movz x0, #1            // skipped
1:
    csel x0, x6, x1, eq    // x0 = 99
    movz x7, #3
2:
    sub x7, x7, #1
    cbnz x7, 2b
    add x0, x0, x7         // x0 = 99
    movz x8, #93
    svc #0
