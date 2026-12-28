// AGORA-1870: a function no run enters is no part of the certificate's
// term. `raw_of` can be neither translated nor assumed (it is unsafe and
// hands back a raw pointer), and `lonely` calls `lonely_too`: nothing calls
// the first two. The program had no certificate for `raw_of` alone.
$ `stdlib/core/vec.nu`

unsafe @ raw_of * u p → *u { ^ p }

@ lonely_too i x → i { ^ + x 1 }

@ lonely i x → i { ^ ( lonely_too x ) }

@ twice i x → i { ^ * x 2 }

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v ( twice 4 ) )
    ( nurl_println_int ( vec_len [i] v ) )
    ^ 0
}
