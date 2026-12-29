// diag_closure_texts_the_library_keeps.nu — a raw string that a closure
// makes, and that the closure hands to a library function which keeps it, is
// owned by nothing (AGORA-2044). Each line of `main` below is refused, at its
// closure: by an arm, a binding, an assignment, another closure, a second name
// and a copy the return makes, and where the maker is written after it all. The
// lines of `lent` hand back views, and are not.
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: P { String name i n }

: H { ( @ s s ) f }

@ through ( Vec s ) v ( @ s s ) h → ( Vec s ) { ^ ( vec_map [s s] v h ) }

@ lent ( Vec P ) v → v {
    : ( Vec s ) _ ( vec_map [P s] v \ P p → s { : s t ( later `x` ) ( nurl_print t ) ^ ( after p ) } )
    : ( Vec s ) _ ( vec_map [P s] v \ P p → s { : s t ( later `x` ) ( nurl_print t ) : s u ( after p ) ^ u } )
    : ( Vec s ) _ ( vec_map [P s] v \ P p → s { : s t ( later `x` ) ( nurl_print t ) ^ ? == . p n 1 ( after p ) `one` } )
    : ( Vec s ) _ ( vec_map [P s] v \ P p → s { ^ ( before p ) } )
    : ( Vec s ) _ ( vec_map [P s] v \ P p → s { ^ ( after p ) } )
    : ( Vec s ) _ ( vec_map [P s] v \ P p → s { ^ ( string_data . p name ) } )
    : ( Vec s ) _ ( vec_map [P s] v \ P p → s { ^ ? == . p n 1 `one` ( after p ) } )
    : ( Vec s ) _ ( vec_map [P s] v \ P p → s { ^ ( after p ) } )
    : ( Vec s ) _ ( vec_map [P s] v \ P p → s { : s t ( nurl_str_cat `x` `y` ) ( nurl_print t ) ^ ( after p ) } )
    : ( Vec s ) _ ( vec_map [P s] v \ P p → s { : s t ( after p ) ^ t } )
    : ( Vec s ) _ ( vec_map [P s] v \ P p → s { ^ ? == . p n 2 { ( after p ) } ? == . p n 3 `q` ( after p ) } )
    : ( Vec s ) _ ( vec_map [P s] v \ P p → s { : s t ( nurl_str_cat `x` `y` ) ( nurl_print t ) ^ ( string_data . p name ) } )
    : ( Vec s ) _ ( vec_map [P s] v \ P p → s { : s t ? == . p n 1 ( later `x` ) `one` ( nurl_print t ) ^ ( after p ) } )
    : ( Vec s ) _ ( vec_map [P s] v \ P p → s { : s t ? == . p n 1 ( after p ) ( after p ) ^ t } )
    : ( Vec s ) _ ( vec_map [P s] v \ P p → s { : s t ?? ( vec_get [P] v 0 ) { T q → ( after p ) F → `z` } ^ t } )
    : ( Vec s ) _ ( vec_map [P s] v \ P p → s { : ~ s t ( after p ) = t ? == . p n 1 ( after p ) `w` ^ t } )
    : ( Vec s ) _ ( vec_map [P s] v \ P p → s { ^ ? == . p n 1 { : s q ? == . p n 1 ( later `x` ) `u` ( nurl_print q ) ( after p ) } `r` } )
    : ( Vec s ) _ ( vec_map [P s] v \ P p → s { : s t ( later `x` ) ( nurl_print t ) ( after p ) } )
    : ( Vec s ) _ ( vec_map [P s] v \ P p → s { : s t ? == . p n 1 { : s u ( later `x` ) `y` } ( after p ) ^ ( id t ) } )
    : ( Vec s ) _ ( vec_map [P s] v \ P p → s { ? == . p n 2 { : s t ( after p ) ( id t ) } { : s u ( later `x` ) ( after p ) } } )
}

