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

: Bombs { ( Vec Bomb ) v String s }

: Staged { Bomb b [String s }

@ pair i n → Pair {
    : ( Vec String ) b ( vec_new [String] )
    ( vec_push [String] b ( string_from `an element` ) )
    ^ @ Pair { ( string_from `a text` ) n b }
}

@ held i n → Held { ^ @ Held { @ Bomb { n } ( string_from `a text` ) ( vec_new [i] ) } }

@ bombs i n → Bombs {
    : ( Vec Bomb ) v ( vec_new [Bomb] )
    ( vec_push [Bomb] v @ Bomb { n } )
    ^ @ Bombs { v ( string_from `a text` ) }
}

@ maybe b y → ?Pair { ? y { ^ @ ?Pair { T ( pair 1 ) } } {} ^ @ ?Pair { F } }

@ tried b y → !String Pair { ? y { ^ @ !String Pair { T ( string_from `a text` ) } } {} ^ @ !String Pair { F ( pair 2 ) } }

: Slices { [i a [String b }

@ words → [String { ^ [String | ( string_from `one` ) ( string_from `two` )] }

@ some b y → ?[String { ? y { ^ @ ?[String { T ( words ) } } {} ^ @ ?[String { F } }

// (its name starts as the register of an element does in `__slice_drop__Vec__event`)
: event { String what }

// (large enough to be passed by its address, `byval`)
: Eight { i a i b i c i d i e i f i g i h }

: Large { Bomb b String s Eight c Eight d Eight e Eight f Eight g Eight h Eight i Eight j }

: Wide { String s Eight c Eight d Eight e Eight f Eight g Eight h Eight i Eight j }

@ large i n → Large {
    : Eight e @ Eight { 0 0 0 0 0 0 0 0 }
    ^ @ Large { @ Bomb { n } ( string_from `a text` ) e e e e e e e e }
}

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
    : ( Vec event ) ev ( vec_new [event] )
    ( vec_push [event] ev @ event { ( string_from `an event` ) } )
    : [( Vec event ) es [( Vec event ) | ev]
    : Large lg ( large 5 )
    : Wide wd @ Wide { ( string_from `a text` ) . lg c . lg c . lg c . lg c . lg c . lg c . lg c . lg c }
    : Held h ( held 3 )
    : Staged st @ Staged { @ Bomb { 1 } ( words ) }
    : ?Pair m ( maybe T )
    : !String Pair r ( tried F )
    ?? ( recover \ → v { : Bombs y ( bombs 6 ) : Held x ( held 7 ) ( nurl_println ( string_data . x t ) ) } ) { T _ → {} F _ → {} }
    ^ + ( vec_len [Pair] ps ) - ( vec_len [i] . h v ) 1
}
