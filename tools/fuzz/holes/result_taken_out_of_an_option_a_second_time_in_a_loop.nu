// result_taken_out_of_an_option_a_second_time_in_a_loop: the arm hands the option's
// payload, a result, to an outer binding: the option no longer holds it when the loop
// comes back.
// map: §2.8 | A3 | rejected | - | a result owns what its payloads own: taken out of an option, it is gone from there
$ `stdlib/core/string.nu`

: Conn { i n String t }

% Drop Conn { @ drop Conn c → v { ( nurl_println_int . c n ) } }

: Err { i n }

@ mk i n → !Conn Err { ^ @ !Conn Err { T @ Conn { n ( string_from `a connection's own text` ) } } }

@ len ! Conn Err r → i { ^ ?? r { T c → ( string_len . c t ) F e → . e n } }

@ main → i {
    : ?!Conn Err o @ ?!Conn Err { T ( mk 1 ) }
    : ~ ! Conn Err y ( mk 2 )
    : ~ i k 0
    ~ < k 2 {
        = y ?? o { T h → h F → ( mk 3 ) }
        = k + k 1
    }
    ( nurl_println_int ( len y ) )
    ^ 0
}
