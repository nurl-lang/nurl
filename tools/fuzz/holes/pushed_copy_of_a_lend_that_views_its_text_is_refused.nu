// pushed_copy_of_a_lend_that_views_its_text_is_refused: `= m ( same a )  ( vec_push w m )` counted as a move of `a`; the element is a copy that views the text of `a`.
// Closed (AGORA-1842): the engine and check.py say copy where the code does (eng_gives_copy).
// main 6ba8faeee: heap-use-after-free (ASan).
// map: §2.10 | A1 | rejected | - | a copy of a lent value that views its own part views the lender's
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: V { String t s v }

@ mk i n → V { : String t ( string_from ( nurl_str_cat `a text that is on the heap ` ( nurl_str_int n ) ) ) : s v ( string_data t ) ^ @ V { t v } }

@ same V x → V { ^ x }

@ main → i {
    : ~ V a ( mk 1 )
    : ( Vec V ) w ( vec_new [V] )
    : ~ V m ( mk 3 )
    = m ( same a )
    ( vec_push [V] w m )
    = a ( mk 4 )
    ?? ( vec_get [V] w 0 ) { T x → { ( nurl_println . x v ) } F → {} }
    ^ 0
}
