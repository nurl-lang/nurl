// std/bigint.nu from one limb to some three hundred: long and halved
// multiplication, division, reading and writing meet at sizes the library
// picks, and the results may not show where. Each result is checked against
// residues modulo two primes that the test works out itself from the bytes and
// from the decimal digits, and by putting quotient and remainder together
// again.

$ `stdlib/core/string.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/bigint.nu`
$ `stdlib/std/decimal.nu`

: i P 2147483647

: i Q 1000000007

// x·y mod m, for x and y below m.
@ mulm i x i y i m → i { ^ % * x y m }

@ norm i x i m → i { ^ % + % x m m m }

// The value of `x` modulo m, by its bytes.
@ by_bytes BigInt x i m → i {
    : ( Vec u ) v ( bigint_to_bytes_be x 0 )
    : ~ i r 0
    : ~ i k 0
    ~ < k ( vec_len [u] v ) { = r % + * r 256 # i ( vec_at [u] v k ) m = k + k 1 }
    ^ ? . x neg ( norm - 0 r m ) r
}

// The same by its decimal digits.
@ by_digits String t i m → i {
    : ( Slice u ) s ( string_bytes t )
    : b neg == ( slice_byte s 0 ) 45
    : ~ i r 0
    : ~ i k ? neg 1 0
    ~ < k ( slice_len [u] s ) { = r % + * r 10 - ( slice_byte s k ) 48 m = k + k 1 }
    ^ ? neg ( norm - 0 r m ) r
}

// A number of `n` bytes: `kind` 0 random, 1 all ones, 2 a one and zeros, 3
// runs of ones and zeros, 4 ones over a random low half, 5 and up words that
// are all ones, all zeros, one off either, or random: where a carry goes far and
// a quotient digit is guessed wrong.
@ number i n i kind i seed → BigInt {
    : ( Vec u ) v ( vec_zeroed [u] n )
    : ~ u64 x # u64 seed
    : ~ i word 6
    : ~ i k 0
    ~ < k n {
        = x + * x 6364136223846793005 1442695040888963407
        : i rnd & 255 # i >> x 33
        : i run ? == 0 % / k + 3 % seed 9 2 255 0
        ? & > kind 4 == 0 % - n k 8 { = word & 7 # i >> x 41 } {}
        : i place % - n k 8  // 0 the highest byte of its word, 1 the lowest
        : i special ? == word 0 0 ? == word 1 255 ? == word 2 ? == place 1 1 0 ? == word 3 ? == place 1 254 255 ? == word 4 ? == place 0 128 0 ? == word 5 ? == place 0 127 255 rnd
        ( vec_put [u] v k # u ? > kind 4 special ? == kind 1 255 ? == kind 2 ? == k 0 1 0 ? == kind 3 run ? & == kind 4 < * 2 k n 255 rnd )
        = k + k 1
    }
    : BigInt out ( bigint_from_bytes_be v )
    ^ ? ( bigint_is_zero out ) ( bigint_from_i 1 ) out
}

@ fails_of BigInt a BigInt b i m → i {
    : i ra ( by_bytes a m )
    : i rb ( by_bytes b m )
    : ~ i bad 0
    ? != ( by_bytes ( bigint_mul a b ) m ) ( mulm ra rb m ) { = bad + bad 1 } {}
    ? != ( by_bytes ( bigint_mul b a ) m ) ( mulm ra rb m ) { = bad + bad 1 } {}
    ? != ( by_bytes ( bigint_mul a a ) m ) ( mulm ra ra m ) { = bad + bad 1 } {}
    ? != ( by_bytes ( bigint_add a b ) m ) % + ra rb m { = bad + bad 1 } {}
    ? != ( by_bytes ( bigint_sub a b ) m ) ( norm - ra rb m ) { = bad + bad 1 } {}
    ? != ( by_digits ( bigint_to_string a ) m ) ra { = bad + bad 1 } {}
    ^ bad
}

// q·b + r = a with |r| < |b|.
@ divides BigInt a BigInt b → b {
    : BigDivRem d ( bigint_divrem a b )
    : BigInt back ( bigint_add ( bigint_mul . d quot b ) . d rem )
    : BigInt r_abs ? . . d rem neg ( bigint_neg . d rem ) ( bigint_clone . d rem )
    : BigInt b_abs ? . b neg ( bigint_neg b ) ( bigint_clone b )
    ^ & == 0 ( bigint_cmp back a ) < ( bigint_cmp r_abs b_abs ) 0
}

@ reads_back BigInt a → b {
    ^ ?? ( bigint_from_string ( string_data ( bigint_to_string a ) ) ) {
        T c → == 0 ( bigint_cmp a c )
        F _ → F
    }
}

// Two numbers of 2·m limbs whose product by halves carries through all of its
// third quarter. With W = 2^(64·m) and 7·h = 2 + k·(W − 1) they are
// (W − 8)·W + (W − 1) and (W − 1 − h)·W + (W − 1): the product of the upper halves
// is 2 modulo W − 1, so its two quarters add up to W + 1, and with the quarter
// below to W − 1.
@ long_carry i m → i {
    : BigInt ones ( number * 8 m 1 1 )
    : BigInt w ( bigint_add ones ( bigint_from_i 1 ) )
    : BigInt seven ( bigint_from_i 7 )
    : ~ i k 3
    ~ < k 7 {
        : BigDivRem h ( bigint_divrem ( bigint_add ( bigint_mul ones ( bigint_from_i k ) ) ( bigint_from_i 2 ) ) seven )
        ? ( bigint_is_zero . h rem ) {
            : BigInt a ( bigint_add ( bigint_mul ( bigint_sub ones seven ) w ) ones )
            : BigInt b ( bigint_add ( bigint_mul ( bigint_sub ones . h quot ) w ) ones )
            ^ + ( fails_of a b P ) ( fails_of a b Q )
        } {}
        = k + k 1
    }
    // (7 divides W − 1: nothing to try)
    ^ 0
}

@ main → i {
    : ~ i bad 0
    : ~ i pairs 0
    : ~ i n 1
    ~ < n 2400 {
        : ~ i kind 0
        ~ < kind 14 {
            : BigInt a ( number n kind + * n 31 kind )
            // b: as long as a, half as long, a little shorter, a few limbs
            : i nb ? == kind 0 n ? == kind 1 + 1 / n 2 ? == kind 2 + 1 % n 40 ? == kind 3 + 1 / * n 9 10 ? == 0 % kind 3 n + 1 / * n % kind 5 5
            : BigInt b_abs ( number nb ? < kind 5 % + kind n 5 kind + * n 14 kind )
            : BigInt b ? == 0 % n 2 ( bigint_neg b_abs ) b_abs
            = bad + bad + ( fails_of a b P ) ( fails_of a b Q )
            ? & ( divides a b ) ( divides ( bigint_mul a b ) b ) {} { = bad + bad 1 }
            // the quotient whose leading limbs are all ones
            : BigInt near ( bigint_sub ( bigint_mul b ( number nb 2 1 ) ) ( bigint_from_i 1 ) )
            ? ( divides near b ) {} { = bad + bad 1 }
            ? ( reads_back a ) {} { = bad + bad 1 }
            = pairs + pairs 1
            = kind + kind 1
        }
        = n + + n 1 / n 6
    }
    ( nurl_print_int pairs ) ( nurl_print ` pairs, ` ) ( nurl_print_int bad ) ( nurl_print ` wrong\n` )

    : ~ i carry 0
    : ~ i m 1
    ~ < m 130 { = carry + carry ( long_carry m ) = m + m 1 }
    ( nurl_print `long carries: ` ) ( nurl_print_int carry ) ( nurl_print ` wrong\n` )

    // powers of ten: their text, and the zeros of one dropped again
    : ~ i k 0
    : ~ i off 0
    ~ < k 3000 {
        : BigInt p ( bigint_pow10 k )
        : String t ( bigint_to_string p )
        ? & == ( string_len t ) + k 1 == 1 ( by_digits t 9 ) {} { = off + off 1 }
        : Decimal one ( dec_normalize @ Decimal { p k } )
        ? == 0 ( nurl_str_cmp ( string_data ( dec_to_string one ) ) `1` ) {} { = off + off 1 }
        = k + + k 1 / k 5
    }
    ( nurl_print `powers of ten: ` ) ( nurl_print_int off ) ( nurl_print ` wrong\n` )

    // what a tie does, with a long quotient and a long divisor
    : Decimal third ?? ( dec_div ( dec_from_i 1 ) ( dec_from_i 3 ) 400 ) { T q → q F _ → ( dec_zero ) }
    : Decimal back ( dec_round ( dec_mul third ( dec_from_i 3 ) ) 399 )
    ( nurl_println ? == 0 ( dec_cmp back ( dec_from_i 1 ) ) `1/3·3 rounds to 1` `1/3·3 does not round to 1` )
    ( nurl_println_int ( bigint_trailing_zero_bits ( bigint_pow10 700 ) ) )
    ^ 0
}
