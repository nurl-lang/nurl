// views_of_a_binding_moved_on_some_paths_end_with_its_new_value_is_refused: `a` moved on one path only and then given another value: its old value ends there on the other path, but what viewed it was not told.
// Closed (AGORA-1842): the replaced value ends its views where it was moved on some paths only (stmt_assign).
// main 6ba8faeee: heap-use-after-free (ASan).
// map: §2.10 | A1 | rejected | - | a view ends when what it views is given another value
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: V { String t s v }

@ mk i n → V { : String t ( string_from ( nurl_str_cat `a text that is on the heap ` ( nurl_str_int n ) ) ) : s v ( string_data t ) ^ @ V { t v } }

@ same V x → V { ^ x }

@ f b c → v {
    : ~ V a ( mk 1 )
    : ~ V m ( mk 2 )
    = m ( same a )
    ? c { = m a } {}
    : ( Vec V ) w ( vec_new [V] )
    ( vec_push [V] w m )
    = a ( mk 3 )
    ?? ( vec_get [V] w 0 ) { T x → { ( nurl_println . x v ) } F → {} }
}

@ main → i { ( f F ) ^ 0 }
