// AGORA-1644: `raw_of` can be neither translated nor assumed (an unsafe
// function that hands back a raw pointer), so it has no term, nor has
// `shown`, which calls it, nor `main`'s body: `main` is an open stub. The
// other functions are checked all the same.
$ `stdlib/core/vec.nu`

unsafe @ raw_of * u p → *u { ^ p }

unsafe @ shown s t → i {
    : *u p ( raw_of # *u t )
    ( nurl_print # s p )
    ^ 1
}

@ total ( Vec i ) v → i {
    : ~ i sum 0
    : ~ i k 0
    ~ < k ( vec_len [i] v ) {
        = sum + sum ( vec_at [i] v k )
        = k + k 1
    }
    ^ sum
}

@ filled i n → ( Vec i ) {
    : ( Vec i ) v ( vec_new [i] )
    : ~ i k 0
    ~ < k n { ( vec_push [i] v k ) = k + k 1 }
    ^ v
}

@ main → i {
    : ( Vec i ) v ( filled 5 )
    ( nurl_println_int + ( total v ) ( shown `x\n` ) )
    ^ 0
}
