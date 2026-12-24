// src/jit/state.nu — where every guest register is while code is written.
//
// A guest register's value is in its home (its word of the hart block), in
// a host register, a known constant, or several of these. The table here
// says which, at the point the emitter has reached. Every change to it is
// logged, so the runtime can put the hart back together at any instruction
// that faults or leaves, from the host registers and the log, without a
// byte of code for it.
//
// Host registers: rbp the hart block, r15 the guest's memory, r11 the
// budget, rsp the stack of return addresses, rax and rcx scratch. The
// other ten hold guest registers, and in a loop that has no use for a second
// scratch register rcx does, too.

$ `stdlib/core/vec.nu`
$ `deps/x64/src/x64.nu`
$ `region.nu`
$ `facts.nu`

: i F_DIRTY 1  // the home is out of date
: i F_SX 2  // the host register's upper half is garbage: sign-extend first
: i F_CONST 4  // the value is known
// for floating-point registers, see fstate.nu
: i F_S 8  // the low half alone is there, the value is that single, boxed
: i F_NAN 16  // when it is a NaN, its bits are not RISC-V's yet

// words of `g`
: i G_CREDIT 0  // instructions paid for and not yet carried out
: i G_PIN 1  // host registers the current instruction is using
: i G_INS 2  // the instruction being lowered
: i G_END 3  // one past the block's last instruction
: i G_BLOCK 4
: i G_START 5  // where the log's current piece starts
: i G_MBASE 6  // the memory operand `address` made: host register, -1 for none
: i G_MDISP 7
: i G_PIN_X 8  // xmm registers the current instruction is using
: i G_EDGE 9  // the block a table is being conformed to, -1 inside a block
: i G_ENTRY 10  // 1 while the code written is a way into a block, not an instruction
: i G_FLOATS 11  // 1 in a region that uses the floating-point unit
: i G_FLAGS_AT 12  // the host's flags belong to code that ends here …
: i G_FLAGS_OF 13  // … and say whether this register is zero
: i G_DONE 14  // instructions ahead that came with an earlier one, bit 0 the next
: i G_TURN 15  // the instruction that becomes a rotation, -1 for none …
: i G_TURN_OR 16  // … and the one that completes it
: i G_HOMED 17  // the integer registers the enclosing loop keeps at home, as a set
: i G_CARRY_AT 18  // the host's carry is that of an addition whose code ends here …
: i G_CARRY_INS 19  // … and this is the instruction
: i G_SPARE 20  // 1 while rcx is one of those that hold guest registers
: i G_WORDS 21

: Em {
    Region r
    ( Vec u ) o  // the code
    // per guest register: its host register, -1 for none; what is true of it
    // (F_*); the constant it is, with F_CONST
    ( Vec i ) table
    ( Vec i ) own  // per host register, then per xmm: its guest register, -1 for none
    ( Vec i ) want  // the host register a guest register should go to
    ( Vec i ) g
    ( Vec i ) known  // what is known where each block starts (facts.nu)
    ( Vec i ) facts  // … and here
    ( Vec ( Vec i ) ) maps  // per block: the table at its start, empty when open
    ( Vec i ) spare  // per block: 1 when rcx holds guest registers there
    ( Vec i ) label  // per block: where its code starts
    ( Vec i ) fix  // jumps to blocks: site, block
    ( Vec i ) ext  // calls and jumps to the arena's own code: site, which (X_*)
    ( Vec i ) cold  // code to write after the rest: see emit.nu
    ( Vec ( Vec i ) ) edges  // tables cold edges start from
    // for the runtime
    ( Vec i ) ev  // the log: register | host register + 1 << 8 | flags << 16, constant
    ( Vec i ) site  // see SITE_*
    ( Vec i ) entry  // address, code offset, offset to go to when it is withdrawn
}

// A place the runtime may find itself at: SITE_WORDS words each, by
// ascending code offset.
: i SITE_OFF 0  // the instruction's own offset, or the one after a call to leave
: i SITE_KIND 1
: i SITE_PC 2
: i SITE_CREDIT 3
: i SITE_START 4  // the log's piece that gives the table there: from …
: i SITE_EV 5  // … to
: i SITE_LINK 6  // where the jump to redirect is, -1 for none
: i SITE_WORDS 7

