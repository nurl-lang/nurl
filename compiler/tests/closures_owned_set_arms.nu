// closures_owned_set_arms.nu — a function's owned-closure set across arms,
// blocks and loops (AGORA-1268). The set grows in place
// (mem_own_closure_add); a word it was never given is answered without a
// search (__cenv_listed). At an arm's, a block's or a loop round's end only
// what follows the set's earlier words is drained
// (mem_drop_new_closure_envs). Arms that make a closure, name an outer one
// again, or make none; a block; a loop that makes one each round. Every
// capturing closure's environment is released once: the run is clean under
// the sanitizer and the leak gate.

$ `stdlib/core/string.nu`

@ apply ( @ i i ) f i x → i { ^ ( f x ) }

@ arms i seed → i {
    : ~ i a seed
    : String s ( string_from `four` )
    // made before the branches: kept through them
    : ( @ i i ) c0 \ i x → i { ^ + x ( string_len s ) }
    : ( @ i i ) c1 \ i x → i { ^ * x - ( string_len s ) 2 }
    ? > a 0 {
        // made in the arm: drained at its end
        : ( @ i i ) t0 \ i x → i { ^ + x ( string_len s ) }
        = a ( t0 a )
    } {
        = a ( c1 a )
    }
    ? > a 100 { = a ( c0 a ) } {
        // an arm that names an outer capturing closure again, then makes one
        : ( @ i i ) m0 c1
        = a ( m0 a )
        : ( @ i i ) t1 \ i x → i { ^ - x 1 }
        = a ( t1 a )
    }
    // c1 still owns its environment after the arm that named it m0
    = a ( c1 a )
    = a ( c0 a )
    // a block of its own, then a loop that makes one each round
    {
        : ( @ i i ) b0 \ i x → i { ^ + x ( string_len s ) }
        = a ( apply b0 a )
    }
    : ~ i k 0
    ~ < k 3 {
        : ( @ i i ) l0 \ i x → i { ^ + x ( string_len s ) }
        = a ( l0 a )
        = k + k 1
    }
    ^ a
}

@ main → i {
    ( nurl_println_int ( arms 1 ) )
    ( nurl_println_int ( arms -5 ) )
    ^ 0
}
