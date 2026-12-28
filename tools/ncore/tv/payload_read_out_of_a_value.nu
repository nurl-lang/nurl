// (AGORA-1937, AGORA-1943) A payload read out of a value is a view of it: `named`
// and `on_the_spot` hand a copy of a lent option's on, `reads` reads an enum's. It is
// the function's own where the value was, and gave it up: `made`, a call's result.
// `% Drop W`'s body reads a field of the value it releases; the closure's parameter
// is stored back into its own slot. `two`'s result has two owning parts. selftest.sh takes the copies out, takes a payload twice,
// and so on: each is a value released twice.
$ `stdlib/core/string.nu`

: W { i n String t }

% Drop W { @ drop W w → v { ( nurl_print ( nurl_str_int . w n ) ) } }

: | E { Text String Count i }

@ eat sink String x → i { ^ ( string_len x ) }

@ mk i n → ?String {
    ? > n 0 { ^ @ ?String { T ( string_from `a text` ) } } {}
    ^ @ ?String { F }
}

// (nurlc has no part of it alone to release: selftest.sh writes that)
: Two { String a String b }

@ two i n → Two { ^ @ Two { ( string_from `one` ) ( string_from `two` ) } }

@ named ? String o → i {
    ?? o {
        T s → {
            : String z ( mem_dup s )
            ^ ( eat z )
        }
        F → { ^ 0 }
    }
}

@ on_the_spot ? String o → i {
    ?? o {
        T s → { ^ ( eat ( mem_dup s ) ) }
        F → { ^ 0 }
    }
}

@ reads E e → i {
    ?? e {
        Text s → { ^ ( string_len s ) }
        Count k → { ^ k }
    }
}

@ made i n → i {
    ?? ( mk n ) {
        T s → { ^ ( eat s ) }
        F → { ^ 0 }
    }
}

@ run ( @ i E ) f → i { ^ ( f @ E { Count 4 } ) }

@ main → i {
    : ?String a ( mk 1 )
    : W w @ W { 1 ( string_from `w` ) }
    : ~ i n + ( named a ) ( on_the_spot a )
    = n + n ( reads @ E { Text ( string_from `text` ) } )
    = n + n + ( made 1 ) ( run \ E e → i { ^ ( reads e ) } )
    : Two p ( two 1 )
    ^ - + n ( string_len . p a ) 29
}
