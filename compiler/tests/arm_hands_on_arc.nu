// An arm that hands on a value whose type holds an `Arc` or a `Shared` ends
// its own payload all the same, in an `unsafe` function too: either owns its
// state, so it holds an address only where that state can (AGORA-2094).
$ `stdlib/std/arc.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

: Inner { ( Vec i ) xs }

: Outer { ( Arc Inner ) inner }

@ made b yes → ?( Arc Outer ) {
    ? ! yes { ^ @ ?( Arc Outer ) { F } } {}
    : ( Vec i ) xs ( vec_new [i] )
    ( vec_push [i] xs 7 )
    ^ @ ?( Arc Outer ) { T ( arc_new [Outer] @ Outer { ( arc_new [Inner] @ Inner { xs } ) } ) }
}

unsafe @ inner_of b yes → ?( Arc Inner ) {
    : s room ( nurl_alloc 8 )
    ( nurl_free room )
    ^ ?? ( made yes ) {
        T a → @ ?( Arc Inner ) { T ( arc_clone [Inner] . ( arc_get [Outer] a ) inner ) }
        F → @ ?( Arc Inner ) { F }
    }
}

@ main → i {
    : ~ i n 0
    ~ < n 3 {
        ?? ( inner_of != n 1 ) {
            T a → { ( nurl_print ( nurl_str_cat3 `numbers ` ( nurl_str_int ( vec_len [i] . ( arc_get [Inner] a ) xs ) ) `\n` ) ) }
            F → { ( nurl_print `none\n` ) }
        }
        = n + n 1
    }
    ^ 0
}
