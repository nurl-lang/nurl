$ `stdlib/core/string.nu`

: N { String s i n }

% Drop N { @ drop N x → v { ( nurl_println_int . x n ) } }

@ mk i n → N { ^ @ N { ( string_from `a text of its own, long enough` ) n } }

@ look N x → i { ^ ( string_len . x s ) }

@ f b c inout N z → i { : N e ? c z ( mk 2 ) ^ ( look e ) }

@ main → i {
    : ~ N z ( mk 1 )
    : i a ( f T z )
    ^ ? > + a ( look z ) 0 0 1
}
