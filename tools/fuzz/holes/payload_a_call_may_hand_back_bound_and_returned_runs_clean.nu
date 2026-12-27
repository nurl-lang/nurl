// payload_a_call_may_hand_back_bound_and_returned_runs_clean: `?? q { T a → { : P z ( pick c a )  ^ z } … }`, `pick` hands back `a` or a value of its own.
// Guard for AGORA-1918: where it made its own, `q` was taken for moved with it, and nothing released `q`: a leak.
// map: §7.6 | A2 | runs-clean | - | the option of a payload that a call may hand back is moved only where the call did
$ `stdlib/core/vec.nu`

: P { ( Vec i ) v i n }

@ mk i n → P {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v n )
    ^ @ P { v n }
}

@ us P x → i { ^ + . x n ( vec_len [i] . x v ) }

@ pick b c P x → P { ? c { ^ x } {} ^ ( mk 9 ) }

@ f b c → P {
    : ?P q @ ?P { T ( mk 1 ) }
    ?? q { T a → { : P z ( pick c a ) ^ z } F → { ^ ( mk 4 ) } }
}

@ main → i {
    ( nurl_println_int + ( us ( f T ) ) ( us ( f F ) ) )
    ^ 0
}
