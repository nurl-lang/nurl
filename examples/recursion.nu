// recursion.nu — functions that call themselves: factorial, a digit sum,
// powers by squaring, and the number of steps of Euclid's algorithm
//
// Demonstrates:
//   - Recursion with an early return for the base case
//   - Halving the work at each call (powers by squaring)
//   - A function of two arguments that recurses on both
//
// Build & run:
//   ./nurl.sh examples/recursion.nu recursion && ./recursion

// n! for n ≥ 0 (1 for n ≤ 1).
@ fact i n → i {
    ? <= n 1 { ^ 1 } {}
    ^ * n ( fact - n 1 )
}

// The sum of n's decimal digits.
@ dsum i n → i {
    ? < n 10 { ^ n } {}
    ^ + % n 10 ( dsum / n 10 )
}

// b to the power e: square the half power, times b once more when e is odd.
@ pow i b i e → i {
    ? == e 0 { ^ 1 } {}
    : i h ( pow b / e 2 )
    ? == % e 2 0 { ^ * h h } {}
    ^ * * h h b
}

// How many division steps Euclid's algorithm takes on a and b.
@ steps i a i b → i {
    ? == b 0 { ^ 0 } {}
    ^ + 1 ( steps b % a b )
}

@ main → i {
    ( nurl_print `10! = ` )
    ( nurl_println_int ( fact 10 ) )
    ( nurl_print `digit sum of 98765 = ` )
    ( nurl_println_int ( dsum 98765 ) )
    ( nurl_print `3^13 = ` )
    ( nurl_println_int ( pow 3 13 ) )
    ( nurl_print `Euclid's steps on (89, 55) = ` )
    ( nurl_println_int ( steps 89 55 ) )
    ^ 0
}
