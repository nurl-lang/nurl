// uncopyable_in_param_in_a_nested_returned_literal_beside_a_fresh_field: the control of uncopyable_in_param_in_a_nested_returned_literal_lent_runs_clean - the nested literal holds a fresh String beside the `in` parameter it names whole, a `% Drop` value with no copy. A struct is dropped whole, so handed back it would own the String and only borrow the parameter: the caller would release the parameter twice, or the String never.
// map: §7.6 | A2 | rejected | - | AGORA-877: a nested literal lends an uncopyable parameter on only where it holds nothing of its own - control
$ `stdlib/core/string.nu`

: D { String s }

% Drop D { @ drop D d → v { ( nurl_println `drop` ) } }

: K { D d String t }

: KK { K k i m }

@ wrap D p → KK { ^ @ KK { @ K { p ( string_from `a fresh string long enough for the heap` ) } 1 } }

@ main → i {
    : D x @ D { ( string_from `a value long enough to own a heap buffer here` ) }
    : KK r ( wrap x )
    ( nurl_println ( string_data . . r k t ) )
    ( nurl_println ( string_data . x s ) )
    ^ 0
}
