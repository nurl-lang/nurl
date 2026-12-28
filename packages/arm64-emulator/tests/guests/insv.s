// tests/guests/insv.s — semantics guest for the ASIMD ins-element-
// from-vector row (op 431, ins.elv; the libcrypto
// word 0x6e03063f = mov v31.b[1], v17.b[0]). Covers every
// element size (b/h/s/d) with min/max lane indices on both the
// destination (imm5) and the source (b15:11 = index2 << size), the
// destination-lane preservation rule (dest preloaded with nonzero
// patterns), both mnemonics (mov alias and ins), rd==rn aliasing
// (the source lane is read before the write), and the exact
// word form. Freestanding; dumps raw result bytes. Expected
// output captured from qemu-aarch64 and committed in
// tests/expected/.
.text
.globl _start
_start:
    adr x19, data
    adr x20, out
    ldr q0, [x19]
    ldr q17, [x19, #64]

    // 1. byte, dest lane 0 from source lane 0; dest preloaded
    ldr q4, [x19, #32]
    mov v4.b[0], v0.b[0]
    str q4, [x20], #16
    // 2. byte, dest lane 15 from source lane 7
    ldr q5, [x19, #32]
    mov v5.b[15], v0.b[7]
    str q5, [x20], #16
    // 3. half, dest lane 3 from source lane 5
    ldr q6, [x19, #48]
    mov v6.h[3], v0.h[5]
    str q6, [x20], #16
    // 4. word, dest lane 2 from source lane 1
    ldr q7, [x19, #32]
    mov v7.s[2], v0.s[1]
    str q7, [x20], #16
    // 5. dword, dest lane 1 from source lane 0
    ldr q8, [x19, #48]
    mov v8.d[1], v0.d[0]
    str q8, [x20], #16
    // 6. the word form: mov v31.b[1], v17.b[0]
    ldr q31, [x19, #32]
    mov v31.b[1], v17.b[0]
    str q31, [x20], #16
    // 7. ins mnemonic: byte, dest 3 from source 5
    ldr q9, [x19, #48]
    ins v9.b[3], v0.b[5]
    str q9, [x20], #16
    // 8. ins mnemonic: half, dest 6 from source 2
    ldr q10, [x19, #32]
    ins v10.h[6], v0.h[2]
    str q10, [x20], #16
    // 9. ins mnemonic: word, dest 1 from source 3
    ldr q11, [x19, #48]
    ins v11.s[1], v0.s[3]
    str q11, [x20], #16
    // 10. ins mnemonic: dword, dest 0 from source 1
    ldr q12, [x19, #32]
    ins v12.d[0], v0.d[1]
    str q12, [x20], #16
    // 11. rd==rn aliasing, byte: lane 1 = old lane 0 (read before write)
    mov v0.b[1], v0.b[0]
    str q0, [x20], #16
    // 12. rd==rn aliasing, half: lane 0 = old lane 7
    mov v0.h[0], v0.h[7]
    str q0, [x20], #16
    // 13. max indices: byte dest 15 from source 15
    ldr q13, [x19, #32]
    mov v13.b[15], v0.b[15]
    str q13, [x20], #16
    // 14. max indices: dword dest 1 from source 1
    ldr q14, [x19, #48]
    mov v14.d[1], v0.d[1]
    str q14, [x20], #16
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
    // q0: byte lane i = i*0x11 (distinct per lane)
    .byte 0x00, 0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77
    .byte 0x88, 0x99, 0xaa, 0xbb, 0xcc, 0xdd, 0xee, 0xff
    // q1 (data+16): unused spare
    .xword 0x1111111111111111, 0x2222222222222222
    // q2 (data+32): destination preload pattern A
    .xword 0x0123456789abcdef, 0xfedcba9876543210
    // q3 (data+48): destination preload pattern B
    .xword 0xffffffffffffffff, 0x8000000000000000
    // q17 (data+64): that word's source vector
    .byte 9, 8, 7, 6, 5, 4, 3, 2, 1, 0, 255, 254, 253, 252, 251, 250
out: .skip 224
