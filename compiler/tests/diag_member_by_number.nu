// diag_member_by_number.nu — `. x 0` reads a slice's element or an option's
// or a result's part; everything else is read by name, matched or called
// (AGORA-1379).

$ `stdlib/core/string.nu`

: Pt { i x i y }
: | Color { Red Green }

% Speak [T] { @ speak T x → i }

% Speak Pt { @ speak Pt p → i { ^ . p x } }

@ of_struct → i { : Pt p @ Pt { 1 2 } ^ . p 0 }

@ of_enum → i { : Color c @ Color { Green } ^ . c 0 }

@ of_closure → i { : ( @ i i ) f \ i n → i { ^ n } ^ # i . f 0 }

@ of_trait_object → i { : %Speak d ( dyn Speak @ Pt { 1 2 } ) ^ # i . d 0 }

@ of_number → i { : i n 3 ^ . n 0 }

@ of_string → i { : String t ( string_from `a` ) ^ . t 0 }

@ below_zero → i { : [i xs [i | 1 2] ^ . xs -1 }
@ unknown_name → i { : [i xs [i | 1 2] ^ . xs count }
@ option_by_name → i { : ?i o @ ?i { T 3 } ^ . o value }
@ index_of_type → i { : [i xs [i | 1 2] : f k 1.0 ^ . xs k }

@ main → i { ^ 0 }
