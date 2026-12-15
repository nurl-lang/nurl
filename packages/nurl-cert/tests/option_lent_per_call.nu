// vec_get answers per call (`retdyn`): the element lent, or a `None` it makes. Its `None` holds nothing (no `retost`), so the result is the lend it is on the other calls: a stub lending its `Vec`, and its callers translate (AGORA-1197).
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

@ first_len ( Vec String ) v → i {
    ?? ( vec_get [String] v 0 ) {
        T x → { ^ ( string_len x ) }
        F → { ^ 0 }
    }
}

@ main → i {
    : ~ ( Vec String ) v ( vec_new [String] )
    ( vec_push [String] v ( string_from `ab` ) )
    ^ ( first_len v )
}
