// slot_given_a_call_that_lends_on_some_runs_owns_it_on_the_others_runs_clean:
// `= v ( pick c p )`, pick handing back p on some calls and a Vec of its own on
// the others, then an element of v handed back: v owns the Vec on those runs and
// releases it on the way out, so the caller gets a copy.
// map: §7.6 | A3 | runs-clean | - | AGORA-1834: a name assigned the result of a call that lends on some runs holds what a binding of that call holds
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: Row { String name i id }

@ long i n → String { ^ ( string_from ( nurl_str_cat `a text long enough for the heap ` ( nurl_str_int n ) ) ) }

@ names i n → ( Vec String ) { : ( Vec String ) v ( vec_new [String] ) ( vec_push [String] v ( long n ) ) ^ v }

@ pick b c ( Vec String ) p → ( Vec String ) { ^ ? c p ( names 5 ) }

@ pick_row b c Row p → Row { ^ ? c p @ Row { ( long 6 ) 6 } }

@ straight b c ( Vec String ) p → String { : ~ ( Vec String ) v p = v ( pick c p ) ^ ( vec_at [String] v 0 ) }

@ over_its_own b c ( Vec String ) p → String { : ~ ( Vec String ) v ( names 4 ) = v ( pick c p ) ^ ( vec_at [String] v 0 ) }

@ on_some_paths b c ( Vec String ) p → String {
    : ~ ( Vec String ) v p
    ? > ( vec_len [String] p ) 0 { = v ( pick c p ) } {}
    ^ ( vec_at [String] v 0 )
}

@ in_a_loop b c ( Vec String ) p → String {
    : ~ ( Vec String ) v p
    : ~ i k 0
    ~ < k 3 {
        ? == k 2 { ^ ( vec_at [String] v 0 ) } {}
        = v ( pick c v )
        = k + k 1
    }
    ^ ( long 9 )
}

@ bound b c ( Vec String ) p → String { : ~ ( Vec String ) v p = v ( pick c p ) : String e ( vec_at [String] v 0 ) ^ e }

@ payload b c ( Vec String ) p → String {
    : ~ ( Vec String ) v p
    = v ( pick c p )
    ?? ( vec_get [String] v 0 ) { T x → { ^ x } F → {} }
    ^ ( long 9 )
}

@ wrapped b c ( Vec String ) p → ?String { : ~ ( Vec String ) v p = v ( pick c p ) ^ @ ?String { T ( vec_at [String] v 0 ) } }

@ whole b c ( Vec String ) p → ( Vec String ) { : ~ ( Vec String ) v p = v ( pick c p ) ^ v }

@ field b c Row p → String { : ~ Row r p = r ( pick_row c p ) ^ . r name }

@ by_reference b c Row p → s { : ~ Row r p = r ( pick_row c p ) ^ ? > . r id 0 `r` `none` }

@ want i got s what → v {
    ? != got 33 { ( nurl_eprint `probe check failed: ` ) ( nurl_eprintln what ) } {}
}

@ round b c → v {
    : ( Vec String ) p ( names 1 )
    : Row r @ Row { ( long 2 ) 2 }
    ( want ( string_len ( straight c p ) ) `straight` )
    ( want ( string_len ( over_its_own c p ) ) `over_its_own` )
    ( want ( string_len ( on_some_paths c p ) ) `on_some_paths` )
    ( want ( string_len ( in_a_loop c p ) ) `in_a_loop` )
    ( want ( string_len ( bound c p ) ) `bound` )
    ( want ( string_len ( payload c p ) ) `payload` )
    ( want ?? ( wrapped c p ) { T x → ( string_len x ) F → 0 } `wrapped` )
    ( want ( string_len ( vec_at [String] ( whole c p ) 0 ) ) `whole` )
    ( want ( string_len ( field c r ) ) `field` )
    ( want + 32 ( nurl_str_len ( by_reference c r ) ) `by_reference` )
    ( want ( string_len ( vec_at [String] p 0 ) ) `the Vec after them` )
    ( want ( string_len . r name ) `the Row after them` )
}

@ main → i { ( round T ) ( round F ) ^ 0 }
