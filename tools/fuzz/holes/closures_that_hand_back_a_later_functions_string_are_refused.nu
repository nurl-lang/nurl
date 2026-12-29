// closures_that_hand_back_a_later_functions_string_are_refused: the maker written after the closure, through an arm, a binding, an assignment and another closure.
// Closed: AGORA-2044, a raw string that a closure makes and a library function stores is owned by nothing.
// main 084933057: accepted; each string leaked.
// map: §2.13 | A2 | rejected | - | AGORA-2044: the maker written after the closure, through an arm, a binding, an assignment and another closure
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ main → i {
    : ( Vec s ) v ( vec_new [s] )
    ( vec_push [s] v `ab` )
    : ( Vec s ) a ( vec_map [s s] v \ s x → s { ^ ? > ( nurl_str_len x ) 9 x ( later x ) } )
    : ( Vec s ) b ( vec_map [s s] v \ s x → s { : s t ( later x ) ^ t } )
    : ( Vec s ) c ( vec_map [s s] v \ s x → s { : ~ s t x = t ( later x ) ^ t } )
    : ( Vec s ) d ( vec_map [s s] v \ s x → s { ^ ? > ( nurl_str_len x ) 1 { : s q ( later x ) q } x } )
    : ( Vec s ) e ( vec_map [s s] v \ s x → s { ? > ( nurl_str_len x ) 1 { ^ ( later x ) } {} ^ x } )
    : ( Vec s ) f ( vec_map [s s] v \ s x → s { ^ ?? ( vec_get [s] v 0 ) { T q → ( later q ) F → x } } )
    : ( @ s s ) h \ s x → s { ^ ( later x ) }
    : ( Vec s ) g ( vec_map [s s] v \ s x → s { ^ ( h x ) } )
    ^ 0
}

@ later s x → s { ^ ( nurl_str_cat x `cd` ) }
