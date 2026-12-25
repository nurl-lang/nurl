// arm_that_yields_a_raw_string_releases_its_bindings_runs_clean: ``: s r ? c { : String t ( mk ) … `lit` } `other` ``; the arm of a `?`, of a `??`, inside another arm; its value a literal, a string of its own, a parameter, a binding's; the join bound, assigned, handed to a call, returned
// Closed (AGORA-1479): an arm's bindings are released where it ends unless its value may view one of them, and for a raw string too that is known now: none does behind a literal, a buffer of its own, or a binding from outside.
// main b9286bdd8: LeakSanitizer.
// map: §2.4 | A2 | runs-clean | - | AGORA-1479: an arm that yields a raw string and bound an owner
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ mk → String { ^ ( string_from `a text of its own, long enough` ) }

@ own s x → s { ^ ( nurl_str_cat x ` and a longer tail of its own` ) }

@ look String t → v { ? > ( string_len t ) 1000 { ( nurl_println ( string_data t ) ) } {} }

@ bound i k → i {
    : s r ? > k 0 { : String t ( mk ) ( look t ) `lit` } `other`
    ^ ( nurl_str_len r )
}

@ fresh i k → i {
    : s r ? > k 0 { : String t ( mk ) ( own ( string_data t ) ) } `other`
    ^ ( nurl_str_len r )
}

@ of_param s x i k → i {
    : s r ? > k 0 { : ( Vec String ) v ( vec_new [String] ) ( vec_push [String] v ( mk ) ) x } `other`
    ^ ( nurl_str_len r )
}

@ of_match s x i k → i {
    : s o ( own x )
    : ~ s r `none`
    = r ?? k { 1 → { : String t ( mk ) ( look t ) `one` } 2 → { : String t ( mk ) ( look t ) o } _ → x }
    ^ ( nurl_str_len r )
}

@ inner i k → i {
    ^ ( nurl_str_len ? > k 0 { : String t ( mk ) ? > ( string_len t ) k { : String u ( mk ) ( look u ) `in` } `out` } `other` )
}

@ given i k → s { ^ ? > k 0 { : String t ( mk ) ( look t ) `lit` } `other` }

@ main → i {
    : ~ i n 0
    : ~ i k 0
    ~ < k 3 {
        = n + n + + ( bound k ) ( fresh k ) + ( of_param `param` k ) + ( of_match `m` k ) ( inner k )
        = n + n ( nurl_str_len ( given k ) )
        = k + k 1
    }
    ? != n 203 { ( nurl_eprintln ( nurl_str_cat `probe check failed: ` ( nurl_str_int n ) ) ) ^ 1 } {}
    ^ 0
}
