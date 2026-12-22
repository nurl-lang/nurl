// field_with_no_copy_lent_back_of_an_inout_runs_clean: AGORA-1446: `^ . l o` of an `inout` parameter whose field cannot be copied
// The field was answered as the caller's own: the caller's variable and the result each ran its destructor, the second over freed text. It is lent back now, as out of a by-value parameter.
// map: §7.6 | A2 | runs-clean | - | AGORA-1446: a field of an `inout` parameter handed back was dropped twice
$ `stdlib/core/string.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_println ( string_data . h t ) ) } }

: L { H o i n }

@ field_of inout L l → H { ^ . l o }

@ main → i {
    : ~ L l @ L { @ H { 1 ( string_from `a text long enough for the heap` ) } 1 }
    ( nurl_println_int . ( field_of l ) n )
    ^ 0
}
