// closure_eight_closures_deep_releases_its_capture_once_runs_clean: the release of a closure eight closures deep runs one destructor, which reads a view and then replaces what it views
// Closures whose order is not known are released twice, each after each other one: where one destructor runs, there is no other, and its own effects come after its reads.
// map: §2.14 | A2 | runs-clean | - | AGORA-2254: one destructor eight closures deep reads its view and then replaces what it views
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

: RW { ( Rc ( Vec i ) ) r ( Slice i ) vw }

% Drop RW { @ drop RW d → v { ( nurl_println_int ( first . d vw ) ) ( rc_set [( Vec i )] . d r ( vec_new [i] ) ) } }

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ both sink RW x → ( @ i ) { ^ \ → i { ^ ( first . x vw ) } }

@ keep i n sink ( @ i ) b → ( @ i ) { ^ \ → i { ^ + n ( b ) } }

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 7 )
    : ( Rc ( Vec i ) ) r ( rc_new [( Vec i )] v )
    : ( Rc ( Vec i ) ) q ( rc_clone [( Vec i )] r )
    : ( @ i ) g ( keep 1 ( keep 2 ( keep 3 ( keep 4 ( keep 5 ( keep 6 ( keep 7 ( keep 8 ( both @ RW { ( rc_clone [( Vec i )] r ) ( slice_from_vec [i] ( rc_get [( Vec i )] q ) ) } ) ) ) ) ) ) ) ) )
    ( nurl_println_int ( g ) )
    ^ 0
}
