// Read the closure element after replacing it in the selected conditional arm.
// The explicit post-store read must select the current slot, including when k = 0.
// Before the fix: accepted, heap-use-after-free.
// map: §7.4 | A2 | runs-clean | - | review of github#2697 guard: read the closure element after the store, including self-replacement
$ `stdlib/core/string.nu`

@ mkc s t → ( @ v ) {
    : String c ( string_from t )
    ^ \ → v { ( nurl_println ( string_data c ) ) }
}

@ pick i k b c → v {
    : [( @ v ) cs [( @ v ) | ( mkc `one long enough for the heap` ) ( mkc `two long enough for the heap` )]
    : i first 0
    : ( @ v ) f ? c { = . cs 0 . cs k . cs first } ( mkc `the other arm's, long enough for the heap` )
    ( f )
}

@ main → i {
    ( pick 0 T ) ( pick 1 T ) ( pick 0 F )
    ( nurl_println `stored` )
    ^ 0
}
