// lent_name_left_the_old_value_on_some_runs_then_handed_on_runs_clean: `: String k ( id s )  ? c { = s ( mk 2 ) } {}  ( eat k )`: k has the old value of s where s was given another, and a lend of s where it was not. A `sink` is given the one, or a copy of the other; so is a closure that gives k away, and a turn of a loop.
// map: §2.2, §7.6 | A2 | runs-clean | - | AGORA-1881
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ id String p → String { ^ p }

@ idv ( Vec i ) p → ( Vec i ) { ^ p }

@ mk i n → String { ^ ( string_from ? == n 1 `a text long enough for the heap` `another text long enough for the heap` ) }

@ mkv i n → ( Vec i ) { : ~ ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ eat sink String x → i { ^ ( string_len x ) }

@ eatv sink ( Vec i ) x → i { ^ ( vec_at [i] x 0 ) }

@ call b c → i { : ~ String s ( mk 1 ) : String k ( id s ) ? c { = s ( mk 2 ) } {} ^ + ( eat k ) ( string_len s ) }

@ list b c → i { : ~ ( Vec i ) s ( mkv 1 ) : ( Vec i ) k ( idv s ) ? c { = s ( mkv 2 ) } {} : i r ( eatv k ) ^ + r ( vec_at [i] s 0 ) }

@ clo b c → i {
    : ~ String s ( mk 1 )
    : String k ( id s )
    ? c { = s ( mk 2 ) } {}
    : ( @ i ) g \ → i { ^ ( eat k ) }
    : i r ( g )
    ^ + r ( string_len s )
}

@ turns → i {
    : ~ String s ( mk 1 )
    : ~ i r 0
    : ~ i i 0
    ~ < i 4 {
        : String k ( id s )
        ? == % i 2 0 { = s ( mk 2 ) } {}
        = r + + r ( eat k ) ( string_len s )
        = i + i 1
    }
    ^ r
}

@ want i got i n → v { ? != got n { ( nurl_eprintln ( nurl_str_cat `probe check failed: ` ( nurl_str_int got ) ) ) } {} }

@ main → i {
    ( want ( call T ) 68 )
    ( want ( call F ) 62 )
    ( want ( list T ) 3 )
    ( want ( list F ) 2 )
    ( want ( clo T ) 68 )
    ( want ( clo F ) 62 )
    ( want ( turns ) 290 )
    ^ 0
}
