// A view handed one binding on per round, along more bindings than the loop's
// check takes rounds for most programs, and read while its owner stands still:
// accepted, and each binding holds what the rounds gave it (AGORA-1448). The
// owner is changed once the views are given a value of their own again.
$ `stdlib/core/string.nu`

: V { s p }

@ run i rounds → v {
    : ~ String x ( string_from `text on the heap` )
    : ~ V v0 @ V { `start` }
    : ~ V v1 @ V { `start` }
    : ~ V v2 @ V { `start` }
    : ~ V v3 @ V { `start` }
    : ~ V v4 @ V { `start` }
    : ~ V v5 @ V { `start` }
    : ~ V v6 @ V { `start` }
    : ~ V v7 @ V { `start` }
    : ~ V v8 @ V { `start` }
    : ~ V v9 @ V { `start` }
    : ~ V v10 @ V { `start` }
    : ~ V v11 @ V { `start` }
    : ~ V v12 @ V { `start` }
    : ~ V v13 @ V { `start` }
    : ~ i r 0
    ~ < r rounds {
        = v13 v12
        = v12 v11
        = v11 v10
        = v10 v9
        = v9 v8
        = v8 v7
        = v7 v6
        = v6 v5
        = v5 v4
        = v4 v3
        = v3 v2
        = v2 v1
        = v1 v0
        = v0 @ V { ( string_data x ) }
        = r + r 1
    }
    ( nurl_print . v0 p ) ( nurl_print `, ` )
    ( nurl_print . v12 p ) ( nurl_print `, ` )
    ( nurl_print . v13 p ) ( nurl_print `\n` )
    = v0 @ V { `end` }
    = v1 @ V { `end` }
    = v2 @ V { `end` }
    = v3 @ V { `end` }
    = v4 @ V { `end` }
    = v5 @ V { `end` }
    = v6 @ V { `end` }
    = v7 @ V { `end` }
    = v8 @ V { `end` }
    = v9 @ V { `end` }
    = v10 @ V { `end` }
    = v11 @ V { `end` }
    = v12 @ V { `end` }
    = v13 @ V { `end` }
    ( string_push_str x ` and more of it` )
    ( nurl_print . v13 p ) ( nurl_print `, ` ) ( nurl_print ( string_data x ) ) ( nurl_print `\n` )
}

@ main → i {
    ( run 0 )
    ( run 13 )
    ( run 14 )
    ^ 0
}
