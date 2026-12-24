// A match's payload taken out by the last statement naming it: handed back,
// read and then put into the result, and a result's error handed up in a
// result of another type (AGORA-1644).
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: Pair { String name i n }

@ make i n → !String String {
    ? < n 0 { ^ @ !String String { F ( string_from `negative` ) } } {}
    ^ @ !String String { T ( string_from `made` ) }
}

@ made_or_empty i n → String {
    : !String String r ( make n )
    ?? r {
        T s → { ^ s }
        F _ → { ^ ( string_new ) }
    }
}

@ measured i n → !Pair String {
    : !String String r ( make n )
    ?? r {
        T s → {
            : i k ( string_len s )
            ^ @ !Pair String { T @ Pair { s k } }
        }
        F e → { ^ @ !Pair String { F e } }
    }
}

@ main → i {
    : String a ( made_or_empty 1 )
    : i k ?? ( measured 1 ) { T p → . p n F _ → 0 }
    ^ - + ( string_len a ) k 8
}
