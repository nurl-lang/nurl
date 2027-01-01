// view_of_a_part_of_a_literal_argument_handed_back_refused: a view of a field of a literal that is a call's argument is handed back
// The fields of a literal went right after the call it was handed to, whatever the result viewed.
// map: §2.8 | A2 | rejected | - | AGORA-2254: a view of a field of a literal that is a call's argument is handed back
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

: Sh { ( Vec i ) s }

@ one i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ view Sh h → ( Slice i ) { ^ ( slice_from_vec [i] . h s ) }

@ made → ( Slice i ) { ^ ( view @ Sh { ( one 7 ) } ) }

@ main → i { : ( Slice i ) w ( made ) ^ ( first w ) }
