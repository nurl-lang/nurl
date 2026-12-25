// slice_of_readers_in_a_block_released_before_what_it_reads_runs_clean: a block released its slices last of all, and their elements' destructors read a freed String.
// map: §1 | A2 | runs-clean | - | AGORA-1813
$ `stdlib/core/string.nu`

: W { s v }

% Drop W { @ drop W w → v { ( nurl_println . w v ) } }

@ view String a → W { ^ @ W { ( string_data a ) } }

@ main → i {
    ? T {
        : String a ( string_from `text of its own` )
        : [W xs [W | ( view a )]
    } {}
    ^ 0
}
