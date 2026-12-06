// self_viewing_value_in_an_rc_payload_replaced_runs_clean: an Rc made of a value whose slice field views its own Vec field, its payload replaced whole
// The old payload goes whole, the view inside it with the Vec it views: nothing is left viewing freed memory. A core library function that replaces or releases a part of its argument reads nothing of the old part after, so a view held inside that part is no view of what the call changes (§2.4; AGORA-869).
// main 87f2efc, the default build: accepted; --walk-decides: refused (where the Rc is made).
// map: §2.4 | A2 | runs-clean | - | AGORA-869: a self-viewing Rc payload replaced whole
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

: H2 { ( Slice i ) s ( Vec i ) v }

@ main → i {
    : ( Vec i ) a ( vec_new [i] )
    ( vec_push [i] a 5 )
    : ( Slice i ) s ( slice_from_vec [i] a )
    : ( Rc H2 ) r ( rc_new [H2] @ H2 { s a } )
    : i n ( slice_len [i] . ( rc_get [H2] r ) s )
    ( rc_set [H2] r @ H2 { ( slice_empty [i] ) ( vec_new [i] ) } )
    ^ - n 1
}
