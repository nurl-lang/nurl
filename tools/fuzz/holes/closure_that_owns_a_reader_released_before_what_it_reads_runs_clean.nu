// closure_that_owns_a_reader_released_before_what_it_reads_runs_clean: the environments of a scope's closures went after everything else.
// map: §1 | A2 | runs-clean | - | AGORA-1813
$ `stdlib/core/string.nu`

: W { s v }

% Drop W { @ drop W w → v { ( nurl_println . w v ) } }

@ view String a → W { ^ @ W { ( string_data a ) } }

@ keep sink W w → ( @ v ) { ^ \ → v { ( nurl_print . w v ) } }

@ main → i {
    : String a ( string_from `text of its own` )
    : ( @ v ) h ( keep ( view a ) )
    ? T { : String b ( string_from `and of another` ) : ( @ v ) g ( keep ( view b ) ) } {}
    ^ 0
}
