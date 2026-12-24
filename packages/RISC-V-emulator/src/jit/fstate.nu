// src/jit/fstate.nu — floating-point registers while code is written.
//
// A guest floating-point register is 64 bits. In a host register its value
// stands in one of two forms: all 64 bits, or (F_S) the low 32 alone, the
// rest being the ones that box a single. A value read as a single must be
// boxed; one that is not is a NaN, and the interpreter does the instruction.
//
// The host's arithmetic gives a NaN other bits than RISC-V's one NaN. The
// difference shows only where somebody looks at the bits, so a result keeps
// the mark F_NAN until then: until it is stored, moved to an integer
// register, or goes home.
//
// xmm0 and xmm1 are scratch, the other fourteen hold guest registers.

$ `state.nu`

: i XMM_FIRST 2
: i XMMS 65532  // their set

// constants in the hart block, sixteen bytes each: the sign of a double, all
// but the sign, the same for a single, the box, the NaNs
: i C_SIGN 256
: i C_ABS 258
: i C_SIGN_S 260
: i C_ABS_S 262
: i C_BOX 264
: i C_NAN 266
: i C_NAN_S 268

@ em_fp_constants Hart h → v {
    ( hs h C_SIGN << 1 63 )
    ( hs h C_ABS 9223372036854775807 )
    ( hs h C_SIGN_S 2147483648 )
    ( hs h C_ABS_S 2147483647 )
    ( hs h C_BOX -4294967296 )
    ( hs h C_NAN 9221120237041090560 )
    ( hs h C_NAN_S 2143289344 )
}

// ps-form logic with a constant (FOP_AND, FOP_OR, FOP_XOR)
@ x_const Em e i opc i x i word → v { ( x64_rm . e o 0 0 1 opc x RBP -1 0 * 8 word 0 ) }

// ps-form logic with a register
@ x_logic Em e i opc i x i y → v { ( x64_rr . e o 0 0 1 opc x y 0 ) }

@ em_pin_x Em e i h → v { ( em_gw_set e G_PIN_X | ( em_gw e G_PIN_X ) << 1 h ) }

// ── going home ──────────────────────────────────────────────────

// A NaN becomes the NaN. The code for that is out of the way.
@ em_clean_nan Em e i r → v {
    : i f ( em_fl e r )
    ? == 0 & f F_NAN { ^ v } {}
    : i h ( em_loc e r )
    : b single != 0 & f F_S
    ( x64_rr . e o ? single 0 102 0 1 FOP_UCOMI h h 0 )
    : i site ( x64_jcc . e o CC_P )
    ( vec_push [i] . e cold COLD_NAN ) ( vec_push [i] . e cold site ) ( vec_push [i] . e cold h ) ( vec_push [i] . e cold ? single 1 0 )
    ( vec_push [i] . e cold ( em_here e ) ) ( vec_push [i] . e cold 0 ) ( vec_push [i] . e cold 0 )
    ( em_put_reg e r h & f ~ F_NAN 0 )
}

@ em_spill_x Em e i r → v {
    ? == 0 & ( em_fl e r ) F_DIRTY { ^ v } {}
    ( em_clean_nan e r )
    : i h ( em_loc e r )
    ? != 0 & ( em_fl e r ) F_S { ( x_const e FOP_OR h C_BOX ) } {}
    ( x64_stsd . e o RBP ( em_home r ) h )
    ( em_put_reg e r h & ( em_fl e r ) ~ F_DIRTY 0 )
}

// ── reading ─────────────────────────────────────────────────────

@ em_free_x Em e i pref → i {
    ? >= pref XMM_FIRST { ? & == ( em_owner e 32 pref ) -1 == 0 & >> ( em_gw e G_PIN_X ) pref 1 { ^ pref } {} } {}
    : ~ i best -1
    : ~ i far -1000000
    : ~ i h XMM_FIRST
    ~ < h 16 {
        ? == 0 & >> ( em_gw e G_PIN_X ) h 1 {
            : i r ( em_owner e 32 h )
            ? == r -1 { ^ h } {}
            : ~ i d * 2 ( em_next_use e r )
            ? == 0 & ( em_fl e r ) F_DIRTY { = d + d 1 } {}
            ? & == ( vec_at [i] . e want r ) h >= d 2000 { = d - d 900 } {}
            ? > d far { = far d = best h } {}
        } {}
        = h + h 1
    }
    : i r ( em_owner e 32 best )
    ? ! ( em_dies e r ) { ( em_spill_x e r ) } {}
    ( em_put_reg e r -1 0 0 )
    ^ best
}

