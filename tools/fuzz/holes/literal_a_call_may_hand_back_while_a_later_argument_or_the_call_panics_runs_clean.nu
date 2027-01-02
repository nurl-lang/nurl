// literal_a_call_may_hand_back_while_a_later_argument_or_the_call_panics_runs_clean: a literal given to a call that hands it back, alone or in its result, under `recover`, where a later argument of the call panics, or the call itself
// What the literal owned was released by no one: it was not the caller's any more where the callee may hand it back
// map: §7.2 | B | runs-clean | - | AGORA-2263: an argument is the caller's until the call returns
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/panic.nu`

: ~ i g_made 0
: ~ i g_gone 0
: ~ i g_at 0

: H { i n String s }

% Drop H { @ drop H h → v { = g_gone + g_gone . h n } }

: B { H f }

: Q { B b H h }

: S2 { String a String b }

@ point i k → v { ? == k g_at { ( panic `here` ) } {} }

@ mk i n → H { ( point n ) = g_made + g_made n ^ @ H { n ( string_from `a text that is long enough` ) } }

@ text i n → String { ( point n ) ^ ( string_from `another text that is long enough` ) }

@ on [A] A x i k → A { ( point k ) ^ x }

@ both B a H b → Q { ( point 5 ) ^ @ Q { a b } }

@ main → i {
    : ~ i k 1
    ~ < k 7 {
        = g_at k
        : ( @ v ) one \ → v { : Q y ( both @ B { ( mk 1 ) } ( mk 2 ) ) }
        : ( @ v ) two \ → v { : Q y ( on [Q] @ Q { @ B { ( mk 1 ) } ( mk 2 ) } 3 ) }
        : ( @ v ) three \ → v { : S2 y ( on [S2] @ S2 { ( text 1 ) ( text 2 ) } 3 ) }
        : ( @ v ) four \ → v { : ?H y ( on [? H] @ ?H { T ( mk 1 ) } 3 ) }
        : !v PanicInfo r1 ( recover one )
        : !v PanicInfo r2 ( recover two )
        : !v PanicInfo r3 ( recover three )
        : !v PanicInfo r4 ( recover four )
        = k + k 1
    }
    ? != g_made g_gone { ( nurl_eprintln `probe check failed: a value was released twice, or never` ) ^ 1 } {}
    ^ 0
}
