// A pattern whose groups nest 1,000 deep compiles and matches; a deeper one is
// refused, and does not end the program (stdlib/ext/regex.nu, AGORA-2162).
// Groups behind each other are no nesting.
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/ext/regex.nu`

@ times s part i n → String {
    : String o ( string_new )
    : ~ i k 0
    ~ < k n { ( string_push_str o part ) = k + k 1 }
    ^ o
}

@ nested i n → String {
    : String o ( times `(` n )
    ( string_push_str o `a` )
    ( string_append o ( times `)` n ) )
    ^ o
}

@ show s what String pattern s text → v {
    ( nurl_print what )
    ?? ( regex_compile ( string_data pattern ) ) {
        T r → { ( nurl_print ? ( regex_test r text ) `: matches, ` `: no match, ` ) ( nurl_print_int ( regex_ngroups r ) ) ( nurl_println ` groups` ) }
        F _ → ( nurl_println `: refused` )
    }
}

@ main → i {
    ( show `1,000 deep` ( nested 1000 ) `xax` )
    ( show `1,001 deep` ( nested 1001 ) `xax` )
    ( show `300,000 deep` ( nested 300000 ) `xax` )
    ( show `300,000 open` ( times `(` 300000 ) `xax` )
    ( show `3,000 behind each other` ( times `(a)` 3000 ) `xax` )
    ( show `3,000 alternatives` ( times `(b)|a|` 3000 ) `xax` )
    ^ 0
}
