// result_of_option_bound.nu — a result whose payload is an option of a
// struct that owns nothing, bound to a name (AGORA-1601).
//
// The error owns a String, so the binding is dropped through a type of its
// own, named after both sides of the result. The name kept the `%` of the
// struct inside the option, which is no identifier. Every path is bound,
// matched and dropped here: a value, no value, an error, and an error that
// is dropped unread; then the same through a trait object.
//
// That name is no other type's: structs called as an option of a Point and
// one of an i would be spelled in letters (Li1_PointR, Li1_i64R) have
// results of their own beside those.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: Point { i x i y }

: | Err { Bad String }

@ make i n → !?Point Err {
    ? == n 0 { ^ @ !?Point Err { F @ Err { Bad ( string_from `zero` ) } } } {}
    ? == n 1 { ^ @ !?Point Err { T @ ?Point { F } } } {}
    ^ @ !?Point Err { T @ ?Point { T @ Point { n * n 10 } } }
}

@ say ! ? Point Err r → v {
    ?? r {
        F e → { ?? e { Bad m → { ( nurl_print ( string_data m ) ) } } }
        T o → { ?? o { T p → { ( nurl_print ( nurl_str_int + . p x . p y ) ) } F → { ( nurl_print `none` ) } } }
    }
    ( nurl_print `\n` )
}

: Li1_PointR { String text }

@ named i n → !Li1_PointR Err {
    ? == n 0 { ^ @ !Li1_PointR Err { F @ Err { Bad ( string_from `no text` ) } } } {}
    ^ @ !Li1_PointR Err { T @ Li1_PointR { ( string_from `a text long enough to lie on the heap` ) } }
}

// Not looked at, only dropped: each through its own layout.
: Li1_i64R { String text }

@ number i n → !?i Err {
    ? == n 0 { ^ @ !?i Err { F @ Err { Bad ( string_from `no number, long enough for the heap` ) } } } {}
    ^ @ !?i Err { T @ ?i { T n } }
}

@ named_so i n → !Li1_i64R Err {
    ? == n 0 { ^ @ !Li1_i64R Err { F @ Err { Bad ( string_from `no text, long enough for the heap` ) } } } {}
    ^ @ !Li1_i64R Err { T @ Li1_i64R { ( string_from `a text long enough to lie on the heap` ) } }
}

@ say_named ! Li1_PointR Err r → v {
    ?? r {
        F e → { ?? e { Bad m → { ( nurl_print ( string_data m ) ) } } }
        T x → { ( nurl_print ( string_data . x text ) ) }
    }
    ( nurl_print `\n` )
}

% Source [T] { @ pull inout T self → !?Point Err }

: Counter { i n }

% Source Counter {
    @ pull inout Counter self → !?Point Err {
        : i n . self n
        = . self n + n 1
        ^ ( make n )
    }
}

@ main → i {
    : ~ i k 0
    ~ < k 3 {
        : !?Point Err r ( make k )
        ( say r )
        : !Li1_PointR Err other ( named k )
        ( say_named other )
        : !?i Err _number ( number k )
        : !Li1_i64R Err _named_so ( named_so k )
        = k + k 1
    }
    : !?Point Err _unread ( make 0 )
    : ~ % Source src ( dyn Source @ Counter { 0 } )
    = k 0
    ~ < k 3 {
        : !?Point Err r ( pull src )
        ( say r )
        = k + k 1
    }
    ^ 0
}
