// src/system.nu — a system machine: memory at a physical address, devices,
// the privileged modes, and the loop that takes traps and interrupts.
//
// Machine mode belongs to whoever is loaded there. Without one, a kernel
// started in supervisor mode finds the calls of the supervisor binary
// interface answered by sbi.nu.

$ `stdlib/std/time.nu`
$ `machine.nu`
$ `run.nu`
$ `priv.nu`
$ `mmio.nu`
$ `sbi.nu`

: i RAM_BASE 2147483648

// how a run of a system machine ended
: | SystemEnd {
    PowerOff i  // the guest turned the machine off, with this status
    Reset  // it asked for a restart
    Spent  // the instruction budget is used up
}

// `mb` megabytes of memory (1 to 65536) at RAM_BASE, no devices yet, the
// hart in machine mode at RAM_BASE, as after a reset.
@ system_new i mb → Machine {
    : i size << ? < mb 1 1 ? > mb 65536 65536 mb 20
    : ~ i bits 20
    ~ < << 1 bits size { = bits + bits 1 }
    : Machine m ( machine_make bits 0 RAM_BASE size )
    ( ctl_set m M_SYSTEM 1 )
    : Hart h . m hart
    ( hs h H_FS 0 )
    ( hs h H_PRIV PRIV_M )
    ( hs h H_PC RAM_BASE )
    ( hs h H_MTIMECMP -1 )
    ( hs h H_STIMECMP -1 )
    ^ m
}

// Attach a device. Its registers are taken for no other's: F, and nothing
// changes, when they overlap memory or a device already there.
@ system_attach Machine m sink Device d → b {
    : i lo . d base
    : i hi - + lo . d size 1
    ? | | < lo 0 < hi lo & < lo + . . m bus base . . m bus size >= hi . . m bus base { ^ F } {}
    ? | & < lo + CLINT_BASE CLINT_SIZE >= hi CLINT_BASE & < lo + PLIC_BASE PLIC_SIZE >= hi PLIC_BASE { ^ F } {}
    : i n ( vec_len [Device] . m devices )
    : ~ i k 0
    ~ < k n {
        : i b0 . ( vec_at [Device] . m devices k ) base
        ? & < lo + b0 . ( vec_at [Device] . m devices k ) size >= hi b0 { ^ F } {}
        = k + k 1
    }
    ( vec_push [Device] . m devices d )
    ^ T
}

// The clock is the host's from now on; without this it follows from the
// instructions retired and every run is the same.
@ system_use_host_clock Machine m → v {
    ( hs . m hart H_TIME_BASE - ( ticks_now m ) / ( monotonic_ns ) 100 )
    ( ctl_set m M_HOST_CLOCK 1 )
}

// How many instructions may pass before devices get a chance and a timer is
// looked at again.
: i LOOK_EVERY 262144

// Run until the machine is off or `limit` instructions have retired. A trap
// counts as one, too: a guest can trap for ever and retire nothing.
@ system_run Machine m i limit → SystemEnd {
    : Hart h . m hart
    : ~ i last + ( hg h H_RETIRED ) ? > limit 0 limit 0
    ~ T {
        ? != ( cg . . m bus wires BUS_OFF ) 0 { ^ ( __ending m ) } {}
        : i left - last ( hg h H_RETIRED )
        ? <= left 0 { ^ @ SystemEnd { Spent } } {}
        : i irq ( interrupt_due m )
        ? >= irq 0 { ( trap_enter m irq 0 T ) = last - last 1 } {}
        : i to_timer ( __until_timer m )
        : i most ? < left LOOK_EVERY left LOOK_EVERY
        : i why ( machine_run m ? < to_timer most to_timer most )
        ?? why {
            1 → { ( devices_poll m ) }
            2 → { ( __ecall m ) = last - last 1 }
            3 → { ( trap_enter m EXC_BREAKPOINT ( hg h H_PC ) F ) = last - last 1 }
            4 → { ( trap_enter m ( hg h H_CAUSE ) ( hg h H_TVAL ) F ) = last - last 1 }
            6 → { ( __wait m ) = last - last 1 }
            _ → {}
        }
    }
    ^ @ SystemEnd { Spent }
}

@ __ending Machine m → SystemEnd {
    : i how ( cg . . m bus wires BUS_OFF )
    ( cs . . m bus wires BUS_OFF 0 )
    ^ ? == how -1 @ SystemEnd { Reset } @ SystemEnd { PowerOff - how 1 }
}

@ __ecall Machine m → v {
    : i priv ( hg . m hart H_PRIV )
    ? & == priv PRIV_S != ( ctl m M_SBI ) 0 {
        ( sbi_call m )
        ( hs . m hart H_PC + ( hg . m hart H_PC ) 4 )
        ( hs . m hart H_RETIRED + ( hg . m hart H_RETIRED ) 1 )
        ^ v
    } {}
    ( trap_enter m + EXC_ECALL_U priv 0 F )
}

// Instructions until the next timer goes off, at least one. With the host's
// clock nobody knows; it is looked at often enough.
@ __until_timer Machine m → i {
    ? != ( ctl m M_HOST_CLOCK ) 0 { ^ LOOK_EVERY } {}
    : i ticks ( __ticks_to_timer m )
    ^ ? > ticks / LOOK_EVERY TIME_DIV LOOK_EVERY ? < ticks 1 LOOK_EVERY * ticks TIME_DIV
}

// ticks until the first timer that is still to go off, -1 without one
@ __ticks_to_timer Machine m → i {
    : u64 now # u64 ( ticks_now m )
    : ~ u64 at # u64 -1
    : u64 a # u64 ( hg . m hart H_MTIMECMP )
    : u64 b # u64 ( hg . m hart H_STIMECMP )
    ? > a now { = at a } {}
    ? & > b now < b at { = at b } {}
    ? == # i at -1 { ^ -1 } {}
    : i d # i - at now
    ^ ? < d 0 4611686018427387904 d
}

// WFI: nothing happens before a timer goes off or a device speaks. A
// machine nothing can wake up any more is off.
@ __wait Machine m → v {
    ( devices_poll m )
    ? != 0 & ( mip_now m ) ( hg . m hart H_MIE ) { ^ v } {}
    : i ticks ( __ticks_to_timer m )
    ? == ( ctl m M_HOST_CLOCK ) 0 {
        ? >= ticks 0 { ( hs . m hart H_TIME_BASE + ( hg . m hart H_TIME_BASE ) ticks ) } { ( bus_turn_off . m bus 0 ) }
        ^ v
    } {}
    // look again after a millisecond, or at once when a timer is closer
    ? | < ticks 0 > ticks 10000 { ( sleep_ms 1 ) } {}
}
