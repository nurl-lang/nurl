// tests/guests/moviorr.s — semantics guest for the ASIMD modified-
// immediate ORR/BIC forms (among them
// 0x0f001420 = orr v0.2s, #0x1). An earlier revision of ex_movi
// wrongly treated op=0 with cmode<0>=1 as an invalid "ORN" encoding
// and stopped the machine; it is ORR (dest lane |= imm-lane). The
// guest also re-covers BIC and the MOVI write form, and proves the
// Q=0 upper-64-zeroing rule for read-modify-write forms (every
// source reload carries a distinctive full 16-byte pattern and the
// whole register is dumped). Freestanding; expected output captured
// from qemu-aarch64 and committed in tests/expected/.
.text
.globl _start
_start:
    adr x20, dest0
    adr x21, out
    ldr q0, [x20]
    orr v0.2s, #0x1                 // Q=0: low 64 OR'd, high 64 zeroed
    str q0, [x21], #16
    ldr q0, [x20]
    orr v0.4s, #0x1                 // Q=1: all four lanes OR'd
    str q0, [x21], #16
    ldr q0, [x20]
    bic v0.2s, #0x1                 // Q=0 BIC (regression)
    str q0, [x21], #16
    ldr q0, [x20]
    bic v0.4s, #0x1                 // Q=1 BIC (regression)
    str q0, [x21], #16
    ldr q0, [x20]
    orr v0.2s, #0xff, lsl #8        // 32-bit lanes, shift 8
    str q0, [x21], #16
    ldr q0, [x20]
    orr v0.4s, #0xff, lsl #16       // 32-bit lanes, shift 16
    str q0, [x21], #16
    ldr q0, [x20]
    orr v0.4h, #0xff                // 16-bit lanes, shift 0
    str q0, [x21], #16
    ldr q0, [x20]
    orr v0.8h, #0xff, lsl #8        // 16-bit lanes, shift 8
    str q0, [x21], #16
    ldr q0, [x20]
    bic v0.4h, #0xff                // 16-bit BIC (regression)
    str q0, [x21], #16
    ldr q0, [x20]
    orr v0.2s, #0xff, lsl #24       // 32-bit lanes, shift 24
    str q0, [x21], #16
    ldr q0, [x20]
    movi v0.2s, #0xff, lsl #8       // MOVI write form (regression)
    str q0, [x21], #16
    // write(1, out, 176)
    mov x0, #1
    adr x1, out
    mov x2, #176
    mov x8, #64
    svc #0
    mov x0, #0
    mov x8, #93
    svc #0
.data
.balign 16
dest0:
    .xword 0xFFEEDDCCBBAA9988, 0x7766554433221100
out: .skip 176
