// primes.nu — the primes below 60, by trial division
//
// Demonstrates:
//   - A Vec of numbers that grows (vec_new, vec_push, vec_len, vec_at)
//   - Leaving a loop early (break) once a test is decided
//   - Integer remainder and comparison
//
// Build & run:
//   ./nurl.sh examples/primes.nu primes && ./primes

$ `stdlib/core/vec.nu`

@ main → i {
    // the primes found so far: a number is prime when none of them up to
    // its square root divides it
    : ~ ( Vec i ) ps ( vec_new [i] )
    : ~ i n 2
    ~ < n 60 {
        : ~ b prime T
        : ~ i j 0
        ~ < j ( vec_len [i] ps ) {
            : i p ( vec_at [i] ps j )
            ? > * p p n { break } {}
            ? == 0 % n p { = prime F break } {}
            = j + j 1
        }
        ? prime {
            ( vec_push [i] ps n )
            ( nurl_print_int n )
            ( nurl_print ` ` )
        } {}
        = n + n 1
    }
    ( nurl_print `\ncount: ` )
    ( nurl_println_int ( vec_len [i] ps ) )
    ^ 0
}
