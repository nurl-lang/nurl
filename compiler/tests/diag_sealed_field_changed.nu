// diag_sealed_field_changed.nu — a `raw` struct is changed by unsafe code only,
// whichever library function would do it, and through whatever lends the field:
// a list of names knew vec_push and not vec_put (AGORA-2096).
$ `stdlib/core/vec.nu`

raw : Seal { ( Vec u ) one }

unsafe @ seal_new → Seal { ^ @ Seal { ( vec_zeroed [u] 4 ) } }

@ main → i {
    : ~ Seal q ( seal_new )
    ( vec_put [u] . q one 0 # u 1 )
    ^ 0
}
