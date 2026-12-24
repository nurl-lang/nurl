// src/jit/emit.nu — a region's code, block by block.
//
// The budget is paid ahead: where a stretch of code begins, the host
// register that counts instructions is lowered by the most the stretch can
// take (Region's `cost`), and the code leaves when that does not go. A way
// through the stretch that takes less gives the difference back. So there
// is one test per loop round, call and region, and the count is exact at
// every instruction.

$ `fuse.nu`
$ `flower.nu`
$ `atomic.nu`

// Regions start at multiples of the one, loops at multiples of the other.
: i CODE_LINE 64
: i LOOP_LINE 32

// r11 counts the budget
: i BUDGET 11

@ em_credit Em e → i { ^ ( em_gw e G_CREDIT ) }

// `x` instructions back into the budget, or out of it
@ em_refund Em e i x → v { ? != x 0 { ( x64_alu_ri . e o 1 ALU_ADD BUDGET x ) } {} }

// Pay for a stretch of `cost`, `have` of it being paid already; leave to
// the runtime at pc when the budget does not cover it. `wide` writes the
// form that is long enough to be overwritten by a jump.
@ em_pay Em e i cost i have i pc b wide → v {
    : i due - cost have
    ? wide {
        ( x64_rex . e o 1 0 0 BUDGET 0 ) ( x64_b . e o 129 ) ( x64_modrr . e o ALU_SUB BUDGET ) ( x64_d . e o due )
    } {
        ? <= due 0 { ( em_refund e - 0 due ) ^ v } {}
        ( x64_alu_ri . e o 1 ALU_SUB BUDGET due )
    }
    ( em_cold_leave e ( x64_jcc . e o CC_B ) K_LIMIT pc cost )
}

// ── blocks ──────────────────────────────────────────────────────

// a jump to a block, its site noted
@ em_jump_block Em e i site i b0 → v { ( vec_push [i] . e fix site ) ( vec_push [i] . e fix b0 ) }

// The current table becomes the one block b0 starts with.
@ em_settle Em e i b0 → v {
    ( __check_facts e b0 )
    : ( Vec i ) t ? ( em_block_open e b0 ) ( em_decide e b0 ) ( vec_clone [i] ( vec_at [( Vec i )] . e maps b0 ) )
    ( em_gw_set e G_EDGE b0 )
    ( em_conform e t F )
    ( em_gw_set e G_EDGE -1 )
}

// Leave for guest address pc, every register at its place at a region's
// edge: through a jump that is turned to the code there once it exists. Where
// that was only cut off, it is as hot as this; what has never run is not.
@ em_leave_to Em e i pc → v {
    ( em_conform e ( em_canon_table ) F )
    ( em_refund e ( em_credit e ) )
    : i site ( x64_jmp . e o )
    ( x64_patch32 . e o site ( em_here e ) )
    ( em_ext_call e X_LEAVE )
    ( em_add_site e ( em_here e ) ? ( rg_unmet . e r pc ) K_LINK K_NEXT pc 0 ( em_gw e G_START ) ( vec_len [i] . e ev ) site )
}

@ em_ext_call Em e i which → v { ( vec_push [i] . e ext ( x64_call . e o ) ) ( vec_push [i] . e ext which ) }

// ── the way from a block's end ──────────────────────────────────

// Go on from block `from` to block b0 (or, when that is -1, to address pc)
// with the code written here. `have` is the credit left after the block's
// end, `after` the block whose code comes next, -1 for none. A way back pays
// for what is ahead; any other has it paid already.
@ em_edge_inline Em e i from i b0 i pc i have i after → v {
    ? < b0 0 {
        ( em_gw_set e G_CREDIT have )
        ( em_leave_to e pc )
        ^ v
    } {}
    : i cost ( iv_at . . e r cost b0 )
    ? <= b0 from { ( em_pay e cost have pc F ) } { ( em_refund e - have cost ) }
    ( em_settle e b0 )
    ? != b0 after { ( em_jump_block e ( x64_jmp . e o ) b0 ) } {}
}

