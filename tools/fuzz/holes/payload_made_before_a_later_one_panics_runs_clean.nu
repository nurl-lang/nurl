// payload_made_before_a_later_one_panics_runs_clean: an enum variant of two payloads, or a struct of two fields, whose second one panics
// The first payload was released by no one
// map: §7.2 | B | runs-clean | - | AGORA-2274: a payload made before a later one panics is released there
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/panic.nu`

// Each value has a bit of its own: one release too many cannot make up for one too few. A
// value of zeros, which nobody made, has none.
: ~ i g_next 1
: ~ i g_gone 0
: ~ i g_twice 0
: ~ i g_bad 0
: ~ i g_sum 0

@ born → i { : i b g_next = g_next * g_next 2 ^ b }

@ over i b → v { ? | == b 0 != 0 & g_gone b { = g_twice + g_twice 1 } {} = g_gone | g_gone b }

@ keep i x → v { = g_sum + g_sum x }

@ settle s name → v {
    ? | != g_twice 0 != g_gone - g_next 1 { ( nurl_eprintln ( nurl_str_cat `released twice, or never: ` name ) ) = g_bad 1 } {}
    = g_next 1
    = g_gone 0
    = g_twice 0
}

: H { i n i bit String s }

% Drop H { @ drop H h → v { ( over . h bit ) } }

@ mk i n → H { ^ @ H { n ( born ) ( string_from `a text that is long enough` ) } }

: B { H f }
: Q { B b H h }

@ boom i k → H { ? > k 1 { ( panic `x` ) } {} ^ ( mk 9 ) }

@ sboom i k → String { ? > k 1 { ( panic `x` ) } {} ^ ( string_from `a text that is long enough` ) }

: | EN { Two H H No }
: | ES { Ts String String Ns }

@ re EN e → i { ^ 1 }
// en2
@ c1 i k → v { { : ( @ v ) f \ → v { : EN y @ EN { Two ( mk 1 ) ( boom k ) } } : !v PanicInfo r ( recover f ) } }
// en2s
@ c2 i k → v { { : ( @ v ) f \ → v { : ES y @ ES { Ts ( sboom 0 ) ( sboom k ) } } : !v PanicInfo r ( recover f ) } }
// en2a
@ c3 i k → v { { : ( @ v ) f \ → v { : i y ( re @ EN { Two ( mk 1 ) ( boom k ) } ) } : !v PanicInfo r ( recover f ) } }
// st2
@ c4 i k → v { { : ( @ v ) f \ → v { : Q y @ Q { @ B { ( mk 1 ) } ( boom k ) } } : !v PanicInfo r ( recover f ) } }

@ main → i {
    : ~ i k 0
    ~ < k 4 {
        ( c1 k ) ( settle `en2` )
        ( c2 k ) ( settle `en2s` )
        ( c3 k ) ( settle `en2a` )
        ( c4 k ) ( settle `st2` )
        = k + k 1
    }
    ? != g_bad 0 { ( nurl_eprintln `probe check failed: a value was released twice, or never` ) ^ 1 } {}
    ^ 0
}
