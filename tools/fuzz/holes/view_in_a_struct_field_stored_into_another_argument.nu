// view_in_a_struct_field_stored_into_another_argument: a function stores a struct field of one argument into another argument, and the view in it is read after what it views was given another value
// What a store leaves in an argument is said by the part it came from, as a result is.
// map: §2.13 | A2 | rejected | - | AGORA-2254: a function stores a struct field of one argument into another argument, and the view in it is read after what it views was given another value
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

: Shelf { ( Slice i ) front ( Slice i ) back i n }

: Room { i a Shelf shelf ( Slice i ) door }

: Hall { Shelf first i b }

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ load i k → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v k ) ( vec_push [i] v + k 1 ) ^ v }

@ view ( Rc ( Vec i ) ) r → ( Slice i ) { ^ ( slice_from_vec [i] ( rc_get [( Vec i )] r ) ) }

@ refit inout Hall h Room r → v { = . h first . r shelf }

@ main → i {
    : ( Rc ( Vec i ) ) r ( rc_new [( Vec i )] ( load 8 ) )
    : ( Rc ( Vec i ) ) q ( rc_new [( Vec i )] ( load 9 ) )
    : ~ Hall h @ Hall { @ Shelf { ( view q ) ( view q ) 1 } 2 }
    : Room m @ Room { 1 @ Shelf { ( view r ) ( view q ) 1 } ( view q ) }
    ( refit h m )
    ( rc_set [( Vec i )] r ( load 5 ) )
    ( nurl_println_int ( first . . h first front ) )
    ^ 0
}
