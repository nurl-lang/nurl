// literal_items_narrowed_to_their_fields.nu — an item of a struct or enum
// literal is stored as the type its field or payload declares: 257 in a
// `u` field is 1, 200 in an `i8` field is -56, 300 in a `u` payload is
// 44. A widening read (`# i`) sees the stored value, so nurl-cert's
// interpreter (tools/ncore/interp.sh, AGORA-1108) must narrow each item
// of the core IR's `agg` the same way to agree with the binary.
//
// Determinism: pure computation + stdout, no clock/socket/env.

: S { u x i8 y i z }
: | E { A u B }

@ main → i {
    : S s @ S { 257 200 -3 }
    ( nurl_println_int # i . s x )
    ( nurl_println_int # i . s y )
    ( nurl_println_int . s z )
    : E e @ E { A 300 }
    ?? e { A v → ( nurl_println_int # i v ) B → {} }
    ^ 0
}
