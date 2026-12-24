// option_literal_of_a_result_without_a_copy_owns_what_it_took_runs_clean: a call, a literal, a
// join and a block that make the result, a name that owns it, a name given a value of its own
// again, and a `sink`: each value is dropped once.
// map: §7.6 | A3 | runs-clean | - | an option literal of a result with no copy owns what it took
$ `stdlib/core/string.nu`

: Conn { i n String t }

// The values dropped, a decimal digit counting each: value 3's is the thousands'.
: ~ i g_conns 0
: ~ i g_errs 0

@ digit i n → i {
    : ~ i d 1
    : ~ i k 0
    ~ < k n { = d * d 10 = k + k 1 }
    ^ d
}

% Drop Conn { @ drop Conn c → v { = g_conns + g_conns ( digit . c n ) } }

: Err { i n }

% Drop Err { @ drop Err e → v { = g_errs + g_errs ( digit . e n ) } }

@ mk i n → !Conn Err { ^ @ !Conn Err { T @ Conn { n ( string_from `a connection's own text` ) } } }

@ len ! Conn Err r → i { ^ ?? r { T c → ( string_len . c t ) F e → . e n } }

@ show ? ! Conn Err o → i { ^ ?? o { T r → ( len r ) F → 0 } }

@ eat sink ? ! Conn Err o → i { ^ ( show o ) }

: W { ! Conn Err r }

@ want i got i exp s what → v {
    ? != got exp { ( nurl_eprint `probe check failed: ` ) ( nurl_eprintln what ) } {}
}

@ each b p → v {
    : ?!Conn Err a @ ?!Conn Err { T ( mk 1 ) }
    ( want ( show a ) 23 `a call` )
    : ?!Conn Err b @ ?!Conn Err { T ? p ( mk 2 ) @ !Conn Err { F @ Err { 3 } } }
    ( want ( show b ) ? p 23 3 `a join that makes it` )
    : ?!Conn Err c @ ?!Conn Err { T { : i n 4 ( mk n ) } }
    ( want ( show c ) 23 `a block that makes it` )
    : !Conn Err x ( mk 5 )
    : !Conn Err y ? p x ( mk 6 )
    : ?!Conn Err d @ ?!Conn Err { T y }
    ( want ( show d ) 23 `a name` )
    : !Conn Err z ( mk 7 )
    ( want ( eat @ ?!Conn Err { T z } ) 23 `a sink` )
    : W w @ W { ( mk 8 ) }
    : ~ ! Conn Err q ? p . w r ( mk 9 )
    = q ( mk 0 )
    : ?!Conn Err e @ ?!Conn Err { T q }
    ( want ( show e ) 23 `a name given a value of its own again` )
}

@ main → i {
    ( each T )
    ( want g_conns 110110111 `each connection dropped once, the join's own made` )
    ( want g_errs 0 `no error made` )
    = g_conns 0
    ( each F )
    ( want g_conns 1111110011 `each connection dropped once, the join's error made` )
    ( want g_errs 1000 `the error dropped once` )
    ^ 0
}
