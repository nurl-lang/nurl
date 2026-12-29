// (AGORA-1990) A handle an enum keeps as a word (`ptrtoint` of its one pointer): `words`
// moves a parameter into one beside a boxed struct, `local` its own binding on one of two
// ways, `fresh` and `two` results of calls, and `temp` lends such an enum to a call and
// drops it; `boxed` keeps a struct of two in a box. selftest.sh leaves a flag up, releases
// the value beside the enum, puts one value into two words, and the struct's first pointer
// in the place of its box.
$ `stdlib/core/string.nu`

: W { i a i b }

: Duo { String a String b }

: | Q { Nil Both Duo }

: | P { Nop Pair String W }

: | Txt { None Text String Two String String }

@ words String p → P { ^ @ P { Pair p @ W { 3 4 } } }

@ local i k → Txt {
    : String s ( string_from `local` )
    ? > k 100 { ^ @ Txt { None } } {}
    ^ @ Txt { Text s }
}

@ fresh i k → Txt { ^ @ Txt { Text ( string_from `fresh` ) } }

@ two i k → Txt { ^ @ Txt { Two ( string_from `a` ) ( string_from `bc` ) } }

@ boxed i k → Q {
    : Duo d @ Duo { ( string_from `one` ) ( string_from `other` ) }
    ^ @ Q { Both d }
}

@ size Txt t → i {
    ^ ?? t {
        Text s → ( string_len s )
        Two a b → + ( string_len a ) ( string_len b )
        None → 0
    }
}

@ temp i k → i { ^ ( size @ Txt { Text ( string_from `temp` ) } ) }

@ main → i {
    : i n ?? ( words ( string_from `given` ) ) { Pair s w → + ( string_len s ) . w b Nop → 0 }
    : i m ?? ( boxed 1 ) { Both d → ( string_len . d b ) Nil → 0 }
    ^ - + + + + + m n ( size ( local 1 ) ) ( size ( fresh 1 ) ) ( size ( two 1 ) ) ( temp 1 ) 31
}
