// closure_of_any_of_three_releases_its_capture_once_runs_clean: a closure that may be any of three holds one value, whose drop reads its view and then replaces what it views: released once
// One after the other, the three read what the first had ended.
// map: §2.14 | A2 | runs-clean | - | AGORA-2254: a closure that may be any of three holds one value, whose drop reads its view and then replaces what it views: released once
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

: Rd { ( Slice i ) vw }

% Drop Rd { @ drop Rd d → v { ( nurl_println_int ( first . d vw ) ) } }

: Wr { ( Rc ( Vec i ) ) r }

% Drop Wr { @ drop Wr d → v { ( rc_set [( Vec i )] . d r ( vec_new [i] ) ) } }

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

: RW { ( Rc ( Vec i ) ) r ( Slice i ) vw }

% Drop RW { @ drop RW d → v { ( nurl_println_int ( first . d vw ) ) ( rc_set [( Vec i )] . d r ( vec_new [i] ) ) } }

@ both sink RW x → ( @ i ) { ^ \ → i { ^ ( first . x vw ) } }

@ wrap sink ( @ i ) a i k → ( @ i ) { ? == k 1 { ^ \ → i { ^ + ( a ) 1 } } {} ? == k 2 { ^ \ → i { ^ + ( a ) 2 } } {} ^ \ → i { ^ + ( a ) k } }

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 7 )
    : ( Rc ( Vec i ) ) r ( rc_new [( Vec i )] v )
    : ( Rc ( Vec i ) ) q ( rc_clone [( Vec i )] r )
    : ( @ i ) g ( wrap ( both @ RW { ( rc_clone [( Vec i )] r ) ( slice_from_vec [i] ( rc_get [( Vec i )] q ) ) } ) ( nurl_argc ) )
    ( nurl_println_int ( g ) )
    ^ 0
}