: i K_ACCESS 1  // a memory access that may fault
: i K_STEP 2  // the interpreter does the instruction at SITE_PC
: i K_LIMIT 3  // the budget does not cover the way ahead
: i K_LINK 4  // on to SITE_PC, every register where a region's edge has it
: i K_CHECK 5  // an entry at SITE_PC counted on something that does not hold
: i K_NEXT 6  // as K_LINK, and what comes there is as hot as what leads to it

// ── code written after the rest ─────────────────────────────────
// One entry of the list `cold` each, COLD_WORDS words.

: i COLD_LEAVE 0  // leave to the runtime: site, kind, pc, credit, log piece
: i COLD_EDGE 1  // finish an edge: site, block, address, credit, table, block it comes from
: i COLD_LINK 2  // a call whose target has no code: site, address, log piece
: i COLD_NAN 3  // a NaN gets RISC-V's bits: site, xmm, 1 for a single, the way back
: i COLD_PRODUCT 4  // a fused product is a NaN: site, result, factor, the way back, factor, 1 for a double
: i COLD_WORDS 7

// ── the registers a region's edge fixes ─────────────────────────
// Between regions the most used registers of the calling convention stay in
// host registers; the others are at home. The return address is in rcx: that
// is a scratch register otherwise, and whoever wants it as one sends the
// address home first (`scratch_rcx`).

@ em_canon_host i v → i {
    ^ ?? v {
        1 → RCX  // ra
        2 → RBX  // sp
        10 → RDI  // a0 to a5
        11 → RSI
        12 → RDX
        13 → R8
        14 → R9
        15 → R10
        8 → R12  // s0, s1, s2
        9 → R13
        18 → R14
        _ → -1
    }
}

// those of them a call hands on: all but the return address, as a set
: i EDGE_SAVED 327428
// and those every callee gives back as they were: sp and s0 to s2
: i EDGE_KEPT 262916

@ em_canon_guest i h → i {
    ^ ?? h { 1 → 1 3 → 2 7 → 10 6 → 11 2 → 12 8 → 13 9 → 14 10 → 15 12 → 8 13 → 9 14 → 18 _ → -1 }
}

// rbx rdx rsi rdi r8 r9 r10 r12 r13 r14
: i ALLOCATABLE 30668

// the host registers that may hold guest registers now, as a set
@ em_hosts Em e → i { ^ ? == ( em_gw e G_SPARE ) 0 ALLOCATABLE | ALLOCATABLE << 1 RCX }

// may code between two instructions keep a guest register in h?
@ em_allocatable Em e i h → b { ^ != 0 & >> ( em_hosts e ) h 1 }

// Is h rcx, and only by chance somebody's?
@ em_passing Em e i h → b { ^ & == h RCX == ( em_gw e G_SPARE ) 0 }

@ em_home i v → i { ^ * 8 ? < v 32 v + v 32 }

// ── the table ───────────────────────────────────────────────────

// Per guest register its host register + 1 | flags << 8, then the constants.
: i TABLE_WORDS 128

inline @ em_t_loc ( Vec i ) t i v → i { ^ - & ( vec_at [i] t v ) 255 1 }

inline @ em_t_fl ( Vec i ) t i v → i { ^ >> ( vec_at [i] t v ) 8 }

inline @ em_t_kv ( Vec i ) t i v → i { ^ ( vec_at [i] t + 64 v ) }

@ em_t_put ( Vec i ) t i v i h i f i k → v {
    ( vec_put [i] t v | + h 1 << f 8 )
    ( vec_put [i] t + 64 v k )
}

// The blocks where rcx may hold a guest register: those of loops in which
// no instruction wants it as a scratch register.
@ __spare Region r → ( Vec i ) {
    : i n ( rg_blocks r )
    : ( Vec i ) out ( vec_zeroed [i] n )
    : ~ i h 0
    ~ < h n {
        : i e ( iv_at . r loop_end h )
        ? >= e 0 {
            : ~ b plain T
            : ~ i k ( iv_at . r first h )
            ~ & plain < k ( iv_at . r last e ) { = plain ( __leaves_rcx ( rg_ins r k ) ) = k + k 1 }
            : ~ i b0 h
            // an inner loop's word comes after the outer one's
            ~ <= b0 e { ( vec_put [i] out b0 ? plain 1 0 ) = b0 + b0 1 }
        } {}
        = h + h 1
    }
    ^ out
}

