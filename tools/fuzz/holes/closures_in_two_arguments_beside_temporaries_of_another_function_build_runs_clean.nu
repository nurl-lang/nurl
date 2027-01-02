// closures_in_two_arguments_beside_temporaries_of_another_function_build_runs_clean: a literal around a closure and an enum of one are the arguments of a call, in a program where another function has temporaries of its own
// The register that says who has a temporary was looked up by a name that another function had used: the module stored to one that is not there, and did not build
// map: §7.2 | B | runs-clean | - | AGORA-2275: what the journal knows of a temporary is its function's
$ `stdlib/core/io.nu`

// Each value has a bit of its own: one release too many cannot make up for one too few.
: ~ i g_next 1
: ~ i g_gone 0
: ~ i g_twice 0
: ~ i g_k 0

: H { i n }

% Drop H { @ drop H h → v { ? != 0 & g_gone . h n { = g_twice + g_twice 1 } {} = g_gone | g_gone . h n } }

: B { H f }

: P { B p B q }

: K { ( @ i i ) g }

: | E { Wx H Cx ( @ i i ) Nx i }

@ mk → H { : i b g_next = g_next * g_next 2 ^ @ H { b } }

@ see i n → i { ^ n }

@ id [A] A x → A { ^ x }

@ f1 ? H a0 → P { : i k g_k ^ @ P { ( id [B] ( id [B] @ B { ( mk ) } ) ) @ B { ( id [H] ( mk ) ) } } }

@ f2 K a0 E a1 → B { : i k g_k ^ @ B { { : P z1 @ P { @ B { ( mk ) } @ B { ( mk ) } } ? > k 1 ( mk ) ( mk ) } } }

@ usB sink B x → i { ^ ( see . . x f n ) }

@ main → i {
    : ~ i q 0
    ~ < q 4 {
        = g_k q
        : i r ( usB ( f2 @ K { \ i x → i { ^ x } } @ E { Cx \ i x → i { ^ x } } ) )
        = q + q 1
    }
    ? | != g_twice 0 != g_gone - g_next 1 { ( nurl_eprintln `probe check failed: a value was released twice, or never` ) ^ 1 } {}
    ^ 0
}
