// views_of_a_wide_struct_handed_back_in_another_order: a function names a struct of ten views in its argument and hands back one with the same views in another order, and one is read after its value was given another
// One loan in more places of a value than are told apart is held by the whole value: where in it is not known, though the type is the same.
// map: §2.13 | A2 | rejected | - | AGORA-2254: a function names a struct of ten views in its argument and hands back one with the same views in another order, and one is read after its value was given another
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ load i k → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v k ) ( vec_push [i] v + k 1 ) ^ v }

: Row { ( Slice i ) f0 ( Slice i ) f1 ( Slice i ) f2 ( Slice i ) f3 ( Slice i ) f4 ( Slice i ) f5 ( Slice i ) f6 ( Slice i ) f7 ( Slice i ) f8 ( Slice i ) f9 }

: Table { Row top i n }

@ turn Table t → Row { : Row r . t top ^ @ Row { . r f9 . r f8 . r f7 . r f6 . r f5 . r f4 . r f3 . r f2 . r f1 . r f0 } }

@ main → i {
    : ( Vec i ) v ( load 10 )
    : ~ ( Vec i ) w ( load 20 )
    : Row a @ Row { ( slice_from_vec [i] w ) ( slice_from_vec [i] v ) ( slice_from_vec [i] v ) ( slice_from_vec [i] v ) ( slice_from_vec [i] v ) ( slice_from_vec [i] v ) ( slice_from_vec [i] v ) ( slice_from_vec [i] v ) ( slice_from_vec [i] v ) ( slice_from_vec [i] v ) }
    : Row b ( turn @ Table { a 1 } )
    = w ( load 90 )
    ( nurl_println_int ( first . b f9 ) )
    ^ 0
}
