// src/jit/facts.nu — what is known about the values in a region.
//
// The host must not be reached however wild a guest's address is. A guest
// address is compared with the end of memory before it is used, unless what
// is known of it keeps the access inside the guard areas on both sides,
// which are 2^38 + 2^35 bytes each. Memory is at most 2^38 bytes from zero up,
// and on a system machine as many below it. Known are sets of integer
// registers, each with a bound on their values:
//
//   WORD   a sign-extended 32-bit number
//   SMALL  at most 2^34 away from zero
//   NEAR   at most 2^32 + 2^12 outside of memory, however small that is
//   SPAN   at most 2^38 + 2^34 away from zero
//   WIDE   a NEAR and a SPAN added up, or one taken from the other: at most
//          2^38 + 2^34 + 2^33 + 2^13 outside of memory
//
// A WIDE register needs no comparison. An access that did not fault shows
// that its base is NEAR: it missed memory by no more than an instruction's
// constant.
//
// Adding a constant leaves all but WORD true, however often a loop does it.
// The constant of one instruction is at most 2^11, and generated code runs
// for at most 2^20 of them before the runtime starts it afresh, with
// nothing known: together that moves each bound by at most 2^31, and the
// guard areas have room for it. So no rule may move a bound by more than 2^11
// a step. `x | x + 1` does, for one: it doubles x, and a loop would make
// anything of it.
//
// tests/facts_test.nu holds every rule here against these bounds.
//
// The sets are carried forward over the instructions and round the loops
// until they hold everywhere. At a loop's head more is taken for granted:
// what the loop's addresses are made of is assumed to be in bounds, and
// every way into the loop from outside tests it, once, in place of a test
// in every round. Where a test fails the runtime makes code that assumes
// nothing.
//
// Of the floating-point registers, whose bits are the upper half of a set,
// two things are known:
//
//   PURE_D  the value is no NaN but RISC-V's own, as a double
//   PURE_S  it is a boxed single, and none but RISC-V's own either
//
// Only such a register may carry the mark that its NaN has the host's bits.

$ `region.nu`

: i FA_WORD 0
: i FA_SMALL 1
: i FA_PURE_D 0
: i FA_PURE_S 1
: i FA_NEAR 2
: i FA_WIDE 3
: i FA_SPAN 4
: i FA_SETS 5

@ fa_has ( Vec i ) f i set i v → b { ^ | == v 0 != 0 & ( vec_at [i] f set ) ( rg_bit v ) }

// What is known of one register, a bit per set, with all that follows from
// it.
: i M_WORD 31
: i M_SMALL 18
: i M_NEAR 28
: i M_WIDE 8
: i M_SPAN 16

@ fa_all ( Vec i ) f i v → i {
    ? == v 0 { ^ M_WORD } {}
    : ~ i m 0
    : ~ i k 0
    ~ < k FA_SETS { ? != 0 & ( vec_at [i] f k ) ( rg_bit v ) { = m | m << 1 k } {} = k + k 1 }
    ^ m
}

@ fa_put ( Vec i ) f i v i m → v {
    : ~ i k 0
    ~ < k FA_SETS {
        : i old & ( vec_at [i] f k ) ~ ( rg_bit v )
        ( vec_put [i] f k ? != 0 & m << 1 k | old ( rg_bit v ) old )
        = k + k 1
    }
}

// what is known of a constant
@ fa_const i k → i {
    ? == k ( sx32 k ) { ^ M_WORD } {}
    ^ | ? & <= k 17179869184 >= k -17179869184 M_SMALL 0 ( __below k )
}

// What is known of a value from 0 up to k. Memory may be small: only what is
// below 2^32 is near it for being no larger.
@ __below i k → i { ^ ? | < k 0 >= k 274877906944 0 ? < k 4294967296 M_NEAR | M_WIDE M_SPAN }

