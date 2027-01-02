// literal_handed_back_beside_an_argument_whose_drop_panics_is_released_once_runs_clean: a literal a function hands back, whole or on some runs, beside a temporary whose destructor panics
// The literal is registered for a panic while the call runs; once it has gone into the result, the registration is the result's alone
// map: §7.6 | A2 | runs-clean | - | AGORA-2263: what a literal owns goes with the result it moved into, and a panic in another argument's drop ends it once
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/panic.nu`

: ~ i g_arm 0
: ~ i g_made 0
: ~ i g_gone 0

: H { i n String s }

: B { H f }

: C { H f H g }

% Drop H { @ drop H h → v { = g_gone + g_gone . h n ? == . h n g_arm { = g_arm 0 ( nurl_panic `drop` ) } {} } }

@ mk i n → H { = g_made + g_made n ^ @ H { n ( string_from `a text that is long enough` ) } }

@ second [A] H a A b → A { ^ b }

@ maybe H a C b i k → C { ? > k 0 { ^ @ C { ( mk 8 ) ( mk 9 ) } } {} ^ b }

@ under ( @ v ) f i arm → v { = g_arm arm : !v PanicInfo r ( recover f ) = g_arm 0 }

@ main → i {
    : ~ i arm 0
    ~ < arm 5 {
        : ~ i k 0
        ~ < k 2 {
            ( under \ → v { : H y ( second [H] ( mk 1 ) @ H { 2 ( string_from `a text of the literal's own` ) } ) = g_made + g_made 2 } ? == arm 1 0 arm )
            ( under \ → v { : B y ( second [B] ( mk 1 ) @ B { ( mk 2 ) } ) } arm )
            ( under \ → v { : C y ( second [C] ( mk 1 ) @ C { ( mk 2 ) ( mk 3 ) } ) } arm )
            ( under \ → v { ( second [C] ( mk 1 ) @ C { ( mk 2 ) ( mk 3 ) } ) } arm )
            ( under \ → v { : C y ( maybe ( mk 1 ) @ C { ( mk 2 ) ( mk 3 ) } k ) } arm )
            ( under \ → v { : C y ( second [C] ( mk 1 ) ( maybe ( mk 4 ) @ C { ( mk 2 ) ( mk 3 ) } k ) ) } arm )
            = k + k 1
        }
        = arm + arm 1
    }
    ( nurl_println_int g_gone )
    ? != g_made g_gone { ( nurl_eprintln `probe check failed: a value was released twice, or never` ) ^ 1 } {}
    ^ 0
}