// the same, taken by the conditional jump `cc`, with its code out of line
// when it needs any
@ em_edge_taken Em e i cc i from i b0 i pc i have → v {
    ? > b0 from {
        : i cost ( iv_at . . e r cost b0 )
        ? & & == have cost ! ( em_block_open e b0 ) ( em_facts_hold e b0 ) {
            ? ( em_conform_free e ( vec_at [( Vec i )] . e maps b0 ) ) { ( em_jump_block e ( x64_jcc . e o cc ) b0 ) ^ v } {}
        } {}
        ? & & == have cost ( em_block_open e b0 ) < ( iv_at . . e r loop_end b0 ) 0 {
            // the first way in, and it may ask for nothing
            : ( Vec i ) t ( em_decide e b0 )
            ? & ( em_conform_free e t ) ( em_facts_hold e b0 ) { ( em_jump_block e ( x64_jcc . e o cc ) b0 ) ^ v } {}
        } {}
    } {}
    ( vec_push [i] . e cold COLD_EDGE )
    ( vec_push [i] . e cold ( x64_jcc . e o cc ) )
    ( vec_push [i] . e cold b0 )
    ( vec_push [i] . e cold pc )
    ( vec_push [i] . e cold have )
    ( vec_push [i] . e cold ( vec_len [( Vec i )] . e edges ) )
    ( vec_push [i] . e cold from )
    // the table, and what is known
    : ( Vec i ) t ( em_table_save e )
    : ~ i k 0
    ~ < k FA_SETS { ( vec_push [i] t ( vec_at [i] . e facts k ) ) = k + k 1 }
    ( vec_push [( Vec i )] . e edges t )
}

// the condition a branch jumps on
@ em_branch_cc i p → i {
    ? == p P_EQ { ^ CC_E } {}
    ? == p P_NE { ^ CC_NE } {}
    ? == p P_LT { ^ CC_L } {}
    ? == p P_GE { ^ CC_GE } {}
    ? == p P_LTU { ^ CC_B } {}
    ^ CC_AE
}

@ em_end_branch Em e i b0 i k → v {
    : Region r . e r
    : Ins n ( rg_ins r k )
    : i a ( iv_at . r taken b0 )
    : i c ( iv_at . r next b0 )
    : i ta ( rg_target r b0 )
    : i tc ( rg_after r b0 )
    : i rs1 ( ins_rs1 n )
    : i rs2 ( ins_rs2 n )
    : i cc0 ( em_branch_cc ( isa_p1 ( ins_op n ) ) )
    // both sides ready before the flags are made
    ( em_ready_compare e rs1 rs2 )
    : i have - ( em_credit e ) 1
    ? & >= a 0 & == a ( iv_at . r loop b0 ) == b0 ( iv_at . r loop_end a ) {
        // The loop's last branch, and most often it goes round: pay for the
        // next round first, the test last. Any other way back pays when it
        // is taken.
        : i cost ( iv_at . r cost a )
        : ( Vec i ) t ( vec_at [( Vec i )] . e maps a )
        ( em_pay e cost have ( em_cur_pc e ) F )
        ( em_fix_limit e cost have )
        : i cc ( em_compare e rs1 rs2 cc0 )
        ? & ( em_conform_free e t ) ( em_facts_hold e a ) { ( em_jump_block e ( x64_jcc . e o cc ) a ) } {
            : i over ( x64_jcc . e o ^^ cc 1 )
            : ( Vec i ) before ( em_table_save e )
            ( em_settle e a )
            ( em_jump_block e ( x64_jmp . e o ) a )
            ( x64_patch32 . e o over ( em_here e ) )
            ( em_table_load e before )
        }
        // out of the loop: what was paid for the round comes back
        ( em_edge_inline e b0 c tc cost + b0 1 )
        ^ v
    } {}
    : i cc ( em_compare e rs1 rs2 cc0 )
    ( em_edge_taken e cc b0 a ta have )
    ( em_edge_inline e b0 c tc have + b0 1 )
}

