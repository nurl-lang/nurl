// closure_in_a_vec_five_structs_deep_reads_a_view_that_ended_refused: a function hands back five structs, one in another, with a Vec of closures in the innermost: one reads a view that has ended
// Held at the Vec's own place, what the closure captured was typed as its length, a number that views nothing.
// map: §2.10 | A2 | rejected | - | AGORA-2254: a function hands back five structs, one in another, with a Vec of closures in the innermost: one reads a view that has ended
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

: Nv { ( Slice i ) vw }
: L4 { ( Vec ( @ i ) ) x }
: L3 { L4 x }
: L2 { L3 x }
: L1 { L2 x }
: L0 { L1 x }

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ nrd sink Nv x → ( @ i ) { ^ \ → i { ^ ( first . x vw ) } }

@ vone ( @ i ) g → ( Vec ( @ i ) ) { : ( Vec ( @ i ) ) v ( vec_new [( @ i )] ) ( vec_push [( @ i )] v g ) ^ v }

@ made sink Nv c → L0 { ^ @ L0 { @ L1 { @ L2 { @ L3 { @ L4 { ( vone ( nrd c ) ) } } } } } }

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 7 )
    : L0 h ( made @ Nv { ( slice_from_vec [i] v ) } )
    : ~ i k 0
    ~ < k 1000 { ( vec_push [i] v k ) = k + k 1 }
    : ( @ i ) g ( vec_at [( @ i )] . . . . . h x x x x x 0 )
    ^ ( g )
}
