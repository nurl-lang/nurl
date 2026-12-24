// owner_read_after_a_joins_binding_that_may_hold_it_went_into_a_literal: 'b'
// is released with the value 'e' brought into it, which is that of 'm' where
// 'c' holds.
// map: §2.2 | A3 | rejected | - | a literal, a push or a closure that takes a join's binding over takes the owner an arm selected with it (AGORA-1580)
$ `stdlib/core/string.nu`

: Box { String a i n }

@ text → String { ^ ( string_from `a text of its own, long enough` ) }

@ f b c → v {
    : ~ String m ( text )
    {
        : String e ? c m ( text )
        : Box b @ Box { e 1 }
        ( nurl_println ( string_data . b a ) )
    }
    ( nurl_println ( string_data m ) )
}

@ main → i { ( f T ) ( f F ) ^ 0 }
