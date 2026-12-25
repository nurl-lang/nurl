// slice_join_that_ends_a_closures_body_released_once_runs_clean: a `→ v` closure body released the slice its last statement gives twice.
// map: §7.6 | A2 | runs-clean | - | AGORA-1813, beside AGORA-903

@ mk → [i { ^ [i | 1 2 3] }
@ main → i {
    : b c T
    : ( @ v ) g \ → v { ? c ( mk ) [i | 7] }
    ( g )
    ( nurl_println `ok` )
    ^ 0
}
