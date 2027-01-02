// dyn_runs_what_a_closure_hands_back_runs_clean: a method of a trait object runs what its closure argument made
// map: §2.11 | A2 | runs-clean | - | guard: AGORA-2270: a method of a trait object runs what its closure argument made
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ mk i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ look ( Vec i ) p → v { ( nurl_println ( nurl_str_int ( vec_len [i] p ) ) ) }

% Hn [T] { @ hn T h ( @ ( @ v ( Vec i ) ) i ) f ( Vec i ) x → v }

: St { i q }

% Hn St { @ hn St h ( @ ( @ v ( Vec i ) ) i ) f ( Vec i ) x → v { : ( @ v ( Vec i ) ) g ( f 3 ) ( g x ) } }

@ main → i {
    : %Hn d ( dyn Hn @ St { 1 } )
    : ( Vec i ) v ( mk 7 )
    : ( Slice i ) w ( slice_from_vec [i] v )
    ( hn d \ i n → ( @ v ( Vec i ) ) { ^ \ ( Vec i ) p → v { ( look p ) } } v )
    ^ ( first w )
}
