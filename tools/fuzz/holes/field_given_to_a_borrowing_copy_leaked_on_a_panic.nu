// field_given_to_a_borrowing_copy_leaked_on_a_panic: `: ~ R c ( vec_at [R] a 0 )  = . c s ( mk )` and a panic after it: the copy's own field was registered with nothing.
// map: §7.2 | A2 | runs-clean | - | AGORA-1749: a panic releases the field a borrowing copy owns
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/panic.nu`

: R { String s i k }

@ mk → String { ^ ( string_from `on the heap, long enough to be there` ) }

@ f ( Vec R ) a b stop → v {
    : ~ i j 0
    ~ < j 3 {
        : ~ R c ( vec_at [R] a 0 )
        = . c s ( mk )
        ? & stop == j 1 { ( nurl_panic `stop` ) } {}
        = . c s ( mk )
        = . c k ( string_len . c s )
        = j + + j 1 * 0 . c k
    }
}

@ main → i {
    : ( Vec R ) a ( vec_new [R] )
    ( vec_push [R] a @ R { ( mk ) 1 } )
    ( f a F )
    ?? ( recover \ → v { ( f a T ) } ) { T _ → {} F e → { ( nurl_println `caught` ) } }
    ^ 0
}
