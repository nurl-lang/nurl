// field_of_a_loop_element_handed_to_a_sink_after_the_container_grew: AGORA-1073 — the container grows through a second name inside the loop that hands a field of its element to a sink: refused, the loop took the container over where it started and that name ended (it was a runs-clean guard of agora #587's slot lookup)
// map: §2.5 | A2 | rejected | - | AGORA-1073: the container grown through a second name inside a loop that moves a field of its element out (was agora #587's runs-clean guard)
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: P { String name i n }
: Q { P inner i k }

@ gone sink String a → v {}

@ main → i {
    : ( Vec P ) t ( vec_new [P] )
    ( vec_push [P] t @ P { ( string_from `a struct element whose field is handed to a sink` ) 1 } )
    ( vec_push [P] t @ P { ( string_from `a second struct element, long enough for the heap` ) 2 } )
    : ~ ( Vec P ) cur t
    ~ x t {
        : ~ i n 0
        ~ < n 64 { ( vec_push [P] cur @ P { ( string_from `grow` ) n } ) = n + n 1 }
        ( gone . x name )
        break
    }
    ^ 0
}
