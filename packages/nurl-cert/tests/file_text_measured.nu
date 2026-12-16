// (AGORA-1187) A file's text read whole (`nurl_read_file`, a fresh string),
// measured through `slice_of_str` (a view of the text: a copy of a view
// argument, owned text viewed first), its last byte read behind a length
// check (`slice_byte`, whose bounds check nurlc computes on the slice), and
// the count of the process's arguments (`nurl_argv_count`). Every call is a
// proved row of B.summaryTable.

$ `stdlib/core/string.nu`
$ `stdlib/core/slice.nu`

// the newlines of a text it is lent
@ lines_of s text → i {
    : ( Slice u ) v ( slice_of_str text )
    : i n ( slice_len [u] v )
    : ~ i k 0
    : ~ i c 0
    ~ < k n {
        ? == ( slice_byte v k ) 10 { = c + c 1 } {}
        = k + k 1
    }
    // a last line with no newline
    ? & > n 0 != ( slice_byte v - n 1 ) 10 { = c + c 1 } {}
    ^ c
}

@ main → i {
    ( nurl_println_int ( nurl_argv_count ) )
    : s text ( nurl_read_file `packages/nurl-cert/tests/file_text_measured.nu` )
    : ( Slice u ) all ( slice_of_str text )
    ( nurl_println_int ( lines_of text ) )
    ( nurl_println_int ( slice_len [u] all ) )
    ^ 0
}