// Does the code of this instruction do without rcx?
@ __leaves_rcx Ins n → b {
    : i op ( ins_op n )
    : i cl ( isa_class op )
    ? == cl CL_MUL { ^ == ( isa_p1 op ) P_LO } {}
    ? == cl CL_JAL { ^ == ( ins_rd n ) H_SINK } {}
    ^ | | | <= cl CL_PCREL & >= cl CL_BRANCH <= cl CL_FENCE == cl CL_MULW | == cl CL_FLOAD == cl CL_FSTORE
}

@ em_new Region r → Em {
    : i n ( rg_blocks r )
    : ( Vec ( Vec i ) ) maps ( vec_new [( Vec i )] )
    : ~ i k 0
    ~ < k n { ( vec_push [( Vec i )] maps ( vec_new [i] ) ) = k + k 1 }
    : Em e @ Em {
        r ( vec_new [u] ) ( vec_zeroed [i] TABLE_WORDS ) ( vec_zeroed [i] 32 ) ( vec_zeroed [i] 64 )
        ( vec_zeroed [i] G_WORDS ) ( region_facts r ) ( vec_zeroed [i] FA_SETS ) maps ( __spare r ) ( vec_zeroed [i] n ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [( Vec i )] )
        ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] )
    }
    ( em_gw_set e G_EDGE -1 )
    ( em_gw_set e G_FLAGS_AT -1 )
    ( em_gw_set e G_CARRY_AT -1 )
    ( em_gw_set e G_TURN -1 )
    ( em_gw_set e G_FLOATS ? ( rg_floats r ) 1 0 )
    = k 0
    ~ < k 64 { ( vec_put [i] . e want k ? < k 32 ( em_canon_host k ) -1 ) = k + k 1 }
    ( em_table_load e ( em_canon_table ) )
    ^ e
}

@ em_gw Em e i k → i { ^ ( vec_at [i] . e g k ) }

@ em_gw_set Em e i k i x → v { ( vec_put [i] . e g k x ) }

@ em_loc Em e i v → i { ^ ( em_t_loc . e table v ) }

@ em_fl Em e i v → i { ^ ( em_t_fl . e table v ) }

// its value, when it is a constant
@ em_kv Em e i v → i { ^ ( em_t_kv . e table v ) }

@ em_is_const Em e i v → b { ^ | == v 0 != 0 & ( em_fl e v ) F_CONST }

@ em_const_of Em e i v → i { ^ ? == v 0 0 ( em_kv e v ) }

@ em_here Em e → i { ^ ( vec_len [u] . e o ) }

// where `own` says who has host register h, or for a floating-point
// register who has xmm h
inline @ em_own_at i gr i h → i { ^ + h ? < gr 32 0 16 }

// the guest register in host register h, of the kind gr is
@ em_owner Em e i gr i h → i { ^ ( vec_at [i] . e own ( em_own_at gr h ) ) }

// Every change of the table goes through here and into the log.
@ em_put_reg Em e i gr i h i f i k → v {
    : i old ( em_loc e gr )
    ? & >= old 0 == ( em_owner e gr old ) gr { ( vec_put [i] . e own ( em_own_at gr old ) -1 ) } {}
    ? >= h 0 { ( vec_put [i] . e own ( em_own_at gr h ) gr ) } {}
    ( em_t_put . e table gr h f k )
    ( vec_push [i] . e ev | | gr << + h 1 8 << f 16 )
    ( vec_push [i] . e ev k )
}

@ em_table_save Em e → ( Vec i ) { ^ ( vec_clone [i] . e table ) }

// Take over a table; the log starts a new piece with it.
@ em_table_load Em e ( Vec i ) t → v {
    ( em_gw_set e G_START ( vec_len [i] . e ev ) )
    ( vec_clear [i] . e table )
    ( vec_extend_range [i] . e table t 0 TABLE_WORDS )
    : ~ i h 0
    ~ < h 32 { ( vec_put [i] . e own h -1 ) = h + h 1 }
    : ~ i v 0
    ~ < v 64 {
        ? != ( iv_at t v ) 0 {
            : i at_h ( em_t_loc t v )
            ? >= at_h 0 { ( vec_put [i] . e own ( em_own_at v at_h ) v ) } {}
            ( vec_push [i] . e ev | | v << + at_h 1 8 << ( em_t_fl t v ) 16 )
            ( vec_push [i] . e ev ( em_t_kv t v ) )
        } {}
        = v + v 1
    }
}

