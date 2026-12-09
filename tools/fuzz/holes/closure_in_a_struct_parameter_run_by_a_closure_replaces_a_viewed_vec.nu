// closure_in_a_struct_parameter_run_by_a_closure_replaces_a_viewed_vec: `run` makes a closure that runs the closure
// its struct parameter holds (`: qq . s q ( qq )`); main hands it a struct
// whose closure gives main's `: ~` Vec a new value by pointer, while main
// holds a slice of the Vec across the call. The engine (the default build)
// dropped the closure body's run of what its capture held: `run`'s summary
// said nothing of the struct's closures, so main never ran them, and the
// slice was read after its buffer was released. ASan: heap-use-after-free.
// Closed: what a closure body runs of what its capture holds runs where the
// closure runs - the closures the capture's place holds, or, for a
// parameter's, the summary's invokes, which the callers run
// (run_cap_invokes, AGORA-869). `--walk-decides` refused it already.
// map: §2.11 | A2 | rejected | - | a closure runs the closure a struct parameter holds, which replaces a Vec the caller views (UAF)
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/io.nu`

: S { ( @ v ) q }

@ run S s → v {
    : ( @ v ) g \ → v { : ( @ v ) qq . s q ( qq ) }
    ( g )
}

@ main → i {
    : ~ ( Vec i ) x ( vec_new [i] )
    ( vec_push [i] x 1 )
    : ( @ v ) q \ → v { : ( Vec i ) y ( vec_new [i] ) ( vec_push [i] y 7 ) = x y }
    : ( Slice i ) w ( slice_from_vec [i] x )
    ( run @ S { q } )
    ( nurl_println_int ( slice_at [i] w 0 ) )
    ^ 0
}
