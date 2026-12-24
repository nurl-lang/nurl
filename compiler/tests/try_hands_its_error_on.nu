// try_hands_its_error_on.nu — the failure of a `\` goes on in what the
// function returns, whatever that type is and whatever the error holds
// (AGORA-1439): a result over a closure with an `inout` parameter, which
// has no other spelling, a text the caller lent, a struct with a text, and
// an error the function has to give away.
$ `stdlib/core/string.nu`
$ `stdlib/core/slice.nu`

: Count { i n }

: Fault { s why i at }

@ digits s t → !i Fault {
    : ( Slice u ) c ( slice_of_str t )
    : i n ( slice_len [u] c )
    : ~ i v 0
    : ~ i k 0
    ~ < k n {
        : i d - ( slice_byte c k ) 48
        ? | < d 0 > d 9 { ^ @ !i Fault { F @ Fault { `not a digit` k } } } {}
        = v + * v 10 d
        = k + k 1
    }
    ^ @ !i Fault { T v }
}

@ named s t s other → !i s { ? == ( nurl_str_len t ) 0 { ^ @ !i s { F other } } {} ^ @ !i s { T ( nurl_str_len t ) } }

@ owned s t → !i String { ? == ( nurl_str_len t ) 0 { ^ @ !i String { F ( string_from `an empty text` ) } } {} ^ @ !i String { T ( nurl_str_len t ) } }

@ adder s t → !( @ i inout Count ) String {
    : i by \ ( owned t )
    ^ @ !( @ i inout Count ) String { T \ inout Count c → i { = . c n + . c n by ^ . c n } }
}

@ half s t → !i Fault { : i n \ ( digits t ) ^ @ !i Fault { T / n 2 } }

@ length s t s other → !i s { : i n \ ( named t other ) ^ @ !i s { T + n 1 } }

// The match a `\` stands for, written out.
@ length_matched s t s other → !i s { ?? ( named t other ) { T n → { ^ @ !i s { T + n 1 } } F e → { ^ @ !i s { F e } } } }

@ first s t → ?i { ^ ? == ( nurl_str_len t ) 0 @ ?i { F } @ ?i { T ( nurl_str_get t 0 ) } }

@ upper s t → ?i { : i c \ ( first t ) ^ @ ?i { T - c 32 } }

@ main → i {
    : ~ Count c @ Count { 10 }
    ?? ( adder `abc` ) { T f → { ( nurl_println_int ( f c ) ) } F e → ( nurl_println ( string_data e ) ) }
    ?? ( adder `` ) { T f → { ( nurl_println_int ( f c ) ) } F e → ( nurl_println ( string_data e ) ) }
    ?? ( half `84` ) { T n → ( nurl_println_int n ) F e → ( nurl_println . e why ) }
    ?? ( half `8x4` ) { T n → ( nurl_println_int n ) F e → { ( nurl_print . e why ) ( nurl_print ` at ` ) ( nurl_println_int . e at ) } }
    ?? ( length `` `the caller's text` ) { T n → ( nurl_println_int n ) F e → ( nurl_println e ) }
    ?? ( length_matched `` `the caller's text` ) { T n → ( nurl_println_int n ) F e → ( nurl_println e ) }
    ?? ( length `four` `` ) { T n → ( nurl_println_int n ) F e → ( nurl_println e ) }
    ?? ( upper `a` ) { T n → ( nurl_println_int n ) F → ( nurl_println `none` ) }
    ?? ( upper `` ) { T n → ( nurl_println_int n ) F → ( nurl_println `none` ) }
    ^ 0
}
