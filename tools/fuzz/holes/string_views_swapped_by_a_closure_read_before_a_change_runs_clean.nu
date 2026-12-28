// string_views_swapped_by_a_closure_read_before_a_change_runs_clean: …read while the string is as it was (AGORA-1929).
// map: §2.10 | A2 | runs-clean | - | AGORA-1929: what a closure moves in its argument is read as it was before the body changed it
$ `stdlib/core/string.nu`

: S { s a s b }

@ mk s t → String { ^ ( string_from t ) }

@ main → i {
    : ~ String t ( mk `a text long enough for the heap` )
    : ~ S x @ S { ( string_data t ) `` }
    : ~ S y @ S { `` `` }
    : ( @ v inout S ) f \ inout S q → v { : s t . q a = . q a . q b = . q b t }
    ( f x )
    ( nurl_println . x b )
    ^ 0
}
