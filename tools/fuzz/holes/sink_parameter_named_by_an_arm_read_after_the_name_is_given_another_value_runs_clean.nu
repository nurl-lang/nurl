// sink_parameter_named_by_an_arm_read_after_the_name_is_given_another_value_runs_clean: `: ~ String y ? c x z  = y ( tx 7 )  ( show x )`, `x` a `sink` parameter: a `: ~` name of a join only borrows, but the arm had moved `x` into it, and the `=` released the value `x` still reads.
// The new value given by the function, by a closure and in a loop; with a String and a type that has a `% Drop`.
// map: §2.2, §7.6 | A2 | runs-clean | - | AGORA-1783
$ `stdlib/core/string.nu`

: N { String s i n }

% Drop N { @ drop N x → v {} }

@ tx i n → String { ^ ( string_from ( nurl_str_cat `a text long enough for the heap ` ( nurl_str_int n ) ) ) }

@ mk i n → N { ^ @ N { ( tx n ) n } }

@ is String s i n → v {
    ? == 0 ( nurl_str_eq ( string_data s ) ( nurl_str_cat `a text long enough for the heap ` ( nurl_str_int n ) ) ) { ( nurl_eprintln ( nurl_str_cat `probe check failed: not text ` ( nurl_str_int n ) ) ) } {}
}

@ text sink String x String z b c → v {
    : ~ String y ? c x z
    ( is y ? c 1 2 )
    = y ( tx 7 )
    ( is y 7 )
    ( is x 1 )
    ( is z 2 )
}

@ by_a_closure sink String x String z b c → v {
    : ~ String y ? c x z
    : ( @ v ) k \ → v { = y ( tx 7 ) }
    ( k )
    ( is y 7 )
    ( is x 1 )
    ( is z 2 )
}

@ in_a_loop sink N x N z b c → v {
    : ~ N y ? c x z
    : ~ i k 0
    ~ < k 3 {
        ? == k 1 { = y ( mk + 7 k ) } {}
        ( is . y s ? > k 0 8 ? c 1 2 )
        = k + k 1
    }
    ( is . x s 1 )
    ( is . z s 2 )
}

@ main → i {
    : String z ( tx 2 )
    : N n ( mk 2 )
    ( text ( tx 1 ) z T ) ( text ( tx 1 ) z F )
    ( by_a_closure ( tx 1 ) z T ) ( by_a_closure ( tx 1 ) z F )
    ( in_a_loop ( mk 1 ) n T ) ( in_a_loop ( mk 1 ) n F )
    ^ 0
}
