// payloads_borrowed_on_some_runs_read_moved_and_handed_back_runs_clean: beside the refusals of AGORA-1845 and AGORA-1904: a payload that is lent on some runs is read, given to a local or handed back, and one that a match keeps in a temporary goes on by an `=`, a join's arm and the match's own answer.
// Closed: `^ ?? q { T a → a F → ( mk 2 ) }` of an option that borrows a parameter handed the caller's value back as an owner's; it answers per call now.
// AGORA-1845. ASan: heap-use-after-free.
// map: §7.6 | A2 | runs-clean | - | payloads lent on some runs, or kept by a match's temporary, that go on as they may: each is released once
$ `stdlib/core/string.nu`

: H { i n String t }

% Drop H { @ drop H h → v { ( nurl_println_int . h n ) } }

@ mk i n → H { ^ @ H { n ( string_from `a text long enough for the heap` ) } }

@ mo i n → ?H { ^ @ ?H { T ( mk n ) } }

: | E { V ? H W i }

@ me i n → E { ^ @ E { V ( mo n ) } }

@ eat sink ? H x → i { ^ ?? x { T h → ( string_len . h t ) F → 0 } }

@ back b c ? H o → H {
    : ~ ? H q ? c o ( mo 1 )
    ^ ?? q { T a → a F → ( mk 2 ) }
}

@ bound b c ? H o → i {
    : ~ ? H q ? c o ( mo 1 )
    : H k ?? q { T a → a F → ( mk 2 ) }
    ^ ( string_len . k t )
}

@ given b c ? H o → i {
    : ~ ? H q ? c o ( mo 1 )
    : ~ H k ( mk 7 )
    = k ?? q { T a → a F → ( mk 2 ) }
    ^ . k n
}

@ sum b c ? H o → i {
    : H z ( back c o )
    ^ + . z n + ( bound c o ) ( given c o )
}

@ kept b c → i {
    : ~ i r 0
    ?? ( me 1 ) { V a → { : ?H vv a = r ?? vv { T h → ( string_len . h t ) F → 0 } } W n → { = r n } }
    : ~ ? H z ( mo 7 )
    ?? ( me 3 ) { V a → { : ?H vv a = z vv } W n → {} }
    : ?H y ?? ( me 4 ) { V a → { : ?H vv a vv } W n → ( mo 5 ) }
    ?? ( me 6 ) { V a → { : ?H vv a = r + r ( eat ? c vv ( mo 8 ) ) } W n → {} }
    ^ + r + ( eat z ) ( eat y )
}

@ main → i {
    : ?H o ( mo 9 )
    ( nurl_println_int + ( sum T o ) ( sum F o ) )
    ( nurl_println_int + ( kept T ) ( kept F ) )
    ^ ?? o { T h → - ( string_len . h t ) 31 F → 1 }
}
