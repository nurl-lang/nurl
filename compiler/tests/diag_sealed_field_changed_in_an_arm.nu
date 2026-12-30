// diag_sealed_field_changed_in_an_arm.nu — see diag_sealed_field_changed.nu: an
// element that `??` takes out of a sealed Vec of Vecs.
$ `stdlib/core/vec.nu`

raw : Seal { ( Vec ( Vec u ) ) bufs }

unsafe @ seal_new → Seal { ^ @ Seal { ( vec_new [( Vec u )] ) } }

@ main → i {
    : ~ Seal q ( seal_new )
    ?? ( vec_get [( Vec u )] . q bufs 0 ) { T w → ( vec_push [u] w # u 1 ) F → {} }
    ^ 0
}
