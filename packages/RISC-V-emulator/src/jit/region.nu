// src/jit/region.nu — what one translation covers, and what is known about
// it before any code is written.
//
// A region is the control flow reachable from its entry over direct
// branches and jumps, loops and all, within a window of addresses around
// the entry. A call leaves it and comes back to it: the block after the
// call belongs to the region too. An instruction without a lowering ends
// its block; the interpreter carries it out.
//
// Guest registers are the unit of every analysis: 0 to 31 the integer ones,
// 32 to 63 the floating-point ones, so a set of them is one word.

$ `stdlib/core/vec.nu`
$ `../mem.nu`
$ `../code.nu`
$ `../decode.nu`

// how many instructions a region may hold, and how far its addresses may
// lie from the entry, in bytes
: i RG_MAX 512
: i RG_REACH 8192

// how a block ends
: i T_FALL 0  // runs into the next block
: i T_BRANCH 1  // a conditional branch
: i T_JUMP 2  // a direct jump
: i T_CALL 3  // a direct jump that links
: i T_INDIRECT 4  // JALR, neither a call nor a return
: i T_ICALL 5  // JALR that links
: i T_RETURN 6  // JALR through a link register
: i T_STEP 7  // the interpreter does the instruction at its end

: Region {
    i entry
    b bold  // may a loop take for granted what is tested on the way in?
    b halves  // do guest addresses reach below zero? On a system machine
    ( Vec i ) unmet  // where branches lead that has never run and is left out
    // instructions, in the order of their addresses
    ( Vec i ) pc
    ( Vec i ) w
    ( Vec i ) imm
    ( Vec i ) reads  // the registers each reads
    ( Vec i ) writes  // and writes
    // blocks, in the order of their addresses: first instruction, one past
    // the last, how it ends, where a taken jump and the way on lead (block
    // numbers, -1 outside the region)
    ( Vec i ) first
    ( Vec i ) last
    ( Vec i ) term
    ( Vec i ) taken
    ( Vec i ) next
    ( Vec i ) preds  // ways in: edges, and the region's entry when it is one (rg_late)
    ( Vec i ) from_lo  // the first and the last block an edge comes from
    ( Vec i ) from_hi
    // the innermost loop's head, -1 outside loops, and how deep it is
    ( Vec i ) loop
    ( Vec i ) depth
    ( Vec i ) loop_end  // for a loop's head: the loop's last block
    // sets of registers per block
    ( Vec i ) use  // read before the block writes them
    ( Vec i ) def  // written
    ( Vec i ) live  // read later, on some way from the block's start
    ( Vec i ) use64  // read as 64 bits before written
    ( Vec i ) need64  // the same on some way from the block's start
    ( Vec i ) cost  // the most instructions to the next check of the budget
}

@ region_new i from b bold b halves → Region {
    ^ @ Region {
        from bold halves ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] )
        ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] )
    }
}

inline @ iv_at ( Vec i ) v i k → i { ^ ( vec_at [i] v k ) }

@ rg_ins Region r i k → Ins { ^ @ Ins { ( iv_at . r w k ) ( iv_at . r imm k ) } }

@ rg_blocks Region r → i { ^ ( vec_len [i] . r first ) }

// ── single instructions ─────────────────────────────────────────

// Is there a lowering for this operation?
@ rg_lowered i op Ins n → b {
    : i cl ( isa_class op )
    ? <= cl CL_FENCE { ^ T } {}  // the base classes come first in the table
    ? | | | == cl CL_MUL == cl CL_MULW == cl CL_DIV == cl CL_REM { ^ T } {}
    ? | == cl CL_DIVW == cl CL_REMW { ^ T } {}
    // the interpreter's stores show on fetch at once, and so do ours
    ? == cl CL_FENCE_I { ^ T } {}
    ? | | == cl CL_LR == cl CL_SC == cl CL_AMO { ^ ( rg_lowered_atomic op n ) } {}
    ^ ( rg_lowered_fp op n )
}

// how an instruction ends its block, -1 when it does not
@ rg_ends i op Ins n → i {
    : i cl ( isa_class op )
    ? == cl CL_BRANCH { ^ T_BRANCH } {}
    ? == cl CL_JAL { ^ ? == ( ins_rd n ) H_SINK T_JUMP T_CALL } {}
    ? == cl CL_JALR {
        // ra and t0 are link registers, as the ISA's return-address hints say
        : i rd ( ins_rd n )
        : i rs ( ins_rs1 n )
        ? | == rd 1 == rd 5 { ^ T_ICALL } {}
        ^ ? & == rd H_SINK | == rs 1 == rs 5 T_RETURN T_INDIRECT
    } {}
    ^ ? ( rg_lowered op n ) -1 T_STEP
}