// the table at a region's edge: the fixed registers hold the values, their
// homes do not
@ em_canon_table → ( Vec i ) {
    : ( Vec i ) t ( vec_zeroed [i] 128 )
    : ~ i v 0
    ~ < v 32 {
        : i h ( em_canon_host v )
        ? >= h 0 { ( em_t_put t v h F_DIRTY 0 ) } {}
        = v + v 1
    }
    ^ t
}

// ── host registers ──────────────────────────────────────────────

@ em_pin Em e i h → v { ( em_gw_set e G_PIN | ( em_gw e G_PIN ) << 1 h ) }

@ em_no_pins Em e → v { ( em_gw_set e G_PIN 0 ) ( em_gw_set e G_PIN_X 0 ) }

@ em_pinned Em e i h → b { ^ != 0 & >> ( em_gw e G_PIN ) h 1 }

// Bring a register's home up to date.
@ em_spill Em e i gr → v {
    : i f ( em_fl e gr )
    ? == 0 & f F_DIRTY { ^ v } {}
    : i h ( em_loc e gr )
    ? >= h 0 {
        ( em_clean_sx e gr )
        ( x64_st . e o 1 RBP ( em_home gr ) h )
        ( em_put_reg e gr h & ( em_fl e gr ) ~ F_DIRTY ( em_kv e gr ) )
        ^ v
    } {}
    ( em_store_const e ( em_home gr ) ( em_const_of e gr ) )
    ( em_put_reg e gr -1 0 0 )
}

@ em_store_const Em e i disp i k → v {
    ? ( x64_fits32 k ) {
        ( x64_rm . e o 0 1 0 199 0 RBP -1 0 disp 0 ) ( x64_d . e o k )
        ^ v
    } {}
    ( x64_mov_ri . e o RAX k 1 )
    ( x64_st . e o 1 RBP disp RAX )
}

// A register whose upper half is garbage gets its sign.
@ em_clean_sx Em e i gr → v {
    ? == 0 & ( em_fl e gr ) F_SX { ^ v } {}
    : i h ( em_loc e gr )
    ( x64_movsxd . e o h h )
    ( em_put_reg e gr h & ( em_fl e gr ) ~ F_SX ( em_kv e gr ) )
}

// How far away the next use of a register is, in instructions, sixty at the
// most: past the block, a thousand when somebody may read it there, more
// when nobody will.
@ em_next_use Em e i v → i {
    : Region r . e r
    : ~ i k + ( em_gw e G_INS ) 1
    : i end ( em_gw e G_END )
    : i m ( rg_bit v )
    ~ < k end {
        ? != 0 & ( iv_at . r reads k ) m { : i d - k ( em_gw e G_INS ) ^ ? > d 60 60 d } {}
        ? != 0 & ( iv_at . r writes k ) m { ^ 5000 } {}
        = k + k 1
    }
    ^ ? != 0 & ( em_live_out r ( em_gw e G_BLOCK ) ) m 1000 3000
}

@ em_live_out Region r i b0 → i {
    : i t ( iv_at . r term b0 )
    ? >= t T_CALL { ^ -2 } {}
    : i a ( iv_at . r taken b0 )
    : i c ( iv_at . r next b0 )
    ? == t T_JUMP { ^ ? < a 0 -2 ( iv_at . r live a ) } {}
    ? | & == t T_BRANCH < a 0 < c 0 { ^ -2 } {}
    ^ | ( iv_at . r live c ) ? == t T_BRANCH ( iv_at . r live a ) 0
}

// A free host register, `pref` when that is one; else the one whose value
// is needed last is freed.
@ em_free_host Em e i pref → i {
    ? & >= pref 0 ( em_allocatable e pref ) { ? & == ( vec_at [i] . e own pref ) -1 ! ( em_pinned e pref ) { ^ pref } {} } {}
    : i h ( em_victim e )
    ( em_evict e h )
    ^ h
}

// the register to take: one that is free, or else the cheapest to do without
@ em_victim Em e → i { ^ >> ( em_cheapest e ) 8 }

// The register to take, and below it (`<< 8`) how far away its value's next
// use is, a hundred for a free one.
@ em_cheapest Em e → i {
    // who may be asked to go: the guest registers in host registers that the
    // instruction at hand does not use
    : ~ i asked 0
    : ~ i h 0
    ~ < h 16 {
        ? & ( em_allocatable e h ) ! ( em_pinned e h ) {
            : i v ( vec_at [i] . e own h )
            ? == v -1 { ^ | << h 8 100 } {}
            = asked | asked ( rg_bit v )
        } {}
        = h + h 1
    }
    ^ ( __last_wanted e asked )
}

