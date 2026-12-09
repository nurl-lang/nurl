// borrow_field_path_aliased_mut.nu — no other argument of a call may
// reach what the call changes, compared by argument PATH (AGORA-1178).
//
// `( f . s v . s v )` hands `f` one Vec twice, by value and `inout`, and
// `= s ( vec_new [i] )` inside `f` frees the block the by-value argument
// still reads. The ownership engine (the default) refuses each positive
// case below; `--walk-decides` refuses them too since AGORA-1178 (its
// summary rule asked about an argument the callee gives a new value only
// when a program enum payload had been read in place).
//
// Four positive cases (each refused) and two controls: fields apart
// (`. s v` beside `. s w`) do not alias.

$ `stdlib/core/vec.nu`

: S { ( Vec i ) v ( Vec i ) w }
: Mid { S q }
: Top { Mid r }

@ f ( Vec i ) a inout ( Vec i ) s → i {
    = s ( vec_new [i] )
    ^ ( vec_len [i] a )
}

@ f2 inout ( Vec i ) s ( Vec i ) a → i {
    = s ( vec_new [i] )
    ^ ( vec_len [i] a )
}

@ g ( Vec i ) a inout S s → i {
    = . s v ( vec_new [i] )
    ^ ( vec_len [i] a )
}

@ h ( Vec i ) a inout Mid m → i {
    = . m q @ S { ( vec_new [i] ) ( vec_new [i] ) }
    ^ ( vec_len [i] a )
}

@ main → i {
    : ~ S s @ S { ( vec_new [i] ) ( vec_new [i] ) }
    ( vec_push [i] . s v 7 )
    : ~ Top u @ Top { @ Mid { @ S { ( vec_new [i] ) ( vec_new [i] ) } } }
    ( vec_push [i] . . . u r q v 7 )

    // POSITIVE — one field, by value and `inout`.
    : i r1 ( f . s v . s v )
    // POSITIVE — the same, the `inout` one first.
    : i r2 ( f2 . s v . s v )
    // POSITIVE — a field by value beside its whole binding `inout`.
    : i r3 ( g . s v s )
    // POSITIVE — a field three deep beside the field holding it `inout`.
    : i r4 ( h . . . u r q v . u r )

    // CONTROL — two fields of one binding: apart, no aliasing.
    : i c1 ( f . s w . s v )
    : i c2 ( f2 . s v . s w )

    ^ + + + + + r1 r2 r3 r4 c1 c2
}
