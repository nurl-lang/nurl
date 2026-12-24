// closure_returns_a_vec_get_payload_with_a_destructor_of_its_own_vec: a `vec_get` payload of the body's own Vec, handed back: taken out of its slot.
// main's compiler: compiled, ran clean.
// AGORA-1489: refused. The slot the element was taken out of was left all zeros, and the Vec ran the destructor on them; this one only happens to do nothing there. The payload is a lend (et_slot_no_empty), and vec_remove hands the element over.
// map: §7.6 | A2 | rejected | - | agora #372: a `vec_get` payload of the body's own Vec, handed back: taken out of its slot
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: Conn { String name }

% Drop Conn { @ drop Conn c → v { ( nurl_println ( string_data . c name ) ) } }

@ main → i {
    : ( @ Conn ) f \ → Conn {
        : ( Vec Conn ) cs ( vec_new [Conn] )
        ( vec_push [Conn] cs @ Conn { ( string_from `an element name long enough to live on the heap for sure` ) } )
        ?? ( vec_get [Conn] cs 0 ) { T e → { ^ e } F → { ^ @ Conn { ( string_from `none` ) } } }
    }
    : Conn a ( f )
    ^ 0
}
