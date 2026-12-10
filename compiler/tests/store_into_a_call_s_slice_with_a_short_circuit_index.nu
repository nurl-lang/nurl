// A store into a slice a call made, whose index is a short-circuit `&` or
// `|`: the slice is journaled in a block of its own before the index is
// evaluated, and the index's phi names that block as its predecessor
// (AGORA-1189, review of github#2697; the IR failed verification).

@ mk2 → [i {
    ^ [i | 7 8]
}

@ put_and b a b b0 → i {
    = . ( mk2 ) ? & a b0 0 1 9
    ^ 1
}

@ put_or b a b b0 → i {
    = . ( mk2 ) ? | a b0 1 0 9
    ^ 2
}

@ main → i {
    ( nurl_println_int + ( put_and T T ) ( put_and T F ) )
    ( nurl_println_int + ( put_or F F ) ( put_or F T ) )
    ^ 0
}