@ __sum i a i c → i {
    ? & == a M_WORD == c M_WORD { ^ | M_SMALL M_NEAR } {}
    : i wide ? | & != 0 & a 4 != 0 & c 16 & != 0 & c 4 != 0 & a 16 M_WIDE 0
    ^ | wide ? & != 0 & a 2 != 0 & c 2 M_SPAN 0
}

@ __difference i a i c → i {
    ? & == a M_WORD == c M_WORD { ^ | M_SMALL M_NEAR } {}
    // (a kernel's address and a user's lie up to 2^39 apart: that is no SPAN)
    ^ ? & != 0 & a 4 != 0 & c 16 M_WIDE 0
}

@ __shifted i p i a i k → i {
    ? == p P_SLL { ^ ? > k 3 0 ? == a M_WORD M_SMALL ? != 0 & a 2 M_SPAN 0 } {}
    ? == p P_SRL { ^ ? >= k 33 M_WORD ? >= k 26 | ? >= k 30 M_SMALL 0 ( __below - << 1 - 64 k 1 ) 0 } {}
    ^ ? >= k 32 M_WORD ? >= k 30 | M_SMALL ? == a M_WORD M_WORD 0 ? == a M_WORD M_WORD 0
}

// What a bit by bit operation leaves true. Of two values that are not words
// it can make one twice as large.
@ __bits i a i c → i { ^ ? == & a c M_WORD M_WORD 0 }

// the same with an instruction's constant, which moves a value by its own
// size, or by that from the value's mirror image
@ __bits_const i a → i { ^ ? == a M_WORD M_WORD & a M_SMALL }

// what is known of the register an instruction writes, from what is known
// of its sources
@ __result ( Vec i ) f Ins n → i {
    : i op ( ins_op n )
    : i cl ( isa_class op )
    : i p ( isa_p1 op )
    : i a ( fa_all f ( ins_rs1 n ) )
    ? == cl CL_CONST { ^ ( fa_const . n imm ) } {}
    ? | | | | == cl CL_ALUW == cl CL_ALUWI == cl CL_MULW == cl CL_DIVW == cl CL_REMW { ^ M_WORD } {}
    ? == cl CL_LOAD { ^ ? == p 8 0 ? & == p 4 != ( isa_p2 op ) P_S | M_SMALL M_NEAR M_WORD } {}
    ? | == cl CL_FCMP == cl CL_SC { ^ M_WORD } {}
    ? | | == cl CL_FMV_XF == cl CL_AMO == cl CL_LR { ^ ? == p 4 M_WORD 0 } {}
    ? == cl CL_FCVT_IF { : i to ( isa_p2 op ) ^ ? | == to P_W == to P_WU M_WORD 0 } {}
    ? == cl CL_ALUI {
        : i k . n imm
        ? == p P_ADD {
            ? == ( ins_rs1 n ) 0 { ^ ( fa_const k ) } {}
            ? == k 0 { ^ a } {}
            ^ ? == a M_WORD | M_SMALL M_NEAR & a ~ 1
        } {}
        ? | == p P_SLT == p P_SLTU { ^ M_WORD } {}
        ? == p P_AND { ^ ? >= k 0 M_WORD ( __bits_const a ) } {}
        ? | == p P_OR == p P_XOR { ^ ( __bits_const a ) } {}
        ^ ( __shifted p a k )
    } {}
    ? == cl CL_ALU {
        : i c ( fa_all f ( ins_rs2 n ) )
        ? == p P_ADD {
            ? == ( ins_rs1 n ) 0 { ^ c } {}
            ? == ( ins_rs2 n ) 0 { ^ a } {}
            ^ ( __sum a c )
        } {}
        ? == p P_SUB { ^ ( __difference a c ) } {}
        ? | | == p P_AND == p P_OR == p P_XOR { ^ ( __bits a c ) } {}
        ? | == p P_SLT == p P_SLTU { ^ M_WORD } {}
    } {}
    ^ 0
}

