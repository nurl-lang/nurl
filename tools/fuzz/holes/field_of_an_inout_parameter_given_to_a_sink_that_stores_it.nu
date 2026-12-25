// field_of_an_inout_parameter_given_to_a_sink_that_stores_it: `( set z . w f )`, w `inout`, set's `sink` parameter assigned into z: the field leaves w, which goes back without it: refused
// main 4a4985b86: accepted; the caller read an empty text, and an element of an empty Vec panicked.
// map: §2.12 | A2 | rejected | - | AGORA-1865: a part of an `inout` parameter given to a `sink` that keeps it
$ `stdlib/core/string.nu`

: B { String f i k }

@ mk i n → String { ^ ( string_from `a text long enough for the heap` ) }

@ set inout String z sink String x → v { = z x }

@ f inout B w → v { : ~ String z ( mk 7 ) ( set z . w f ) }

@ main → i { : ~ B b @ B { ( mk 1 ) 1 } ( f b ) ^ - ( string_len . b f ) 31 }
