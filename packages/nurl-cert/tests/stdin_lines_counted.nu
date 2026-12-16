// (AGORA-1187) Lines of stdin read until an empty one (`nurl_read_line`, a
// fresh string each, released at the end of its pass): every function
// proved, the call a proved row of B.summaryTable.

$ `stdlib/core/string.nu`

@ count_bytes → i {
    : ~ i total 0
    : ~ b more T
    ~ more {
        : s line ( nurl_read_line )
        : i n ( nurl_str_len line )
        ? == n 0 { = more F } { = total + total n }
    }
    ^ total
}

@ main → i {
    ( nurl_println_int ( count_bytes ) )
    ^ 0
}