// One walk ahead for all of them: whose value is wanted last? In front of
// the others are values nobody wants again, then those only wanted past the
// block; among equals one that needs no store.
@ __last_wanted Em e i asked → i {
    : Region r . e r
    : ~ i left asked
    : ~ i last 0
    : ~ i k + ( em_gw e G_INS ) 1
    : i end ( em_gw e G_END )
    : ~ i dead 0
    ~ & < k end != left 0 {
        : i used & left ( iv_at . r reads k )
        ? != used 0 { = last used = left & left ~ used } {}
        : i anew & left ( iv_at . r writes k )
        = dead | dead anew
        = left & left ~ anew
        = k + k 1
    }
    : i away - k ( em_gw e G_INS )
    // nobody in the block reads what is left: does anybody after it?
    = dead | dead & left ~ ( em_live_out r ( em_gw e G_BLOCK ) )
    = left & left ~ dead
    ? != dead 0 { ^ ( __pick e dead 90 ) } {}
    ? != left 0 { ^ ( __pick e left 80 ) } {}
    ? == last 0 { ( nurl_panic `riscv-emulator: an instruction needs more registers than there are` ) } {}
    ^ ( __pick e last ? > away 60 60 away )
}

// Of several as good as each other: one that is not where the enclosing loop
// wants it, or that it has at home, then one whose home is up to date; the
// stack pointer last.
@ __pick Em e i among i away → i {
    : ~ i best -1
    : ~ i points -1
    : ~ i m among
    ~ != m 0 {
        : i v ( nurl_ctz m )
        = m & m - m 1
        : i p | | ? | != ( vec_at [i] . e want v ) ( em_loc e v ) != 0 & ( em_gw e G_HOMED ) ( rg_bit v ) 4 0 ? == 0 & ( em_fl e v ) F_DIRTY 2 0 ? != v 2 1 0
        ? > p points { = points p = best v } {}
    }
    ^ | << ( em_loc e best ) 8 away
}

// Is v's value better used where it is, at home, than brought into a
// register first? It is when nobody in the block wants it again, or when
// the register it would take holds something wanted sooner.
@ em_stays_home Em e i v → b {
    ? | | == v 0 >= ( em_loc e v ) 0 ( em_is_const e v ) { ^ F } {}
    : i d ( em_next_use e v )
    // a loop that has a register for it wants it there
    ? & == 0 & ( em_gw e G_HOMED ) ( rg_bit v ) ( em_allocatable e & ( vec_at [i] . e want v ) 31 ) { ? < d 3000 { ^ F } {} } {}
    ? >= d 1000 { ^ T } {}
    ^ >= d & ( em_cheapest e ) 255
}

// Code is about to be written that belongs to no instruction: a way into
// block b0. What is wanted next is what the block wants.
@ em_before_block Em e i b0 → v {
    ( em_no_pins e )
    ( em_gw_set e G_ENTRY 1 )
    ( em_gw_set e G_SPARE 0 )
    ( em_gw_set e G_BLOCK b0 )
    ( em_gw_set e G_INS - ( iv_at . . e r first b0 ) 1 )
    ( em_gw_set e G_END ( iv_at . . e r last b0 ) )
}

// Will nobody ever see v's value again: is it written anew before it is
// read, and before anything from where the hart's state can be asked for?
@ em_dies Em e i v → b {
    : Region r . e r
    : i m ( rg_bit v )
    : ~ i k ( em_gw e G_INS )
    // the instruction at hand may still read it, or stop where it is, and a
    // way in may be refused
    ? | | != ( em_gw e G_ENTRY ) 0 ( rg_may_stop r k ) != 0 & ( iv_at . r reads k ) m { ^ F } {}
    = k + k 1
    ~ < k ( em_gw e G_END ) {
        ? | != 0 & ( iv_at . r reads k ) m ( rg_may_stop r k ) { ^ F } {}
        ? != 0 & ( iv_at . r writes k ) m { ^ T } {}
        = k + k 1
    }
    ^ F
}

@ em_evict Em e i h → v {
    : i gr ( vec_at [i] . e own h )
    ? < gr 0 { ^ v } {}
    ? != 0 & ( em_fl e gr ) F_CONST { ( em_put_reg e gr -1 ( em_fl e gr ) ( em_const_of e gr ) ) ^ v } {}
    ? ( em_dies e gr ) { ( em_put_reg e gr -1 0 0 ) ^ v } {}
    ( em_spill e gr )
    ( em_put_reg e gr -1 0 0 )
}

