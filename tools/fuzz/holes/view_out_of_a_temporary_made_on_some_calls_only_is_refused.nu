// view_out_of_a_temporary_made_on_some_calls_only_is_refused: `: s p . ( either a F ) v`: the value the call made ends with the statement, and `p` viewed its text.
// Closed (AGORA-1842): a result that is the caller's own on some calls ends its parts with its statement (the engine's `drop`).
// main 6ba8faeee: heap-use-after-free (ASan).
// map: §2.10 | A1 | rejected | - | a view of a temporary does not outlive its statement
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: V { String t s v }

@ mk i n → V { : String t ( string_from ( nurl_str_cat `a text that is on the heap ` ( nurl_str_int n ) ) ) : s v ( string_data t ) ^ @ V { t v } }

@ either V x b c → V { ? c { ^ x } {} ^ ( mk 5 ) }

@ main → i {
    : V a ( mk 1 )
    : s p . ( either a F ) v
    ( nurl_println p )
    ^ 0
}
