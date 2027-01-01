// temporary_or_a_named_value_beside_a_number_given_to_a_call_runs_clean: an argument that is a temporary on one arm and a named value, a field or an element on the other, given to a call that hands it back, with a number beside it
// The result is the one or the other, by the run: refused for a while as one that holds both
// map: §7.6 | A2 | runs-clean | - | AGORA-2263: one argument is taken over or lent, per run
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`

: ~ i g_made 0
: ~ i g_gone 0

: H { i n String s }

% Drop H { @ drop H h → v { = g_gone + g_gone . h n } }

@ mk i n → H { = g_made + g_made n ^ @ H { n ( string_from `a text that is long enough` ) } }

@ id [A] A x → A { ^ x }

: B { H f i k }

@ keep H a i k → H { ^ a }

@ see H x → i { ^ . x n }

@ main → i {
    : ~ i sum 0
    : ~ i k 0
    {
        : H y ( mk 1 )
        : B b @ B { ( mk 2 ) 3 }
        ~ < k 4 {
            = sum + sum ( see ( keep ? > k 1 ( mk 7 ) y k ) )
            = sum + sum ( see ( keep ? > k 1 ( mk 7 ) . b f k ) )
            = sum + sum ( see ( keep ?? @ ?i { T k } { T j → ( mk j ) F → y } k ) )
            = k + k 1
        }
        = sum + sum ( see y )
    }
    ( nurl_println_int sum )
    ? != g_made g_gone { ( nurl_eprintln `probe check failed: a value was released twice, or never` ) ^ 1 } {}
    ^ 0
}
