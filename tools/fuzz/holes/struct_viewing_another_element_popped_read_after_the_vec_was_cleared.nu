// struct_viewing_another_element_popped_read_after_the_vec_was_cleared: AGORA-869 — a struct viewing another element's `buf` in the same Vec, popped; the Vec cleared (the viewed element released), then the popped value's view read (ASan heap-use-after-free)
// map: §2.10 | A2 | rejected | - | AGORA-869: a popped struct viewing another element of its Vec, read after the Vec was cleared (UAF)
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

: S { ( Vec i ) buf ( Slice i ) v }

@ main → i {
    : ( Vec i ) b ( vec_new [i] )
    ( vec_push [i] b 1 )
    ( vec_push [i] b 2 )
    : ( Vec i ) e ( vec_new [i] )
    : ( Vec i ) e2 ( vec_new [i] )
    : ~ ( Vec S ) vs ( vec_new [S] )
    ( vec_push [S] vs @ S { b ( slice_from_vec [i] e ) } )
    : S o2 @ S { e2 ( slice_from_vec [i] . ( vec_at [S] vs 0 ) buf ) }
    ( vec_push [S] vs o2 )
    ?? ( vec_pop [S] vs ) {
        T x → {
            ( vec_clear [S] vs )
            ( nurl_println_int ( slice_at [i] . x v 1 ) )
        }
        F → {}
    }
    ^ 0
}
