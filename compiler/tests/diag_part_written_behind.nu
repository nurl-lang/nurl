// diag_part_written_behind.nu — a part of a value, or a call, written as
// other languages write it: `p.x`, `p.a.b`, `xs.0`, `t.len()`. The message
// gives the NURL form with the program's own names (AGORA-1546).

$ `stdlib/core/string.nu`

: P { i x i y }
: Q { P a P b }

@ field P p → i { ^ p . x }

@ field_of_field Q q → i { ^ + q . a . x q . b . y }

@ element [i xs → i { ^ xs . 0 }

@ length [i xs → i { : i n xs . length ^ n }

@ of_a_call → i { ^ ( mk ) . y }

@ stored → i { : ~ P p ( mk ) = p . x 5 ^ . p x }

@ method String t → i { ^ t . len () }

@ unknown_method String t → i { ^ t . shout () }

@ no_call String t → i {
    length
    ^ 0
}

@ mk → P { ^ @ P { 1 2 } }

@ main → i { ^ 0 }
