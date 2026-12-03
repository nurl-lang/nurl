// digits.nu — numbers by their decimal digits: reversed, summed, and
// which of them are palindromes
//
// Demonstrates:
//   - Peeling digits off with / and %
//   - Building a number back up, digit by digit
//   - A boolean result from a comparison
//   - A Vec of numbers to walk through
//
// Build & run:
//   ./nurl.sh examples/digits.nu digits && ./digits

$ `stdlib/core/vec.nu`

// n with its decimal digits in the other order (1234 → 4321).
@ reverse i n → i {
    : ~ i m n
    : ~ i r 0
    ~ > m 0 {
        = r + * r 10 % m 10
        = m / m 10
    }
    ^ r
}

// The sum of n's decimal digits.
@ digit_sum i n → i {
    : ~ i m n
    : ~ i s 0
    ~ > m 0 {
        = s + s % m 10
        = m / m 10
    }
    ^ s
}

// Does n read the same both ways?
@ palindrome i n → b {
    ^ == ( reverse n ) n
}

@ main → i {
    ( nurl_print `reverse(1234) = ` )
    ( nurl_println_int ( reverse 1234 ) )
    ( nurl_print `digit_sum(9875) = ` )
    ( nurl_println_int ( digit_sum 9875 ) )
    // a number and whether it reads the same both ways
    : ~ ( Vec i ) ns ( vec_new [i] )
    ( vec_push [i] ns 121 )
    ( vec_push [i] ns 123 )
    ( vec_push [i] ns 4554 )
    ( vec_push [i] ns 1000 )
    : ~ i j 0
    ~ < j ( vec_len [i] ns ) {
        : i n ( vec_at [i] ns j )
        ( nurl_print_int n )
        ? ( palindrome n ) { ( nurl_print ` is a palindrome\n` ) } { ( nurl_print ` is not\n` ) }
        = j + j 1
    }
    ^ 0
}