// The test of a closing jump comes after the payment, so a failed payment
// leaves with the branch still to be done: its address is the branch's and
// the branch itself is part of what is given back.
@ em_fix_limit Em e i cost i have → v {
    : i n ( vec_len [i] . e cold )
    ? <= - cost have 0 { ^ v } {}
    ( vec_put [i] . e cold - n 3 + cost 1 )
}

// Bring what a comparison reads into host registers, so that the
// comparison itself writes nothing but the flags.
@ em_ready_compare Em e i rs1 i rs2 → v {
    : b word & ( em_word_like e rs1 ) ( em_word_like e rs2 )
    : b k1 & ( em_is_const e rs1 ) ( x64_fits32 ( em_const_of e rs1 ) )
    : b k2 & ( em_is_const e rs2 ) ( x64_fits32 ( em_const_of e rs2 ) )
    ? & | ! k1 k2 ! ( em_stays_home e rs1 ) { ? word { ( em_use32 e rs1 ) } { ( em_use64 e rs1 ) } } {}
    ? & ! k2 ! ( em_stays_home e rs2 ) { ? word { ( em_use32 e rs2 ) } { ( em_use64 e rs2 ) } } {}
}

// ── calls and returns ───────────────────────────────────────────

// The code after a call: the callee came back with its return address in
// rax, which must be ours. From here the region is entered like any other
// address too.
@ em_after_call Em e i b0 i c i tc → v {
    ? ( x64_fits32 tc ) { ( x64_alu_ri . e o 1 ALU_CMP RAX tc ) } {
        ( x64_push . e o RCX )
        ( x64_mov_ri . e o RCX tc 0 )
        ( x64_alu_rr . e o 1 ALU_CMP RAX RCX )
        ( x64_pop . e o RCX )
    }
    ( vec_push [i] . e ext ( x64_jcc . e o CC_NE ) ) ( vec_push [i] . e ext X_DISPATCH )
    ( em_table_load e ( em_canon_table ) )
    ? < c 0 {
        ( em_gw_set e G_CREDIT 0 )
        ( em_leave_to e tc )
        ^ v
    } {}
    ( region_entry e tc c )
    ? != c + b0 1 { ( em_jump_block e ( x64_jmp . e o ) c ) } {}
}

// A place where the region is entered from outside, at guest address pc,
// going on to block b0. Nothing is known here, so everything the block
// counts on is tested.
@ region_entry Em e i pc i b0 → v {
    ( __note_entry e pc )
    ( __way_in e pc b0 )
}

@ __note_entry Em e i pc → v {
    ( vec_push [i] . e entry pc )
    ( vec_push [i] . e entry ( em_here e ) )
    ( vec_push [i] . e entry -1 )
}

@ __way_in Em e i pc i b0 → v {
    ( em_pay e ( iv_at . . e r cost b0 ) 0 pc T )
    ( em_before_block e b0 )
    ? != ( em_gw e G_FLOATS ) 0 {
        // The interpreter knows what to do while the floating-point unit is
        // off, and marks its state dirty at the first write.
        ( x64_alu_mi . e o 0 ALU_CMP RBP * 8 H_FS 3 )
        ( em_cold_leave e ( x64_jcc . e o CC_NE ) K_STEP pc ( iv_at . . e r cost b0 ) )
    } {}
    ( __check_table e b0 )
    : ~ i k 0
    ~ < k FA_SETS { ( vec_put [i] . e facts k 0 ) = k + k 1 }
    ( em_settle e b0 )
}

