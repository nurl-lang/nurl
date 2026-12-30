// diag_soa_drop.nu — a Soa puts records together again from the bits of their
// fields, so one with a `% Drop` is refused: each of them would run it. (The
// `% Drop` stands below its use here.)
$ `stdlib/std/soa.nu`

: Token { i fd }

@ main → i {
    : ( Soa Token ) t ( soa_new [Token] )
    ( soa_push [Token] t @ Token { 3 } )
    : Token a ( soa_at [Token] t 0 )
    : Token b2 ( soa_at [Token] t 0 )
    ^ + . a fd . b2 fd
}

% Drop Token { @ drop Token t → v { ( nurl_println_int . t fd ) } }
