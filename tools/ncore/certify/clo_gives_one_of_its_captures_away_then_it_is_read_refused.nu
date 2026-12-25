// clo_gives_one_of_its_captures_away_then_it_is_read_refused.nu — AGORA-1840:
// as clo_gives_one_of_its_captures_away.nu, the text read after the closure
// took it: the environment owns it. Refused by nurlc and by the checker.
$ `stdlib/core/string.nu`

@ eat i j sink String s String t → i { ^ + j + ( string_len s ) ( string_len t ) }

@ main → i {
    : String s ( string_from `a text the closure gives away` )
    : String t ( string_from `one that stays with it` )
    : i k 3
    : ( @ i ) g \ → i { ^ ( eat k s t ) }
    : i n ( g )
    ^ - + n ( string_len s ) 54
}
