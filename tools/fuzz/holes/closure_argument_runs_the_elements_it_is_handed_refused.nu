// closure_argument_runs_the_elements_it_is_handed_refused: vec_each over a Vec of closures, with a closure that runs each: one replaces what is viewed
// What a closure does to its arguments was done to them, but not what it runs of them.
// map: §2.11 | A2 | rejected | - | AGORA-2254: vec_each over a Vec of closures, with a closure that runs each: one replaces what is viewed
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 7 )
    : ( Rc ( Vec i ) ) r ( rc_new [( Vec i )] v )
    : ( Vec ( @ i ) ) fs ( vec_new [( @ i )] )
    ( vec_push [( @ i )] fs \ → i { ( rc_set [( Vec i )] r ( vec_new [i] ) ) ^ 0 } )
    : ( Slice i ) w ( slice_from_vec [i] ( rc_get [( Vec i )] r ) )
    ( vec_each [( @ i )] fs \ ( @ i ) g → v { : i y ( g ) } )
    ^ ( first w )
}
