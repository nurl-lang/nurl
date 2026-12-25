// field_a_call_lent_in_a_block_given_to_a_sink_runs_clean: `( eat { . ( lendb w ) f } )`: the block lends the field, and the `sink` is given a copy
// main af4b5c03f: the field went over as it was, and w released it again: use after free.
// map: §7.6 | A2 | runs-clean | - | AGORA-1865: a field out of what a call lent, through a value block
$ `stdlib/core/string.nu`

: B { String f i k }

@ mk i n → String { ^ ( string_from `a text long enough for the heap` ) }

@ lendb B w → B { ^ w }

@ mkb → B { ^ @ B { ( mk 3 ) 1 } }

@ set inout String z sink String x → v { = z x }

@ eat sink String x → i { ^ ( string_len x ) }

@ f → i { : B w ( mkb ) : ~ String z ( mk 7 ) ( set z { . ( lendb w ) f } ) ^ + ( string_len z ) ( string_len . w f ) }

@ g → i { : B w ( mkb ) ^ + ( eat { . ( lendb w ) f } ) ( string_len . w f ) }

@ h → i { ^ ( eat { . ( mkb ) f } ) }

@ check b ok s what → v { ? ! ok { ( nurl_eprintln ( nurl_str_cat `probe check failed: ` what ) ) } {} }

@ main → i {
    ( check == + ( f ) + ( g ) ( h ) 155 `the values read` )
    ^ 0
}
