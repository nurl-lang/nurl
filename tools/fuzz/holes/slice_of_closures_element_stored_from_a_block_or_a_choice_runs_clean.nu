// slice_of_closures_element_stored_from_a_block_or_a_choice_runs_clean: an element store into a slice of capturing closures whose value is a block's or a `?`'s: a read out of a slot (k = 0 and 1), a closure literal, a call.
// Guard for the review of github#2697 (AGORA-1189): the copy was decided by the value's first token, so a slot read under `{ … }` went in uncopied: the release of the replaced element freed the env just stored (k = 0), and two slots owned one env (k = 1). A literal's or a call's fresh env is kept, not copied and leaked.
// Before the fix: accepted, heap-use-after-free.
// map: §7.4 | A2 | runs-clean | - | review of github#2697 guard: a closure element stored from a block's or a choice's value is copied when it is read out of storage, kept when it is fresh
$ `stdlib/core/string.nu`

@ mkc s t → ( @ v ) {
    : String c ( string_from t )
    ^ \ → v { ( nurl_println ( string_data c ) ) }
}

@ blk i k → v {
    : [( @ v ) cs [( @ v ) | ( mkc `one long enough for the heap` ) ( mkc `two long enough for the heap` )]
    = . cs 0 { . cs k }
    : String d ( string_from `a literal's capture, long enough for the heap` )
    = . cs 1 { \ → v { ( nurl_println ( string_data d ) ) } }
    = . cs 0 { ( mkc `a call's, long enough for the heap` ) }
    = . cs 1 ? == k 0 . cs k ( mkc `the other arm's, long enough for the heap` )
}

@ main → i {
    ( blk 0 ) ( blk 1 )
    ( nurl_println `stored` )
    ^ 0
}
