// inout_parameter_kept_in_a_struct_handed_back_is_copied_runs_clean: a function hands back a struct, an option or a name that shows its `inout` parameter beside a value of its own
// The struct was released as the owner of it, and the caller's binding still had it
// map: §7.6 | A2 | runs-clean | - | AGORA-2274: an `inout` parameter stays its caller's, and what is kept of it is a copy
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

: H { i n i bit String s }

% Drop H { @ drop H h → v { ( over . h bit ) } }

@ mk i n → H { ^ @ H { n ( born ) ( string_from `a text that is long enough` ) } }

@ id [A] A x → A { ^ x }

: S3 { String a String b }
: V3 { ( Vec i ) a ( Vec i ) b }

@ f1 inout String p i k → S3 { ^ @ S3 { ( string_from `a text that is long enough` ) p } }

@ f2 inout String p i k → S3 { ^ @ S3 { p ( string_from `a text that is long enough` ) } }

@ f3 inout String p i k → S3 { ^ @ S3 { p p } }

@ f4 inout String p i k → ?String { ^ @ ?String { T p } }

@ f5 inout String p i k → String { ^ p }

@ f6 inout String p i k → S3 { ^ ? > k 1 @ S3 { ( string_from `a text that is long enough` ) p } @ S3 { p ( string_from `a text that is long enough` ) } }

@ f7 inout String p i k → ?S3 { ^ @ ?S3 { T @ S3 { ( string_from `a text that is long enough` ) p } } }

@ f8 inout String p i k → S3 { ^ { : String q p @ S3 { ( string_from `a text that is long enough` ) q } } }

@ f9 inout String p i k → S3 { ^ ( id [S3] @ S3 { ( string_from `a text that is long enough` ) p } ) }

@ f10 inout ( Vec i ) p i k → V3 { ^ @ V3 { { : ~ ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v 7 ) v } p } }

@ f11 inout ( Vec i ) p i k → V3 { ^ @ V3 { p { : ~ ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v 7 ) v } } }

@ f12 inout ( Vec i ) p i k → V3 { ^ @ V3 { p p } }

@ f13 inout ( Vec i ) p i k → ?( Vec i ) { ^ @ ?( Vec i ) { T p } }

@ f14 inout ( Vec i ) p i k → ( Vec i ) { ^ p }

@ f15 inout ( Vec i ) p i k → V3 { ^ ? > k 1 @ V3 { { : ~ ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v 7 ) v } p } @ V3 { p { : ~ ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v 7 ) v } } }

@ f16 inout ( Vec i ) p i k → ?V3 { ^ @ ?V3 { T @ V3 { { : ~ ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v 7 ) v } p } } }

@ f17 inout ( Vec i ) p i k → V3 { ^ { : ( Vec i ) q p @ V3 { { : ~ ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v 7 ) v } q } } }

