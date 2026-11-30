// sort_by_comparator_panics_under_recover_keeps_a_permutation_runs_clean: `sort_by` over heap Strings whose comparator panics under `recover` at its k-th call, for every k: an 18-element sort (insertion sort alone), a 200-element one (partitions, then insertion), and a sorted Vec with elements appended (the tail sorted, then merged); after each recover the Vec, sorted again, is the sorted input.
// Guard for AGORA-1063: whenever the comparator runs, the Vec holds each of its elements exactly once — the insertion sort puts the element it moves back into the slot below at each step, and the merge's state is a journaled record (SortMergeHole) whose drop puts the right part not yet merged back. Before, an insertion held its element in the frame alone while the shift left a neighbour in two slots, and the merge left stale copies where the right part had not been merged yet.
// main 8d3baa3: accepted; prints an element twice and loses one, then heap-use-after-free in nurl_vec_drop at the Vec's drop (SEGV in the default build).
// map: §6.4 | B | runs-clean | - | AGORA-1063 guard: a sort_by comparator that panics under recover at any call leaves a permutation, each element dropped once
$ `stdlib/std/panic.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/box.nu`
$ `stdlib/std/sort.nu`
$ `stdlib/std/cmp.nu`

// A heap String for key x (padded past any inline size).
@ key i x → String {
    : String s ( string_from `key-long-enough-for-the-heap-` )
    ( string_push_str s ( nurl_str_int + x 1000000000 ) )
    ^ s
}

// The input: `sorted` keys in order then `tail` pseudo-random ones (a
// sorted Vec with elements appended takes the merge path), or all random.
@ input i n i sorted → ( Vec String ) {
    : ( Vec String ) xs ( vec_new [String] )
    : ~ i k 0
    ~ < k n {
        : i x ? < k sorted * k 7 % * + k 13 2654435761 1000003
        ( vec_push [String] xs ( key x ) )
        = k + k 1
    }
    ^ xs
}

// Sort `xs`, the comparator panicking on call number `at` (0: never);
// gives the number of calls made.
@ run ( Vec String ) xs i at → i {
    : ( Box i ) calls ( box_new [i] 0 )
    : !v PanicInfo r ( recover \ → v {
        ( sort_by [String] xs \ String a String b → i {
            ( box_set [i] calls + ( box_get [i] calls ) 1 )
            ? == ( box_get [i] calls ) at { ( panic `comparator panics` ) } {}
            ^ ( cmp_string a b )
        } )
    } )
    ^ ( box_get [i] calls )
}

// 1 when xs, sorted, is the sorted input.
@ same ( Vec String ) xs ( Vec String ) want → i {
    ? != ( vec_len [String] xs ) ( vec_len [String] want ) { ^ 0 } {}
    ( sort_by [String] xs \ String a String b → i { ^ ( cmp_string a b ) } )
    : ~ i k 0
    ~ < k ( vec_len [String] xs ) {
        ? ! ( string_eq ( vec_at [String] xs k ) ( vec_at [String] want k ) ) { ^ 0 } {}
        = k + k 1
    }
    ^ 1
}

@ sweep i n i sorted → i {
    : ( Vec String ) want ( input n sorted )
    ( sort_by [String] want \ String a String b → i { ^ ( cmp_string a b ) } )
    : ( Vec String ) probe ( input n sorted )
    : i total ( run probe 0 )
    : ~ i bad 0
    : ~ i at 1
    ~ <= at total {
        : ( Vec String ) xs ( input n sorted )
        : i _c ( run xs at )
        ? == ( same xs want ) 0 { = bad + bad 1 } {}
        = at + at 1
    }
    ( nurl_print `n=` ) ( nurl_print_int n ) ( nurl_print ` sorted=` ) ( nurl_print_int sorted )
    ( nurl_print ` calls=` ) ( nurl_print_int total ) ( nurl_print ` bad=` ) ( nurl_println_int bad )
    ^ bad
}

@ main → i {
    : ~ i bad 0
    = bad + bad ( sweep 18 0 )
    = bad + bad ( sweep 200 0 )
    = bad + bad ( sweep 200 150 )
    = bad + bad ( sweep 120 100 )
    ? == bad 0 { ( nurl_println `every panic left a permutation` ) } { ( nurl_eprintln `probe check failed: elements lost or duplicated` ) }
    ^ 0
}
