// cursor_that_may_own_its_slice_given_to_an_outer_one_runs_clean: a cursor declared in a loop body, given its own slice on some rounds; an outer cursor is pointed at it and read at the top of the next round. The outer cursor keeps a copy where the inner one owns its string (AGORA-1500).
// map: §7.6 | A1 | runs-clean | - | a loop-local cursor that may own its slice; an outer cursor pointed at it is read next round
$ `stdlib/core/string.nu`

@ rows String src → i {
    : ~ s keep ( string_data src )
    : ~ i n 0
    : ~ i k 0
    ~ < k 3 {
        = n + n ( nurl_str_len keep )
        : ~ s cur ( string_data src )
        ? == k 0 { = cur ( nurl_str_slice cur 1 40 ) } {}
        = keep cur
        = k + k 1
    }
    ^ n
}

@ main → i {
    : String s ( string_from `abcdefghijklmnopqrstuvwxyz0123456789ABCDEFGHIJ` )
    ( nurl_print_int ( rows s ) ) ( nurl_print `\n` )
    ^ 0
}
