// closure_binding_given_an_inner_blocks_holder_field_called_there_runs_clean: a `: ~` closure binding that owns its closure is given a closure field of an inner block's local holder (`= f . h cb`) and called only inside that block
// Guard: nurlc neither takes the closure out of `h` nor copies its env - it releases f's old closure by its flag, and f borrows h's from then on; only a call through f after h ended is an error, as the borrow walk has it. The ownership engine and tools/ncore took the store for a copy-in of a value with no copy and refused it (AGORA-877).
// main 245c213 with --engine-answers --walk-raw-only: refused ("views a value that is released before it leaves ... or take 'h.cb' as a parameter"); the default build: accepted, clean.
// map: §2.10 | A1 | runs-clean | - | AGORA-877: a closure binding given an inner block's holder's closure field, called only inside that block
$ `stdlib/core/string.nu`

: Holder { ( @ i ) cb i z }

@ main → i {
    : i x 42
    : ~ ( @ i ) f \ → i { ^ 0 }
    {
        : Holder h @ Holder { \ → i { ^ x } 0 }
        = f . h cb
        ( nurl_println_int ( f ) )
    }
    ^ 0
}
