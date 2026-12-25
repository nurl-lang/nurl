// vec_element_with_no_copy_in_a_literal_argument_runs_clean: `?? ( vec_get [?K] v 0 ) { T a → ( use @ B { a 1 } ) … }`, `K` with a `% Drop` and no copy. The literal took `a` out of its slot of the Vec for good, and `use` only reads it: nobody released it, and the Vec had lost its element (right in v0.105.0). In a closure that captures the Vec, whose slot stays as it is, `( use ( id @ B { a 1 } ) )` was released twice.
// Closed: the slot is emptied where the callee keeps the argument, or hands it back whole, and an element that its Vec keeps is not told as handed back.
// AGORA-1900. LSan: 32 bytes leaked; ASan: heap-use-after-free.
// map: §7.6 | B | runs-clean | - | an element with no copy that `vec_get` lent, a field of a struct literal given to a function that only reads it: taken out of the Vec and released by nobody
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: K { i n String t }

% Drop K { @ drop K h → v { ( nurl_println_int . h n ) } }

: B { ? K f i z }

: N { B b i z }

@ mk i n → ?K { ^ @ ?K { T @ K { n ( string_from `a text long enough for the heap` ) } } }

@ num ? K x → i { ^ ?? x { T q → . q n F → 0 } }

@ use B x → i { ^ ( num . x f ) }

@ deep N x → i { ^ ( num . . x b f ) }

@ id B x → B { ^ x }

@ pick b c B x → B { ? c { ^ x } {} ^ @ B { ( mk 50 ) 1 } }

@ keep B x → i { : ( Vec B ) w ( vec_new [B] ) ( vec_push [B] w x ) ^ ( vec_len [B] w ) }

@ two → ( Vec ? K ) {
    : ( Vec ? K ) v ( vec_new [? K] )
    ( vec_push [? K] v ( mk 1 ) )
    ( vec_push [? K] v ( mk 2 ) )
    ^ v
}

// Read, over and over: the Vec has it still.
@ reads → i {
    : ( Vec ? K ) v ( two )
    : ~ i r 0
    ~ < r 8 {
        ?? ( vec_get [? K] v 0 ) { T a → { = r + r ( use @ B { a 1 } ) } F → { ^ -9 } }
        ?? ( vec_get [? K] v 0 ) { T a → { = r + r ( deep @ N { @ B { a 1 } 2 } ) } F → { ^ -9 } }
    }
    ^ r
}

// Handed back, on every run or on some.
@ back b c → i {
    : ( Vec ? K ) v ( two )
    ^ ?? ( vec_get [? K] v 1 ) { T a → ( use ( pick c ( id @ B { a 1 } ) ) ) F → -9 }
}

// Kept.
@ kept → i {
    : ( Vec ? K ) v ( two )
    ^ ?? ( vec_get [? K] v 0 ) { T a → ( keep @ B { a 1 } ) F → -9 }
}

// In a closure, which may run again.
@ closed → i {
    : ( Vec ? K ) v ( two )
    : ~ i r 0
    : ( @ v ) g \ → v { ?? ( vec_get [? K] v 0 ) { T a → { = r + r ( use ( id @ B { a 1 } ) ) } F → {} } }
    ( g )
    ( g )
    ^ r
}

@ failed s what i r → i { ( nurl_eprint `probe check failed: ` ) ( nurl_eprintln what ) ^ r }

@ main → i {
    ? != ( reads ) 8 { ^ ( failed `reads` 1 ) } {}
    ? != + ( back T ) ( back F ) 52 { ^ ( failed `back` 2 ) } {}
    ? != ( kept ) 1 { ^ ( failed `kept` 3 ) } {}
    ? != ( closed ) 2 { ^ ( failed `closed` 4 ) } {}
    ^ 0
}
