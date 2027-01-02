// literal_around_a_named_value_given_to_a_call_that_panics_runs_clean: a literal that names a value, given to a call; the call panics, or a later argument
// The name had given its value to the literal, and the literal was nobody's yet
// map: §7.2 | B | runs-clean | - | AGORA-2274: an argument is the caller's until the call is made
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

: P { H p H q }
: B { H f }
: Q { B b H h }

@ boom i k → H { ? > k 1 { ( panic `x` ) } {} ^ ( mk 9 ) }

@ idq [A] A x → A { ? == g_kk 1 { ( panic `in` ) } {} ^ x }

: ~ i g_kk 0

@ noq [A] A x → i { ? == g_kk 1 { ( nurl_panic `q` ) } {} ^ 1 }

@ dynq Q x → Q { ? == g_kk 1 { ( nurl_panic `q` ) } {} ? > g_kk 1 { ^ @ Q { @ B { ( mk 8 ) } ( mk 9 ) } } {} ^ x }

@ sk sink Q x → i { ? == g_kk 1 { ( nurl_panic `q` ) } {} ^ 1 }

@ two9 → P { ^ @ P { ( mk 5 ) ( mk 6 ) } }

@ two9 [A] A x i z → A { ^ x }

@ two10 → P { ^ @ P { ( mk 5 ) ( mk 6 ) } }

@ two10 [A] A x i z → A { ^ x }

@ two11 → P { ^ @ P { ( mk 5 ) ( mk 6 ) } }

@ two11 [A] A x i z → A { ^ x }

@ two20 → P { ^ @ P { ( mk 5 ) ( mk 6 ) } }

@ two20 [A] A x i z → A { ^ x }

@ two21 → P { ^ @ P { ( mk 5 ) ( mk 6 ) } }

@ two21 [A] A x i z → A { ^ x }

@ two22 → P { ^ @ P { ( mk 5 ) ( mk 6 ) } }

