// deep_copy_whose_handle_clone_panics_at_every_call_runs_clean: the library's deep copies — vec_clone, vec_extend, vec_extend_range, slice_to_vec, Deque_clone, BTree_clone, Box_clone — of a package handle type whose own `_clone` panics at its k-th call, under `recover`, for every k; the copies made before the panic are dropped, each once.
// Guard for AGORA-1083: each routine wrote its copies into raw storage it counted only after the loop (a Vec's `len`, a node's `nkeys`, a Deque or a BTree root built and installed last, a Box's block allocated first). A copy hook that panicked left every copy made before it to nobody: leaked. Now each copy is counted as it is stored, a BTree's nodes are in their slots before they are filled, and a Box's copy is made before its block.
// main 8d3baa3: accepted, LeakSanitizer reports the copies (the Tok blocks) for every routine.
// map: §7.2 | B | runs-clean | - | AGORA-1083 guard: a library deep copy whose element's own `_clone` panics at any call; every copy made is dropped once, nothing leaks
$ `stdlib/std/panic.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/box.nu`
$ `stdlib/std/deque.nu`
$ `stdlib/std/btree.nu`
$ `stdlib/std/cmp.nu`

: ~ i g_left 0
: ~ i g_live 0

// A package's handle: it owns a heap String, and its copy is its own code.
: Tok { String tag i id }

@ Tok_drop sink Tok t → v { = g_live - g_live 1 }

@ Tok_clone Tok t → Tok {
    = g_left - g_left 1
    ? == g_left 0 { ( panic `clone panics` ) } {}
    = g_live + g_live 1
    ^ @ Tok { ( string_from `a tag long enough for the heap` ) . t id }
}

@ tok i id → Tok {
    = g_live + g_live 1
    ^ @ Tok { ( string_from `a tag long enough for the heap` ) id }
}

@ toks i n → ( Vec Tok ) {
    : ( Vec Tok ) v ( vec_new [Tok] )
    : ~ i q 0
    ~ < q n { ( vec_push [Tok] v ( tok q ) ) = q + q 1 }
    ^ v
}

@ do_vec_clone ( Vec Tok ) v → v { : ( Vec Tok ) c ( vec_clone [Tok] v ) }

@ do_vec_extend ( Vec Tok ) v → v { : ( Vec Tok ) d ( toks 2 ) ( vec_extend [Tok] d v ) }

@ do_vec_extend_range ( Vec Tok ) v → v { : ( Vec Tok ) d ( toks 2 ) ( vec_extend_range [Tok] d v 1 7 ) }

@ do_slice_to_vec ( Vec Tok ) v → v { : ( Vec Tok ) c ( slice_to_vec [Tok] ( slice_from_vec [Tok] v ) ) }

@ do_deque ( Deque Tok ) d → v { : ( Deque Tok ) c ( Deque_clone [Tok] d ) }

@ do_btree ( BTree i Tok ) m → v { : ( BTree i Tok ) c ( BTree_clone [i Tok] m ) }

@ do_box ( Box Tok ) b → v { : ( Box Tok ) c ( Box_clone [Tok] b ) }

// Run `f` with the copy panicking at call k, for k = 1, 2, … until a run
// finishes; the live count must be back where it was after each.
@ sweep s what ( @ v ) f → v {
    : i base g_live
    : ~ i k 1
    : ~ b done F
    : ~ i bad 0
    ~ ! done {
        = g_left k
        : !v PanicInfo r ( recover f )
        = g_left -1
        ?? r { T _ → { = done T } F _ → {} }
        ? != g_live base { = bad + bad 1 } {}
        = k + k 1
    }
    : String o ( string_from what )
    ( string_push_str o `: swept ` )
    ( string_push_int o - k 1 )
    ( string_push_str o ? == bad 0 ` calls, every copy dropped once` ` calls, COPIES LEFT` )
    ( nurl_println ( string_data o ) )
}

@ main → i {
    {
        : ( Vec Tok ) v ( toks 8 )
        ( sweep `vec_clone` \ → v { ( do_vec_clone v ) } )
        ( sweep `vec_extend` \ → v { ( do_vec_extend v ) } )
        ( sweep `vec_extend_range` \ → v { ( do_vec_extend_range v ) } )
        ( sweep `slice_to_vec` \ → v { ( do_slice_to_vec v ) } )
        : ( Deque Tok ) d ( deque_new [Tok] )
        : ~ i q 0
        ~ < q 8 { ( deque_push_back [Tok] d ( tok q ) ) = q + q 1 }
        ( sweep `Deque_clone` \ → v { ( do_deque d ) } )
        : ( BTree i Tok ) m ( btree_new [i Tok] )
        = q 0
        // 60 entries: an inner root over leaves, so the copy builds inner
        // nodes and leaves and panics in each.
        ~ < q 60 { : ?Tok _p ( btree_set [i Tok] m q ( tok q ) \ i a i b → i { ^ ( cmp_int a b ) } ) = q + q 1 }
        ( sweep `BTree_clone` \ → v { ( do_btree m ) } )
        : ( Box Tok ) b ( box_new [Tok] ( tok 1 ) )
        ( sweep `Box_clone` \ → v { ( do_box b ) } )
    }
    ? == g_live 0 { ( nurl_println `every Tok dropped` ) } { ( nurl_println ( nurl_str_cat `live Toks left: ` ( nurl_str_int g_live ) ) ) }
    ^ 0
}
