// AGORA-1644: `again` calls `main`, which is an open stub, so it has no term
// either.
$ `stdlib/core/vec.nu`

unsafe @ raw_of * u p → *u { ^ p }

@ total ( Vec i ) v → i {
    : ~ i sum 0
    ~ x v { = sum + sum x }
    ^ sum
}

@ again i n → i { ^ ? > n 9 0 ( main ) }

unsafe @ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 9 )
    : *u p ( raw_of # *u `a` )
    ^ + ( again + ( total v ) # i . p 0 ) 0
}
