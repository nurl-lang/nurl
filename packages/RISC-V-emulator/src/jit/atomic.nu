// src/jit/atomic.nu — LR, SC and the atomic memory operations.
//
// The host's locked instructions do them. An address that is not a multiple
// of the size, an SC that fails and any fault are the interpreter's: no
// instruction here has done anything yet when it leaves.

$ `lower.nu`

// Is there a lowering? Not for the odd uses of x0, which has no register
// of its own to be in.
@ rg_lowered_atomic i op Ins n → b {
    : i p ( isa_p2 op )
    ? == ( ins_rs1 n ) 0 { ^ F } {}
    ^ | | != ( isa_class op ) CL_AMO != ( ins_rs2 n ) 0 | == p P_ADD == p P_SWAP
}

@ em_lower_atomic Em e Ins n → v {
    : i op ( ins_op n )
    : i cl ( isa_class op )
    : i size ( isa_p1 op )
    : i rd ? == ( ins_rd n ) H_SINK 0 ( ins_rd n )
    : i a ( __atomic_address e ( ins_rs1 n ) size )
    ? == cl CL_LR { ( __lower_lr e rd a size ) ^ v } {}
    ? == cl CL_SC { ( __lower_sc e rd a ( ins_rs2 n ) size ) ^ v } {}
    ( __lower_amo e rd ( ins_rs2 n ) size ( isa_p2 op ) )
}

// The guest address in a host register, tested; the memory operand is it.
@ __atomic_address Em e i rs i size → i {
    : i h ( em_use64 e rs )
    ( x64_test_ri . e o h - size 1 )
    ( em_cold_step e ( x64_jcc . e o CC_NE ) )
    ? ! ( fa_has . e facts FA_WIDE rs ) {
        ( x64_alu_rm . e o 1 ALU_CMP h RBP * 8 H_TOP )
        ( em_cold_step e ( x64_jcc . e o CC_AE ) )
    } {}
    ( em_gw_set e G_MBASE h )
    ( em_gw_set e G_MDISP 0 )
    ^ h
}

@ __lower_lr Em e i rd i a i size → v {
    ( em_may_fault e )
    ? == size 8 { ( em_mem e 0 1 0 139 RAX 0 ) } { ( em_mem e 0 1 0 99 RAX 0 ) }
    ( x64_st . e o 1 RBP * 8 H_RES a )
    ( x64_rm . e o 0 1 0 199 0 RBP -1 0 * 8 H_RES_SIZE 0 ) ( x64_d . e o size )
    ? != rd 0 {
        : i d ( em_dest e rd )
        ( x64_mov . e o 1 d RAX )
        ( em_wrote e rd d 0 )
    } {}
}

@ __lower_sc Em e i rd i a i rs i size → v {
    ( x64_alu_rm . e o 1 ALU_CMP a RBP * 8 H_RES )
    ( em_cold_step e ( x64_jcc . e o CC_NE ) )
    ( x64_alu_mi . e o 0 ALU_CMP RBP * 8 H_RES_SIZE size )
    ( em_cold_step e ( x64_jcc . e o CC_NE ) )
    : i src ? == size 8 ( em_use64 e rs ) ( em_use32 e rs )
    ( em_may_fault e )
    ( em_mem e 0 ? == size 8 1 0 0 137 src 0 )
    ( x64_rm . e o 0 1 0 199 0 RBP -1 0 * 8 H_RES 0 ) ( x64_d . e o -1 )
    ? != rd 0 { ( em_wrote_const e rd 0 ) } {}
}

@ __lower_amo Em e i rd i rs i size i p → v {
    : i w ? == size 8 1 0
    : i src ? == size 8 ( em_use64 e rs ) ( em_use32 e rs )
    ? | == p P_ADD == p P_SWAP {
        ( x64_mov . e o w RAX src )
        ( em_may_fault e )
        ? == p P_ADD { ( x64_b . e o 240 ) ( em_mem e 0 w 1 193 RAX 0 ) } { ( em_mem e 0 w 0 135 RAX 0 ) }
    } {
        // read, compute, and store when it is still what was read
        ( em_scratch_rcx e )
        ( em_may_fault e )
        ( em_mem e 0 w 0 139 RAX 0 )
        : i again ( em_here e )
        ( __combine e w src p )
        ( em_may_fault e )
        ( x64_b . e o 240 ) ( em_mem e 0 w 1 177 RCX 0 )
        ( x64_patch32 . e o ( x64_jcc . e o CC_NE ) again )
    }
    ? == rd 0 { ^ v } {}
    : i d ( em_dest e rd )
    ( x64_mov . e o w d RAX )
    ( em_wrote e rd d ? == w 1 0 F_SX )
}

// rcx ← rax combined with src
@ __combine Em e i w i src i p → v {
    ( x64_mov . e o w RCX RAX )
    : i op ( em_alu_of p )
    ? >= op 0 { ( x64_alu_rr . e o w op RCX src ) ^ v } {}
    ( x64_alu_rr . e o w ALU_CMP RAX src )
    : i cc ? == p P_MIN CC_G ? == p P_MAX CC_L ? == p P_MINU CC_A CC_B
    ( x64_cmov_rr . e o w cc RCX src )
}
