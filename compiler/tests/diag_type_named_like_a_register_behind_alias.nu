// diag_type_named_like_a_register_behind_alias.nu — a module's type
// imported under an alias is judged by the module's own name: `r24`
// behind `geo` is spelled `geo__r24`, which the compiler's own values do
// not clash with, but the same module imported without an alias would
// declare `r24` (diag_type_named_like_a_register.nu). The rule is the
// module's, however it is imported, and the message names the module's
// name, not the spelling.

$ `compiler/tests/alias_register_name_mod.nu` geo

@ main → i {
    : geo::r24 p ( geo::make_pair 1 2 )
    ^ - . p a 1
}
