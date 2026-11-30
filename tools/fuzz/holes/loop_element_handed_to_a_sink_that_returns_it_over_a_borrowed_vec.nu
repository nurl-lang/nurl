// loop_element_handed_to_a_sink_that_returns_it_over_a_borrowed_vec: AGORA-1073 — `: String y ( keep x )`, `keep` a `sink` that hands its argument back: the element is taken out of the borrowed Vec all the same (the result owns it), and the caller writes through the emptied slot after; refused where the element is handed over
// map: §2.5 | A2 | rejected | - | AGORA-1073: a loop's element handed to a sink that returns it, over a borrowed Vec the caller writes through after
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ keep sink String s → String { ^ s }

@ work ( Vec String ) t → i {
    : ~ i n 0
    ~ x t {
        : String y ( keep x )
        = n + n ( string_len y )
    }
    ^ n
}

@ main → i {
    : ( Vec String ) t ( vec_new [String] )
    ( vec_push [String] t ( string_from `a long enough string to live on the heap, not inline` ) )
    : i a ( work t )
    ~ z t { ( string_push_str z `tail` ) }
    ~ z t { ( nurl_println ( string_data z ) ) }
    ^ 0
}
