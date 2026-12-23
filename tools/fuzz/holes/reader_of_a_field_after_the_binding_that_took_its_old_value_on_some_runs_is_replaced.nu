// reader_of_a_field_after_the_binding_that_took_its_old_value_on_some_runs_is_replaced: a store to
// a field hands the old value to the first binding that reads it. Where `a`
// may read another field, the next one, `b`, takes it on those runs, and `c`
// goes on reading what `b` holds: once `b` is given a new value, `c` is gone.
// map: §7.6 | A3 | rejected | - | a later reader borrows from every binding that may have taken the old value
$ `stdlib/core/string.nu`

: Held { String t i n }

@ mk → String { ^ ( string_from `a text of its own, long enough` ) }

@ f b p → i {
    : ~ Held h @ Held { ( mk ) 1 }
    : Held o @ Held { ( mk ) 2 }
    : ~ String a ? p . h t . o t
    : ~ String b . h t
    : ~ String c . h t
    = . h t ( mk )
    = b ( mk )
    ^ + ( string_len a ) ( string_len c )
}

@ main → i { ^ + ( f T ) ( f F ) }
