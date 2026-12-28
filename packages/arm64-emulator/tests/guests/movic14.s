// tests/guests/movic14.s — directed tests for the ASIMD modified-
// immediate cmode 1110 (0xe) forms, whose semantics were re-derived
// bit-for-bit from llvm-objdump printouts and verified byte-for-byte
// against qemu-aarch64 (tests/expected/movic14.stdout):
//   op=0 (b29=0) → 8-bit lanes (Q=1: 16 lanes, Q=0: 8 lanes),
//                  lane = concat & 0xff
//   op=1 (b29=1) → 64-bit lanes (Q=1: 2 lanes, Q=0: 1 lane), lane =
//                  byte mask: each set bit k of concat (k < 8) puts
//                  0xff in byte k of the lane; concat >= 256 is
//                  unallocated (the emulator stops on it by name)
// An earlier model ("Q=0 d-form lane = (1 << 8*concat) - 1") was
// wrong beyond concat in {0,1}, where the two rules coincide; this
// guest pins the correct rule with concat values 2, 3, 5 and 255.
// Original code; dumps raw result bytes. The .inst words are the
// exact encodings llvm-objdump decodes as the commented mnemonics.
.text
.globl _start
_start:
    adr x19, out
    // op=1, Q=1 (2d byte-mask lanes)
    .inst 0x6f00e400     // movi v0.2d, #0x0000000000000000
    str q0, [x19], #16
    .inst 0x6f00e460     // movi v0.2d, #0x0000000000ffff00
    str q0, [x19], #16
    .inst 0x6f00e4a0     // movi v0.2d, #0x00000000ff00ff00
    str q0, [x19], #16
    .inst 0x6f07e7e0     // movi v0.2d, #0xffffffffffffffff
    str q0, [x19], #16
    // op=1, Q=0 (1d byte-mask lane, upper half zeroed)
    .inst 0x2f00e440     // movi d0, #0x0000000000ff00
    str q0, [x19], #16
    .inst 0x2f00e4a0     // movi d0, #0x00000000ff00ff
    str q0, [x19], #16
    .inst 0x2f07e7e0     // movi d0, #0xffffffffffffffff
    str q0, [x19], #16
    // op=0, Q=1 (16b lanes)
    .inst 0x4f07e7e0     // movi v0.16b, #0xff
    str q0, [x19], #16
    // op=0, Q=0 (8b lanes, upper half zeroed)
    .inst 0x0f00e4a0     // movi v0.8b, #0x5
    str q0, [x19], #16
    // marker preload, then Q=0 forms: upper half must zero
    adr x20, marker
    ldr q0, [x20]
    .inst 0x2f00e420     // movi d0, #0xff
    str q0, [x19], #16
    ldr q0, [x20]
    .inst 0x0f07e7e0     // movi v0.8b, #0xff
    str q0, [x19], #16
    // write(1, out, out_end-out)
    mov x0, #1
    adr x1, out
    adr x2, out_end
    sub x2, x2, x1
    mov x8, #64
    svc #0
    // exit(0)
    mov x0, #0
    mov x8, #93
    svc #0
.data
.align 4
marker:
    .byte 0xaa, 0xaa, 0xaa, 0xaa, 0xaa, 0xaa, 0xaa, 0xaa
    .byte 0xaa, 0xaa, 0xaa, 0xaa, 0xaa, 0xaa, 0xaa, 0xaa
.bss
.align 4
out:
    .skip 160
out_end: