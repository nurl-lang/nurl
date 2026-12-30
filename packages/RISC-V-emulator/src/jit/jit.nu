// src/jit/jit.nu — running a machine on generated code.
//
// A region is translated once its first address has been jumped to often
// enough. From then on the code for a guest address is found by index: each
// page with code has a table with a word per halfword. Code that goes on to
// another region jumps there directly; the jump is turned to it the first
// time it is taken. Nothing is ever searched while generated code runs.
//
// The arena never grows. When it is full, everything in it is forgotten at
// once, and so is everything about it kept elsewhere.

$ `stdlib/core/vec.nu`
$ `../machine.nu`
$ `../mem.nu`
$ `../code.nu`
$ `../interp.nu`
$ `store.nu`
$ `stubs.nu`
$ `emit.nu`
$ `space.nu`

@ the_jit Machine m → Jit { ^ ( vec_at [Jit] . m jit 0 ) }

@ has_jit Machine m → b { ^ != ( ctl m M_HOST_PROT ) 0 }

// one of the counters J_*, 0 for a machine without generated code
@ jit_stat Machine m i k → i { ^ ? ( has_jit m ) ( jit_w ( the_jit m ) k ) 0 }

// Translate what has been jumped to n times; 1 is at once.
@ jit_eager Machine m i n → v { ? ( has_jit m ) { ( jit_w_set ( the_jit m ) J_HOT n ) } {} }

// ── start ───────────────────────────────────────────────────────

@ jit_start Machine m → b {
    : b system != ( ctl m M_SYSTEM ) 0
    ? | != ( ctl m M_MAPPED ) 0 == ( nurl_cpu_x86_v3 ) 0 { ^ F } {}
    ? system { ? ! ( win_is_shared . . m bus win ) { ^ F } {} } { ? | ! ( win_guarded . . m bus win ) > ( ctl m M_BITS ) 38 { ^ F } {} }
    : ( Vec u ) own ( vec_new [u] )
    : Stubs st ( stubs_emit own system )
    : Views views ( views_new ? system VIEWS 0 )
    : Arena a ( machine_arena ARENA_SIZE m views . st fault )
    ? & system ! ( views_ok views ) { ^ F } {}
    ? ! ( arena_ok a ) { ^ F } {}
    ( arena_write a 0 own )
    ? ! system {
        // from here on the host's page permissions follow the guest's
        ? ! ( win_protect . . m bus win 0 << 1 & ( ctl m M_BITS ) 63 0 ) { ^ F } {}
        ( win_spare . . m bus win T )
    } {}
    ( ctl_set m M_HOST_PROT 1 )
    : Hart h . m hart
    ( hs h H_MEM ? system ( view_at views 0 ) ( win_addr . . m bus win ) )
    ( hs h H_BOTTOM + ( arena_code a ) . st bottom )
    ( hs h H_MXCSR MXCSR_CLEAR )
    ( em_fp_constants h )
    : ( Vec i ) w ( vec_zeroed [i] J_WORDS )
    ( vec_put [i] w J_HOT HOT )
    ( vec_put [i] w J_BASE & + ( vec_len [u] own ) - CODE_LINE 1 - 0 CODE_LINE )
    ( vec_push [Jit] . m jit @ Jit {
        a st w ( cells_new STACK_LOG2 ) ( cells_new TABLES_LOG2 )
        ( cells_new ? system + PLACE_LOG2 2 - ( ctl m M_BITS ) PAGE_LOG2 )
        ( cells_new - ( ctl m M_BITS ) PAGE_LOG2 )
        ( vec_new [i] ) ( vec_new [( Vec i )] ) ( vec_new [i] ) ( vec_new [i] )
        views ( vec_new [i] ) ( cells_new ? system 20 3 ) ( cells_new ? system - ( ctl m M_BITS ) SH_LOG2 3 )
    } )
    ( __forget_all m )
    ( places_seen m )
    ? & system ! ( space_open m ) { ( jit_stop m ) ^ F } {}
    ^ T
}

& `c` @ nurl_cpu_x86_v3 → i32

// Give the machine back to the interpreter for good: the host has run out
// of something generated code cannot do without. The interpreter looks at
// the page words itself, so all of the guest's memory is opened to it.
@ jit_stop Machine m → v {
    ? ! ( has_jit m ) { ^ v } {}
    ( ctl_set m M_HOST_PROT 0 )
    // a system machine's memory was never closed to it
    ? != ( ctl m M_SYSTEM ) 0 { ^ v } {}
    // at the limit of page ranges this takes a few that were kept for it
    ( win_spare . . m bus win F )
    ? ! ( win_protect . . m bus win 0 << 1 & ( ctl m M_BITS ) 63 3 ) { ( nurl_panic `riscv-emulator: the host does not open the guest's memory` ) } {}
}

// ── forgetting ──────────────────────────────────────────────────

@ jit_flush Machine m → v {
    : Jit j ( the_jit m )
    : ~ i k 0
    ~ < k ( vec_len [i] . j nodes ) { ( cs . j pages ( vec_at [i] . j nodes + k 2 ) 0 ) = k + k 3 }
    = k 0
    ~ < k ( vec_len [i] . j coded ) { ( cs . j places ( vec_at [i] . j coded k ) 0 ) = k + k 2 }
    ( jit_w_set j J_FLUSHES + ( jit_w j J_FLUSHES ) 1 )
    ( __forget_all m )
}

@ __forget_all Machine m → v {
    : Jit j ( the_jit m )
    ( vec_clear [i] . j regions )
    ( vec_clear [( Vec i )] . j side )
    ( vec_clear [i] . j nodes )
    ( vec_clear [i] . j coded )
    ( jit_w_set j J_USED ( jit_w j J_BASE ) )
    ( jit_w_set j J_TABLES 1 )
    ( jit_w_set j J_SIDE 0 )
    // the return addresses on the stack are gone too
    ( jit_w_set j J_SLICE 0 )
}

// The code in page pg changes: what was made from it is withdrawn. Jumps
// that lead there, from other code or from the stack of return addresses,
// find a jump to the runtime at the region's entries.
@ jit_drop_page Machine m i pg → v {
    ? ! ( has_jit m ) { ^ v } {}
    : Jit j ( the_jit m )
    : i word ( cg . j pages pg )
    : ~ i node & word 4294967295
    ~ != node 0 {
        ( __withdraw m ( vec_at [i] . j nodes * - node 1 3 ) )
        = node ( vec_at [i] . j nodes + * - node 1 3 1 )
    }
    // how often this has happened is remembered
    ? != & word 4294967295 0 { ( cs . j pages pg << + >> word JP_DROPS 1 JP_DROPS ) } {}
}

// The page of guest addresses that entry k of `coded` stands for leads to
// other memory now, or nowhere. (space.nu asks for it.)
@ jit_page_moved Machine m i k → v {
    : Jit j ( the_jit m )
    : i place ( vec_at [i] . j coded k )
    : ~ i node & ( cg . j pages ( vec_at [i] . j coded + k 1 ) ) 4294967295
    ~ != node 0 {
        : i r ( vec_at [i] . j nodes * - node 1 3 )
        ? & >= place ( jit_rg j r RG_PAGE ) <= place ( jit_rg j r RG_LAST ) { ( __withdraw m r ) } {}
        = node ( vec_at [i] . j nodes + * - node 1 3 1 )
    }
    ( cs . j places place 0 )
    // the last entry takes its place in the list
    : i n ( vec_len [i] . j coded )
    ( vec_put [i] . j coded k ( vec_at [i] . j coded - n 2 ) )
    ( vec_put [i] . j coded + k 1 ( vec_at [i] . j coded - n 1 ) )
    ( vec_truncate [i] . j coded - n 2 )
}

@ __withdraw Machine m i r → v {
    : Jit j ( the_jit m )
    ? != ( jit_rg j r RG_DEAD ) 0 { ^ v } {}
    ( vec_put [i] . j regions + * r RG_WORDS RG_DEAD 1 )
    : i start ( jit_rg j r RG_START )
    : ( Vec i ) en ( vec_at [( Vec i )] . j side + * r 3 2 )
    : i miss + ( arena_code . j arena ) . . j st miss
    : ~ i k 0
    ~ < k ( vec_len [i] en ) {
        : i pc ( iv_at en k )
        : i off + start ( iv_at en + k 1 )
        : i cell ( __cell j | & ( jit_rg j r RG_PAGE ) ~ PLACE_MASK & >> pc PAGE_LOG2 PLACE_MASK pc )
        ? & > cell 0 == ( cg . j tables cell ) + ( arena_code . j arena ) off { ( cs . j tables cell miss ) } {}
        // an entry begins with an instruction of seven bytes: room for a jump
        ( arena_lead . j arena off + start ( iv_at en + k 2 ) )
        = k + k 3
    }
}

// ── from guest address to code ──────────────────────────────────

// the place of the page pc is on, in the view the hart has; -1 outside
@ __here Machine m i pc → i {
    ? ( rg_outside m pc ) { ^ -1 } {}
    ^ | << ( jit_w ( the_jit m ) J_VIEW ) PLACE_LOG2 & >> pc PAGE_LOG2 PLACE_MASK
}

// where the tables hold the code address for pc, on the page at `place`; -1
// when that has none
@ __cell Jit j i place i pc → i {
    ? < place 0 { ^ -1 } {}
    : i t ( cg . j places place )
    ^ ? == t 0 -1 + / - t ( cells_addr . j tables ) 8 >> & pc PAGE_MASK 1
}

// the arena offset of the code for pc, -1 when there is none
@ jit_find Machine m i pc → i {
    : Jit j ( the_jit m )
    : i cell ( __cell j ( __here m pc ) pc )
    ? < cell 0 { ^ -1 } {}
    : i off - ( cg . j tables cell ) ( arena_code . j arena )
    ^ ? == off . . j st miss -1 off
}

// A page that gets code gets a table, every address of it leading to the
// runtime.
@ __give_table Jit j i place i pg → v {
    ? != ( cg . j places place ) 0 { ^ v } {}
    : i t ( jit_w j J_TABLES )
    ( jit_w_set j J_TABLES + t 1 )
    ( vec_push [i] . j coded place )
    ( vec_push [i] . j coded pg )
    ( cells_fill . j tables << t TABLE_LOG2 << 1 TABLE_LOG2 + ( arena_code . j arena ) . . j st miss )
    ( cs . j places place + ( cells_addr . j tables ) * << t TABLE_LOG2 8 )
}

// ── translating ─────────────────────────────────────────────────

// Count a jump to pc, as `times` of them; the code for it, when there is some
// or it is time to make it, else -1.
@ __code_for Machine m i pc i times → i {
    : Jit j ( the_jit m )
    : i at0 ( jit_find m pc )
    ? >= at0 0 { ^ at0 } {}
    ? ( rg_outside m pc ) { ^ -1 } {}
    : i rp ( code_enter m pc )
    ? < rp 0 { ^ -1 } {}
    : i cell + & rp -8192 + CODE_HEAT >> & rp PAGE_MASK 1
    : i heat + ( cg . m code cell ) times
    ( cs . m code cell heat )
    ? < heat ( jit_w j J_HOT ) { ^ -1 } {}
    : i at1 ( __translate m pc T )
    // an address nothing can be made of is not looked at again soon
    ? < at1 0 { ( cs . m code cell -1000000 ) } {}
    ^ at1
}

@ __translate Machine m i pc b bold → i {
    : Jit j ( the_jit m )
    : Region r ( region_find m pc bold > ( jit_w j J_HOT ) 1 )
    : i b0 ( rg_block_at r pc )
    ? < b0 0 { ^ -1 } {}
    ? == ( iv_at . r cost b0 ) 0 { ^ -1 } {}
    : i n ( vec_len [i] . r pc )
    : i first >> ( iv_at . r pc 0 ) PAGE_LOG2
    : i last >> + ( iv_at . r pc - n 1 ) 3 PAGE_LOG2
    : ~ i pg first
    ~ <= pg last {
        ? >= >> ( cg . j pages >> ( fetch_page m << pg PAGE_LOG2 ) PAGE_LOG2 ) JP_DROPS DROPS_MAX { ^ -1 } {}
        = pg + pg 1
    }
    : Em e ( emit_region r )
    : i size ( em_here e )
    : i words + + ( vec_len [i] . e ev ) ( vec_len [i] . e site ) ( vec_len [i] . e entry )
    ? | | > + ( jit_w j J_USED ) size ARENA_SIZE > + ( jit_w j J_SIDE ) words SIDE_MAX > + ( jit_w j J_TABLES ) 8 << 1 - TABLES_LOG2 TABLE_LOG2 { ( jit_flush m ) } {}
    ^ ( __install m r e first last )
}

