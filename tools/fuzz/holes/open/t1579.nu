// AGORA-1579: 'c' took 'm''s value over, '= c' releases it, and 'm' is read after.
$ `stdlib/core/string.nu`

: N { String a i k }

% Drop N { @ drop sink N x → v {} }

@ mk → N { ^ @ N { ( string_from `a text of its own, long enough` ) 1 } }

@ show N x → v { ( nurl_println ( string_data . x a ) ) }

@ main → i {
    : N m ( mk )
    : ~ N c m
    = c ( mk )
    ( show c )
    ( show m )
    ^ 0
}
