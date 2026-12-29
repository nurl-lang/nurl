// closure_that_hands_back_an_option_of_a_lent_value_runs_clean: AGORA-2015 — a closure hands back an option or a result around a name that a call lent its value
// Closed: a closure's caller owns every result, so the payload is copied where it is lent, once. It was, and then the whole option again; the first copy was released by no one.
// main 2f80eaa1: accepted; LeakSanitizer: detected memory leaks.
// map: §2.6 | A2 | runs-clean | - | AGORA-2015: a closure hands back an option of a lent value
$ `stdlib/core/string.nu`

@ same String s → String { ^ s }

@ main → i {
    : ( @ ?String ) go \ → ?String {
        : String g ( string_from `a text that is long enough for a heap buffer` )
        : String y ( same g )
        ^ @ ?String { T y }
    }
    ?? ( go ) {
        T s → ( nurl_println ( string_data s ) )
        F → {}
    }
    : ( @ !String String ) res \ → !String String {
        : String g ( string_from `another text that is long enough for a heap buffer` )
        : String y ( same g )
        ^ @ !String String { F y }
    }
    ?? ( res ) {
        T s → {}
        F e → ( nurl_println ( string_data e ) )
    }
    ^ 0
}
