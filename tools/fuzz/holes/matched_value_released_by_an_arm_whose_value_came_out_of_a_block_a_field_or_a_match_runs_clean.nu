// matched_value_released_by_an_arm_whose_value_came_out_of_a_block_a_field_or_a_match_runs_clean: an arm whose value came through a block of its own, a field of a literal, a match in it or a name given in a loop
// What the value was made of was forgotten where a name ended, and what the arm had matched was released by no one
// map: §7.6 | A2 | runs-clean | - | AGORA-2274: what an arm bound ends with it where its value comes from outside, whatever it came through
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

@ id [A] A x → A { ^ x }

: B { H f }
: ~ i g_kk 0

@ f1 H p i k → H { ^ ?? @ ?B { T @ B { ( mk 3 ) } } { T w → { : H y ? > k 1 { : H v ( id [H] p ) v } p y } F → p } }

@ f2 H p i k → H { ^ ?? @ ?B { T @ B { ( mk 3 ) } } { T w → { : H y ? > k 1 { : H v ( id [H] p ) v } p y } F → p } }

@ f3 H p i k → H { ^ ?? @ ?B { T @ B { ( mk 3 ) } } { T w → { : ?H o ( id [? H] @ ?H { T p } ) ?? o { T h → h F → p } } F → p } }

@ f4 H p i k → H { ^ ?? @ ?B { T @ B { ( mk 3 ) } } { T w → { : ?H o ( id [? H] @ ?H { T p } ) ?? o { T h → h F → p } } F → p } }

: Pr [A] { A a H h }

@ f5 H p i k → H { ^ ?? @ ?B { T @ B { ( mk 3 ) } } { T w → { : ( Pr i ) o ( id [( Pr i )] @ ( Pr i ) { 3 p } ) : H h . o h ( id [H] h ) } F → p } }

@ f6 H p i k → H { ^ ?? @ ?B { T @ B { ( mk 3 ) } } { T w → { : ( Pr i ) o ( id [( Pr i )] @ ( Pr i ) { 3 p } ) ( id [H] . o h ) } F → p } }

@ f7 H p i k → H { ^ ?? @ ?B { T @ B { ( mk 3 ) } } { T w → { : B o ( id [B] @ B { p } ) : H h . o f ( id [H] h ) } F → p } }

@ f8 H p i k → H { ^ ?? @ ?B { T @ B { ( mk 3 ) } } { T w → { : ~ H y p : ~ i q 0 ~ < q 3 { : H x ( id [H] y ) = y x = q + q 1 } y } F → p } }

@ f9 H p i k → H { ^ ?? @ ?B { T @ B { ( mk 3 ) } } { T w → { : ~ H y p : ~ i q 0 ~ < q 3 { : H x ( id [H] y ) = y x = q + q 1 } y } F → p } }

@ f10 H p i k → H { ^ ?? @ ?B { T @ B { ( mk 3 ) } } { T w → { : H y ? > k 1 { : H p ( mk 8 ) p } p y } F → p } }

@ f11 H p i k → H { ^ ?? @ ?B { T @ B { ( mk 3 ) } } { T w → { : H y ? > k 1 { : H p ( mk 8 ) p } p y } F → p } }

@ f12 H p i k → H { ^ ?? @ ?B { T @ B { ( mk 3 ) } } { T w → { : H y { : H v ( id [H] p ) { : H w ( id [H] v ) w } } y } F → p } }

@ f13 H p i k → H { ^ ?? @ ?B { T @ B { ( mk 3 ) } } { T w → { : H y { : H v ( id [H] p ) { : H w ( id [H] v ) w } } y } F → p } }

@ f14 H p i k → H { ^ ?? @ ?B { T @ B { ( mk 3 ) } } { T w → { : B o { : B v ( id [B] @ B { p } ) v } : H h . o f h } F → p } }

@ f15 H p i k → H { ^ ?? @ ?B { T @ B { ( mk 3 ) } } { T w → { : B o ( id [B] @ B { p } ) . o f } F → p } }

@ f16 H p i k → H { ^ ?? @ ?B { T @ B { ( mk 3 ) } } { T w → { : B o ( id [B] @ B { p } ) ( id [H] . o f ) } F → p } }

@ f17 H p i k → H { ^ ?? @ ?B { T @ B { ( mk 3 ) } } { T w → { : H h ?? ( id [? H] @ ?H { T p } ) { T q → q F → p } h } F → p } }

@ f18 H p i k → H { ^ ?? @ ?B { T @ B { ( mk 3 ) } } { T w → { : H h ?? ( id [? H] @ ?H { T p } ) { T q → q F → p } h } F → p } }

@ f19 H p i k → H { ^ ?? @ ?B { T @ B { ( mk 3 ) } } { T w → { : ?H o @ ?H { T ( mk 8 ) } : H h ?? o { T q → q F → p } h } F → p } }

@ f20 H p i k → H { ^ ?? @ ?B { T @ B { ( mk 3 ) } } { T w → { : ?H o @ ?H { T ( mk 8 ) } : H h ?? o { T q → q F → p } h } F → p } }

