// sieve — Sieve of Eratosthenes, count primes ≤ 10_000_000.
// Allocates a 10 MB byte buffer (mark[0..N] with 0 = prime, 1 = composite),
// scans for primes ≤ √N marking multiples, then counts the zeros.
$ `stdlib/core/vec.nu`

@ main → i {
    : i n 10000000
    : ( Vec u ) mark ( vec_new [u] )
    ( vec_resize_zeroed [u] mark n )

    : ~ i pr 2
    ~ < * pr pr n {
        ? == ( vec_at [u] mark pr ) 0
        {
            : ~ i m * pr pr
            ~ < m n {
                ( vec_set [u] mark m 1 )
                = m + m pr
            }
        } {}
        = pr + pr 1
    }

    : ~ i count 0
    : ~ i k 2
    ~ < k n {
        ? == ( vec_at [u] mark k ) 0 { = count + count 1 } {}
        = k + k 1
    }
    ( nurl_println_int count )
    ^ 0
}
