// inout_enum_without_a_copy_given_a_sink_parameter_runs_clean: `= z x` over an `inout` enum whose payload has a `% Drop`, x a `sink` parameter, also on a path, twice, in a generic and over a struct's field
// The old value is released and x's goes over; x was released under z, and the old value by nobody.
// map: §7.6 | A2 | runs-clean | - | AGORA-1860: an inout enum with no copy given a sink parameter
$ `stdlib/core/string.nu`

: ~ i g_open 0

: H { i n String t }

% Drop H { @ drop sink H h → v { = g_open - g_open 1 } }

: | G { Full H Bare i }

: W { G g i k }

@ mk i n → G {
    = g_open + g_open 1
    ^ @ G { Full @ H { n ( string_from `a text long enough for the heap` ) } }
}

@ use G x → i {
    ^ ?? x {
        Full h → + . h n ( string_len . h t )
        Bare n → n
    }
}

@ set inout G z sink G x → v { = z x }

@ put [T] inout T z sink T x → v { = z x }

@ on_a_path inout G z sink G x i k → v { ? > k 3 { = z x } {} }

@ one_of inout G z sink G x sink G y i k → i {
    = z x
    ? > k 3 { = z y } {}
    ^ ( use z )
}

@ all i k → i {
    : ~ G z ( mk 1 )
    ( set z ( mk 2 ) )
    ( on_a_path z ( mk 3 ) k )
    ( put [G] z ( mk 4 ) )
    : ~ W w @ W { ( mk 5 ) 1 }
    ( set . w g ( mk 6 ) )
    : ~ i j 0
    ~ < j 3 {
        ( set . w g ( mk + 7 j ) )
        = j + j 1
    }
    ^ + ( one_of z ( mk 20 ) ( mk 30 ) k ) ( use . w g )
}

@ want i got i is s what → v {
    ? != got is { ( nurl_eprint `probe check failed: ` ) ( nurl_eprintln what ) } {}
}

@ main → i {
    ( want ( all 1 ) + + 20 9 62 `on one path` )
    ( want ( all 5 ) + + 30 9 62 `on the other` )
    ( want g_open 0 `values left open` )
    ^ 0
}
