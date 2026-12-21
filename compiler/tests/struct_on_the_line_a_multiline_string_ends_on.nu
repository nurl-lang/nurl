// A struct, an enum and a generic struct declared on the line where a
// multi-line string ends (AGORA-1417). The layout pre-pass reads each body
// again from its `{`; a column taken by lexing the declaration's line from
// its first byte met the string's closing backtick first and refused the
// program with an unterminated string.
$ `stdlib/core/string.nu`

: s greeting `first
second` : Pair { String name i n } : Box [T] { T v i k }
: | Shape { Dot Named Pair }

@ main → i {
    : ( Box Pair ) b @ ( Box Pair ) { @ Pair { ( string_from `boxed on the heap, long enough` ) 7 } 5 }
    ( nurl_print greeting )
    ( nurl_print `\n` )
    ( nurl_println ( string_data . . b v name ) )
    ( nurl_println_int + . . b v n . b k )
    : Shape p @ Shape { Named @ Pair { ( string_from `a named shape` ) 3 } }
    ?? p {
        Named q → ( nurl_println ( string_data . q name ) )
        Dot → ( nurl_print `dot\n` )
    }
    ^ 0
}
