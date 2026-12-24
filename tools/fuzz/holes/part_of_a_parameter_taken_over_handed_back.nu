// part_of_a_parameter_taken_over_handed_back: `^ ? c . r s ( mk )`, r a parameter this function hands to a `sink` on another path: the part went out as a lend, r was released on the way out, and the caller read it after.
// A field, an option's and an enum's payload, through a join, a name pointed elsewhere and falling off the end; r declared `sink` or taken over on another path.
// map: §7.6 | A2 | runs-clean | - | AGORA-1577: what a function hands back of a parameter it takes over is a copy, as a part of a local is
$ `stdlib/core/string.nu`

: Bx { String s i n }

: Ob { ? String o i n }

: | En { No Has Bx }

@ mk → String { ^ ( string_from `a text long enough for a block of its own` ) }

@ mkb → Bx { ^ @ Bx { ( mk ) 1 } }

@ mko → Ob { ^ @ Ob { @ ?String { T ( mk ) } 1 } }

@ eat sink Bx r → v {}

@ eato sink Ob r → v {}

@ eate sink En r → v {}

@ joined Bx r b c b z → String { ? z { ( eat r ) ^ ( mk ) } {} ^ ? c . r s ( mk ) }

@ pointed sink Bx r b c → String { : ~ String x . r s ? c {} { = x ( mk ) } ^ x }

@ pointed_given Bx r b c b z → String { ? z { ( eat r ) ^ ( mk ) } {} : ~ String x . r s ? c {} { = x ( mk ) } ^ x }

@ option Ob r b z → String { ? z { ( eato r ) ^ ( mk ) } {} ^ ?? . r o { T x → x F → ( mk ) } }

@ fallen Ob r b z → String { ? z { ( eato r ) ^ ( mk ) } {} ?? . r o { T x → x F → ( mk ) } }

@ second sink Ob r String y b c → String { : Ob b r ?? . b o { T x → { ^ ? c x y } F → {} } ^ y }

@ enum En r b z → String { ? z { ( eate r ) ^ ( mk ) } {} ^ ?? r { Has x → . x s No → ( mk ) } }

@ show String t → v { ( nurl_println ( string_data t ) ) }

@ main → i {
    ( show ( joined ( mkb ) T F ) ) ( show ( joined ( mkb ) F F ) ) ( show ( joined ( mkb ) T T ) )
    ( show ( pointed ( mkb ) T ) ) ( show ( pointed ( mkb ) F ) )
    ( show ( pointed_given ( mkb ) T F ) ) ( show ( pointed_given ( mkb ) F F ) )
    ( show ( option ( mko ) F ) ) ( show ( option ( mko ) T ) )
    ( show ( fallen ( mko ) F ) ) ( show ( fallen ( mko ) T ) )
    : String y ( mk )
    ( show ( second ( mko ) y T ) ) ( show ( second ( mko ) y F ) )
    ( show ( enum @ En { Has ( mkb ) } F ) ) ( show ( enum @ En { Has ( mkb ) } T ) )
    : Bx mine ( mkb )
    : String s ( joined mine T F )
    ( show s )
    ^ 0
}
