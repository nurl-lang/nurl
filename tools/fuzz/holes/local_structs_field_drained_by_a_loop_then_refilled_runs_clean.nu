// local_structs_field_drained_by_a_loop_then_refilled_runs_clean: AGORA-1073 guard — a loop over a Vec field of a local struct hands every element to a sink, which takes the field as a sink does; the field is given a new value and the struct used whole: accepted
// map: §2.5 | A2 | runs-clean | - | AGORA-1073 guard: a local struct's Vec field drained by a loop, refilled, the struct used whole
$ `stdlib/core/vec.nu`
$ `stdlib/std/rc.nu`

: H { ( Vec ( Rc i ) ) items i k }

@ eat sink ( Rc i ) r → v {}

@ count H h → i { ^ + . h k ( vec_len [( Rc i )] . h items ) }

@ main → i {
    : ~ H h @ H { ( vec_new [( Rc i )] ) 1 }
    ( vec_push [( Rc i )] . h items ( rc_new [i] 5 ) )
    ~ x . h items { ( eat x ) }
    = . h items ( vec_new [( Rc i )] )
    ( nurl_println_int ( count h ) )
    ^ 0
}