@ __install Machine m Region r Em e i first i last → i {
    : Jit j ( the_jit m )
    : i start ( jit_w j J_USED )
    : i id / ( vec_len [i] . j regions ) RG_WORDS
    : ~ i k 0
    ~ < k ( vec_len [i] . e ext ) {
        : i to ? == ( iv_at . e ext + k 1 ) X_LEAVE . . j st leave . . j st dispatch
        ( x64_patch32 . e o ( iv_at . e ext k ) - to start )
        = k + k 2
    }
    ? ! ( arena_write . j arena start . e o ) { ^ -1 } {}
    ( jit_w_set j J_USED & + + start ( em_here e ) - CODE_LINE 1 - 0 CODE_LINE )
    ( vec_push [i] . j regions start ) ( vec_push [i] . j regions + start ( em_here e ) )
    : i view << ( jit_w j J_VIEW ) PLACE_LOG2
    ( vec_push [i] . j regions | view & first PLACE_MASK ) ( vec_push [i] . j regions | view & last PLACE_MASK ) ( vec_push [i] . j regions 0 ) ( vec_push [i] . j regions 0 )
    ( jit_w_set j J_REGIONS + ( jit_w j J_REGIONS ) 1 )
    ( jit_w_set j J_SIDE + + + ( jit_w j J_SIDE ) ( vec_len [i] . e ev ) ( vec_len [i] . e site ) ( vec_len [i] . e entry ) )
    // the pages: a write to any of them must be seen
    : ~ i pg first
    ~ <= pg last {
        : i mem >> ( fetch_page m << pg PAGE_LOG2 ) PAGE_LOG2
        ( __give_table j | view & pg PLACE_MASK mem )
        ( code_watch m mem )
        : i word ( cg . j pages mem )
        ( vec_push [i] . j nodes id )
        ( vec_push [i] . j nodes & word 4294967295 )
        ( vec_push [i] . j nodes mem )
        ( cs . j pages mem | & word << -1 JP_DROPS / ( vec_len [i] . j nodes ) 3 )
        = pg + pg 1
    }
    // the entries: the region's first is why it was made, the others serve
    // where nothing did before
    = k 0
    : ( Vec i ) en . e entry
    ~ < k ( vec_len [i] en ) {
        : i cell ( __cell j ( __here m ( iv_at en k ) ) ( iv_at en k ) )
        : i to + + ( arena_code . j arena ) start ( iv_at en + k 1 )
        ? & > cell 0 | == k 0 < ( jit_find m ( iv_at en k ) ) 0 { ( cs . j tables cell to ) } {}
        = k + k 3
    }
    : i code + start ( iv_at en 1 )
    ( vec_push [( Vec i )] . j side ( vec_clone [i] . e ev ) )
    ( vec_push [( Vec i )] . j side ( vec_clone [i] . e site ) )
    ( vec_push [( Vec i )] . j side ( vec_clone [i] . e entry ) )
    ^ code
}

// ── running ─────────────────────────────────────────────────────

@ jit_run Machine m → v {
    : Hart h . m hart
    ? & ( is_spaced m ) ! ( space_enter m ) { ( interp_run m ) ^ v } {}
    ~ & > ( hg h H_CNT ) 0 == ( hg h H_STOP ) 0 {
        // generated code may have been given up meanwhile
        ? ! ( has_jit m ) { ( interp_run m ) ^ v } {}
        // generated code rounds to nearest
        : b rounds != & ( hg h H_FCSR ) 224 0
        : i total ( hg h H_CNT )
        : i run ? rounds -1 ( __go m )
        ? >= run 0 { ( __came_out m total run ) } { ? == ( hg h H_STOP ) 0 { ( interp_some m ! rounds ) } {} }
    }
}

