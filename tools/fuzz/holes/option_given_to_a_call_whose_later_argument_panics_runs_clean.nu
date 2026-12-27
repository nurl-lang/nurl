// `( eat o ( cnt n ) )`, `o` an option of a type with a destructor, which `eat` takes over, and `cnt` panics.
// Closed: an option, an enum and what a `sink` takes were read and handed over before the later arguments ran, so
// the panic left the value to nobody. AGORA-1924. ASan: leak.
// map: §7.6 | A2 | runs-clean | - | a binding named as an argument owns its value until the call runs
$ `stdlib/core/string.nu`
$ `stdlib/std/panic.nu`

: K { i n String s }

% Drop K { @ drop K k → v { ( nurl_print `[drop ` ) ( nurl_print ( nurl_str_int . k n ) ) ( nurl_print `]` ) } }

: | U { One K None }

@ kk i n → K { ^ @ K { n ( string_from `a text long enough for the heap` ) } }

@ cnt i n → i { ? > n 2 { ( panic `boom` ) } {} ^ n }

@ by_opt i n → i { : ?K o @ ?K { T ( kk n ) } ^ ( eat o ( cnt n ) ) }

@ by_enum i n → i { : U u @ U { One ( kk n ) } ^ ( eatu u ( cnt n ) ) }

@ run ( @ i ) f → v { ?? ( recover \ → v { ( nurl_println_int ( f ) ) } ) { T _ → {} F e → ( nurl_println ` caught` ) } }

@ main → i {
    ( run \ → i { ^ ( by_opt 1 ) } ) ( run \ → i { ^ ( by_opt 5 ) } )
    ( run \ → i { ^ ( by_enum 1 ) } ) ( run \ → i { ^ ( by_enum 5 ) } )
    ^ 0
}

@ eat sink ? K o i m → i { ^ ?? o { T k → + . k n m F → - 0 m } }

@ eatu sink U u i m → i { ^ ?? u { One k → + . k n m None → - 0 m } }
