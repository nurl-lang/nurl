// A view of a part taken again in an inner loop, after the outer one cleared it and
// gave the part a new value: on no way through does it view what is gone
// (AGORA-1956).
// map: §2.4 | A2 | runs-clean | - | what ended on one path has not on another
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: K { s b String c i n }

@ mk i n → String { ^ ( string_from ( nurl_str_cat `a string long enough for the heap ` ( nurl_str_int n ) ) ) }

@ g inout K p → v {
    : ~ i n 0
    ~ < n 3 {
        = n + n 1
        = . p b `none`
        = . p c ( mk n )
        : ~ i m 0
        ~ < m n { = m + m 1 = . p b ( string_data . p c ) }
    }
}

@ main → i {
    : ~ K k @ K { `none` ( mk 1 ) 0 }
    ( g k )
    ( nurl_println . k b )
    ^ 0
}
