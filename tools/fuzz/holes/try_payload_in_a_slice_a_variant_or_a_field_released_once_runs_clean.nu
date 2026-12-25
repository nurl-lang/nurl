// try_payload_in_a_slice_a_variant_or_a_field_released_once: `[String | \ ( mk t ) ]`, `@ Kept { Text \ q }`, `= . h a \ q`, a closure field, and a literal whose later field panics: the payload of a `\` is moved in, once.
// Closed: each place judges a try by the match it stands for (agora #1439).
// main (before this PR): ASan heap-use-after-free for `\ q`, clean for `\ ( mk t )`.
// map: §2.2 | A2 | runs-clean | - | a try's payload moved into a slice, a variant, a field, a closure field
$ `stdlib/core/string.nu`
$ `stdlib/std/panic.nu`

: Two { String a String b }

: Run { ( @ i i ) f i k }

: | Kept { Text String None }

@ mk i t → !String i { ^ ? > t 0 @ !String i { T ( string_from `a string long enough for the heap` ) } @ !String i { F 5 } }

@ add i t → !( @ i i ) i {
    ? <= t 0 { ^ @ !( @ i i ) i { F 6 } } {}
    : String s ( string_from `a string long enough for the heap` )
    ^ @ !( @ i i ) i { T \ i n → i { ^ + n ( string_len s ) } }
}

@ slice i t → !i i {
    : !String i q ( mk t )
    : [String v [String | \ ( mk t ) \ q]
    ^ @ !i i { T + ( string_len . v 0 ) ( string_len . v 1 ) }
}

@ variant i t → !i i {
    : !String i q ( mk t )
    : Kept k @ Kept { Text \ q }
    ^ @ !i i { T ?? k { Text s → ( string_len s ) None → 0 } }
}

@ field i t → !i i {
    : !String i q ( mk t )
    : ~ Two w @ Two { ( string_from `one` ) ( string_from `two` ) }
    = . w a \ q
    = . w b \ ( mk t )
    ^ @ !i i { T + ( string_len . w a ) ( string_len . w b ) }
}

@ call Run r → i { : ( @ i i ) f . r f ^ ( f . r k ) }

@ closure i t → !i i {
    : !( @ i i ) i q ( add t )
    ^ @ !i i { T + ( call @ Run { \ q 3 } ) ( call @ Run { \ ( add t ) 4 } ) }
}

@ boom → String { ( nurl_panic `a later field panics` ) ^ ( string_new ) }

@ late i t → !i i { : Two w @ Two { \ ( mk t ) ( boom ) } ^ @ !i i { T ( string_len . w a ) } }

@ of ! i i r → i { ^ ?? r { T n → n F e → e } }

@ main → i {
    : ~ i sum 0
    : ~ i t 0
    ~ < t 3 {
        = sum + sum + + ( of ( slice t ) ) ( of ( variant t ) ) + ( of ( field t ) ) ( of ( closure t ) )
        ( recover \ → v { : i n ( of ( late 1 ) ) } )
        = t + t 1
    }
    ? != sum 497 {
        ( nurl_eprintln ( nurl_str_cat `probe check failed: the sum is ` ( nurl_str_int sum ) ) )
        ^ 1
    } {}
    ^ 0
}
