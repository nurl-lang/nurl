// rc_value_holding_a_weak_on_its_own_block_dropped_by_its_last_handle_runs_clean: a tree whose child holds a `Weak` on its parent (the back-edge docs/MEMORY.md §7.7 recommends); the parent's last handle goes.
// Guard for AGORA-1064: the strong handles hold one of `weak` together and give it up after the value is dropped, so the child's `Weak`, dropped inside the parent's value, finds the block held. Before, the count was already zero, the `Weak` took `weak` to zero and freed the block, and the drop it ran in read `weak` and `cc` from freed memory and freed it again.
// main 55ee3d5: accepted, heap-use-after-free READ in nurl__rc_finish under nurl_rc_drop_value.
// map: §7.7 | B | runs-clean | - | AGORA-1064 guard: a value that holds a Weak on its own block (a child's back-edge to its parent) is dropped by the block's last strong handle, and the block is freed once, after the value
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/rc.nu`

// Its destructor allocates: the block the drop above it had freed was
// handed to it.
: Probe { ( Rc ( Vec i ) ) out }

% Drop Probe {
    @ drop Probe p → v { ( rc_set [( Vec i )] . p out ( vec_zeroed [i] 8 ) ) }
}

: TNode { i id ? ( Weak TNode ) parent Probe probe ( Vec ( Rc TNode ) ) kids }

@ tree ( Rc ( Vec i ) ) out → i {
    : ( Rc TNode ) root ( rc_new [TNode] @ TNode { 1 @ ?( Weak TNode ) { F } @ Probe { ( rc_clone [( Vec i )] out ) } ( vec_new [( Rc TNode )] ) } )
    : TNode nr ( rc_get [TNode] root )
    ( vec_push [( Rc TNode )] . nr kids ( rc_new [TNode] @ TNode { 2 @ ?( Weak TNode ) { T ( rc_downgrade [TNode] root ) } @ Probe { ( rc_clone [( Vec i )] out ) } ( vec_new [( Rc TNode )] ) } ) )
    ^ 7
}

@ main → i {
    : ( Rc ( Vec i ) ) out ( rc_new [( Vec i )] ( vec_new [i] ) )
    : i t ( tree out )
    : ( Vec i ) z ( rc_get [( Vec i )] out )
    ? != ( vec_len [i] z ) 8 { ^ 1 } {}
    : ~ i k 0
    ~ < k 8 {
        ? != ( vec_at [i] z k ) 0 { ^ 2 } {}
        = k + k 1
    }
    ^ 0
}
