// src/run.nu — making a machine and running it.

$ `machine.nu`
$ `mem.nu`
$ `csr.nu`
$ `interp.nu`
$ `jit/jit.nu`

// A user-mode machine: an empty address space of 2^bits bytes in which at
// most `max_pages` pages may be mapped.
@ machine_new i bits i max_pages → Machine { ^ ( machine_make bits max_pages 0 0 ) }

@ machine_make i bits i max_pages i base i size → Machine {
    : i nb ? < bits 20 20 ? > bits 46 46 bits
    : i code_log2 ? ( host_reserves ) 23 20
    : Machine m @ Machine {
        ( hart_block )
        @ Bus { ? == size 0 ( win_new nb ) ( win_new_shared nb ) base size ( vec_new [i] ) ( cells_new 3 ) }
        ( cells_new - nb PAGE_LOG2 )
        ( cells_new code_log2 )
        ( cells_new CTL_LOG2 )
        ( cells_new - nb + PAGE_LOG2 ROOM_LOG2 )
        ( vec_new [Jit] )
        ( vec_new [Device] )
        ( cells_new PLIC_LOG2 )
    }
    ( ctl_set m M_BITS nb )
    ( ctl_set m M_PAGE_LIMIT max_pages )
    ( ctl_set m M_SLOTS << 1 - code_log2 CODE_STRIDE_LOG2 )
    ( ctl_set m M_NEXT_SLOT 1 )
    ( ctl_set m M_CODE_GEN 1 )
    ( tlb_clear_all m )
    // a user program finds the floating-point unit on
    ( hs . m hart H_FS 3 )
    ( hs . m hart H_RES -1 )
    ( hs . m hart H_TOP << 1 nb )
    ^ m
}

// Have the machine run generated code from now on; asked for before anything
// is mapped. F, and nothing changes, where there is none to be had: another
// processor than an x86-64 of 2013 or later, or a host without the pages it
// takes.
@ machine_jit Machine m → b { ^ | ( has_jit m ) ( jit_start m ) }

// The address space a Linux process gets under Sv39, 2^38 bytes, where the
// host can reserve one; a small one elsewhere.
@ machine_user_bits → i { ^ ? ( host_reserves ) 38 28 }

// Run until `limit` instructions have retired or something needs the
// caller. Returns why (STOP_*). Calling again goes on where this stopped;
// after an ECALL or EBREAK the caller first steps over it (reg_pc_set).
@ machine_run Machine m i limit → i {
    : Hart h . m hart
    ( hs h H_STOP 0 )
    ( hs h H_LIMIT ? > limit 0 limit 0 )
    ( hs h H_CNT ( hg h H_LIMIT ) )
    ? ( has_jit m ) { ( jit_run m ) } { ( interp_run m ) }
    ( hs h H_RETIRED ( retired_now m ) )
    ( hs h H_LIMIT ( hg h H_CNT ) )
    ? == ( hg h H_STOP ) 0 { ( hs h H_STOP STOP_LIMIT ) } {}
    ^ ( hg h H_STOP )
}

// ── state ───────────────────────────────────────────────────────

@ reg_get Machine m i r → i { ^ ( hg . m hart & r 31 ) }

@ reg_set Machine m i r i x → v { ? != & r 31 0 { ( hs . m hart & r 31 x ) } {} }

@ reg_pc Machine m → i { ^ ( hg . m hart H_PC ) }

@ reg_pc_set Machine m i pc → v { ( hs . m hart H_PC & pc -2 ) }

@ machine_retired Machine m → i { ^ ( hg . m hart H_RETIRED ) }

@ trap_cause Machine m → i { ^ ( hg . m hart H_CAUSE ) }

@ trap_value Machine m → i { ^ ( hg . m hart H_TVAL ) }

@ freg_get Machine m i r → i { ^ ( hg . m hart + H_F & r 31 ) }

@ freg_set Machine m i r i x → v { ( hs . m hart + H_F & r 31 x ) }

@ fcsr_get Machine m → i { ^ ( hg . m hart H_FCSR ) }

@ fcsr_set Machine m i x → v { ( hs . m hart H_FCSR & x 255 ) }
