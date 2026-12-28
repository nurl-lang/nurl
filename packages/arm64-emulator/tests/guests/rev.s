// tests/guests/rev.s — semantics guest for the ASIMD rev64/rev32/rev16
// executor cases in ex_2misc (libssl's
// 0x0e200bff = rev64 v31.8b, v31.8b, in-place Q=0). Covers every
// allocated (op, size, Q) combination: rev64 .8b/.16b/.4h/.8h/.2s/.4s,
// rev32 .8b/.16b/.4h/.8h, rev16 .8b/.16b; Q=0 upper-half zeroing
// (dest preloaded with a nonzero pattern so a missing zeroing shows);
// in-place rd==rn both Q=0 (the exact word) and Q=1 (source
// snapshot semantics). Freestanding; dumps raw result bytes. Expected
// output captured from qemu-aarch64 and committed in tests/expected/.
.text
.globl _start
_start:
    adr x19, data
    adr x20, out
    ldr q1, [x19]         // source A: byte lane i = i*0x11
    // 1. rev64 .16b (Q=1, size 0)
    rev64 v0.16b, v1.16b
    str q0, [x20], #16
    // 2. rev64 .8b (Q=0, size 0), dest preloaded — upper must zero
    ldr q0, [x19, #16]
    rev64 v0.8b, v1.8b
    str q0, [x20], #16
    // 3. rev64 .8h (Q=1, size 1)
    rev64 v0.8h, v1.8h
    str q0, [x20], #16
    // 4. rev64 .4h (Q=0, size 1), preloaded
    ldr q0, [x19, #16]
    rev64 v0.4h, v1.4h
    str q0, [x20], #16
    // 5. rev64 .4s (Q=1, size 2)
    rev64 v0.4s, v1.4s
    str q0, [x20], #16
    // 6. rev64 .2s (Q=0, size 2), preloaded
    ldr q0, [x19, #16]
    rev64 v0.2s, v1.2s
    str q0, [x20], #16
    // 7. rev32 .16b (Q=1, size 0)
    rev32 v0.16b, v1.16b
    str q0, [x20], #16
    // 8. rev32 .8b (Q=0, size 0), preloaded
    ldr q0, [x19, #16]
    rev32 v0.8b, v1.8b
    str q0, [x20], #16
    // 9. rev32 .8h (Q=1, size 1)
    rev32 v0.8h, v1.8h
    str q0, [x20], #16
    // 10. rev32 .4h (Q=0, size 1), preloaded
    ldr q0, [x19, #16]
    rev32 v0.4h, v1.4h
    str q0, [x20], #16
    // 11. rev16 .16b (Q=1, size 0)
    rev16 v0.16b, v1.16b
    str q0, [x20], #16
    // 12. rev16 .8b (Q=0, size 0), preloaded
    ldr q0, [x19, #16]
    rev16 v0.8b, v1.8b
    str q0, [x20], #16
    // 13. the word, in-place Q=0: rev64 v31.8b, v31.8b
    ldr q31, [x19]
    rev64 v31.8b, v31.8b
    str q31, [x20], #16
    // 14. in-place Q=1: rev64 v5.16b, v5.16b (snapshot semantics)
    ldr q5, [x19]
    rev64 v5.16b, v5.16b
    str q5, [x20], #16
    // write(1, out, 224)
    mov x0, #1
    adr x1, out
    mov x2, #224
    mov x8, #64
    svc #0
    mov x0, #0
    mov x8, #93
    svc #0
.data
.balign 16
data:
    // source A: byte lane i = i*0x11 (distinct per lane)
    .byte 0x00, 0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77
    .byte 0x88, 0x99, 0xaa, 0xbb, 0xcc, 0xdd, 0xee, 0xff
    // preload pattern P (data+16): all 0xee
    .byte 0xee, 0xee, 0xee, 0xee, 0xee, 0xee, 0xee, 0xee
    .byte 0xee, 0xee, 0xee, 0xee, 0xee, 0xee, 0xee, 0xee
out: .skip 224
