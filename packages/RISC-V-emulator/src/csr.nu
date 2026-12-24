// src/csr.nu — the control and status registers.

$ `stdlib/std/time.nu`
$ `machine.nu`
$ `code.nu`
$ `priv.nu`

: i CSR_FFLAGS 1
: i CSR_FRM 2
: i CSR_FCSR 3
: i CSR_MIP 836
: i CSR_CYCLE 3072
: i CSR_TIME 3073
: i CSR_INSTRET 3074

// The value of a register, or, with the illegal-instruction exception
// raised, 0.
@ csr_read Machine m i num → i {
    : Hart h . m hart
    ? & <= num CSR_FCSR >= num CSR_FFLAGS {
        ? == ( hg h H_FS ) 0 { ( raise_illegal m ) ^ 0 } {}
        : i f ( hg h H_FCSR )
        ^ ?? num { 1 → & f 31 2 → & >> f 5 7 _ → & f 255 }
    } {}
    ? != ( ctl m M_SYSTEM ) 0 { ^ ( system_csr_read m num ) } {}
    ?? num {
        3072 → { ^ ( retired_now m ) }
        3073 → { ^ ( ticks_now m ) }
        3074 → { ^ ( retired_now m ) }
        _ → {}
    }
    ( raise_illegal m )
    ^ 0
}

@ csr_write Machine m i num i x → v {
    : Hart h . m hart
    ? & <= num CSR_FCSR >= num CSR_FFLAGS {
        ? == ( hg h H_FS ) 0 { ( raise_illegal m ) ^ v } {}
        : i f ( hg h H_FCSR )
        ( hs h H_FCSR ?? num { 1 → | & f 224 & x 31 2 → | & f 31 << & x 7 5 _ → & x 255 } )
        ( hs h H_FS 3 )
        ^ v
    } {}
    ? != ( ctl m M_SYSTEM ) 0 { ( system_csr_write m num x ) ^ v } {}
    ( raise_illegal m )
}

// Instructions retired up to the one running now. The loop stores its
// count before it calls anything that asks.
@ retired_now Machine m → i { ^ - + ( hg . m hart H_RETIRED ) ( hg . m hart H_LIMIT ) ( hg . m hart H_CNT ) }

// The clock, in ticks of 10 MHz: the host's, or, for a machine whose runs
// are to repeat, one that follows from the instructions retired.
@ ticks_now Machine m → i {
    : i base ( hg . m hart H_TIME_BASE )
    ^ + base ? != ( ctl m M_HOST_CLOCK ) 0 / ( monotonic_ns ) 100 / ( retired_now m ) TIME_DIV
}

// CSRRW, CSRRS and CSRRC (`how` is P_RW, P_RS or P_RC), the old value.
// `src` is the source field: with it 0, the last two write nothing; with a
// destination of x0 the first reads nothing.
@ csr_op Machine m i how i num i val i src i rd → i {
    : i old ? & == how P_RW == rd H_SINK 0 ( csr_read m num )
    ? != ( hg . m hart H_STOP ) 0 { ^ 0 } {}
    ? == how P_RW { ( csr_write m num val ) ^ old } {}
    ? == src 0 { ^ old } {}
    // the interrupt lines show in mip, but are none of what a write changes
    : i base ? == num CSR_MIP ( hg . m hart H_MIP ) old
    ( csr_write m num ? == how P_RS | base val & base ~ val )
    ^ old
}
