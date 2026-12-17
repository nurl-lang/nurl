// (AGORA-1315) `^ ( shout s )` where s is lent out of a local of this
// frame: nurlc records a copy of the answer (`__nurl_ret_copyif`) for the
// runs where it lends s. shout's answer is its own on every call (its
// summary lends no argument), so the copy is never made, and the
// certificate reads the line as the answer handed back.
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ shout String s → String {
    : String o ( string_from ( string_data s ) )
    ( string_push_str o `!` )
    ^ o
}

@ last_shout → String {
    : ( Vec String ) v ( vec_new [String] )
    ( vec_push [String] v ( string_from `hi` ) )
    : ?String o ( vec_pop [String] v )
    ?? o {
        T s → { ^ ( shout s ) }
        F → { ^ ( string_from `` ) }
    }
}

@ main → i {
    : String r ( last_shout )
    ^ - ( string_len r ) 3
}
