// slice_of_a_string_made_in_the_argument_kept_by_a_function_compiled_later: `( keep ( slice_of_str ( mk … ) ) out )` where keep stands below its caller and stores the slice through a generic compiled later still
// AGORA-1498: the vector outlives the string: refused, as when keep stands above its caller
// main 3eef0e3e: refused.
// map: §2.13 | A2 | rejected | - | AGORA-1498: a slice over a raw string made in its argument, kept by a function compiled after its caller
$ `stdlib/core/string.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/vec.nu`

@ mk s a → s { ^ ( nurl_str_cat a `x` ) }

@ use ( Vec ( Slice u ) ) out → v { ( keep ( slice_of_str ( mk `hello` ) ) out ) }

@ keep ( Slice u ) a ( Vec ( Slice u ) ) out → v { ( put [( Slice u )] out a ) }

@ put [A] ( Vec A ) v A x → v { ( vec_push [A] v x ) }

@ main → i {
    : ( Vec ( Slice u ) ) out ( vec_new [( Slice u )] )
    ( use out )
    ?? ( vec_get [( Slice u )] out 0 ) { T v → { ( nurl_println_int # i ( slice_byte v 0 ) ) } F → {} }
    ^ 0
}
