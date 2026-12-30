// benchmark-contract: binary-search;seed=123456789;queries=5000000;values=even-0..126;algorithm=lower-bound
//
// binary_search — 5M lower-bound searches over a 64-entry sorted table of
// the even numbers 0..126, with LCG-drawn targets in 0..127 (so about
// half the queries hit). Six dependent, unpredictable iterations per
// query: the load address of step n+1 depends on the comparison at step
// n, which is the pointer-chasing shape.
//
// The table (a `Vec`, read through a `Slice` of it) is filled
// with `values[i] = 2 * i` — the same contents the C and Rust peers spell
// out as a literal array.
//
// The `low < 64 && values[low] == target` guard is written as two nested
// `?`s: NURL's `&` on booleans does not short-circuit, so a single `&`
// would ask for `values[64]` — one past the end, which panics — whenever
// the lower bound lands at the end of the table.
//
// Contract: the process prints exactly one line — the checksum in
// decimal, masked to 63 bits — and nothing else. `bench/bench.sh` gates
// on all five language implementations printing the same line before it
// reports a single timing number for the row.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ main → i {
    // The workload multiplier: bench/wasmbench.sh --scale N rewrites this 1.
    : u64 BENCH_SCALE 1
    : i n 64
    : u64 iterations * 5000000 BENCH_SCALE
    : ( Vec u64 ) values__vec ( vec_zeroed [u64] n )
    : ( Slice u64 ) values ( slice_prefix [u64] ( slice_from_vec [u64] values__vec ) n )
    : ~ i z 0
    ~ < z n {
        ( slice_put [u64] values z # u64 * 2 z )
        = z + z 1
    }

    : ~ u64 state 123456789
    : ~ u64 hits 0
    : ~ u64 k 0

    ~ < k iterations {
        = state & + * state 1664525 1013904223 0xffffffff
        : u64 target & state 127

        : ~ i low 0
        : ~ i high n
        ~ < low high {
            : i middle + low >> - high low 1
            : b below < ( slice_at [u64] values middle ) target
            = low ? below + middle 1 low
            = high ? below high middle
        }

        ? < low n {
            ? == ( slice_at [u64] values low ) target { = hits + hits 1 } {}
        } {}

        = k + k 1
    }

    : u64 checksum ^^ state hits
    ( nurl_println_int # i & checksum 0x7fffffffffffffff )
    ^ 0
}
