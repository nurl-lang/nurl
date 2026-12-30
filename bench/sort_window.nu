// benchmark-contract: sort-window;seed=123456789;iterations=2000000;width=8;algorithm=bubble
//
// sort_window — 2M iterations of "derive 8 values from the LCG state,
// bubble-sort them, fold the extremes back into the state". 8 passes ×
// up to 7 compare-and-maybe-swap steps per iteration, all on the same
// 64-byte window: a branchless compare/exchange mill (the compilers
// unroll the sort and if-convert every swap to cmov) with a loop-carried
// dependency through the state.
//
// NURL has no fixed-size stack array: the window lives in a `Vec`, read
// and written through a `Slice` of it, where the C and Rust peers use
// `uint64_t window[8]` / `[u64; 8]` on the stack. The view's length is a
// constant, so no bounds check is left in the native binary, the sort is
// inlined, and all eight values stay in registers for the whole run: they
// reach the heap once, after the last iteration.
//
// Contract: the process prints exactly one line — the checksum in
// decimal, masked to 63 bits — and nothing else. `bench/bench.sh` gates
// on all five language implementations printing the same line before it
// reports a single timing number for the row.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

// Textbook bubble sort over 8 slots: 8 passes, each shrinking the
// unsorted prefix by one. Kept deliberately naive so every language
// runs the same instruction mill.
@ bubble_sort8 ( Slice u64 ) arr → v {
    : ~ i pass 0
    ~ < pass 8 {
        : ~ i j 0
        ~ < + j 1 - 8 pass {
            : u64 left ( slice_at [u64] arr j )
            : u64 right ( slice_at [u64] arr + j 1 )
            ? > left right {
                ( slice_put [u64] arr j right )
                ( slice_put [u64] arr + j 1 left )
            } {}
            = j + j 1
        }
        = pass + pass 1
    }
}

@ main → i {
    // The workload multiplier: bench/wasmbench.sh --scale N rewrites this 1.
    : u64 BENCH_SCALE 1
    : u64 iterations * 2000000 BENCH_SCALE
    : u64 mask 0xffffffff
    : ( Vec u64 ) window__vec ( vec_zeroed [u64] 8 )
    : ( Slice u64 ) window ( slice_prefix [u64] ( slice_from_vec [u64] window__vec ) 8 )

    : ~ u64 state 123456789
    : ~ u64 k 0

    ~ < k iterations {
        = state & + * state 1664525 1013904223 mask

        ( slice_put [u64] window 0 state )
        ( slice_put [u64] window 1 ^^ state 0xa5a5a5a5 )
        ( slice_put [u64] window 2 & + state k mask )
        ( slice_put [u64] window 3 * state 3 )
        ( slice_put [u64] window 4 & - state k mask )
        ( slice_put [u64] window 5 >> state 3 )
        ( slice_put [u64] window 6 << state 1 )
        ( slice_put [u64] window 7 & + state 7 mask )

        ( bubble_sort8 window )
        = state ^^ ^^ state ( slice_at [u64] window 0 ) ( slice_at [u64] window 7 )
        = k + k 1
    }
    ( nurl_println_int # i & state 0x7fffffffffffffff )
    ^ 0
}
