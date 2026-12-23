// map: §7.6 | A2 | runs-clean | - | AGORA-1506: `( eat . . xs k s )`, `: P z . xs k  ( eat . z s )`, `= w . z s  ( eat w )`: the slice keeps its element whole, the sink gets a copy
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: P { String s ? String o i n }
: PP { P p ( Vec i ) v i m }

@ mk i n → String { ^ ( string_from ( nurl_str_cat `an element that is long ` ( nurl_str_int n ) ) ) }

@ mkp i n → P { ^ @ P { ( mk n ) @ ?String { T ( mk n ) } n } }

@ mkpp i n → PP { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ @ PP { ( mkp n ) v n } }

@ eat sink String s → i { ^ ( string_len s ) }

@ eat_o sink ? String o → i { ^ ?? o { T s → ( string_len s ) F → 0 } }

@ eat_p sink P p → i { ^ + . p n ( string_len . p s ) }

@ eat_v sink ( Vec i ) v → i { ^ ( vec_len [i] v ) }

@ keep ( Vec String ) v sink String s → v { ( vec_push [String] v s ) }

@ rel String s → i { ^ ( eat s ) }

@ main → i {
    : i k 1
    : ~ [P xs [P | ( mkp 1 ) ( mkp 22 )]
    ( nurl_println_int + ( eat . . xs k s ) ( eat_o . . xs k o ) )
    ( nurl_println_int + ( rel . . xs k s ) ( string_len . . xs k s ) )
    : P z . xs k
    ( nurl_println_int + ( eat . z s ) ( eat_o . z o ) )
    ( nurl_println_int ( string_len . z s ) )
    : String t . . xs k s
    ( nurl_println_int ( eat t ) )
    : ~ String w ( mk 333 )
    = w . z s
    ( nurl_println_int ( eat w ) )
    = w t
    ( nurl_println_int ( eat w ) )
    = w ( mk 4444 )
    ( nurl_println_int ( eat w ) )
    : ( Vec String ) v ( vec_new [String] )
    ( keep v . . xs 0 s )
    ( keep v . z s )
    ( nurl_println_int ( vec_len [String] v ) )
    : ~ i n 0
    ~ < n 3 { ( nurl_println_int + ( eat . . xs 0 s ) ( eat . z s ) ) = n + n 1 }
    : [PP ys [PP | ( mkpp 5 )]
    ( nurl_println_int + ( eat_p . . ys 0 p ) ( eat . . . ys 0 p s ) )
    ( nurl_println_int ( eat_v . . ys 0 v ) )
    : PP y . ys 0
    ( nurl_println_int + ( eat_p . y p ) ( eat . . y p s ) )
    ( nurl_println_int + ( string_len . . . ys 0 p s ) ( vec_len [i] . . ys 0 v ) )
    ( nurl_println_int + ( string_len . . xs 0 s ) ( string_len . . xs k s ) )
    ^ 0
}
