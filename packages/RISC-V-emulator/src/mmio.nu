// src/mmio.nu — physical addresses that are not memory.
//
// Two devices belong to the hart, since their registers are its own timers
// and interrupts: the CLINT and the PLIC. Everything else is a `Device` of
// board.nu, found by going through the list; none of it is ever in the TLB.

$ `machine.nu`
$ `code.nu`
$ `csr.nu`
$ `plic.nu`

: i CLINT_BASE 33554432
: i CLINT_SIZE 65536

@ __within i pa i base i size → b { ^ & >= pa base < - pa base size }

@ __device_at Machine m i pa → i {
    : i n ( vec_len [Device] . m devices )
    : ~ i k 0
    ~ < k n {
        ? ( __within pa . ( vec_at [Device] . m devices k ) base . ( vec_at [Device] . m devices k ) size ) { ^ k } {}
        = k + k 1
    }
    ^ -1
}

// Does anything answer at physical address pa?
@ is_mapped Machine m i pa → b {
    ? == ( ctl m M_SYSTEM ) 0 { ^ F } {}
    ^ | | ( __within pa CLINT_BASE CLINT_SIZE ) ( __within pa PLIC_BASE PLIC_SIZE ) >= ( __device_at m pa ) 0
}

@ device_load Machine m i ea i pa i n → i {
    ? != & pa - n 1 0 { ( raise m EXC_LOAD_ACCESS ea ) ^ 0 } {}
    ? ( __within pa CLINT_BASE CLINT_SIZE ) { ^ ( __clint_load m - pa CLINT_BASE n ) } {}
    ? ( __within pa PLIC_BASE PLIC_SIZE ) { ^ ( plic_load . m plic - pa PLIC_BASE n ) } {}
    : i k ( __device_at m pa )
    ? < k 0 { ( raise m EXC_LOAD_ACCESS ea ) ^ 0 } {}
    ( cs . . m bus wires BUS_NOW ( ticks_now m ) )
    : ( @ i Bus i i ) reading . ( vec_at [Device] . m devices k ) load
    : i x ( reading . m bus - pa . ( vec_at [Device] . m devices k ) base n )
    ( device_acted m k )
    ^ x
}

@ device_store Machine m i ea i pa i n i x → v {
    ? != & pa - n 1 0 { ( raise m EXC_STORE_ACCESS ea ) ^ v } {}
    ? ( __within pa CLINT_BASE CLINT_SIZE ) { ( __clint_store m - pa CLINT_BASE n x ) ( interrupts_look m ) ^ v } {}
    ? ( __within pa PLIC_BASE PLIC_SIZE ) { ( plic_store . m plic - pa PLIC_BASE n x ) ( interrupts_look m ) ^ v } {}
    : i k ( __device_at m pa )
    ? < k 0 { ( raise m EXC_STORE_ACCESS ea ) ^ v } {}
    ( cs . . m bus wires BUS_NOW ( ticks_now m ) )
    : ( @ v Bus i i i ) writing . ( vec_at [Device] . m devices k ) store
    ( writing . m bus - pa . ( vec_at [Device] . m devices k ) base n x )
    ( device_acted m k )
}

// Every device may move what the outside world has ready.
@ devices_poll Machine m → v {
    ( cs . . m bus wires BUS_NOW ( ticks_now m ) )
    : i n ( vec_len [Device] . m devices )
    : ~ i k 0
    ~ < k n {
        : ( @ v Bus ) tick . ( vec_at [Device] . m devices k ) tick
        ( tick . m bus )
        ( device_acted m k )
        = k + k 1
    }
}

// Device k has done something: code made from memory it wrote is out of
// date, its interrupt line may have moved, and the engine is to stop when
// that leaves an interrupt to be taken.
@ device_acted Machine m i k → v {
    ( bus_settle m )
    ? != ( cg . . m bus wires BUS_OFF ) 0 { ( engine_look m ) } {}
    : i irq . ( vec_at [Device] . m devices k ) irq
    ? == irq 0 { ^ v } {}
    : ( @ b ) line . ( vec_at [Device] . m devices k ) line
    ( plic_line . m plic irq ( line ) )
    ( interrupts_look m )
}

// Code made from memory that was written through the bus is out of date, and
// a reservation does not outlast what a device writes.
@ bus_settle Machine m → v {
    : i n ( vec_len [i] . . m bus touched )
    ? == n 0 { ^ v } {}
    : ~ i at 0
    ~ < at n {
        ( __bytes_changed m ( vec_at [i] . . m bus touched at ) ( vec_at [i] . . m bus touched + at 1 ) )
        = at + at 2
    }
    ( vec_clear [i] . . m bus touched )
    ( hs . m hart H_RES -1 )
}

// [off, off + n) of the window, any number of pages, has changed.
@ __bytes_changed Machine m i off i n → v {
    : ~ i done 0
    ~ < done n {
        : i room - PAGE_SIZE & + off done PAGE_MASK
        : i part ? < room - n done room - n done
        ( code_changed m + off done part )
        = done + done part
    }
}

// ── the core-local interruptor ──────────────────────────────────
// One hart: its software interrupt at 0, its timer compare at 0x4000, the
// time at 0xbff8, whole or in halves.

@ __clint_word Machine m i at → i {
    ^ ?? at { 0 → ( hg . m hart H_MSIP ) 16384 → ( hg . m hart H_MTIMECMP ) 49144 → ( ticks_now m ) _ → 0 }
}

@ __clint_load Machine m i off i n → i {
    : i x >> ( __clint_word m & off -8 ) & * & off 7 8 63
    ^ ? == n 8 x & x - << 1 & * n 8 63 1
}

@ __clint_store Machine m i off i n i x → v {
    : i at & off -8
    : i shift & * & off 7 8 63
    : i mask ? == n 8 -1 << - << 1 & * n 8 63 1 shift
    : i new | & ( __clint_word m at ) ~ mask & << x shift mask
    ?? at {
        0 → { ( hs . m hart H_MSIP & new 1 ) }
        16384 → { ( hs . m hart H_MTIMECMP new ) }
        49144 → { ( hs . m hart H_TIME_BASE + ( hg . m hart H_TIME_BASE ) - new ( ticks_now m ) ) }
        _ → {}
    }
}
