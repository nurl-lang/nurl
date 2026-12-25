// value_made_on_some_calls_lent_on_by_the_next_call_runs_clean: `( same ( either a c ) )`, a value that views its own text and is made on some calls only, handed on by the next call: its view goes with it.
// Closed (AGORA-1842): the views of a temporary's own parts go into the result that lends it whole (eng_apply_call_do).
// A first form of that rule refused it: "uses a view of … which was changed or released".
// map: §2.10 | A1 | runs-clean | - | a value handed on whole keeps its views of itself
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: V { String t s v }

: B { V f i k }

@ mk i n → V { : String t ( string_from ( nurl_str_cat `a text that is on the heap ` ( nurl_str_int n ) ) ) : s v ( string_data t ) ^ @ V { t v } }

@ either V x b c → V { ? c { ^ x } {} ^ ( mk 5 ) }

@ same V x → V { ^ x }

@ nested V a b c → B { ^ @ B { ( either ( either a c ) c ) 1 } }

@ f b c → v {
    : V a ( mk 1 )
    : ( Vec V ) w ( vec_new [V] )
    ( vec_push [V] w ( same ( same ( either a c ) ) ) )
    ?? ( vec_get [V] w 0 ) { T x → { ( nurl_println . x v ) } F → {} }
    : B b ( nested a c )
    ( nurl_println . . b f v )
}

@ main → i { ( f T ) ( f F ) ^ 0 }
