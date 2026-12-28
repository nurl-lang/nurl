// tests/guests/exit42.s — movz x0,#42; movz x8,#93; svc #0
// Expect: exit code 42, no stdout.

    .global _start
    .text
_start:
    movz x0, #42
    movz x8, #93
    svc #0
