// float_written_into_a_field_of_a_copied_element_runs_clean: a callee writes a number into `. gd data`, `gd` a copy of an element of `. tp grads` (`vec_get`'s payload), and the caller goes on reading its own copy of the element. The summary cut the change at three steps, `grads[*]` and no further, so it read as a new value of the element's Vec field, which ended the caller's copy; the ownership engine (mode B) refused the read.
// map: §2.10 | A2 | runs-clean | - | AGORA-877: a field of an element changed is a change to that element
$ `stdlib/core/vec.nu`

: Tn { ( Vec f ) data }
: Tape { ( Vec Tn ) grads }

@ gv Tape tp i id → Tn { ^ ?? ( vec_get [Tn] . tp grads id ) { T x → x F → @ Tn { ( vec_new [f] ) } } }

@ acc Tape tp i dst Tn c → v {
    : Tn gd ( gv tp dst )
    ( vec_set [f] . gd data 0 + ( vec_at [f] . gd data 0 ) ( vec_at [f] . c data 0 ) )
}

@ main → i {
    : ~ Tape tp @ Tape { ( vec_new [Tn] ) }
    : ~ ( Vec f ) d ( vec_new [f] )
    ( vec_push [f] d 1.0 )
    ( vec_push [Tn] . tp grads @ Tn { d } )
    : Tn g ( gv tp 0 )
    ( acc tp 0 g )
    ( acc tp 0 g )
    ( nurl_println ( nurl_str_float ( vec_at [f] . g data 0 ) ) )
    ^ 0
}
