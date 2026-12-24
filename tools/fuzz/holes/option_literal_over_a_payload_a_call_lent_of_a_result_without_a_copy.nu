// option_literal_over_a_payload_a_call_lent_of_a_result_without_a_copy: `r` is the value of
// the option `o` holds, lent back by the call the match is over.
// map: §7.6 | A3 | rejected | - | an option literal over a match's payload of what a call only lent
$ `stdlib/core/string.nu`

: Conn { i n String t }

% Drop Conn { @ drop Conn c → v { ( nurl_println_int . c n ) } }

: Err { i n }

% Drop Err { @ drop Err e → v { ( nurl_println_int . e n ) } }

@ mk i n → !Conn Err { ^ @ !Conn Err { T @ Conn { n ( string_from `a connection's own text` ) } } }

@ len ! Conn Err r → i { ^ ?? r { T c → ( string_len . c t ) F e → . e n } }

@ show ? ! Conn Err o → i { ^ ?? o { T r → ( len r ) F → 0 } }

@ same ? ! Conn Err o → ?!Conn Err { ^ o }

@ main → i {
    : ?!Conn Err o @ ?!Conn Err { T ( mk 1 ) }
    ?? ( same o ) {
        T r → {
            : ?!Conn Err p @ ?!Conn Err { T r }
            ^ ? == ( show p ) 0 1 0
        }
        F → { ^ 1 }
    }
}
