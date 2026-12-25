// option_parameter_given_back_to_its_name_and_returned_runs_clean: a `: ~`
// name of an option parameter is lent the caller's value, given it once more
// or not, and lends it back whole. Returned in an option or a struct it was
// handed to nobody and leaked, one with no copy or with one (AGORA-1844).
// map: §2.2, §7.6 | A2 | runs-clean | - | a name given the value it already holds changes nothing
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

@ mkh i n → H { ^ @ H { n ( string_from `some text on the heap, long` ) } }

@ ush H h → i { ^ + . h n ( string_len . h t ) }

@ eath sink H h → i { ^ ( ush h ) }

@ mko i n → ?H { ^ @ ?H { T ( mkh n ) } }

@ uso ? H h → i { ^ ?? h { T q → ( ush q ) F → 0 } }

@ eato sink ? H h → i { ^ ( uso h ) }

: BO { ? H f i k }

@ again ? H a → ?? H { : ~ ? H v a = v a ^ @ ?? H { T v } }

@ held ? H a → ?? H { : ~ ? H v a ^ @ ?? H { T v } }

@ boxed ? H a → BO { : ~ ? H v a = v a ^ @ BO { v 1 } }

@ other ? H a → ?H { : ~ ? H v ( mko 2 ) = v a : ~ ? H z v ^ z }

@ text ? String a → ?? String { : ~ ? String v @ ?String { T ( string_from `another text on the heap` ) } = v a ^ @ ?? String { T v } }

@ main → i {
    ( nurl_println_int ?? ( again ( mko 1 ) ) { T q → ( uso q ) F → 0 } )
    ( nurl_println_int ?? ( held ( mko 2 ) ) { T q → ( uso q ) F → 0 } )
    : BO b ( boxed ( mko 3 ) )
    ( nurl_println_int ( uso . b f ) )
    : ?H p ( mko 4 )
    : ?H z ( other p )
    ( nurl_println_int + ( uso z ) ( uso p ) )
    : ?? String t ( text @ ?String { T ( string_from `some text on the heap` ) } )
    ( nurl_println_int ?? t { T q → ?? q { T s → ( string_len s ) F → 0 } F → 0 } )
    ^ 0
}
