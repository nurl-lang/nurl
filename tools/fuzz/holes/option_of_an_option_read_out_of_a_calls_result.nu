// option_of_an_option_read_out_of_a_calls_result: `. . ( mk n ) o 0` with a field
// `? ?String`: the result owns the value, and it is released with it.
// map: §7.6 | A2 | runs-clean | - | AGORA-1476: a struct whose only owner is an option of an option was released by no one

$ `stdlib/core/string.nu`

: Q { ?? String o i n }

@ mk i n → Q { ^ @ Q { @ ?? String { T @ ?String { T ( string_from `a text of its own, long enough` ) } } n } }

@ look Q q → i { ^ . q n }

@ f i n → i { ^ ? . . ( mk n ) o 0 1 2 }

@ main → i { ( nurl_println_int ( f 1 ) ) ^ 0 }
