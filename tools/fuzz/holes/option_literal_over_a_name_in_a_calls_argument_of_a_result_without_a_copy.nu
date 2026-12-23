// option_literal_over_a_name_in_a_calls_argument_of_a_result_without_a_copy: the literal's
// temporary was dropped after the call, and `a` with it at the end of the scope.
// map: §7.6 | A3 | rejected | - | an option literal in an argument over a name of a result with no copy
$ `stdlib/core/string.nu`

: Conn { i n String t }

% Drop Conn { @ drop Conn c → v { ( nurl_println_int . c n ) } }

: Err { i n }

% Drop Err { @ drop Err e → v { ( nurl_println_int . e n ) } }

@ mk i n → !Conn Err { ^ @ !Conn Err { T @ Conn { n ( string_from `a connection's own text` ) } } }

@ len ! Conn Err r → i { ^ ?? r { T c → ( string_len . c t ) F e → . e n } }

@ show ? ! Conn Err o → i { ^ ?? o { T r → ( len r ) F → 0 } }

@ main → i {
    : !Conn Err a ( mk 1 )
    ^ ? == ( show @ ?!Conn Err { T a } ) 0 1 0
}
