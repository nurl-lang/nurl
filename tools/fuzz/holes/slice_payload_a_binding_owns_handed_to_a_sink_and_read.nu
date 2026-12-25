// slice_payload_a_binding_owns_handed_to_a_sink_and_read: `?? q { T e → { ( eat e k ) … . e k } …`, q an option of a slice: e goes out of q, and reading it after is refused, as for a String
// v0.105.0 and main ec5b67431: accepted, released twice.
// map: §7.6 | A1 | rejected | - | AGORA-1818: the slice payload of an option that a binding owns, given to a `sink`
@ mk i n → ?[i { ^ ? > n 2 @ ?[i { T [i | n 2 3] } @ ?[i { F } }
@ eat sink [i x i k → i { ^ . x k }
@ main → i {
    : ?[i q ( mk 3 )
    : ~ i k 0
    ?? q { T e → { ( nurl_println_int ( eat e k ) ) ( nurl_println_int . e k ) } F → {} }
    ^ 0
}