// What an entry from outside at block b0 has to be told of constants: the
// table of b0 with those of all loops around it, for a loop's constant is
// taken for granted wherever ways meet in it, also after b0.
@ __granted Em e i b0 → ( Vec i ) {
    : ( Vec i ) t ( vec_clone [i] ( vec_at [( Vec i )] . e maps b0 ) )
    : ~ i h 0
    ~ < h b0 {
        ? & >= ( iv_at . . e r loop_end h ) b0 ! ( em_block_open e h ) {
            : ( Vec i ) outer ( vec_at [( Vec i )] . e maps h )
            : ~ i c 1
            ~ < c 32 {
                ? & != 0 & ( em_t_fl outer c ) F_CONST == 0 & ( em_t_fl t c ) F_CONST { ( em_t_put t c -1 F_CONST ( em_t_kv outer c ) ) } {}
                = c + c 1
            }
        } {}
        = h + h 1
    }
    ^ t
}

// An entry from outside: is what the table of block b0 says of constants, of
// words and of NaNs so? A new table says nothing yet.
@ __check_table Em e i b0 → v {
    ? ( em_block_open e b0 ) { ^ v } {}
    : ( Vec i ) t ( __granted e b0 )
    : ~ i c 1
    ~ < c 32 {
        ? != 0 & ( em_t_fl t c ) F_CONST {
            ( em_no_pins e )
            : i h ( em_use64 e c )
            : i k ( em_t_kv t c )
            ? ( x64_fits32 k ) { ( x64_alu_ri . e o 1 ALU_CMP h k ) } {
                ( x64_mov_ri . e o RAX k 1 )
                ( x64_alu_rr . e o 1 ALU_CMP h RAX )
            }
            ( __refuse e b0 CC_NE )
        } {}
        ? != 0 & ( em_t_fl t c ) F_SX {
            // its sign is to be taken from the low half: only a word's can,
            // whether anybody in the region reads it or not
            ( em_no_pins e )
            : i h ( em_use64 e c )
            ( x64_movsxd . e o RAX h )
            ( x64_alu_rr . e o 1 ALU_CMP RAX h )
            ( __refuse e b0 CC_NE )
        } {}
        = c + c 1
    }
    // What is marked F_NAN, or may be further on, must be fit for it: no NaN at
    // all will do. (That a single is boxed is seen when it is loaded.)
    : i pure_d ( em_known_at e b0 FA_PURE_D )
    : i pure_s ( em_known_at e b0 FA_PURE_S )
    ~ < c 64 {
        : i f ( em_t_fl t c )
        : b marked != 0 & f F_NAN
        ? | & marked == 0 & f F_S != 0 & pure_d ( rg_bit c ) { ( __check_nan e b0 c 1 ) } {}
        ? | & marked != 0 & f F_S != 0 & pure_s ( rg_bit c ) { ( __check_nan e b0 c 0 ) } {}
        = c + c 1
    }
}

// Is the double (w = 1) or single (0) in floating-point register c no NaN?
@ __check_nan Em e i b0 i c i w → v {
    ( em_scratch_rcx e )
    ( x64_ld . e o w RAX RBP ( em_home c ) )
    ( x64_alu_rr . e o w ALU_ADD RAX RAX )
    ( x64_mov_ri . e o RCX ? == w 1 -9007199254740992 4278190080 1 )
    ( x64_alu_rr . e o w ALU_CMP RAX RCX )
    ( __refuse e b0 CC_A )
}

// Block b0 counts on something that does not hold when cc does: the
// runtime makes code for it that counts on nothing.
@ __refuse Em e i b0 i cc → v {
    ( em_cold_leave e ( x64_jcc . e o cc ) K_CHECK ( iv_at . . e r pc ( iv_at . . e r first b0 ) ) ( iv_at . . e r cost b0 ) )
}

