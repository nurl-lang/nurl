// join_of_an_inner_blocks_values_in_a_block_given_to_an_outer_name: `: ~ String m ( mk )  ? c { … = m { ? c a b } } {}  ^ m`, a and b bound in the arm
// m owns the value the join picks: it moves out of a or b, which end first.
// map: §7.6 | A2 | runs-clean | - | AGORA-1547: heap-use-after-free
$ `stdlib/core/string.nu`

@ txt → String { ^ ( string_from `a text long enough for the heap` ) }

@ outer b c → String {
    : ~ String m ( txt )
    ? c {
        : String a ( txt )
        : String b ( txt )
        = m { ? c a b }
    } {}
    ^ m
}

@ main → i { ( nurl_println_int + ( string_len ( outer T ) ) ( string_len ( outer F ) ) ) ^ 0 }
