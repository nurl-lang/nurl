// field_of_a_result_put_in_a_struct: a field read straight out of a call's
// result, `. ( f w ) s`, leaves that result where the call made it and is copied
// where the call lent it. Stored in a field it was copied in both cases, and the
// one taken out leaked; in a returned literal the copy was taken for `w` itself,
// which was then released by nobody.
// map: §7.6 | A2 | runs-clean | - | AGORA-1456: a field of a call's result was counted as the binding the call read
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

: Q { String s ( Vec String ) v ? String o }
: W { Q q i n }
: B { i n String s ? String o }

@ txt → String { ^ ( string_from `a text long enough for a block of its own` ) }

@ fresh → Q {
    : ( Vec String ) v ( vec_new [String] )
    ( vec_push [String] v ( txt ) )
    ^ @ Q { ( txt ) v @ ?String { T ( txt ) } }
}

@ lent W w → Q { ^ . w q }

@ either W w i k → Q { ? > k 0 { ^ ( fresh ) } {} ^ . w q }

@ len ? String o → i { ?? o { T s → { ^ ( string_len s ) } F → { ^ 0 } } }

@ eato sink ? String o → i { ^ ( len o ) }

@ lit → B { : W w @ W { ( fresh ) 1 } ^ @ B { 1 . ( lent w ) s . ( lent w ) o } }

@ litx i k → B { : W w @ W { ( fresh ) 1 } ^ @ B { 1 . ( either w k ) s . ( either w k ) o } }

@ opt → ?( Vec String ) { : W w @ W { ( fresh ) 1 } ^ @ ?( Vec String ) { T . ( lent w ) v } }

@ store i k → i {
    : W w @ W { ( fresh ) 1 }
    : ~ B b @ B { 1 ( txt ) @ ?String { F } }
    = . b s . ( either w k ) s
    = . b o . ( either w k ) o
    ^ + + ( string_len . b s ) ( len . b o ) ( string_len . . w q s )
}

@ given i k → i {
    : W w @ W { ( fresh ) 1 }
    ^ ( eato . ( either w k ) o )
}

@ main → i {
    : B b ( lit )
    ( nurl_println_int + ( string_len . b s ) ( len . b o ) )
    : ~ i k 0
    ~ < k 2 {
        : B x ( litx k )
        ( nurl_println_int + ( string_len . x s ) ( len . x o ) )
        ( nurl_println_int ( store k ) )
        ( nurl_println_int ( given k ) )
        = k + k 1
    }
    ?? ( opt ) { T v → ( nurl_println_int ( string_len ( vec_at [String] v 0 ) ) ) F → {} }
    ^ 0
}
