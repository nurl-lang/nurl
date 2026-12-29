// (AGORA-1962) A slot with no drop flag that holds a view: `field`, a field read in
// place out of a parameter; `element`, an element lent out of a field of one; `chosen`,
// the same out of a local that is released at the end. selftest.sh reads `chosen`'s past
// that release, and hands `field`'s to a function that takes it. `of_two` and `of_chosen`
// hand back a view of either of two parameters, which selftest.sh has their summary say
// of one alone; `renamed` and `twice` name a parameter, or its field, again, and selftest.sh
// frees that name's bytes; `more` joins the two arms of a match, one of which it leaves empty.
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: Row { String name ( Vec String ) words i at }

@ len String s → i { ^ ( string_len s ) }

@ eat sink String s → i { ^ ( string_len s ) }

@ field Row r → i {
    : String n . r name
    ^ + ( len n ) ( string_len n )
}

@ element Row r → i {
    : String w ( vec_at [String] . r words . r at )
    ^ + ( len w ) ( string_len w )
}

@ chosen i k → i {
    : ( Vec String ) ws ( vec_new [String] )
    ( vec_push [String] ws ( string_from `a word` ) )
    : Row r @ Row { ( string_from `a name` ) ws 0 }
    : String w ( vec_at [String] . r words . r at )
    : String n . r name
    : i a + ( len w ) ( len n )
    ^ + a k
}

@ pick String a String b i k → String {
    ? > k 0 { ^ a } {}
    ^ b
}

@ of_two Row a Row b i k → String { ^ ( pick . a name . b name k ) }

@ of_chosen Row a Row b i k → String {
    : Row r ? > k 0 a b
    ^ . r name
}

@ renamed Row r → i {
    : Row q r
    ^ ( len . q name )
}

@ twice Row r → i {
    : String n . r name
    : String m n
    ^ ( len m )
}

@ more ? i o → ?i { ^ ?? o { T x → @ ?i { T + x 1 } F → @ ?i { F } } }

@ main → i {
    : ( Vec String ) ws ( vec_new [String] )
    ( vec_push [String] ws ( string_from `one` ) )
    : Row r @ Row { ( string_from `two` ) ws 0 }
    : i two + ( string_len ( of_two r r 1 ) ) ( string_len ( of_chosen r r 0 ) )
    : i one ?? ( more @ ?i { T 0 } ) { T x → x F → 0 }
    ( nurl_println ( string_data . r name ) )
    : i again + ( renamed r ) ( twice r )
    ^ - + + + + + ( field r ) ( element r ) ( chosen 1 ) two one again 38
}
