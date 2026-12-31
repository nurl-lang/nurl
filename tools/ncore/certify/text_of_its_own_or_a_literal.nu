// Text handed back that is the function's own on some paths and a literal on
// the others (AGORA-2170): joined there, or a copy of an element's. The caller
// asks at run time whether it has something to release.
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

: P { String name String value }

@ joined b f → s {
    ? f { ^ ( nurl_str_cat `a` `b` ) } {}
    ^ ``
}

@ value_of ( Vec P ) v s k → s {
    : ~ i j 0
    ~ < j ( vec_len [P] v ) {
        : P p ( vec_at [P] v j )
        = j + j 1
        ? != ( nurl_str_eq ( string_data . p name ) k ) 0 { ^ ( string_data . p value ) } {}
    }
    ^ `none`
}

@ main → i {
    : ( Vec P ) v ( vec_new [P] )
    ( vec_push [P] v @ P { ( string_from `a` ) ( string_from `b` ) } )
    : s x ( value_of v `a` )
    : s y ( value_of v `c` )
    ^ - + + + ( nurl_str_len ( joined T ) ) ( nurl_str_len ( joined F ) ) ( nurl_str_len x ) ( nurl_str_len y ) 7
}
