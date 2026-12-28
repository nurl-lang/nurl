// (AGORA-1946) The destructors nurlc writes for the types of a program: a struct
// released field by field (`Pair`), one with a field whose destructor may panic, in
// stages that the journal holds the rest of (`Held`), an element of a Vec
// (`drop_ptr__Pair`), an option, a result and a slice. selftest.sh takes a release out, writes
// one twice, exchanges two fields, and takes the rest of a value out of the journal.
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/panic.nu`

: Pair { String a i n ( Vec String ) b }

: Bomb { i n }

% Drop Bomb { @ drop Bomb b → v { ? == . b n 7 { ( nurl_panic `a destructor that panics` ) } {} } }

: Held { Bomb b String t ( Vec i ) v }

: Staged { Bomb b [String s }

@ pair i n → Pair {
    : ( Vec String ) b ( vec_new [String] )
    ( vec_push [String] b ( string_from `an element` ) )
    ^ @ Pair { ( string_from `a text` ) n b }
}

@ held i n → Held { ^ @ Held { @ Bomb { n } ( string_from `a text` ) ( vec_new [i] ) } }

@ maybe b y → ?Pair { ? y { ^ @ ?Pair { T ( pair 1 ) } } {} ^ @ ?Pair { F } }

@ tried b y → !String Pair { ? y { ^ @ !String Pair { T ( string_from `a text` ) } } {} ^ @ !String Pair { F ( pair 2 ) } }

: Slices { [i a [String b }

@ words → [String { ^ [String | ( string_from `one` ) ( string_from `two` )] }

@ some b y → ?[String { ? y { ^ @ ?[String { T ( words ) } } {} ^ @ ?[String { F } }

// (named as a library type's destructor is, and lent its value)
@ Pair_drop Pair p → v { ( nurl_println ( string_data . p a ) ) }

@ shown → v {
    : Pair p ( pair 3 )
    ( Pair_drop p )
}

@ main → i {
    ( shown )
    : Slices sl @ Slices { [i | 1 2 3] ( words ) }
    : ?[String ws ( some T )
    : ( Vec ? String ) os ( vec_new [? String] )
    ( vec_push [? String] os @ ?String { T ( string_from `held` ) } )
    : ( Vec Pair ) ps ( vec_new [Pair] )
    ( vec_push [Pair] ps ( pair 1 ) )
    : ~ ( Vec Slices ) ss ( vec_new [Slices] )
    ( vec_push [Slices] ss @ Slices { [i | 4] ( words ) } )
    : [Bomb bs [Bomb | @ Bomb { 4 } @ Bomb { 5 }]
    : Held h ( held 3 )
    : Staged st @ Staged { @ Bomb { 1 } ( words ) }
    : ?Pair m ( maybe T )
    : !String Pair r ( tried F )
    ?? ( recover \ → v { : Held x ( held 7 ) ( nurl_println ( string_data . x t ) ) } ) { T _ → {} F _ → {} }
    ^ + ( vec_len [Pair] ps ) - ( vec_len [i] . h v ) 1
}
