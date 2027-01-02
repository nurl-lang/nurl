// Test: map_iter over a map whose keys and values own memory hands out copies:
// the pairs and the map are released each on its own, whether the pairs are
// read and dropped, collected, or kept longer than the map.

$ `stdlib/std/hashmap.nu`
$ `stdlib/std/iter.nu`

: ~ i g_live 0
: Tok { String tag i n }

@ Tok_drop sink Tok t → v { = g_live - g_live 1 }

@ Tok_clone Tok t → Tok { = g_live + g_live 1 ^ @ Tok { ( string_clone . t tag ) . t n } }

@ tok i n → Tok { = g_live + g_live 1 ^ @ Tok { ( text n ) n } }

@ text i n → String { : ~ String s ( string_from `a text that is long enough for the heap ` ) ( string_push_int s n ) ^ s }

@ filled → ( HashMap String Tok ) {
    : ( @ i String ) hs \ String s → i { ^ ( hash_string ( string_data s ) ) }
    : ( @ b String String ) es \ String a String c → b { ^ ( eq_string ( string_data a ) ( string_data c ) ) }
    : ( HashMap String Tok ) m ( map_new [String Tok] )
    ( map_set [String Tok] m ( text 1 ) ( tok 10 ) hs es )
    ( map_set [String Tok] m ( text 2 ) ( tok 20 ) hs es )
    ( map_set [String Tok] m ( text 3 ) ( tok 30 ) hs es )
    ^ m
}

@ sum ( Vec ( Pair String Tok ) ) v → i {
    : ~ i t 0
    ~ p v { = t + t + . . p second n ( string_len . p first ) }
    ^ t
}

@ kept → ( Vec ( Pair String Tok ) ) {
    : ( HashMap String Tok ) m ( filled )
    ^ ( iter_collect [( Pair String Tok )] ( map_iter [String Tok] m ) )
}

@ walk → v {
    : ( HashMap String Tok ) m ( filled )
    ( nurl_println_int ( iter_count [( Pair String Tok )] ( map_iter [String Tok] m ) ) )
    ( nurl_println_int ( sum ( iter_collect [( Pair String Tok )] ( map_iter [String Tok] m ) ) ) )
    ( nurl_println_int ( sum ( kept ) ) )
    // the map has all of its own still
    ( nurl_println_int ( map_len [String Tok] m ) )
    : ( Vec String ) ks ( map_keys [String Tok] m )
    ~ k ks { ? != ( string_len k ) 41 { ( nurl_println `a key is gone` ) } {} }
}

@ main → i {
    ( walk )
    // each Tok made was released once
    ( nurl_println_int g_live )
    ^ 0
}