@ f21 H p i k → H { ^ ?? @ ?B { T @ B { ( mk 3 ) } } { T w → { : H h ?? ( pko p k ) { T q → q F → p } h } F → p } }

@ pko H a i k → ?H { ? > k 1 { ^ @ ?H { T ( mk 8 ) } } {} ^ @ ?H { T a } }

@ f22 H p i k → H { ^ ?? @ ?B { T @ B { ( mk 3 ) } } { T w → { : H h ?? ( pko p k ) { T q → q F → p } h } F → p } }

@ f23 H p i k → H { ^ ?? @ ?B { T @ B { ( mk 3 ) } } { T w → { : H h ?? ( id [? H] @ ?H { T ( mk 8 ) } ) { T q → q F → p } h } F → p } }

@ f24 H p i k → H { ^ ?? @ ?B { T @ B { ( mk 3 ) } } { T w → { : H h ?? ( id [? H] @ ?H { T ( mk 8 ) } ) { T q → q F → p } h } F → p } }

@ f25 H p i k → H { ^ ?? @ ?B { T @ B { ( mk 3 ) } } { T w → { : H j ( mk 8 ) : ?H o ( id [? H] @ ?H { T j } ) : H h ?? o { T q → q F → p } h } F → p } }

@ f26 H p i k → H { ^ ?? @ ?B { T @ B { ( mk 3 ) } } { T w → { : H j ( mk 8 ) : ?H o ( id [? H] @ ?H { T j } ) : H h ?? o { T q → q F → p } h } F → p } }
// a1
@ c1 i k → v { { : ( @ v ) f \ → v { = g_kk 0 { : H l ( mk 5 ) { : H y ( f1 l k ) ( keep . y n ) } { : H y ( f1 l 2 ) ( keep . y n ) } } } : !v PanicInfo r ( recover f ) } }
// a1/t
@ c2 i k → v { { : ( @ v ) f \ → v { = g_kk 0 ( keep . ( f2 ( mk 6 ) k ) n ) } : !v PanicInfo r ( recover f ) } }
// a2
@ c3 i k → v { { : ( @ v ) f \ → v { = g_kk 0 { : H l ( mk 5 ) { : H y ( f3 l k ) ( keep . y n ) } { : H y ( f3 l 2 ) ( keep . y n ) } } } : !v PanicInfo r ( recover f ) } }
// a2/t
@ c4 i k → v { { : ( @ v ) f \ → v { = g_kk 0 ( keep . ( f4 ( mk 6 ) k ) n ) } : !v PanicInfo r ( recover f ) } }
// a3
@ c5 i k → v { { : ( @ v ) f \ → v { = g_kk 0 { : H l ( mk 5 ) { : H y ( f5 l k ) ( keep . y n ) } { : H y ( f5 l 2 ) ( keep . y n ) } } } : !v PanicInfo r ( recover f ) } }
// a3b
@ c6 i k → v { { : ( @ v ) f \ → v { = g_kk 0 { : H l ( mk 5 ) { : H y ( f6 l k ) ( keep . y n ) } { : H y ( f6 l 2 ) ( keep . y n ) } } } : !v PanicInfo r ( recover f ) } }
// a3c
@ c7 i k → v { { : ( @ v ) f \ → v { = g_kk 0 { : H l ( mk 5 ) { : H y ( f7 l k ) ( keep . y n ) } { : H y ( f7 l 2 ) ( keep . y n ) } } } : !v PanicInfo r ( recover f ) } }
// a4
@ c8 i k → v { { : ( @ v ) f \ → v { = g_kk 0 { : H l ( mk 5 ) { : H y ( f8 l k ) ( keep . y n ) } { : H y ( f8 l 2 ) ( keep . y n ) } } } : !v PanicInfo r ( recover f ) } }
// a4/t
@ c9 i k → v { { : ( @ v ) f \ → v { = g_kk 0 ( keep . ( f9 ( mk 6 ) k ) n ) } : !v PanicInfo r ( recover f ) } }
// sh3
@ c10 i k → v { { : ( @ v ) f \ → v { = g_kk 0 { : H l ( mk 5 ) { : H y ( f10 l k ) ( keep . y n ) } { : H y ( f10 l 2 ) ( keep . y n ) } } } : !v PanicInfo r ( recover f ) } }
// sh3/t
@ c11 i k → v { { : ( @ v ) f \ → v { = g_kk 0 ( keep . ( f11 ( mk 6 ) k ) n ) } : !v PanicInfo r ( recover f ) } }
// sh4
@ c12 i k → v { { : ( @ v ) f \ → v { = g_kk 0 { : H l ( mk 5 ) { : H y ( f12 l k ) ( keep . y n ) } { : H y ( f12 l 2 ) ( keep . y n ) } } } : !v PanicInfo r ( recover f ) } }
// sh4/t
@ c13 i k → v { { : ( @ v ) f \ → v { = g_kk 0 ( keep . ( f13 ( mk 6 ) k ) n ) } : !v PanicInfo r ( recover f ) } }
// sh5
@ c14 i k → v { { : ( @ v ) f \ → v { = g_kk 0 { : H l ( mk 5 ) { : H y ( f14 l k ) ( keep . y n ) } { : H y ( f14 l 2 ) ( keep . y n ) } } } : !v PanicInfo r ( recover f ) } }
// sh6
@ c15 i k → v { { : ( @ v ) f \ → v { = g_kk 0 { : H l ( mk 5 ) { : H y ( f15 l k ) ( keep . y n ) } { : H y ( f15 l 2 ) ( keep . y n ) } } } : !v PanicInfo r ( recover f ) } }
// sh7
@ c16 i k → v { { : ( @ v ) f \ → v { = g_kk 0 { : H l ( mk 5 ) { : H y ( f16 l k ) ( keep . y n ) } { : H y ( f16 l 2 ) ( keep . y n ) } } } : !v PanicInfo r ( recover f ) } }
// sh8
@ c17 i k → v { { : ( @ v ) f \ → v { = g_kk 0 { : H l ( mk 5 ) { : H y ( f17 l k ) ( keep . y n ) } { : H y ( f17 l 2 ) ( keep . y n ) } } } : !v PanicInfo r ( recover f ) } }
// sh8/t
@ c18 i k → v { { : ( @ v ) f \ → v { = g_kk 0 ( keep . ( f18 ( mk 6 ) k ) n ) } : !v PanicInfo r ( recover f ) } }
// tr1
@ c19 i k → v { { : ( @ v ) f \ → v { = g_kk 0 { : H l ( mk 5 ) { : H y ( f19 l k ) ( keep . y n ) } { : H y ( f19 l 2 ) ( keep . y n ) } } } : !v PanicInfo r ( recover f ) } }
// tr1/t
@ c20 i k → v { { : ( @ v ) f \ → v { = g_kk 0 ( keep . ( f20 ( mk 6 ) k ) n ) } : !v PanicInfo r ( recover f ) } }
// tr2
@ c21 i k → v { { : ( @ v ) f \ → v { = g_kk 0 { : H l ( mk 5 ) { : H y ( f21 l k ) ( keep . y n ) } { : H y ( f21 l 2 ) ( keep . y n ) } } } : !v PanicInfo r ( recover f ) } }
// tr2/t
@ c22 i k → v { { : ( @ v ) f \ → v { = g_kk 0 ( keep . ( f22 ( mk 6 ) k ) n ) } : !v PanicInfo r ( recover f ) } }
// tr4
@ c23 i k → v { { : ( @ v ) f \ → v { = g_kk 0 { : H l ( mk 5 ) { : H y ( f23 l k ) ( keep . y n ) } { : H y ( f23 l 2 ) ( keep . y n ) } } } : !v PanicInfo r ( recover f ) } }
// tr4/t
@ c24 i k → v { { : ( @ v ) f \ → v { = g_kk 0 ( keep . ( f24 ( mk 6 ) k ) n ) } : !v PanicInfo r ( recover f ) } }
// tr6
@ c25 i k → v { { : ( @ v ) f \ → v { = g_kk 0 { : H l ( mk 5 ) { : H y ( f25 l k ) ( keep . y n ) } { : H y ( f25 l 2 ) ( keep . y n ) } } } : !v PanicInfo r ( recover f ) } }
// tr6/t
@ c26 i k → v { { : ( @ v ) f \ → v { = g_kk 0 ( keep . ( f26 ( mk 6 ) k ) n ) } : !v PanicInfo r ( recover f ) } }

