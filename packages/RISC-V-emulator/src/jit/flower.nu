// src/jit/flower.nu — one guest instruction to host code: floating point.
//
// Generated code runs only while the dynamic rounding mode is to nearest,
// even, and the host rounds that way too. The host's exception flags are
// sticky as the guest's are; the runtime carries them over when somebody
// may ask.

$ `fstate.nu`
$ `lower.nu`

// Is there a lowering for this floating-point instruction?
@ rg_lowered_fp i op Ins n → b {
    : i cl ( isa_class op )
    ? | < cl CL_FLOAD > cl CL_FCVT_FF { ^ F } {}
    ? == cl CL_FCLASS { ^ F } {}
    ? == 0 & ( isa_attr op ) AT_RM { ^ T } {}
    : i rm ( ins_rm n )
    ? == cl CL_FCVT_IF { ^ | | == rm 0 == rm 1 == rm 7 } {}
    ^ | == rm 0 == rm 7
}

// the VEX prefix of a scalar instruction, and the other one's byte
@ __pp i size → i { ^ ? == size 8 3 2 }

@ __pfx i size → i { ^ ? == size 8 242 243 }

@ em_lower_fp Em e Ins n → v {
    : i op ( ins_op n )
    : i cl ( isa_class op )
    : i p1 ( isa_p1 op )
    : i p2 ( isa_p2 op )
    : i fd + 32 ( ins_rd n )
    : i fa + 32 ( ins_rs1 n )
    : i fb + 32 ( ins_rs2 n )
    ? == cl CL_FLOAD { ( __fload e fd ( ins_rs1 n ) . n imm p1 ) ^ v } {}
    ? == cl CL_FSTORE { ( __fstore e ( ins_rs1 n ) fb . n imm p1 ) ^ v } {}
    ? == cl CL_FOP {
        : i a ( em_use_x e fa p1 )
        : i c ( em_use_x e fb p1 )
        : i d ( em_dest_x e fd )
        : i opc ? == p2 P_ADD FOP_ADD ? == p2 P_SUB FOP_SUB ? == p2 P_MUL FOP_MUL FOP_DIV
        ( x64_vop . e o ( __pp p1 ) opc d a c )
        ( em_wrote_x e fd d p1 F_NAN )
        ^ v
    } {}
    ? == cl CL_FMA { ( __fma e n fd fa fb p1 p2 ) ^ v } {}
    ? == cl CL_FSQRT {
        : i a ( em_use_x e fa p1 )
        : i d ( em_dest_x e fd )
        ( x64_vop . e o ( __pp p1 ) FOP_SQRT d a a )
        ( em_wrote_x e fd d p1 F_NAN )
        ^ v
    } {}
    ? == cl CL_FSGN { ( __fsgn e fd fa fb p1 p2 ) ^ v } {}
    ? == cl CL_FMINMAX { ( __fminmax e fd fa fb p1 == p2 P_FMIN ) ^ v } {}
    ? == cl CL_FCMP { ( __fcmp e ( ins_rd n ) fa fb p1 p2 ) ^ v } {}
    ? == cl CL_FCVT_IF { ( __to_int e ( ins_rd n ) fa p1 p2 == ( ins_rm n ) 1 ) ^ v } {}
    ? == cl CL_FCVT_FI { ( __from_int e fd ( ins_rs1 n ) p1 p2 ) ^ v } {}
    ? == cl CL_FCVT_FF {
        : i a ( em_use_x e fa - 12 p1 )
        : i d ( em_dest_x e fd )
        ( x64_vop . e o ( __pp - 12 p1 ) FOP_CVT d a a )
        ( em_wrote_x e fd d p1 F_NAN )
        ^ v
    } {}
    ? == cl CL_FMV_XF { ( __bits_out e ( ins_rd n ) fa p1 ) ^ v } {}
    ( __bits_in e fd ( ins_rs1 n ) p1 )
}

// ── memory ──────────────────────────────────────────────────────

@ __fload Em e i fd i rs i imm i size → v {
    ( em_address e rs imm )
    : i d ( em_dest_x e fd )
    ( em_may_fault e )
    ( em_mem e ( __pfx size ) 0 1 16 d 0 )
    ( em_wrote_x e fd d size 0 )
}

@ __fstore Em e i rs i fb i imm i size → v {
    ? == size 4 {
        // the low half, whatever the register holds
        : i now ( em_loc e fb )
        ? >= now 0 { ( em_pin_x e now ) ( em_clean_nan e fb ) } { ( em_use_d e fb ) }
    } { ( em_use_d e fb ) ( em_clean_nan e fb ) }
    ( em_address e rs imm )
    ( em_may_fault e )
    ( em_mem e ( __pfx size ) 0 1 17 ( em_loc e fb ) 0 )
}

// ── arithmetic ──────────────────────────────────────────────────

