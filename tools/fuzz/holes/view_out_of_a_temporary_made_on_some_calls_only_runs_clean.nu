// view_out_of_a_temporary_made_on_some_calls_only_runs_clean: `: s p . ( either a F ) v`: `p` views the text of the value the call made, which has an owner to the end of the scope (AGORA-2226); it ended with the statement.
// main 6ba8faeee: heap-use-after-free (ASan) (AGORA-1842).
// map: §7.6 | A2 | runs-clean | - | AGORA-2226: a field that may view what a read of it leaves behind keeps the temporary whole to the end of its scope, a result that is the caller's own on some calls too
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
