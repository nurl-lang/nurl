// AGORA-2030: an owner that an arm of a `?` makes and the join's raw text views:
// nurlc keeps it to the end of the statement, so the term declares it at the
// join and gives it its value in the arm. In a loop, and in a join in an arm, too.
$ `stdlib/core/string.nu`

@ nm i n → String { : String s ( string_new ) ( string_push_int s n ) ^ s }

@ show i k i n → i {
    : ~ i t 0
    : ~ i q 0
    ~ < q 3 {
        = t + t ( nurl_str_len ? == q k ( string_data ( nm n ) ) ? > q 1 ( string_data ( nm * n 100 ) ) `zz` )
        = q + q 1
    }
    ^ t
}

@ f b c i n → String { ^ ( string_from ? c ( string_data ( nm n ) ) `` ) }

@ main → i { : String a ( f T 123 ) : String b ( f F 5 ) ^ - + + ( string_len a ) ( string_len b ) ( show 0 7 ) 9 }
