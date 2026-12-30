// AGORA-2030: an answer per call that is a struct: a parameter lent, or a fresh
// value put into a cell of the caller's, and handed on.
$ `stdlib/core/string.nu`

: P { String name i n }

@ mk → P { ^ @ P { ( string_from `none` ) 0 } }

@ pick b c P a → P { ? c { ^ a } {} ^ ( mk ) }

@ up b c P a → P { ^ ( pick c a ) }

@ main → i { : P x @ P { ( string_from `ab` ) 1 } : P y ( up T x ) : P z ( pick F x ) ^ - + ( string_len . y name ) ( string_len . z name ) 6 }
