// option_literal_of_a_name_given_a_field_on_some_runs: a binding that owns its value
// is given a struct's field on one path. The option would release what it holds, and
// the struct releases it too.
// map: §7.6 | A3 | rejected | - | a value with no copy is taken by an option only where it is its binding's own on every run
$ `stdlib/core/string.nu`

: Conn { i n String t }

% Drop Conn { @ drop Conn c → v { ( nurl_println_int . c n ) } }

: Err { i n }

@ mk i n → !Conn Err { ^ @ !Conn Err { T @ Conn { n ( string_from `a connection's own text` ) } } }

@ len ! Conn Err r → i { ^ ?? r { T c → ( string_len . c t ) F e → . e n } }

: W { ! Conn Err r }

@ g b p → v {
    : W w @ W { ( mk 1 ) }
    : ~ ! Conn Err y ( mk 2 )
    ? p { = y ? p . w r ( mk 3 ) } {}
    : ?!Conn Err d @ ?!Conn Err { T y }
    ?? d { T r → ( nurl_println_int ( len r ) ) F → {} }
}

@ main → i {
    ( g T )
    ^ 0
}
