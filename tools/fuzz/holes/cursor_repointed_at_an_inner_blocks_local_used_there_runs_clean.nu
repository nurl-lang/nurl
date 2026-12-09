// cursor_repointed_at_an_inner_blocks_local_used_there_runs_clean: a `: ~` view cursor re-pointed, by a call or a join, at a view of an inner block's local and read only inside that block
// Guard: the cursor borrows whatever it is pointed at now; only a use of it after the local ended is an error (A1's `assign`, then `kill` at the use), as the borrow walk has it. The ownership engine refused the re-point itself (AGORA-877).
// main 245c213 with --engine-answers --walk-raw-only: refused ("views a value that is released before it leaves"); the default build: accepted, clean.
// map: §2.10 | A1 | runs-clean | - | AGORA-877: a cursor re-pointed at an inner block's local, used only inside that block
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ by_call → i {
    : String keep ( string_from `the outer string, which outlives the cursor` )
    : ~ s p ( string_data keep )
    ? T { : String x ( string_from `the inner string, released with its block` ) = p ( string_data x ) ( nurl_println p ) } {}
    ^ 0
}

@ by_join b first → i {
    : ( Vec u ) other ( vec_zeroed [u] 4 )
    : ~ ( Slice u ) w ( slice_from_vec [u] other )
    {
        : ( Vec u ) kb ( vec_zeroed [u] 3 )
        = w ? first ( slice_prefix [u] ( slice_from_vec [u] kb ) 1 ) ( slice_prefix [u] ( slice_from_vec [u] kb ) 2 )
        ( nurl_println_int ( slice_len [u] w ) )
    }
    ^ 0
}

@ main → i {
    ( by_call )
    ( by_join T )
    ( by_join F )
    ^ 0
}
