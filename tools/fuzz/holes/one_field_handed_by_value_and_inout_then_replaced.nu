// one_field_handed_by_value_and_inout_then_replaced: `( f . s v . s v )`
// hands `f` one Vec twice, by value and `inout`; `= s ( vec_new [i] )`
// inside `f` frees the block the by-value argument still reads.
// map: §2.10 | A2 | rejected | - | AGORA-1178: a field path passed by value beside the same path `inout`, which the callee gives a new value — the ownership engine refuses it; `--walk-decides` now does too (its summary rule asked about replaced arguments only when a program enum payload was read in place)
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: S { ( Vec i ) v }

@ f ( Vec i ) a inout ( Vec i ) s → i {
    = s ( vec_new [i] )
    ^ ( vec_len [i] a )
}

@ main → i {
    : ~ S s @ S { ( vec_new [i] ) }
    ( vec_push [i] . s v 7 )
    ( nurl_println ( nurl_str_int ( f . s v . s v ) ) )
    ^ 0
}