// the integer registers but x0, and the floating-point ones, as sets
: i RG_INTS 4294967294
: i RG_FLOATS -4294967296

inline @ rg_bit i r → i { ^ << 1 & r 63 }

// the registers an instruction reads and writes, x0 left out
@ rg_reads Ins n → i {
    : i at0 ( isa_attr ( ins_op n ) )
    : ~ i m 0
    ? != 0 & at0 AT_RS1 { = m | m ( rg_bit ( ins_rs1 n ) ) } {}
    ? != 0 & at0 AT_RS2 { = m | m ( rg_bit ( ins_rs2 n ) ) } {}
    ? != 0 & at0 AT_FS1 { = m | m ( rg_bit + 32 ( ins_rs1 n ) ) } {}
    ? != 0 & at0 AT_FS2 { = m | m ( rg_bit + 32 ( ins_rs2 n ) ) } {}
    ? != 0 & at0 AT_FS3 { = m | m ( rg_bit + 32 ( ins_rs3 n ) ) } {}
    ^ & m -2
}

@ rg_writes Ins n → i {
    : i at0 ( isa_attr ( ins_op n ) )
    ? != 0 & at0 AT_RD { ^ ? == ( ins_rd n ) H_SINK 0 ( rg_bit ( ins_rd n ) ) } {}
    ? != 0 & at0 AT_FD { ^ ( rg_bit + 32 ( ins_rd n ) ) } {}
    ^ 0
}

// Of the registers it reads, those whose upper half matters. An operation
// on words needs the low half alone, and so does a store of four bytes or
// fewer of its data.
@ rg_reads64 Ins n → i {
    : i op ( ins_op n )
    : i cl ( isa_class op )
    ? | | | | == cl CL_ALUW == cl CL_ALUWI == cl CL_MULW == cl CL_DIVW == cl CL_REMW { ^ 0 } {}
    ? & == cl CL_STORE < ( isa_p1 op ) 8 { ^ & ( rg_bit ( ins_rs1 n ) ) -2 } {}
    ^ ( rg_reads n )
}

// May code leave at instruction k, for a fault or for the interpreter? The
// ones that compute on integers never do; nor does a block's end count here.
@ rg_may_stop Region r i k → b {
    : i cl ( isa_class ( ins_op ( rg_ins r k ) ) )
    ^ ! | | == cl CL_CONST == cl CL_PCREL | & >= cl CL_ALUI <= cl CL_FENCE & >= cl CL_MUL <= cl CL_REMW
}

// Is pc where no code is generated for?
@ rg_outside Machine m i pc → b {
    ? != ( ctl m M_SYSTEM ) 0 { ^ | < pc - 0 VIEW_HALF >= pc VIEW_HALF } {}
    ^ | < pc 0 >= pc ( hg . m hart H_TOP )
}

// ── finding the region ──────────────────────────────────────────

