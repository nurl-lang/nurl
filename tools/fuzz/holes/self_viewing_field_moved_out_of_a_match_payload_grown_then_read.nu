// self_viewing_field_moved_out_of_a_match_payload_grown_then_read: the same move (`= gg . o meta`), then the moved field's Vec grown 400 times, which moves its buffer, and its slice read. The slice is a view of the buffer that moved: a use after free (ASan heap-use-after-free with the checker off). The view re-rooted at the binding ends at the growth.
// map: §2.10 | A2 | rejected | - | AGORA-869: a self-viewing struct field moved into an outer binding, its Vec grown, the view read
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
    : ~ i j 0
    ~ < j 400 { ( vec_push [i] . gg v j ) = j + j 1 }
    ^ ( slice_at [i] . gg s 0 )
}

@ main → i {
    ( nurl_println_int ( use_it 42 ) )
    ^ 0
}