// Carry the sets over one instruction.
@ fa_step ( Vec i ) f Ins n → v {
    : i cl ( isa_class ( ins_op n ) )
    : i got ( __result f n )
    ? ( rg_is_access cl ) {
        : i rs ( ins_rs1 n )
        ? != rs 0 { ( fa_put f rs | ( fa_all f rs ) M_NEAR ) } {}
    } {}
    ? != 0 & ( isa_attr ( ins_op n ) ) AT_RD {
        ? != ( ins_rd n ) H_SINK { ( fa_put f ( ins_rd n ) got ) } {}
    } {}
    ? != 0 & ( isa_attr ( ins_op n ) ) AT_FD { ( fa_put f + 32 ( ins_rd n ) ( __pure f n ) ) } {}
}

// a load or a store of the base sets
@ rg_is_access i cl → b { ^ | | | == cl CL_LOAD == cl CL_STORE == cl CL_FLOAD == cl CL_FSTORE }

// what is known of the floating-point register an instruction writes
@ __pure ( Vec i ) f Ins n → i {
    : i op ( ins_op n )
    : i cl ( isa_class op )
    // bits from elsewhere may be anything, from x0 they are zero
    ? | == cl CL_FLOAD & == cl CL_FMV_FX != ( ins_rs1 n ) 0 { ^ 0 } {}
    ? == cl CL_FSGN {
        // a copy is as good as the original, a new sign is not
        ^ ? & == ( ins_rs1 n ) ( ins_rs2 n ) == ( isa_p2 op ) P_J & ( fa_all f + 32 ( ins_rs1 n ) ) ? == ( isa_p1 op ) 8 1 2 0
    } {}
    ^ ? == ( isa_p1 op ) 8 1 2
}

// ── what a loop takes for granted ───────────────────────────────

// The registers a loop's addresses are made of, as they are where it starts:
// the ones to assume NEAR go to `near`, those to assume SMALL to `small`.
// Backward over the loop twice, so that what comes round is seen too.
@ __wanted Region r i h ( Vec i ) near ( Vec i ) small → v {
    : ~ i dn 0
    : ~ i ds 0
    : i lo ( iv_at . r first h )
    : i hi - ( iv_at . r last ( iv_at . r loop_end h ) ) 1
    : ~ i pass 0
    ~ < pass 2 {
        : ~ i k hi
        ~ >= k lo {
            : Ins n ( rg_ins r k )
            : i op ( ins_op n )
            : i cl ( isa_class op )
            : i p ( isa_p1 op )
            : i w & ( iv_at . r writes k ) RG_INTS
            : i a ( rg_bit ( ins_rs1 n ) )
            : i c ( rg_bit ( ins_rs2 n ) )
            : b in_n != 0 & w dn
            : b in_s != 0 & w ds
            = dn & dn ~ w
            = ds & ds ~ w
            : b plus & == cl CL_ALUI == p P_ADD
            ? in_n {
                ? plus { = dn | dn a } {}
                ? & == cl CL_ALU | == p P_ADD == p P_SUB { = dn | dn | a c } {}
                ? & & == cl CL_ALUI == p P_SLL <= . n imm 3 { = ds | ds a } {}
            } {}
            ? & in_s plus { = ds | ds a } {}
            ? ( rg_is_access cl ) { = dn | dn a } {}
            = k - k 1
        }
        = pass + pass 1
    }
    // at the head and wherever else the loop is entered
    : ~ i b0 h
    ~ <= b0 ( iv_at . r loop_end h ) {
        ? | == b0 h ( rg_enters r h b0 ) {
            : i live & ( iv_at . r live b0 ) RG_INTS
            ( vec_put [i] near b0 | ( iv_at near b0 ) & dn live )
            ( vec_put [i] small b0 | ( iv_at small b0 ) & ds live )
        } {}
        = b0 + b0 1
    }
}

// ── round the region ────────────────────────────────────────────

