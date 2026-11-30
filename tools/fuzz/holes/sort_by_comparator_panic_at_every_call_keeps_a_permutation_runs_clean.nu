// sort_by_comparator_panic_at_every_call_keeps_a_permutation_runs_clean: `sort_by` over 200 heap Strings whose comparator panics at its k-th call, under `recover`, for every k; after each the Vec holds every element once.
// Guard for AGORA-1063: the comparator is the caller's closure, and it runs while sort_by moves elements of the Vec around. The insertion sort shifted the elements above `x` up while comparing (one element in two slots, `x` in none), and the tail merge held the right part in a block with stale copies in the Vec; a panic left that state to the Vec's drop. Two shapes: a shuffled input (partitions, insertion runs) and a sorted prefix of 150 with 50 appended (the tail merge).
// main 8d3baa3: accepted, heap-use-after-free in nurl_vec_drop at the Vec's drop.
// map: §7.2 | B | runs-clean | - | AGORA-1063 guard: a comparator that panics at any call of sort_by leaves the Vec a permutation of its input; every String dropped once
$ `stdlib/std/panic.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/sort.nu`
$ `stdlib/std/cmp.nu`

: ~ i g_left 0

@ pcmp String a String b → i {
    = g_left - g_left 1
    ? == g_left 0 { ( panic `comparator panics` ) } {}
    ^ ( cmp_string a b )
}

@ key i x → String {
    : String s ( string_from `key-long-enough-for-the-heap-` )
    ? < x 100 { ( string_push_str s `0` ) } {}
    ? < x 10 { ( string_push_str s `0` ) } {}
    ( string_push_int s x )
    ^ s
}

// 200 distinct keys: the first `sorted` in order, the rest shuffled.
@ input i sorted → ( Vec String ) {
    : ( Vec String ) xs ( vec_new [String] )
    : ~ i k 0
    ~ < k sorted { ( vec_push [String] xs ( key k ) ) = k + k 1 }
    : ~ i j 0
    ~ < j - 200 sorted { ( vec_push [String] xs ( key + sorted % * j 37 - 200 sorted ) ) = j + j 1 }
    ^ xs
}

@ body ( Vec String ) xs → v {
    ( sort_by [String] xs \ String x String y → i { ^ ( pcmp x y ) } )
}

// Panic at call k; then sort again with no panic and check every key is
// there once. Whether the panicking sort finished.
@ round i sorted i k → b {
    : ( Vec String ) xs ( input sorted )
    = g_left k
    : !v PanicInfo r ( recover \ → v { ( body xs ) } )
    : ~ b done F
    ?? r { T _ → { = done T } F _ → {} }
    = g_left -1
    ( body xs )
    : ~ i bad 0
    ? != ( vec_len [String] xs ) 200 { = bad 1 } {}
    : ~ i i 0
    ~ & == bad 0 < i 200 {
        : String want ( key i )
        ? ! ( string_eq ( vec_at [String] xs i ) want ) { = bad 1 } {}
        = i + i 1
    }
    ? != bad 0 { ( nurl_println ( nurl_str_cat `NOT A PERMUTATION at k=` ( nurl_str_int k ) ) ) } {}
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
    ( sweep 150 )
    ^ 0
}
