// view_read_in_two_steps_out_of_an_argument_handed_back_in_a_struct: a function names a struct field of its argument, puts a view out of that into a struct it hands back, and the view is read after what it views was given another value
// The view comes from some part of the field, which one is not said: the caller takes every view of the field as held there.
// map: §2.13 | A2 | rejected | - | AGORA-2254: a function names a struct field of its argument, puts a view out of that into a struct it hands back, and the view is read after what it views was given another value
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

: Shelf { ( Slice i ) front ( Slice i ) back i n }

: Room { i a Shelf shelf ( Slice i ) door }

: Hall { Shelf first i b }

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ load i k → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v k ) ( vec_push [i] v + k 1 ) ^ v }

@ view ( Rc ( Vec i ) ) r → ( Slice i ) { ^ ( slice_from_vec [i] ( rc_get [( Vec i )] r ) ) }

@ turn Room r → Shelf { : Shelf s . r shelf ^ @ Shelf { . s back . s front 3 } }

@ main → i {
    : ( Rc ( Vec i ) ) r ( rc_new [( Vec i )] ( load 8 ) )
    : ( Rc ( Vec i ) ) q ( rc_new [( Vec i )] ( load 9 ) )
    : Shelf s ( turn @ Room { 1 @ Shelf { ( view r ) ( view q ) 1 } ( view q ) } )
    ( rc_set [( Vec i )] r ( load 5 ) )
    ( nurl_println_int ( first . s back ) )
    ^ 0
}
