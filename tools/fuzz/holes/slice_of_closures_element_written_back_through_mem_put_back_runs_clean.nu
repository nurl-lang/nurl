// slice_of_closures_element_written_back_through_mem_put_back_runs_clean: an element of a slice of capturing closures read into a binding declared a write-back (`mem_put_back`) and stored back into its slot.
// Guard for the review of github#2697 (AGORA-1189): the store released the element it replaced, which was the env it had just written back, so the slot held a freed env (read and freed again at the slice's end).
// Before the fix: accepted, heap-use-after-free.
// map: §7.4 | A2 | runs-clean | - | review of github#2697 guard: a write-back into a slice of closures replaces nothing and releases nothing
$ `stdlib/core/string.nu`

@ mkc s t → ( @ v ) {
    : String c ( string_from t )
    ^ \ → v { ( nurl_println ( string_data c ) ) }
}

unsafe @ pb i k → v {
    : [( @ v ) cs [( @ v ) | ( mkc `one long enough for the heap` ) ( mkc `two long enough for the heap` )]
    : ( @ v ) cb . cs k
    ( mem_put_back cb )
    = . cs k cb
}

@ main → i {
    ( pb 0 ) ( pb 1 )
    ( nurl_println `stored` )
    ^ 0
}
