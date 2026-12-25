// inout_parameter_a_join_picks_given_to_a_sink_and_read_by_the_caller: `( set z ? c a ( mk 2 ) )`, a `inout`: a's value goes where the join picked it, as `( set z a )` takes it; the caller that reads its binding is refused
// main 4a4985b86: accepted; the caller read an empty text, and an element of an empty Vec panicked.
// map: §2.2 | A2 | rejected | - | AGORA-1865: an `inout` parameter a join picks, given to a `sink`
$ `stdlib/core/string.nu`

@ mk i n → String { ^ ( string_from `a text long enough for the heap` ) }

@ set inout String z sink String x → v { = z x }

@ f b c inout String a → v { : ~ String z ( mk 7 ) ( set z ? c a ( mk 2 ) ) }

@ main → i { : ~ String p ( mk 1 ) ( f T p ) ^ - ( string_len p ) 31 }
