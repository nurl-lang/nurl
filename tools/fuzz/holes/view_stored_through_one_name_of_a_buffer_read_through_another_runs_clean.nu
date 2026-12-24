// view_stored_through_one_name_of_a_buffer_read_through_another_runs_clean: as view_stored_through_one_name_of_a_buffer_read_whole_through_another, the local outliving every read; and a part taken out through a second name and given a new value there, whose place still holds the old handle until the whole is put back, is no view the second name holds.
// map: §2.10 | A2 | runs-clean | - | AGORA-1560: a second name read whole while the view it shares is good, and one given a new part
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

: Slot { i id ( Vec i ) body }

unsafe @ get_slot ( Vec Slot ) t i k → Slot {
    : *Slot sp ( vec_data [Slot] t )
    ^ . sp k
}

unsafe @ put_slot ( Vec Slot ) t i k Slot s → v {
    : *Slot sp ( vec_data [Slot] t )
    ( mem_put_back s )
    = . sp k s
}

@ take_body ( Vec Slot ) t i k → ( Vec i ) {
    : Slot s ( get_slot t k )
    : ( Vec i ) out . s body
    = . s body ( vec_new [i] )
    ( put_slot t k s )
    ^ out
}

@ main → i {
    : ~ O o @ O { ( mk ) 1 }
    : String loc ( string_from `a text long enough to be on the heap for sure` )
    : ~ P k . o p
    : ~ P y . o p
    ( vec_set [s] . k v 0 ( string_data loc ) )
    ( show y )
    ( show . o p )
    : ( Vec Slot ) t ( vec_new [Slot] )
    : ( Vec i ) b ( vec_new [i] )
    ( vec_push [i] b 7 )
    ( vec_push [Slot] t @ Slot { 1 b } )
    : ( Vec i ) got ( take_body t 0 )
    ( nurl_println_int ( vec_at [i] got 0 ) )
    ^ 0
}
