// diag_operator_operand_types.nu — an operator given a type it does not
// work on (AGORA-1379). What nurlc let through here, LLVM refused.

$ `stdlib/core/string.nu`

: | Color { Red Green }

@ shift_float f x → f { ^ << x 1 }

@ shift_by_float i x → i { ^ >> x 1.0 }

@ pointer_is_number s p → b { ^ == p 7 }

@ number_is_not_pointer s p i n → b { ^ != n p }

@ complement_text → i { ^ ~ `txt` }

@ match_misspelt Color c → i { ^ ?? c { Red → 1 Gren → 2 } }

@ enum_number_as_tag → i { : Color c @ Color { 1 } ^ 0 }

@ enum_misspelt → i { : Color c @ Color { Gren } ^ 0 }

@ main → i { ^ 0 }
