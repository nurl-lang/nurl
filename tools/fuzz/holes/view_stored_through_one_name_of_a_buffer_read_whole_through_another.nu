// view_stored_through_one_name_of_a_buffer_read_whole_through_another: `k` and `y` are second names of one field, and a view of a local is stored into its Vec through `k`; the local ends, and `y` is handed on whole.
// The view was asked for where `k` was read, or a field of `y`; a whole read of `y` looked at what `y` itself was given alone. It holds what the place it is a name of holds.
// main 4552f6ad9: accepted (ASan: heap-use-after-free), with the field given a new value before the store (AGORA-1560's program) and without.
// map: §2.10 | A2 | rejected | - | AGORA-1560: a second name read whole holds the views stored into its place through another
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

: P { ( Vec s ) v i n }

: O { P p i n }

@ mk → P {
    : ( Vec s ) v ( vec_new [s] )
    ( vec_push [s] v `first` )
    ^ @ P { v 1 }
}

@ show P x → v { ( nurl_println ( vec_at [s] . x v 0 ) ) }

@ main → i {
    : ~ O o @ O { ( mk ) 1 }
    : ~ P k . o p
    : ~ P y . o p
    = . o p ( mk )
    {
        : String loc ( string_from `a text long enough to be on the heap for sure` )
        ( vec_set [s] . k v 0 ( string_data loc ) )
    }
    ( show y )
    ^ 0
}
