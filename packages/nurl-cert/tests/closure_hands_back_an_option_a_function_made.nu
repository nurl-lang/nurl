// A closure hands back an option a function made of a String it was handed: nurlc's value clone of the result (`nurl_strdup` of an option), a copy by its tag (AGORA-1187).
$ `stdlib/core/string.nu`

@ first_len String s → ?i {
    ? == ( string_len s ) 0 @ ?i { F 0 } @ ?i { T ( string_len s ) }
}

@ main → i {
    : ( @ ?i String ) f \ String s → ?i { ^ ( first_len s ) }
    : String w ( string_from `four` )
    ?? ( f w ) {
        T n → { ^ - n 4 }
        F _ → { ^ 1 }
    }
}
