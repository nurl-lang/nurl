// The `~ x C` loop's form of diag_loop_carries_view_past_many_bindings: each
// element's round hands the view one binding on (AGORA-1448).
$ `stdlib/core/string.nu`

: V { s p }

@ main → i {
    : ~ String x ( string_from `first text that lives on the heap` )
    : [i rounds [i | 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16]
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
    ~ e rounds {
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
    }
    ( string_push_str x `a push that makes the text move to a larger block, so that the old one is freed: xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx` )
    ( nurl_print . v13 p )
    ^ 0
}
