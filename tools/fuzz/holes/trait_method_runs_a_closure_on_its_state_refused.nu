// trait_method_runs_a_closure_on_its_state_refused: a trait object hands its state to the caller's closure
// map: §2.11 | A2 | rejected | - | AGORA-2270: a trait object hands its state to the caller's closure
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ mk i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ grow ( Vec i ) p → v { : ~ i k 0 ~ < k 1000 { ( vec_push [i] p k ) = k + k 1 } }

% Hn [T] { @ hn T h ( @ v ( Vec i ) ) f → v }

: St { ( Rc ( Vec i ) ) q }

% Hn St { @ hn St h ( @ v ( Vec i ) ) f → v { ( f ( rc_get [( Vec i )] . h q ) ) } }

@ main → i {
    : ( Rc ( Vec i ) ) r ( rc_new [( Vec i )] ( mk 7 ) )
    : %Hn d ( dyn Hn @ St { ( rc_clone [( Vec i )] r ) } )
    : ( Slice i ) w ( slice_from_vec [i] ( rc_get [( Vec i )] r ) )
    ( hn d \ ( Vec i ) p → v { ( grow p ) } )
    ^ ( first w )
}
