// inout_field_rebuilt_from_its_own_sub_field_in_one_statement_runs_clean: `= . h in ( rebuild . . h in buf )` with `rebuild` taking the buffer and building a new `Inner` from it, `h` an `inout` parameter.
// Guard for AGORA-1061: the call takes `. . h in buf` (its row is walked before the store's), and the store into `. h in` gives it a value again.
// main 76f8d11: refused (use of partly moved value 'h').
// map: §2.12 | A2 | runs-clean | - | AGORA-1061 guard: a field rebuilt in one statement from the sub-field a sink takes
$ `stdlib/core/vec.nu`

: Inner { ( Vec u ) buf }
: Holder { Inner in }

@ rebuild sink ( Vec u ) v → Inner { ^ @ Inner { v } }

@ cycle inout Holder h → v {
    = . h in ( rebuild . . h in buf )
}

@ main → i { : ~ Holder h @ Holder { @ Inner { ( vec_new [u] ) } } ( cycle h ) ^ 0 }
