// view_beside_the_one_that_ended_in_a_struct_handed_back_runs_clean: a function hands back a struct that holds one struct field of its argument, and the view beside the one whose value is gone is read
// The views are in the same parts of the result as in the argument: the other one may be read, and so may what the function did not hand back be ended.
// map: §2.13 | A2 | runs-clean | - | AGORA-2254: a function hands back a struct that holds one struct field of its argument, and the view beside the one whose value is gone is read
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

: Shelf { ( Slice i ) front ( Slice i ) back i n }

: Room { i a Shelf shelf ( Slice i ) door }

: Hall { Shelf first i b }

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ load i k → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v k ) ( vec_push [i] v + k 1 ) ^ v }

@ move_in Room r → Hall { ^ @ Hall { . r shelf 2 } }

@ main → i {
    : ~ ( Vec i ) v ( load 8 )
    : ( Vec i ) w ( load 9 )
    : ~ ( Vec i ) x ( load 7 )
    : Hall h ( move_in @ Room { 1 @ Shelf { ( slice_from_vec [i] v ) ( slice_from_vec [i] w ) 1 } ( slice_from_vec [i] x ) } )
    = x ( load 4 )
    = v ( load 5 )
    ( nurl_println_int ( first . . h first back ) )
    ^ 0
}
