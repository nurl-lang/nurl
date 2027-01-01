// slice_of_a_text_written_by_a_word_store_refused: AGORA-2236 — slice_put_u32_le wrote a literal: the store it is made of was not known to write.
// map: §2.13 | A2 | rejected | - | AGORA-2236: a text is read-only, whatever instruction writes it
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`

@ put ( Slice u ) x i v → v { ( slice_put_u32_le x 0 v ) }

@ main → i {
    : s t `abcdefghijklmnop`
    ( put ( slice_of_str t ) 1094795585 )
    ( nurl_println t )
    ^ 0
}
