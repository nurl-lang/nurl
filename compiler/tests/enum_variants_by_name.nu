// enum_variants_by_name.nu — the ownership engine reaches an enum's
// variants by number and by name (AGORA-1294): two enums, payloads of
// every shape (owned text, a Vec, numbers, none), arms in an order unlike
// the declaration's, and owned payloads released when the value goes.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: | Shape {
    Dot
    Num i
    Pair i i
    Name String
    Tag String i
    List ( Vec i )
    Last i
}

: | Side {
    Left String
    Right i i
    Neither
}

@ weight Shape s → i {
    ^ ?? s {
        Last k → + 1000 k
        List v → ( vec_len [i] v )
        Tag t k → + ( string_len t ) k
        Name t → ( string_len t )
        Pair a b → * a b
        Num k → k
        Dot → 0
    }
}

@ side Side e → i {
    ^ ?? e {
        Right a b → - a b
        Left t → ( string_len t )
        Neither → 9
    }
}

@ make i k → Shape {
    ? == k 0 { ^ @ Shape { Dot } } {}
    ? == k 1 { ^ @ Shape { Num 5 } } {}
    ? == k 2 { ^ @ Shape { Pair 3 4 } } {}
    ? == k 3 { ^ @ Shape { Name ( string_from `abc` ) } } {}
    ? == k 4 { ^ @ Shape { Tag ( string_from `xy` ) 10 } } {}
    ? == k 5 {
        : ~ ( Vec i ) v ( vec_new [i] )
        ( vec_push [i] v 1 ) ( vec_push [i] v 2 ) ( vec_push [i] v 3 )
        ^ @ Shape { List v }
    } {}
    ^ @ Shape { Last k }
}

@ main → i {
    : ~ i k 0
    ~ < k 7 {
        : Shape s ( make k )
        ( nurl_println_int ( weight s ) )
        = k + k 1
    }
    ( nurl_println_int ( side @ Side { Left ( string_from `four` ) } ) )
    ( nurl_println_int ( side @ Side { Right 9 4 } ) )
    ( nurl_println_int ( side @ Side { Neither } ) )
    ^ 0
}
