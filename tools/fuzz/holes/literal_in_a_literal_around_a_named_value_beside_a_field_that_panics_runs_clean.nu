// literal_in_a_literal_around_a_named_value_beside_a_field_that_panics_runs_clean: a literal inside a literal names a value, and a later field panics or leaves; with and without a destructor on the inner one
// What the inner literal had was registered as its own, and the name's as well
// map: §7.2 | B | runs-clean | - | AGORA-2274: a part of a literal owns what it was given once the literal is made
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

@ two1 → P { ^ @ P { ( mk 5 ) ( mk 6 ) } }

: B { H f }
: Q { B b H h }

@ boom i k → H { ? > k 1 { ( panic `x` ) } {} ^ ( mk 9 ) }

: ~ i g_kk 0

@ noq [A] A x → i { ? == g_kk 1 { ( nurl_panic `q` ) } {} ^ 1 }

@ skk [A] sink A x → i { ? == g_kk 1 { ( nurl_panic `q` ) } {} ^ 1 }

@ two1 [A] A x i z → A { ? == g_kk 1 { ( nurl_panic `q` ) } {} ^ x }

: B2 { H f H g }
: Q2b { B2 a H b }
: QQ { Q a H b }

@ sk2 sink B x i z → i { ^ 1 }

: PS { String a i n }
: QS { PS a H b }

@ pf H p i k → i { ^ ( noq [Q] @ Q { @ B { p } ( boom k ) } ) }

@ pfo H p i k → i { ^ ( noq [Q2b] @ Q2b { @ B2 { ( mk 6 ) p } ( boom k ) } ) }

@ ps String p i k → i { ^ ( noq [QS] @ QS { @ PS { p 2 } ( boom k ) } ) }

: U { H h i z }
: QU { U a H b }

% Drop U { @ drop U u → v {} }

: UX { H h H g }

% Drop UX { @ drop UX u → v {} }

: QX { UX a H b }
: BU { U u }
: QB { BU a H b }
: UU { U a H b }

% Drop UU { @ drop UU u → v {} }

: QW { B b U a H c }
: UV { String s i z }

% Drop UV { @ drop UV u → v {} }

: QV { UV a H b }

@ two2 → P { ^ @ P { ( mk 5 ) ( mk 6 ) } }

@ two2 [A] A x i z → A { ? == g_kk 1 { ( nurl_panic `q` ) } {} ^ x }

@ two3 → P { ^ @ P { ( mk 5 ) ( mk 6 ) } }

@ two3 [A] A x i z → A { ? == g_kk 1 { ( nurl_panic `q` ) } {} ^ x }

@ two4 → P { ^ @ P { ( mk 5 ) ( mk 6 ) } }

@ two4 [A] A x i z → A { ? == g_kk 1 { ( nurl_panic `q` ) } {} ^ x }

@ two5 → P { ^ @ P { ( mk 5 ) ( mk 6 ) } }

@ two5 [A] A x i z → A { ? == g_kk 1 { ( nurl_panic `q` ) } {} ^ x }

@ two6 → P { ^ @ P { ( mk 5 ) ( mk 6 ) } }

@ two6 [A] A x i z → A { ? == g_kk 1 { ( nurl_panic `q` ) } {} ^ x }

@ two7 → P { ^ @ P { ( mk 5 ) ( mk 6 ) } }

@ two7 [A] A x i z → A { ? == g_kk 1 { ( nurl_panic `q` ) } {} ^ x }

@ two8 → P { ^ @ P { ( mk 5 ) ( mk 6 ) } }

@ two8 [A] A x i z → A { ? == g_kk 1 { ( nurl_panic `q` ) } {} ^ x }

@ two9 → P { ^ @ P { ( mk 5 ) ( mk 6 ) } }

@ two9 [A] A x i z → A { ? == g_kk 1 { ( nurl_panic `q` ) } {} ^ x }

@ two32 → P { ^ @ P { ( mk 5 ) ( mk 6 ) } }

@ two32 [A] A x i z → A { ? == g_kk 1 { ( nurl_panic `q` ) } {} ^ x }

@ two36 → P { ^ @ P { ( mk 5 ) ( mk 6 ) } }

@ two36 [A] A x i z → A { ? == g_kk 1 { ( nurl_panic `q` ) } {} ^ x }

@ two42 → P { ^ @ P { ( mk 5 ) ( mk 6 ) } }

@ two42 [A] A x i z → A { ? == g_kk 1 { ( nurl_panic `q` ) } {} ^ x }

