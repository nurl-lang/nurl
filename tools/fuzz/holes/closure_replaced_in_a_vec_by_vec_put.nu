// closure_replaced_in_a_vec_by_vec_put: `vec_put` replaces a closure whose capture has a `% Drop` that replaces what is viewed
// A library function whose summary is declared releases what it replaces, whatever its body shows.
// map: §2.11 | A2 | rejected | - | AGORA-2270: `vec_put` replaces a closure whose capture has a `% Drop` that replaces what is viewed
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

: Wr { ( Rc ( Vec i ) ) r }

% Drop Wr { @ drop Wr d → v { ( rc_set [( Vec i )] . d r ( vec_new [i] ) ) } }

@ writer sink Wr x → ( @ i ) { ^ \ → i { ^ ( rc_strong [( Vec i )] . x r ) } }

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 7 )
    : ( Rc ( Vec i ) ) r ( rc_new [( Vec i )] v )
    : ( Vec ( @ i ) ) fs ( vec_new [( @ i )] )
    ( vec_push [( @ i )] fs ( writer @ Wr { ( rc_clone [( Vec i )] r ) } ) )
    : ( Slice i ) w ( slice_from_vec [i] ( rc_get [( Vec i )] r ) )
    ( vec_put [( @ i )] fs 0 \ → i { ^ 0 } )
    ^ ( first w )
}
