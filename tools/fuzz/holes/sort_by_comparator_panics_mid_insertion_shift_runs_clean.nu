// sort_by_comparator_panics_mid_insertion_shift_runs_clean: `sort_by` of four heap Strings whose comparator panics on its third pair, under `recover`; the Vec is printed and dropped.
// Guard for AGORA-1063 (the report's program): the insertion sort held `x` out and shifted the larger elements up while it compared, so after the first shift one element was in two slots and `x` in none. The panic left that to the Vec's drop: d printed twice, a gone, and a heap-use-after-free at main's end. `x` now sinks by swaps, the range a permutation at every comparison.
// main 8d3baa3: accepted, prints c d d b; heap-use-after-free in nurl_vec_drop at main's end.
// map: §7.2 | B | runs-clean | - | AGORA-1063 guard: a comparator that panics in sort_by's insertion sort leaves a permutation (c a d b here)
$ `stdlib/std/panic.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/sort.nu`
$ `stdlib/std/cmp.nu`

@ pcmp String a String b → i {
    ? & ( string_eq a ( string_from `cccccccccccccccccccccccccccccccc` ) ) ( string_eq b ( string_from `aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa` ) ) { ( panic `comparator panics` ) } {}
    ^ ( cmp_string a b )
}

@ body ( Vec String ) xs → v {
    ( sort_by [String] xs \ String x String y → i { ^ ( pcmp x y ) } )
}

@ main → i {
    : ( Vec String ) xs ( vec_new [String] )
    ( vec_push [String] xs ( string_from `cccccccccccccccccccccccccccccccc` ) )
    ( vec_push [String] xs ( string_from `dddddddddddddddddddddddddddddddd` ) )
    ( vec_push [String] xs ( string_from `aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa` ) )
    ( vec_push [String] xs ( string_from `bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb` ) )
    : !v PanicInfo r ( recover \ → v { ( body xs ) } )
    : ~ i k 0
    ~ < k ( vec_len [String] xs ) { ( nurl_println ( string_data ( vec_at [String] xs k ) ) ) = k + k 1 }
    ^ 0
}
