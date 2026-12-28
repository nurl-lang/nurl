// A closure gives one field of what it captured the view another field held: the
// binding holds it there once the closure ran (AGORA-1929).
// map: §2.4 | A2 | rejected | - | an effect through a view the argument holds is one on what it views
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

: S { s a s b }

@ mk i n → String { ^ ( string_from ( nurl_str_cat `a string long enough for the heap ` ( nurl_str_int n ) ) ) }

@ main → i {
    : ~ String x ( mk 1 )
    : ~ String y ( mk 2 )
    : ~ S k @ S { ( string_data x ) ( string_data y ) }
    : ( @ v ) f \ → v { = . k b . k a }
    ( f )
    = x ( mk 3 )
    ( nurl_println . k b )
    ^ 0
}
