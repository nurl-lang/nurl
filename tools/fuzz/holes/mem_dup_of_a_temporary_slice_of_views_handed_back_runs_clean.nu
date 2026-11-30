// mem_dup_of_a_temporary_slice_of_views_handed_back_runs_clean: `( dups ( mks ) )` with `@ dups [s t → [s { ^ ( mem_dup t ) }` — a function handing back a copy of its `[s` parameter, called on a temporary — bound and read after the statement; the same of a `[i`, and through a second call. The copy is a buffer of its own holding the views the temporary held, which point where they did: the temporary is released at the statement's end and the copy stays good.
// Closed (AGORA-940): the raw provenance graph read the returned copy as pointing into the parameter (retptr##dups = 0) and could not tell it from a view of the parameter's buffer, so the call on a temporary was refused although the borrow walk answered `^0`. A returned `( mem_dup p )` of a parameter of safe code now reaches p only through what p holds (record 11, row 16 → retptre##), and __result_may_view lets a temporary go when that is all and its elements own nothing.
// main 6694baf: refused ("the result of 'dups' may view its argument 1, a temporary this statement made").
// map: §7.6 | A2 | runs-clean | - | AGORA-940: a copy of a temporary slice of views handed back holds what its elements view, not the temporary
$ `stdlib/core/string.nu`

@ mks → [s { ^ [s | `a` `b`] }
@ dups [s t → [s { ^ ( mem_dup t ) }
@ mkn → [i { ^ [i | 1 2 3] }
@ dupn [i t → [i { ^ ( mem_dup t ) }

@ main → i {
    : [s s ( dups ( mks ) )
    ~ x s { ( nurl_println x ) }
    : [s s2 ( dups ( dups ( mks ) ) )
    ~ x s2 { ( nurl_println x ) }
    : [i n ( dupn ( mkn ) )
    ~ x n { ( nurl_print_int x ) }
    ( nurl_println `` )
    ^ 0
}
