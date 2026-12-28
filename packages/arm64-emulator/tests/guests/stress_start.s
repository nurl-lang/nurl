// tests/guests/stress_start.s — the entry point for the stress guest.
// The stack the emulator builds is 16-byte aligned at entry, as the AArch64
// ABI requires; stress_main returns the checksum in x0, and exit (93)
// takes x0 & 0xff, so the exit code is the checksum mod 256.
// Expect: stdout "stress: ok\n", exit code = checksum & 0xff (see
// tests/expected/stress.code).

    .global _start
    .text
_start:
    bl stress_main
    movz x8, #93         // exit
    svc #0