// Run the code for where the hart is until it leaves. How many instructions
// it was given; -1, and nothing has run, when there is no code.
// SAFETY: `code` is where __code_for has placed a region for this pc, in the
// arena of the same machine, which is not translated into while it runs; the
// hart block is the machine's, and its stack has been set (__slice).
unsafe @ __go Machine m → i {
    : i code ( __code_for m ( hg . m hart H_PC ) 1 )
    ? | < code 0 ! ( has_jit m ) { ^ -1 } {}
    : i run ( __slice m )
    ( arena_run . ( the_jit m ) arena . . ( the_jit m ) st enter # *u . . m hart p code )
    ^ run
}

// How far the run may go before it looks up again.
@ __slice Machine m → i {
    : Jit j ( the_jit m )
    : Hart h . m hart
    ? <= ( jit_w j J_SLICE ) 0 {
        // a new slice, and with it an empty stack
        : i top - << 1 STACK_LOG2 2
        ( cs . j stack top ( hg h H_BOTTOM ) )
        ( hs h H_JSP + ( cells_addr . j stack ) * top 8 )
        ( jit_w_set j J_SLICE SLICE )
    } {}
    : i total ( hg h H_CNT )
    : i run ? > total ( jit_w j J_SLICE ) ( jit_w j J_SLICE ) total
    ( hs h H_CNT run )
    ^ run
}

// The code has left, after at most `run` instructions of `total`: why, and
// what the hart's state is there.
@ __came_out Machine m i total i run → v {
    : Jit j ( the_jit m )
    : Hart h . m hart
    ( jit_w_set j J_LEFT + ( jit_w j J_LEFT ) 1 )
    ( __take_flags h )
    : i how ( hg h H_LEFT_HOW )
    ? == how LEFT_MISS {
        ( __canonical h )
        ( __left m total run ( hg h + H_SAVE BUDGET ) )
        ^ v
    } {}
    : i off - ( hg h H_LEFT ) ( arena_code . j arena )
    // a way out is known by where it ends, an access by where it starts, which
    // may be where the region does
    : i r ( __region_at j ? == how LEFT_FAULT + off 1 off )
    : ( Vec i ) site ( vec_at [( Vec i )] . j side + * r 3 1 )
    : i s0 ( __site_at site - off ( jit_rg j r RG_START ) == how LEFT_FAULT )
    ( __rebuild m ( vec_at [( Vec i )] . j side * r 3 ) ( iv_at site + s0 SITE_START ) ( iv_at site + s0 SITE_EV ) )
    ( __left m total run + ( hg h + H_SAVE BUDGET ) ( iv_at site + s0 SITE_CREDIT ) )
    ( hs h H_PC ( iv_at site + s0 SITE_PC ) )
    : i kind ( iv_at site + s0 SITE_KIND )
    ? & == how LEFT_FAULT ( is_spaced m ) { ( space_fault m ) } {}
    ? == kind K_LIMIT {
        // the slice is over, or else the run nearly is
        ? > total run { ( jit_w_set j J_SLICE 0 ) } { ( interp_run m ) }
        ^ v
    } {}
    // The run ends here: what the code left for is the next run's.
    ? == ( hg h H_CNT ) 0 { ^ v } {}
    ? | == kind K_ACCESS == kind K_STEP { ( interp_step m ) ^ v } {}
    ? == kind K_CHECK { ( __general m r ( hg h H_PC ) ) ^ v } {}
    // A jump to another region: find that and turn the jump to it.
    : i link + ( jit_rg j r RG_START ) ( iv_at site + s0 SITE_LINK )
    : i flushes ( jit_w j J_FLUSHES )
    // What follows a region cut for its size has never been jumped to, and
    // would else have to wait for its turn, and then what follows that.
    : i to ( __code_for m ( hg h H_PC ) ? == kind K_NEXT ( jit_w j J_HOT ) 1 )
    ? & >= to 0 == flushes ( jit_w j J_FLUSHES ) { ( arena_turn . j arena link to ) } {}
}

// What the host's floating-point unit raised goes to fcsr.
@ __take_flags Hart h → v {
    : i x & ( hg h H_MXCSR ) 61
    ? == x 0 { ^ v } {}
    // invalid, divide by zero, overflow, underflow, inexact
    : i got | | | | << & x 1 4 << & x 4 1 >> & x 8 1 >> & x 16 3 >> & x 32 5
    ( hs h H_FCSR | ( hg h H_FCSR ) got )
    ( hs h H_MXCSR MXCSR_CLEAR )
}

// Region r's code for pc takes something for granted that is not so. Make
// code that does not, and lead r's entry there.
@ __general Machine m i r i pc → v {
    : Jit j ( the_jit m )
    : i start ( jit_rg j r RG_START )
    : ( Vec i ) en ( vec_at [( Vec i )] . j side + * r 3 2 )
    // a loop entered in the middle is refused where it has no entry
    : i at0 ( __entry_of en pc )
    : i old ? < at0 0 -1 + start at0
    : i fails + ( jit_rg j r RG_FAILS ) 1
    ( vec_put [i] . j regions + * r RG_WORDS RG_FAILS fails )
    ? & == fails FAILS_MAX == ( jit_rg j r RG_DEAD ) 0 {
        // too often: all of the region again, from its first address
        : i again ( iv_at en 0 )
        ( __withdraw m r )
        ( __translate m again F )
        ^ v
    } {}
    : i flushes ( jit_w j J_FLUSHES )
    : ~ i to ( jit_find m pc )
    ? | < to 0 == to old { = to ( __translate m pc F ) } {}
    ? | < to 0 != flushes ( jit_w j J_FLUSHES ) { ? == flushes ( jit_w j J_FLUSHES ) { ( interp_step m ) } {} ^ v } {}
    ? >= old 0 { ( arena_lead . j arena old to ) } {}
}

@ __entry_of ( Vec i ) en i pc → i {
    : ~ i k 0
    ~ < k ( vec_len [i] en ) { ? == ( iv_at en k ) pc { ^ ( iv_at en + k 1 ) } {} = k + k 3 }
    ^ -1
}

// `left` of the `run` instructions are.
@ __left Machine m i total i run i left → v {
    : Jit j ( the_jit m )
    ? | < left 0 > left run { ( nurl_panic `riscv-emulator: generated code lost count of its instructions` ) } {}
    ( hs . m hart H_CNT + - total run left )
    ( jit_w_set j J_SLICE - ( jit_w j J_SLICE ) - run left )
}

// the registers a region's edge keeps in host registers, back home
@ __canonical Hart h → v {
    : ~ i k 0
    ~ < k 16 {
        ? >= ( em_canon_guest k ) 0 { ( hs h ( em_canon_guest k ) ( hg h + H_SAVE k ) ) } {}
        = k + k 1
    }
}

// the region whose code holds arena offset `off` or ends at it
@ __region_at Jit j i off → i {
    : ~ i lo 0
    : ~ i hi - / ( vec_len [i] . j regions ) RG_WORDS 1
    ~ < lo hi {
        : i mid / + + lo hi 1 2
        ? < ( jit_rg j mid RG_START ) off { = lo mid } { = hi - mid 1 }
    }
    ^ lo
}

// The site at an offset. One of an access and one of a way out may share it.
@ __site_at ( Vec i ) site i off b access → i {
    : ~ i lo 0
    : ~ i hi - / ( vec_len [i] site ) SITE_WORDS 1
    ~ < lo hi {
        : i mid / + lo hi 2
        ? < ( iv_at site * mid SITE_WORDS ) off { = lo + mid 1 } { = hi mid }
    }
    : ~ i s0 * lo SITE_WORDS
    ? != access == ( iv_at site + s0 SITE_KIND ) K_ACCESS { = s0 + s0 SITE_WORDS } {}
    ? | != ( iv_at site s0 ) off != access == ( iv_at site + s0 SITE_KIND ) K_ACCESS { ( nurl_panic `riscv-emulator: generated code stopped at an unknown place` ) } {}
    ^ s0
}

// the 64 bits of a floating-point register, from what a host register held
@ __float_bits i x i f → i {
    : b nan & != 0 & f F_NAN ? == 0 & f F_S > & x 9223372036854775807 9218868437227405312 > & x 2147483647 2139095040
    ? == 0 & f F_S { ^ ? nan 9221120237041090560 x } {}
    ^ ( box4 ? nan 2143289344 x )
}

// Replay the log from `from` to `to`, then bring every home up to date.
@ __rebuild Machine m ( Vec i ) ev i from i to → v {
    : Hart h . m hart
    : ~ i k 0
    ~ < k 64 { ( hs h + H_LOG k 0 ) = k + k 1 }
    = k from
    ~ < k to {
        : i x ( iv_at ev k )
        : i r & x 255
        ( hs h + H_LOG r >> x 8 )
        ( hs h + H_LOG + 64 r ( iv_at ev + k 1 ) )
        = k + k 2
    }
    = k 1
    ~ < k 64 {
        : i x ( hg h + H_LOG k )
        : i f >> x 8
        ? != 0 & f F_DIRTY {
            ? & == 0 & x 255 == 0 & f F_CONST { ( nurl_panic `riscv-emulator: a value of generated code is nowhere` ) } {}
            : i from_reg + ? < k 32 H_SAVE H_SAVE_X - & x 255 1
            : i val ( hg h ? != 0 & f F_CONST + H_LOG + 64 k from_reg )
            ? < k 32 { ( hs h k ? != 0 & f F_SX ( sx32 val ) val ) } { ( hs h + k 32 ( __float_bits val f ) ) }
        } {}
        = k + k 1
    }
}
