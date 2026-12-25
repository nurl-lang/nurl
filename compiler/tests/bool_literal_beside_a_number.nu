// A bare `T` or `F` beside a number is 1 or 0 of the number's type, on either
// side of the operator.
$ `stdlib/core/io.nu`

@ show b x → v { ( nurl_print ? x `T` `F` ) }

@ all i n u32 m → v {
    ( show < F n )
    ( show > n F )
    ( show == T n )
    ( show != n T )
    ( show >= T m )
    ( show <= m T )
    ( nurl_print ` ` )
    ( nurl_print ( nurl_str_int + T n ) )
    ( nurl_print `\n` )
}

@ main → i {
    ( all 0 # u32 0 )
    ( all 1 # u32 1 )
    ( all 7 # u32 4000000000 )
    ^ 0
}
