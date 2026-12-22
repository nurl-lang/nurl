// view_handed_along_fourteen_bindings_by_a_loop: a loop hands a view of `x` one binding on per round; the 14th binding holds it after 14 rounds and reads it after `x` grew. The check of a loop stopped after 12 rounds and took an unsettled state for the loop's.
// Closed: a loop is checked until a round adds nothing, however many rounds that takes (nurlc's stmt_loop / stmt_foreach, check.py's loop / foreach; AGORA-1448).
// Valgrind: invalid read in the block realloc freed (main).
// map: §2.10 | A2 | rejected | - | AGORA-1448: a view handed along 14 bindings by a `~ cond` loop, read after its owner grew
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
