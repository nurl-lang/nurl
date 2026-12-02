// gcd.nu — Euclid's algorithm: greatest common divisors, least common
// multiples, and Euler's totient counted with them
//
// Demonstrates:
//   - Functions calling functions (no recursion: a loop does Euclid's steps)
//   - Swapping two mutable bindings
//   - Integer division and remainder
//
// Build & run:
//   ./nurl.sh examples/gcd.nu gcd && ./gcd

// The greatest common divisor of a and b: replace (a, b) by (b, a mod b)
// until b is 0.
@ gcd i a i b → i {
    : ~ i x a
    : ~ i y b
    ~ != y 0 {
        : i r % x y
        = x y
        = y r
    }
    ^ x
}

// The least common multiple: divide first, so the product stays small.
@ lcm i a i b → i {
    ^ * / a ( gcd a b ) b
}

// Euler's totient: how many of 1..n share no factor with n.
@ totient i n → i {
    : ~ i k 0
    : ~ i m 1
    ~ <= m n {
        ? == ( gcd m n ) 1 { = k + k 1 } {}
        = m + m 1
    }
    ^ k
}

@ main → i {
    ( nurl_print `gcd(84, 36) = ` )
    ( nurl_println_int ( gcd 84 36 ) )
    ( nurl_print `lcm(4, 6) = ` )
    ( nurl_println_int ( lcm 4 6 ) )
    : ~ i n 1
    ~ <= n 8 {
        ( nurl_print `phi(` )
        ( nurl_print_int n )
        ( nurl_print `) = ` )
        ( nurl_println_int ( totient n ) )
        = n + n 1
    }
    ^ 0
}
