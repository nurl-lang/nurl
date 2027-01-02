// borrowed_value_copied_into_a_literal_beside_one_with_no_copy_handed_back_itself_runs_clean: a literal with a borrowed String beside a parameter with no copy, handed back itself, read by a call, or given to a call that hands it back where the parameter is a `sink`; and a generic struct of the program's around such a parameter, handed back through a call
// Right programs beside those refused since AGORA-2263; of the generic struct the value was released twice, since it was read as a handle of the library's
// map: §7.6 | A2 | runs-clean | - | AGORA-2263: a literal is lent whole or owned whole
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`

: ~ i g_made 0
: ~ i g_gone 0

: H { i n String s }

% Drop H { @ drop H h → v { = g_gone + g_gone . h n } }

@ mk i n → H { = g_made + g_made n ^ @ H { n ( string_from `a text that is long enough` ) } }

@ id [A] A x → A { ^ x }

: R { String b H h }

: Pair [A] { A a H h }

@ text → String { ^ ( string_from `another text that is long enough` ) }

@ see R x → i { ^ + . . x h n ( string_len . x b ) }

@ itself String b H h → R { ^ @ R { b h } }

@ reads String b H h → i { ^ ( see @ R { b h } ) }

@ taken String b sink H h → R { ^ ( id [R] @ R { b h } ) }

@ pair H h → ( Pair i ) { ^ ( id [( Pair i )] @ ( Pair i ) { 3 h } ) }

@ main → i {
    : ~ i sum 0
    {
        : String t ( text )
        : H a ( mk 1 )
        = sum + sum ( reads t a )
        { : R x ( itself t a ) = sum + sum ( see x ) }
        { : ( Pair i ) x ( pair a ) = sum + sum . . x h n }
        : R y ( taken t ( mk 2 ) )
        = sum + + + sum ( see y ) . a n ( string_len t )
    }
    { : ( Pair i ) x ( pair ( mk 3 ) ) = sum + sum . . x h n }
    ( nurl_println_int sum )
    ? != g_made g_gone { ( nurl_eprintln `probe check failed: a value was released twice, or never` ) ^ 1 } {}
    ^ 0
}
