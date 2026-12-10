// slice_store_whose_index_stores_through_a_raw_pointer_runs_clean: an element store into a slice of Strings, `= . xs { … } . xs j`, whose index is a block that stores through a raw pointer before it gives the index; the value read out of another slot is still copied.
// Guard for the review of github#2697 (AGORA-1189): the store set its destination's flags before it made the index, and the store inside the index set them again for its own target, a raw pointer, so the outer store took its value for a raw buffer's move within itself and stored it uncopied (two slots owned one String, freed twice at the slice's end; with k = j, freed right after the store).
// Before the fix: accepted, a double free of the String under ASan.
// map: §7.4 | A2 | runs-clean | - | review of github#2697 guard: a store inside a slice store's index does not change how the outer store treats its value
$ `stdlib/core/string.nu`

unsafe @ shift i k i j → v {
    : *i p # *i ( nurl_alloc 64 )
    : [String xs [String | ( string_from `one long enough for the heap` ) ( string_from `two long enough for the heap` )]
    = . xs { = . p 0 42 k } . xs j
    ( nurl_free # s p )
}

@ main → i {
    ( shift 0 1 )
    ( shift 1 1 )
    ( shift 0 0 )
    ( nurl_println `stored` )
    ^ 0
}
