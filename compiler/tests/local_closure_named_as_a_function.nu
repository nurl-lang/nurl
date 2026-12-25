// A local closure that has a function's name is the closure, for the call and
// for every question about it (AGORA-1612). The functions below differ from
// the closures in what they take, take over, change, hand back and whether
// they come back at all; none of it may reach a call through the closure.
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/io.nu`

: Rec { i n }
: Sdk { ? ( @ v Rec i ) a ( @ v inout Rec ) b }

@ mk → String { ^ ( string_from `a text that is long enough` ) }

// — the functions —
@ told s x → v { ( nurl_println x ) }

@ eats sink String x → i { ^ ( string_len x ) }

@ never i x → i { ( nurl_panic `never` ) }

@ gen [A] A x → A { ^ x }

@ dflt i x i y = 3 → i { ^ + x y }

@ hands String x → String { ^ x }

@ __priv i x → i { ^ - 0 x }

// — the closures —
@ payload Sdk sdk → v { ?? . sdk a { T told → { ( told @ Rec { 2 } 1 ) } F → {} } }

@ field Sdk sdk → v {
    : ( @ v inout Rec ) told . sdk b
    : ~ Rec r @ Rec { 3 }
    ( told r )
    ( nurl_println_int . r n )
}

@ reads ( @ i String ) eats → v {
    : String a ( mk )
    ( nurl_println_int ( eats a ) )
    ( nurl_println ( string_data a ) )
}

@ comes_back ( @ v i ) never → v { ( never 5 ) }

@ comes_back_in_an_arm ( @ String i ) never b c → String { ^ ? c { ( never 1 ) } { ( never 2 ) } }

@ plain ( @ i i ) gen → i { ^ ( gen 6 ) }

@ one_argument ( @ i i ) dflt → i { ^ ( dflt 7 ) }

@ fresh ( @ String String ) hands → v {
    : ~ String a ( mk )
    = a ( hands a )
    ( nurl_println ( string_data a ) )
}

@ private ( @ i i ) __priv → i { ^ ( __priv 8 ) }

@ library ( @ i i ) string_len ( @ v i ) nurl_exit → v {
    ( nurl_exit ( string_len 9 ) )
}

@ each ( Vec ( @ i i ) ) fs → v { ~ gen fs { ( nurl_println_int ( gen 10 ) ) } }

@ captured → v {
    : ( @ i i ) dflt \ i x → i { ^ * x 11 }
    : ( @ i ) g \ → i { ^ ( dflt 1 ) }
    ( nurl_println_int ( g ) )
}

@ main → i {
    : Sdk sdk @ Sdk {
        @ ?( @ v Rec i ) { T \ Rec r i k → v { ( nurl_println_int . r n ) } }
        \ inout Rec r → v { = . r n + . r n 1 }
    }
    ( payload sdk )
    ( field sdk )
    ( reads \ String q → i { ^ ( string_len q ) } )
    ( comes_back \ i q → v { ( nurl_println_int q ) } )
    ( nurl_println ( string_data ( comes_back_in_an_arm \ i q → String { ^ ( string_from ( nurl_str_int q ) ) } F ) ) )
    ( nurl_println_int ( plain \ i q → i { ^ + q 100 } ) )
    ( nurl_println_int ( one_argument \ i q → i { ^ + q 200 } ) )
    ( fresh \ String q → String { ^ ( string_from ( string_data q ) ) } )
    ( nurl_println_int ( private \ i q → i { ^ + q 300 } ) )
    ( library \ i q → i { ^ + q 400 } \ i q → v { ( nurl_println_int q ) } )
    : ( Vec ( @ i i ) ) fs ( vec_new [( @ i i )] )
    ( vec_push [( @ i i )] fs \ i q → i { ^ + q 500 } )
    ( each fs )
    ( captured )
    ^ 0
}
