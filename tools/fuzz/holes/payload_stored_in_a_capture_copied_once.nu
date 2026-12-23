// payload_stored_in_a_capture_copied_once: a closure that stores a payload in a captured binding, `?? r { T s → { = out s } … }`, copied it and took the result over as well, which leaked the original.
// On the runs the result owns its payload, `out` takes it over; on the others it gets one copy.
// map: §7.6 | A2 | runs-clean | - | AGORA-1471: a payload of a closure's own result stored in a captured binding
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

@ txt → String { ^ ( string_from `a text long enough for a block of its own` ) }

@ maybe String s String t i k → !String i { ? > k 0 { ^ @ !String i { T ( txt ) } } {} ^ @ !String i { T s } }

@ size i k → i {
    : ~ String out ( string_from `own` )
    : String other ( txt )
    : ( @ v ) f \ → v {
        : ( Vec String ) v ( vec_new [String] )
        ( vec_push [String] v ( txt ) )
        : !String i r ( maybe ( vec_at [String] v 0 ) other k )
        ?? r { T s → { = out s } F e → {} }
    }
    ( f )
    ( f )
    ^ ( string_len out )
}

@ main → i { ( nurl_println_int ( size 0 ) ) ( nurl_println_int ( size 1 ) ) ^ 0 }
