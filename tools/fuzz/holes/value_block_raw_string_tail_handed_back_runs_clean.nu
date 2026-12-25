// value_block_raw_string_tail_handed_back_runs_clean: `@ mk → s { : s e { : s t ( nurl_str_cat … ) t }  ^ e }`: the block's string leaves under the name it was given, as in `: s e t  ^ e` (agora #823, AGORA-1757).
// map: §7.6 | A2 | runs-clean | - | agora #823: a raw string tail handed back
$ `stdlib/core/string.nu`

@ eat sink String x → i { ^ ( string_len x ) }

@ mk → s { : s e { : s t ( nurl_str_cat `abc` `def and a longer tail for the heap buffer` ) t } ^ e }

@ main → i { ( nurl_println ( mk ) ) ^ 0 }
