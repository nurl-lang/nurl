// returned_struct_over_a_nested_literal_naming_a_no_copy_parameter_runs_clean: AGORA-1958 — a struct handed back whose field is a literal that names a parameter with no copy, `^ @ R { @ In { w } ( mk ) }`, beside a field of its own: named by a second name (`: K w p`), both the name and the result released the value (use after free); beside a closure, the closure's environment leaked.
// map: §7.6 | B | runs-clean | - | AGORA-1958: a literal takes a parameter over whatever name it goes by, and a closure's environment is a value of the literal's own
$ `stdlib/core/string.nu`

: K { String t i n }

% Drop K { @ drop K k → v { ( nurl_println ( string_data . k t ) ) } }

@ text → String { ^ ( string_from `a string that is long enough` ) }

@ mk i n → K { ^ @ K { ( text ) n } }

@ clo i k → ( @ i ) { : String w ( text ) ^ \ → i { ^ + k ( string_len w ) } }

: In { K k i n }

: R { In a String s }

: C { In a ( @ i ) f }

@ named K p → R { : K w p ^ @ R { @ In { w 1 } ( text ) } }

@ bare K p → R { ^ @ R { @ In { p 1 } ( text ) } }

@ beside_a_closure K p → C { ^ @ C { @ In { p 1 } ( clo 3 ) } }

@ named_beside_a_closure K p → C { : K w p ^ @ C { @ In { w 1 } ( clo 4 ) } }

@ main → i {
    : R a ( named ( mk 1 ) )
    ( nurl_println ( string_data . a s ) )
    : R b ( bare ( mk 2 ) )
    ( nurl_println_int . . . b a k n )
    : C c ( beside_a_closure ( mk 3 ) )
    : ( @ i ) g . c f
    ( nurl_println_int ( g ) )
    : C d ( named_beside_a_closure ( mk 4 ) )
    ( nurl_println_int . . . d a k n )
    ^ 0
}
