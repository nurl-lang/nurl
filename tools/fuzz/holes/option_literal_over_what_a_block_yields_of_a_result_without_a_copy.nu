// option_literal_over_what_a_block_yields_of_a_result_without_a_copy: the block's own binding
// still drops the result the option literal took out of the block.
// map: §7.6 | A3 | rejected | - | an option literal takes a result with no copy from what makes it or holds its own
$ `stdlib/core/string.nu`

: Conn { i n String t }

% Drop Conn { @ drop Conn c → v { ( nurl_println_int . c n ) } }

: Err { i n }

% Drop Err { @ drop Err e → v { ( nurl_println_int . e n ) } }

@ mk i n → !Conn Err { ^ @ !Conn Err { T @ Conn { n ( string_from `a connection's own text` ) } } }

@ len ! Conn Err r → i { ^ ?? r { T c → ( string_len . c t ) F e → . e n } }

@ show ? ! Conn Err o → i { ^ ?? o { T r → ( len r ) F → 0 } }

@ main → i {
    : ?!Conn Err o @ ?!Conn Err { T { : !Conn Err a ( mk 1 ) a } }
    ^ ? == ( show o ) 0 1 0
}