// The host register that holds r, all 64 bits of it; pinned.
@ em_use_d Em e i r → i {
    : i now ( em_loc e r )
    ? < now 0 {
        : i h ( em_free_x e ( vec_at [i] . e want r ) )
        ( em_pin_x e h )
        ( x64_ldsd . e o h RBP ( em_home r ) )
        ( em_put_reg e r h 0 0 )
        ^ h
    } {}
    ( em_pin_x e now )
    ( em_whole_x e r )
    ^ now
}

// out of the short form
@ em_whole_x Em e i r → v {
    ? == 0 & ( em_fl e r ) F_S { ^ v } {}
    ( em_clean_nan e r )
    : i h ( em_loc e r )
    ( x_const e FOP_OR h C_BOX )
    ( em_put_reg e r h & ( em_fl e r ) ~ F_S 0 )
}

// The host register that holds r as a single; pinned. Where r is not one,
// the code leaves for the interpreter.
@ em_use_s Em e i r → i {
    : i now ( em_loc e r )
    ? < now 0 {
        : i h ( em_free_x e ( vec_at [i] . e want r ) )
        ( em_pin_x e h )
        ( em_load_single e r h )
        ^ h
    } {}
    ( em_pin_x e now )
    ( em_single_x e r )
    ^ now
}

@ em_load_single Em e i r i h → v {
    ( x64_alu_mi . e o 0 ALU_CMP RBP + ( em_home r ) 4 -1 )
    ( em_not_boxed e ( x64_jcc . e o CC_NE ) )
    ( x64_rm . e o 243 0 1 16 h RBP -1 0 ( em_home r ) 0 )
    ( em_put_reg e r h F_S 0 )
}

// into the short form; rax is lost
@ em_single_x Em e i r → v {
    ? != 0 & ( em_fl e r ) F_S { ^ v } {}
    ( em_clean_nan e r )
    : i h ( em_loc e r )
    ( x64_movq_gx . e o RAX h )
    ( x64_shift_ri . e o 1 SH_SAR RAX 32 )
    ( x64_alu_ri . e o 0 ALU_CMP RAX -1 )
    ( em_not_boxed e ( x64_jcc . e o CC_NE ) )
    ( em_put_reg e r h | ( em_fl e r ) F_S 0 )
}

// Leave with the instruction being lowered still to be done, or on the way
// to another block with that block's first one.
@ em_not_boxed Em e i site → v {
    : i edge ( em_gw e G_EDGE )
    ? >= edge 0 { ( em_cold_leave e site K_STEP ( iv_at . . e r pc ( iv_at . . e r first edge ) ) ( iv_at . . e r cost edge ) ) } { ( em_cold_step e site ) }
}

@ em_use_x Em e i r i size → i { ^ ? == size 8 ( em_use_d e r ) ( em_use_s e r ) }

// ── writing ─────────────────────────────────────────────────────

@ em_dest_x Em e i rd → i {
    : i now ( em_loc e rd )
    : i h ? >= now 0 now ( em_free_x e ( vec_at [i] . e want rd ) )
    ( em_pin_x e h )
    ^ h
}

// h holds rd's new value, of `size` bytes; `f` is F_NAN or nothing
@ em_wrote_x Em e i rd i h i size i f → v { ( em_put_reg e rd h | | F_DIRTY f ? == size 4 F_S 0 0 ) }

// ── between blocks ──────────────────────────────────────────────

// Does r already stand as table t wants it?
@ em_same_x Em e ( Vec i ) t i r → b {
    : i tf ( em_t_fl t r )
    : i f ( em_fl e r )
    ? & != 0 & f F_DIRTY == 0 & tf F_DIRTY { ^ F } {}
    ? < ( em_t_loc t r ) 0 { ^ T } {}
    ? != ( em_loc e r ) ( em_t_loc t r ) { ^ F } {}
    ^ & == & f F_S & tf F_S | == 0 & f F_NAN != 0 & tf F_NAN
}

// Table t is to serve every way into block b0: the mark F_NAN stays only
// where each brings a register that may carry it.
@ em_pure_only Em e i b0 ( Vec i ) t → v {
    : ~ i r 32
    ~ < r 64 {
        : i f ( em_t_fl t r )
        ? & != 0 & f F_NAN == 0 & ( em_known_at e b0 ? != 0 & f F_S FA_PURE_S FA_PURE_D ) ( rg_bit r ) { ( em_t_put t r ( em_t_loc t r ) & f ~ F_NAN 0 ) } {}
        = r + r 1
    }
}

