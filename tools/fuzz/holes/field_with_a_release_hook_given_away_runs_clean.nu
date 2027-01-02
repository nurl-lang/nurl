// field_with_a_release_hook_given_away_runs_clean: a field whose type has `T_drop` and `T_clone` is handed back, given to a `sink`, bound, matched out or read out of a call's result
// The hook ran on what was left where the field had been: zeros
// map: §7.6 | A2 | runs-clean | - | AGORA-2274: a field taken out is no value any more, and no hook runs on it
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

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

: K { String tag i n i bit }

@ K_drop sink K k → v { ( over . k bit ) ( string_free . k tag ) }

@ K_clone K k → K { ^ @ K { ( string_from `a copy that is long enough` ) . k n ( born ) } }

@ mk i n → K { ^ @ K { ( string_from `a text that is long enough` ) n ( born ) } }

@ eat sink K k → i { ^ . k n }

@ rd K k → i { ^ + . k n ( string_len . k tag ) }

: J { K k i z }
: J2 { K a K b }
: O { J j String s }

@ mj → J { ^ @ J { ( mk 3 ) 4 } }

@ mj2 → J2 { ^ @ J2 { ( mk 3 ) ( mk 4 ) } }

@ f1 sink J a → K { ^ . a k }

@ f2 → K { : J a ( mj ) ^ . a k }

@ f3 → K { : J2 a ( mj2 ) ^ . a b }

@ f4 → K { : O o @ O { ( mj ) ( string_from `zz` ) } ^ . . o j k }

@ f5 → ?K { : J a ( mj ) ^ @ ?K { T . a k } }

@ f6 → J { : J a ( mj ) ^ @ J { . a k 9 } }

@ f7 i c → K { : J a ( mj ) ^ ? > c 0 . a k ( mk 8 ) }

@ f8 → i { : J a ( mj ) ^ ( eat . a k ) }

@ f9 → i { : ~ J a ( mj ) ( eat . a k ) ^ . a z }

@ f10 → i { : J a ( mj ) : K x . a k ^ ( rd x ) }

@ f11 → K { : J a ( mj ) : K x . a k ^ x }

@ f12 → i { : J a ( mj ) : J b @ J { . a k 1 } ^ ( rd . b k ) }

@ f13 → i { : J a ( mj ) : ~ K x ( mk 7 ) = x . a k ^ ( rd x ) }

@ f14 → K { ^ . ( mj ) k }

@ f15 → i { : K x . ( mj ) k ^ ( rd x ) }

@ f16 → i { : J a ( mj ) : ~ ( Vec K ) v ( vec_new [K] ) ( vec_push [K] v . a k ) ^ ( vec_len [K] v ) }

@ f17 → K { : ?J o @ ?J { T ( mj ) } ?? o { T j → { ^ . j k } F → { ^ ( mk 8 ) } } }

@ f18 → K { ?? @ ?J { T ( mj ) } { T j → { ^ . j k } F → { ^ ( mk 8 ) } } }

@ f19 → i { : J a ( mj ) : K x . a k : ( @ i ) g \ → i { ^ ( rd x ) } ^ ( g ) }

@ f20 inout J a → K { ^ . a k }

@ f21 → i { : ~ ( Vec K ) v ( vec_new [K] ) ( vec_push [K] v ( mk 1 ) ) ( vec_push [K] v ( mk 2 ) ) ?? ( vec_pop [K] v ) { T x → ( rd x ) F → 0 } }

@ f22 → J { : O o @ O { ( mj ) ( string_from `zz` ) } ^ . o j }

@ ej sink J j → i { ^ . j z }

@ f23 → i { : O o @ O { ( mj ) ( string_from `zz` ) } ^ ( ej . o j ) }

@ mo → O { ^ @ O { ( mj ) ( string_from `zz` ) } }

@ f24 → J { ^ . ( mo ) j }

@ f25 → K { ^ . . ( mo ) j k }

: OF { ? K k i z }

@ f26 → ?K { : OF a @ OF { @ ?K { T ( mk 3 ) } 4 } ^ . a k }

@ e2 sink K a sink K b → i { ^ . a n }

@ f27 → i { : J2 a ( mj2 ) ^ ( e2 . a a . a b ) }

@ f28 → i { : ~ i s 0 : ~ i k 0 ~ < k 3 { : J a ( mj ) = s + s ( eat . a k ) = k + k 1 } ^ s }

