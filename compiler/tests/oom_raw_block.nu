// oom_raw_block.nu — a block libc cannot provide is never handed out.
//
// `raw_block` (under `cell_new`, `Set`, `Arena`, `sort`, ...) kept malloc's
// NULL together with the size it was asked for, so a write the cell's bounds
// check let through landed at address `off`. Out of memory now aborts with
// the runtime's report before the cell exists. The size is far past what
// any allocator serves, so malloc answers NULL on every host. Under the
// sanitizers the oom_* tests run with allocator_may_return_null=1, so ASan's
// malloc answers NULL too instead of reporting the size itself.

$ `stdlib/core/cell.nu`

@ main → i {
    ( puts `asking for a cell no allocator can serve` )
    : Cell c ( cell_new 4611686018427387904 )
    ( cell_write_u8 c 4096 1 )
    ( puts `unreachable: the cell was handed out` )
    ^ 0
}
