// lend_of_a_call_kept_by_a_sink_or_released_through_a_turned_name_leaves_its_owner_runs_clean: `: String v ( id a )  ( set z v )  = z ( mk 3 )  … a …` and `: ~ String v a  = v ( pick c a )  ( eat v )  … a …`, a a parameter: codegen gave a's value away through v, by the identity of the two, and a read of a after it read freed memory. v only borrows there: what takes it is handed a copy.
// map: §2.2, §7.6 | A2 | runs-clean | - | AGORA-1881
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ mk i n → String {
    : ~ String t ( string_from `a text long enough for the heap` )
    ( string_push_int t n )
    ^ t
}

@ id String x → String { ^ x }

@ pick b c String x → String { ? c { ^ x } {} ^ ( mk 5 ) }

@ set inout String z sink String x → v { = z x }

@ eat sink String x → i { ^ ( string_len x ) }

@ local → i {
    : String a ( mk 1 )
    : String v ( id a )
    : ~ String z ( mk 7 )
    ( set z v )
    = z ( mk 3 )
    ^ ( string_len a )
}

@ kept String a → i {
    : ~ i k 0
    ~ < k 2 {
        : String v ( id a )
        : ~ String z ( mk 7 )
        ( set z v )
        = z ( mk 3 )
        = k + k 1
    }
    ^ ( string_len a )
}

@ turned b c String a → i {
    : ~ String v a
    = v ( pick c a )
    : i r ( eat v )
    ^ + r ( string_len a )
}

@ on_a_path b c String a → i {
    : ~ String v ( mk 2 )
    ? c { = v a } {}
    : i r ( eat v )
    ^ + r ( string_len a )
}

// …and a closure that gives such a name away has a copy, too
@ captured b c String p → i {
    : String a ( mk 1 )
    : String v ( id a )
    : ( @ i ) g \ → i { ^ ( eat v ) }
    : ~ String w p
    = w ( pick c p )
    : ( @ i ) h \ → i { ^ ( eat w ) }
    // (lent by a name that owns a value on one path: that one keeps it)
    : ~ String o ( mk 4 )
    : ~ String q o
    ? c { = q ( mk 2 ) } {}
    : String u ( id q )
    : ( @ i ) k \ → i { ^ ( eat u ) }
    : i n ( k )
    = o ( mk 3 )
    ^ - + + + ( g ) ( h ) ( string_len p ) n 32
}

@ main → i {
    : i n + + ( local ) ( kept ( mk 1 ) ) + + ( turned T ( mk 1 ) ) ( turned F ( mk 1 ) ) + + ( on_a_path T ( mk 1 ) ) ( on_a_path F ( mk 1 ) ) + ( captured T ( mk 1 ) ) ( captured F ( mk 1 ) )
    ? != n 512 { ( nurl_eprintln ( nurl_str_cat `probe check failed: ` ( nurl_str_int n ) ) ) } {}
    ^ 0
}