@ main → i {
    : ~ i k 0
    ~ < k 4 {
        ( c1 k ) ( settle `a1` )
        ( c2 k ) ( settle `a1/t` )
        ( c3 k ) ( settle `a2` )
        ( c4 k ) ( settle `a2/t` )
        ( c5 k ) ( settle `a3` )
        ( c6 k ) ( settle `a3b` )
        ( c7 k ) ( settle `a3c` )
        ( c8 k ) ( settle `a4` )
        ( c9 k ) ( settle `a4/t` )
        ( c10 k ) ( settle `sh3` )
        ( c11 k ) ( settle `sh3/t` )
        ( c12 k ) ( settle `sh4` )
        ( c13 k ) ( settle `sh4/t` )
        ( c14 k ) ( settle `sh5` )
        ( c15 k ) ( settle `sh6` )
        ( c16 k ) ( settle `sh7` )
        ( c17 k ) ( settle `sh8` )
        ( c18 k ) ( settle `sh8/t` )
        ( c19 k ) ( settle `tr1` )
        ( c20 k ) ( settle `tr1/t` )
        ( c21 k ) ( settle `tr2` )
        ( c22 k ) ( settle `tr2/t` )
        ( c23 k ) ( settle `tr4` )
        ( c24 k ) ( settle `tr4/t` )
        ( c25 k ) ( settle `tr6` )
        ( c26 k ) ( settle `tr6/t` )
        = k + k 1
    }
    ? != g_bad 0 { ( nurl_eprintln `probe check failed: a value was released twice, or never` ) ^ 1 } {}
    ^ 0
}
