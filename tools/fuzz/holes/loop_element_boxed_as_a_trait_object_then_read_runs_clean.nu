// loop_element_boxed_as_a_trait_object_then_read_runs_clean: AGORA-1073 guard — the box of a loop's element holds a copy, so the element is read after the box is made and the container's elements are grown after the loop (the walk recorded the box as a move of the element: `use of moved value 'x'`)
// map: §2.5 | A2 | runs-clean | - | AGORA-1073 guard: a loop's element read after it was boxed as a trait object, the container grown after the loop
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

% Show [T] {
    @ show T self → i
}

: Bag { ( Vec String ) items i n }

% Show Bag { @ show Bag b → i { ^ ( vec_len [String] . b items ) } }

@ main → i {
    : ( Vec Bag ) t ( vec_new [Bag] )
    : ~ ( Vec String ) v ( vec_new [String] )
    ( vec_push [String] v ( string_from `a string long enough for a heap buffer of its own` ) )
    ( vec_push [Bag] t @ Bag { v 1 } )
    : ~ i n 0
    ~ x t {
        : %Show d ( dyn Show x )
        = n + n ( show d )
        = n + n . x n
        = n + n ( vec_len [String] . x items )
    }
    ~ z t { ( vec_push [String] . z items ( string_from `one more string long enough for the heap` ) ) }
    ~ z t { = n + n ( vec_len [String] . z items ) }
    ( nurl_println_int n )
    ^ 0
}
