// raw_string_part_that_raw_code_hands_back_is_refused: `: s o ( mk x )  : s r ( tail o 3 )  ^ ? c `1` r`, tail an `unsafe` function that hands back a place inside its argument
// Such a place is no name of o's string: the exit, which tells the string handed back by its buffer, would release o's and hand back a view of it.
// map: §2.8 | A2 | rejected | - | AGORA-1757: a place inside a local's string
$ `stdlib/core/string.nu`

unsafe @ tail s p i n → s { ^ # s + # i p n }

@ go s x i k → s { : s o ( nurl_str_cat x ` and a long string on the heap` ) : s r ( tail o 3 ) ^ ? > k 5 `1` r }

@ main → i { ( nurl_println ( go `a` 0 ) ) ^ 0 }
