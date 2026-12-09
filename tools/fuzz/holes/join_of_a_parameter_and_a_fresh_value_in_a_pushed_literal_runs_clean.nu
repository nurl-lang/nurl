// join_of_a_parameter_and_a_fresh_value_in_a_pushed_literal_runs_clean: a binding that is a parameter on one path and a fresh value on the other (`: String b ? c { s } { ( string_from … ) }`), named in a literal pushed into the caller's Vec. Codegen gives the literal a copy where the binding lent (gen_agg_lit's `cloneif`), so the Vec owns every element; the ownership engine (mode B) and the reference checker kept the binding's lend in the stored field and refused the caller's later reads.
// map: §7.6 | A2 | runs-clean | - | AGORA-877: a literal that is not handed back copies what it names lent
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: R { String s i n }

@ put inout ( Vec R ) out String s b c → v {
    : String b ? c { s } { ( string_from `a fresh string long enough to live on the heap` ) }
    ( vec_push [R] out @ R { b 1 } )
}

@ main → i {
    : ~ ( Vec R ) out ( vec_new [R] )
    ? T {
        : String s ( string_from `a caller's string long enough to live on the heap` )
        ( put out s T )
        ( put out s F )
    } {}
    : ~ i k 0
    ~ < k ( vec_len [R] out ) {
        ?? ( vec_get [R] out k ) { T r → { ( nurl_println ( string_data . r s ) ) } F → {} }
        = k + k 1
    }
    ^ 0
}
