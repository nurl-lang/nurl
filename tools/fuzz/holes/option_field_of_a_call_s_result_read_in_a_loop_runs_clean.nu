// option_field_of_a_call_s_result_read_in_a_loop_runs_clean: AGORA-1486: `~ … { ( ol . ( mkp ) f ) }`, f an option field
// The temporary's owner dropped it at the end of the round and the next round released it again: a double free.
// map: §7.5 | A2 | runs-clean | - | AGORA-1486: a call's result read for an option field in a loop was released again by the next round
$ `stdlib/core/string.nu`

: P { i n ? String f }

@ mkp → P { ^ @ P { 1 @ ?String { T ( string_from `a text long enough for a block` ) } } }

@ ol ? String x → i { ?? x { T t → { ^ ( string_len t ) } F → { ^ 0 } } }

@ main → i { : ~ i n 0 ~ < n 3 { ( nurl_println_int ( ol . ( mkp ) f ) ) = n + n 1 } ^ 0 }
