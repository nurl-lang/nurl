// self_viewing_field_moved_out_of_a_match_payload_into_an_outer_binding_runs_clean: a struct whose slice field views its own Vec field, held in a field of a match payload, given to a binding declared before the match (`= gg . o meta`). The payload is released before the binding, so codegen moves the field out (mem_udrop_field_move zeroes it in the payload), and its view of its own Vec's heap block goes with it. The default build refused it: the engine took the read for a copy, whose view stays the payload's, ended with it. Now a field of an owned local read whole into a binding it is released before re-roots what the field holds of its own heap blocks at the binding (part_move_reroot, AGORA-869). --engine-rawwalk refused nurllama's model.nu so (`= gg . hm meta`, a GGUF's metadata viewing its own bytes).
// map: §2.10 | A2 | runs-clean | - | AGORA-869: a self-viewing struct field moved out of a match payload into an outer binding
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/io.nu`

: Pair { ( Slice i ) s ( Vec i ) v }
: Outer { Pair meta ( Vec i ) shards }

@ mk i x → Pair {
    : ( Vec i ) a ( vec_new [i] )
    ( vec_push [i] a x )
    : ~ Pair h @ Pair { ( slice_empty [i] ) a }
    = . h s ( slice_from_vec [i] . h v )
    ^ h
}

@ open1 i x → !Outer String {
    ? > x 100 { ^ @ !Outer String { F ( string_from `big` ) } } {}
    ^ @ !Outer String { T @ Outer { ( mk x ) ( vec_new [i] ) } }
}

@ use_it i x → i {
    : ~ Pair gg ( mk 0 )
    ?? ( open1 x ) {
        T o → { = gg . o meta }
        F e → { ^ 1 }
    }
    ^ ( slice_at [i] . gg s 0 )
}

@ main → i {
    ? != ( use_it 42 ) 42 { ( nurl_eprintln `probe check failed: the moved field reads wrong` ) } {}
    ^ 0
}
