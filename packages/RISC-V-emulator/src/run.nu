// src/run.nu — making a machine and running it.

$ `machine.nu`
$ `mem.nu`
$ `gen/exec.nu`

// A user-mode machine: an empty address space of 2^bits bytes in which at
// most `max_pages` pages may be mapped.
@ machine_new i bits i max_pages → Machine {
    : i nb ? < bits 20 20 ? > bits 46 46 bits
    : i code_log2 ? ( host_reserves ) 23 20
    : Machine m @ Machine {
        ( cells_new HART_LOG2 ) ( win_new nb ) ( cells_new - nb PAGE_LOG2 ) ( cells_new code_log2 ) ( cells_new CTL_LOG2 )
    }
    ( ctl_set m M_BITS nb )
    ( ctl_set m M_PAGE_LIMIT max_pages )
    ( ctl_set m M_SLOTS << 1 - code_log2 CODE_STRIDE_LOG2 )
    ( ctl_set m M_NEXT_SLOT 1 )
    ( ctl_set m M_CODE_GEN 1 )
    ( tlb_clear_all m )
    ^ m
}

// The address space a Linux process gets under Sv39, 2^38 bytes, where the
// host can reserve one; a small one elsewhere.
@ machine_user_bits → i { ^ ? ( host_reserves ) 38 28 }

// Run until `limit` instructions have retired or something needs the
// caller. Returns why (STOP_*). Calling again goes on where this stopped;
// after an ECALL or EBREAK the caller first steps over it (reg_pc_set).
@ machine_run Machine m i limit → i {
    : Cells h . m hart
    ( cs h H_STOP 0 )
    ( cs h H_CNT ? > limit 0 limit 0 )
    ( interp_loop m )
    ( cs h H_RETIRED + ( cg h H_RETIRED ) - ? > limit 0 limit 0 ( cg h H_CNT ) )
    ? == ( cg h H_STOP ) 0 { ( cs h H_STOP STOP_LIMIT ) } {}
    ^ ( cg h H_STOP )
}

// ── state ───────────────────────────────────────────────────────

@ reg_get Machine m i r → i { ^ ( cg . m hart & r 31 ) }

@ reg_set Machine m i r i x → v { ? != & r 31 0 { ( cs . m hart & r 31 x ) } {} }

@ reg_pc Machine m → i { ^ ( cg . m hart H_PC ) }

@ reg_pc_set Machine m i pc → v { ( cs . m hart H_PC & pc -2 ) }

@ machine_retired Machine m → i { ^ ( cg . m hart H_RETIRED ) }

@ trap_cause Machine m → i { ^ ( cg . m hart H_CAUSE ) }

@ trap_value Machine m → i { ^ ( cg . m hart H_TVAL ) }
