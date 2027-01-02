// dyn_runs_what_its_own_closure_hands_back_refused: a method of a trait object runs what the closure in it made
// map: §2.11 | A2 | rejected | - | AGORA-2270: a method of a trait object runs what the closure in it made
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ mk i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ grow ( Vec i ) p → v { : ~ i k 0 ~ < k 1000 { ( vec_push [i] p k ) = k + k 1 } }

% Hn [T] { @ hn T h ( Vec i ) x → v }

: St { ( @ ( @ v ( Vec i ) ) i ) f }

% Hn St { @ hn St h ( Vec i ) x → v { : ( @ ( @ v ( Vec i ) ) i ) m . h f : ( @ v ( Vec i ) ) g ( m 3 ) ( g x ) } }

@ main → i {
    : %Hn d ( dyn Hn @ St { \ i n → ( @ v ( Vec i ) ) { ^ \ ( Vec i ) p → v { ( grow p ) } } } )
    : ( Vec i ) v ( mk 7 )
    : ( Slice i ) w ( slice_from_vec [i] v )
    ( hn d v )
    ^ ( first w )
}
