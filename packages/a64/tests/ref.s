	.text
	.globl _start
_start:
	// data processing immediate
	add x0, x1, #5
	add x0, x1, #5, lsl #12
	sub x2, x3, #0x10
	adds x4, x5, #1
	subs x6, x7, #2
	cmp x8, #9
	cmn x10, #11
	movz x12, #0x1234
	movz x13, #0x5678, lsl #16
	movn x14, #0xff
	movk x15, #0xabcd, lsl #32
	mov x16, #0x42
	// data processing register
	add x17, x18, x19
	add x20, x21, x22, lsl #3
	sub x23, x24, x25, lsr #2
	and x26, x27, x28
	orr x29, x30, x0
	eor x1, x2, x3, asr #4
	ands x4, x5, x6
	mov x7, x8
	lsl x9, x10, #5
	lsr x11, x12, #6
	asr x13, x14, #7
	lsl x15, x16, x17
	lsr x18, x19, x20
	// multiply / divide
	mul x21, x22, x23
	madd x24, x25, x26, x27
	msub x28, x29, x30, x0
	udiv x1, x2, x3
	sdiv x4, x5, x6
	// conditional
	csel x7, x8, x9, eq
	csel x10, x11, x12, ne
	csinc x13, x14, x15, lt
	cset x16, gt
	// branches
	b .+8
	bl .+8
	b.eq .+8
	b.ne .+8
	b.ge .+8
	cbz x17, .+8
	cbnz x18, .+8
	br x19
	blr x20
	ret
	ret x21
	// loads and stores
	ldr x22, [x23]
	ldr x24, [x25, #8]
	ldr x26, [x27, #16]!
	ldr x28, [x29], #24
	ldr w30, [x0]
	ldrb w1, [x2]
	ldrh w3, [x4]
	ldrsb x5, [x6]
	ldrsh x7, [x8]
	ldrsw x9, [x10]
	str x11, [x12]
	str x13, [x14, #32]
	strb w15, [x16]
	strh w17, [x18]
	ldp x19, x20, [x21]
	stp x22, x23, [x24, #16]
	// misc
	nop
	svc #0
	adr x25, .
	adrp x26, .
	// added 2026-12-26: unscaled memory, more shift variants, register offset
	ldur x0, [x29, #-8]
	ldur x2, [sp]
	stur x3, [x29, #-8]
	subs x8, x8, x9
	cmp x8, x9
	subs x8, x8, x9, lsl #3
	eor x0, x8, x9
	eor x0, x8, x9, lsl #5
	add x8, x8, x9, lsr #7
	add x8, x8, x9, lsr #0
	sub x0, x1, x2, lsr #0
	eor x0, x1, x2, asr #0
	ldr x10, [x9, x10, lsl #3]
	// added 2026-12-27: system instructions (rung 0, real glibc binaries)
	bti
	bti c
	bti j
	bti jc
	yield
	wfe
	wfi
	sev
	sevl
	paciasp
	autiasp
	pacibsp
	autibsp
	mrs x0, tpidr_el0
	mrs x1, s3_3_c13_c0_5
	mrs x2, dczid_el0
	mrs x3, spsel
	mrs x4, daif
	mrs x5, cntvct_el0
	mrs x6, cntfrq_el0
	mrs x7, fpsr
	mrs x8, fpcr
	mrs x9, ctr_el0
	mrs x10, gcspr_el0
	msr tpidr_el0, x11
	msr s3_3_c13_c0_5, x12
	dc zva, x13
	.arch armv8.5-a+mte
	dc gzva, x14
	dc gva, x15
	dmb sy
	dmb ish
	dmb ishld
	dsb sy
	isb
	ic iallu
	// 32-bit flag-setting add of an extended register
	adds w8, w8, w10, uxtb
	adds w1, w2, w3, sxth #2
	adds w4, w5, w6, sxtb