@ main → i {
    : ( Vec s ) v ( vec_new [s] )
    ( vec_push [s] v `ab` )
    : ( @ s s ) h \ s x → s { ^ ( later x ) }
    : ( Vec s ) _ ( vec_map [s s] v \ s x → s { ^ ? > ( nurl_str_len x ) 9 x ( later x ) } )
    : ( Vec s ) _ ( vec_map [s s] v \ s x → s { : s t ( later x ) ^ t } )
    : ( Vec s ) _ ( vec_map [s s] v \ s x → s { : ~ s t x = t ( later x ) ^ t } )
    : ( Vec s ) _ ( vec_map [s s] v \ s x → s { ^ ? > ( nurl_str_len x ) 1 { : s q ( later x ) q } x } )
    : ( Vec s ) _ ( vec_map [s s] v \ s x → s { ? > ( nurl_str_len x ) 1 { ^ ( later x ) } {} ^ x } )
    : ( Vec s ) _ ( vec_map [s s] v \ s x → s { ^ ?? ( vec_get [s] v 0 ) { T q → ( later q ) F → x } } )
    : ( Vec s ) _ ( vec_map [s s] v \ s x → s { ^ ( h x ) } )
    : ( Vec s ) _ ( vec_map [s s] v \ s x → s { : s t ( later x ) : s u t ^ u } )
    : ( Vec s ) _ ( vec_map [s s] v \ s x → s { : s t ? > ( nurl_str_len x ) 1 ( later x ) x ^ t } )
    : ( Vec s ) _ ( vec_map [s s] v \ s x → s { ^ { : s q ( later x ) q } } )
    : ( Vec s ) _ ( vec_map [s s] v \ s x → s { : ~ s t x = t ? > ( nurl_str_len x ) 1 ( later x ) x ^ t } )
    : ( Vec s ) _ ( vec_map [s s] v \ s x → s { ^ ? > ( nurl_str_len x ) 1 ? > ( nurl_str_len x ) 2 ( later x ) x x } )
    : ( Vec s ) _ ( vec_map [s s] v \ s x → s { : ~ s t ( later x ) = t x ^ t } )
    : ( Vec s ) _ ( vec_map [s s] v \ s x → s { ? > ( nurl_str_len x ) 1 { : s t ( later x ) ^ t } {} ^ x } )
    : ( Vec s ) _ ( vec_map [s s] v \ s x → s { : s t ( later x ) : s u ( id t ) ^ u } )
    : ( Vec s ) _ ( vec_map [s s] v \ s x → s { : s t ( later x ) ^ ( id t ) } )
    : ( Vec s ) _ ( vec_map [s s] v \ s x → s { : String q ( string_from x ) ^ ? > ( nurl_str_len x ) 1 ( string_data q ) x } )
    : ( Vec s ) _ ( vec_map [s s] v \ s x → s { : String q ( string_from x ) ^ ( view q ) } )
    : ( Vec s ) _ ( vec_map [s s] v \ s x → s { : String q ( string_from x ) ? > ( nurl_str_len x ) 1 ( string_data q ) x } )
    : ( Vec s ) _ ( vec_map [s s] v \ s x → s { : String q ( string_from x ) ( view q ) } )
    : ( Vec s ) _ ( vec_map [s s] v \ s x → s { : s t ? > ( nurl_str_len x ) 1 x ( later x ) ^ t } )
    : ( Vec s ) _ ( vec_map [s s] v \ s x → s { ^ ? > ( nurl_str_len x ) 1 { : s q ? > ( nurl_str_len x ) 9 x x ( later q ) } x } )
    : ( Vec s ) _ ( vec_map [s s] v \ s x → s { : s t ?? ( vec_get [s] v 0 ) { T q → ( later q ) F → x } ^ t } )
    : ( Vec s ) _ ( vec_map [s s] v \ s x → s { ^ ? > ( nurl_str_len x ) 1 ( later x ) { : s q ? > ( nurl_str_len x ) 9 x x q } } )
    : ( Vec s ) _ ( vec_map [s s] v \ s x → s { : s t ( later x ) ( nurl_print x ) t } )
    : ( Vec s ) _ ( vec_map [s s] v \ s x → s { : s t ( later x ) : s u ? > ( nurl_str_len x ) 1 t x ( id u ) } )
    : ( Vec s ) _ ( through v \ s x → s { ^ ( later x ) } )
    : H k @ H { \ s x → s { ^ ( later x ) } }
    : ( Vec s ) _ ( vec_map [s s] v . k f )
    ^ 0
}

@ before P p → s { ^ ( string_data . p name ) }

@ after P p → s { ^ ( string_data . p name ) }

@ later s x → s { ^ ( nurl_str_cat x `cd` ) }

@ id s x → s { ^ x }

@ view String q → s { ^ ( string_data q ) }
