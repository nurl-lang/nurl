// option_literal_over_a_binding_of_a_join_that_lends_a_result_without_a_copy: `r` borrows from
// the box on the runs `p` holds, and the option released the box's value.
// map: §7.6 | A3 | rejected | - | an option literal over a binding that owns its result on some runs only
$ `stdlib/core/string.nu`

: Conn { i n String t }

% Drop Conn { @ drop Conn c → v { ( nurl_println_int . c n ) } }

: Err { i n }

% Drop Err { @ drop Err e → v { ( nurl_println_int . e n ) } }

@ mk i n → !Conn Err { ^ @ !Conn Err { T @ Conn { n ( string_from `a connection's own text` ) } } }

@ len ! Conn Err r → i { ^ ?? r { T c → ( string_len . c t ) F e → . e n } }

@ show ? ! Conn Err o → i { ^ ?? o { T r → ( len r ) F → 0 } }

: Box { ! Conn Err held i n }

@ pick b p → i {
    : Box x @ Box { ( mk 1 ) 1 }
    : !Conn Err r ? p . x held ( mk 2 )
    : ?!Conn Err o @ ?!Conn Err { T r }
    ^ ( show o )
}

@ main → i { ^ ? == + ( pick T ) ( pick F ) 0 1 0 }
