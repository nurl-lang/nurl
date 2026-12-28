// tests/guests/addp.s — directed guest for the ASIMD scalar pairwise
// add (addp d, v.2d, op 465, the word word
// 0x5ef1b800 = addp d0, v0.2d). The scalar form exists ONLY as
// .2d (clang rejects .b/.h/.s and .1d). Cases: plain add, wrapping
// (-1 + 1 and 2^63 + 2^63 both give 0), rd == rn aliasing (lanes must
// be snapshotted before the write), the scalar write rule (upper 64
// of the destination register ZEROED — proven by dumping the whole
// q register after a preloaded destination), and the rn = 31 form.
// Freestanding; dumps raw values only (no addresses), so the output
// is independent of the load base and argv/env. Expected output
// captured from qemu-aarch64 and committed in tests/expected/.
.text
.globl _start
_start:
    adr x20, vals
    adr x21, out
    // 1. plain: 1 + 2
    ldr q0, [x20]
    addp d0, v0.2d
    str d0, [x21], #8
    // 2. wrapping: -1 + 1 = 0
    ldr q0, [x20, #16]
    addp d0, v0.2d
    str d0, [x21], #8
    // 3. wrapping: 2^63 + 2^63 = 0
    ldr q0, [x20, #32]
    addp d0, v0.2d
    str d0, [x21], #8
    // 4. aliasing: addp d0, v0.2d with rd == rn must use the
    //    ORIGINAL lanes (snapshot before write)
    ldr q0, [x20, #48]
    addp d0, v0.2d
    str d0, [x21], #8
    // 5. scalar write rule: preload q5 with a distinctive pattern,
    //    addp d5, v0.2d, dump the WHOLE q5 — the upper 64 must be
    //    zeroed, not preserved
    ldr q0, [x20, #64]
    ldr q5, [x20, #80]
    addp d5, v0.2d
    str q5, [x21], #16
    // 6. rn = 31 form: 100 + 23
    ldr q31, [x20, #96]
    addp d5, v31.2d
    str d5, [x21], #8
    mov x0, #1
    adr x1, out
    mov x2, #72
    mov x8, #64
    svc #0
    mov x0, #0
    mov x8, #93
    svc #0
.data
.balign 16
vals:
    .xword 1, 2
    .xword 0xFFFFFFFFFFFFFFFF, 1
    .xword 0x8000000000000000, 0x8000000000000000
    .xword 0x1111111111111111, 0x2222222222222222
    .xword 5, 7
    .xword 0xAAAAAAAAAAAAAAAA, 0xBBBBBBBBBBBBBBBB
    .xword 100, 23
out: .skip 72
