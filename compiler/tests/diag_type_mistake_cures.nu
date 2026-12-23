// diag_type_mistake_cures.nu — a value of the wrong type, in each place a
// value stands: the error is at the value and holds the code that mends it
// (AGORA-1379). What nurlc let through here, LLVM refused.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: Pt { i x i y }
: Two { Pt p s name }
: | Color { Red Green }
: | Shape { Dot Circle f Named String }

@ take i a i b → i { ^ + a b }

@ take_pt Pt p → i { ^ . p x }

@ some i n → ?i { ^ @ ?i { T n } }

@ text → String { ^ ( string_from `12` ) }

@ bind_number_to_struct → i { : Pt p 7 ^ 0 }

@ bind_struct_to_number → i { : Pt p @ Pt { 1 2 } : i n p ^ n }

@ bind_option_to_number → i { : i n ( some 3 ) ^ n }

@ bind_string_to_number → i { : i n `12` ^ n }

@ assign_float → i { : ~ i n 0 = n 1.5 ^ n }

@ assign_enum → i { : ~ i n 0 = n @ Color { Green } ^ n }

@ store_field → i { : ~ Two t @ Two { @ Pt { 1 2 } `a` } = . t p 7 ^ 0 }

@ argument_option → i { ^ ( take 1 ( some 3 ) ) }

@ argument_struct → i { : Pt p @ Pt { 1 2 } ^ ( take p 2 ) }

@ argument_number → i { ^ ( take_pt 5 ) }

@ literal_field → i { : Two t @ Two { 5 `a` } ^ 0 }

@ literal_payload → i { : Shape c @ Shape { Circle `x` } ^ 0 }

@ literal_string_payload → i { : Shape c @ Shape { Named 5 } ^ 0 }

@ literal_option → i { : ?i o @ ?i { T `x` } ^ 0 }

@ slice_element → i { : [i xs [i | 1 `2` 3] ^ 0 }
@ returned → i { ^ ( text ) }
@ call_by_name → i { ^ ( take b : 1.5 a : 2 ) }
@ closure_argument → i { : ( @ i i ) f \ i n → i { ^ n } ^ ( f `3` ) }
@ closure_of_a_result → i { : ( @ i ! i s ? i ) f 5 ^ 0 }
: i g_limit `ten`

@ main → i { ^ 0 }