// The part of `conform` for registers 32 to 63. Loses rax and the flags.
@ em_conform_x Em e ( Vec i ) t → v {
    : ~ i r 32
    ~ & < r 64 == ( iv_at . e table r ) ( iv_at t r ) { = r + r 1 }
    ? == r 64 { ^ v } {}
    = r 32
    ~ < r 64 {
        : i tf ( em_t_fl t r )
        ? & != 0 & ( em_fl e r ) F_DIRTY == 0 & tf F_DIRTY { ( em_spill_x e r ) } {}
        ? >= ( em_loc e r ) 0 {
            ? < ( em_t_loc t r ) 0 { ( em_put_reg e r -1 0 0 ) } {
                ? == 0 & tf F_NAN { ( em_clean_nan e r ) } {}
                ? != 0 & tf F_S { ( em_single_x e r ) } { ( em_whole_x e r ) }
            }
        } {}
        = r + r 1
    }
    : ~ b more T
    ~ more {
        = more F
        : ~ i stuck -1
        = r 32
        ~ < r 64 {
            : i to ( em_t_loc t r )
            : i now ( em_loc e r )
            ? & & >= to 0 >= now 0 != now to {
                ? == ( em_owner e 32 to ) -1 {
                    ( x64_movaps . e o to now )
                    ( em_put_reg e r to ( em_fl e r ) 0 )
                    = more T
                } { = stuck r }
            } {}
            = r + r 1
        }
        ? & ! more >= stuck 0 {
            // a cycle: two of them change places
            : i to ( em_t_loc t stuck )
            : i now ( em_loc e stuck )
            : i other ( em_owner e 32 to )
            : i of ( em_fl e other )
            ( x64_movaps . e o 0 to )
            ( x64_movaps . e o to now )
            ( x64_movaps . e o now 0 )
            ( em_put_reg e stuck to ( em_fl e stuck ) 0 )
            ( em_put_reg e other now of 0 )
            = more T
        } {}
    }
    = r 32
    ~ < r 64 {
        : i to ( em_t_loc t r )
        ? & >= to 0 < ( em_loc e r ) 0 {
            ? != 0 & ( em_t_fl t r ) F_S { ( em_load_single e r to ) } {
                ( x64_ldsd . e o to RBP ( em_home r ) )
                ( em_put_reg e r to 0 0 )
            }
        } {}
        = r + r 1
    }
}

// ── loops ───────────────────────────────────────────────────────

// the registers an instruction reads or writes as `size` bytes; one that
// takes a register's low half whatever it holds counts for neither
@ em_forms Ins n i size → i {
    : i op ( ins_op n )
    : i cl ( isa_class op )
    ? | < cl CL_FLOAD > cl CL_FCVT_FF { ^ 0 } {}
    : i p ( isa_p1 op )
    : i in ? == cl CL_FCVT_FF - 12 p p
    : ~ i m 0
    ? & == in size ! & == p 4 | == cl CL_FSTORE == cl CL_FMV_XF { = m & ( rg_reads n ) RG_FLOATS } {}
    ? == p size { = m | m & ( rg_writes n ) RG_FLOATS } {}
    ^ m
}

// Give the floating-point registers a loop uses most a host register all
// the way round, each in the form the loop has it in. One it has in both
// goes home every time.
@ em_loop_table_x Em e i h ( Vec i ) w ( Vec i ) t → v {
    : Region r . e r
    ? ( rg_loop_calls r h ) { ^ v } {}
    : i defs ( rg_loop_defs r h )
    : ~ i as_d 0
    : ~ i as_s 0
    : ~ i k ( iv_at . r first h )
    : i end ( iv_at . r last ( iv_at . r loop_end h ) )
    ~ < k end {
        : Ins n ( rg_ins r k )
        = as_d | as_d ( em_forms n 8 )
        = as_s | as_s ( em_forms n 4 )
        = k + k 1
    }
    : ~ i chosen 0
    : ~ i taken 0
    : ~ i n XMM_FIRST
    ~ < n 16 {
        : ~ i best 0
        = k 32
        ~ < k 64 {
            ? & & > ( iv_at w k ) ( iv_at w best ) == 0 & chosen ( rg_bit k ) == 0 & & as_d as_s ( rg_bit k ) { = best k } {}
            = k + k 1
        }
        ? == best 0 { break } {}
        = chosen | chosen ( rg_bit best )
        ? >= ( em_loc e best ) 0 { = taken | taken << 1 ( em_loc e best ) } {}
        = n + n 1
    }
    = k 32
    ~ < k 64 {
        ? != 0 & chosen ( rg_bit k ) {
            : ~ i to ( em_loc e k )
            ? < to 0 { = to ( nurl_ctz & XMMS ~ taken ) = taken | taken << 1 to } {}
            : i mine & ( em_fl e k ) | F_DIRTY F_NAN
            ( em_t_put t k to | ? != 0 & defs ( rg_bit k ) | F_DIRTY F_NAN mine ? != 0 & as_s ( rg_bit k ) F_S 0 0 )
        } {}
        = k + k 1
    }
}
