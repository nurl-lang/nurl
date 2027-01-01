// arc_payload_changed_by_a_word_store_refused: AGORA-2236 — slice_put_u32_le changed what an Arc shares, which slice_put is refused for.
// map: §6.5 | A3 | rejected | - | AGORA-2236: a store of a word or a vector is a change
$ `stdlib/core/slice.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/arc.nu`

@ main → i {
    : ( Vec u ) b ( vec_new [u] )
    : ~ i k 0
    ~ < k 16 { ( vec_push [u] b # u 0 ) = k + k 1 }
    : ( Arc ( Vec u ) ) a ( arc_new [( Vec u )] b )
    ( slice_put_u32_le ( slice_from_vec [u] ( arc_get [( Vec u )] a ) ) 0 7 )
    ( nurl_println_int # i ( vec_at [u] ( arc_get [( Vec u )] a ) 0 ) )
    ^ 0
}
