// literal_around_a_value_beside_a_field_that_panics_handed_back_runs_clean: a function hands back a literal of its parameter and a field that panics, or around a generic struct with a destructor of its own
// A payload or a field that was made already was released by no one, or a value twice
// map: §7.2 | B | runs-clean | - | AGORA-2274: a field made before a later one panics is released there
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

: Hn [A] { A a H h }

@ w1 H h → ( Hn i ) { ^ ( id [( Hn i )] @ ( Hn i ) { 3 h } ) }

@ w2 H h → ( Hn i ) { ^ ( id [( Hn i )] @ ( Hn i ) { 3 h } ) }

@ w3 H h → ( Hn i ) { ^ @ ( Hn i ) { 3 h } }

: Hp { i a H h }

@ w4 H h → Hp { ^ ( id [Hp] @ Hp { 3 h } ) }

: B { H f }

@ boom i k → H { ? > k 1 { ( panic `x` ) } {} ^ ( mk 9 ) }

: Oh { ? H a H b }
: Ohb { B a H b }

@ f5 sink H p i k → Oh { ^ @ Oh { @ ?H { T p } ( boom k ) } }

@ f6 sink H p i k → Ohb { ^ @ Ohb { @ B { p } ( boom k ) } }

@ f7 H p i k → Oh { ^ @ Oh { @ ?H { T p } ( boom k ) } }

@ f8 H p i k → Oh { ^ @ Oh { @ ?H { T p } ( boom k ) } }

@ f9 i k → Oh { : H p ( mk 1 ) ^ @ Oh { @ ?H { T p } ( boom k ) } }

@ f12 sink H p i k → B2 { ^ @ B2 { p ( boom k ) } }

: B2 { H f H g }
// 3/id
@ c1 i k → v { { : H l ( mk 5 ) { : ( Hn i ) y ( w1 l ) { : i vv . . y h n ( keep vv ) } } { : i vv . l n ( keep vv ) } } }
// 3/idt
@ c2 i k → v { { : ( Hn i ) y ( w2 ( mk 5 ) ) { : i vv . . y h n ( keep vv ) } } }
// 3/bare
@ c3 i k → v { { : H l ( mk 5 ) { : ( Hn i ) y ( w3 l ) { : i vv . . y h n ( keep vv ) } } { : i vv . l n ( keep vv ) } } }
// 3/plain
@ c4 i k → v { { : H l ( mk 5 ) { : Hp y ( w4 l ) { : i vv . . y h n ( keep vv ) } } { : i vv . l n ( keep vv ) } } }
// 4/opt
@ c5 i k → v { { : ( @ v ) f \ → v { : Oh y ( f5 ( mk 1 ) k ) } : !v PanicInfo r ( recover f ) } }
// 4/st
@ c6 i k → v { { : ( @ v ) f \ → v { : Ohb y ( f6 ( mk 1 ) k ) } : !v PanicInfo r ( recover f ) } }
// 4/in
@ c7 i k → v { { : ( @ v ) f \ → v { : H l ( mk 1 ) : Oh y ( f7 l k ) } : !v PanicInfo r ( recover f ) } }
// 4/int
@ c8 i k → v { { : ( @ v ) f \ → v { : Oh y ( f8 ( mk 1 ) k ) } : !v PanicInfo r ( recover f ) } }
// 4/loc
@ c9 i k → v { { : ( @ v ) f \ → v { : Oh y ( f9 k ) } : !v PanicInfo r ( recover f ) } }
// 4/bind
@ c10 i k → v { { : ( @ v ) f \ → v { : H p ( mk 1 ) : Oh y @ Oh { @ ?H { T p } ( boom k ) } } : !v PanicInfo r ( recover f ) } }
// 4/bindst
@ c11 i k → v { { : ( @ v ) f \ → v { : H p ( mk 1 ) : Ohb y @ Ohb { @ B { p } ( boom k ) } } : !v PanicInfo r ( recover f ) } }
// 4/flat
@ c12 i k → v { { : ( @ v ) f \ → v { : B2 y ( f12 ( mk 1 ) k ) } : !v PanicInfo r ( recover f ) } }

@ main → i {
    : ~ i k 0
    ~ < k 4 {
        ( c1 k ) ( settle `3/id` )
        ( c2 k ) ( settle `3/idt` )
        ( c3 k ) ( settle `3/bare` )
        ( c4 k ) ( settle `3/plain` )
        ( c5 k ) ( settle `4/opt` )
        ( c6 k ) ( settle `4/st` )
        ( c7 k ) ( settle `4/in` )
        ( c8 k ) ( settle `4/int` )
        ( c9 k ) ( settle `4/loc` )
        ( c10 k ) ( settle `4/bind` )
        ( c11 k ) ( settle `4/bindst` )
        ( c12 k ) ( settle `4/flat` )
        = k + k 1
    }
    ? != g_bad 0 { ( nurl_eprintln `probe check failed: a value was released twice, or never` ) ^ 1 } {}
    ^ 0
}
