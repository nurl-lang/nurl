// clo_gives_one_of_its_captures_away.nu — AGORA-1840: a closure that gives one
// capture to a `sink` and keeps the others: in its environment that one is an
// option (`.unpair`, `.take`), the others stay. Certified: M.safe, M.leak.
$ `stdlib/core/string.nu`

@ eat i j sink String s String t → i { ^ + j + ( string_len s ) ( string_len t ) }

@ main → i {
    : String s ( string_from `a text the closure gives away` )
    : String t ( string_from `one that stays with it` )
    : i k 3
    : ( @ i ) g \ → i { ^ ( eat k s t ) }
    ^ - ( g ) 54
}
