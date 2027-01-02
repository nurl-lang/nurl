// AGORA-2167: text appended to what a match lends, under a view of it that is
// read after: the append may have moved the bytes.
$ `stdlib/core/string.nu`

@ main → i {
    : ~ i n 0
    : ?String o @ ?String { T ( string_from `a` ) }
    ?? o {
        T r → {
            : s d ( string_data r )
            ( string_push_str r `bc` )
            = n ( nurl_str_len d )
        }
        F _ → {}
    }
    ^ n
}
