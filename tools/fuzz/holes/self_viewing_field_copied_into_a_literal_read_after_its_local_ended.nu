// self_viewing_field_copied_into_a_literal_read_after_its_local_ended: a struct whose slice field views its own Vec field, read off a match payload into an option literal (`= gg @ ?Pair { T . o meta }`). A literal's field read off a local is a copy: codegen clones the struct, whose slice still points into the payload's buffer, released with the payload at the end of the arm. Reading the slice after the match is a use after free (ASan heap-use-after-free with the checker off). The guard for part_move_reroot, which moves views only where codegen moves the field (AGORA-869).
// map: §2.10 | A2 | rejected | - | AGORA-869: a self-viewing struct field copied into a literal, read after the local it was copied from ended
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
    : ~ ? Pair gg @ ?Pair { F }
    ?? ( open1 x ) {
        T o → { = gg @ ?Pair { T . o meta } }
        F e → { ^ 1 }
    }
    ^ ?? gg { T p → ( slice_at [i] . p s 0 ) F → 0 }
}

@ main → i {
    ( nurl_println_int ( use_it 42 ) )
    ^ 0
}