// The sets at the start of every block, FA_SETS words each.
@ region_facts Region r → ( Vec i ) {
    : i n ( rg_blocks r )
    : ( Vec i ) near ( vec_zeroed [i] n )
    : ( Vec i ) small ( vec_zeroed [i] n )
    : ~ i b0 0
    ? . r bold {
        ~ < b0 n { ? >= ( iv_at . r loop_end b0 ) 0 { ( __wanted r b0 near small ) } {} = b0 + b0 1 }
    } {}
    : ( Vec i ) in ( vec_new [i] )
    : ~ i k 0
    ~ < k * n FA_SETS { ( vec_push [i] in -1 ) = k + k 1 }
    // From outside nothing is known: at the entry, and after a call. A side
    // door tests what the other ways bring; what comes to those from outside
    // comes in at the head of the outermost loop.
    : ( Vec i ) f ( vec_zeroed [i] FA_SETS )
    : i e0 ( rg_block_at r . r entry )
    ? >= e0 0 { ( __meet in ? ( rg_late r ) ( __outermost r e0 ) e0 f near small ) } {}
    = b0 0
    ~ < b0 n {
        : i t ( iv_at . r term b0 )
        ? & | == t T_CALL == t T_ICALL >= ( iv_at . r next b0 ) 0 { ( __meet in ( iv_at . r next b0 ) f near small ) } {}
        = b0 + b0 1
    }
    : ( Vec i ) none ( vec_zeroed [i] n )
    : ~ b again T
    ~ again {
        = again F
        = b0 0
        ~ < b0 n {
            ( rg_facts_at in b0 f )
            = k ( iv_at . r first b0 )
            ~ < k ( iv_at . r last b0 ) { ( fa_step f ( rg_ins r k ) ) = k + k 1 }
            : i a ( iv_at . r taken b0 )
            : i t ( iv_at . r term b0 )
            ? >= a 0 { ? ? <= a b0 ( __meet in a f none none ) ( __meet in a f near small ) { = again T } {} } {}
            : i c ( iv_at . r next b0 )
            ? & >= c 0 | == t T_FALL == t T_BRANCH { ? ( __meet in c f near small ) { = again T } {} } {}
            = b0 + b0 1
        }
    }
    ^ in
}

// the head of the outermost loop that block b0 is in
@ __outermost Region r i b0 → i {
    : ~ i h 0
    ~ & < h b0 < ( iv_at . r loop_end h ) b0 { = h + h 1 }
    ^ h
}

@ rg_facts_at ( Vec i ) in i b0 ( Vec i ) f → v {
    : ~ i k 0
    ~ < k FA_SETS { ( vec_put [i] f k ( iv_at in + * b0 FA_SETS k ) ) = k + k 1 }
}

// One more way into a block: what does not hold on it goes, but for what
// the block takes for granted.
@ __meet ( Vec i ) in i b0 ( Vec i ) f ( Vec i ) near ( Vec i ) small → b {
    : i gn ( iv_at near b0 )
    : i gs ( iv_at small b0 )
    : ~ b changed F
    : ~ i k 0
    ~ < k FA_SETS {
        : i granted ?? k { 0 → 0 1 → gs 4 → | gn gs _ → gn }
        : i old ( iv_at in + * b0 FA_SETS k )
        : i new & old | ( vec_at [i] f k ) granted
        ? != old new { ( vec_put [i] in + * b0 FA_SETS k new ) = changed T } {}
        = k + k 1
    }
    ^ changed
}

// the registers a loop writes: all of them when it calls somebody
@ rg_loop_defs Region r i h → i {
    ? ( rg_loop_calls r h ) { ^ -2 } {}
    : ~ i m 0
    : ~ i b0 h
    ~ <= b0 ( iv_at . r loop_end h ) { = m | m ( iv_at . r def b0 ) = b0 + b0 1 }
    ^ m
}

// does a loop leave the region's code and come back?
@ rg_loop_calls Region r i h → b {
    : ~ i b0 h
    ~ <= b0 ( iv_at . r loop_end h ) {
        : i t ( iv_at . r term b0 )
        ? & >= t T_CALL <= t T_RETURN { ^ T } {}
        = b0 + b0 1
    }
    ^ F
}
