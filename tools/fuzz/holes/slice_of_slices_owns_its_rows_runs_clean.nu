// slice_of_slices_owns_its_rows_runs_clean: `: [[Bomb xss [[Bomb | ( row `a` ) ( row `b` )]`: the outer slice releases each row, and each row its elements; a row handed to a `sink` is a copy
// main ec5b67431: the rows and their elements leaked, and a row handed over twice was released twice.
// map: §7.6 | A2 | runs-clean | - | AGORA-1204, AGORA-1509: the elements of a slice of slices belong to it
$ `stdlib/core/string.nu`

: Bomb { String t }

@ row s a → [Bomb { ^ [Bomb | @ Bomb { ( string_from a ) }] }
@ eat sink [i a → i { ^ . a length }
@ main → i {
    : [[Bomb xss [[Bomb | ( row `one long string on the heap` ) ( row `two long string on the heap` )]
    ( nurl_println_int . xss length )
    : [[i xs [[i | [i | 3 4 5]]
    : i k 0
    : ~ i n 0
    ~ < n 2 { ( nurl_println_int ( eat . xs k ) ) = n + n 1 }
    ( nurl_println_int . . xs k length )
    ^ 0
}
