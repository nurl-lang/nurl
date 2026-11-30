// sort_by_drop_element_comparator_panics_each_element_dropped_once_runs_clean: `sort_by` over a Vec of a `% Drop` struct whose comparator panics at its k-th call, under `recover`, for every k; every element's destructor runs exactly once.
// Guard for AGORA-1063 with an element whose drop runs code of the program's own: a slot holding a stale copy ran the destructor twice, and the element it displaced never ran it. Shapes as in sort_by_comparator_panic_at_every_call_keeps_a_permutation_runs_clean (shuffled, and a sorted prefix with a tail appended), 120 elements.
// map: §7.2 | B | runs-clean | - | AGORA-1063 guard: a comparator that panics part-way through sort_by over `% Drop` elements; every destructor runs once
$ `stdlib/std/panic.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/sort.nu`
$ `stdlib/std/cmp.nu`

: ~ i g_left 0
: ~ i g_made 0
: ~ i g_dropped 0
: ~ i g_idsum 0

: Res { String tag i id }

% Drop Res {
    @ drop Res r → v {
        = g_dropped + g_dropped 1
        = g_idsum + g_idsum . r id
    }
}

@ res i id → Res {
    = g_made + g_made 1
    : String t ( string_from `a tag long enough for the heap: ` )
    ( string_push_int t id )
    ^ @ Res { t id }
}

@ pcmp Res a Res b → i {
    = g_left - g_left 1
    ? == g_left 0 { ( panic `comparator panics` ) } {}
    ^ ( cmp_int . a id . b id )
}

@ body ( Vec Res ) xs → v {
    ( sort_by [Res] xs \ Res x Res y → i { ^ ( pcmp x y ) } )
}

@ round i sorted i k → b {
    : ~ b done F
    {
        : ( Vec Res ) xs ( vec_new [Res] )
        : ~ i q 0
        ~ < q sorted { ( vec_push [Res] xs ( res q ) ) = q + q 1 }
        : ~ i j 0
        ~ < j - 120 sorted { ( vec_push [Res] xs ( res + sorted % * j 37 - 120 sorted ) ) = j + j 1 }
        = g_left k
        : !v PanicInfo r ( recover \ → v { ( body xs ) } )
        ?? r { T _ → { = done T } F _ → {} }
        = g_left -1
        ( body xs )
        : ~ i i 0
        : ~ i bad 0
        ~ < i ( vec_len [Res] xs ) {
            ? != . ( vec_at [Res] xs i ) id i { = bad 1 } {}
            = i + i 1
        }
        ? | != bad 0 != ( vec_len [Res] xs ) 120 { ( nurl_println ( nurl_str_cat `NOT A PERMUTATION at k=` ( nurl_str_int k ) ) ) } {}
    }
    ^ done
}

@ sweep i sorted → v {
    : ~ i k 1
    : ~ b done F
    ~ ! done { = done ( round sorted k ) = k + k 1 }
    ( nurl_println ( nurl_str_cat `swept comparisons: ` ( nurl_str_int - k 1 ) ) )
}

@ main → i {
    ( sweep 0 )
    ( sweep 90 )
    // Each round made ids 0..119 once and dropped them once.
    ? == g_made g_dropped { ( nurl_println `every element dropped once` ) } { ( nurl_println ( nurl_str_cat `made != dropped: ` ( nurl_str_int - g_made g_dropped ) ) ) }
    ? == g_idsum * / g_made 120 7140 { ( nurl_println `ids balance` ) } { ( nurl_println `ids do not balance` ) }
    ^ 0
}
