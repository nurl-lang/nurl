// inout_field_whose_sub_field_was_taken_stored_whole_runs_clean: `( take . . h in buf )` then `= . h in @ Inner { … }` in a function with `inout Holder h`.
// Guard for AGORA-1061: a store into a field gives every field under it a value again, as an assignment to a binding gives all of its fields one (`__bck_fmv_revive` on the stored path). Before, only the stored path itself was revived, and the function was refused at its end: "its caller gets it back with that field empty".
// main 76f8d11: refused (use of partly moved value 'h').
// map: §2.12 | A2 | runs-clean | - | AGORA-1061 guard: a store into a struct field gives the sub-field a sink took under it a value again
$ `stdlib/core/vec.nu`

: Inner { ( Vec u ) buf }
: Holder { Inner in }

@ take sink ( Vec u ) v → v {}

@ cycle inout Holder h → v {
    ( take . . h in buf )
    = . h in @ Inner { ( vec_new [u] ) }
}

@ main → i { : ~ Holder h @ Holder { @ Inner { ( vec_new [u] ) } } ( cycle h ) ^ 0 }
