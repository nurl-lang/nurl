// join_of_a_parameter_and_a_fresh_value_in_a_returned_literal_runs_clean: a struct literal handed back that names a binding which is a parameter on one path and a fresh value on the other. Codegen copies the field where the binding lent (gen_agg_lit's `cloneif`: a struct literal answers no lend per call), so the result owns its String on every path and outlives the argument.
// map: §7.6 | A2 | runs-clean | - | AGORA-877: a struct literal handed back copies what it names lent
$ `stdlib/core/string.nu`

: R { String s i n }

@ wrap String s b c → R {
    : String b ? c { s } { ( string_from `a fresh string long enough to live on the heap` ) }
    ^ @ R { b 1 }
}

@ main → i {
    : ~ R r @ R { ( string_new ) 0 }
    ? T {
        : String s ( string_from `a caller's string long enough to live on the heap` )
        = r ( wrap s T )
    } {}
    ( nurl_println ( string_data . r s ) )
    ^ 0
}