@ f29 → i { : ~ J a ( mj ) = . a k ( mk 6 ) ^ ( rd . a k ) }
// ret-sink
@ c1 i k → v { : K y ( f1 ( mj ) ) ( keep ( rd y ) ) }
// ret-local
@ c2 i k → v { : K y ( f2 ) ( keep ( rd y ) ) }
// ret-two
@ c3 i k → v { : K y ( f3 ) ( keep ( rd y ) ) }
// ret-deep
@ c4 i k → v { : K y ( f4 ) ( keep ( rd y ) ) }
// ret-opt
@ c5 i k → v { : ?K y ( f5 ) ( keep ?? y { T x → ( rd x ) F → 0 } ) }
// ret-lit
@ c6 i k → v { : J y ( f6 ) ( keep ( rd . y k ) ) }
// ret-cond
@ c7 i k → v { : K y ( f7 k ) ( keep ( rd y ) ) }
// eat
@ c8 i k → v { : i y ( f8 ) ( keep y ) }
// eat-stmt
@ c9 i k → v { : i y ( f9 ) ( keep y ) }
// bind
@ c10 i k → v { : i y ( f10 ) ( keep y ) }
// bind-ret
@ c11 i k → v { : K y ( f11 ) ( keep ( rd y ) ) }
// lit
@ c12 i k → v { : i y ( f12 ) ( keep y ) }
// asg
@ c13 i k → v { : i y ( f13 ) ( keep y ) }
// call-fld
@ c14 i k → v { : K y ( f14 ) ( keep ( rd y ) ) }
// call-bind
@ c15 i k → v { : i y ( f15 ) ( keep y ) }
// push
@ c16 i k → v { : i y ( f16 ) ( keep y ) }
// match
@ c17 i k → v { : K y ( f17 ) ( keep ( rd y ) ) }
// match2
@ c18 i k → v { : K y ( f18 ) ( keep ( rd y ) ) }
// clo
@ c19 i k → v { : i y ( f19 ) ( keep y ) }
// inout
@ c20 i k → v { : ~ J l ( mj ) : K y ( f20 l ) ( keep + ( rd y ) ( rd . l k ) ) }
// vecpop
@ c21 i k → v { : i y ( f21 ) ( keep y ) }
// nst-ret
@ c22 i k → v { : J y ( f22 ) ( keep ( rd . y k ) ) }
// nst-eat
@ c23 i k → v { : i y ( f23 ) ( keep y ) }
// nst-call
@ c24 i k → v { : J y ( f24 ) ( keep ( rd . y k ) ) }
// nst-deep
@ c25 i k → v { : K y ( f25 ) ( keep ( rd y ) ) }
// optf
@ c26 i k → v { : ?K y ( f26 ) ( keep ?? y { T x → ( rd x ) F → 0 } ) }
// eat2
@ c27 i k → v { : i y ( f27 ) ( keep y ) }
// while
@ c28 i k → v { : i y ( f28 ) ( keep y ) }
// take
@ c29 i k → v { : i y ( f29 ) ( keep y ) }

@ main → i {
    : ~ i k 0
    ~ < k 4 {
        ? < k 3 { ( c1 k ) ( settle `ret-sink` ) } {}
        ? < k 3 { ( c2 k ) ( settle `ret-local` ) } {}
        ? < k 3 { ( c3 k ) ( settle `ret-two` ) } {}
        ? < k 3 { ( c4 k ) ( settle `ret-deep` ) } {}
        ? < k 3 { ( c5 k ) ( settle `ret-opt` ) } {}
        ? < k 3 { ( c6 k ) ( settle `ret-lit` ) } {}
        ? < k 3 { ( c7 k ) ( settle `ret-cond` ) } {}
        ? < k 3 { ( c8 k ) ( settle `eat` ) } {}
        ? < k 3 { ( c9 k ) ( settle `eat-stmt` ) } {}
        ? < k 3 { ( c10 k ) ( settle `bind` ) } {}
        ? < k 3 { ( c11 k ) ( settle `bind-ret` ) } {}
        ? < k 3 { ( c12 k ) ( settle `lit` ) } {}
        ? < k 3 { ( c13 k ) ( settle `asg` ) } {}
        ? < k 3 { ( c14 k ) ( settle `call-fld` ) } {}
        ? < k 3 { ( c15 k ) ( settle `call-bind` ) } {}
        ? < k 3 { ( c16 k ) ( settle `push` ) } {}
        ? < k 3 { ( c17 k ) ( settle `match` ) } {}
        ? < k 3 { ( c18 k ) ( settle `match2` ) } {}
        ? < k 3 { ( c19 k ) ( settle `clo` ) } {}
        ? < k 3 { ( c20 k ) ( settle `inout` ) } {}
        ? < k 3 { ( c21 k ) ( settle `vecpop` ) } {}
        ? < k 3 { ( c22 k ) ( settle `nst-ret` ) } {}
        ? < k 3 { ( c23 k ) ( settle `nst-eat` ) } {}
        ? < k 3 { ( c24 k ) ( settle `nst-call` ) } {}
        ? < k 3 { ( c25 k ) ( settle `nst-deep` ) } {}
        ? < k 3 { ( c26 k ) ( settle `optf` ) } {}
        ? < k 3 { ( c27 k ) ( settle `eat2` ) } {}
        ? < k 3 { ( c28 k ) ( settle `while` ) } {}
        ? < k 3 { ( c29 k ) ( settle `take` ) } {}
        = k + k 1
    }
    ? != g_bad 0 { ( nurl_eprintln `probe check failed: a value was released twice, or never` ) ^ 1 } {}
    ^ 0
}
