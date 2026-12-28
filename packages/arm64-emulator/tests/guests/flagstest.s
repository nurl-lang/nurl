.text
.globl _start
// materialize flags after a cmp/cmn into a byte:
// bit0=eq bit1=ne bit2=lt bit3=ge bit4=hi bit5=lo bit6=vs bit7=vc
.macro CAPTURE reg
    cset \reg, eq
    cset x9, ne
    orr \reg, \reg, x9, lsl #1
    cset x9, lt
    orr \reg, \reg, x9, lsl #2
    cset x9, ge
    orr \reg, \reg, x9, lsl #3
    cset x9, hi
    orr \reg, \reg, x9, lsl #4
    cset x9, lo
    orr \reg, \reg, x9, lsl #5
    cset x9, vs
    orr \reg, \reg, x9, lsl #6
    cset x9, vc
    orr \reg, \reg, x9, lsl #7
.endm
.macro T64 a, b
    mov x0, \a
    mov x1, \b
    cmp x0, x1
    CAPTURE x2
    strb w2, [x5], #1
    cmn x0, x1
    CAPTURE x2
    strb w2, [x5], #1
.endm
.macro T32 a, b
    mov w0, \a
    mov w1, \b
    cmp w0, w1
    CAPTURE x2
    strb w2, [x5], #1
    cmn w0, w1
    CAPTURE x2
    strb w2, [x5], #1
.endm
_start:
    adr x5, buf
    T64 #0, #0
    T64 #5, #3
    T64 #3, #5
    T64 #-1, #0
    T64 #0, #-1
    T64 #-1, #1
    T64 #1, #-1
    T64 #-5, #-3
    T64 #-3, #-5
    mov x6, #0x8000000000000000
    T64 x6, #1
    T64 #1, x6
    T64 x6, x6
    mov x7, #0x7fffffffffffffff
    T64 x7, #-1
    T64 #-1, x7
    T64 x7, x7
    T32 #0, #0
    T32 #5, #3
    T32 #3, #5
    T32 #-1, #0
    T32 #0, #-1
    T32 #-1, #1
    T32 #0x80000000, #1
    T32 #1, #0x80000000
    T32 #0x7fffffff, #-1
    T32 #-1, #0x7fffffff
    // write(1, buf, 80)
    mov x0, #1
    adr x1, buf
    mov x2, #80
    mov x8, #64
    svc #0
    mov x0, #0
    mov x8, #93
    svc #0
.data
buf: .skip 80
