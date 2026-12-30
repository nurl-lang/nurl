// diag_sealed_field_view_handed_back.nu — see diag_sealed_field_changed.nu: a
// Slice of a sealed Vec that checked code hands back is written through by
// whoever has it. An unsafe function of the type may hand one out.
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

raw : Seal { ( Vec u ) one }

@ view Seal q → ( Slice u ) { ^ ( slice_from_vec [u] . q one ) }

@ main → i { ^ 0 }
