// A callee gives one field of its `inout` parameter the view another field held:
// the caller's binding holds it there after the call (AGORA-1929).
// map: §2.4 | A2 | rejected | - | an effect through a view the argument holds is one on what it views
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

: S { s a s b }

@ mk i n → String { ^ ( string_from ( nurl_str_cat `a string long enough for the heap ` ( nurl_str_int n ) ) ) }

@ move inout S k → v { = . k b . k a }

@ main → i {
    : ~ String x ( mk 1 )
    : ~ String y ( mk 2 )
    : ~ S k @ S { ( string_data x ) ( string_data y ) }
    ( move k )
    = x ( mk 3 )
    ( nurl_println . k b )
    ^ 0
}
