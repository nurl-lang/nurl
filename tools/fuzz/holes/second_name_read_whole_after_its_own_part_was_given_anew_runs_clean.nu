// second_name_read_whole_after_its_own_part_was_given_anew_runs_clean: a second name of a field stores a view of a local into the field's Vec, and is given a Vec of its own there after the local is gone: the name, read whole, does not hold the old view.
// The twin of view_stored_through_one_name_of_a_buffer_read_whole_through_another: what a name's place holds is the name's too, but for the parts the name was given anew on every path.
// map: §2.10 | A2 | runs-clean | - | AGORA-1560: a second name read whole does not hold what a part it replaced held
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
    {
        : String loc ( string_from `a text long enough to be on the heap for sure` )
        ( vec_set [s] . k v 0 ( string_data loc ) )
    }
    : ( Vec s ) fresh ( vec_new [s] )
    ( vec_push [s] fresh `second` )
    = . k v fresh
    ( show k )
    ^ 0
}
