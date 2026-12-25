// element_of_a_container_that_only_borrows_stays_in_it_when_handed_back_runs_clean:
// a Vec under a `: ~` name an `=` gave the caller's Vec, or under the name of a
// join that selects it. Handing back an element emptied its slot in the
// caller's Vec and told the caller that the element was its own.
// map: §7.6 | A3 | runs-clean | - | AGORA-1803: an element handed back out of a name that borrows its Vec, on every run or on some, is lent there and taken where the name owns it
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: Box { ( Vec String ) items i n }

@ long i n → String { ^ ( string_from ( nurl_str_cat `a text long enough for the heap ` ( nurl_str_int n ) ) ) }

@ names i n → ( Vec String ) {
    : ( Vec String ) v ( vec_new [String] )
    ( vec_push [String] v ( long n ) )
    ( vec_push [String] v ( long + n 1 ) )
    ^ v
}

@ assigned Box b → String {
    : ~ ( Vec String ) v . b items
    = v . b items
    ?? ( vec_get [String] v 0 ) { T x → { ^ x } F → {} }
    ^ ( long 9 )
}

@ assigned_on_some_runs Box b b c → String {
    : ~ ( Vec String ) v ( names 5 )
    ? c { = v . b items } {}
    ?? ( vec_get [String] v 0 ) { T x → { ^ x } F → {} }
    ^ ( long 9 )
}

@ joined ( Vec String ) a b c → String {
    : ( Vec String ) v ? c a ( names 5 )
    ?? ( vec_get [String] v 0 ) { T x → { ^ x } F → {} }
    ^ ( long 9 )
}

@ bound_whole ( Vec String ) a b c → ?String {
    : ( Vec String ) v ? c a ( names 5 )
    : ?String e ( vec_get [String] v 0 )
    ^ e
}

@ wrapped Box b b c → ?String {
    : ~ ( Vec String ) v ( names 5 )
    ? c { = v . b items } {}
    ?? ( vec_get [String] v 0 ) { T x → { ^ @ ?String { T x } } F → {} }
    ^ @ ?String { F }
}

@ of_a_local ( Vec String ) a b c → String {
    : Box mine @ Box { ( names 7 ) 1 }
    : ~ ( Vec String ) v a
    ? c { = v . mine items } {}
    ?? ( vec_get [String] v 1 ) { T x → { ^ x } F → {} }
    ^ ( long 9 )
}

@ in_a_loop Box b → String {
    : ~ ( Vec String ) v ( names 5 )
    : ~ i k 0
    ~ < k 3 {
        ?? ( vec_get [String] v 0 ) { T x → { ? == k 2 { ^ x } {} } F → {} }
        = v . b items
        = k + k 1
    }
    ^ ( long 9 )
}

@ want i got s what → v {
    ? != got 33 { ( nurl_eprint `probe check failed: ` ) ( nurl_eprintln what ) } {}
}

@ whole Box b s what → v {
    ( want ( string_len ( vec_at [String] . b items 0 ) ) what )
    ( want ( string_len ( vec_at [String] . b items 1 ) ) what )
}

@ olen ? String o → i { ^ ?? o { T x → ( string_len x ) F → -1 } }

@ round b c → v {
    : Box b @ Box { ( names 1 ) 2 }
    ( want ( string_len ( assigned b ) ) `assigned` )
    ( whole b `the Vec after assigned` )
    ( want ( string_len ( assigned_on_some_runs b c ) ) `assigned_on_some_runs` )
    ( whole b `the Vec after assigned_on_some_runs` )
    ( want ( string_len ( joined . b items c ) ) `joined` )
    ( whole b `the Vec after joined` )
    ( want ( olen ( bound_whole . b items c ) ) `bound_whole` )
    ( whole b `the Vec after bound_whole` )
    ( want ( olen ( wrapped b c ) ) `wrapped` )
    ( whole b `the Vec after wrapped` )
    ( want ( string_len ( of_a_local . b items c ) ) `of_a_local` )
    ( whole b `the Vec after of_a_local` )
    ( want ( string_len ( in_a_loop b ) ) `in_a_loop` )
    ( whole b `the Vec after in_a_loop` )
}

@ main → i { ( round T ) ( round F ) ^ 0 }