@ __fma Em e Ins n i fd i fa i fb i size i p2 → v {
    : i a ( em_use_x e fa size )
    : i c ( em_use_x e fb size )
    : i fz + 32 ( ins_rs3 n )
    : i z ( em_use_x e fz size )
    : i w ? == size 8 1 0
    : i opc ? == p2 P_MADD FMA_ADD ? == p2 P_MSUB FMA_SUB ? == p2 P_NMSUB FMA_NADD FMA_NSUB
    // The host adds into a register of its own. That is the result's, unless
    // a factor is there.
    : b apart | == fd fa == fd fb
    : i d ? apart 0 ( em_dest_x e fd )
    ( x64_movaps . e o d z )
    ( x64_fma231 . e o w opc d a c )
    // Infinity times zero is invalid in RISC-V whatever is added; the host
    // says nothing when that is a quiet NaN. So a NaN is looked into.
    ( x64_rr . e o ? == w 1 102 0 0 1 FOP_UCOMI d d 0 )
    ( em_cold_product e ( x64_jcc . e o CC_P ) d a c w )
    ? apart {
        : i to ( em_dest_x e fd )
        ( x64_movaps . e o to 0 )
        ( em_wrote_x e fd to size 0 )
        ^ v
    } {}
    ( em_wrote_x e fd d size 0 )
}

@ em_cold_product Em e i site i d i a i c i w → v {
    ( vec_push [i] . e cold COLD_PRODUCT )
    ( vec_push [i] . e cold site )
    ( vec_push [i] . e cold d )
    ( vec_push [i] . e cold a )
    ( vec_push [i] . e cold ( em_here e ) )
    ( vec_push [i] . e cold c )
    ( vec_push [i] . e cold w )
}

// Out of the way: a fused product is a NaN. The product alone says whether
// it was invalid; when it is a number its flags are not wanted. The result
// is RISC-V's NaN.
@ emit_product Em e i d i a i c i w i back → v {
    : i pp ? == w 1 3 2
    ( x64_rm . e o 0 0 1 174 3 RBP -1 0 * 8 H_MXCSR 0 )  // stmxcsr
    ( x64_vop . e o pp FOP_MUL 1 a c )
    ( x64_rr . e o ? == w 1 102 0 0 1 FOP_UCOMI 1 1 0 )
    : i keep ( x64_jcc . e o CC_P )
    ( x64_rm . e o 0 0 1 174 2 RBP -1 0 * 8 H_MXCSR 0 )  // ldmxcsr
    ( x64_patch32 . e o keep ( em_here e ) )
    ( em_load_nan e d w )
    ( x64_patch32 . e o ( x64_jmp . e o ) back )
}

@ em_load_nan Em e i x i w → v {
    ? == w 1 { ( x64_ldsd . e o x RBP * 8 C_NAN ) } { ( x64_rm . e o 243 0 1 16 x RBP -1 0 * 8 C_NAN_S 0 ) }
}

@ __fminmax Em e i fd i fa i fb i size b low → v {
    : i a ( em_use_x e fa size )
    : i c ( em_use_x e fb size )
    ( x64_rr . e o ? == size 8 102 0 0 1 FOP_UCOMI a c 0 )
    ( em_cold_step e ( x64_jcc . e o CC_P ) )
    // The host gives the second operand when both are zeros. Both ways
    // round, the results differ only in the sign: -0 is the lesser.
    : i opc ? low FOP_MIN FOP_MAX
    ( x64_vop . e o ( __pp size ) opc 0 a c )
    ( x64_vop . e o ( __pp size ) opc 1 c a )
    : i d ( em_dest_x e fd )
    ( x64_vop . e o 0 ? low FOP_OR FOP_AND d 0 1 )
    ( em_wrote_x e fd d size 0 )
}

// Sign injection: the magnitude of one, the sign of the other. It works on
// bits, so both must have the right ones.
@ __fsgn Em e i fd i fa i fb i size i p2 → v {
    : i sign ? == size 8 C_SIGN C_SIGN_S
    : i abs ? == size 8 C_ABS C_ABS_S
    : i a ( em_use_x e fa size )
    ? & == fa fb == p2 P_J {
        // fmv; a NaN stays as it is until somebody looks
        ? == fd fa { ^ v } {}
        : i f & ( em_fl e fa ) F_NAN
        : i d ( em_dest_x e fd )
        ( x64_movaps . e o d a )
        ( em_wrote_x e fd d size f )
        ^ v
    } {}
    ( em_clean_nan e fa )
    ? == fa fb {
        // fneg, fabs
        : i d ( em_dest_x e fd )
        ( x64_movaps . e o d a )
        ? == p2 P_JN { ( x_const e FOP_XOR d sign ) } { ( x_const e FOP_AND d abs ) }
        ( em_wrote_x e fd d size 0 )
        ^ v
    } {}
    : i c ( em_use_x e fb size )
    ( em_clean_nan e fb )
    ( x64_movaps . e o 0 c )
    ? == p2 P_JN { ( x_const e FOP_XOR 0 sign ) } {}
    ( x_const e FOP_AND 0 sign )
    ? == p2 P_JX { ( x_logic e FOP_XOR 0 a ) } {
        ( x64_movaps . e o 1 a )
        ( x_const e FOP_AND 1 abs )
        ( x_logic e FOP_OR 0 1 )
    }
    : i d ( em_dest_x e fd )
    ( x64_movaps . e o d 0 )
    ( em_wrote_x e fd d size 0 )
}

