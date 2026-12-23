// option_assigned_a_join_of_names_keeps_its_owners: `= a ? c q o` and `= a { ( same o ) }` over options
// a borrows what the join, or the block's call, picked: its owner releases it. a's drop flag stayed up, and both did.
// map: §7.6 | A2 | runs-clean | - | AGORA-1521: heap-use-after-free, for an option and a result only
$ `stdlib/core/string.nu`

@ mk i n → ?String { ? > n 90 { ^ @ ?String { F } } {} ^ @ ?String { T ( string_from `a text long enough for the heap` ) } }

@ same ? String x → ?String { ^ x }

@ pick ? String x ? String y b c → ?String { ? c { ^ x } {} ^ y }

@ us ? String x → i { ?? x { T s → { ^ ( string_len s ) } F → { ^ 0 } } }

@ join b c → i {
    : ?String o ( mk 1 )
    : ?String q ( mk 2 )
    : ~ ? String a ( mk 3 )
    = a ? c q o
    ^ + ( us a ) + ( us o ) ( us q )
}

@ block → i {
    : ?String o ( mk 1 )
    : ~ ? String a ( mk 3 )
    = a { ( same o ) }
    ^ + ( us a ) ( us o )
}

// A block's own option, or one of the function's, whichever the call picks:
// the first is copied on its way out.
@ inner b c → i {
    : ?String o ( mk 1 )
    : ?String a { : ?String z ( mk 4 ) ( pick z o c ) }
    ^ + ( us a ) ( us o )
}

@ main → i {
    ( nurl_println_int + ( join T ) ( join F ) )
    ( nurl_println_int + ( block ) + ( inner T ) ( inner F ) )
    ^ 0
}
