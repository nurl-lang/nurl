// slice_of_a_sink_raw_string_handed_back_is_refused: `@ f sink s x → ( Slice u ) { ^ ( slice_of_str x ) }`
// Closed (AGORA-1771): x is the function's own string, released on its way out, and the slice a view of it.
// v0.105.0: AddressSanitizer: heap-use-after-free.
// map: §2.8 | A2 | rejected | - | AGORA-1771: a slice of a sink raw string, handed back
$ `stdlib/core/string.nu`

@ f sink s x → ( Slice u ) { ^ ( slice_of_str x ) }

@ main → i { : ( Slice u ) v ( f ( nurl_str_cat `a long string ` `on the heap` ) ) ( nurl_println_int # i ( slice_byte v 3 ) ) ^ 0 }
