// closure_runs_an_element_on_its_capture_through_a_callee_refused: …an element of a Vec that it put its parameter into
// map: §2.11 | A2 | rejected | - | AGORA-2270: …an element of a Vec that it put its parameter into
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ mk i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ grow ( Vec i ) p → v { : ~ i k 0 ~ < k 1000 { ( vec_push [i] p k ) = k + k 1 } }

@ look ( Vec i ) p → v { ( nurl_println_int ( vec_len [i] p ) ) }

: Wr { ( Rc ( Vec i ) ) r }

% Drop Wr { @ drop Wr d → v { ( rc_set [( Vec i )] . d r ( mk 3 ) ) } }

@ writer sink Wr x → ( @ i ) { ^ \ → i { ^ ( rc_strong [( Vec i )] . x r ) } }

: Rd { ( Slice i ) vw }

% Drop Rd { @ drop Rd d → v { ( nurl_println_int ( first . d vw ) ) } }

@ reader sink Rd x → ( @ i ) { ^ \ → i { ^ ( first . x vw ) } }

@ ap ( Vec ( @ v ( Vec i ) ) ) q ( Vec i ) x → v { ~ f q { ( f x ) } }

@ main → i {
    : ( Vec i ) v ( mk 7 )
    : ( Slice i ) w ( slice_from_vec [i] v )
    : ( @ v ( @ v ( Vec i ) ) ) u \ ( @ v ( Vec i ) ) p → v { : ( Vec ( @ v ( Vec i ) ) ) q ( vec_new [( @ v ( Vec i ) )] ) ( vec_push [( @ v ( Vec i ) )] q p ) ( ap q v ) }
    ( u \ ( Vec i ) x → v { ( grow x ) } )
    ^ ( first w )
}
