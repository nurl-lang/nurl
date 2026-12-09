// cursor_repointed_at_an_inner_blocks_local_read_after_it: a `: ~` view cursor re-pointed at a view of an inner block's local, read after the block
// Control for cursor_repointed_at_an_inner_blocks_local_used_there_runs_clean: the read after the local ended is refused, where it is read.
// Refused by the borrow walk and by the ownership engine alike.
// map: §2.10 | A1 | rejected | - | AGORA-877 control: a cursor re-pointed at an inner block's local, read after the block ends it
$ `stdlib/core/string.nu`

@ main → i {
    : String keep ( string_from `the outer string, which outlives the cursor` )
    : ~ s p ( string_data keep )
    ? T { : String x ( string_from `the inner string, released with its block` ) = p ( string_data x ) } {}
    ( nurl_println p )
    ^ 0
}
