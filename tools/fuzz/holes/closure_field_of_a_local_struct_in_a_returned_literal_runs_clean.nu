// closure_field_of_a_local_struct_in_a_returned_literal_runs_clean: `^ @ B { . w f 1 }`, `w` a local that holds a closure.
// Closed: the literal took a copy of the closure and the field was emptied too, so nothing released the first env. AGORA-1918. ASan: leak.
// map: §7.6 | A2 | runs-clean | - | a returned literal that copies a closure out of a struct leaves the struct its own
$ `stdlib/core/string.nu`

@ st i n → String { ^ ( string_from ? == n 1 `a text long enough for the heap` `another text that is long enough` ) }

@ mk i n → ( @ i ) { : String t ( st n ) ^ \ → i { ^ ( string_len t ) } }

: B { ( @ i ) f i k }

@ f → B { : ~ B w @ B { ( mk 1 ) 1 } ^ @ B { . w f 2 } }

@ g sink B w → ?( @ i ) { ^ @ ?( @ i ) { T . w f } }

@ main → i {
    : B z ( f )
    : ( @ i ) q . z f
    ( nurl_println_int ( q ) )
    ( nurl_println_int ?? ( g @ B { ( mk 2 ) 1 } ) { T q → ( q ) F → 0 } )
    ^ 0
}
