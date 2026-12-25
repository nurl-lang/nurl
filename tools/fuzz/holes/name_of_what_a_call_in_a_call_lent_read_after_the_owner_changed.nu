// name_of_what_a_call_in_a_call_lent_read_after_the_owner_changed: `: String v ( id ( pick c a ) )  : ~ String z v  = a ( mk )`, then z
// main ec5b67431: accepted, heap-use-after-free.
// map: §7.6 | A1 | rejected | - | AGORA-1838: lent through a call inside a call
$ `stdlib/core/string.nu`

@ mk → String { ^ ( string_from `a text long enough for the heap` ) }

@ id String x → String { ^ x }

@ ido ? String x → ?String { ^ x }

@ pick b c String x → String { ? c { ^ x } {} ^ ( mk ) }

@ f b c → i { : ~ String a ( mk ) : String v ( id ( pick c a ) ) : ~ String z v = a ( mk ) ^ - ( string_len z ) ( string_len a ) }

@ main → i { ^ + ( f T ) ( f F ) }
