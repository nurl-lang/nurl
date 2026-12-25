// `m` holds what a call lent out of `a`, so a field is given a copy of it, and
// the copy's view still looks into `a`'s text (AGORA-1842).
$ `stdlib/core/string.nu`

: V { String t s v }

: B { V f i k }

@ mk i n → V { : String t ( string_from ( nurl_str_int n ) ) : s v ( string_data t ) ^ @ V { t v } }

@ same V x → V { ^ x }

@ main → i {
    : ~ V a ( mk 1 )
    : ~ B y @ B { ( mk 2 ) 1 }
    : ~ V m ( mk 3 )
    = m ( same a )
    = . y f m
    = a ( mk 4 )
    ( nurl_println . . y f v )
    ^ 0
}
