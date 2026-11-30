// field_of_a_loop_element_handed_to_a_sink_then_the_container_read: AGORA-1073 — after `~ x t { ( gone . x name ) }` the elements are read back: refused, the loop took `t` over and it is moved (it was a runs-clean guard of agora #587: a String field read back empty; an Rc field read back through a null block)
// map: §2.5 | A2 | rejected | - | AGORA-1073: the container read after a loop moved a field of each element out (was agora #587's runs-clean guard)
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: P { String name i n }
: Q { P inner i k }

@ gone sink String a → v {}

@ main → i {
    : ( Vec P ) t ( vec_new [P] )
    ( vec_push [P] t @ P { ( string_from `a struct element whose field is handed to a sink` ) 1 } )
    ( vec_push [P] t @ P { ( string_from `a second struct element, long enough for the heap` ) 2 } )
    ~ x t { ( gone . x name ) }
    ( nurl_println_int ( string_len . ( vec_at [P] t 0 ) name ) )
    ( nurl_println_int . ( vec_at [P] t 1 ) n )
    ^ 0
}
