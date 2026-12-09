// vec_elements_viewing_a_sibling_rc_payload_never_removed_runs_clean: the guard of AGORA-1156: elements pushed later view the payload of element 0's Rc; the Vec only grows and is read, and is dropped whole
// map: §2.10 | A2 | runs-clean | - | guard: a sibling view is accepted while no element is taken out (AGORA-1156)
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

: E { ( Rc ( Vec u ) ) r ( Slice u ) s }

@ main → i {
    : ( Vec u ) z ( vec_new [u] )
    : ( Vec u ) va ( vec_new [u] )
    ( vec_push [u] va 7 )
    : ( Vec E ) es ( vec_new [E] )
    ( vec_push [E] es @ E { ( rc_new [( Vec u )] va ) ( slice_from_vec [u] z ) } )
    : ( Slice u ) w ( slice_from_vec [u] ( rc_get [( Vec u )] . ( vec_at [E] es 0 ) r ) )
    : ~ i k 0
    ~ < k 5 {
        : ( Vec u ) vb ( vec_new [u] )
        ( vec_push [u] vb 8 )
        ( vec_push [E] es @ E { ( rc_new [( Vec u )] vb ) w } )
        = k + k 1
    }
    : ( Slice u ) s1 . ( vec_at [E] es 3 ) s
    ( nurl_println_int # i ( slice_byte s1 0 ) )
    ( nurl_println_int # i ( vec_len [E] es ) )
    ^ 0
}
