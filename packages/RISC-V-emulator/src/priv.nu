// src/priv.nu — the privileged architecture: control registers, traps,
// interrupts.
//
// The engines know nothing of it. They stop at whatever needs it, with the
// hart's state exact, and go on from the state it leaves.

$ `machine.nu`
$ `mem.nu`
$ `code.nu`
$ `translate.nu`
$ `plic.nu`

: i PRIV_U 0
: i PRIV_S 1
: i PRIV_M 3

// ── mstatus ─────────────────────────────────────────────────────

: i ST_SIE 2
: i ST_MIE 8
: i ST_SPIE 32
: i ST_MPIE 128
: i ST_SPP 256
: i ST_MPP 6144
: i ST_FS 24576
: i ST_TVM 1048576
: i ST_TW 2097152
: i ST_TSR 4194304
// supervisor and user mode have 64-bit registers, for good
: i ST_XL 42949672960
: i ST_UXL 12884901888
: i ST_SD -9223372036854775808

// what software can set in H_MSTATUS (FS is H_FS), and what of it sstatus
// shows
: i ST_WRITABLE 8264106
: i ST_SUPERVISOR 786722

// RV64 with A, C, D, F, I, M, S and U
: i MISA -9223372036853460691

// the exceptions and interrupts a supervisor can be given
: i DELEG_EXC 46079
: i DELEG_INT 546
: i MIE_BITS 2730

// interrupts, as bits of mip: supervisor and machine, software, timer and
// external
: i IP_SSIP 2
: i IP_MSIP 8
: i IP_STIP 32
: i IP_MTIP 128
: i IP_SEIP 512
: i IP_MEIP 2048

: i ENVCFG_STCE -9223372036854775808
: i MENVCFG_BITS -6917529027641081855

@ __pr Machine m i k → i { ^ ( hg . m hart k ) }

@ __pr_set Machine m i k i x → v { ( hs . m hart k x ) }

@ mstatus_now Machine m → i {
    : i fs ( hg . m hart H_FS )
    ^ | | | ( __pr m H_MSTATUS ) << fs 13 ST_XL ? == fs 3 ST_SD 0
}

// Write mstatus as machine mode sees it. A mode that does not exist leaves
// MPP as it was.
@ mstatus_set Machine m i x0 → v {
    : i old ( __pr m H_MSTATUS )
    : i x ? == & x0 ST_MPP 4096 | & x0 ~ ST_MPP & old ST_MPP x0
    ( __pr_set m H_MSTATUS & x ST_WRITABLE )
    ( hs . m hart H_FS & >> x 13 3 )
    // who may use a page may have changed
    ? != 0 & ^^ old x | | | MSTATUS_MPRV ST_MPP MSTATUS_SUM MSTATUS_MXR {
        ( tlb_clear m H_TLB_R TLB_WORDS )
        ( tlb_clear m H_TLB_W TLB_WORDS )
        ? & ( is_spaced m ) != 0 & ^^ old x | MSTATUS_SUM MSTATUS_MXR { ( space_drop m ) } {}
    } {}
}

@ priv_set Machine m i to → v {
    ? != ( __pr m H_PRIV ) to { ( __pr_set m H_PRIV to ) ( tlb_clear_all m ) } {}
}

// ── interrupts ──────────────────────────────────────────────────

// Have the engine stop when there is an interrupt to be taken.
@ interrupts_look Machine m → v { ? >= ( interrupt_due m ) 0 { ( engine_look m ) } {} }

@ engine_look Machine m → v { ? == ( __pr m H_STOP ) 0 { ( hs . m hart H_STOP STOP_LOOK ) } {} }

