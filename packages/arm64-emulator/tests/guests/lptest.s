// tests/guests/lptest.s — directed ASIMD semantics tests for the
// pairwise widening add family (saddlp/uaddlp/sadalp/uadalp — the
// two-register-misc opc5 5/13 space). Original code; dumps raw result
// bytes. Verified byte-for-byte against qemu-aarch64
// (tests/expected/lptest.stdout); every semantic claim in ex_2misc's
// addlp/adalp cases is backed by a test here: all three source sizes,
// both Q values (Q=0 must zero the upper half — marker preloads),
// signed vs unsigned extension (0x80/0x8000/0x80000000 sources),
// accumulate into a preloaded destination, wrapping accumulation,
// and read-after-write aliasing (rd == rn).
.text
.globl _start
_start:
    adr x19, out
    adr x20, data
    ldr q1, [x20]           // v1 = bytes 01 02 ... 10
    ldr q2, [x20, #16]      // v2 = bytes 80 81 ... 8f (negative signed)
    ldr q3, [x20, #32]      // v3 = h lanes 0100 0200 ... 0800
    ldr q4, [x20, #48]      // v4 = h lanes 8000 8001 ff00 7fff ...
    ldr q5, [x20, #64]      // v5 = s lanes 00010000 00020000 ...
    ldr q6, [x20, #80]      // v6 = s lanes 80000000 7fffffff ffffffff 00000001
    ldr q7, [x20, #96]      // v7 = d lanes 0000000100000000 ...
    adr x21, marker
    ldr q16, [x21]          // v16 = aa aa ... (marker preload)
    ldr q17, [x20, #112]    // v17 = s lanes 7fffffff ×4 (wrap preload)

    // 1: uaddlp v0.8h, v1.16b — Q=1 unsigned b→h (the libcurl shape)
    ldr q0, [x21]
    uaddlp v0.8h, v1.16b
    str q0, [x19], #16
    // 2: saddlp v0.8h, v2.16b — Q=1 signed (0x80.. bytes are negative)
    ldr q0, [x21]
    saddlp v0.8h, v2.16b
    str q0, [x19], #16
    // 3: uaddlp v0.4h, v1.8b — Q=0: upper half must read as zero
    ldr q0, [x21]
    uaddlp v0.4h, v1.8b
    str q0, [x19], #16
    // 4: saddlp v0.4h, v2.8b — Q=0 signed
    ldr q0, [x21]
    saddlp v0.4h, v2.8b
    str q0, [x19], #16
    // 5: uaddlp v0.4s, v3.8h — Q=1 size=1 unsigned
    ldr q0, [x21]
    uaddlp v0.4s, v3.8h
    str q0, [x19], #16
    // 6: saddlp v0.4s, v4.8h — Q=1 size=1 signed (negative h lanes)
    ldr q0, [x21]
    saddlp v0.4s, v4.8h
    str q0, [x19], #16
    // 7: uaddlp v0.2d, v5.4s — Q=1 size=2 unsigned
    ldr q0, [x21]
    uaddlp v0.2d, v5.4s
    str q0, [x19], #16
    // 8: saddlp v0.2d, v6.4s — Q=1 size=2 signed (-2^31 + 2^31-1 = -1)
    ldr q0, [x21]
    saddlp v0.2d, v6.4s
    str q0, [x19], #16
    // 9: uaddlp v0.1d, v5.2s — Q=0 size=2: upper half must be zero
    ldr q0, [x21]
    uaddlp v0.1d, v5.2s
    str q0, [x19], #16
    // 10: uadalp v0.8h, v1.16b — accumulate into marker-preloaded dest
    ldr q0, [x21]
    uadalp v0.8h, v1.16b
    str q0, [x19], #16
    // 11: sadalp v0.8h, v2.16b — signed accumulate into marker dest
    ldr q0, [x21]
    sadalp v0.8h, v2.16b
    str q0, [x19], #16
    // 12: uadalp v0.4h, v1.8b — Q=0 accumulate: upper half zeroed
    ldr q0, [x21]
    uadalp v0.4h, v1.8b
    str q0, [x19], #16
    // 13: sadalp v0.4s, v4.8h — size=1 signed accumulate, marker dest
    ldr q0, [x21]
    sadalp v0.4s, v4.8h
    str q0, [x19], #16
    // 14: uaddlp v1.8h, v1.16b — rd == rn aliasing (read-before-write)
    uaddlp v1.8h, v1.16b
    str q1, [x19], #16
    // 15: sadalp v0.4s, v3.8h with 7fffffff preload — wrapping accumulate
    mov v0.16b, v17.16b
    sadalp v0.4s, v3.8h
    str q0, [x19], #16
    // 16: uadalp v0.4s, v3.8h with 7fffffff preload — unsigned wrap
    mov v0.16b, v17.16b
    uadalp v0.4s, v3.8h
    str q0, [x19], #16

    // write(1, out, 256)
    mov x0, #1
    adr x1, out
    mov x2, #256
    mov x8, #64
    svc #0
    mov x0, #0
    mov x8, #93
    svc #0
.data
.align 4
data:
    .byte 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16
    .byte 0x80, 0x81, 0x82, 0x83, 0x84, 0x85, 0x86, 0x87
    .byte 0x88, 0x89, 0x8a, 0x8b, 0x8c, 0x8d, 0x8e, 0x8f
    // v3: h lanes 0100 0200 0300 0400 0500 0600 0700 0800
    .byte 0x00, 0x01, 0x00, 0x02, 0x00, 0x03, 0x00, 0x04
    .byte 0x00, 0x05, 0x00, 0x06, 0x00, 0x07, 0x00, 0x08
    // v4: h lanes 8000 8001 ff00 7fff 9000 9001 a000 a001
    .byte 0x00, 0x80, 0x01, 0x80, 0x00, 0xff, 0xff, 0x7f
    .byte 0x00, 0x90, 0x01, 0x90, 0x00, 0xa0, 0x01, 0xa0
    // v5: s lanes 00010000 00020000 00030000 00040000
    .byte 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x02, 0x00
    .byte 0x00, 0x00, 0x03, 0x00, 0x00, 0x00, 0x04, 0x00
    // v6: s lanes 80000000 7fffffff ffffffff 00000001
    .byte 0x00, 0x00, 0x00, 0x80, 0xff, 0xff, 0xff, 0x7f
    .byte 0xff, 0xff, 0xff, 0xff, 0x01, 0x00, 0x00, 0x00
    // v7: d lanes 0000000100000000 0000000200000000
    .byte 0x00, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00
    .byte 0x00, 0x00, 0x00, 0x00, 0x02, 0x00, 0x00, 0x00
    // wrap preload: s lanes 7fffffff ×4
    .byte 0xff, 0xff, 0xff, 0x7f, 0xff, 0xff, 0xff, 0x7f
    .byte 0xff, 0xff, 0xff, 0x7f, 0xff, 0xff, 0xff, 0x7f
marker:
    .byte 0xaa, 0xaa, 0xaa, 0xaa, 0xaa, 0xaa, 0xaa, 0xaa
    .byte 0xaa, 0xaa, 0xaa, 0xaa, 0xaa, 0xaa, 0xaa, 0xaa
.bss
.align 4
out:
    .skip 256
