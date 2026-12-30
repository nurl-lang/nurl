// diag_sealed_field_changed_through_a_view.nu — see diag_sealed_field_changed.nu:
// a Slice of a sealed Vec, bound first and narrowed.
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

raw : Seal { ( Vec u ) one }

unsafe @ seal_new → Seal { ^ @ Seal { ( vec_zeroed [u] 4 ) } }

@ main → i {
    : ~ Seal q ( seal_new )
    : ( Slice u ) w ( slice_window [u] ( slice_from_vec [u] . q one ) 0 2 )
    ( slice_put [u] w 0 # u 1 )
    ^ 0
}
