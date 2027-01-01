// closure_by_pointer_eight_closures_deep_given_another_refused: as closure_by_pointer_given_another_grows_what_a_view_is_of_refused, eight closures deep
// The runs of closures that run closures were followed eight deep.
// map: §2.10 | A2 | rejected | - | AGORA-2254: as closure_by_pointer_given_another_grows_what_a_view_is_of_refused, eight closures deep
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 7 )
    : ( Rc ( Vec i ) ) r ( rc_new [( Vec i )] v )
    : i z ( nurl_argc )
    : ~ ( @ i ) h \ → i { ^ 0 }
    : ( @ i ) g0 \ → i { ? > z 8 { = h \ → i { ^ 3 } } {} ^ ( h ) }
    : ( @ i ) g1 \ → i { ^ ( g0 ) }
    : ( @ i ) g2 \ → i { ^ ( g1 ) }
    : ( @ i ) g3 \ → i { ^ ( g2 ) }
    : ( @ i ) g4 \ → i { ^ ( g3 ) }
    : ( @ i ) g5 \ → i { ^ ( g4 ) }
    : ( @ i ) g6 \ → i { ^ ( g5 ) }
    : ( @ i ) g7 \ → i { ^ ( g6 ) }
    : ( @ i ) g8 \ → i { ^ ( g7 ) }
    = h \ → i { ( rc_set [( Vec i )] r ( vec_new [i] ) ) ^ 0 }
    : ( Slice i ) w ( slice_from_vec [i] ( rc_get [( Vec i )] r ) )
    : i y ( g8 )
    ^ + y ( first w )
}
