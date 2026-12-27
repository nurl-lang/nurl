// struct_with_a_view_of_itself_lent_inside_an_option_handed_back_refused: `?? ( some c v ) { T a → { ^ a } … }`, `some` lends an element of the local `v`, a struct whose `s` shows its own String.
// Closed: the view in the option's payload was not followed to `v`, so `^ a` handed back one into what the return released. AGORA-1918. ASan: heap-use-after-free.
// map: §7.6 | A2 | rejected | - | what a call lends inside an option is a view of what the argument holds, at the payload's place
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ st i n → String { ^ ( string_from ? == n 1 `a text long enough for the heap` `another text that is long enough` ) }

: SV { String t s v }

@ ms i n → SV { : String t ( st n ) : s v ( string_data t ) ^ @ SV { t v } }

@ us SV x → i { ^ + ( string_len . x t ) ( nurl_str_len . x v ) }

@ some b c ( Vec SV ) v → ?SV { ? c { ^ ( vec_get [SV] v 0 ) } {} ^ @ ?SV { T ( ms 5 ) } }

@ f b c → SV {
    : ( Vec SV ) v ( vec_new [SV] )
    ( vec_push [SV] v ( ms 1 ) )
    ?? ( some c v ) { T a → { ^ a } F → {} }
    ^ ( ms 4 )
}

@ main → i { : SV z ( f T ) ( nurl_println_int ( us z ) ) ^ 0 }
