// loop_elements_boxed_as_trait_objects_over_a_borrowed_vec_runs_clean: AGORA-1073 guard — `( dyn Show x )` of a loop's element copies it into the box: the loop moves nothing out, so it may run over a borrowed parameter, and the caller writes through every element after
// map: §2.5 | A2 | runs-clean | - | AGORA-1073 guard: a loop that boxes its elements as trait objects copies them, over a borrowed Vec
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

% Show [T] {
    @ show T self → i
}

% Show String { @ show String x → i { ^ ( string_len x ) } }

@ collect ( Vec String ) t → ( Vec % Show ) {
    : ~ ( Vec % Show ) out ( vec_new [% Show] )
    ~ x t { ( vec_push [% Show] out ( dyn Show x ) ) }
    ^ out
}

@ main → i {
    : ( Vec String ) t ( vec_new [String] )
    ( vec_push [String] t ( string_from `first string long enough for a heap buffer here` ) )
    ( vec_push [String] t ( string_from `second string long enough for a heap buffer here` ) )
    : ( Vec % Show ) o ( collect t )
    ~ z t { ( string_push_str z ` and a tail` ) }
    : ~ i n 0
    ~ d o { = n + n ( show d ) }
    ~ z t { = n + n ( string_len z ) }
    ( nurl_println_int n )
    ^ 0
}
