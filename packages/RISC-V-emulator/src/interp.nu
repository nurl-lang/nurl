// src/interp.nu — the interpreter around its loop.
//
// The generated loop (gen/exec.nu) carries out what an instruction usually
// does and leaves with a reason for everything else, the instruction still
// to be done. What it leaves to do is here.

$ `machine.nu`
$ `mem.nu`
$ `code.nu`
$ `csr.nu`
$ `gen/exec.nu`

// Run from H_PC until H_CNT is used up or H_STOP says why the machine needs
// its caller. H_PC is exact either way.
@ interp_run Machine m → v {
    : Hart h . m hart
    ~ & > ( hg h H_CNT ) 0 == ( hg h H_STOP ) 0 { ( interp_some m F ) }
}

// One stretch of it: until the loop leaves, for whatever reason. With
// `heads` that is after the first jump that leads back or away.
@ interp_some Machine m b heads → i {
    : i pc ( hg . m hart H_PC )
    : i rp ( code_enter m pc )
    ? < rp 0 { ^ WHY_LIMIT } {}
    : i why ( interp_loop . m hart . m code . . m bus win rp - pc rp heads )
    ( __answer m why )
    ^ why
}

// The next instruction alone. What the counters say in it does not depend
// on the budget being cut to one.
@ interp_step Machine m → v {
    : Hart h . m hart
    : i rest - ( hg h H_CNT ) 1
    ( hs h H_CNT 1 )
    ( hs h H_LIMIT - ( hg h H_LIMIT ) rest )
    ( interp_run m )
    ( hs h H_LIMIT + ( hg h H_LIMIT ) rest )
    ( hs h H_CNT + ( hg h H_CNT ) rest )
}

@ __answer Machine m i why → v {
    ? == why WHY_RECORD { ( __record m ) } {}
    ? == why WHY_SLOW { ( __slow m ) } {}
}

// The record at H_PC does not hold an operation: decode it now, or say
// what is wrong with it.
@ __record Machine m → v {
    : i pc ( hg . m hart H_PC )
    : i rp ( code_enter m pc )
    ? < rp 0 { ^ v } {}
    ?? & ( cg . m code rp ) 65535 {
        0 → { ( code_fill m rp pc ) }
        65534 → {
            // it goes on in the next page
            ? ! ( code_fill_astride m pc ) { ^ v } {}
            ( __answer m ( __one m 0 - pc 0 ) )
        }
        _ → { ( raise_illegal m ) }
    }
}

// Run the one record at rp.
@ __one Machine m i rp i pcb → i {
    : Hart h . m hart
    : i cnt ( hg h H_CNT )
    ( hs h H_CNT 1 )
    : i why ( interp_loop h . m code . . m bus win rp pcb F )
    ( hs h H_CNT - cnt - 1 ( hg h H_CNT ) )
    ^ why
}

