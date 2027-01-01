// view_in_a_struct_field_handed_back_in_another_struct: a function hands back a struct that holds one struct field of its argument, and the view in that field is read after what it views was given another value
// The summary says which part of the argument the result holds: the views in it are in the same parts there.
// map: §2.13 | A2 | rejected | - | AGORA-2254: a function hands back a struct that holds one struct field of its argument, and the view in that field is read after what it views was given another value
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

: Shelf { ( Slice i ) front ( Slice i ) back i n }

: Room { i a Shelf shelf ( Slice i ) door }

: Hall { Shelf first i b }

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ load i k → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v k ) ( vec_push [i] v + k 1 ) ^ v }

@ view ( Rc ( Vec i ) ) r → ( Slice i ) { ^ ( slice_from_vec [i] ( rc_get [( Vec i )] r ) ) }

@ move_in Room r → Hall { ^ @ Hall { . r shelf 2 } }

@ main → i {
    : ( Rc ( Vec i ) ) r ( rc_new [( Vec i )] ( load 8 ) )
    : ( Rc ( Vec i ) ) q ( rc_new [( Vec i )] ( load 9 ) )
    : Hall h ( move_in @ Room { 1 @ Shelf { ( view r ) ( view q ) 1 } ( view q ) } )
    ( rc_set [( Vec i )] r ( load 5 ) )
    ( nurl_println_int ( first . . h first front ) )
    ^ 0
}
