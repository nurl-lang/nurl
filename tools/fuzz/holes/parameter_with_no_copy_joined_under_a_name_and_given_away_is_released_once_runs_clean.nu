// parameter_with_no_copy_joined_under_a_name_and_given_away_is_released_once_runs_clean: `: E e ? > n 2 x z  ( eat e )`, E with a destructor and no copy, x and z parameters: the function takes them over with `e`, its caller gives them up, and both the `sink` and the function released the one `e` held.
// Two parameters, one beside a fresh value, a declared `sink`, a local in one arm, through a second name, pushed, out of a `??`. Each destructor is counted against the values made.
// map: §7.6 | A2 | runs-clean | - | AGORA-1839: an arm lends a parameter only where its type has a copy
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: E { String t i n }

: ~ i g_made 0
: ~ i g_gone 0

% Drop E { @ drop E x → v { = g_gone + g_gone . x n } }

@ mk i n → E {
    = g_made + g_made n
    ^ @ E { ( string_from `a text long enough for the heap` ) n }
}

@ eat sink E x → i { ^ . x n }

@ two E x E z i n → i {
    : E e ? > n 2 x z
    ^ ( eat e )
}

@ beside_a_fresh_value E x i n → i {
    : E e ? > n 2 x ( mk 16 )
    ^ ( eat e )
}

@ a_declared_sink sink E x E z i n → i {
    : E e ? > n 2 x z
    ^ ( eat e )
}

@ beside_a_local E x i n → i {
    : E l ( mk 32 )
    : E e ? > n 2 x l
    ^ ( eat e )
}

@ through_a_second_name E x E z i n → i {
    : E e ? > n 2 x z
    : E y e
    ^ ( eat y )
}

@ second_names_of_the_parameters E x E z i n → i {
    : E p x
    : E q z
    : E e ? > n 2 p q
    ^ ( eat e )
}

@ pushed E x E z i n → i {
    : E e ? > n 2 x z
    : ( Vec E ) l ( vec_new [E] )
    ( vec_push [E] l e )
    ^ ( vec_len [E] l )
}

@ out_of_a_match E x E z ? i k → i {
    : E e ?? k { T n → x F → z }
    ^ ( eat e )
}

@ all i n → i {
    : ~ i r ( two ( mk 1 ) ( mk 2 ) n )
    = r + r ( beside_a_fresh_value ( mk 1 ) n )
    = r + r ( a_declared_sink ( mk 1 ) ( mk 2 ) n )
    = r + r ( beside_a_local ( mk 1 ) n )
    = r + r ( through_a_second_name ( mk 1 ) ( mk 2 ) n )
    = r + r ( second_names_of_the_parameters ( mk 1 ) ( mk 2 ) n )
    = r + r ( pushed ( mk 1 ) ( mk 2 ) n )
    ^ + r ( out_of_a_match ( mk 1 ) ( mk 2 ) ? > n 2 @ ?i { T 1 } @ ?i { F } )
}

@ main → i {
    ( nurl_println_int ( all 3 ) )
    ( nurl_println_int ( all 1 ) )
    ( nurl_println_int - g_made g_gone )
    ^ - g_made g_gone
}
