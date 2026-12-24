// src/board.nu — what a system machine has besides harts and memory.
//
// A device is a range of physical addresses and a few functions. It knows
// nothing of the machine: memory and the time it sees through a `Bus`, and
// it asks for attention by its interrupt line. So a new device is a new
// file, and the engines never hear of it.
//
// Each function has a copy of what it captured. State they share is behind
// an `Rc`, whose copies are all the same one.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `raw.nu`

// A machine as its devices see it: memory at physical address `base`, and
// the wires below. `touched` is what devices have written since the machine
// last looked, offsets and lengths: code made from it is stale.
: Bus { Win win i base i size ( Vec i ) touched Cells wires }

// the time, in ticks of 10 MHz
: i BUS_NOW 0
// 1 + the exit status once the guest has turned the machine off, -1 when it
// asked for a restart, else 0
: i BUS_OFF 1

: Device {
    i base
    i size
    // the interrupt it raises, a source number of the PLIC; 0 for none
    i irq
    // read n bytes (1, 2, 4 or 8, aligned) at an offset
    ( @ i Bus i i ) load
    // write n bytes of x at an offset
    ( @ v Bus i i i ) store
    // is its interrupt line up?
    ( @ b ) line
    // time has passed: move what the outside world has ready
    ( @ v Bus ) tick
}

@ no_line → ( @ b ) { ^ \ → b { F } }

@ no_tick → ( @ v Bus ) { ^ \ Bus bus → v {} }

@ bus_now Bus bus → i { ^ ( cg . bus wires BUS_NOW ) }

// Turn the machine off with an exit status from 0 to 255; -1 restarts it.
@ bus_turn_off Bus bus i status → v { ( cs . bus wires BUS_OFF ? < status 0 -1 + 1 & status 255 ) }

// ── memory as devices see it ────────────────────────────────────

// Is [pa, pa + n) memory?
@ bus_has Bus bus i pa i n → b {
    : i off - pa . bus base
    ^ & & & >= off 0 >= n 0 <= n . bus size <= off - . bus size n
}

// Append n bytes at physical address pa to `out`; F, with nothing done,
// when not all of them are memory.
@ bus_read Bus bus i pa i n ( Vec u ) out → b {
    ? ! ( bus_has bus pa n ) { ^ F } {}
    ? > n 0 { ( win_read . bus win - pa . bus base n out ) } {}
    ^ T
}

// Write n bytes of `src`, from its byte `from` on.
@ bus_write Bus bus i pa ( Slice u ) src i from i n → b {
    ? | | ! ( bus_has bus pa n ) < from 0 > n - ( slice_len [u] src ) from { ^ F } {}
    ? == n 0 { ^ T } {}
    : i off - pa . bus base
    ( win_write . bus win off src from n )
    ( vec_push [i] . bus touched off )
    ( vec_push [i] . bus touched n )
    ^ T
}

@ bus_zero Bus bus i pa i n → b {
    ? ! ( bus_has bus pa n ) { ^ F } {}
    ? == n 0 { ^ T } {}
    : i off - pa . bus base
    ( win_zero . bus win off n )
    ( vec_push [i] . bus touched off )
    ( vec_push [i] . bus touched n )
    ^ T
}

// A little-endian number of n bytes; 0 outside memory.
@ bus_get Bus bus i pa i n → i {
    ? ! ( bus_has bus pa n ) { ^ 0 } {}
    : ~ i x 0
    : ~ i k 0
    ~ < k n { = x | x << ( win_ld1u . bus win + - pa . bus base k ) & * k 8 63 = k + k 1 }
    ^ x
}

@ bus_put Bus bus i pa i n i x → v {
    ? ! ( bus_has bus pa n ) { ^ v } {}
    : i off - pa . bus base
    : ~ i k 0
    ~ < k n { ( win_st1 . bus win + off k >> x & * k 8 63 ) = k + k 1 }
    ( vec_push [i] . bus touched off )
    ( vec_push [i] . bus touched n )
}
