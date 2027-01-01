// closure_runs_its_makers_callers_closure_and_then_reads_refused: a closure makes another, over a closure of its maker's and a view of what both hold: that one runs the first and then reads the view
// A closure of unknown body that a known one runs ended nothing that the known one reads.
// map: §2.11 | A2 | rejected | - | AGORA-2254: a closure makes another, over a closure of its maker's and a view of what both hold: that one runs the first and then reads the view
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ both sink ( @ i ) run ( Slice i ) w → ( @ i ) { ^ \ → i { : i x ( run ) ^ + x ( first w ) } }

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 7 )
    : ( @ i ) inner \ → i { : ~ i k 0 ~ < k 1000 { ( vec_push [i] v k ) = k + k 1 } ^ 0 }
    : ( @ i ) h \ → i {
        : ( @ i ) authed ( both \ → i { ^ ( inner ) } ( slice_from_vec [i] v ) )
        ^ ( authed )
    }
    ( nurl_println_int ( h ) )
    ^ 0
}
