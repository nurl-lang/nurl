// struct_that_views_itself_lent_on_one_path_and_made_on_the_other_runs_clean: a function lends an element that views a part of its own on one path, and makes one on the other, and the result is given to a `sink`
// `*` in a part of what a parameter holds is an element: the view is held where the element held it.
// map: §2.10 | A2 | runs-clean | - | AGORA-2270: a function lends an element that views a part of its own on one path, and makes one on the other, and the result is given to a `sink`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: SV { String t s v }

@ mk i n → SV { : String t ( string_from `a text long enough for the heap` ) ( string_push_int t n ) : s v ( string_data t ) ^ @ SV { t v } }

@ eat sink SV x → i { ^ ( nurl_str_len . x v ) }

@ some b c ( Vec SV ) v → ?SV { ? c { ^ ( vec_get [SV] v 0 ) } {} ^ @ ?SV { T ( mk 5 ) } }

@ main → i {
    : ( Vec SV ) v ( vec_new [SV] )
    ( vec_push [SV] v ( mk 1 ) )
    ?? ( some T v ) { T a → { ( nurl_println_int ( eat a ) ) } F → {} }
    ?? ( some F v ) { T a → { ( nurl_println_int ( eat a ) ) } F → {} }
    ( nurl_println_int ( vec_len [SV] v ) )
    ^ 0
}