// Carry out the instruction at H_PC the long way: an access the TLB does
// not answer, a CSR, an ECALL, or one that is illegal as things stand.
@ __slow Machine m → v {
    : Hart h . m hart
    : i pc ( hg h H_PC )
    : i raw ( fetch_raw m pc )
    : Ins n ( decode raw )
    : i op ( ins_op n )
    : i size ( isa_p1 op )
    : i x ( hg h ( ins_rs1 n ) )
    : i ea + x . n imm
    : i cl ( isa_class op )
    ? | == op 0 & == ( hg h H_FS ) 0 != 0 & ( isa_attr op ) AT_FLOAT { ( raise_illegal m ) ^ v } {}
    ? | == cl CL_LOAD == cl CL_FLOAD {
        : i got ( load_slow m ea size )
        ? == ( hg h H_STOP ) STOP_TRAP { ^ v } {}
        ? == cl CL_LOAD { ( hs h ( ins_rd n ) ( extend got size == ( isa_p2 op ) P_S ) ) } {
            ( hs h + H_F ( ins_rd n ) ? == size 4 ( box4 got ) got )
            ( hs h H_FS 3 )
        }
        ( __step m n )
        ^ v
    } {}
    ? | == cl CL_STORE == cl CL_FSTORE {
        : i val ( hg h + ( ins_rs2 n ) ? == cl CL_STORE 0 H_F )
        ( store_slow m ea size val )
        ? != ( hg h H_STOP ) STOP_TRAP { ( __step m n ) } {}
        ^ v
    } {}
    ? | == cl CL_CSR == cl CL_CSRI {
        : i val ? == cl CL_CSR x ( ins_rs1 n )
        : i old ( csr_op m ( isa_p1 op ) . n imm val ( ins_rs1 n ) ( ins_rd n ) )
        ? == ( hg h H_STOP ) STOP_TRAP { ^ v } {}
        ( hs h ( ins_rd n ) old )
        ( __step m n )
        ^ v
    } {}
    ? | | == cl CL_LR == cl CL_SC == cl CL_AMO { ( __atomic m x size == cl CL_LR ) ^ v } {}
    ? == cl CL_ECALL { ( hs h H_STOP STOP_ECALL ) ^ v } {}
    ? == cl CL_EBREAK { ( hs h H_STOP STOP_EBREAK ) ^ v } {}
    ? != ( ctl m M_SYSTEM ) 0 { ( __privileged m n cl ) ^ v } {}
    ( raise_illegal m )
}

// MRET, SRET, WFI and SFENCE.VMA. Each leaves the engine: what comes next
// is for the machine around it to see.
@ __privileged Machine m Ins n i cl → v {
    : Hart h . m hart
    ? | == cl CL_MRET == cl CL_SRET {
        ? ! ( trap_return m == cl CL_MRET ) { ^ v } {}
        // pc is where it returns to
        ( hs h H_CNT - ( hg h H_CNT ) 1 )
        ( hs h H_STOP STOP_LOOK )
        ^ v
    } {}
    ? == cl CL_WFI {
        ? ! ( may_wait m ) { ( raise_illegal m ) ^ v } {}
        ( __step m n )
        ( hs h H_STOP STOP_WAIT )
        ^ v
    } {}
    ? & == cl CL_SFENCE ( may_fence m ) {
        ( tlb_clear_all m )
        ( space_fence m ( hg h ( ins_rs1 n ) ) == ( ins_rs1 n ) 0 )
        ( __step m n )
        ^ v
    } {}
    ( raise_illegal m )
}

// The instruction is done: on to the next.
@ __step Machine m Ins n → v {
    ( hs . m hart H_PC + ( hg . m hart H_PC ) ( ins_len n ) )
    ( hs . m hart H_CNT - ( hg . m hart H_CNT ) 1 )
}

// An atomic access the loop could not make. Nearly always the page was only
// missing from the TLB, and the loop does it now. A page that holds decoded
// code may not stay there: its entry lasts for this one instruction.
@ __atomic Machine m i ea i n b lr → v {
    : i t ( amo_at m ea n lr )
    ? < t 0 { ^ v } {}
    ? | lr ! ( code_in_page m t ) { ^ v } {}
    // finding the record may clear the TLB, so that comes first
    : i pc ( hg . m hart H_PC )
    : ~ i rp ( code_enter m pc )
    ? == & ( cg . m code rp ) 65535 0 { ( code_fill m rp pc ) } {}
    ? == & ( cg . m code rp ) 65535 CODE_CROSS {
        // the instruction goes on in the next page: its record is slot 0's
        ? ! ( code_fill_astride m pc ) { ^ v } {}
        = rp 0
    } {}
    ( tlb_put m H_TLB_W ea & t -4096 )
    ( host_open m >> t PAGE_LOG2 )
    ( __one m rp - pc rp )
    ( tlb_clear m H_TLB_W TLB_WORDS )
    ( code_changed m t n )
}