// Find the region of `from`. With `met` it leaves out what the interpreter has
// passed by so far: that most often never runs, like the way an error takes,
// and would make the region larger and its loops harder. Behind a loop nothing
// has run because the loop is not over, and there it says nothing.
@ region_find Machine m i from b bold b met → Region {
    : Region r ( region_new from bold != ( ctl m M_SYSTEM ) 0 )
    : i base - from RG_REACH
    // per halfword of the window: 1 an instruction starts here, 2 it starts
    // a block, 4 it has been looked at
    : ( Vec u ) mark ( vec_zeroed [u] + RG_REACH 2 )
    // the first and the last that is marked
    : ~ i lo / RG_REACH 2
    : ~ i hi lo
    : ( Vec i ) todo ( vec_new [i] )
    ( vec_push [i] todo from )
    ( vec_put [u] mark lo 2 )
    : ~ i count 0
    : ~ i head 0
    // where jumps back lead, and each branch away from what has run: where
    // its stretch of code starts, the branch, and where it leads
    : ( Vec i ) back ( vec_new [i] )
    : ( Vec i ) away ( vec_new [i] )
    ~ < head ( vec_len [i] todo ) {
        : i start ( iv_at todo head )
        : ~ i pc start
        = head + head 1
        ~ T {
            : i h / - pc base 2
            ? | | < pc base >= h RG_REACH != 0 & ( __mark_at mark h ) 1 { break } {}
            // no region holds both the highest and the lowest address
            ? | ( rg_outside m pc ) < ^^ pc from 0 { break } {}
            ? >= count RG_MAX { break } {}
            : Ins n ( decode ( rg_fetch_code m pc ) )
            : i op ( ins_op n )
            ( vec_put [u] mark h # u | ( __mark_at mark h ) 1 )
            ? < h lo { = lo h } {}
            ? > h hi { = hi h } {}
            = count + count 1
            : i end ? == op 0 T_STEP ( rg_ends op n )
            : i on + pc ( ins_len n )
            ? == end -1 { = pc on continue } {}
            : i to + pc . n imm
            : b choosy & met ( code_met m pc )
            ? | == end T_BRANCH == end T_JUMP {
                ? <= to pc { ( vec_push [i] back to ) } {}
                ? & & choosy == end T_BRANCH ! ( code_met m to ) { ( vec_push [i] away start ) ( vec_push [i] away pc ) ( vec_push [i] away to ) } {}
                ( __leader m r choosy mark todo base to )
            } {}
            ? | | == end T_BRANCH == end T_CALL == end T_ICALL {
                ( __leader m r & choosy ! & == end T_BRANCH < to pc mark todo base on )
            } {}
            break
        }
        ? == head ( vec_len [i] todo ) { ( __loops_ends m r mark todo base back away ) } {}
    }
    ( __collect m r mark base lo hi )
    ( __link r )
    ( __loops r )
    ? ( rg_late r ) { : i e0 ( rg_block_at r from ) ( vec_put [i] . r preds e0 - ( iv_at . r preds e0 ) 1 ) } {}
    ( __sets r )
    ( __liveness r )
    ( __costs r )
    ^ r
}

// A loop that asks at its start whether to go on leaves by a branch that has
// not been taken yet, because the loop is not over: that way belongs to the
// region like what comes after any loop.
@ __loops_ends Machine m Region r ( Vec u ) mark ( Vec i ) todo i base ( Vec i ) back ( Vec i ) away → v {
    : ~ i k 0
    ~ < k ( vec_len [i] away ) {
        ~ to back {
            ? & <= ( iv_at away k ) to <= to ( iv_at away + k 1 ) { ( __leader m r F mark todo base ( iv_at away + k 2 ) ) } {}
        }
        = k + k 3
    }
}

@ __mark_at ( Vec u ) mark i h → i { ^ # i ( vec_at [u] mark h ) }

@ __leader Machine m Region r b choosy ( Vec u ) mark ( Vec i ) todo i base i pc → v {
    ? & choosy ! ( code_met m pc ) { ( vec_push [i] . r unmet pc ) ^ v } {}
    : i h / - pc base 2
    ? | < pc base >= h RG_REACH { ^ v } {}
    ? == 0 & ( __mark_at mark h ) 2 {
        ( vec_put [u] mark h # u | ( __mark_at mark h ) 2 )
        ( vec_push [i] todo pc )
    } {}
}

// the instruction's bytes, 0 (which is illegal) where not all of it can be
// fetched
@ rg_fetch_code Machine m i pc → i {
    : i raw ( fetch_raw m pc )
    ^ ? & & == & pc PAGE_MASK 4094 == & raw 3 3 < ( fetch_page m + pc 2 ) 0 0 raw
}

// the marked instructions as blocks, in the order of their addresses
@ __collect Machine m Region r ( Vec u ) mark i base i lo i hi → v {
    : ~ i h lo
    : ~ b open F
    : ~ i expect -1
    ~ <= h hi {
        : i f ( __mark_at mark h )
        ? == 0 & f 1 { = h + h 1 continue } {}
        : i pc + base * h 2
        : Ins n ( decode ( rg_fetch_code m pc ) )
        : i k ( vec_len [i] . r pc )
        // a leader, or a gap before it: a new block
        ? & open | != 0 & f 2 != pc expect { ( __close r k T_FALL ) = open F } {}
        ? ! open { ( vec_push [i] . r first k ) = open T } {}
        ( vec_push [i] . r pc pc )
        ( vec_push [i] . r w . n w )
        ( vec_push [i] . r imm . n imm )
        ( vec_push [i] . r reads ( rg_reads n ) )
        ( vec_push [i] . r writes ( rg_writes n ) )
        = expect + pc ( ins_len n )
        : i end ? == ( ins_op n ) 0 T_STEP ( rg_ends ( ins_op n ) n )
        ? != end -1 { ( __close r + k 1 end ) = open F } {}
        = h + h 1
    }
    ? open { ( __close r ( vec_len [i] . r pc ) T_FALL ) } {}
}

@ __close Region r i end i term → v {
    ( vec_push [i] . r last end )
    ( vec_push [i] . r term term )
    ( vec_push [i] . r taken -1 )
    ( vec_push [i] . r next -1 )
    ( vec_push [i] . r preds 0 )
    ( vec_push [i] . r from_lo RG_MAX )
    ( vec_push [i] . r from_hi -1 )
    ( vec_push [i] . r loop -1 )
    ( vec_push [i] . r depth 0 )
    ( vec_push [i] . r loop_end -1 )
}

// the block that starts at pc, -1 when none does
@ rg_block_at Region r i pc → i {
    : ~ i lo 0
    : ~ i hi - ( rg_blocks r ) 1
    ~ <= lo hi {
        : i mid / + lo hi 2
        : i p ( iv_at . r pc ( iv_at . r first mid ) )
        ? == p pc { ^ mid } {}
        ? < p pc { = lo + mid 1 } { = hi - mid 1 }
    }
    ^ -1
}

// the address a block's jump goes to, and the one after the block
@ rg_target Region r i b0 → i {
    : i k - ( iv_at . r last b0 ) 1
    ^ + ( iv_at . r pc k ) ( iv_at . r imm k )
}

@ rg_after Region r i b0 → i {
    : i k - ( iv_at . r last b0 ) 1
    ^ + ( iv_at . r pc k ) ( ins_len ( rg_ins r k ) )
}

// Does the region use the floating-point unit?
@ rg_floats Region r → b {
    ~ w . r w { ? != 0 & ( isa_attr & w 65535 ) AT_FLOAT { ^ T } {} }
    ^ F
}

@ __link Region r → v {
    // the region's own entry is a way in too
    : i e0 ( rg_block_at r . r entry )
    ? >= e0 0 { ( vec_put [i] . r preds e0 1 ) } {}
    : ~ i b0 0
    ~ < b0 ( rg_blocks r ) {
        : i t ( iv_at . r term b0 )
        ? | == t T_BRANCH == t T_JUMP { ( __edge r . r taken b0 ( rg_block_at r ( rg_target r b0 ) ) ) } {}
        ? | | | == t T_FALL == t T_BRANCH == t T_CALL == t T_ICALL { ( __edge r . r next b0 ( rg_block_at r ( rg_after r b0 ) ) ) } {}
        = b0 + b0 1
    }
}

@ __edge Region r ( Vec i ) kind i from i to → v {
    ( vec_put [i] kind from to )
    ? < to 0 { ^ v } {}
    ( vec_put [i] . r preds to + ( iv_at . r preds to ) 1 )
    ? < from ( iv_at . r from_lo to ) { ( vec_put [i] . r from_lo to from ) } {}
    ? > from ( iv_at . r from_hi to ) { ( vec_put [i] . r from_hi to from ) } {}
}

// Does the region's own entry lie in a loop that has a way in from outside,
// too? Then it is no way in like that one, which knows more, but a side door:
// what the loop takes for granted is tested there, and it is written last.
@ rg_late Region r → b {
    : i e0 ( rg_block_at r . r entry )
    ? | ! . r bold < e0 0 { ^ F } {}
    : i h ( iv_at . r loop e0 )
    ? < h 0 { ^ F } {}
    : i end ( iv_at . r loop_end h )
    : ~ i b0 0
    ~ < b0 ( rg_blocks r ) {
        ? & | < b0 h > b0 end <= ( iv_at . r term b0 ) T_JUMP {
            : i a ( iv_at . r taken b0 )
            : i c ( iv_at . r next b0 )
            ? | & >= a h <= a end & >= c h <= c end { ^ T } {}
        } {}
        = b0 + b0 1
    }
    ^ F
}

// Is there a way into block b0, one of the loop headed by h, from outside
// the loop?
@ rg_enters Region r i h i b0 → b {
    ? == ( iv_at . r pc ( iv_at . r first b0 ) ) . r entry { ^ T } {}
    ^ | < ( iv_at . r from_lo b0 ) h > ( iv_at . r from_hi b0 ) ( iv_at . r loop_end h )
}

// ── loops ───────────────────────────────────────────────────────
// A jump back, to an address not after its own, closes a loop: every block
// between the two. Compilers lay loops out that way, and where one does not
// the only harm is a worse choice of registers.

@ __loops Region r → v {
    : i n ( rg_blocks r )
    : ~ i b0 0
    ~ < b0 n {
        : i t ( iv_at . r taken b0 )
        ? & >= t 0 <= t b0 { ? > b0 ( iv_at . r loop_end t ) { ( vec_put [i] . r loop_end t b0 ) } {} } {}
        = b0 + b0 1
    }
    : ~ i h 0
    ~ < h n {
        : i e ( iv_at . r loop_end h )
        // heads come in the order of their addresses, so an inner loop's
        // comes after the outer one's and is the one that stays
        : ~ i k h
        ~ <= k e { ( vec_put [i] . r loop k h ) ( vec_put [i] . r depth k + ( iv_at . r depth k ) 1 ) = k + k 1 }
        = h + h 1
    }
}

// ── sets ────────────────────────────────────────────────────────

@ __sets Region r → v {
    : i n ( rg_blocks r )
    : ~ i b0 0
    ~ < b0 n {
        : ~ i use 0
        : ~ i def 0
        : ~ i wide 0
        : ~ i k ( iv_at . r first b0 )
        ~ < k ( iv_at . r last b0 ) {
            : Ins x ( rg_ins r k )
            = use | use & ( iv_at . r reads k ) ~ def
            = wide | wide & ( rg_reads64 x ) ~ def
            = def | def ( iv_at . r writes k )
            = k + k 1
        }
        ( vec_push [i] . r use use )
        ( vec_push [i] . r def def )
        ( vec_push [i] . r use64 wide )
        ( vec_push [i] . r live use )
        ( vec_push [i] . r need64 wide )
        ( vec_push [i] . r cost 0 )
        = b0 + b0 1
    }
}

// Backward over the blocks until nothing changes. Where the region is left
// every register may be read, all of it.
@ __liveness Region r → v {
    : i n ( rg_blocks r )
    : ~ b again T
    ~ again {
        = again F
        : ~ i b0 - n 1
        ~ >= b0 0 {
            : i t ( iv_at . r term b0 )
            : i a ( iv_at . r taken b0 )
            : i c ( iv_at . r next b0 )
            : b leaves | | >= t T_CALL & == a -1 | == t T_BRANCH == t T_JUMP & == c -1 | == t T_FALL == t T_BRANCH
            : ~ i out ? leaves -2 0
            : ~ i wide out
            ? & ! leaves >= a 0 { = out | out ( iv_at . r live a ) = wide | wide ( iv_at . r need64 a ) } {}
            ? & ! leaves >= c 0 { = out | out ( iv_at . r live c ) = wide | wide ( iv_at . r need64 c ) } {}
            : i keep ~ ( iv_at . r def b0 )
            : i li | ( iv_at . r use b0 ) & out keep
            : i wi | ( iv_at . r use64 b0 ) & wide keep
            ? | != li ( iv_at . r live b0 ) != wi ( iv_at . r need64 b0 ) {
                ( vec_put [i] . r live b0 li ) ( vec_put [i] . r need64 b0 wi )
                = again T
            } {}
            = b0 - b0 1
        }
    }
}

// The most instructions a run can take from a block's start to the next
// check of the budget: a jump back, a call, or the region's edge.
@ __costs Region r → v {
    : ~ i b0 - ( rg_blocks r ) 1
    ~ >= b0 0 {
        : i a ( iv_at . r taken b0 )
        : i c ( iv_at . r next b0 )
        : i t ( iv_at . r term b0 )
        : ~ i far 0
        ? > a b0 { = far ( iv_at . r cost a ) } {}
        ? & | == t T_FALL == t T_BRANCH > c b0 { ? > ( iv_at . r cost c ) far { = far ( iv_at . r cost c ) } {} } {}
        // the instruction a T_STEP block ends with is the interpreter's
        : i own - ( iv_at . r last b0 ) ( iv_at . r first b0 )
        ( vec_put [i] . r cost b0 + far ? == t T_STEP - own 1 own )
        = b0 - b0 1
    }
}

// Was pc left out because it has never run?
@ rg_unmet Region r i pc → b {
    ~ x . r unmet { ? == x pc { ^ T } {} }
    ^ F
}
