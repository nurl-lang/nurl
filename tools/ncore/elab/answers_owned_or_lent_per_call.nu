// AGORA-1625: a function that hands back its own value on some calls and lends
// a parameter on others, with a slice of numbers or a String, and one that
// hands such an answer on. The owned answer goes into a cell of the caller's
// (formal/A2/DynCell.lean).
$ `stdlib/core/string.nu`

@ pick b c [i a → [i { ? c { ^ a } {} ^ [i | 7 8] }

@ named b c [i a → [i { ? c { ^ a } {} : [i f [i | 7 8] ^ f }

@ up b c [i a → [i { ^ ( pick c a ) }

@ longer [i a [i b → [i {
    ? > . a length . b length { ^ a } {}
    ? > . b length 3 { ^ b } {}
    ^ [i | 0]
}

@ sum [i a → i { : ~ i t 0 ~ x a { = t + t x } ^ t }

@ name b c String a → String { ? c { ^ a } {} ^ ( string_from `none` ) }

@ name2 b c String a → String {
    ? == ( string_len a ) 1 { ^ ( string_from `y` ) } {}
    ^ ( name c a )
}

@ main → i {
    : [i x [i | 1 2]
    : ~ i t 0
    : ~ i k 0
    ~ < k 4 { : [i y ( pick == % k 2 0 x ) = t + t ( sum y ) = k + k 1 }
    : [i u ( up F x )
    : [i v ( named T x )
    : [i w ( longer x u )
    : String s ( string_from `abc` )
    : String n ( name2 T s )
    : String m ( name2 F s )
    // 36 + 7 + 2 + 0 + 3 + 4
    ^ - + + + + + t . u 0 . v 1 . w 0 ( string_len n ) ( string_len m ) 52
}
