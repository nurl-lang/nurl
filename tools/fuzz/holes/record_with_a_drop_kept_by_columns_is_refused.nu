// record_with_a_drop_kept_by_columns_is_refused: a record of one number with a `% Drop` that frees by it, pushed into a Soa and read out of it twice
// Closed before it was merged (review of AGORA-2003): `mem_with_field_bits` makes a record of the bits of its fields, so each one read out ran the `% Drop` for the same number. A type with a `% Drop` is refused by all the `mem_field` forms.
// map: §7.2 | A1 | rejected | - | a record with a `% Drop` made again from the bits of its fields
$ `stdlib/std/soa.nu`

: Token { i fd }

: ~ i closed 0

% Drop Token { @ drop Token t → v { = closed + closed 1 } }

@ twice → v {
    : ( Soa Token ) t ( soa_new [Token] )
    ( soa_push [Token] t @ Token { 3 } )
    : Token a ( soa_at [Token] t 0 )
    : Token b2 ( soa_at [Token] t 0 )
    ( nurl_println_int + . a fd . b2 fd )
}

@ main → i {
    ( twice )
    ? > closed 1 { ( nurl_eprintln `probe check failed: one token closed more than once` ) ^ 1 } {}
    ^ 0
}