@ two22 [A] A x i z → A { ^ x }
// q
@ c1 i k → v { { : ( @ v ) f \ → v { = g_kk k : H l ( mk 1 ) : Q y ( idq [Q] @ Q { @ B { ( mk 3 ) } l } ) } : !v PanicInfo r ( recover f ) } }
// q2
@ c2 i k → v { { : ( @ v ) f \ → v { = g_kk k : H l ( mk 1 ) : Q y ( idq [Q] @ Q { @ B { l } ( mk 3 ) } ) } : !v PanicInfo r ( recover f ) } }
// o
@ c3 i k → v { { : ( @ v ) f \ → v { = g_kk k : H l ( mk 1 ) : ?H y ( idq [? H] @ ?H { T l } ) } : !v PanicInfo r ( recover f ) } }
// b
@ c4 i k → v { { : ( @ v ) f \ → v { = g_kk k : H l ( mk 1 ) : B y ( idq [B] @ B { l } ) } : !v PanicInfo r ( recover f ) } }
// obs
@ c5 i k → v { { : ( @ v ) f \ → v { = g_kk k : H l ( mk 1 ) : i y ( noq [Q] @ Q { @ B { ( mk 3 ) } l } ) } : !v PanicInfo r ( recover f ) } }
// obs1
@ c6 i k → v { { : ( @ v ) f \ → v { = g_kk k : H l ( mk 1 ) : i y ( noq [B] @ B { l } ) } : !v PanicInfo r ( recover f ) } }
// dyn
@ c7 i k → v { { : ( @ v ) f \ → v { = g_kk k : H l ( mk 1 ) : Q y ( dynq @ Q { @ B { ( mk 3 ) } l } ) } : !v PanicInfo r ( recover f ) } }
// sk
@ c8 i k → v { { : ( @ v ) f \ → v { = g_kk k : H l ( mk 1 ) : i y ( sk @ Q { @ B { ( mk 3 ) } l } ) } : !v PanicInfo r ( recover f ) } }
// later
@ c9 i k → v { { : ( @ v ) f \ → v { = g_kk k : H l ( mk 1 ) : Q y ( two9 [Q] @ Q { @ B { ( mk 3 ) } l } . ( boom k ) n ) } : !v PanicInfo r ( recover f ) } }
// later1
@ c10 i k → v { { : ( @ v ) f \ → v { = g_kk k : H l ( mk 1 ) : B y ( two10 [B] @ B { l } . ( boom k ) n ) } : !v PanicInfo r ( recover f ) } }
// latero
@ c11 i k → v { { : ( @ v ) f \ → v { = g_kk k : H l ( mk 1 ) : ?H y ( two11 [? H] @ ?H { T l } . ( boom k ) n ) } : !v PanicInfo r ( recover f ) } }
// q/c
@ c12 i k → v { { : ( @ v ) f \ → v { = g_kk k : H l ( mk 1 ) ? > k 2 { : Q y ( idq [Q] @ Q { @ B { ( mk 3 ) } l } ) } {} } : !v PanicInfo r ( recover f ) } }
// q2/c
@ c13 i k → v { { : ( @ v ) f \ → v { = g_kk k : H l ( mk 1 ) ? > k 2 { : Q y ( idq [Q] @ Q { @ B { l } ( mk 3 ) } ) } {} } : !v PanicInfo r ( recover f ) } }
// o/c
@ c14 i k → v { { : ( @ v ) f \ → v { = g_kk k : H l ( mk 1 ) ? > k 2 { : ?H y ( idq [? H] @ ?H { T l } ) } {} } : !v PanicInfo r ( recover f ) } }
// b/c
@ c15 i k → v { { : ( @ v ) f \ → v { = g_kk k : H l ( mk 1 ) ? > k 2 { : B y ( idq [B] @ B { l } ) } {} } : !v PanicInfo r ( recover f ) } }
// obs/c
@ c16 i k → v { { : ( @ v ) f \ → v { = g_kk k : H l ( mk 1 ) ? > k 2 { : i y ( noq [Q] @ Q { @ B { ( mk 3 ) } l } ) } {} } : !v PanicInfo r ( recover f ) } }
// obs1/c
@ c17 i k → v { { : ( @ v ) f \ → v { = g_kk k : H l ( mk 1 ) ? > k 2 { : i y ( noq [B] @ B { l } ) } {} } : !v PanicInfo r ( recover f ) } }
// dyn/c
@ c18 i k → v { { : ( @ v ) f \ → v { = g_kk k : H l ( mk 1 ) ? > k 2 { : Q y ( dynq @ Q { @ B { ( mk 3 ) } l } ) } {} } : !v PanicInfo r ( recover f ) } }
// sk/c
@ c19 i k → v { { : ( @ v ) f \ → v { = g_kk k : H l ( mk 1 ) ? > k 2 { : i y ( sk @ Q { @ B { ( mk 3 ) } l } ) } {} } : !v PanicInfo r ( recover f ) } }
// later/c
@ c20 i k → v { { : ( @ v ) f \ → v { = g_kk k : H l ( mk 1 ) ? > k 2 { : Q y ( two20 [Q] @ Q { @ B { ( mk 3 ) } l } . ( boom k ) n ) } {} } : !v PanicInfo r ( recover f ) } }
// later1/c
@ c21 i k → v { { : ( @ v ) f \ → v { = g_kk k : H l ( mk 1 ) ? > k 2 { : B y ( two21 [B] @ B { l } . ( boom k ) n ) } {} } : !v PanicInfo r ( recover f ) } }
// latero/c
@ c22 i k → v { { : ( @ v ) f \ → v { = g_kk k : H l ( mk 1 ) ? > k 2 { : ?H y ( two22 [? H] @ ?H { T l } . ( boom k ) n ) } {} } : !v PanicInfo r ( recover f ) } }

@ main → i {
    : ~ i k 0
    ~ < k 4 {
        ( c1 k ) ( settle `q` )
        ( c2 k ) ( settle `q2` )
        ( c3 k ) ( settle `o` )
        ( c4 k ) ( settle `b` )
        ( c5 k ) ( settle `obs` )
        ( c6 k ) ( settle `obs1` )
        ( c7 k ) ( settle `dyn` )
        ( c8 k ) ( settle `sk` )
        ( c9 k ) ( settle `later` )
        ( c10 k ) ( settle `later1` )
        ( c11 k ) ( settle `latero` )
        ( c12 k ) ( settle `q/c` )
        ( c13 k ) ( settle `q2/c` )
        ( c14 k ) ( settle `o/c` )
        ( c15 k ) ( settle `b/c` )
        ( c16 k ) ( settle `obs/c` )
        ( c17 k ) ( settle `obs1/c` )
        ( c18 k ) ( settle `dyn/c` )
        ( c19 k ) ( settle `sk/c` )
        ( c20 k ) ( settle `later/c` )
        ( c21 k ) ( settle `later1/c` )
        ( c22 k ) ( settle `latero/c` )
        = k + k 1
    }
    ? != g_bad 0 { ( nurl_eprintln `probe check failed: a value was released twice, or never` ) ^ 1 } {}
    ^ 0
}