// everything that is pending: what software set, the timers, the devices
@ mip_now Machine m → i {
    : u64 now # u64 ( ticks_now m )
    : i s_timer ? & != 0 & ( __pr m H_MENVCFG ) ENVCFG_STCE >= now # u64 ( __pr m H_STIMECMP ) IP_STIP 0
    : i m_timer ? >= now # u64 ( __pr m H_MTIMECMP ) IP_MTIP 0
    : i soft | ( __pr m H_MIP ) ? != ( __pr m H_MSIP ) 0 IP_MSIP 0
    : i ext | ? ( plic_raises . m plic 0 ) IP_MEIP 0 ? ( plic_raises . m plic 1 ) IP_SEIP 0
    ^ | | | soft s_timer m_timer ext
}

// The interrupt to take now, -1 when there is none: the highest priority of
// those enabled, where machine mode goes before supervisor mode.
@ interrupt_due Machine m → i {
    : i on & ( mip_now m ) ( __pr m H_MIE )
    ? == on 0 { ^ -1 } {}
    : i priv ( __pr m H_PRIV )
    : i st ( __pr m H_MSTATUS )
    : i to_s ( __pr m H_MIDELEG )
    : i for_m & on ~ to_s
    ? & != for_m 0 | < priv PRIV_M != 0 & st ST_MIE { ^ ( __first_of for_m ) } {}
    : i for_s & on to_s
    ? & != for_s 0 | < priv PRIV_S & == priv PRIV_S != 0 & st ST_SIE { ^ ( __first_of for_s ) } {}
    ^ -1
}

