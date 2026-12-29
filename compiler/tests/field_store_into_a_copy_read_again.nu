// field_store_into_a_copy_read_again.nu — a struct bound from what a call
// lends, a field, an option's payload or a loop's element is a copy. A store
// into it is kept where the copy is read again: put back, printed, read in
// the loop's next round, by a closure or a `;` made before the store. (One
// nothing reads is an error: diag_lost_field_store.)
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/io.nu`

: App { String name i n }

@ mk → App { ^ @ App { ( string_from `made by mk, long enough for a heap buffer` ) 3 } }

// The store is read in the loop's next round, before it in the text.
@ in_the_next_round App a → i {
    : ~ i sum 0
    : ~ i k 0
    ~ < k 3 {
        = sum + sum . a n
        = . a n 100
        = k + k 1
    }
    ^ sum
}

@ by_a_closure App a → i {
    : ~ App b ( mem_dup a )
    : ( @ i ) f \ → i { ^ . b n }
    = . b n 21
    ^ ( f )
}

@ by_a_defer App a → v {
    : ~ App b ( mem_dup a )
    ; { ( nurl_println_int . b n ) }
    = . b n 22
}

// …of a copy of what a call lends.
@ of_a_lend_by_a_closure ( Vec App ) ps → i {
    : ~ App b ( vec_at [App] ps 0 )
    : ( @ i ) f \ → i { ^ . b n }
    = . b n 23
    ^ ( f )
}

@ of_a_lend_by_a_defer ( Vec App ) ps → v {
    : ~ App b ( vec_at [App] ps 0 )
    ; { ( nurl_println_int . b n ) }
    = . b n 24
}

@ main → i {
    : ( Vec App ) ps ( vec_new [App] )
    ( vec_push [App] ps @ App { ( string_from `the old name, long enough for a heap buffer` ) 1 } )
    // An owned copy is a value of its own.
    : App d ( mem_dup ( vec_at [App] ps 0 ) )
    = . d n 8
    ( nurl_println_int . d n )
    // `=` gave the binding a value of its own first.
    : ~ App r ( vec_at [App] ps 0 )
    = r @ App { ( string_from `a fresh value, long enough for a heap buffer` ) 2 }
    = . r n 9
    ( nurl_println_int . r n )
    // A struct the call made.
    : App m ( mk )
    = . m n 10
    ( nurl_println_int . m n )
    // The copy is put back where it lives.
    : ~ App t ( vec_at [App] ps 0 )
    = . t n 11
    ( vec_put [App] ps 0 t )
    ( nurl_println_int . ( vec_at [App] ps 0 ) n )
    // The copy is read after the store.
    : App c ( vec_at [App] ps 0 )
    = . c n 12
    ( nurl_println_int . c n )
    // An option's payload, put back.
    ?? ( vec_get [App] ps 0 ) { T o → { = . o n 13 ( vec_put [App] ps 0 o ) } F _ → {} }
    ( nurl_println_int . ( vec_at [App] ps 0 ) n )
    // A loop's element, read after the store.
    ~ q ps { = . q n + . q n 1 ( nurl_println_int . q n ) }
    ( nurl_println_int ( in_the_next_round ( vec_at [App] ps 0 ) ) )
    ( nurl_println_int ( by_a_closure ( vec_at [App] ps 0 ) ) )
    ( by_a_defer ( vec_at [App] ps 0 ) )
    ( nurl_println_int ( of_a_lend_by_a_closure ps ) )
    ( of_a_lend_by_a_defer ps )
    ^ 0
}
