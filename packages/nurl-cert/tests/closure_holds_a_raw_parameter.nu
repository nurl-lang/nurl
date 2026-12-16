// (AGORA-1187) A closure capturing a raw string parameter its function only
// reads: the environment holds a copy of the view (a view capture), and the
// function hands the closure back holding it (`retclo`). It is handed to a
// function that builds a String of its own (AGORA-1298: a change through a
// fresh borrow of the frame's own buffer, `edit false`, which its callers
// do not see as a change through a borrow). And a function handing back a
// copy of a raw string parameter: a view of what it views.

$ `stdlib/core/string.nu`

@ matcher s needle → ( @ b s ) {
    ^ \ s line → b { ^ >= ( nurl_str_find line needle ) 0 }
}

@ count_hits ( @ b s ) test s word → i {
    : ~ String line ( string_from word )
    ( string_push_str line `-x` )
    ? ( test ( string_data line ) ) { ^ 1 } {}
    ^ 0
}

@ first s a → s { ^ a }

@ main → i {
    : s flag ( first `ab` )
    : i hits ( count_hits ( matcher flag ) `cab` )
    ^ - hits 1
}