@ two43 → P { ^ @ P { ( mk 5 ) ( mk 6 ) } }

@ two43 [A] A x i z → A { ? == g_kk 1 { ( nurl_panic `q` ) } {} ^ x }

@ two44 → P { ^ @ P { ( mk 5 ) ( mk 6 ) } }

@ two44 [A] A x i z → A { ? == g_kk 1 { ( nurl_panic `q` ) } {} ^ x }

@ two45 → P { ^ @ P { ( mk 5 ) ( mk 6 ) } }

@ two45 [A] A x i z → A { ? == g_kk 1 { ( nurl_panic `q` ) } {} ^ x }

@ two46 → P { ^ @ P { ( mk 5 ) ( mk 6 ) } }

@ two46 [A] A x i z → A { ? == g_kk 1 { ( nurl_panic `q` ) } {} ^ x }

@ two47 → P { ^ @ P { ( mk 5 ) ( mk 6 ) } }

@ two47 [A] A x i z → A { ? == g_kk 1 { ( nurl_panic `q` ) } {} ^ x }

@ two61 → P { ^ @ P { ( mk 5 ) ( mk 6 ) } }

@ two61 [A] A x i z → A { ? == g_kk 1 { ( nurl_panic `q` ) } {} ^ x }
// nf/goes
@ c1 i k → v { { : ( @ v ) f \ → v { = g_kk k : H l ( mk 1 ) : Q y ( two1 [Q] @ Q { @ B { l } ( boom k ) } 1 ) } : !v PanicInfo r ( recover f ) } }
// own+nf/goes
@ c2 i k → v { { : ( @ v ) f \ → v { = g_kk k : H l ( mk 1 ) : Q2b y ( two2 [Q2b] @ Q2b { @ B2 { l ( mk 4 ) } ( boom k ) } 1 ) } : !v PanicInfo r ( recover f ) } }
// own2/goes
@ c3 i k → v { { : ( @ v ) f \ → v { = g_kk k : H l ( mk 1 ) : Q2b y ( two3 [Q2b] @ Q2b { @ B2 { ( mk 4 ) l } ( boom k ) } 1 ) } : !v PanicInfo r ( recover f ) } }
// in/goes
@ c4 i k → v { { : ( @ v ) f \ → v { = g_kk k : H l ( mk 1 ) : Q2b y ( two4 [Q2b] @ Q2b { @ B2 { l ( boom k ) } ( mk 4 ) } 1 ) } : !v PanicInfo r ( recover f ) } }
// deep/goes
@ c5 i k → v { { : ( @ v ) f \ → v { = g_kk k : H l ( mk 1 ) : QQ y ( two5 [QQ] @ QQ { @ Q { @ B { l } ( mk 5 ) } ( boom k ) } 1 ) } : !v PanicInfo r ( recover f ) } }
// deep2/goes
@ c6 i k → v { { : ( @ v ) f \ → v { = g_kk k : H l ( mk 1 ) : QQ y ( two6 [QQ] @ QQ { @ Q { @ B { l } ( boom k ) } ( mk 5 ) } 1 ) } : !v PanicInfo r ( recover f ) } }
// flat/goes
@ c7 i k → v { { : ( @ v ) f \ → v { = g_kk k : H l ( mk 1 ) : B2 y ( two7 [B2] @ B2 { l ( boom k ) } 1 ) } : !v PanicInfo r ( recover f ) } }
// last/goes
@ c8 i k → v { { : ( @ v ) f \ → v { = g_kk k : H l ( mk 1 ) : Q2b y ( two8 [Q2b] @ Q2b { @ B2 { ( mk 4 ) ( boom k ) } l } 1 ) } : !v PanicInfo r ( recover f ) } }
// opt/goes
@ c9 i k → v { { : ( @ v ) f \ → v { = g_kk k : H l ( mk 1 ) : ?Q y ( two9 [? Q] @ ?Q { T @ Q { @ B { l } ( boom k ) } } 1 ) } : !v PanicInfo r ( recover f ) } }
// nf/obs
@ c10 i k → v { { : ( @ v ) f \ → v { = g_kk k : H l ( mk 1 ) : i y ( noq [Q] @ Q { @ B { l } ( boom k ) } ) } : !v PanicInfo r ( recover f ) } }
// own+nf/obs
@ c11 i k → v { { : ( @ v ) f \ → v { = g_kk k : H l ( mk 1 ) : i y ( noq [Q2b] @ Q2b { @ B2 { l ( mk 4 ) } ( boom k ) } ) } : !v PanicInfo r ( recover f ) } }
// own2/obs
@ c12 i k → v { { : ( @ v ) f \ → v { = g_kk k : H l ( mk 1 ) : i y ( noq [Q2b] @ Q2b { @ B2 { ( mk 4 ) l } ( boom k ) } ) } : !v PanicInfo r ( recover f ) } }
// in/obs
@ c13 i k → v { { : ( @ v ) f \ → v { = g_kk k : H l ( mk 1 ) : i y ( noq [Q2b] @ Q2b { @ B2 { l ( boom k ) } ( mk 4 ) } ) } : !v PanicInfo r ( recover f ) } }
// deep/obs
@ c14 i k → v { { : ( @ v ) f \ → v { = g_kk k : H l ( mk 1 ) : i y ( noq [QQ] @ QQ { @ Q { @ B { l } ( mk 5 ) } ( boom k ) } ) } : !v PanicInfo r ( recover f ) } }
// deep2/obs
@ c15 i k → v { { : ( @ v ) f \ → v { = g_kk k : H l ( mk 1 ) : i y ( noq [QQ] @ QQ { @ Q { @ B { l } ( boom k ) } ( mk 5 ) } ) } : !v PanicInfo r ( recover f ) } }
// flat/obs
@ c16 i k → v { { : ( @ v ) f \ → v { = g_kk k : H l ( mk 1 ) : i y ( noq [B2] @ B2 { l ( boom k ) } ) } : !v PanicInfo r ( recover f ) } }
// last/obs
@ c17 i k → v { { : ( @ v ) f \ → v { = g_kk k : H l ( mk 1 ) : i y ( noq [Q2b] @ Q2b { @ B2 { ( mk 4 ) ( boom k ) } l } ) } : !v PanicInfo r ( recover f ) } }
// opt/obs
@ c18 i k → v { { : ( @ v ) f \ → v { = g_kk k : H l ( mk 1 ) : i y ( noq [? Q] @ ?Q { T @ Q { @ B { l } ( boom k ) } } ) } : !v PanicInfo r ( recover f ) } }
// nf/sink
@ c19 i k → v { { : ( @ v ) f \ → v { = g_kk k : H l ( mk 1 ) : i y ( skk [Q] @ Q { @ B { l } ( boom k ) } ) } : !v PanicInfo r ( recover f ) } }
// own+nf/sink
@ c20 i k → v { { : ( @ v ) f \ → v { = g_kk k : H l ( mk 1 ) : i y ( skk [Q2b] @ Q2b { @ B2 { l ( mk 4 ) } ( boom k ) } ) } : !v PanicInfo r ( recover f ) } }
// own2/sink
@ c21 i k → v { { : ( @ v ) f \ → v { = g_kk k : H l ( mk 1 ) : i y ( skk [Q2b] @ Q2b { @ B2 { ( mk 4 ) l } ( boom k ) } ) } : !v PanicInfo r ( recover f ) } }
// in/sink
@ c22 i k → v { { : ( @ v ) f \ → v { = g_kk k : H l ( mk 1 ) : i y ( skk [Q2b] @ Q2b { @ B2 { l ( boom k ) } ( mk 4 ) } ) } : !v PanicInfo r ( recover f ) } }
// deep/sink
@ c23 i k → v { { : ( @ v ) f \ → v { = g_kk k : H l ( mk 1 ) : i y ( skk [QQ] @ QQ { @ Q { @ B { l } ( mk 5 ) } ( boom k ) } ) } : !v PanicInfo r ( recover f ) } }
// deep2/sink
@ c24 i k → v { { : ( @ v ) f \ → v { = g_kk k : H l ( mk 1 ) : i y ( skk [QQ] @ QQ { @ Q { @ B { l } ( boom k ) } ( mk 5 ) } ) } : !v PanicInfo r ( recover f ) } }
// flat/sink
@ c25 i k → v { { : ( @ v ) f \ → v { = g_kk k : H l ( mk 1 ) : i y ( skk [B2] @ B2 { l ( boom k ) } ) } : !v PanicInfo r ( recover f ) } }
// last/sink
@ c26 i k → v { { : ( @ v ) f \ → v { = g_kk k : H l ( mk 1 ) : i y ( skk [Q2b] @ Q2b { @ B2 { ( mk 4 ) ( boom k ) } l } ) } : !v PanicInfo r ( recover f ) } }
// opt/sink
@ c27 i k → v { { : ( @ v ) f \ → v { = g_kk k : H l ( mk 1 ) : i y ( skk [? Q] @ ?Q { T @ Q { @ B { l } ( boom k ) } } ) } : !v PanicInfo r ( recover f ) } }
// par/obs
@ c28 i k → v { { : ( @ v ) f \ → v { = g_kk k : H l ( mk 1 ) : i y ( pf l k ) } : !v PanicInfo r ( recover f ) } }
// paro/obs
@ c29 i k → v { { : ( @ v ) f \ → v { = g_kk k : H l ( mk 1 ) : i y ( pfo l k ) } : !v PanicInfo r ( recover f ) } }
// parS/obs
@ c30 i k → v { { : ( @ v ) f \ → v { = g_kk k : String l ( string_from `a long long long long text` ) : i y ( ps l k ) } : !v PanicInfo r ( recover f ) } }
// str/obs
@ c31 i k → v { { : ( @ v ) f \ → v { = g_kk k : String l ( string_from `a long long long long text` ) : i y ( noq [QS] @ QS { @ PS { l 2 } ( boom k ) } ) } : !v PanicInfo r ( recover f ) } }
// str/goes
@ c32 i k → v { { : ( @ v ) f \ → v { = g_kk k : String l ( string_from `a long long long long text` ) : QS y ( two32 [QS] @ QS { @ PS { l 2 } ( boom k ) } 1 ) } : !v PanicInfo r ( recover f ) } }
// ud/obs
@ c33 i k → v { { : ( @ v ) f \ → v { = g_kk k : H l ( mk 1 ) : i y ( noq [QU] @ QU { @ U { l 2 } ( boom k ) } ) } : !v PanicInfo r ( recover f ) } }
// ud2/obs
@ c34 i k → v { { : ( @ v ) f \ → v { = g_kk k : H l ( mk 1 ) : i y ( noq [QW] @ QW { @ B { l } @ U { ( mk 3 ) 2 } ( boom k ) } ) } : !v PanicInfo r ( recover f ) } }
// uds/obs
@ c35 i k → v { { : ( @ v ) f \ → v { = g_kk k : String l ( string_from `a long long long long text` ) : i y ( noq [QV] @ QV { @ UV { l 2 } ( boom k ) } ) } : !v PanicInfo r ( recover f ) } }
// ud/goes
@ c36 i k → v { { : ( @ v ) f \ → v { = g_kk k : H l ( mk 1 ) : QU y ( two36 [QU] @ QU { @ U { l 2 } ( boom k ) } 1 ) } : !v PanicInfo r ( recover f ) } }
// udc/obs
@ c37 i k → v { { : ( @ v ) f \ → v { = g_kk k : H l ( mk 1 ) : i y ( noq [QU] @ QU { @ U { ( mk 3 ) 2 } ( boom k ) } ) } : !v PanicInfo r ( recover f ) } }
// ud/sink
@ c38 i k → v { { : ( @ v ) f \ → v { = g_kk k : H l ( mk 1 ) : i y ( skk [QU] @ QU { @ U { l 2 } ( boom k ) } ) } : !v PanicInfo r ( recover f ) } }
// str/sink
@ c39 i k → v { { : ( @ v ) f \ → v { = g_kk k : String l ( string_from `a long long long long text` ) : i y ( skk [QS] @ QS { @ PS { l 2 } ( boom k ) } ) } : !v PanicInfo r ( recover f ) } }
// exit/sink
@ c40 i k → v { { : ( @ v ) f \ → v { = g_kk k : H l ( mk 1 ) : i y ( skk [Q] @ Q { @ B { l } ? > k 1 { ^ } ( mk 5 ) } ) } : !v PanicInfo r ( recover f ) } }
// arg2/sink
@ c41 i k → v { { : ( @ v ) f \ → v { = g_kk k : H l ( mk 1 ) : i y ( sk2 @ B { l } . ( boom k ) n ) } : !v PanicInfo r ( recover f ) } }
// ud3/goes
@ c42 i k → v { { : ( @ v ) f \ → v { = g_kk k : H l ( mk 1 ) : UX y ( two42 [UX] @ UX { l ( boom k ) } 1 ) } : !v PanicInfo r ( recover f ) } }
// ud4/goes
@ c43 i k → v { { : ( @ v ) f \ → v { = g_kk k : H l ( mk 1 ) : QX y ( two43 [QX] @ QX { @ UX { l ( mk 6 ) } ( boom k ) } 1 ) } : !v PanicInfo r ( recover f ) } }
// ud5/goes
@ c44 i k → v { { : ( @ v ) f \ → v { = g_kk k : H l ( mk 1 ) : QX y ( two44 [QX] @ QX { @ UX { ( mk 6 ) l } ( boom k ) } 1 ) } : !v PanicInfo r ( recover f ) } }
// ud6/goes
@ c45 i k → v { { : ( @ v ) f \ → v { = g_kk k : H l ( mk 1 ) : QX y ( two45 [QX] @ QX { @ UX { l ( boom k ) } ( mk 6 ) } 1 ) } : !v PanicInfo r ( recover f ) } }
// ud7/goes
@ c46 i k → v { { : ( @ v ) f \ → v { = g_kk k : H l ( mk 1 ) : QB y ( two46 [QB] @ QB { @ BU { @ U { l 2 } } ( boom k ) } 1 ) } : !v PanicInfo r ( recover f ) } }
// ud8/goes
@ c47 i k → v { { : ( @ v ) f \ → v { = g_kk k : H l ( mk 1 ) : UU y ( two47 [UU] @ UU { @ U { l 2 } ( boom k ) } 1 ) } : !v PanicInfo r ( recover f ) } }
// ud3/obs
@ c48 i k → v { { : ( @ v ) f \ → v { = g_kk k : H l ( mk 1 ) : i y ( noq [UX] @ UX { l ( boom k ) } ) } : !v PanicInfo r ( recover f ) } }
// ud4/obs
@ c49 i k → v { { : ( @ v ) f \ → v { = g_kk k : H l ( mk 1 ) : i y ( noq [QX] @ QX { @ UX { l ( mk 6 ) } ( boom k ) } ) } : !v PanicInfo r ( recover f ) } }
// ud5/obs
@ c50 i k → v { { : ( @ v ) f \ → v { = g_kk k : H l ( mk 1 ) : i y ( noq [QX] @ QX { @ UX { ( mk 6 ) l } ( boom k ) } ) } : !v PanicInfo r ( recover f ) } }
// ud6/obs
@ c51 i k → v { { : ( @ v ) f \ → v { = g_kk k : H l ( mk 1 ) : i y ( noq [QX] @ QX { @ UX { l ( boom k ) } ( mk 6 ) } ) } : !v PanicInfo r ( recover f ) } }
// ud7/obs
@ c52 i k → v { { : ( @ v ) f \ → v { = g_kk k : H l ( mk 1 ) : i y ( noq [QB] @ QB { @ BU { @ U { l 2 } } ( boom k ) } ) } : !v PanicInfo r ( recover f ) } }
// ud8/obs
@ c53 i k → v { { : ( @ v ) f \ → v { = g_kk k : H l ( mk 1 ) : i y ( noq [UU] @ UU { @ U { l 2 } ( boom k ) } ) } : !v PanicInfo r ( recover f ) } }
// ud3/sink
@ c54 i k → v { { : ( @ v ) f \ → v { = g_kk k : H l ( mk 1 ) : i y ( skk [UX] @ UX { l ( boom k ) } ) } : !v PanicInfo r ( recover f ) } }
// ud4/sink
@ c55 i k → v { { : ( @ v ) f \ → v { = g_kk k : H l ( mk 1 ) : i y ( skk [QX] @ QX { @ UX { l ( mk 6 ) } ( boom k ) } ) } : !v PanicInfo r ( recover f ) } }
// ud5/sink
@ c56 i k → v { { : ( @ v ) f \ → v { = g_kk k : H l ( mk 1 ) : i y ( skk [QX] @ QX { @ UX { ( mk 6 ) l } ( boom k ) } ) } : !v PanicInfo r ( recover f ) } }
// ud6/sink
@ c57 i k → v { { : ( @ v ) f \ → v { = g_kk k : H l ( mk 1 ) : i y ( skk [QX] @ QX { @ UX { l ( boom k ) } ( mk 6 ) } ) } : !v PanicInfo r ( recover f ) } }
// ud7/sink
@ c58 i k → v { { : ( @ v ) f \ → v { = g_kk k : H l ( mk 1 ) : i y ( skk [QB] @ QB { @ BU { @ U { l 2 } } ( boom k ) } ) } : !v PanicInfo r ( recover f ) } }
// ud8/sink
@ c59 i k → v { { : ( @ v ) f \ → v { = g_kk k : H l ( mk 1 ) : i y ( skk [UU] @ UU { @ U { l 2 } ( boom k ) } ) } : !v PanicInfo r ( recover f ) } }
// exit/obs
@ c60 i k → v { { : ( @ v ) f \ → v { = g_kk k : H l ( mk 1 ) : i y ( noq [Q] @ Q { @ B { l } ? > k 1 { ^ } ( mk 5 ) } ) } : !v PanicInfo r ( recover f ) } }
// exit/goes
@ c61 i k → v { { : ( @ v ) f \ → v { = g_kk k : H l ( mk 1 ) : Q y ( two61 [Q] @ Q { @ B { l } ? > k 1 { ^ } ( mk 5 ) } 1 ) } : !v PanicInfo r ( recover f ) } }

