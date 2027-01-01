// struct_replaced_whole_through_a_second_name_of_a_part: a `: ~` binding of a part that a function lends out of a struct is handed `inout` to one that gives it a new value with a view in it, and the view is read through the binding after its value was given another
// The binding has a copy of the part: what goes into it is held by the binding, not only by the struct that it names.
// map: §2.4 | A2 | rejected | - | AGORA-2254: a `: ~` binding of a part that a function lends out of a struct is handed `inout` to one that gives it a new value with a view in it
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

: Shelf { ( Slice i ) front ( Slice i ) back }

: Room { i k Shelf shelf }

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ load i k → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v k ) ( vec_push [i] v + k 1 ) ^ v }

@ shelf_of Room r → Shelf { ^ . r shelf }

@ fill inout Shelf s ( Slice i ) x → v { = s @ Shelf { x x } }

@ main → i {
    : ~ ( Vec i ) v ( load 10 )
    : ( Vec i ) w ( load 20 )
    : ~ Room r @ Room { 1 @ Shelf { ( slice_from_vec [i] w ) ( slice_from_vec [i] w ) } }
    : ~ Shelf s ( shelf_of r )
    ( fill s ( slice_from_vec [i] v ) )
    = v ( load 90 )
    ( nurl_println_int ( first . s back ) )
    ^ 0
}