@ __fcmp Em e i rd i fa i fb i size i p2 → v {
    : i a ( em_use_x e fa size )
    : i c ( em_use_x e fb size )
    : i pfx ? == size 8 102 0
    ? == p2 P_FEQ {
        // equal, and neither a NaN
        ( em_scratch_rcx e )
        ( x64_rr . e o pfx 0 1 FOP_UCOMI a c 0 )
        ( x64_setcc . e o CC_NP RAX )
        ( x64_setcc . e o CC_E RCX )
        ( x64_alu_rr . e o 0 ALU_AND RAX RCX )
        ? != rd H_SINK { ( em_set_from_rax e rd ) } {}
        ^ v
    } {}
    // the other way round, so that a NaN reads as "not above"
    ( x64_rr . e o pfx 0 1 FOP_COMI c a 0 )
    ? == rd H_SINK { ^ v } {}
    ( em_set_flag e rd ? == p2 P_FLT CC_A CC_AE )
}

// ── conversions ─────────────────────────────────────────────────

@ __to_int Em e i rd i fa i size i p2 b cut → v {
    : i a ( em_use_x e fa size )
    : b wide | == p2 P_L == p2 P_LU
    ? | == p2 P_WU == p2 P_LU {
        // From zero up to the end of the range, by the number's own bits;
        // anything else is the interpreter's. Within it the signed 64-bit
        // conversion is right.
        ( em_clean_nan e fa )
        ? == size 8 { ( x64_movq_gx . e o RAX a ) ( x64_shift_ri . e o 1 SH_SHR RAX 32 ) } { ( x64_movd_gx . e o RAX a ) }
        : i top ? == size 8 ? wide 1138753536 1106247680 ? wide 1593835520 1333788672
        // rounding up may reach the end: stop one step before
        ( x64_alu_ri . e o 0 ALU_CMP RAX ? cut top - top ? == size 8 1 256 )
        ( em_cold_step e ( x64_jcc . e o CC_AE ) )
        ( x64_rr . e o ( __pfx size ) 1 1 ? cut 44 45 RAX a 0 )
    } {
        // out of range and NaN give the most negative number
        ( x64_rr . e o ( __pfx size ) ? wide 1 0 1 ? cut 44 45 RAX a 0 )
        ( x64_alu_ri . e o ? wide 1 0 ALU_CMP RAX 1 )
        ( em_cold_step e ( x64_jcc . e o CC_O ) )
    }
    ? == rd H_SINK { ^ v } {}
    : i d ( em_dest e rd )
    ( x64_mov . e o ? wide 1 0 d RAX )
    ( em_wrote e rd d ? wide 0 F_SX )
}

@ __from_int Em e i fd i rs i size i p2 → v {
    : b wide | == p2 P_L == p2 P_LU
    ? == rs 0 {
        : i d ( em_dest_x e fd )
        ( x_logic e FOP_XOR d d )
        ( em_wrote_x e fd d size 0 )
        ^ v
    } {}
    : ~ i from ? wide ( em_use64 e rs ) ( em_use32 e rs )
    ? == p2 P_LU {
        ( x64_test_rr . e o 1 from from )
        ( em_cold_step e ( x64_jcc . e o CC_S ) )
    } {}
    ? == p2 P_WU { ( x64_mov32 . e o RAX from ) = from RAX } {}
    : i d ( em_dest_x e fd )
    // the host's instruction keeps the rest of its target: break that tie
    ( x_logic e FOP_XOR d d )
    ( x64_rr . e o ( __pfx size ) ? | wide == p2 P_WU 1 0 1 42 d from 0 )
    ( em_wrote_x e fd d size 0 )
}

// ── bits ────────────────────────────────────────────────────────

@ __bits_out Em e i rd i fa i size → v {
    ? == rd H_SINK { ^ v } {}
    : i now ( em_loc e fa )
    ? >= now 0 {
        ( em_pin_x e now )
        ( em_clean_nan e fa )
        ? == size 8 { ( em_whole_x e fa ) } {}
    } {}
    : i d ( em_dest e rd )
    ? < now 0 {
        ? == size 8 { ( x64_ld . e o 1 d RBP ( em_home fa ) ) } { ( x64_rm . e o 0 1 0 99 d RBP -1 0 ( em_home fa ) 0 ) }
        ( em_wrote e rd d 0 )
        ^ v
    } {}
    ? == size 8 { ( x64_movq_gx . e o d now ) } { ( x64_movd_gx . e o d now ) }
    ( em_wrote e rd d ? == size 8 0 F_SX )
}

@ __bits_in Em e i fd i rs i size → v {
    ? == rs 0 {
        : i d ( em_dest_x e fd )
        ( x_logic e FOP_XOR d d )
        ( em_wrote_x e fd d size 0 )
        ^ v
    } {}
    : i from ? == size 8 ( em_use64 e rs ) ( em_use32 e rs )
    : i d ( em_dest_x e fd )
    ? == size 8 { ( x64_movq_xg . e o d from ) } { ( x64_movd_xg . e o d from ) }
    ( em_wrote_x e fd d size 0 )
}
