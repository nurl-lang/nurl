// Inside a function a parameter's name means the parameter, also when it is
// the function's own (AGORA-1549): its type, its sign, its payloads.
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/io.nu`

@ c u32 c → i32 { ^ ? > c 5 # i32 1 # i32 0 }

@ g u g → i { ^ + # i g 1 }

@ cnt ( Vec i ) cnt → i { ^ ( vec_len [i] cnt ) }

@ o ? String o → i { ?? o { T x → { ^ ( string_len x ) } F → { ^ -1 } } }

@ r ! String i r → String { ?? r { T x → { ^ x } F e → { ^ ( string_from ( nurl_str_int e ) ) } } }

@ k ( @ i i ) k i n → i { ^ ( k n ) }

@ w inout i w → v { = w + w 1 }

@ st inout String st → v { = st ( string_from `new, and long enough for the heap` ) }

@ sk sink String sk → i { ^ ( string_len sk ) }

@ gg [A] ( Vec A ) gg → i { ^ ( vec_len [A] gg ) }

@ down i down → i { ^ ? > down 0 ( up - down 1 ) 77 }

@ up i n → i { ^ ( down n ) }

@ main → i {
    ( nurl_println_int # i ( c # u32 4278190080 ) )
    ( nurl_println_int ( g # u 7 ) )
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 1 )
    ( nurl_println_int ( cnt v ) )
    ( nurl_println_int ( o @ ?String { T ( string_from `abc` ) } ) )
    ( nurl_println ( string_data ( r @ !String i { F 12 } ) ) )
    ( nurl_println_int ( k \ i a → i { ^ * a 2 } 21 ) )
    : ~ i n 4
    ( w n )
    ( nurl_println_int n )
    : ~ String s ( string_from `old, and long enough for the heap` )
    ( st s )
    ( nurl_println ( string_data s ) )
    ( nurl_println_int ( sk s ) )
    ( nurl_println_int ( gg [i] v ) )
    ( nurl_println_int ( down 3 ) )
    ^ 0
}
