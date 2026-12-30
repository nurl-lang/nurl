// benchmark-contract: prefix-scan;seed=123456789;batches=1000000;width=16;value-mask=65535
//
// prefix_scan — 1M batches of "fill 16 slots from the LCG, then run an
// in-place running sum over them". Two short sequential loops over the
// same small buffer: the fill is store-bound, the scan is a serial
// dependency chain of loads and adds.
//
// NURL has no fixed-size stack array: the 16-slot batch lives in a
// `Vec`, read and written through a `Slice` of it, where the C and Rust
// peers use `uint64_t values[16]` / `[u64; 16]` on the stack.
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
    : i width 16
    : u64 batches * 1000000 BENCH_SCALE
    : ( Vec u64 ) values__vec ( vec_zeroed [u64] width )
    : ( Slice u64 ) values ( slice_prefix [u64] ( slice_from_vec [u64] values__vec ) width )

    : ~ u64 state 123456789
    : ~ u64 checksum 0
    : ~ u64 batch 0

    ~ < batch batches {
        : ~ i index 0
        ~ < index width {
            = state & + * state 1664525 1013904223 0xffffffff
            ( slice_put [u64] values index & state 0xffff )
            = index + index 1
        }

        = index 1
        ~ < index width {
            ( slice_put [u64] values index + ( slice_at [u64] values index ) ( slice_at [u64] values - index 1 ) )
            = index + index 1
        }

        = checksum ^^ checksum ( slice_at [u64] values 15 )
        = batch + batch 1
    }

    : u64 result ^^ state checksum
    ( nurl_println_int # i & result 0x7fffffffffffffff )
    ^ 0
}
