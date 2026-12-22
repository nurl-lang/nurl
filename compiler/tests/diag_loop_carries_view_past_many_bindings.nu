// A loop hands a view one binding on per round. After 14 rounds the last of
// 14 bindings holds a view of `x`, and the push below moves the buffer that
// view reads (AGORA-1448). The check of a loop stopped after 12 rounds and
// took the state it had for the loop's: the program compiled and printed
// freed memory.
$ `stdlib/core/string.nu`

: V { s p }

@ main → i {
    : ~ String x ( string_from `first text that lives on the heap` )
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
    ~ < r 100 {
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
    ( string_push_str x `a push that makes the text move to a larger block, so that the old one is freed: xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx` )
    ( nurl_print . v13 p )
    ^ 0
}