@ __first_of i set → i {
    // external, software, timer; machine before supervisor
    : [i order [i | 11 3 7 9 1 5]
    ~ k order { ? != 0 & >> set k 1 { ^ k } {} }
    ^ -1
}

// ── traps ───────────────────────────────────────────────────────

// The hart traps at its present pc.
@ trap_enter Machine m i cause i tval b interrupt → v {
    : i priv ( __pr m H_PRIV )
    : i pc ( hg . m hart H_PC )
    ( hs . m hart H_RES -1 )
    : i st ( __pr m H_MSTATUS )
    : i deleg ( __pr m ? interrupt H_MIDELEG H_MEDELEG )
    : i code | cause ? interrupt << 1 63 0
    : b to_s & <= priv PRIV_S != 0 & >> deleg & cause 63 1
    : i vec ( __pr m ? to_s H_STVEC H_MTVEC )
    ? to_s {
        ( __pr_set m H_SEPC pc ) ( __pr_set m H_SCAUSE code ) ( __pr_set m H_STVAL tval )
        : i kept & st ~ | | ST_SPIE ST_SIE ST_SPP
        ( __pr_set m H_MSTATUS | | kept ? != 0 & st ST_SIE ST_SPIE 0 ? == priv PRIV_S ST_SPP 0 )
        ( priv_set m PRIV_S )
    } {
        ( __pr_set m H_MEPC pc ) ( __pr_set m H_MCAUSE code ) ( __pr_set m H_MTVAL tval )
        : i kept & st ~ | | ST_MPIE ST_MIE ST_MPP
        ( __pr_set m H_MSTATUS | | kept ? != 0 & st ST_MIE ST_MPIE 0 << priv 11 )
        ( priv_set m PRIV_M )
    }
    ( hs . m hart H_PC + & vec -4 ? & interrupt == & vec 3 1 * 4 cause 0 )
}

// MRET and SRET. The instruction retires; F, with the exception raised, when
// this mode may not.
@ trap_return Machine m b from_m → b {
    : i priv ( __pr m H_PRIV )
    ( hs . m hart H_RES -1 )
    : i st ( __pr m H_MSTATUS )
    ? from_m {
        ? != priv PRIV_M { ( raise_illegal m ) ^ F } {}
        : i to >> & st ST_MPP 11
        : i kept & st ~ | | ST_MIE ST_MPP ? == to PRIV_M 0 MSTATUS_MPRV
        ( __pr_set m H_MSTATUS | | kept ST_MPIE ? != 0 & st ST_MPIE ST_MIE 0 )
        ( hs . m hart H_PC ( __pr m H_MEPC ) )
        ( tlb_clear_all m )
        ( __pr_set m H_PRIV to )
        ^ T
    } {}
    ? | == priv PRIV_U & == priv PRIV_S != 0 & st ST_TSR { ( raise_illegal m ) ^ F } {}
    : i to ? != 0 & st ST_SPP PRIV_S PRIV_U
    : i kept & st ~ | | ST_SIE ST_SPP MSTATUS_MPRV
    ( __pr_set m H_MSTATUS | | kept ST_SPIE ? != 0 & st ST_SPIE ST_SIE 0 )
    ( hs . m hart H_PC ( __pr m H_SEPC ) )
    ( tlb_clear_all m )
    ( __pr_set m H_PRIV to )
    ^ T
}

// WFI: may this mode wait?
@ may_wait Machine m → b {
    : i priv ( __pr m H_PRIV )
    ^ | == priv PRIV_M & == priv PRIV_S == 0 & ( __pr m H_MSTATUS ) ST_TW
}

// SFENCE.VMA, and may this mode do it?
@ may_fence Machine m → b {
    : i priv ( __pr m H_PRIV )
    ^ | == priv PRIV_M & == priv PRIV_S == 0 & ( __pr m H_MSTATUS ) ST_TVM
}

// ── the registers ───────────────────────────────────────────────

// Does a CSR of a system machine exist and may this mode read it?
@ __csr_open Machine m i num b write → b {
    : i priv ( __pr m H_PRIV )
    ? < priv & >> num 8 3 { ^ F } {}
    ? & write == & >> num 10 3 3 { ^ F } {}
    ? == num 384 { ^ | != priv PRIV_S == 0 & ( __pr m H_MSTATUS ) ST_TVM } {}
    // the counters are lent downwards, a bit each
    ? & >= num 3072 < num 3104 {
        : i which << 1 & num 31
        ? & < priv PRIV_M == 0 & ( __pr m H_MCOUNTEREN ) which { ^ F } {}
        ^ | != priv PRIV_U != 0 & ( __pr m H_SCOUNTEREN ) which
    } {}
    ? == num 333 {
        ^ | == priv PRIV_M & != 0 & ( __pr m H_MENVCFG ) ENVCFG_STCE != 0 & ( __pr m H_MCOUNTEREN ) 2
    } {}
    ^ T
}

// The registers there is nothing behind: they read as zero.
@ __csr_zero i num → b {
    // machine-mode counters, what they count, mcountinhibit
    ? | & >= num 2819 < num 2848 & >= num 800 < num 832 { ^ T } {}
    // the counters as user mode sees them
    ? & >= num 3075 < num 3104 { ^ T } {}
    // no physical memory protection: its configuration and addresses
    ? | & & >= num 928 < num 944 == & num 1 0 & >= num 944 < num 1008 { ^ T } {}
    // vendor, architecture, implementation, hart, configuration
    ? & >= num 3857 <= num 3861 { ^ T } {}
    // no debug triggers
    ^ & >= num 1952 <= num 1955
}

// the plain ones: a word of the hart block, and the bits software can set
@ __csr_word i num → i {
    ^ ?? num {
        770 → H_MEDELEG 771 → H_MIDELEG 772 → H_MIE 773 → H_MTVEC 774 → H_MCOUNTEREN 778 → H_MENVCFG
        832 → H_MSCRATCH 833 → H_MEPC 834 → H_MCAUSE 835 → H_MTVAL
        261 → H_STVEC 262 → H_SCOUNTEREN 266 → H_SENVCFG
        320 → H_SSCRATCH 321 → H_SEPC 322 → H_SCAUSE 323 → H_STVAL 333 → H_STIMECMP
        _ → -1
    }
}

@ __csr_mask i num → i {
    ^ ?? num {
        770 → DELEG_EXC 771 → DELEG_INT 772 → MIE_BITS 773 → -3 774 → 7 778 → MENVCFG_BITS
        833 → -2 261 → -3 262 → 7 266 → 1 321 → -2
        _ → -1
    }
}

@ system_csr_read Machine m i num → i {
    ? ! ( __csr_open m num F ) { ( raise_illegal m ) ^ 0 } {}
    : i w ( __csr_word num )
    ? >= w 0 { ^ ( __pr m w ) } {}
    ?? num {
        768 → { ^ ( mstatus_now m ) }
        769 → { ^ MISA }
        836 → { ^ ( mip_now m ) }
        256 → { ^ & ( mstatus_now m ) | | | ST_SUPERVISOR ST_FS ST_SD ST_UXL }
        260 → { ^ & ( __pr m H_MIE ) ( __pr m H_MIDELEG ) }
        324 → { ^ & ( mip_now m ) ( __pr m H_MIDELEG ) }
        384 → { ^ ( __pr m H_SATP ) }
        2816 → { ^ + ( retired_now m ) ( __pr m H_CYCLE_BASE ) }
        2818 → { ^ + ( retired_now m ) ( __pr m H_INSTRET_BASE ) }
        3072 → { ^ + ( retired_now m ) ( __pr m H_CYCLE_BASE ) }
        3073 → { ^ ( ticks_now m ) }
        3074 → { ^ + ( retired_now m ) ( __pr m H_INSTRET_BASE ) }
        _ → {}
    }
    ? ( __csr_zero num ) { ^ 0 } {}
    ( raise_illegal m )
    ^ 0
}

@ system_csr_write Machine m i num i x → v {
    ? ! ( __csr_open m num T ) { ( raise_illegal m ) ^ v } {}
    // whatever it is, the machine around the engine looks again after it
    : i w ( __csr_word num )
    ? >= w 0 {
        ( __pr_set m w & x ( __csr_mask num ) )
        ( engine_look m )
        ^ v
    } {}
    ?? num {
        768 → { ( mstatus_set m x ) ( engine_look m ) ^ v }
        769 → { ^ v }
        836 → {
            // the rest is the devices', and STIP the timer's when there is one
            : i mine ? != 0 & ( __pr m H_MENVCFG ) ENVCFG_STCE | IP_SSIP IP_SEIP | | IP_SSIP IP_STIP IP_SEIP
            ( __pr_set m H_MIP & x mine )
            ( engine_look m )
            ^ v
        }
        256 → {
            : i bits | ST_SUPERVISOR ST_FS
            ( mstatus_set m | & ( mstatus_now m ) ~ bits & x bits )
            ( engine_look m )
            ^ v
        }
        260 → {
            : i bits ( __pr m H_MIDELEG )
            ( __pr_set m H_MIE | & ( __pr m H_MIE ) ~ bits & x bits )
            ( engine_look m )
            ^ v
        }
        324 → {
            : i bits & IP_SSIP ( __pr m H_MIDELEG )
            ( __pr_set m H_MIP | & ( __pr m H_MIP ) ~ bits & x bits )
            ( engine_look m )
            ^ v
        }
        384 → {
            // a mode this hart does not have changes nothing; there is one
            // address space number
            : i mode & >> x 60 15
            ? & != mode 0 != mode 8 { ^ v } {}
            ( __pr_set m H_SATP ? == mode 0 0 & x -1152903912420802561 )
            ( tlb_clear_all m )
            ( space_fence m 0 T )
            ( engine_look m )
            ^ v
        }
        2816 → { ( __pr_set m H_CYCLE_BASE - x + ( retired_now m ) 1 ) ^ v }
        2818 → { ( __pr_set m H_INSTRET_BASE - x + ( retired_now m ) 1 ) ^ v }
        _ → {}
    }
    ? ( __csr_zero num ) { ^ v } {}
    ( raise_illegal m )
}
