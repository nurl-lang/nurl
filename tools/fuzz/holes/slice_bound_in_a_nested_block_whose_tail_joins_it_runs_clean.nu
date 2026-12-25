// slice_bound_in_a_nested_block_whose_tail_joins_it_runs_clean: `{ { : [i a ( f 7 ) ? c a ( f 8 ) } }` handed back: a moves out with the block's value
// main ec5b67431: heap-use-after-free.
// map: §7.6 | A2 | runs-clean | - | AGORA-1659: a slice a block binds and hands on by its tail's join
@ f i n → [i { ^ [i | n n n n n] }
@ tk b c → [i { { { : [i a ( f 7 ) ? c a ( f 8 ) } } }
@ main → i { : [i z ( tk T ) : [i y ( tk F ) ( nurl_println_int + . z 1 . y 1 ) ^ 0 }
