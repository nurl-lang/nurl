// slice_that_views_an_older_slices_elements_runs_clean: two owned slices went the oldest first, at the function's own end too.
// map: §1 | A2 | runs-clean | - | AGORA-1813
$ `stdlib/core/string.nu`

: W { s v }

% Drop W { @ drop W w → v { ( nurl_println . w v ) } }

@ view String a → W { ^ @ W { ( string_data a ) } }

@ main → i {
    : [String a [String | ( string_from `text of its own` )]
    : [W xs [W | ( view . a 0 )]
    ^ 0
}