// The registers of which block b0 counts on a fact that is not known here.
// Bounds matter where an address is made, so only of registers somebody reads
// later. That a value is a word matters for all of them: its sign may be put
// off, and when code stops, that is asked for whoever reads it.
@ __unknown Em e i b0 i set → i {
    : i open & & ( em_known_at e b0 set ) ~ ( vec_at [i] . e facts set ) RG_INTS
    ^ ? == set FA_WORD open & open ( iv_at . . e r live b0 )
}

@ em_facts_hold Em e i b0 → b {
    ^ == 0 | | | | ( __unknown e b0 0 ) ( __unknown e b0 1 ) ( __unknown e b0 2 ) ( __unknown e b0 3 ) ( __unknown e b0 4 )
}

// Test what block b0 counts on and nobody has shown yet, each fact in a
// form no weaker.
@ __check_facts Em e i b0 → v {
    : i word ( __unknown e b0 FA_WORD )
    : i near | ( __unknown e b0 FA_NEAR ) ( __unknown e b0 FA_WIDE )
    : i small ( __unknown e b0 FA_SMALL )
    : i span ( __unknown e b0 FA_SPAN )
    : ~ i left | | | word near small span
    ~ != left 0 {
        : i x ( nurl_ctz left )
        = left & left - left 1
        ( em_no_pins e )
        : i h ( em_use64 e x )
        ? != 0 & word ( rg_bit x ) {
            // everything else follows
            ( x64_movsxd . e o RAX h )
            ( x64_alu_rr . e o 1 ALU_CMP RAX h )
            ( __refuse e b0 CC_NE )
            continue
        } {}
        ? != 0 & near ( rg_bit x ) {
            // inside the guest's memory
            ( __refuse e b0 ( em_outside e h ) )
        } {}
        ? != 0 & small ( rg_bit x ) { ( __check_width e b0 h 34 ) } {
            ? & != 0 & span ( rg_bit x ) == 0 & near ( rg_bit x ) { ( __check_width e b0 h 38 ) } {}
        }
    }
}

// h is less than 2^n away from zero when only its sign lies above bit n - 1
@ __check_width Em e i b0 i h i n → v {
    ( x64_mov . e o 1 RAX h )
    ( x64_shift_ri . e o 1 SH_SAR RAX n )
    ( x64_alu_ri . e o 1 ALU_ADD RAX 1 )
    ( x64_alu_ri . e o 1 ALU_CMP RAX 1 )
    ( __refuse e b0 CC_A )
}

@ em_end_call Em e i b0 i k → v {
    : Region r . e r
    : i tc ( rg_after r b0 )
    ( em_wrote_const e ( ins_rd ( rg_ins r k ) ) tc )
    ( __call_to e b0 ( rg_target r b0 ) tc )
}

// A call to a known address, the link register written.
@ __call_to Em e i b0 i to i tc → v {
    ( em_conform e ( em_canon_table ) F )
    ( em_refund e - ( em_credit e ) 1 )
    // until the callee has code, the call goes to a way out
    : i site ( x64_call . e o )
    ( vec_push [i] . e cold COLD_LINK )
    ( vec_push [i] . e cold site )
    ( vec_push [i] . e cold to )
    ( vec_push [i] . e cold ( em_gw e G_START ) )
    ( vec_push [i] . e cold ( vec_len [i] . e ev ) )
    ( vec_push [i] . e cold 0 ) ( vec_push [i] . e cold 0 )
    ( em_after_call e b0 ( iv_at . . e r next b0 ) tc )
}

// Will bringing the registers to a region's edge write a constant that goes
// through rax?
@ em_conform_needs_rax Em e → b {
    : ~ i v 1
    ~ < v 32 {
        ? & != 0 & ( em_fl e v ) F_CONST ! ( x64_fits32 ( em_const_of e v ) ) { ^ T } {}
        = v + v 1
    }
    ^ F
}

