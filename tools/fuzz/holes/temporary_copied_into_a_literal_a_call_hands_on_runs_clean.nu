// temporary_copied_into_a_literal_a_call_hands_on_runs_clean: a temporary of a type with a drop and a copy of its own, and a Vec of them, copied into a literal beside a value with no copy and handed on by a call
// The refusal asked the engine, which knows that the temporary is not lent; the constant that releases it asked the walk, which took it for lent, and no one did
// map: §7.6 | A2 | runs-clean | - | AGORA-2263: whether a temporary is lent has one answer, for its refusal and for its release
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: ~ i g_made 0
: ~ i g_gone 0

: H { i n String s }

% Drop H { @ drop H h → v { = g_gone + g_gone . h n } }

@ mk i n → H { = g_made + g_made n ^ @ H { n ( string_from `a text that is long enough` ) } }

@ id [A] A x → A { ^ x }

: K { String tag i n }

@ K_drop sink K k → v { = g_gone + g_gone . k n ( string_free . k tag ) }

@ K_clone K k → K { = g_made + g_made . k n ^ @ K { ( string_from `a copy that is long enough` ) . k n } }

@ kk → K { = g_made + g_made 4 ^ @ K { ( string_from `a text that is long enough` ) 4 } }

@ kv → ( Vec K ) { : ~ ( Vec K ) v ( vec_new [K] ) ( vec_push [K] v ( kk ) ) ^ v }

: J { K b H h }

: V { ( Vec K ) b H h }

@ one K b → J { ^ ( id [J] @ J { b ( mk 7 ) } ) }

@ two K b → J { ^ ( id [J] ( id [J] @ J { b ( mk 7 ) } ) ) }

@ named K b → J { : J z ( id [J] @ J { b ( mk 7 ) } ) ^ z }

@ all ( Vec K ) b → V { ^ ( id [V] @ V { b ( mk 7 ) } ) }

@ main → i {
    : ~ i sum 0
    { : J y ( one ( kk ) ) = sum + sum . . y h n }
    { : J y ( two ( kk ) ) = sum + sum . . y h n }
    { : J y ( named ( kk ) ) = sum + sum . . y h n }
    { : V y ( all ( kv ) ) = sum + sum . . y h n }
    { : K l ( kk ) { : J y ( one l ) = sum + sum + . . y h n . . y b n } = sum + sum . l n }
    ( nurl_println_int sum )
    ? != g_made g_gone { ( nurl_eprintln `probe check failed: a value was released twice, or never` ) ^ 1 } {}
    ^ 0
}