@ f18 inout ( Vec i ) p i k → V3 { ^ ( id [V3] @ V3 { { : ~ ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v 7 ) v } p } ) }
// Strin/own-p
@ c1 i k → v { { : ~ String l ( string_from `a text that is long enough` ) { : S3 y ( f1 l k ) { : i vv ( string_len . y b ) ( keep vv ) } } { : i vv ( string_len l ) ( keep vv ) } } }
// Strin/p-own
@ c2 i k → v { { : ~ String l ( string_from `a text that is long enough` ) { : S3 y ( f2 l k ) { : i vv ( string_len . y a ) ( keep vv ) } } { : i vv ( string_len l ) ( keep vv ) } } }
// Strin/p-p
@ c3 i k → v { { : ~ String l ( string_from `a text that is long enough` ) { : S3 y ( f3 l k ) { : i vv ( string_len . y b ) ( keep vv ) } } { : i vv ( string_len l ) ( keep vv ) } } }
// Strin/opt
@ c4 i k → v { { : ~ String l ( string_from `a text that is long enough` ) { : ?String y ( f4 l k ) { : i vv ?? y { T z → ( string_len z ) F → 0 } ( keep vv ) } } { : i vv ( string_len l ) ( keep vv ) } } }
// Strin/bare
@ c5 i k → v { { : ~ String l ( string_from `a text that is long enough` ) { : String y ( f5 l k ) { : i vv ( string_len y ) ( keep vv ) } } { : i vv ( string_len l ) ( keep vv ) } } }
// Strin/arm
@ c6 i k → v { { : ~ String l ( string_from `a text that is long enough` ) { : S3 y ( f6 l k ) { : i vv ( string_len . y b ) ( keep vv ) } } { : i vv ( string_len l ) ( keep vv ) } } }
// Strin/nestopt
@ c7 i k → v { { : ~ String l ( string_from `a text that is long enough` ) { : ?S3 y ( f7 l k ) { : i vv ?? y { T z → ( string_len . z b ) F → 0 } ( keep vv ) } } { : i vv ( string_len l ) ( keep vv ) } } }
// Strin/name
@ c8 i k → v { { : ~ String l ( string_from `a text that is long enough` ) { : S3 y ( f8 l k ) { : i vv ( string_len . y b ) ( keep vv ) } } { : i vv ( string_len l ) ( keep vv ) } } }
// Strin/call
@ c9 i k → v { { : ~ String l ( string_from `a text that is long enough` ) { : S3 y ( f9 l k ) { : i vv ( string_len . y b ) ( keep vv ) } } { : i vv ( string_len l ) ( keep vv ) } } }
// ( Vec/own-p
@ c10 i k → v { { : ~ ( Vec i ) l { : ~ ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v 7 ) v } { : V3 y ( f10 l k ) { : i vv ( vec_len [i] . y b ) ( keep vv ) } } { : i vv ( vec_len [i] l ) ( keep vv ) } } }
// ( Vec/p-own
@ c11 i k → v { { : ~ ( Vec i ) l { : ~ ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v 7 ) v } { : V3 y ( f11 l k ) { : i vv ( vec_len [i] . y a ) ( keep vv ) } } { : i vv ( vec_len [i] l ) ( keep vv ) } } }
// ( Vec/p-p
@ c12 i k → v { { : ~ ( Vec i ) l { : ~ ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v 7 ) v } { : V3 y ( f12 l k ) { : i vv ( vec_len [i] . y b ) ( keep vv ) } } { : i vv ( vec_len [i] l ) ( keep vv ) } } }
// ( Vec/opt
@ c13 i k → v { { : ~ ( Vec i ) l { : ~ ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v 7 ) v } { : ?( Vec i ) y ( f13 l k ) { : i vv ?? y { T z → ( vec_len [i] z ) F → 0 } ( keep vv ) } } { : i vv ( vec_len [i] l ) ( keep vv ) } } }
// ( Vec/bare
@ c14 i k → v { { : ~ ( Vec i ) l { : ~ ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v 7 ) v } { : ( Vec i ) y ( f14 l k ) { : i vv ( vec_len [i] y ) ( keep vv ) } } { : i vv ( vec_len [i] l ) ( keep vv ) } } }
// ( Vec/arm
@ c15 i k → v { { : ~ ( Vec i ) l { : ~ ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v 7 ) v } { : V3 y ( f15 l k ) { : i vv ( vec_len [i] . y b ) ( keep vv ) } } { : i vv ( vec_len [i] l ) ( keep vv ) } } }
// ( Vec/nestopt
@ c16 i k → v { { : ~ ( Vec i ) l { : ~ ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v 7 ) v } { : ?V3 y ( f16 l k ) { : i vv ?? y { T z → ( vec_len [i] . z b ) F → 0 } ( keep vv ) } } { : i vv ( vec_len [i] l ) ( keep vv ) } } }
// ( Vec/name
@ c17 i k → v { { : ~ ( Vec i ) l { : ~ ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v 7 ) v } { : V3 y ( f17 l k ) { : i vv ( vec_len [i] . y b ) ( keep vv ) } } { : i vv ( vec_len [i] l ) ( keep vv ) } } }
// ( Vec/call
@ c18 i k → v { { : ~ ( Vec i ) l { : ~ ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v 7 ) v } { : V3 y ( f18 l k ) { : i vv ( vec_len [i] . y b ) ( keep vv ) } } { : i vv ( vec_len [i] l ) ( keep vv ) } } }

@ main → i {
    : ~ i k 0
    ~ < k 4 {
        ( c1 k ) ( settle `Strin/own-p` )
        ( c2 k ) ( settle `Strin/p-own` )
        ( c3 k ) ( settle `Strin/p-p` )
        ( c4 k ) ( settle `Strin/opt` )
        ( c5 k ) ( settle `Strin/bare` )
        ( c6 k ) ( settle `Strin/arm` )
        ( c7 k ) ( settle `Strin/nestopt` )
        ( c8 k ) ( settle `Strin/name` )
        ( c9 k ) ( settle `Strin/call` )
        ( c10 k ) ( settle `( Vec/own-p` )
        ( c11 k ) ( settle `( Vec/p-own` )
        ( c12 k ) ( settle `( Vec/p-p` )
        ( c13 k ) ( settle `( Vec/opt` )
        ( c14 k ) ( settle `( Vec/bare` )
        ( c15 k ) ( settle `( Vec/arm` )
        ( c16 k ) ( settle `( Vec/nestopt` )
        ( c17 k ) ( settle `( Vec/name` )
        ( c18 k ) ( settle `( Vec/call` )
        = k + k 1
    }
    ? != g_bad 0 { ( nurl_eprintln `probe check failed: a value was released twice, or never` ) ^ 1 } {}
    ^ 0
}