// JALR: a call, a return or neither
@ em_end_jalr Em e i b0 i k i kind → v {
    : Region r . e r
    : Ins n ( rg_ins r k )
    : i rs ( ins_rs1 n )
    : i rd ( ins_rd n )
    : i tc ( rg_after r b0 )
    ? & ( em_is_const e rs ) != kind T_RETURN {
        // AUIPC and JALR together are a direct jump or call that reaches far
        : i to & + ( em_const_of e rs ) . n imm -2
        ? != rd H_SINK { ( em_wrote_const e rd tc ) } {}
        ? == kind T_ICALL { ( __call_to e b0 to tc ) } { ( em_gw_set e G_CREDIT - ( em_credit e ) 1 ) ( em_leave_to e to ) }
        ^ v
    } {}
    // the target goes to rax; where moving the registers would lose it
    // there, it waits on the stack
    : i imm . n imm
    : b waits | ( em_conform_needs_rax e ) & != rd H_SINK ! ( x64_fits32 tc )
    ? ( em_is_const e rs ) { ( x64_mov_ri . e o RAX + ( em_const_of e rs ) imm 0 ) } {
        ? < ( em_loc e rs ) 0 {
            ( x64_ld . e o 1 RAX RBP ( em_home rs ) )
            ? != imm 0 { ( x64_alu_ri . e o 1 ALU_ADD RAX imm ) } {}
        } {
            ( em_clean_sx e rs )
            : i h ( em_loc e rs )
            ? == imm 0 { ( x64_mov . e o 1 RAX h ) } { ( x64_lea . e o 1 RAX h -1 0 imm ) }
        }
    }
    ? waits { ( x64_push . e o RAX ) } {}
    ? != rd H_SINK { ( em_wrote_const e rd tc ) } {}
    ( em_conform e ( em_canon_table ) ! waits )
    ( em_refund e - ( em_credit e ) 1 )
    ? waits { ( x64_pop . e o RAX ) } {}
    ? == kind T_RETURN { ( x64_ret . e o ) ^ v } {}
    ? == kind T_ICALL {
        ( em_ext_call e X_DISPATCH )
        ( em_after_call e b0 ( iv_at . r next b0 ) tc )
        ^ v
    } {}
    ( vec_push [i] . e ext ( x64_jmp . e o ) ) ( vec_push [i] . e ext X_DISPATCH )
}

// ── the region ──────────────────────────────────────────────────

@ emit_block Em e i b0 → v {
    : Region r . e r
    : i t ( iv_at . r term b0 )
    : i first ( iv_at . r first b0 )
    : i last ( iv_at . r last b0 )
    ? ( em_block_open e b0 ) {
        // only jumps back lead here: as in the loop around it, or else at a
        // region's edge
        : i around ( __loop_around e b0 )
        ( em_table_load e ? < around 0 ( em_canon_table ) ( __places e around ) )
        ( em_decide e b0 )
    } {}
    // where a loop's code lies decides how fast it runs, a fifth either way
    ? >= ( iv_at . r loop_end b0 ) 0 { ( x64_nops . e o & - 0 ( em_here e ) - LOOP_LINE 1 ) } {}
    ( vec_put [i] . e label b0 ( em_here e ) )
    // others come here with other flags
    ( em_gw_set e G_FLAGS_AT -1 )
    ( em_gw_set e G_CARRY_AT -1 )
    ( em_table_load e ( vec_at [( Vec i )] . e maps b0 ) )
    // where the enclosing loop holds each register, or else a region's edge
    : i lp ( iv_at . r loop b0 )
    : b known & >= lp 0 ! ( em_block_open e ? < lp 0 b0 lp )
    : ~ i homed 0
    : ~ i gr 0
    ~ < gr 64 {
        : i held ? known ( em_t_loc ( vec_at [( Vec i )] . e maps lp ) gr ) -1
        ( vec_put [i] . e want gr ? >= held 0 held ( em_canon_host gr ) )
        ? & & known < held 0 < gr 32 { = homed | homed ( rg_bit gr ) } {}
        = gr + gr 1
    }
    ( em_gw_set e G_HOMED homed )
    ( rg_facts_at . e known b0 . e facts )
    ( em_gw_set e G_BLOCK b0 )
    ( em_gw_set e G_SPARE ( iv_at . e spare b0 ) )
    ( em_gw_set e G_END last )
    ( em_gw_set e G_CREDIT ( iv_at . r cost b0 ) )
    : i plain ? == t T_FALL last - last 1
    : ~ i k first
    ~ < k plain {
        ( em_lower_next e k plain )
        ( em_gw_set e G_CREDIT - ( em_credit e ) 1 )
        = k + k 1
    }
    ? == t T_FALL { ( em_edge_inline e b0 ( iv_at . r next b0 ) ( rg_after r b0 ) ( em_credit e ) + b0 1 ) ^ v } {}
    ( em_begin_ins e plain )
    ? == t T_BRANCH { ( em_end_branch e b0 plain ) ^ v } {}
    ? == t T_JUMP { ( em_edge_inline e b0 ( iv_at . r taken b0 ) ( rg_target r b0 ) - ( em_credit e ) 1 + b0 1 ) ^ v } {}
    ? == t T_CALL { ( em_end_call e b0 plain ) ^ v } {}
    ? == t T_STEP {
        ( em_ext_call e X_LEAVE )
        ( em_add_site e ( em_here e ) K_STEP ( em_cur_pc e ) ( em_credit e ) ( em_gw e G_START ) ( vec_len [i] . e ev ) -1 )
        ^ v
    } {}
    ( em_end_jalr e b0 plain t )
}

