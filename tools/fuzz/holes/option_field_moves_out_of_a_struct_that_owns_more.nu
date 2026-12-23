// option_field_moves_out_of_a_struct_that_owns_more: a field that is an option,
// put in a returned literal or the value of an arm, leaves its struct, and the
// struct releases what else it holds.
// map: §7.6 | A2 | runs-clean | - | AGORA-1493: the field's type was read up to its first blank, and the struct was not released at all

$ `stdlib/core/string.nu`

: R { ? String o String z }

: S { ? ? String o String z }

@ text → String { ^ ( string_from `a text long enough for the heap` ) }

@ size ? String x → i { ^ ?? x { T q → ( string_len q ) F → 0 } }

@ wrapped b c → ?? String {
    : R w @ R { @ ?String { T ( text ) } ( text ) }
    ? c { ^ @ ?? String { T . w o } } {}
    ^ @ ?? String { F }
}

@ inner b c → ?? String {
    : S w @ S { @ ?? String { T @ ?String { T ( text ) } } ( text ) }
    ? c { ^ @ ?? String { T . . w o 1 } } {}
    ^ @ ?? String { F }
}

@ arm b c → i {
    : ?String r ? c { : R w @ R { @ ?String { T ( text ) } ( text ) } . w o } @ ?String { F }
    ^ ( size r )
}

@ total ? ? String x → i { ^ ?? x { T p → ( size p ) F → 0 } }

@ main → i {
    ( nurl_println_int + + ( total ( wrapped T ) ) ( total ( wrapped F ) ) + + ( total ( inner T ) ) ( total ( inner F ) ) + ( arm T ) ( arm F ) )
    ^ 0
}
