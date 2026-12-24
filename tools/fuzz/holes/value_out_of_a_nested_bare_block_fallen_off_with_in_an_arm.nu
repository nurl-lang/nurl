// value_out_of_a_nested_bare_block_fallen_off_with_in_an_arm: `? c { { : String a ( mk ) a } } { ( mk ) }` as a function's last statement: the inner block released `a`, and the caller got it.
// Whole, through a call, out of a match and two blocks deep: the value moves out, or is copied where it is part of what the block releases.
// map: §7.6 | A2 | runs-clean | - | AGORA-1577: a `?` or `??` a function falls off with is its return's value, as after `^`
$ `stdlib/core/string.nu`

: Bx { String b i n }

@ mk → String { ^ ( string_from `a text long enough for a block of its own` ) }

@ id String a → String { ^ a }

@ whole b c → String { ? c { { : String a ( mk ) a } } { ( mk ) } }

@ lent b c → String { ? c { { : String a ( mk ) ( id a ) } } { ( mk ) } }

@ part b c → String { ? c { { : Bx x @ Bx { ( mk ) 1 } . x b } } { ( mk ) } }

@ outer b c → String { : String a ( mk ) ? c { { { ( id a ) } } } { ( mk ) } }

@ matched ? i o → String { ?? o { T n → { { : String a ( mk ) a } } F → { { ( mk ) } } } }

@ show String t → v { ( nurl_println ( string_data t ) ) }

@ main → i {
    ( show ( whole T ) ) ( show ( whole F ) )
    ( show ( lent T ) ) ( show ( lent F ) )
    ( show ( part T ) ) ( show ( part F ) )
    ( show ( outer T ) ) ( show ( outer F ) )
    ( show ( matched @ ?i { T 1 } ) ) ( show ( matched @ ?i { F } ) )
    ^ 0
}
