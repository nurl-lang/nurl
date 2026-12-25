// lend_on_one_path_of_an_owner_moved_on_the_other_then_replaced: `? c { = z ( id a ) } { = z a }  = a ( mk )`, then z: replacing a ends what it lent where it had not moved
// main ec5b67431: accepted, heap-use-after-free.
// map: §2.4 | A1 | rejected | - | AGORA-1838: an owner moved on one path only, given a new value
$ `stdlib/core/string.nu`

@ mk → String { ^ ( string_from `a text long enough for the heap` ) }

@ id String x → String { ^ x }

@ ido ? String x → ?String { ^ x }

@ pick b c String x → String { ? c { ^ x } {} ^ ( mk ) }

@ f b c → i { : ~ String a ( mk ) : ~ String z ( mk ) ? c { = z ( id a ) } { = z a } = a ( mk ) ^ - ( string_len z ) ( string_len a ) }

@ main → i { ^ + ( f T ) ( f F ) }
