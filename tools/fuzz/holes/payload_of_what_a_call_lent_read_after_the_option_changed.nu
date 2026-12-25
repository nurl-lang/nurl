// payload_of_what_a_call_lent_read_after_the_option_changed: `?? ( ido o ) { T x → { : String z x  = o @ ?String { F }  … z } … }`
// main ec5b67431: accepted, heap-use-after-free.
// map: §7.6 | A1 | rejected | - | AGORA-1838: the payload of an option a call lent
$ `stdlib/core/string.nu`

@ mk → String { ^ ( string_from `a text long enough for the heap` ) }

@ id String x → String { ^ x }

@ ido ? String x → ?String { ^ x }

@ pick b c String x → String { ? c { ^ x } {} ^ ( mk ) }

@ main → i {
    : ~ ? String o @ ?String { T ( mk ) }
    ?? ( ido o ) { T x → { : String z x = o @ ?String { F } ^ - ( string_len z ) 31 } F → { ^ 1 } }
}