// Where the loop that block h heads has the integer registers, and its
// constants. What it writes nowhere is as good at home as it was at the head;
// nothing else that its table says need be so further on in the loop.
@ __places Em e i h → ( Vec i ) {
    : ( Vec i ) t ( vec_at [( Vec i )] . e maps h )
    : i defs ( rg_loop_defs . e r h )
    : ( Vec i ) out ( vec_zeroed [i] TABLE_WORDS )
    : ~ i v 1
    ~ < v 32 {
        : i held ? >= ( em_t_loc t v ) 0 F_DIRTY 0
        : i f ? == 0 & defs ( rg_bit v ) & ( em_t_fl t v ) | F_CONST F_DIRTY held
        ( em_t_put out v ( em_t_loc t v ) f ( em_t_kv t v ) )
        = v + v 1
    }
    ^ out
}

// the innermost loop that block b0 is in and does not head, and that has its
// table; -1 for none
@ __loop_around Em e i b0 → i {
    : ~ i h - b0 1
    ~ & >= h 0 | < ( iv_at . . e r loop_end h ) b0 ( em_block_open e h ) { = h - h 1 }
    ^ h
}

@ emit_region Region r → Em {
    : Em e ( em_new r )
    : i n ( rg_blocks r )
    : i b0 ( rg_block_at r . r entry )
    ? ( rg_late r ) { ( __note_entry e . r entry ) } {
        ( region_entry e . r entry b0 )
        ? != b0 0 { ( em_jump_block e ( x64_jmp . e o ) b0 ) } {}
    }
    : ~ i k 0
    ~ < k n { ( emit_block e k ) = k + k 1 }
    ( emit_cold e )
    // jumps between blocks
    = k 0
    ~ < k ( vec_len [i] . e fix ) {
        ( x64_patch32 . e o ( iv_at . e fix k ) ( iv_at . e label ( iv_at . e fix + k 1 ) ) )
        = k + k 2
    }
    ^ e
}

// where in the list, from `k` on, the entry at pc is noted; -1 when nowhere
@ __entry_from Em e i k0 i pc → i {
    : ~ i k k0
    ~ < k ( vec_len [i] . e entry ) { ? == ( iv_at . e entry k ) pc { ^ k } {} = k + k 3 }
    ^ -1
}

