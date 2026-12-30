// lint_unsafe_guards_nothing.nu — an `unsafe` whose body does nothing that
// only `unsafe` code may is reported, once per function: a plain one, one
// that only calls another `unsafe` function, a generic (over all its
// instances), a method of an impl, a closure's body counted with its
// function's. Every construct safe code is refused keeps the word quiet, and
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

unsafe @ in_a_closure i n → i {
    : ( @ i i ) f \ i k → i { ^ * k 2 }
    ^ ( f n )
}

// ── quiet ──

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
    ^ + + ( plain 1 ) ( forwards 8 ) + + ( generic [i] v ) ( in_a_closure 4 ) ? ( same p ) 1 0
}
