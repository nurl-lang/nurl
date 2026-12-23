// map: §7.6 | A2 | runs-clean | - | AGORA-1506: `( eat . xs k )`, `: String z . xs k  ( eat z )`: the slice keeps its element, the sink gets a copy
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: P { String s i n }
: | E { ES String EN }
: Q { [String xs i n }

@ mk i n → String { ^ ( string_from ( nurl_str_cat `an element that is long ` ( nurl_str_int n ) ) ) }
@ eat sink String s → i { ^ ( string_len s ) }
@ eat_p sink P p → i { ^ + . p n ( string_len . p s ) }
@ eat_e sink E e → i { ^ ?? e { ES s → ( string_len s ) EN → 0 } }
@ eat_v sink ( Vec i ) v → i { ^ ( vec_len [i] v ) }
@ eat_o sink ? String o → i { ^ ?? o { T s → ( string_len s ) F → 0 } }
@ keep ( Vec String ) v sink String s → v { ( vec_push [String] v s ) }
@ later_eats String s → i { ^ ( later s ) }

@ main → i {
    : i k 1
    : [String xs [String | ( mk 1 ) ( mk 22 )]
    ( nurl_println_int + ( eat . xs k ) ( eat . xs 0 ) )
    : String z . xs k
    ( nurl_println_int ( eat z ) )
    : ~ String w . xs 0
    ( nurl_println_int ( eat w ) )
    = w ( mk 333 )
    ( nurl_println_int ( eat w ) )
    : ( Vec String ) v ( vec_new [String] )
    ( keep v . xs k )
    ( nurl_println_int + ( later_eats . xs k ) ( string_len . xs k ) )
    : ( @ i ) g \ → i { : String c . xs k ^ ( string_len c ) }
    ( nurl_println_int ( g ) )
    : [P ps [P | @ P { ( mk 1 ) 5 }]
    ( nurl_println_int + ( eat_p . ps 0 ) ( eat_p . ps 0 ) )
    : [E es [E | @ E { ES ( mk 1 ) } @ E { EN }]
    ( nurl_println_int + ( eat_e . es 0 ) ( eat_e . es k ) )
    : [( Vec i ) vs [( Vec i ) | ( vec_new [i] )]
    ( nurl_println_int + ( eat_v . vs 0 ) ( vec_len [i] . vs 0 ) )
    : [? String os [? String | @ ?String { T ( mk 1 ) } @ ?String { F }]
    ( nurl_println_int + ( eat_o . os 0 ) ( eat_o . os 0 ) )
    : Q q @ Q { [String | ( mk 1 ) ( mk 2 )] 2 }
    ( nurl_println_int + ( eat . . q xs k ) ( string_len . . q xs k ) )
    ^ 0
}

@ later String s → i { ^ ( eat ( string_clone s ) ) }