@ main → i {
    : ~ i k 0
    ~ < k 4 {
        ( c1 k ) ( settle `nf/goes` )
        ( c2 k ) ( settle `own+nf/goes` )
        ( c3 k ) ( settle `own2/goes` )
        ( c4 k ) ( settle `in/goes` )
        ( c5 k ) ( settle `deep/goes` )
        ( c6 k ) ( settle `deep2/goes` )
        ( c7 k ) ( settle `flat/goes` )
        ( c8 k ) ( settle `last/goes` )
        ( c9 k ) ( settle `opt/goes` )
        ( c10 k ) ( settle `nf/obs` )
        ( c11 k ) ( settle `own+nf/obs` )
        ( c12 k ) ( settle `own2/obs` )
        ( c13 k ) ( settle `in/obs` )
        ( c14 k ) ( settle `deep/obs` )
        ( c15 k ) ( settle `deep2/obs` )
        ( c16 k ) ( settle `flat/obs` )
        ( c17 k ) ( settle `last/obs` )
        ( c18 k ) ( settle `opt/obs` )
        ( c19 k ) ( settle `nf/sink` )
        ( c20 k ) ( settle `own+nf/sink` )
        ( c21 k ) ( settle `own2/sink` )
        ( c22 k ) ( settle `in/sink` )
        ( c23 k ) ( settle `deep/sink` )
        ( c24 k ) ( settle `deep2/sink` )
        ( c25 k ) ( settle `flat/sink` )
        ( c26 k ) ( settle `last/sink` )
        ( c27 k ) ( settle `opt/sink` )
        ( c28 k ) ( settle `par/obs` )
        ( c29 k ) ( settle `paro/obs` )
        ( c30 k ) ( settle `parS/obs` )
        ( c31 k ) ( settle `str/obs` )
        ( c32 k ) ( settle `str/goes` )
        ( c33 k ) ( settle `ud/obs` )
        ( c34 k ) ( settle `ud2/obs` )
        ( c35 k ) ( settle `uds/obs` )
        ( c36 k ) ( settle `ud/goes` )
        ( c37 k ) ( settle `udc/obs` )
        ( c38 k ) ( settle `ud/sink` )
        ( c39 k ) ( settle `str/sink` )
        ( c40 k ) ( settle `exit/sink` )
        ( c41 k ) ( settle `arg2/sink` )
        ( c42 k ) ( settle `ud3/goes` )
        ( c43 k ) ( settle `ud4/goes` )
        ( c44 k ) ( settle `ud5/goes` )
        ( c45 k ) ( settle `ud6/goes` )
        ( c46 k ) ( settle `ud7/goes` )
        ( c47 k ) ( settle `ud8/goes` )
        ( c48 k ) ( settle `ud3/obs` )
        ( c49 k ) ( settle `ud4/obs` )
        ( c50 k ) ( settle `ud5/obs` )
        ( c51 k ) ( settle `ud6/obs` )
        ( c52 k ) ( settle `ud7/obs` )
        ( c53 k ) ( settle `ud8/obs` )
        ( c54 k ) ( settle `ud3/sink` )
        ( c55 k ) ( settle `ud4/sink` )
        ( c56 k ) ( settle `ud5/sink` )
        ( c57 k ) ( settle `ud6/sink` )
        ( c58 k ) ( settle `ud7/sink` )
        ( c59 k ) ( settle `ud8/sink` )
        ( c60 k ) ( settle `exit/obs` )
        ( c61 k ) ( settle `exit/goes` )
        = k + k 1
    }
    ? != g_bad 0 { ( nurl_eprintln `probe check failed: a value was released twice, or never` ) ^ 1 } {}
    ^ 0
}
