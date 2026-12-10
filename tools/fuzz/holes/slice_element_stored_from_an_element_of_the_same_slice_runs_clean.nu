// slice_element_stored_from_an_element_of_the_same_slice_runs_clean: an element store into a slice that owns its elements, whose value is read out of an element of that same slice (`= . s 0 . s k`), for Strings, Vecs and capturing closures, at the slot it replaces (k = 0) and at another (k = 1).
// Guard for the review of github#2697 (AGORA-1189): the read was taken for a move within the buffer, as a raw buffer shifting its own elements is, so the value went in uncopied: the release of the element the store replaces freed what it had just stored (k = 0), and two slots owned one value, freed twice at the slice's end (k = 1).
// Before the fix: accepted, heap-use-after-free for each element type.
// map: §7.4 | A2 | runs-clean | - | review of github#2697 guard: a slice element stored from an element of the same slice is a copy, not a move within the buffer
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ mkv i n → ( Vec i ) {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v n )
    ^ v
}

@ mkc s t → ( @ v ) {
    : String c ( string_from t )
    ^ \ → v { ( nurl_println ( string_data c ) ) }
}

@ strs i k → v {
    : [String ss [String | ( string_from `one long enough for the heap` ) ( string_from `two long enough for the heap` )]
    = . ss 0 . ss k
}

@ vecs i k → v {
    : [( Vec i ) vs [( Vec i ) | ( mkv 1 ) ( mkv 2 )]
    = . vs 0 . vs k
}

@ clos i k → v {
    : [( @ v ) cs [( @ v ) | ( mkc `one long enough for the heap` ) ( mkc `two long enough for the heap` )]
    = . cs 0 . cs k
    : ~ i j 1
    : ~ i z 0
    = . cs j . cs z
}

@ main → i {
    ( strs 0 ) ( strs 1 )
    ( vecs 0 ) ( vecs 1 )
    ( clos 0 ) ( clos 1 )
    ( nurl_println `stored` )
    ^ 0
}
