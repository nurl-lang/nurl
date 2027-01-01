// slice_of_a_text_written_by_a_vector_store_refused: AGORA-2236 — the same by slice_put_v256, through a closure that holds the slice.
// map: §2.13 | A2 | rejected | - | AGORA-2236: a text is read-only, whatever instruction writes it
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`

@ main → i {
    : ( Slice u ) x ( slice_of_str `abcdefghijklmnopabcdefghijklmnop` )
    : ( @ v i ) put \ i at → v { ( slice_put_v256 x at ( nurl_v256_zero ) ) }
    ( put 0 )
    ^ 0
}
