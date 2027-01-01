// borrowed_value_copied_into_a_literal_a_call_takes_beside_one_with_no_copy_runs_clean: a literal given to a call and handed back, or read there: one field is a borrowed value with a copy - a parameter, a part of one, what a call lends -, the other a parameter with no copy
// The first is copied into the literal, so the literal is a value of its own and takes the second over. Taken for a lend of both, the copy was released by no one, or the second twice
// map: §7.6 | A2 | runs-clean | - | AGORA-2263: a literal that holds a copy is owned, and so is all it holds
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`

: ~ i g_made 0
: ~ i g_gone 0

: H { i n String s }

% Drop H { @ drop H h → v { = g_gone + g_gone . h n } }

@ mk i n → H { = g_made + g_made n ^ @ H { n ( string_from `a text that is long enough` ) } }

@ id [A] A x → A { ^ x }

: Q { String s i n }

: R { String b H h }

@ text → String { ^ ( string_from `another text that is long enough` ) }

@ see R x → i { ^ + . . x h n ( string_len . x b ) }

@ lend Q q → String { ^ . q s }

@ named String b H h → R { ^ ( id [R] @ R { b h } ) }

@ part Q q H h → R { ^ ( id [R] @ R { . q s h } ) }

@ lent Q q H h → R { ^ ( id [R] @ R { ( lend q ) h } ) }

@ opt String b H h → ?R { ^ ( id [? R] @ ?R { T @ R { b h } } ) }

@ reads String b H h → i { ^ ( see ( id [R] @ R { b h } ) ) }

// (only read where it is: the parameters stay the caller's)
@ peeks String b H h → i { ^ ( see @ R { b h } ) }

@ main → i {
    : ~ i sum 0
    {
        : String t ( text )
        : Q q @ Q { ( text ) 3 }
        : H a ( mk 1 )
        : H b ( mk 2 )
        : H c ( mk 3 )
        = sum + sum ( peeks t a )
        : R x ( named t a )
        : R y ( part q b )
        : R z ( lent q c )
        = sum + + + sum ( see x ) ( see y ) ( see z )
        = sum + + sum ( string_len t ) ( string_len . q s )
    }
    = sum + sum ( see ( named ( text ) ( mk 4 ) ) )
    = sum + sum ( reads ( text ) ( mk 5 ) )
    = sum + sum ?? ( opt ( text ) ( mk 6 ) ) { T r → ( see r ) F → 0 }
    ( nurl_println_int sum )
    ? != g_made g_gone { ( nurl_eprintln `probe check failed: a value was released twice, or never` ) ^ 1 } {}
    ^ 0
}
