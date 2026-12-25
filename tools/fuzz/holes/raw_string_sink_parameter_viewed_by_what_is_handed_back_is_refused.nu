// raw_string_sink_parameter_viewed_by_what_is_handed_back_is_refused: `@ f sink s x → P { : s y x  ^ @ P { y 1 } }`, P a struct with a raw string field
// Closed (AGORA-1771): x is the function's own string, released on its way out: what is handed back holds a view of it, as of a local's.
// v0.105.0: AddressSanitizer: heap-use-after-free.
// map: §2.8 | A2 | rejected | - | AGORA-1771: a view of a sink raw string, handed back
$ `stdlib/core/string.nu`

: P { s a i n }

@ f sink s x → P { : s y x ^ @ P { y 1 } }

@ main → i { : P p ( f ( nurl_str_cat `a long string ` `on the heap` ) ) ( nurl_println . p a ) ^ 0 }
