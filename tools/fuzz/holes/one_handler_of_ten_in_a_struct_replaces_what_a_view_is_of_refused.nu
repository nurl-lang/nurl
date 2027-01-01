// one_handler_of_ten_in_a_struct_replaces_what_a_view_is_of_refused: a struct of ten closures that captured one Rc: the run of one of them replaces its payload while it is viewed
// As one_closure_body_in_sixteen_places_grows_what_a_view_is_of_refused, with the closures in fields: the Rc was held by the struct, and by none of them.
// map: §2.10 | A2 | rejected | - | AGORA-2254: a struct of ten closures that captured one Rc: the run of one of them replaces its payload while it is viewed
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ setter ( Rc ( Vec i ) ) x → ( @ i ) { ^ \ → i { ( rc_set [( Vec i )] x ( vec_new [i] ) ) ^ 0 } }

: Handlers { ( @ i ) a ( @ i ) b ( @ i ) c ( @ i ) d ( @ i ) e ( @ i ) f ( @ i ) g ( @ i ) h ( @ i ) j ( @ i ) k }

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 7 )
    : ( Rc ( Vec i ) ) r ( rc_new [( Vec i )] v )
    : Handlers hs @ Handlers { ( setter r ) ( setter r ) ( setter r ) ( setter r ) ( setter r ) ( setter r ) ( setter r ) ( setter r ) ( setter r ) ( setter r ) }
    : ( Slice i ) w ( slice_from_vec [i] ( rc_get [( Vec i )] r ) )
    : ( @ i ) one . hs e
    : i z ( one )
    ^ + z ( first w )
}
