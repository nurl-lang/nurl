// binding_moved_to_a_name_then_renewed_by_a_closure_through_an_inout: `: String q m  : g \ → v { ( renew m ) }  ( g )  ( show q )`, `renew` giving its `inout` parameter a new value
// `q` took the value over, and the body still handed `m` on: `renew` released what `q` holds. On main c2d72a573 `q` was read after that; 32 of 160 programs of the kind.
// map: §7.5 | A1 | rejected | - | AGORA-1581: a closure that changes a binding by pointer reads it where it is made

$ `stdlib/core/string.nu`

@ mk → String { ^ ( string_from `a text of its own, long enough` ) }

@ renew inout String x → v { = x ( mk ) }

@ show String x → v { ( nurl_println ( string_data x ) ) }

@ main → i {
    : ~ String m ( mk )
    ? T {
        : String q m
        : ( @ v ) g \ → v { ( renew m ) }
        ( g )
        ( show q )
    } {}
    ^ 0
}
