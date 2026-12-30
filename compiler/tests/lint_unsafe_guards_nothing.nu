// lint_unsafe_guards_nothing.nu — an `unsafe` whose body does nothing that
// only `unsafe` code may is reported, once per function: a plain one, one
// that only calls another `unsafe` function, a generic (over all its
// instances), a method of an impl, a closure's body counted with its
// function's; and a foreign function, which only `unsafe` code may call anyway. Every construct safe code is refused keeps the word quiet, and
// so do a `raw` function, whose word is for its callers, and a drop hook,
// whose word seals its handle.
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

// ── reported ──

unsafe @ plain i x → i { ^ + x 1 }

unsafe @ forwards i n → i { ^ ( allocates n ) }

unsafe @ generic [T] ( Vec T ) v → i { ^ ( vec_len [T] v ) }

: Point { i x i y }

% Same { @ same Self a → b }

% Same Point { unsafe @ same Point a → b { ^ == . a x . a y } }

: Plain [T] { T value }

// Its name alone makes no hook of it.
unsafe @ Plain_drop i x → i { ^ x }

unsafe @ in_a_closure i n → i {
    : ( @ i i ) f \ i k → i { ^ * k 2 }
    ^ ( f n )
}

// Whether a later function changes the field it is handed is known at the end
// of the module: this one only reads it.
unsafe @ hands_a_field_to_a_reader Held h → i { ^ ( reads_it . h items ) }

unsafe & `c` @ llabs i x → i

// ── quiet ──

: Held { ( Vec i ) items }

unsafe @ Held_drop sink Held h → v {}

@ reads_it ( Vec i ) v → i { ^ ( vec_len [i] v ) }

unsafe @ hands_a_field_to_a_writer Held h → v { ( fills_it . h items ) }

unsafe @ a_closure_hands_a_field_to_a_writer Held h → v {
    : ( @ v ) f \ → v { ( fills_it . h items ) }
    ( f )
}

@ fills_it ( Vec i ) v → v { ( vec_push [i] v 1 ) }

unsafe @ held_new → Held { ^ @ Held { ( vec_new [i] ) } }

unsafe @ held_of_new [T] → ( HeldOf T ) { ^ @ ( HeldOf T ) { ( vec_new [T] ) } }

: HeldOf [T] { ( Vec T ) items }

unsafe @ HeldOf_drop [T] sink ( HeldOf T ) h → v {}

unsafe @ allocates i n → i {
    : s p ( nurl_alloc n )
    ( nurl_free p )
    ^ n
}

unsafe @ casts s x → i { : *u p # *u x ^ ? == # i p 0 0 1 }

unsafe @ reads * u p → i { ^ # i . p 0 }

unsafe @ writes * i p → v { = . p 0 7 }

unsafe @ generic_reads [T] * T p → T { ^ . p 0 }

unsafe @ through_inout * Point p → v { ( bump . p x ) }

@ bump inout i x → v { = x + x 1 }

unsafe @ makes_a_slice s x → i {
    : [u v @ [u { # *u ( nurl_strdup x ) 1 }
    ^ . v length
}

unsafe @ opens_a_handle String x → i { ^ # i . x ctl }

unsafe @ in_its_closure s x → i {
    : ( @ i ) f \ → i { ^ # i . # *u x 0 }
    ^ ( f )
}

: ~ s g_text ``
unsafe @ keeps i n → v { = g_text ( nurl_str_int n ) }

: ~ ( Vec i ) g_list 0
unsafe @ of_a_global → i { ^ ( vec_len [i] g_list ) }

& `c` @ labs i x → i
unsafe @ foreign i x → i { ^ ( labs x ) }

raw @ needs_n_below_ten i n → i { ^ - 10 n }

unsafe @ calls_raw → i { ^ ( needs_n_below_ten 3 ) }

@ main → i {
    : ~ ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 3 )
    : ~ Point p @ Point { 1 2 }
    : Held h ( held_new )
    ( hands_a_field_to_a_writer h )
    ( a_closure_hands_a_field_to_a_writer h )
    : i _p ( Plain_drop 1 )
    : ( HeldOf i ) _of ( held_of_new [i] )
    ^ + + + ( hands_a_field_to_a_reader h ) ( plain 1 ) ( forwards 8 ) + + ( generic [i] v ) ( in_a_closure 4 ) ? ( same p ) 1 0
}
