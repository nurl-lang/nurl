// name_of_a_name_that_was_given_a_calls_lend_read_after_the_owner_changed: `= v ( id a )  : String z v  = a ( mk )`, then z: an `=` links v to nothing, so nobody is handed the old value
// main ec5b67431: accepted, heap-use-after-free.
// map: §7.6 | A1 | rejected | - | AGORA-1838: a second name of a binding `=` gave what a call lent
$ `stdlib/core/string.nu`

@ mk → String { ^ ( string_from `a text long enough for the heap` ) }

@ id String x → String { ^ x }

@ ido ? String x → ?String { ^ x }

@ pick b c String x → String { ? c { ^ x } {} ^ ( mk ) }

@ main → i { : ~ String a ( mk ) : ~ String v ( mk ) = v ( id a ) : String z v = a ( mk ) ^ - ( string_len z ) ( string_len a ) }
