$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: D { String q i n }

% Drop D { @ drop sink D d → v { ( nurl_println_int . d n ) } }

@ eat sink D a → i { ^ . a n }

@ mk i n → D { ^ @ D { ( string_from `a string that is long` ) n } }

@ main → i {
    : ( Vec D ) v ( vec_new [D] )
    ( vec_push [D] v ( mk 1 ) )
    : D z ( vec_at [D] v 0 )
    : ~ D w ( mk 2 )
    ? == . z n 1 { = w z } {}
    ( nurl_println_int ( eat w ) )
    ( nurl_println_int . ( vec_at [D] v 0 ) n )
    ^ 0
}
