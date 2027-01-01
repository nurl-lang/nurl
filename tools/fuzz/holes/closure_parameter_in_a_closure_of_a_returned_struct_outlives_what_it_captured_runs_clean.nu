// closure_parameter_in_a_closure_of_a_returned_struct_outlives_what_it_captured_runs_clean: a function keeps a closure parameter in a closure in a field of its result, which outlives the Rc that the parameter's closure captured
// An owner that stores a closure copies in what it captured, and what the closures in it captured, all the way down: each has a share of its own.
// map: §7.5 | A2 | runs-clean | - | AGORA-2254: a closure parameter kept in a closure in a field of the result has copies of its own of what it captured, however deep
$ `stdlib/core/vec.nu`
$ `stdlib/std/rc.nu`

: Kind { i id ( @ i ) notify }

: Device { i base ( @ i ) load }

@ one i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ keep i n sink ( @ i ) b → ( @ i ) { ^ \ → i { ^ + n ( b ) } }

@ direct ( @ i ) send → Device { ^ @ Device { 1 \ → i { ^ ( send ) } } }

@ over_a_kind i slot sink Kind k → Device { ^ @ Device { slot \ → i { : ( @ i ) n . k notify ^ ( n ) } } }

@ indirect i slot ( @ i ) send → Device { ^ ( over_a_kind slot @ Kind { 1 \ → i { ^ ( send ) } } ) }

@ main → i {
    : ( Vec Device ) ds ( vec_new [Device] )
    : ~ Device kept ( direct \ → i { ^ 0 } )
    {
        : ( Rc ( Vec i ) ) un ( rc_new [( Vec i )] ( one 7 ) )
        = kept ( direct ( keep 3 \ → i { ^ ( vec_len [i] ( rc_get [( Vec i )] un ) ) } ) )
        ( vec_push [Device] ds ( indirect 2 \ → i { ^ ( vec_len [i] ( rc_get [( Vec i )] un ) ) } ) )
        ( vec_push [Device] ds ( direct ( keep 1 ( keep 2 \ → i { ^ ( vec_len [i] ( rc_get [( Vec i )] un ) ) } ) ) ) )
    }
    : ( @ i ) own . kept load
    : ~ i sum ( own )
    : ~ i k 0
    ~ < k ( vec_len [Device] ds ) { : ( @ i ) f . ( vec_at [Device] ds k ) load = sum + sum ( f ) = k + k 1 }
    ( nurl_println_int sum )
    ^ 0
}
