// inout_given_what_a_call_made_of_it: an `inout` parameter given the payload of what a call hands back of that very parameter, `?? ( step c k ) { T n → { = c n } … }`, was released before the payload, which is the same value, was read.
// The same value stays as it is; another one replaces it.
// map: §7.6 | A2 | runs-clean | - | AGORA-1471: `= c n`, `c` an `inout` parameter and `n` a payload that may be `c`'s own value
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

: Conn { i n String peer }

@ txt → String { ^ ( string_from `a text long enough for a block of its own` ) }

@ step Conn c i k → !Conn i {
    ? > k 1 { ^ @ !Conn i { F k } } {}
    ? > k 0 { ^ @ !Conn i { T @ Conn { k ( txt ) } } } {}
    ^ @ !Conn i { T c }
}

@ advance inout Conn c i k → v { ?? ( step c k ) { T n → { = c n } F e → {} } }

@ advance_bound inout Conn c i k → v { : !Conn i r ( step c k ) ?? r { T n → { = c n } F e → {} } }

@ main → i {
    : ~ Conn c @ Conn { 9 ( string_from `peer` ) }
    : ~ i k 0
    ~ < k 3 {
        ( advance c k )
        ( nurl_println_int + . c n ( string_len . c peer ) )
        ( advance_bound c k )
        ( nurl_println_int + . c n ( string_len . c peer ) )
        = k + k 1
    }
    ^ 0
}
