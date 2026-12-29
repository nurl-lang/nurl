// argument_named_out_of_order_made_by_a_block_or_a_join_runs_clean: AGORA-1979 — a call that names its arguments in another order than they are declared in, `( len k: 1 xs: { ( mk ) } )`: an argument made by a block or a join was judged by its first token, and the temporary was released by no one; nor was the environment of a closure such a call hands back. Leak. In declared order both were right.
// map: §7.6 | B | runs-clean | - | AGORA-1979: a call leaves the same temporaries to drop whichever way its arguments are given
$ `stdlib/core/string.nu`

: ~ i g_made 0

: ~ i g_gone 0

: H { String t i n }

% Drop H { @ drop H h → v { = g_gone + g_gone ( string_len . h t ) } }

: P { String t [String xs }

@ text → String { ^ ( string_from `a string that is long enough` ) }

@ mkh i n → H { : String t ( text ) = g_made + g_made ( string_len t ) ^ @ H { t n } }

@ mkp → P { ^ @ P { ( text ) [String | ( text )] } }

@ len String x i k → i { ^ + k ( string_len x ) }

@ num H h i k → i { ^ + k . h n }

@ count [String xs i k → i { ^ + k . xs length }

@ same String x i k → String { ^ x }

@ maker i a i b → ( @ i ) { : String w ( text ) ^ \ → i { ^ + a ( string_len w ) } }

@ main → i {
    : String s ( text )
    : ~ i c 0
    ~ < c 2 {
        ( nurl_println_int ( len k : 1 x : { ( text ) } ) )
        ( nurl_println_int ( len k : 1 x : ?> c 0 { s } { ( text ) } ) )
        ( nurl_println_int ( num k : 1 h : { ( mkh 2 ) } ) )
        ( nurl_println_int ( num k : 1 h : ?> c 0 ( mkh 3 ) ( mkh 4 ) ) )
        ( nurl_println_int ( count k : 1 xs : { [String | ( text )] } ) )
        ( nurl_println_int ( count k : 1 xs : { . ( mkp ) xs } ) )
        : String r ( same k : 1 x : ?> c 0 { s } { ( text ) } )
        ( nurl_println ( string_data r ) )
        = c + c 1
    }
    : ( @ i ) f ( maker b : 1 a : 2 )
    ( nurl_println_int ( f ) )
    ( nurl_println ( string_data s ) )
    ? != g_made g_gone { ( nurl_eprintln `probe check failed: a value released twice, or not at all` ) } {}
    ^ 0
}