// The code of an entry after everything else.
@ __side_door Em e i pc i b0 → v {
    ( em_table_load e ( em_canon_table ) )
    : i before ( vec_len [i] . e cold )
    ( __way_in e pc b0 )
    ( em_jump_block e ( x64_jmp . e o ) b0 )
    // its way out for want of budget follows at once
    : ~ i p before
    ~ < p ( vec_len [i] . e cold ) { ( emit_piece e p ) = p + p COLD_WORDS }
}

// One piece of the code nobody waits for: the entry at q of `cold`.
@ emit_piece Em e i q → v {
    : i kind ( iv_at . e cold q )
    : i site ( iv_at . e cold + q 1 )
    : i a ( iv_at . e cold + q 2 )
    : i c ( iv_at . e cold + q 3 )
    : i d ( iv_at . e cold + q 4 )
    : i f ( iv_at . e cold + q 5 )
    : i g ( iv_at . e cold + q 6 )
    ( x64_patch32 . e o site ( em_here e ) )
    ? == kind COLD_LEAVE {
        ( em_ext_call e X_LEAVE )
        ( em_add_site e ( em_here e ) a c d f g -1 )
        ^ v
    } {}
    ? == kind COLD_LINK {
        ( em_ext_call e X_LEAVE )
        ( em_add_site e ( em_here e ) K_LINK a 0 c d site )
        ^ v
    } {}
    ? == kind COLD_NAN {
        ( em_load_nan e a - 1 c )
        ( x64_patch32 . e o ( x64_jmp . e o ) d )
        ^ v
    } {}
    ? == kind COLD_PRODUCT { ( emit_product e a c f g d ) ^ v } {}
    // an edge: go on where its jump was written
    : ( Vec i ) t ( vec_clone [i] ( vec_at [( Vec i )] . e edges f ) )
    ( em_table_load e t )
    : ~ i x 0
    ~ < x FA_SETS { ( vec_put [i] . e facts x ( iv_at t + 128 x ) ) = x + x 1 }
    ( em_before_block e ? < a 0 0 a )
    ( em_edge_inline e g a c d -1 )
}

// Everything that waits in `cold`, after the rest. Finishing an edge may
// add to it.
@ emit_cold Em e → v {
    : ~ i k 0
    : ~ i q 0
    ~ < q ( vec_len [i] . e cold ) { ( emit_piece e q ) = q + q COLD_WORDS }
    // the region's own entry, when that is a side door
    ? ( rg_late . e r ) {
        : i pc . . e r entry
        : i known ( __entry_from e 3 pc )
        ? >= known 0 { ( vec_put [i] . e entry 1 ( iv_at . e entry + known 1 ) ) } {
            ( vec_put [i] . e entry 1 ( em_here e ) )
            ( __side_door e pc ( rg_block_at . e r pc ) )
        }
    } {}
    // a loop's head is entered from outside too: when the budget ran out in
    // it, or a jump the region does not know leads there
    : ~ i b0 0
    ~ < b0 ( rg_blocks . e r ) {
        : i pc ( iv_at . . e r pc ( iv_at . . e r first b0 ) )
        ? & >= ( iv_at . . e r loop_end b0 ) 0 < ( __entry_from e 0 pc ) 0 {
            ( __note_entry e pc )
            ( __side_door e pc b0 )
        } {}
        = b0 + b0 1
    }
    // where an entry goes once it is withdrawn
    ~ < k ( vec_len [i] . e entry ) {
        ( vec_put [i] . e entry + k 2 ( em_here e ) )
        ( em_table_load e ( em_canon_table ) )
        : i site ( x64_jmp . e o )
        ( x64_patch32 . e o site ( em_here e ) )
        ( em_ext_call e X_LEAVE )
        ( em_add_site e ( em_here e ) K_LINK ( iv_at . e entry k ) 0 ( em_gw e G_START ) ( vec_len [i] . e ev ) site )
        = k + k 3
    }
}
