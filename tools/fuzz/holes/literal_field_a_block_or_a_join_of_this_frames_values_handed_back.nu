// literal_field_a_block_or_a_join_of_this_frames_values_handed_back: `^ @ B { { a } 1 }`, `^ @ B { ? c a b 1 }`, `^ @ B { ? c . w s . w s 1 }`, a, b and w locals
// The field is a copy where the block or the join may give a value this frame releases; what it gives of a parameter alone stays the caller's. The literal took the local's own value, and the caller read it after its release.
// map: §7.6 | A2 | runs-clean | - | AGORA-1456: heap-use-after-free
$ `stdlib/core/string.nu`

: B { String s i k }

: P { ? String o i k }

@ txt → String { ^ ( string_from `a text long enough for the heap` ) }

@ mko → ?String { ^ @ ?String { T ( txt ) } }

@ mkb → B { ^ @ B { ( txt ) 1 } }

@ len ? String o → i { ?? o { T s → { ^ ( string_len s ) } F → { ^ 0 } } }

@ a_block → B { : String a ( txt ) ^ @ B { { a } 1 } }

@ a_join b c → B { : String a ( txt ) : String e ( txt ) ^ @ B { ? c a e 1 } }

@ its_fields b c → B { : B w ( mkb ) ^ @ B { ? c . w s . w s 1 } }

@ a_fields_block → B { : B w ( mkb ) ^ @ B { { . w s } 1 } }

@ a_calls_field → B { ^ @ B { { . ( mkb ) s } 1 } }

@ or_the_callers b c String p → B { : String a ( txt ) ^ @ B { ? c p a 1 } }

@ an_option b c → P { : ?String a ( mko ) ^ @ P { ? c a a 1 } }

@ in_an_option b c → ?String { : String a ( txt ) ^ @ ?String { T ? c a a } }

@ the_callers b c String p → i { : B w @ B { ? c p p 1 } ^ ( string_len . w s ) }

@ both b c → i {
    : String p ( txt )
    : ~ i n ( string_len . ( a_join c ) s )
    = n + n ( string_len . ( its_fields c ) s )
    = n + n ( string_len . ( or_the_callers c p ) s )
    = n + n ( len . ( an_option c ) o )
    = n + n ( len ( in_an_option c ) )
    ^ + + n ( the_callers c p ) ( string_len p )
}

@ main → i {
    : i n + + ( string_len . ( a_block ) s ) ( string_len . ( a_fields_block ) s ) ( string_len . ( a_calls_field ) s )
    ( nurl_println_int + + n ( both T ) ( both F ) )
    ^ 0
}
