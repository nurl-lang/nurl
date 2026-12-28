// A raw string a closure hands back is a copy, whatever its body lent of it: the
// caller may change what it was handed (AGORA-1931).
// map: §2.4 | A2 | runs-clean | - | an effect through a view the argument holds is one on what it views

$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ mk i k → String { ^ ( string_from ( nurl_str_cat `a string made for number ` ( nurl_str_int k ) ) ) }

@ go ( @ s ( Vec String ) ) f → v {
    : ( Vec String ) v ( vec_new [String] )
    ( vec_push [String] v ( mk 1 ) )
    : s q ( f v )
    ( vec_push [String] v ( mk 5 ) )
    ( vec_set [String] v 0 ( mk 6 ) )
    ( nurl_print q )
}

@ main → i { ( go \ ( Vec String ) x → s { ^ ( string_data ( vec_at [String] x 0 ) ) } ) ^ 0 }
