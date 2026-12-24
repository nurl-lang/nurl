// diag_match_integer_value_uncovered.nu — a `??` over an integer that gives a
// value needs a `_` arm: without one the value was undefined, here a String
// nobody made. (AGORA-1769)

$ `stdlib/core/string.nu`

@ name i n → String { ^ ?? n { 1 → ( string_from `one` ) } }

@ main → i {
    ( nurl_println ( string_data ( name 3 ) ) )
    ^ 0
}
