// src/code.nu — the decoded code the interpreter runs.
//
// A page the guest has executed from owns a slot of CODE_STRIDE words. The
// record of the instruction at byte o of the page is words o and o + 1 of
// its slot, so finding the record of any address is an index, whatever has
// been decoded before. A record is filled the first time it is reached; a
// zero word means "not yet". The slots form a pool: when it is full, the
// generation moves on and every slot is free again, without a sweep.

$ `machine.nu`
$ `translate.nu`
$ `decode.nu`
$ `gen/exec_codes.nu`
$ `jit/jit.nu`

: i CODE_STRIDE 8192
: i CODE_STRIDE_LOG2 13

// Records that are not an operation: the end of the page, an instruction
// whose second half is on the next page, and bytes that encode nothing.
: i CODE_PAGE_END 65535
: i CODE_CROSS 65534
: i CODE_ILLEGAL 65533

// Slot 0 is not a page's: an instruction that crosses pages is decoded into
// it each time, since its second half may change with the other page.
// A slot's word CODE_HOME holds the window offset of the page it decodes.
: i CODE_HOME 4104
// From here on a word per halfword of the page: how often a jump led to it
// (counted by jit/jit.nu).
: i CODE_HEAT 6144

// Does the page at window offset `off` have a slot?
inline @ code_in_page Machine m i off → b {
    : i pg >> off PAGE_LOG2
    ^ | != & ( cg . m pages pg ) PG_WATCH 0 >= ( code_slot m pg ) 0
}

@ code_slot Machine m i pg → i {
    : i w ( cg . m pages pg )
    ? != >> w 32 ( ctl m M_CODE_GEN ) { ^ -1 } {}
    : i slot & >> w 16 65535
    ^ ? == slot 0 -1 slot
}

@ code_give_slot Machine m i pg → i {
    : ~ i slot ( ctl m M_NEXT_SLOT )
    ? >= slot ( ctl m M_SLOTS ) {
        ( ctl_set m M_CODE_GEN + ( ctl m M_CODE_GEN ) 1 )
        ( tlb_clear m H_TLB_X TLB_X_WORDS )
        = slot 1
    } {}
    ( ctl_set m M_NEXT_SLOT + slot 1 )
    : i base << slot CODE_STRIDE_LOG2
    ( cells_fill . m code base PAGE_SIZE 0 )
    ? != ( ctl m M_HOST_PROT ) 0 { ( cells_fill . m code + base CODE_HEAT 2048 0 ) } {}
    ( cs . m code + base PAGE_SIZE CODE_PAGE_END )
    ( cs . m code + base CODE_HOME << pg PAGE_LOG2 )
    ( cs . m pages pg | | & ( cg . m pages pg ) PG_FLAGS << slot 16 << ( ctl m M_CODE_GEN ) 32 )
    // stores to the page must be seen from now on
    ( tlb_clear m H_TLB_W TLB_WORDS )
    ( code_watch m pg )
    ^ slot
}

// Something is made from page pg: generated code may not write to it without
// a fault from now on.
@ code_watch Machine m i pg → v {
    : i w ( cg . m pages pg )
    ? | == ( ctl m M_HOST_PROT ) 0 != 0 & w PG_WATCH { ^ v } {}
    ( cs . m pages pg | w PG_WATCH )
    ? ( __writable m w ) { ( host_protect m pg 1 1 ) ( tlb_clear m H_TLB_W TLB_WORDS ) } {}
}

// May generated code write to a page with these flags, but for the watch? On
// a system machine the page tables say so, and pages have no flags of it.
@ __writable Machine m i w → b { ^ | != ( ctl m M_SYSTEM ) 0 != 0 & w PG_W }

// Nothing that was made from page pg is good any more, and nobody watches
// it. The caller sets the host's permissions.
@ code_drop Machine m i pg → v {
    ( jit_drop_page m pg )
    ( cs . m pages pg & ( cg . m pages pg ) & PG_FLAGS ~ PG_WATCH )
    ( tlb_clear m H_TLB_X TLB_X_WORDS )
}

// The record index of the instruction at pc; -1, with the exception raised,
// when the guest may not execute there.
@ code_enter Machine m i pc → i {
    : i rp ( code_find . m hart pc )
    ^ ? >= rp 0 rp ( code_enter_slow m pc )
}

// the same from the TLB alone, -1 when it has no answer
inline @ code_find Hart h i pc → i {
    : i k + H_TLB_X & >> pc 11 - TLB_X_WORDS 2
    ^ ? == ( hg h k ) & pc -4096 + & pc PAGE_MASK ( hg h + k 1 ) -1
}

@ code_enter_slow Machine m i pc → i {
    : i off ( va_route m pc FOR_FETCH )
    ? < off 0 { ( raise m ( refused_cause off ) pc ) ^ -1 } {}
    : i pg >> off PAGE_LOG2
    : ~ i slot ( code_slot m pg )
    ? < slot 0 { = slot ( code_give_slot m pg ) } {}
    : i base << slot CODE_STRIDE_LOG2
    : i k + H_TLB_X & >> pc 11 - TLB_X_WORDS 2
    ( hs . m hart k & pc -4096 )
    ( hs . m hart + k 1 base )
    ^ + base & pc PAGE_MASK
}

