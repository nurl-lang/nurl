// field_of_a_view_of_a_temporary_as_an_argument_runs_clean: AGORA-2213 — `( nurl_println . ( view ( mks 7 ) ) t )`: the String that the result views was released by nobody: a leak. The same through a `?`, a block and a match.
// map: §7.6 | A2 | runs-clean | - | AGORA-2213: what a call leaves to the user of its result is left to the user of a field of it
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ mks i n → String { : ~ String s ( string_new ) ( string_push_int s n ) ( string_push_str s ` a text of its own, long enough` ) ^ s }

: View { s t i k }

@ view String x → View { ^ @ View { ( string_data x ) ( string_len x ) } }

@ main → i {
    : i n ( string_len ( mks 1 ) )
    ( nurl_println . ( view ( mks 7 ) ) t )
    ( nurl_println_int . ( view ( mks 7 ) ) k )
    ( nurl_println . ? > n 3 ( view ( mks 7 ) ) ( view ( mks 8 ) ) t )
    ( nurl_println . { : i z 7 ( view ( mks z ) ) } t )
    ^ 0
}
