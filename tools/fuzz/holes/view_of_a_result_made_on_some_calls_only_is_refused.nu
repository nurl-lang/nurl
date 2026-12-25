// view_of_a_result_made_on_some_calls_only_is_refused: a function that hands back its argument on some calls and on others a value of its own that views its own text: the checkers forgot that view, and it outlived the text.
// Closed (AGORA-1842): what a result holds of its own parts is told on every kind of result (SM_SELFHOLDS, eng_apply_call_do).
// main f6dc9879f: heap-use-after-free at the read of `p` (ASan).
// map: §2.10 | A1 | rejected | - | a view of a value ends when the value is given another
$ `stdlib/core/string.nu`

: V { String t s v }

@ mk i n → V { : String t ( string_from ( nurl_str_cat `a text that is on the heap ` ( nurl_str_int n ) ) ) : s v ( string_data t ) ^ @ V { t v } }

@ either V x b c → V { ? c { ^ x } {} ^ ( mk 5 ) }

@ main → i {
    : V a ( mk 1 )
    : ~ V r ( either a F )
    : s p . r v
    = r ( mk 44 )
    ( nurl_println p )
    ^ 0
}
