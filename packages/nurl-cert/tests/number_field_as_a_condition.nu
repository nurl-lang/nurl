// (AGORA-1187) A number field read as an `if`'s condition, and handed to
// `nurl_str_int`: read through the pairs into a temporary bound around
// the statement (`.fst`, `.snd`), as a field operand of a computation is.

: Probe { i ok i y i z }

@ describe Probe p → i {
    : ~ i n 0
    ? . p ok { = n + n 1 } { = n - n 1 }
    ( nurl_println ( nurl_str_int . p y ) )
    ^ n
}

@ main → i {
    : Probe p @ Probe { 1 42 7 }
    ? . p z { ( nurl_println_int . p z ) } {}
    ( nurl_println_int ( describe p ) )
    ^ 0
}
