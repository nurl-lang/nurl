// slice_bound_in_a_loops_condition_released_once_runs_clean: it stayed on the function's list and was released again at its end.
// map: §1 | A2 | runs-clean | - | AGORA-1813
$ `stdlib/core/string.nu`

@ main → i {
    : ~ i n 0
    ~ < { : [String xs [String | ( string_from `text of its own` )] n } 2 { = n + n 1 }
    ( nurl_println_int n )
    ^ 0
}
