// raw_string_born_a_literal_replaced_under_a_second_name_is_refused: ``: ~ s x `a`  : s y x  = x `b`  ( use y )``
// Closed (AGORA-1771): a `: ~ s` binding owns a copy of the literal's text, so its new value ends what views it.
// v0.105.0: AddressSanitizer: heap-use-after-free.
// map: §2.10 | A2 | rejected | - | AGORA-1771: an owned slot born from a literal, given a new value
@ main → i {
    : ~ s x `a`
    : s y x
    = x `b`
    ( nurl_println y )
    ^ 0
}