// The window offset of the page pc lies in when it may be executed, else -1.
// Asking leaves no trace: a page nobody has run from yet is not found on a
// machine that notes such things in its page tables.
@ fetch_page Machine m i pc → i {
    // most often it has been run from
    : i rp ( code_find . m hart pc )
    ? >= rp 0 { ^ ( cg . m code + & rp - 0 CODE_STRIDE CODE_HOME ) } {}
    ? != ( ctl m M_SYSTEM ) 0 { ^ ( code_seen m pc ( hg . m hart H_PRIV ) ) } {}
    : i off ( va_route m pc FOR_FETCH )
    ^ ? < off 0 -1 off
}

// Has the interpreter ever come to the instruction at pc? Generated code only
// goes where that is so, and an instruction may be forgotten: then it is met
// anew.
@ code_met Machine m i pc → b {
    : i off ( fetch_page m pc )
    ? < off 0 { ^ F } {}
    : i slot ( code_slot m >> off PAGE_LOG2 )
    ^ & >= slot 0 != ( cg . m code + << slot CODE_STRIDE_LOG2 & pc PAGE_MASK ) 0
}

// Write the record of an instruction. `far` asks for the form that does not
// assume the target of a jump to be in the same page.
@ code_put Machine m i rp Ins n b far → v {
    : i op ( ins_op n )
    : ~ i code op
    ? == ( ins_len n ) 2 { = code ( isa_short op ) } {}
    ? far { : i fc ( isa_far op ) ? != fc 0 { = code fc } {} } {}
    ( cs . m code rp | & . n w -65536 code )
    ( cs . m code + rp 1 . n imm )
}

// Fill the record at rp, the instruction at pc.
@ code_fill Machine m i rp i pc → v {
    : i base & rp -8192
    : i at & rp PAGE_MASK
    : i off + ( cg . m code + base CODE_HOME ) at
    : i half ( win_ld2u . . m bus win off )
    ? & == at 4094 == & half 3 3 { ( cs . m code rp CODE_CROSS ) ^ v } {}
    : Ins n ( decode ? == & half 3 3 ( win_ld4u . . m bus win off ) half )
    ? == ( ins_op n ) 0 { ( cs . m code rp CODE_ILLEGAL ) ^ v } {}
    : i t + at . n imm
    ( code_put m rp n | < t 0 >= t PAGE_SIZE )
}

// Decode the instruction at pc, whose second half is on the next page, into
// slot 0. F when it cannot be fetched or is illegal, with that raised.
@ code_fill_astride Machine m i pc → b {
    : i o1 ( va_route m pc FOR_FETCH )
    ? < o1 0 { ( raise m ( refused_cause o1 ) pc ) ^ F } {}
    : i o2 ( va_route m + pc 2 FOR_FETCH )
    ? < o2 0 { ( raise m ( refused_cause o2 ) + pc 2 ) ^ F } {}
    : Ins n ( decode | ( win_ld2u . . m bus win + o1 4094 ) << ( win_ld2u . . m bus win o2 ) 16 )
    ? == ( ins_op n ) 0 { ( raise_illegal m ) ^ F } {}
    ( code_put m 0 n T )
    ( cs . m code 4 CODE_PAGE_END )
    ^ T
}

// The instruction at H_PC, which can be fetched, is illegal here.
@ raise_illegal Machine m → v { ( raise m EXC_ILLEGAL ( fetch_raw m ( hg . m hart H_PC ) ) ) }

// the bits of the instruction at pc, 0 when they cannot be fetched
@ fetch_raw Machine m i pc → i {
    : i o1 ( fetch_page m pc )
    ? < o1 0 { ^ 0 } {}
    : i at & pc PAGE_MASK
    : i half ( win_ld2u . . m bus win + o1 at )
    ? != & half 3 3 { ^ half } {}
    ? < at 4093 { ^ ( win_ld4u . . m bus win + o1 at ) } {}
    : i o2 ( fetch_page m + pc 2 )
    ^ ? < o2 0 half | half << ( win_ld2u . . m bus win o2 ) 16
}

// n bytes at window offset `off`, inside one page, are about to change:
// drop the records that read them, or on a watched page all there is. A
// record covers up to CODE_SPAN bytes from its instruction's first.
: i CODE_SPAN 16

@ code_changed Machine m i off i n → v {
    : i pg >> off PAGE_LOG2
    ? != & ( cg . m pages pg ) PG_WATCH 0 {
        ( code_drop m pg )
        ? ( __writable m ( cg . m pages pg ) ) { ( host_protect m pg 1 3 ) } {}
        ^ v
    } {}
    : i slot ( code_slot m pg )
    ? < slot 0 { ^ v } {}
    : i base << slot CODE_STRIDE_LOG2
    : i at & off PAGE_MASK
    : i lo & - at - CODE_SPAN 2 -2
    : i from ? < lo 0 0 lo
    ( cells_fill . m code + base from - + at n from 0 )
}
