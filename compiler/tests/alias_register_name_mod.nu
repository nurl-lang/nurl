// fixture: module; alias_register_name_mod.nu — a module whose struct is
// named 'r' and digits (diag_type_named_like_a_register_behind_alias.nu).

: r24 { i a i b }

@ make_pair i a i b → r24 { ^ @ r24 { a b } }