// ── reading ─────────────────────────────────────────────────────

// The host register that holds v, its low half at least; pinned for the
// rest of the instruction. x0 is loaded into rcx.
@ em_use32 Em e i v → i {
    ? == v 0 {
        : ~ i h RCX
        ? == ( em_gw e G_SPARE ) 0 { ( em_scratch_rcx e ) } { = h ( em_free_host e -1 ) ( em_pin e h ) }
        ( x64_mov_ri . e o h 0 1 )
        ^ h
    } {}
    : i now ( em_loc e v )
    ? ( em_passing e now ) {
        // the return address, about to be worked with: out of rcx
        : i to ( em_free_host e -1 )
        ( em_pin e to )
        ( x64_mov . e o 1 to RCX )
        ( em_put_reg e v to ( em_fl e v ) ( em_kv e v ) )
        ^ to
    } {}
    ? >= now 0 { ( em_pin e now ) ^ now } {}
    : i h ( em_free_host e ( vec_at [i] . e want v ) )
    ( em_pin e h )
    ? ( em_is_const e v ) {
        ( x64_mov_ri . e o h ( em_const_of e v ) 1 )
        ( em_put_reg e v h ( em_fl e v ) ( em_const_of e v ) )
        ^ h
    } {}
    ( x64_ld . e o 1 h RBP ( em_home v ) )
    ( em_put_reg e v h 0 0 )
    ^ h
}

// rcx is wanted as a scratch register.
@ em_scratch_rcx Em e → v { ( em_evict e RCX ) }

// the same, all 64 bits of it
@ em_use64 Em e i v → i {
    : i h ( em_use32 e v )
    ? != v 0 { ( em_clean_sx e v ) } {}
    ^ h
}

// ── writing ─────────────────────────────────────────────────────

// The host register a new value of rd is computed in: rd's own when it has
// one, else a free one. The table still shows the old value until `wrote`.
@ em_dest Em e i rd → i {
    : i now ( em_loc e rd )
    ? & >= now 0 ! ( em_passing e now ) { ( em_pin e now ) ^ now } {}
    : i want ( vec_at [i] . e want rd )
    : i pref ? ( em_passing e want ) -1 want
    // nobody in the block wants it and every register is taken: it goes home
    // at once, through rax
    ? & < pref 0 >= ( em_next_use e rd ) 1000 { ? >= ( vec_at [i] . e own ( em_victim e ) ) 0 { ^ RAX } {} } {}
    : i h ( em_free_host e pref )
    ( em_pin e h )
    ^ h
}

// The instruction just written left in the flags whether host register h is
// zero. That holds until the next one.
@ em_flags_tell Em e i h → v { ( em_gw_set e G_FLAGS_AT ( em_here e ) ) ( em_gw_set e G_FLAGS_OF h ) }

// It was an addition of 64 bits, and its carry is the guest's.
@ em_carry_tells Em e i w i op → v {
    ? & == w 1 == op ALU_ADD { ( em_gw_set e G_CARRY_AT ( em_here e ) ) ( em_gw_set e G_CARRY_INS ( em_gw e G_INS ) ) } {}
}

@ em_wrote Em e i rd i h i f → v {
    ? == h RAX {
        ? != 0 & f F_SX { ( x64_movsxd . e o RAX RAX ) } {}
        ( x64_st . e o 1 RBP ( em_home rd ) RAX )
        ( em_put_reg e rd -1 0 0 )
        ^ v
    } {}
    ( em_put_reg e rd h | F_DIRTY f 0 )
}

// rd becomes a known constant; no code
@ em_wrote_const Em e i rd i k → v {
    ( em_put_reg e rd -1 | F_DIRTY F_CONST k )
}

// ── places the runtime may find itself at ───────────────────────

@ em_add_site Em e i off i kind i pc i credit i start i ev i link → v {
    ( vec_push [i] . e site off )
    ( vec_push [i] . e site kind )
    ( vec_push [i] . e site pc )
    ( vec_push [i] . e site credit )
    ( vec_push [i] . e site start )
    ( vec_push [i] . e site ev )
    ( vec_push [i] . e site link )
}

@ em_cur_pc Em e → i { ^ ( iv_at . . e r pc ( em_gw e G_INS ) ) }
