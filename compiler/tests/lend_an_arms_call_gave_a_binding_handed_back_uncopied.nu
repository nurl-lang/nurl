// A `: ~` binding that an `=` in an arm or under a condition gives what a call
// lends out of a parameter is handed back lent: no copy is made of the value it
// found (AGORA-1593). Where the call may lend out of a local, or the binding
// holds its own value, the caller gets a value of its own as before.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/bench.nu`

: | Tree { Nul Text String Many ( Vec Tree ) }

@ pick [A] ( Vec A ) v i k → ?A { ? >= k ( vec_len [A] v ) { ^ @ ?A { F # A 0 } } {} : A x ( vec_at [A] v k ) ^ @ ?A { T x } }

@ first [A] ( Vec A ) v → A { ^ ( vec_at [A] v 0 ) }

// Found in an arm, out of a payload of the parameter.
@ in_an_arm Tree t i k → ?Tree {
    : ~ ? Tree found @ ?Tree { F @ Tree { Nul } }
    ?? t { Many v → { = found ( pick [Tree] v k ) } _ → {} }
    ^ found
}

// Found under a condition; the binding has a value of its own on the other runs.
@ or_its_own ( Vec String ) v b c → String {
    : ~ String s ( string_from `none, and a text long enough for the heap` )
    ? c { = s ( first [String] v ) } {}
    ^ s
}

// The last of two finds, in a loop.
@ in_a_loop ( Vec ( Vec String ) ) vs → String {
    : ~ String s ( string_new )
    ~ v vs { ? > ( vec_len [String] v ) 0 { = s ( first [String] v ) } {} }
    ^ s
}

// On one path out of a local, which goes with the frame.
@ of_a_local ( Vec String ) v b c b d → String {
    : ( Vec String ) mine ( vec_new [String] )
    ( vec_push [String] mine ( string_from `a local text, long enough for the heap` ) )
    : ~ String s ( string_new )
    ? c { = s ( first [String] v ) } {}
    ? d { = s ( first [String] mine ) } {}
    ^ s
}

@ per_op ( @ v ) body → i { ^ ( bench_result_allocs_per_op ( bench_run `` 64 body ) ) }

@ say s what i n → v { ( nurl_print what ) ( nurl_print `: ` ) ( nurl_println_int n ) }

@ main → i {
    : ( Vec Tree ) kids ( vec_new [Tree] )
    ( vec_push [Tree] kids @ Tree { Text ( string_from `a text long enough for the heap` ) } )
    : Tree t @ Tree { Many kids }
    : ( Vec String ) v ( vec_new [String] )
    ( vec_push [String] v ( string_from `the first text, long enough for the heap` ) )
    : ( Vec ( Vec String ) ) vs ( vec_new [( Vec String )] )
    ( vec_push [( Vec String )] vs ( mem_dup v ) )
    ( say `in an arm, blocks` ( per_op \ → v { ?? ( in_an_arm t 0 ) { T x → {} F _ → { ( nurl_panic `not found` ) } } } ) )
    ( nurl_println ( string_data ( or_its_own v T ) ) )
    ( nurl_println ( string_data ( or_its_own v F ) ) )
    ( nurl_println ( string_data ( in_a_loop vs ) ) )
    ( nurl_println ( string_data ( of_a_local v T F ) ) )
    ( nurl_println ( string_data ( of_a_local v T T ) ) )
    ^ 0
}
