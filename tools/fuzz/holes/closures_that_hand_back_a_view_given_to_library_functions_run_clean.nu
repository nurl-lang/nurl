// closures_that_hand_back_a_view_given_to_library_functions_run_clean: the forms beside the refused ones.
// Closed: AGORA-2044, a closure that lends its string, by whatever function it asks and wherever that is written.
// main 084933057: accepted; ran clean.
// map: §2.13 | A2 | runs-clean | - | AGORA-2044: a view, or a String, out of a closure that the library keeps
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/iter.nu`

: P { String name i n }

@ before P p → s { ^ ( string_data . p name ) }

@ one → v {
    : ( Vec P ) v ( vec_new [P] )
    ( vec_push [P] v @ P { ( string_from `ab` ) 1 } )
    : ( Vec s ) a ( vec_map [P s] v \ P p → s { ^ ( before p ) } )
    : ( Vec s ) b ( vec_map [P s] v \ P p → s { ^ ( after p ) } )
    : ( Vec s ) c ( vec_map [P s] v \ P p → s { ^ ( string_data . p name ) } )
    : ( Vec s ) d ( vec_map [P s] v \ P p → s { ^ ? == . p n 1 `one` ( after p ) } )
    : ( @ s P ) g \ P p → s { ^ ( after p ) }
    : ( Vec s ) e ( vec_map [P s] v g )
    : ( Vec s ) f ( vec_map [P s] v \ P p → s { ^ ( after p ) } )
    ( nurl_print ( vec_at [s] a 0 ) ) ( nurl_print ( vec_at [s] b 0 ) ) ( nurl_print ( vec_at [s] c 0 ) )
    ( nurl_print ( vec_at [s] d 0 ) ) ( nurl_print ( vec_at [s] e 0 ) ) ( nurl_print ( vec_at [s] f 0 ) )
}

@ two → v {
    : ( Vec P ) v ( vec_new [P] )
    ( vec_push [P] v @ P { ( string_from `ab` ) 1 } )
    : ( Vec s ) a ( vec_map [P s] v \ P p → s { : s t ( nurl_str_cat `x` `y` ) ( nurl_print t ) ^ ( after p ) } )
    : ( Vec s ) b ( vec_map [P s] v \ P p → s { : s t ( after p ) ^ t } )
    : ( Vec s ) c ( vec_map [P s] v \ P p → s { ^ ? == . p n 2 { ( after p ) } ? == . p n 3 `q` ( after p ) } )
    : ( Vec s ) d ( vec_map [P s] v \ P p → s { : s t ( nurl_str_cat `x` `y` ) ( nurl_print t ) ^ ( string_data . p name ) } )
    ( nurl_print ( vec_at [s] a 0 ) ) ( nurl_print ( vec_at [s] b 0 ) ) ( nurl_print ( vec_at [s] c 0 ) ) ( nurl_print ( vec_at [s] d 0 ) )
}

@ three → v {
    : ( Vec s ) v ( vec_new [s] )
    ( vec_push [s] v `ab` )
    : ( Vec String ) b ( vec_map [s String] v \ s x → String { ^ ( string_from ( nurl_str_cat x `cd` ) ) } )
    ( nurl_print ( string_data ( vec_at [String] b 0 ) ) )
    : ( Vec String ) c ( iter_collect [String] ( iter_map [s String] ( iter_from_vec [s] v ) \ s x → String { ^ ( string_from x ) } ) )
    ( nurl_print ( string_data ( vec_at [String] c 0 ) ) )
}

// (each makes a text of its own beside, by a function written later)
@ four → v {
    : ( Vec P ) v ( vec_new [P] )
    ( vec_push [P] v @ P { ( string_from `ab` ) 1 } )
    : ( Vec s ) a ( vec_map [P s] v \ P p → s { : s t ( later `x` ) ( nurl_print t ) ^ ( after p ) } )
    : ( Vec s ) b ( vec_map [P s] v \ P p → s { : s t ( later `x` ) ( nurl_print t ) : s u ( after p ) ^ u } )
    : ( Vec s ) c ( vec_map [P s] v \ P p → s { : s t ( later `x` ) ( nurl_print t ) ^ ? == . p n 1 ( after p ) `one` } )
    ( nurl_print ( vec_at [s] a 0 ) ) ( nurl_print ( vec_at [s] b 0 ) ) ( nurl_print ( vec_at [s] c 0 ) )
}

// (and by a `?` or a `??`)
@ five → v {
    : ( Vec P ) v ( vec_new [P] )
    ( vec_push [P] v @ P { ( string_from `ab` ) 1 } )
    : ( Vec s ) a ( vec_map [P s] v \ P p → s { : s t ? == . p n 1 ( later `x` ) `one` ( nurl_print t ) ^ ( after p ) } )
    : ( Vec s ) b ( vec_map [P s] v \ P p → s { : s t ? == . p n 1 ( after p ) ( after p ) ^ t } )
    : ( Vec s ) c ( vec_map [P s] v \ P p → s { : s t ?? ( vec_get [P] v 0 ) { T q → ( after p ) F → `z` } ^ t } )
    : ( Vec s ) d ( vec_map [P s] v \ P p → s { : ~ s t ( after p ) = t ? == . p n 1 ( after p ) `w` ^ t } )
    : ( Vec s ) e ( vec_map [P s] v \ P p → s { ^ ? == . p n 1 { : s q ? == . p n 1 ( later `x` ) `u` ( nurl_print q ) ( after p ) } `r` } )
    ( nurl_print ( vec_at [s] a 0 ) ) ( nurl_print ( vec_at [s] b 0 ) ) ( nurl_print ( vec_at [s] c 0 ) ) ( nurl_print ( vec_at [s] d 0 ) ) ( nurl_print ( vec_at [s] e 0 ) )
}

// (and with no `^`, or by a name beside)
@ six → v {
    : ( Vec P ) v ( vec_new [P] )
    ( vec_push [P] v @ P { ( string_from `ab` ) 1 } )
    : ( Vec s ) a ( vec_map [P s] v \ P p → s { : s t ( later `x` ) ( nurl_print t ) ( after p ) } )
    ( nurl_print ( vec_at [s] a 0 ) )
    : ( Vec s ) b ( vec_map [P s] v \ P p → s { : s t ? == . p n 1 { : s u ( later `x` ) `y` } ( after p ) ^ ( id t ) } )
    ( nurl_print ( vec_at [s] b 0 ) )
    : ( Vec s ) c ( vec_map [P s] v \ P p → s { ? == . p n 2 { : s t ( after p ) ( id t ) } { : s u ( later `x` ) ( after p ) } } )
    ( nurl_print ( vec_at [s] c 0 ) )
}

@ main → i {
    ( one )
    ( two )
    ( three )
    ( four )
    ( five )
    ( six )
    ^ 0
}

@ after P p → s { ^ ( string_data . p name ) }

@ later s x → s { ^ ( nurl_str_cat x `cd` ) }

@ id s x → s { ^ x }
