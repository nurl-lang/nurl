// local_a_block_ends_in_kept_by_what_it_is_given_to_runs_clean: `@ ?SV { T { : SV a ( ms 1 )  a } }`, `( vec_push y { : SV a …  a } )` and `= . w f { … a }`, `SV` with an `s` into its own String.
// Closed: each kept a copy whose `s` still showed the block's local, which was released. AGORA-1918. ASan: heap-use-after-free.
// map: §7.6 | A2 | runs-clean | - | what keeps the value of a block that ends in a local of its own takes that local over
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ st i n → String { ^ ( string_from ? == n 1 `a text long enough for the heap` `another text that is long enough` ) }

: SV { String t s v }

@ ms i n → SV { : String t ( st n ) : s v ( string_data t ) ^ @ SV { t v } }

@ us SV x → i { ^ + ( string_len . x t ) ( nurl_str_len . x v ) }

: B { SV f i k }

@ lit → ?SV { ^ @ ?SV { T { : SV a ( ms 1 ) a } } }

@ push b c → i {
    : ( Vec SV ) y ( vec_new [SV] )
    ? c { ( vec_push [SV] y { : SV a ( ms 1 ) a } ) } {}
    ( vec_push [SV] y { { : SV a ( ms 2 ) a } } )
    ^ ( us ( vec_at [SV] y 0 ) )
}

@ field b c → i {
    : ~ B w @ B { ( ms 2 ) 1 }
    ? c { = . w f { : SV a ( ms 1 ) a } } {}
    ^ ( us . w f )
}

@ main → i {
    ( nurl_println_int ?? ( lit ) { T x → ( us x ) F → 0 } )
    ( nurl_println_int + ( push T ) ( push F ) )
    ( nurl_println_int + ( field T ) ( field F ) )
    ^ 0
}
