// sieve — Sieve of Eratosthenes, count primes ≤ 10_000_000.
// Allocates a 10 MB byte buffer (mark[0..N] with 0 = prime, 1 = composite),
// scans for primes ≤ √N marking multiples, then counts the zeros.
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ main → i {
    // The workload multiplier: bench/wasmbench.sh --scale N rewrites this 1.
    : u64 BENCH_SCALE 1
    : i n 10000000
    : ( Vec u ) p__vec ( vec_zeroed [u] n )
    : ( Slice u ) p ( slice_prefix [u] ( slice_from_vec [u] p__vec ) n )
    // BENCH_SCALE full sieves over the same buffer; the counts add up
    : ~ i count 0
    : ~ u64 rep 0
    ~ < rep BENCH_SCALE {
        : ~ i z 0
        ~ < z n { ( slice_put [u] p z # u 0 ) = z + z 1 }
        ( slice_put [u] p 0 # u 1 )
        ( slice_put [u] p 1 # u 1 )
        : ~ i pr 2
        ~ < * pr pr n {
            ? == & 255 # i ( slice_at [u] p pr ) 0
            {
                : ~ i m * pr pr
                ~ < m n {
                    ( slice_put [u] p m # u 1 )
                    = m + m pr
                }
            } {}
            = pr + pr 1
        }
        : ~ i k 2
        ~ < k n {
            ? == & 255 # i ( slice_at [u] p k ) 0 { = count + count 1 } {}
            = k + k 1
        }
        = rep + rep 1
    }
    ( nurl_println_int count )
    ^ 0
}
