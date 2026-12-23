// cursor_given_another_owners_value_is_handed_on: `: ~ String a o` and then `=
// a ( id q )`: a holds q's value and hands on a copy of it, whatever takes it -
// a push, a literal, a field, a `sink`, a second name. o and q keep theirs.
// map: §7.6 | A2 | runs-clean | - | AGORA-1521: o's flag answered for the value, and q's was given away

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: B { String t i n }

@ text → String { ^ ( string_from `a text long enough for the heap` ) }

@ id String x → String { ^ x }

@ eat sink String x → i { ^ ( string_len x ) }

@ pushed b c → i {
    : String o ( text )
    : String q ( text )
    {
        : ( Vec String ) v ( vec_new [String] )
        : ~ String a o
        ? c { = a ( id q ) } {}
        ( vec_push [String] v a )
    }
    ^ + ( string_len o ) ( string_len q )
}

@ in_a_literal b c → i {
    : String o ( text )
    : String q ( text )
    : ~ String a o
    ? c { = a ( id q ) } {}
    : B b @ B { a 1 }
    ^ + ( string_len . b t ) + ( string_len o ) ( string_len q )
}

@ in_a_field b c → i {
    : String o ( text )
    : String q ( text )
    : ~ B b @ B { ( text ) 1 }
    : ~ String a o
    ? c { = a ( id q ) } {}
    = . b t a
    ^ + ( string_len . b t ) + ( string_len o ) ( string_len q )
}

@ to_a_sink b c → i {
    : String o ( text )
    : ~ String a o
    ? c { = a ( text ) } {}
    ^ + ( eat a ) ( string_len o )
}

@ by_a_second_name b c → i {
    : String o ( text )
    : String q ( text )
    : ~ String a ( text )
    ? c { = a ( id q ) } {}
    : String w a
    : ~ String e o
    ? c { = e ( text ) } {}
    : String z e
    ^ + + ( eat w ) ( eat z ) + ( string_len o ) ( string_len q )
}

@ round_a_loop → i {
    : String o ( text )
    : String q ( text )
    : ~ String a o
    : ~ i n 0
    : ~ i k 0
    ~ < k 3 {
        : ( Vec String ) v ( vec_new [String] )
        ( vec_push [String] v a )
        = a ( id q )
        = n + n ( string_len ( vec_at [String] v 0 ) )
        = k + k 1
    }
    ^ + n ( string_len q )
}

@ main → i {
    : ~ i n ( round_a_loop )
    : ~ i k 0
    ~ < k 2 {
        : b c == k 1
        = n + n + ( pushed c ) + ( in_a_literal c ) + ( in_a_field c ) + ( to_a_sink c ) ( by_a_second_name c )
        = k + k 1
    }
    ( nurl_println_int n )
    ^ 0
}
