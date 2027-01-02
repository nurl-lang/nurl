// value_taken_out_of_an_option_or_kept_by_an_arm_runs_clean: an option made around a parameter on one arm, a block's option given to a `sink`, an option matched and handed back
// What was handed on and what stayed behind were not told apart
// map: §7.6 | A2 | runs-clean | - | AGORA-2274: an option owns its payload on the runs it was given one, and nothing on the others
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

@ made1 i n → ( Vec H ) { : ~ ( Vec H ) v ( vec_new [H] ) ( vec_push [H] v ( mk n ) ) ^ v }

@ rv ? ( Vec H ) o → i { ^ ?? o { T v → . ( vec_at [H] v 0 ) n F → 0 } }

@ f1 ( Vec H ) a i k → ?( Vec H ) { ^ ? > k 2 @ ?( Vec H ) { T ( made1 7 ) } @ ?( Vec H ) { T a } }

@ made2 → ?( Vec H ) { : ~ ( Vec H ) v ( vec_new [H] ) ( vec_push [H] v ( mk 3 ) ) ^ @ ?( Vec H ) { T v } }

@ eat sink ? ( Vec H ) a → i { ^ 1 }

@ f3 sink ? H a i k → ?H { ^ ?? ? > k 1 a @ ?H { F } { T w → a F → @ ?H { T ( mk 7 ) } } }

@ ro ? H o → i { ^ ?? o { T v → . v n F → 0 } }

@ made4 i n → ( Vec H ) { : ~ ( Vec H ) v ( vec_new [H] ) ( vec_push [H] v ( mk n ) ) ^ v }

@ f4 ( Vec H ) a i k → ?( Vec H ) { ^ ? > k 2 @ ?( Vec H ) { T a } @ ?( Vec H ) { T a } }

: DD { H b i n }

@ g inout DD p i k → v { = p { : DD z ? > k 0 @ DD { ( mk 8 ) 3 } p @ DD { ( mk 9 ) 3 } } }
// R10
@ c1 i k → v { { : ( Vec H ) m ( made1 1 ) { : i vv ( rv ( f1 m k ) ) ( keep vv ) } { : i vv ( vec_len [H] m ) ( keep vv ) } { : i vv . ( vec_at [H] m 0 ) n ( keep vv ) } } }
// R9
@ c2 i k → v { { : i vv ( eat { : ?( Vec H ) z ( made2 ) z } ) ( keep vv ) } }
// R11
@ c3 i k → v { { : ?H y ( f3 @ ?H { T ( mk 5 ) } k ) { : i vv ( ro y ) ( keep vv ) } } }
// L1
@ c4 i k → v { { : i vv ( rv ( f4 ( made4 1 ) k ) ) ( keep vv ) } }
// L2
@ c5 i k → v { { : ~ DD d @ DD { ( mk 1 ) 2 } ( g d k ) { : i vv . . d b n ( keep vv ) } } }

@ main → i {
    : ~ i k 0
    ~ < k 4 {
        ( c1 k ) ( settle `R10` )
        ( c2 k ) ( settle `R9` )
        ( c3 k ) ( settle `R11` )
        ( c4 k ) ( settle `L1` )
        ( c5 k ) ( settle `L2` )
        = k + k 1
    }
    ? != g_bad 0 { ( nurl_eprintln `probe check failed: a value was released twice, or never` ) ^ 1 } {}
    ^ 0
}
