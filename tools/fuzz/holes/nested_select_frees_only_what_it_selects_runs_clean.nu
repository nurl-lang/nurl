// nested_select_frees_only_what_it_selects_runs_clean: the control of nested_select_frees_the_owner_it_selects_twice - the binding a nested select is given is freed, and the owner it may select is not used again: one release on every path.
// map: §2.2 | A2 | runs-clean | - | AGORA-1118: control
$ `stdlib/core/vec.nu`

@ nested i c → i {
    : ( Vec i ) a ( vec_new [i] )
    ( vec_push [i] a 5 )
    : ( Vec i ) b ? > c 0 ? > c 1 a ( vec_new [i] ) ( vec_new [i] )
    ( vec_free [i] b )
    ^ 0
}

@ main → i { ^ ( nested 2 ) }
