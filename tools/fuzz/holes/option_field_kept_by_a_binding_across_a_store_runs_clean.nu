// option_field_kept_by_a_binding_across_a_store_runs_clean: AGORA-1446: a binding of an option field, read after the field is given another value
// The store released the old option while the binding still read it. The binding takes the old one over now, as it does a String field's.
// map: §7.6 | A2 | runs-clean | - | AGORA-1446: the store under a binding of an option field freed what the binding read
$ `stdlib/core/string.nu`

: Q { ? String o i n }

@ mk → ?String { ^ @ ?String { T ( string_from `a payload long enough for the heap` ) } }

@ rd ? String o → i { ^ ?? o { T x → ( string_len x ) F → 0 } }

@ main → i {
    : ~ Q r @ Q { ( mk ) 1 }
    : ?String o . r o
    = . r o ( mk )
    ( nurl_println_int + ( rd o ) ( rd . r o ) )
    ^ 0
}
