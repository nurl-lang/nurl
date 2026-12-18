// owned_values_across_many_arms.nu — one function's owned Strings,
// capturing closures and the arms between them (AGORA-1331). At every
// arm's end the drains read the function's owned lists without keeping a
// copy (__sym_snapshot); the loans an arm's end keeps as ended are those
// some value still holds (loans_held_of, a map of its own); a closure
// handed to a `sink` joins its parameter's drop edges in place. Each
// String and each environment is released once: clean under the sanitizer
// and the leak gate.

$ `stdlib/core/string.nu`

@ take sink ( @ i i ) f → i { ^ ( f 1 ) }

@ named i k → String {
    : String q ( string_from `n` )
    ( string_push_int q k )
    ^ q
}

@ arms i seed → i {
    : ~ i a seed
    : ~ String cur ( string_from `start` )
    : String s0 ( string_from `zero` )
    ? > a 0 { = cur ( named 1 ) } { = a + a 1 }
    : String s1 ( string_from `one` )
    ? > a 1 { = cur ( named 2 ) = a + a ( string_len s1 ) } { = a + a ( string_len s0 ) }
    : ( @ i i ) c0 \ i x → i { ^ + x ( string_len s0 ) }
    ? > a 2 { = a + a ( take c0 ) } { = a + a 2 }
    : String s2 ( string_from `two` )
    : ( @ i i ) c1 \ i x → i { ^ + x ( string_len s2 ) }
    ? > a 3 { = cur ( named 3 ) = a + a ( take c1 ) } { = a + a ( string_len cur ) }
    : ~ i k 0
    ~ < k 3 {
        : String t ( named k )
        ? > k 1 { = cur ( named + k 10 ) } { = a + a ( string_len t ) }
        = k + k 1
    }
    ^ + a ( string_len cur )
}

@ main → i {
    ( nurl_println_int ( arms 5 ) )
    ( nurl_println_int ( arms -3 ) )
    ^ 0
}
