// element_of_a_slice_handed_back: `: [ String v [ String | ( mk ) ] ^ . v z`, by name, in a literal, through a join, or given to a binding that outlives v
// The slice releases its elements with it, so what leaves is a copy. It was handed back as the slice's own.
// map: §7.6 | A2 | runs-clean | - | AGORA-1456: heap-use-after-free
$ `stdlib/core/string.nu`

: B { String s i k }

@ txt → String { ^ ( string_from `a text long enough for the heap` ) }

@ mko → ?String { ^ @ ?String { T ( txt ) } }

@ len ? String o → i { ?? o { T s → { ^ ( string_len s ) } F → { ^ 0 } } }

@ straight i z → String { : [String v [String | ( txt ) ( txt )] ^ . v z }

@ an_option i z → ?String { : [? String v [? String | ( mko ) ( mko )] ^ . v z }

@ by_name i z → String { : [String v [String | ( txt ) ( txt )] : String x . v z : String y x ^ y }

@ in_a_literal i z → B { : [String v [String | ( txt ) ( txt )] ^ @ B { . v z 1 } }

@ named_in_a_literal i z → B { : [String v [String | ( txt ) ( txt )] : String x . v z ^ @ B { x 1 } }

@ in_a_block i z → String { : [String v [String | ( txt ) ( txt )] ^ { . v z } }

@ a_join b c i z i u → String { : [String v [String | ( txt ) ( txt )] : String x ? c . v z . v u ^ x }

@ replaced b c i z → String {
    : [String v [String | ( txt ) ( txt )]
    : ~ String x . v z
    ? c { = x ( txt ) } {}
    ^ x
}

@ past_the_slice b c i z → String {
    : ~ String x ( txt )
    ? c { : [String v [String | ( txt ) ( txt )] = x . v z } { : [String v [String | ( txt )] : String y . v z = x y }
    ^ x
}

@ walked i n → i {
    : [String v [String | ( txt ) ( txt ) ( txt )]
    : ~ i k 0
    : ~ String x . v k
    : ~ i t 0
    ~ < k n { = x . v k = t + t ( string_len x ) = k + k 1 }
    ^ t
}

@ main → i {
    : ~ i n + ( string_len ( straight 1 ) ) ( len ( an_option 1 ) )
    = n + n + ( string_len ( by_name 0 ) ) ( string_len ( in_a_block 1 ) )
    = n + n + ( string_len . ( in_a_literal 1 ) s ) ( string_len . ( named_in_a_literal 0 ) s )
    = n + n + ( string_len ( a_join T 0 1 ) ) ( string_len ( a_join F 0 1 ) )
    = n + n + ( string_len ( replaced T 0 ) ) ( string_len ( replaced F 0 ) )
    = n + n + ( string_len ( past_the_slice T 1 ) ) ( string_len ( past_the_slice F 0 ) )
    ( nurl_println_int + n ( walked 3 ) )
    ^ 0
}
