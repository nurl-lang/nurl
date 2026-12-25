// field_of_an_inout_parameter_pushed_runs_clean: `( vec_push xs . w f )`, w `inout`: the container is given a copy, and w keeps its field
// main 4a4985b86: accepted and clean.
// map: §2.12 | A2 | runs-clean | - | AGORA-1865: the neighbour that stays: a library container is given a copy
$ `stdlib/core/string.nu`

: B { String f i k }

@ mk i n → String { ^ ( string_from `a text long enough for the heap` ) }

@ f inout B w → i { : ~ ( Vec String ) xs ( vec_new [String] ) ( vec_push [String] xs . w f ) ^ ( vec_len [String] xs ) }

@ check b ok s what → v { ? ! ok { ( nurl_eprintln ( nurl_str_cat `probe check failed: ` what ) ) } {} }

@ main → i {
    : ~ B b @ B { ( mk 1 ) 1 } : i n ( f b )
    ( check == n 1 `the element pushed` )
    ( check == ( string_len . b f ) 31 `the field that stays` )
    ^ 0
}
