// slice_of_closures_element_store_as_a_choice_s_value_runs_clean: an element store into a slice of capturing closures used as the value of a `?`'s arm, `= . cs 0 . cs k`, whose value a binding takes and calls.
// Guard for the review of github#2697 (AGORA-1189): the store copied the env it read into the slot and released the one the slot held, but its value was still the env it had read, which for k = 0 is the one released: the binding's copy of it read freed memory.
// Before the fix: accepted, heap-use-after-free.
// map: §7.4 | A2 | runs-clean | - | review of github#2697 guard: a closure element store's value is the element the slot holds
$ `stdlib/core/string.nu`

@ mkc s t → ( @ v ) {
    : String c ( string_from t )
    ^ \ → v { ( nurl_println ( string_data c ) ) }
}

@ pick i k b c → v {
    : [( @ v ) cs [( @ v ) | ( mkc `one long enough for the heap` ) ( mkc `two long enough for the heap` )]
    : ( @ v ) f ? c { = . cs 0 . cs k } ( mkc `the other arm's, long enough for the heap` )
    ( f )
}

@ main → i {
    ( pick 0 T ) ( pick 1 T ) ( pick 0 F )
    ( nurl_println `stored` )
    ^ 0
}
