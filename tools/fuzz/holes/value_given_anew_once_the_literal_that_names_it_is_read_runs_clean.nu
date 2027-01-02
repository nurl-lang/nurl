// value_given_anew_once_the_literal_that_names_it_is_read_runs_clean: a value named in a literal argument is assigned before the literal is made, or after its call
// The twin of the forms that are refused
// map: §7.6 | A2 | runs-clean | - | AGORA-2274: a name may be given a new value once no literal waits with the old one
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
: ~ i g_kk 0

@ rdh H x i z → i { ^ + . x n ( string_len . x s ) }

@ mkf B x → H { ^ ( mk . . x f n ) }

@ rdb B x i z → i { ^ + . . x f n ( string_len . . x f s ) }

@ rdh2 i z B x → i { ^ + . . x f n ( string_len . . x f s ) }

@ rdq Q x i z → i { ^ + . . . x b f n ( string_len . . . x b f s ) }
// rdh
@ c1 i k → v { { : ( @ v ) f \ → v { = g_kk k : ~ H l ( mk 1 ) : i y ( rdh l { = l ( mk 9 ) 1 } ) } : !v PanicInfo r ( recover f ) } }
// self
@ c2 i k → v { { : ( @ v ) f \ → v { = g_kk k : ~ H l ( mk 1 ) : B y @ B { ( mk 2 ) } = l ( mkf @ B { l } ) } : !v PanicInfo r ( recover f ) } }
// selfgo
@ c3 i k → v { { : ( @ v ) f \ → v { = g_kk k : ~ H l ( mk 1 ) : i y ( rdh { = l ( mk 9 ) l } ( rdb @ B { l } 1 ) ) } : !v PanicInfo r ( recover f ) } }
// after
@ c4 i k → v { { : ( @ v ) f \ → v { = g_kk k : ~ H l ( mk 1 ) : i y ( rdb @ B { l } 1 ) = l ( mk 9 ) { : i vv . l n ( keep vv ) } } : !v PanicInfo r ( recover f ) } }
// before
@ c5 i k → v { { : ( @ v ) f \ → v { = g_kk k : ~ H l ( mk 1 ) : i y ( rdh2 { = l ( mk 9 ) 1 } @ B { l } ) } : !v PanicInfo r ( recover f ) } }
// inner
@ c6 i k → v { { : ( @ v ) f \ → v { = g_kk k : ~ H l ( mk 1 ) : i y ( rdh2 ( rdb @ B { l } 2 ) { = l ( mk 9 ) @ B { l } } ) } : !v PanicInfo r ( recover f ) } }
// loop
@ c7 i k → v { { : ( @ v ) f \ → v { = g_kk k : ~ H l ( mk 1 ) : ~ i q 0 ~ < q 3 { : i y ( rdb @ B { l } 1 ) = l ( mk q ) = q + q 1 } } : !v PanicInfo r ( recover f ) } }
// loop2
@ c8 i k → v { { : ( @ v ) f \ → v { = g_kk k : ~ H l ( mk 1 ) : ~ i q 0 ~ < q 3 { = l ( mk q ) : i y ( rdb @ B { l } { : i w . l n w } ) = q + q 1 } } : !v PanicInfo r ( recover f ) } }
// clo2
@ c9 i k → v { { : ( @ v ) f \ → v { = g_kk k : ~ H l ( mk 1 ) : ( @ i B i ) g \ B x i z → i { ^ . . x f n } : i y ( g @ B { l } 1 ) = l ( mk 9 ) } : !v PanicInfo r ( recover f ) } }
// cond2
@ c10 i k → v { { : ( @ v ) f \ → v { = g_kk k : ~ H l ( mk 1 ) : i y ? > k 1 ( rdb @ B { l } 1 ) 0 = l ( mk 9 ) } : !v PanicInfo r ( recover f ) } }
// disc2
@ c11 i k → v { { : ( @ v ) f \ → v { = g_kk k : ~ H l ( mk 1 ) @ B { l } = l ( mk 9 ) } : !v PanicInfo r ( recover f ) } }
// disc3
@ c12 i k → v { { : ( @ v ) f \ → v { = g_kk k : ~ H l ( mk 1 ) ? > k 1 { @ B { l } } { @ B { ( mk 4 ) } } = l ( mk 9 ) } : !v PanicInfo r ( recover f ) } }
// nestret
@ c13 i k → v { { : ( @ v ) f \ → v { = g_kk k : ~ H l ( mk 1 ) : i y { ( rdq @ Q { @ B { l } ( mk 4 ) } 1 ) } = l ( mk 9 ) } : !v PanicInfo r ( recover f ) } }
// loop3
@ c14 i k → v { { : ( @ v ) f \ → v { = g_kk k : ~ H l ( mk 1 ) : ~ i q 0 ~ < q 3 { : i y ( rdq @ Q { @ B { l } ( mk 4 ) } 1 ) = l ( mk q ) = q + q 1 } } : !v PanicInfo r ( recover f ) } }

@ main → i {
    : ~ i k 0
    ~ < k 4 {
        ( c1 k ) ( settle `rdh` )
        ( c2 k ) ( settle `self` )
        ( c3 k ) ( settle `selfgo` )
        ( c4 k ) ( settle `after` )
        ( c5 k ) ( settle `before` )
        ( c6 k ) ( settle `inner` )
        ( c7 k ) ( settle `loop` )
        ( c8 k ) ( settle `loop2` )
        ( c9 k ) ( settle `clo2` )
        ( c10 k ) ( settle `cond2` )
        ( c11 k ) ( settle `disc2` )
        ( c12 k ) ( settle `disc3` )
        ( c13 k ) ( settle `nestret` )
        ( c14 k ) ( settle `loop3` )
        = k + k 1
    }
    ? != g_bad 0 { ( nurl_eprintln `probe check failed: a value was released twice, or never` ) ^ 1 } {}
    ^ 0
}
