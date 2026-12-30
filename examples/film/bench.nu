// bench.nu — bench/results/latest.json of 2026-12-30T00:25:40Z, commit b465fc4ed:
// the median run of each benchmark in milliseconds. Made by a script, not by hand.

@ b_name i k → s {
    ^ ?? k {
        0 → `lcg`
        1 → `packet_classifier`
        2 → `ring_write`
        3 → `histogram_bins`
        4 → `prefix_scan`
        5 → `binary_search`
        6 → `sort_window`
        7 → `bloom_filter`
        8 → `hash_join`
        9 → `sieve`
        10 → `fib`
        11 → `collatz`
        12 → `matmul`
        13 → `json_parse`
        14 → `nbody`
        15 → `safe_record_array`
        16 → `payload_state_machine`
        17 → `captured_closure_queue`
        18 → `dynamic_method_mix`
        19 → `csv_table_pipeline`
        20 → `chacha20`
        21 → `poly1305`
        22 → `blake2b`
        23 → `sha512`
        _ → `x25519`
    }
}

@ b_nurl i k → f {
    ^ ?? k {
        0 → 41.038
        1 → 58.141
        2 → 44.251
        3 → 42.66
        4 → 23.703
        5 → 41.773
        6 → 28.455
        7 → 17.322
        8 → 31.747
        9 → 21.037
        10 → 27.629
        11 → 14.213
        12 → 35.939
        13 → 7.358
        14 → 26.256
        15 → 57.219
        16 → 72.735
        17 → 88.528
        18 → 125.762
        19 → 73.948
        20 → 9.585
        21 → 13.723
        22 → 39.68
        23 → 36.987
        _ → 35.706
    }
}

@ b_c i k → f {
    ^ ?? k {
        0 → 41.041
        1 → 58.174
        2 → 44.18
        3 → 42.501
        4 → 23.489
        5 → 41.258
        6 → 28.572
        7 → 19.395
        8 → 28.597
        9 → 27.592
        10 → 32.184
        11 → 14.272
        12 → 35.824
        13 → 13.181
        14 → 48.677
        15 → 57.036
        16 → 73.131
        17 → 87.446
        18 → 117.294
        19 → 96.079
        20 → 41.124
        21 → 23.18
        22 → 67.007
        23 → 49.258
        _ → 50.666
    }
}

@ b_rust i k → f {
    ^ ?? k {
        0 → 41.192
        1 → 58.301
        2 → 44.252
        3 → 42.702
        4 → 23.883
        5 → 42.945
        6 → 28.692
        7 → 20.26
        8 → 31.075
        9 → 24.394
        10 → 32.074
        11 → 14.342
        12 → 36.23
        13 → 18.465
        14 → 27.24
        15 → 65.72
        16 → 76.14
        17 → 98.218
        18 → 117.164
        19 → 84.781
        20 → 33.553
        21 → 23.47
        22 → 71.638
        23 → 54.575
        _ → 51.614
    }
}
