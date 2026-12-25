// inout_parameter_in_a_block_given_to_a_sink_and_read_by_the_caller: `( set z { a } )`, a `inout`: handed over as by its name, and gone for the caller: refused
// main af4b5c03f: accepted; the caller read an empty text.
// map: §2.2 | A2 | rejected | - | AGORA-1865: an `inout` parameter through a value block, given to a `sink`
$ `stdlib/core/string.nu`

@ mk i n → String { ^ ( string_from `a text long enough for the heap` ) }

@ set inout String z sink String x → v { = z x }

@ f inout String a → v { : ~ String z ( mk 7 ) ( set z { a } ) }

@ main → i { : ~ String p ( mk 1 ) ( f p ) ^ - ( string_len p ) 31 }
