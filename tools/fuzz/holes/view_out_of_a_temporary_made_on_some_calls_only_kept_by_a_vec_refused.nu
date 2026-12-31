// view_out_of_a_temporary_made_on_some_calls_only_kept_by_a_vec_refused: `( vec_push [s] z . ( either a c ) v )` in a loop: the value the call made on some rounds ends with its round, and `z` keeps a view of its text.
// map: §2.10 | A1 | rejected | - | AGORA-2226: a view of a temporary does not outlive the scope it was made in (AGORA-1842)
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: V { String t s v }

@ mk i n → V { : String t ( string_from ( nurl_str_cat `a text that is on the heap ` ( nurl_str_int n ) ) ) : s v ( string_data t ) ^ @ V { t v } }

@ either V x b c → V { ? c { ^ x } {} ^ ( mk 5 ) }

@ main → i {
    : V a ( mk 1 )
    : ( Vec s ) z ( vec_new [s] )
    : ~ i k 0
    ~ < k 4 { ( vec_push [s] z . ( either a == % k 2 0 ) v ) = k + k 1 }
    ( nurl_println ( vec_at [s] z 1 ) )
    ^ 0
}
