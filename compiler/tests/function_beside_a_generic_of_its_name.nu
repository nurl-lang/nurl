// A plain function and a generic one may share a name: what one takes, takes
// over, hands back or never does says nothing of the other, whichever comes
// first and whichever is the library's (AGORA-1612).
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/io.nu`

@ mk → String { ^ ( string_from `a text that is long enough` ) }

// — beside a generic of the program's own —
@ eats sink String x → i { ^ ( string_len x ) }

@ eats [A] A x i k → i { ^ k }

@ reads [A] sink A x → v {}

@ reads String x → i { ^ ( string_len x ) }

@ stops [A] sink A x → ?A { ^ @ ?A { T x } }

@ stops i k → i { ( nurl_panic `never called` ) }

@ less [A] A a A b → b { ^ < a b }

@ less i a → i { ^ a }

@ dflt [A] A x → A { ^ x }

@ dflt i x i y = 3 → i { ^ + x y }

@ last i n → String { ^ ? > n 0 { ( stops n ) ( mk ) } { ( mk ) } }

// — beside the library's —
@ vec_len s x → i { ^ 4 }

@ vec_reserve inout i x → v { = x 5 }

@ string_len [A] A x → i { ^ 6 }

// — a name that only begins as one of the library's —
@ vec_get_name i k → String { ^ ( string_from ( nurl_str_cat `a name that is long enough ` ( nurl_str_int k ) ) ) }

@ vec_getter ( Vec String ) v i k → ?String { ^ @ ?String { T ( vec_get_name k ) } }

@ main → i {
    : String a ( mk )
    ( nurl_println_int ( eats [String] a 1 ) )
    ( nurl_println ( string_data a ) )
    ( nurl_println_int ( eats ( mk ) ) )
    ( nurl_println_int ( reads a ) )
    ( reads [String] a )
    ?? ( stops [String] ( mk ) ) { T x → { ( nurl_println ( string_data x ) ) } F → {} }
    ( nurl_println ? ( less [u32] # u32 5 # u32 4278190080 ) `less` `more` )
    ( nurl_println_int ( less 2 ) )
    ( nurl_println_int + ( dflt 1 ) ( dflt [i] 40 ) )
    ( nurl_println_int ( dflt y : 5 x : 2 ) )
    ( nurl_println ( string_data ( last 0 ) ) )

    : ( Vec String ) v ( vec_new [String] )
    ( vec_push [String] v ( mk ) )
    ( nurl_println_int + * 10 ( vec_len [String] v ) ( vec_len `x` ) )
    : ~ i n 0
    ( vec_reserve n )
    ( vec_reserve [String] v 100 )
    ( nurl_println_int n )
    ( nurl_println_int + ( string_len [i] 1 ) ( string_len ( mk ) ) )

    : String name ( vec_get_name 1 )
    ( nurl_println ( string_data name ) )
    ?? ( vec_getter v 2 ) { T x → { ( nurl_println ( string_data x ) ) } F → {} }
    ^ 0
}
