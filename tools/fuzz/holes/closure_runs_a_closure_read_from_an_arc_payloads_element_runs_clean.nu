// closure_runs_a_closure_read_from_an_arc_payloads_element_runs_clean: a closure made in `run` reads a closure out of
// an element of its parameter - an Arc's payload, handed in with arc_get -
// and runs it. The engine said running a closure nobody here knows grows and
// clears every capture of the closure that runs it, and so changes the Arc's
// payload: refused, though nothing changes it (the closure in the payload
// captured nothing; one that changed what it captured could not have been
// put there, MEMORY.md §6.5). Now a closure's summary says that only of a
// capture taken by pointer or one handed to the run; what the closure in the
// capture does is run where the closure runs (run_cap_invokes, AGORA-869).
// Shape of packages/anomaly's mcp completions and packages/agora's service.
// map: §6.5 | A2 | runs-clean | - | a closure runs a closure read from an element of an Arc's payload
$ `stdlib/core/vec.nu`
$ `stdlib/std/arc.nu`

: C { ( @ i i ) h }
: R { ( Vec C ) cs }

@ run R r i k i a → i {
    : ( Vec i ) sink ( vec_with_cap [i] 1 )
    : ( @ v ) g \ → v {
        ?? ( vec_get [C] . r cs k ) { T c → { : ( @ i i ) h . c h ( vec_push [i] sink ( h a ) ) } F → {} }
    }
    ( g )
    ^ ( vec_len [i] sink )
}

@ main → i {
    : ~ R r @ R { ( vec_new [C] ) }
    ( vec_push [C] . r cs @ C { \ i x → i { ^ + x 1 } } )
    : ( Arc R ) ar ( arc_new [R] r )
    ^ - ( run ( arc_get [R] ar ) 0 41 ) 1
}
