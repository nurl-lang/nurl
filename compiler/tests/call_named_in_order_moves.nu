// call_named_in_order_moves.nu — a call that names its arguments in declared
// order is the positional call, for a `sink` (declared or inferred) and an
// `inout` parameter too (AGORA-1928).
$ `stdlib/core/string.nu`
$ `stdlib/core/io.nu`

: P { i a i b }

@ take sink s x s y → v {
    ( nurl_println x )
    ( nurl_println y )
}

@ tk sink String x String y → i { ^ + * 10 ( string_len x ) ( string_len y ) }

@ put inout i x s y → v { = x + x ( nurl_str_len y ) }

@ outer String a String b → i { ^ ( tk x : a y : b ) }

@ bump inout i q → v { ( put x : q y : `abcd` ) }

@ main → i {
    ( take x : ( nurl_str_cat `a` `b` ) y : ( nurl_str_cat `c` `d` ) )
    ( take `e` y : `f` )
    : String b ( string_from `b` )
    ( nurl_println_int ( tk x : ( string_from `aa` ) y : b ) )
    ( nurl_println_int ( outer a : ( string_from `aaa` ) b : b ) )
    ( nurl_println ( string_data b ) )
    : ~ i n 1
    ( put x : n y : `abc` )
    ( bump q : n )
    ( nurl_println_int n )
    : ~ P p @ P { 1 2 }
    ( put x : . p a y : `abc` )
    ( nurl_println_int . p a )
    ^ 0
}
