// param_in_a_literal_handed_back_beside_the_refused_forms_runs_clean: a parameter in a literal handed back: chosen by an arm beside a call that hands back the same one, in a literal of its own on each arm, taken over on another path, and a `sink` one that goes on whole
// Right programs beside those refused since AGORA-2268
// map: §7.6 | A2 | runs-clean | - | AGORA-2268: each value has one owner on every run, and the function's answer says which
$ `stdlib/core/io.nu`

: ~ i g_made 0
: ~ i g_gone 0

: H { i n }

% Drop H { @ drop H h → v { = g_gone + g_gone . h n } }

: B { H f }

@ mk i n → H { = g_made + g_made n ^ @ H { n } }

@ eat sink H a → i { ^ . a n }

@ id [A] A x → A { ^ x }

// (an arm chooses between the parameter and what a call hands back of it: the parameter)
@ same i c H a → B { ^ @ B { ? > c 1 a ( id [H] a ) } }

// (a literal of its own on each arm)
@ either i c H a → B { ? > c 1 { ^ @ B { a } } {} ^ @ B { ( mk 9 ) } }

// (taken over on another path, and named in the literal itself)
@ beside i c H a → B {
    ? > c 2 { : i z ( eat a ) ^ @ B { ( mk z ) } } {}
    ^ @ B { a }
}

// (the literal around a `sink` parameter goes on whole)
@ whole sink H a → B { ^ ( id [B] @ B { a } ) }

@ field sink H a → H { ^ . ( id [B] @ B { a } ) f }

@ see B b → i { ^ . . b f n }

@ main → i {
    : ~ i c 0
    ~ < c 4 {
        ( nurl_println_int ( see ( same c ( mk 1 ) ) ) )
        ( nurl_println_int ( see ( either c ( mk 2 ) ) ) )
        ( nurl_println_int ( see ( beside c ( mk 3 ) ) ) )
        ( nurl_println_int ( see ( whole ( mk 4 ) ) ) )
        ( nurl_println_int . ( field ( mk 5 ) ) n )
        : H l ( mk 6 )
        { : B y ( same c l ) ( nurl_println_int ( see y ) ) }
        ( nurl_println_int . l n )
        = c + c 1
    }
    // (each value released once: the last of them as its statement ended)
    ? != g_made g_gone { ( nurl_eprintln `probe check failed: a value was released twice, or never` ) ^ 1 } {}
    ^ 0
}
