// slice_of_closures_element_store_releases_the_replaced_env_runs_clean: a store into a slice of capturing closures replaces an element; the replaced closure's environment is released.
// Guard for the review of github#2697 (AGORA-1189): a slice of closures owns its elements' environments (nurl_closure_slice_drop), but an element store overwrote the old one, which was then nobody's.
// main 907f5b562: accepted, LeakSanitizer reports the replaced environment and its String.
// map: §7.4 | A2 | runs-clean | - | review of github#2697 guard: an element store into a slice of closures releases the environment it replaces
$ `stdlib/core/string.nu`

@ mk s t → ( @ v ) {
    : String c ( string_from t )
    ^ \ → v { ( nurl_println ( string_data c ) ) }
}

@ main → i {
    : [( @ v ) cs [( @ v ) | ( mk `one long enough for the heap` ) ( mk `two long enough for the heap` )]
    = . cs 0 ( mk `three long enough for the heap` )
    : ~ i k 1
    = . cs k ( mk `four long enough for the heap` )
    ( nurl_println `stored` )
    ^ 0
}
