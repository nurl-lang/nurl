// cursor_given_another_value_lent_back_named_twice_and_pushed_runs_clean: `: ~ C a o  ? c { = a ( mk ) } {}  : C v ( id a )  : C z v  ( vec_push [C] y z )`, C a struct that holds a closure: z holds a's own value on the first run, which moves into the Vec.
// The push took it without a copy and left it with `a` too. One list, the givers of a cursor, says both now: whether a copy is made, and who gives the value up. With one name less, a `: ~` name, a String and a second push as well.
// map: §7.6 | A2 | runs-clean | - | AGORA-1828: found by the ownership matrix
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: C { ( @ i ) f i k }

@ mk i n → C {
    : String t ( string_from `a text long enough for the heap` )
    ^ @ C { \ → i { ^ + ( string_len t ) n } n }
}

@ id C x → C { ^ x }

@ ids String x → String { ^ x }

@ us C x → i {
    : ( @ i ) g . x f
    ^ ( g )
}

@ twice b c → i {
    : ~ C o ( mk 1 )
    : ~ C a o
    ? c { = a ( mk 2 ) } {}
    : C v ( id a )
    : C z v
    : ( Vec C ) y ( vec_new [C] )
    ( vec_push [C] y z )
    ^ ( us ( vec_at [C] y 0 ) )
}

@ once b c → i {
    : ~ C o ( mk 1 )
    : ~ C a o
    ? c { = a ( mk 2 ) } {}
    : C z ( id a )
    : ( Vec C ) y ( vec_new [C] )
    ( vec_push [C] y z )
    ( vec_push [C] y ( mk 5 ) )
    ^ + ( us ( vec_at [C] y 0 ) ) ( us o )
}

@ text b c → i {
    : ~ String o ( string_from `one text long enough for the heap` )
    : ~ String a o
    ? c { = a ( string_from `another text long enough for the heap` ) } {}
    : String v ( ids a )
    : String z v
    : ( Vec String ) y ( vec_new [String] )
    ( vec_push [String] y z )
    ^ ( string_len ( vec_at [String] y 0 ) )
}

@ main → i {
    ( nurl_println_int + ( twice T ) * 100 ( twice F ) )
    ( nurl_println_int + ( once T ) * 100 ( once F ) )
    ( nurl_println_int + ( text T ) * 100 ( text F ) )
    ^ 0
}
