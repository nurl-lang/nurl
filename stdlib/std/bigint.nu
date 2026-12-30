// stdlib/std/bigint.nu — arbitrary-precision signed integers.
//
// The magnitude is a little-endian vector of 64-bit limbs (kept as `i` bit
// patterns, read as u64), TRIMMED: no zero limb on top, and the value zero is
// the empty vector. The sign lives in a separate `neg` flag, which is only
// ever T for a non-zero magnitude — there is no negative zero.
//
// API:
//   ( bigint_zero )                       → BigInt
//   ( bigint_from_i  i n )                → BigInt   (handles i64 min)
//   ( bigint_from_string s str )          → ! BigInt ParseErr
//                                            - empty / sign-only → Empty
//                                            - non-digit byte    → BadFormat
//   ( bigint_clone   BigInt x )           → BigInt
//   ( bigint_free    BigInt x )           → v   early release (optional)
//   ( bigint_is_zero BigInt x )           → b
//   ( bigint_neg     BigInt x )           → BigInt
//   ( bigint_cmp     BigInt x BigInt y )  → i   (-1 / 0 / +1, signed)
//   ( bigint_add     BigInt x BigInt y )  → BigInt
//   ( bigint_sub     BigInt x BigInt y )  → BigInt
//   ( bigint_mul     BigInt x BigInt y )  → BigInt
//   ( bigint_div     BigInt x BigInt y )  → BigInt  (truncated quotient)
//   ( bigint_rem     BigInt x BigInt y )  → BigInt  (sign of the dividend)
//   ( bigint_divrem  BigInt x BigInt y )  → BigDivRem  (both, in one division)
//   ( bigint_pow10   i k )                → BigInt  (10^k; 1 for k <= 0)
//   ( bigint_trailing_zero_bits BigInt x ) → i  (how often 2 divides x; 0 of 0)
//   ( bigint_to_string BigInt x )         → String  (base 10, signed)
//
// Division is TRUNCATED (the quotient rounds toward zero, the remainder
// takes the dividend's sign), matching the native `/` and `%` on `i` —
// so for any y ≠ 0:  x == (x/y)*y + x%y  and  |x%y| < |y|.
// Division by zero PANICS (`panic`, recoverable via `recover`): it is a
// program defect, not a data error, so it is not threaded through `!`.
//
// Cost, for operands of n limbs: add, subtract and compare O(n); multiply
// O(n^1.58) (Karatsuba's method from _BIG_KARATSUBA limbs on, long
// multiplication below); divide, parse and print the same but for a factor
// log n at most (the quotient, the text and the value are each split in
// halves until a half is short: Brent and Zimmermann, Modern Computer
// Arithmetic, 1.4.3 and 1.7).
//
// Memory: every BigInt OWNS its limb vector and goes with its owner.
// Operations BORROW their arguments and return a fresh BigInt;
// bigint_to_string returns an OWNED String.

$ `stdlib/core/errors.nu`
$ `stdlib/std/panic.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

: BigInt {
    b neg
    ( Vec i ) limbs
}

: BigDivRem { BigInt quot BigInt rem }

// From how many limbs a product, a quotient, a text read and a text written
// is split in halves (measured on x86-64; the results do not depend on them).
: i _BIG_KARATSUBA 48

: i _BIG_DIVIDE 40

: i _BIG_PARSE 100

: i _BIG_PRINT 16

// The most decimal digits a limb always holds, and ten to that power: a
// number with its top bit set, as the word division wants its divisor.
: i _BIG_DIGITS 19

@ __big_ten19 → u64 { ^ 10000000000000000000 }

// ── magnitudes: vectors and views of limbs ────────────────────────────

// `n` zero limbs.
@ __big_zeros i n → ( Vec i ) {
    : ( Vec i ) v ( vec_with_cap_packed [i] n )
    : b _ok ( vec_resize_zeroed [i] v n )
    ^ v
}

@ __big_view ( Vec i ) v → ( Slice i ) { ^ ( slice_from_vec [i] v ) }

// The length of `a` without the zero limbs on top.
@ __big_len ( Slice i ) a → i {
    : ~ i n ( slice_len [i] a )
    ~ & > n 0 == ( slice_at [i] a - n 1 ) 0 { = n - n 1 }
    ^ n
}

@ __big_trim ( Vec i ) v → v { : b _ok ( vec_truncate [i] v ( __big_len ( __big_view v ) ) ) }

// -1, 0 or 1 as `a` is below, equal to or above `b`. The two are trimmed, or
// of one length.
@ __big_order ( Slice i ) a ( Slice i ) b → i {
    : i n ( slice_len [i] a )
    : i nb ( slice_len [i] b )
    ? != n nb { ^ ? < n nb -1 1 } {}
    : ~ i k n
    ~ > k 0 {
        = k - k 1
        : u64 x # u64 ( slice_at [i] a k )
        : u64 y # u64 ( slice_at [i] b k )
        ? != x y { ^ ? < x y -1 1 } {}
    }
    ^ 0
}

// ── kernels: one carry chain over a view ──────────────────────────────
//
// `dst` has the length of `a`, and `b` is no longer than `a`. `dst` may be the
// same limbs as `a`, or limbs that start where `a` or `b` does.

// dst = a + b; the carry out of the top limb.
@ __big_add_into ( Slice i ) dst ( Slice i ) a ( Slice i ) b → u64 {
    : i nb ( slice_len [i] b )
    : ( Slice i ) d_low ( slice_prefix [i] dst nb )
    : ( Slice i ) a_low ( slice_prefix [i] a nb )
    : ~ u64 c 0
    : ~ i k 0
    ~ < k nb {
        : u64 x # u64 ( slice_at [i] a_low k )
        : u64 y # u64 ( slice_at [i] b k )
        : u64 lo ( nurl_addc_lo x y c )
        = c ( nurl_addc_hi x y c )
        ( slice_put [i] d_low k # i lo )
        = k + k 1
    }
    : i n ( slice_len [i] a )
    ~ < k n {
        : u64 lo + # u64 ( slice_at [i] a k ) c
        = c ? < lo c 1 0
        ( slice_put [i] dst k # i lo )
        = k + k 1
    }
    ^ c
}

// dst = a − b; the borrow out of the top limb.
@ __big_sub_into ( Slice i ) dst ( Slice i ) a ( Slice i ) b → u64 {
    : i nb ( slice_len [i] b )
    : ( Slice i ) d_low ( slice_prefix [i] dst nb )
    : ( Slice i ) a_low ( slice_prefix [i] a nb )
    : ~ u64 c 0
    : ~ i k 0
    ~ < k nb {
        : u64 x # u64 ( slice_at [i] a_low k )
        : u64 y # u64 ( slice_at [i] b k )
        : u64 lo ( nurl_subb_lo x y c )
        = c ( nurl_subb_hi x y c )
        ( slice_put [i] d_low k # i lo )
        = k + k 1
    }
    : i n ( slice_len [i] a )
    ~ < k n {
        : u64 x # u64 ( slice_at [i] a k )
        ( slice_put [i] dst k # i - x c )
        = c ? < x c 1 0
        = k + k 1
    }
    ^ c
}

// a += w; the carry out of the top limb.
@ __big_add_word ( Slice i ) a u64 w → u64 {
    : ~ u64 c w
    : ~ i k 0
    : i n ( slice_len [i] a )
    ~ & != c 0 < k n {
        : u64 lo + # u64 ( slice_at [i] a k ) c
        = c ? < lo c 1 0
        ( slice_put [i] a k # i lo )
        = k + k 1
    }
    ^ c
}

// a −= w; the borrow out of the top limb.
@ __big_sub_word ( Slice i ) a u64 w → u64 {
    : ~ u64 c w
    : ~ i k 0
    : i n ( slice_len [i] a )
    ~ & != c 0 < k n {
        : u64 x # u64 ( slice_at [i] a k )
        ( slice_put [i] a k # i - x c )
        = c ? < x c 1 0
        = k + k 1
    }
    ^ c
}

// row[0 .. |a|) += a·w; the limb above them. The unit of every product and
// quotient here, so it is the primitive that keeps two carry chains going
// (docs/adr/0001): half the time of the same loop written out, which has one.
// It takes addresses, hence `unsafe`; both are of views cut to one length.
// SAFETY: both addresses are of views of `n` limbs, and slice_prefix panics
// on a `row` shorter than `a`.
unsafe @ __big_addmul ( Slice i ) row ( Slice i ) a u64 w → u64 {
    : i n ( slice_len [i] a )
    : ( Slice i ) r ( slice_prefix [i] row n )
    ^ ( nurl_mac_row . r data . a data n w )
}

// a = a·w + add; the limb above.
@ __big_scale ( Slice i ) a u64 w u64 add → u64 {
    : i n ( slice_len [i] a )
    : ~ u64 c add
    : ~ i k 0
    ~ < k n {
        : u64 x # u64 ( slice_at [i] a k )
        : u64 lo ( nurl_mac_lo x w c 0 )
        = c ( nurl_mac_hi x w c 0 )
        ( slice_put [i] a k # i lo )
        = k + k 1
    }
    ^ c
}

@ __big_fill ( Slice i ) a i x → v {
    : i n ( slice_len [i] a )
    : ~ i k 0
    ~ < k n { ( slice_put [i] a k x ) = k + k 1 }
}

@ __big_complement ( Slice i ) a → v {
    : i n ( slice_len [i] a )
    : ~ i k 0
    ~ < k n { ( slice_put [i] a k ^^ ( slice_at [i] a k ) -1 ) = k + k 1 }
}

// dst = src·2^bits, 0 <= bits < 64, over the length of `dst`; `src` is that
// long or shorter, and the bits past `dst` are zeros.
@ __big_shift_up ( Slice i ) dst ( Slice i ) src i bits → v {
    : i n ( slice_len [i] src )
    : ~ u64 below 0
    : ~ i k 0
    ~ < k n {
        : u64 x # u64 ( slice_at [i] src k )
        ( slice_put [i] dst k # i | << x bits below )
        = below >> >> x 1 - 63 bits
        = k + k 1
    }
    ? < n ( slice_len [i] dst ) { ( slice_put [i] dst n # i below ) } {}
}

// a = ⌊a / 2^bits⌋, 0 <= bits < 64.
@ __big_shift_down ( Slice i ) a i bits → v {
    : ~ u64 above 0
    : ~ i k ( slice_len [i] a )
    ~ > k 0 {
        = k - k 1
        : u64 x # u64 ( slice_at [i] a k )
        ( slice_put [i] a k # i | >> x bits above )
        = above << << x 1 - 63 bits
    }
}

// ── multiplication ────────────────────────────────────────────────────

// r = a·b, over all |a| + |b| limbs of `r`, whatever they held.
@ __big_mul_into ( Slice i ) r ( Slice i ) a ( Slice i ) b → v {
    : i na ( slice_len [i] a )
    : i nb ( slice_len [i] b )
    ? < na nb { ( __big_mul_into r b a ) ^ } {}
    ? < nb _BIG_KARATSUBA {
        ( __big_fill ( slice_prefix [i] r na ) 0 )
        : ~ i k 0
        ~ < k nb {
            : u64 top ( __big_addmul ( slice_window [i] r k na ) a # u64 ( slice_at [i] b k ) )
            ( slice_put [i] r + k na # i top )
            = k + k 1
        }
        ^
    } {}
    ? == na nb { ( __big_mul_halves r a b ) ^ } {}
    // `a` by pieces as long as `b`, the products added up.
    ( __big_mul_into ( slice_prefix [i] r * 2 nb ) ( slice_prefix [i] a nb ) b )
    ( __big_fill ( slice_window [i] r * 2 nb - na nb ) 0 )
    : ( Vec i ) piece ( __big_zeros * 2 nb )
    : ~ i at nb
    ~ < at na {
        : i n ? < - na at nb - na at nb
        : ( Slice i ) p ( slice_prefix [i] ( __big_view piece ) + n nb )
        ( __big_mul_into p ( slice_window [i] a at n ) b )
        : ( Slice i ) sum ( slice_window [i] r at + n nb )
        : u64 _none ( __big_add_into sum sum p )
        = at + at n
    }
}

// The same for two numbers of one length n (Karatsuba): with a = a1·B + a0 and
// b = b1·B + b0, a·b is a1·b1·B² + a0·b0, and between them
// a1·b0 + a0·b1 = a1·b1 + a0·b0 − (a0 − a1)·(b0 − b1): three products of
// half the length.
@ __big_mul_halves ( Slice i ) r ( Slice i ) a ( Slice i ) b → v {
    : i n ( slice_len [i] a )
    : i h / n 2
    : i m - n h
    : ( Slice i ) a_lo ( slice_prefix [i] a m )
    : ( Slice i ) a_hi ( slice_window [i] a m h )
    : ( Slice i ) b_lo ( slice_prefix [i] b m )
    : ( Slice i ) b_hi ( slice_window [i] b m h )
    // The two differences lie in `r` until their product is formed.
    : ( Slice i ) da ( slice_prefix [i] r m )
    : ( Slice i ) db ( slice_window [i] r m m )
    : b a_less ( __big_distance da a_lo a_hi )
    : b b_less ( __big_distance db b_lo b_hi )
    : ( Vec i ) cross ( __big_zeros * 2 m )
    : ( Slice i ) p ( __big_view cross )
    ( __big_mul_into p da db )
    ( __big_mul_into ( slice_prefix [i] r * 2 m ) a_lo b_lo )
    ( __big_mul_into ( slice_window [i] r * 2 m * 2 h ) a_hi b_hi )
    // r is [q0 | q1 | q2 | q3], m limbs each and q3 what is left: q1 and q2
    // become q0 + q1 + q2 and q1 + q2 + q3, less or plus `cross`.
    : ( Slice i ) q0 ( slice_prefix [i] r m )
    : ( Slice i ) q1 ( slice_window [i] r m m )
    : ( Slice i ) q2 ( slice_window [i] r * 2 m m )
    : ( Slice i ) q3 ( slice_window [i] r * 3 m - * 2 n * 3 m )
    : u64 both ( __big_add_into q2 q2 q1 )
    : u64 to2 + both ( __big_add_into q1 q2 q0 )
    : ~ u64 to3 + both ( __big_add_into q2 q2 q3 )
    = to3 + to3 ( __big_add_word q2 to2 )
    : ( Slice i ) mid ( slice_window [i] r m * 2 m )
    ? == a_less b_less { = to3 - to3 ( __big_sub_into mid mid p ) } { = to3 + to3 ( __big_add_into mid mid p ) }
    : u64 _none ( __big_add_word q3 to3 )
}

// dst = |a − b|, and whether a < b; `b` as long as `a` or a limb shorter.
@ __big_distance ( Slice i ) dst ( Slice i ) a ( Slice i ) b → b {
    : i nb ( slice_len [i] b )
    : b longer & > ( slice_len [i] a ) nb != 0 ( slice_at [i] a - ( slice_len [i] a ) 1 )
    ? & ! longer < ( __big_order ( slice_prefix [i] a nb ) b ) 0 {
        ( __big_fill dst 0 )
        : u64 _none ( __big_sub_into ( slice_prefix [i] dst nb ) b ( slice_prefix [i] a nb ) )
        ^ T
    } {}
    : u64 _none ( __big_sub_into dst a b )
    ^ F
}

// ── division ──────────────────────────────────────────────────────────
//
// By a word or by a longer number, a quotient limb is found with a
// multiplication by the divisor's reciprocal in place of a division (Möller
// and Granlund, Improved division by invariant integers, 2011).

// ⌊(2^128 − 1) / d⌋ − 2^64, for a `d` with its top bit set.
@ __big_reciprocal u64 d → u64 {
    : u64 v_a / 0x7fd00 >> d 55
    : u64 d40 + >> d 24 1
    : u64 v_b - - << v_a 11 >> * * v_a v_a d40 40 1
    : u64 v_c + << v_b 13 >> * v_b - << # u64 1 60 * v_b d40 47
    : u64 d63 + >> d 1 & d 1
    : u64 e - & >> v_c 1 - 0 & d 1 * v_c d63
    : u64 v_d + >> ( nurl_umulhi v_c e ) 1 << v_c 31
    ^ - - v_d ( nurl_mac_hi v_d d d 0 ) d
}

// The same of the two top limbs of a divisor, `hi` with its top bit set:
// ⌊(2^192 − 1) / (hi·2^64 + lo)⌋ − 2^64.
@ __big_reciprocal2 u64 hi u64 lo → u64 {
    : ~ u64 v ( __big_reciprocal hi )
    : ~ u64 p + * hi v lo
    ? < p lo {
        = v - v 1
        ? >= p hi { = v - v 1 = p - p hi } {}
        = p - p hi
    } {}
    : u64 t_hi ( nurl_mac_hi v lo 0 0 )
    : u64 t_lo ( nurl_mac_lo v lo 0 0 )
    = p + p t_hi
    ? < p t_hi {
        = v - v 1
        ? | > p hi & == p hi >= t_lo lo { = v - v 1 } {}
    } {}
    ^ v
}

// a = ⌊a / d⌋; the remainder. `d` has its top bit set, `v` is its reciprocal.
@ __big_div_word ( Slice i ) a u64 d u64 v → u64 {
    : ~ u64 rem 0
    : ~ i k ( slice_len [i] a )
    ~ > k 0 {
        = k - k 1
        : u64 x # u64 ( slice_at [i] a k )
        : u64 q_lo ( nurl_mac_lo v rem x 0 )
        : ~ u64 q + + ( nurl_mac_hi v rem x 0 ) rem 1
        : ~ u64 left - x * q d
        ? > left q_lo { = q - q 1 = left + left d } {}
        ? >= left d { = q + q 1 = left - left d } {}
        ( slice_put [i] a k # i q )
        = rem left
    }
    ^ rem
}

// q = ⌊a / b⌋ and a = a mod b, for |a| = |q| + |b| >= 2, the top bit of `b`
// set, the top |b| limbs of `a` below `b`, and `v` the reciprocal of the two
// top limbs of `b`.
@ __big_div_into ( Slice i ) q ( Slice i ) a ( Slice i ) b u64 v → v {
    : i m ( slice_len [i] q )
    : i n ( slice_len [i] b )
    ? | < m _BIG_DIVIDE < n _BIG_DIVIDE { ( __big_div_long q a b v ) ^ } {}
    ? >= m n {
        // The quotient in pieces of n limbs from the top, one of n limbs in
        // two halves.
        : i piece ? == m n - n / n 2 n
        : ~ i end m
        ~ > end 0 {
            : i at * / - end 1 piece piece
            ( __big_div_into ( slice_window [i] q at - end at ) ( slice_window [i] a at + n - end at ) b v )
            = end at
        }
        ^
    } {}
    // b = b1·B + b0 with b1 as long as the quotient: dividing by b1 alone
    // gives a quotient at most two too large.
    : i s - n m
    : ( Slice i ) b_lo ( slice_prefix [i] b s )
    : ( Slice i ) b_hi ( slice_window [i] b s m )
    : ( Slice i ) top ( slice_window [i] a n m )
    : ( Slice i ) rest ( slice_prefix [i] a n )
    : ~ i over 0
    ? == ( __big_order top b_hi ) 0 {
        // (the quotient by b1 has a limb too many: all ones, then)
        ( __big_fill q -1 )
        ( __big_fill top 0 )
        : ( Slice i ) low ( slice_window [i] a s m )
        = over - 0 # i ( __big_add_into low low b_hi )
    } { ( __big_div_into q ( slice_window [i] a s * 2 m ) b_hi v ) }
    : ( Vec i ) part ( __big_zeros n )
    ( __big_mul_into ( __big_view part ) q b_lo )
    = over + over # i ( __big_sub_into rest rest ( __big_view part ) )
    ~ > over 0 {
        : u64 _none ( __big_sub_word q 1 )
        = over - over # i ( __big_add_into rest rest b )
    }
}

// The same limb by limb (Knuth's algorithm D). `a` is held as its complement
// meanwhile: taking a multiple of `b` away is adding it there.
@ __big_div_long ( Slice i ) q ( Slice i ) a ( Slice i ) b u64 v → v {
    : i n ( slice_len [i] b )
    : u64 d_hi # u64 ( slice_at [i] b - n 1 )
    : u64 d_lo # u64 ( slice_at [i] b - n 2 )
    ( __big_complement a )
    : ~ i k ( slice_len [i] q )
    ~ > k 0 {
        = k - k 1
        : ( Slice i ) w ( slice_window [i] a k + n 1 )
        : u64 u2 # u64 ^^ ( slice_at [i] w n ) -1
        : u64 u1 # u64 ^^ ( slice_at [i] w - n 1 ) -1
        : u64 u0 # u64 ^^ ( slice_at [i] w - n 2 ) -1
        : ~ u64 digit # u64 -1
        ? | < u2 d_hi & == u2 d_hi < u1 d_lo { = digit ( __big_digit u2 u1 u0 d_hi d_lo v ) } {}
        : u64 carry ( __big_addmul ( slice_prefix [i] w n ) b digit )
        // What is left of `a` ends below this limb, unless the digit was one
        // too large.
        ? != + carry # u64 ( slice_at [i] w n ) # u64 -1 {
            = digit - digit 1
            : ( Slice i ) low ( slice_prefix [i] w n )
            : u64 _none ( __big_sub_into low low b )
        } {}
        ( slice_put [i] w n -1 )
        ( slice_put [i] q k # i digit )
    }
    ( __big_complement a )
}

// ⌊(u2, u1, u0) / (d_hi, d_lo)⌋, for (u2, u1) < (d_hi, d_lo): the quotient
// limb of the whole division, or one more.
@ __big_digit u64 u2 u64 u1 u64 u0 u64 d_hi u64 d_lo u64 v → u64 {
    : u64 v_lo ( nurl_mac_lo v u2 u1 0 )
    : ~ u64 q + ( nurl_mac_hi v u2 u1 0 ) u2
    : u64 mid - u1 * q d_hi
    : u64 t_lo ( nurl_mac_lo d_lo q 0 0 )
    : u64 t_hi ( nurl_mac_hi d_lo q 0 0 )
    // (left_hi, left_lo) = (mid, u0) − (t_hi, t_lo) − (d_hi, d_lo)
    : u64 a_lo ( nurl_subb_lo u0 t_lo 0 )
    : u64 a_hi - - mid t_hi ( nurl_subb_hi u0 t_lo 0 )
    : ~ u64 left_lo ( nurl_subb_lo a_lo d_lo 0 )
    : ~ u64 left_hi - - a_hi d_hi ( nurl_subb_hi a_lo d_lo 0 )
    = q + q 1
    ? >= left_hi v_lo {
        = q - q 1
        : u64 lo ( nurl_addc_lo left_lo d_lo 0 )
        = left_hi + + left_hi d_hi ( nurl_addc_hi left_lo d_lo 0 )
        = left_lo lo
    } {}
    ? | > left_hi d_hi & == left_hi d_hi >= left_lo d_lo { = q + q 1 } {}
    ^ q
}

: __BigParts { ( Vec i ) quot ( Vec i ) rem }

// The limbs of `a` from its lowest that is not zero on.
@ __big_low_zeros ( Slice i ) a → i {
    : i n ( slice_len [i] a )
    : ~ i k 0
    ~ & < k n == ( slice_at [i] a k ) 0 { = k + k 1 }
    ^ k
}

// ⌊a / b⌋ and a mod b, all trimmed; `b` is not zero.
@ __big_divide ( Slice i ) a ( Slice i ) b → __BigParts {
    ? < ( __big_order a b ) 0 { ^ @ __BigParts { ( vec_new [i] ) ( slice_to_vec [i] a ) } } {}
    // Zero limbs at the low end of `b` (a power of ten has them) take no part:
    // the limbs of `a` over them are the low end of the remainder.
    : i skip ( __big_low_zeros b )
    : ( Slice i ) x ( slice_window [i] a skip - ( slice_len [i] a ) skip )
    : ( Slice i ) y ( slice_window [i] b skip - ( slice_len [i] b ) skip )
    : i n ( slice_len [i] y )
    // `rest` starts as x·2^bits with a limb to spare, for the `bits` that take
    // the top of `y` to the top of its limb, and ends as the remainder times
    // 2^bits.
    : i bits ( nurl_clz ( slice_at [i] y - n 1 ) )
    : ( Vec i ) rest ( __big_zeros + ( slice_len [i] x ) 1 )
    ( __big_shift_up ( __big_view rest ) x bits )
    : ( Vec i ) quot ( __big_quotient ( __big_view rest ) y bits )
    : ( Slice i ) left ( slice_prefix [i] ( __big_view rest ) n )
    ( __big_shift_down left bits )
    : ( Vec i ) rem ( __big_zeros + skip n )
    : i _low ( slice_copy [i] ( __big_view rem ) ( slice_prefix [i] a skip ) )
    : i _high ( slice_copy [i] ( slice_window [i] ( __big_view rem ) skip n ) left )
    ( __big_trim rem )
    ^ @ __BigParts { quot rem }
}

// q = ⌊rest / (y·2^bits)⌋, trimmed, and the remainder in the low |y| limbs of
// `rest`; the top limb of `rest` is below that of y·2^bits.
@ __big_quotient ( Slice i ) rest ( Slice i ) y i bits → ( Vec i ) {
    : i n ( slice_len [i] y )
    : ( Vec i ) scaled ( __big_zeros n )
    : ( Slice i ) d ( __big_view scaled )
    ( __big_shift_up d y bits )
    : u64 d_hi # u64 ( slice_at [i] d - n 1 )
    : ~ i m - ( slice_len [i] rest ) n
    // (one limb fewer when the top one would be zero)
    ? & == ( slice_at [i] rest - + m n 1 ) 0 < ( __big_order ( slice_window [i] rest - m 1 n ) d ) 0 { = m - m 1 } {}
    : ( Vec i ) quot ( __big_zeros m )
    ? == n 1 {
        : u64 left ( __big_div_word rest d_hi ( __big_reciprocal d_hi ) )
        : i _n ( slice_copy [i] ( __big_view quot ) rest )
        ( slice_put [i] rest 0 # i left )
    } {
        : u64 v ( __big_reciprocal2 d_hi # u64 ( slice_at [i] d - n 2 ) )
        ( __big_div_into ( __big_view quot ) ( slice_prefix [i] rest + m n ) d v )
    }
    ( __big_trim quot )
    ^ quot
}

// a·b, untrimmed: |a| + |b| limbs. Zero limbs at the low end of either take no
// part in the work.
@ __big_product ( Slice i ) a ( Slice i ) b → ( Vec i ) {
    : i na ( slice_len [i] a )
    : i nb ( slice_len [i] b )
    : ( Vec i ) out ( __big_zeros + na nb )
    : i za ( __big_low_zeros a )
    : i zb ( __big_low_zeros b )
    ? | == za na == zb nb { ^ out } {}
    : i low + za zb
    ( __big_mul_into ( slice_window [i] ( __big_view out ) low - + na nb low ) ( slice_window [i] a za - na za ) ( slice_window [i] b zb - nb zb ) )
    ^ out
}

// ── Public constructors ───────────────────────────────────────────────

@ bigint_zero → BigInt { ^ @ BigInt { F ( vec_new [i] ) } }

// A magnitude of one limb.
@ __big_word i w → ( Vec i ) {
    : ( Vec i ) v ( __big_zeros 1 )
    ( vec_put [i] v 0 w )
    ^ v
}

@ bigint_from_i i n → BigInt {
    ? == n 0 { ^ ( bigint_zero ) } {}
    // (−n of i64 min wraps to itself: 2^63, read as u64)
    ? < n 0 { ^ @ BigInt { T ( __big_word - 0 n ) } } {}
    ^ @ BigInt { F ( __big_word n ) }
}

@ bigint_clone BigInt x → BigInt { ^ @ BigInt { . x neg ( vec_clone [i] . x limbs ) } }

// Its fields go with their owner; this lets go of them early (optional).
@ bigint_free sink BigInt x → v {}

@ bigint_is_zero BigInt x → b { ^ == ( vec_len [i] . x limbs ) 0 }

// The number of this sign and this trimmed magnitude (zero has no sign).
@ __big_signed b neg sink ( Vec i ) mag → BigInt {
    : b sign & neg > ( vec_len [i] mag ) 0
    ^ @ BigInt { sign mag }
}

@ bigint_neg BigInt x → BigInt { ^ ( __big_signed ! . x neg ( vec_clone [i] . x limbs ) ) }

@ bigint_trailing_zero_bits BigInt x → i {
    : ( Slice i ) a ( __big_view . x limbs )
    : i k ( __big_low_zeros a )
    ? == k ( slice_len [i] a ) { ^ 0 } {}
    ^ + * 64 k ( nurl_ctz ( slice_at [i] a k ) )
}

// ── Comparison ────────────────────────────────────────────────────────

@ bigint_cmp BigInt x BigInt y → i {
    ? != . x neg . y neg { ^ ? . x neg -1 1 } {}
    : i c ( __big_order ( __big_view . x limbs ) ( __big_view . y limbs ) )
    // Both negative → larger magnitude is the smaller value.
    ^ ? . x neg - 0 c c
}

// ── Arithmetic ────────────────────────────────────────────────────────

// x + y, or x − y: `y_neg` is the sign y counts with.
@ __big_sum BigInt x BigInt y b y_neg → BigInt {
    : ( Slice i ) a ( __big_view . x limbs )
    : ( Slice i ) b ( __big_view . y limbs )
    : i na ( slice_len [i] a )
    : i nb ( slice_len [i] b )
    ? == . x neg y_neg {
        : i n ? > na nb na nb
        : ( Vec i ) sum ( __big_zeros + n 1 )
        : ( Slice i ) low ( slice_prefix [i] ( __big_view sum ) n )
        : u64 top ? >= na nb ( __big_add_into low a b ) ( __big_add_into low b a )
        ( vec_put [i] sum n # i top )
        ( __big_trim sum )
        ^ ( __big_signed y_neg sum )
    } {}
    // Opposite signs: the smaller magnitude is taken from the larger, whose
    // sign the result has.
    : i c ( __big_order a b )
    ? == c 0 { ^ ( bigint_zero ) } {}
    : ( Vec i ) diff ( __big_zeros ? > c 0 na nb )
    : u64 _none ? > c 0 ( __big_sub_into ( __big_view diff ) a b ) ( __big_sub_into ( __big_view diff ) b a )
    ( __big_trim diff )
    ^ ( __big_signed ? > c 0 . x neg y_neg diff )
}

@ bigint_add BigInt x BigInt y → BigInt { ^ ( __big_sum x y . y neg ) }

@ bigint_sub BigInt x BigInt y → BigInt { ^ ( __big_sum x y ! . y neg ) }

@ bigint_mul BigInt x BigInt y → BigInt {
    : ( Vec i ) out ( __big_product ( __big_view . x limbs ) ( __big_view . y limbs ) )
    ( __big_trim out )
    ^ ( __big_signed != . x neg . y neg out )
}

// Quotient and remainder of truncated division, matching the native `/` and
// `%`. Panics on a zero divisor.
@ bigint_divrem BigInt x BigInt y → BigDivRem {
    ? ( bigint_is_zero y ) { ( panic `bigint_divrem: division by zero` ) } {}
    : __BigParts p ( __big_divide ( __big_view . x limbs ) ( __big_view . y limbs ) )
    ^ @ BigDivRem { ( __big_signed != . x neg . y neg . p quot ) ( __big_signed . x neg . p rem ) }
}

// Truncated quotient (rounds toward zero), matching the native `/`.
// Panics on a zero divisor.
@ bigint_div BigInt x BigInt y → BigInt {
    ? ( bigint_is_zero y ) { ( panic `bigint_div: division by zero` ) } {}
    : __BigParts p ( __big_divide ( __big_view . x limbs ) ( __big_view . y limbs ) )
    ^ ( __big_signed != . x neg . y neg . p quot )
}

// Remainder of truncated division (takes the dividend's sign), matching
// the native `%`: x == (x/y)*y + x%y. Panics on a zero divisor.
@ bigint_rem BigInt x BigInt y → BigInt {
    ? ( bigint_is_zero y ) { ( panic `bigint_rem: division by zero` ) } {}
    : __BigParts p ( __big_divide ( __big_view . x limbs ) ( __big_view . y limbs ) )
    ^ ( __big_signed . x neg . p rem )
}

// ── Formatting / parsing ──────────────────────────────────────────────

// The powers 10^19, 10^38, 10^76, …: entry j is ten to 19·2^j, and the last
// has 2^j <= most, for most >= 1.
@ __big_tens i most → ( Vec ( Vec i ) ) {
    : ( Vec ( Vec i ) ) tens ( vec_new [( Vec i )] )
    ( vec_push [( Vec i )] tens ( __big_word # i ( __big_ten19 ) ) )
    : ~ i j 0
    ~ <= << 2 j most {
        : ( Slice i ) last ( __big_view ( vec_at [( Vec i )] tens j ) )
        : ( Vec i ) next ( __big_product last last )
        ( __big_trim next )
        ( vec_push [( Vec i )] tens next )
        = j + j 1
    }
    ^ tens
}

// The largest j with 2^j <= n, for n >= 1.
@ __big_log2 i n → i { ^ - 63 ( nurl_clz n ) }

@ bigint_pow10 i k → BigInt {
    ? <= k 0 { ^ ( bigint_from_i 1 ) } {}
    // 10^k = (10^19)^words · 10^(k mod 19), the first by its exponent's bits.
    : i words / k _BIG_DIGITS
    : ~ ( Vec i ) acc ( __big_word 1 )
    : ~ i j ? > words 0 + ( __big_log2 words ) 1 0
    ~ > j 0 {
        = j - j 1
        : ( Slice i ) half ( __big_view acc )
        : ( Vec i ) twice ( __big_product half half )
        ( vec_push [i] twice 0 )
        ? == & >> words j 1 1 { : u64 _none ( __big_scale ( __big_view twice ) ( __big_ten19 ) 0 ) } {}
        ( __big_trim twice )
        = acc twice
    }
    : ~ u64 rest 1
    : ~ i r % k _BIG_DIGITS
    ~ > r 0 { = rest * rest 10 = r - r 1 }
    ( vec_push [i] acc 0 )
    : u64 _none ( __big_scale ( __big_view acc ) rest 0 )
    ( __big_trim acc )
    ^ @ BigInt { F acc }
}

// `g` below 10^19 as the 19 digits of `out`.
@ __big_write_group ( Slice u ) out u64 g → v {
    : ( Slice u ) t ( slice_prefix [u] out _BIG_DIGITS )
    : ~ u64 left g
    : ~ i k _BIG_DIGITS
    ~ > k 1 {
        = k - k 2
        : u64 rest / left 100
        : i two # i - left * rest 100
        ( slice_put [u] t k # u + 48 / two 10 )
        ( slice_put [u] t + k 1 # u + 48 % two 10 )
        = left rest
    }
    ( slice_put [u] t 0 # u + 48 # i left )
}

// The magnitude `x` as decimal digits over all of `out`, zeros in front. `out`
// is a number of groups of 19 digits, enough for `x`. By a word at a time.
@ __big_write_short ( Slice u ) out ( Slice i ) x → v {
    : ~ i at ( slice_len [u] out )
    : ~ i left ( slice_len [i] x )
    : ~ u64 last ? > left 0 # u64 ( slice_at [i] x 0 ) 0
    ? > left 1 {
        : ( Vec i ) work ( slice_to_vec [i] x )
        : u64 v ( __big_reciprocal ( __big_ten19 ) )
        ~ > left 1 {
            = at - at _BIG_DIGITS
            : ( Slice i ) w ( slice_prefix [i] ( __big_view work ) left )
            ( __big_write_group ( slice_window [u] out at _BIG_DIGITS ) ( __big_div_word w ( __big_ten19 ) v ) )
            ? == ( slice_at [i] w - left 1 ) 0 { = left - left 1 } {}
        }
        = last # u64 ( vec_at [i] work 0 )
    } {}
    ~ > at 0 {
        = at - at _BIG_DIGITS
        ( __big_write_group ( slice_window [u] out at _BIG_DIGITS ) % last ( __big_ten19 ) )
        = last / last ( __big_ten19 )
    }
}

// The same, by halves while `x` is long.
@ __big_write ( Slice u ) out ( Slice i ) x ( Vec ( Vec i ) ) tens → v {
    : i n ( slice_len [i] x )
    ? < n _BIG_PRINT { ( __big_write_short out x ) ^ } {}
    : i size ( slice_len [u] out )
    // Divided by a power of ten about half as long: the quotient's digits,
    // then the remainder's.
    : i j ( __big_log2 / + n 2 2 )
    : __BigParts p ( __big_divide x ( __big_view ( vec_at [( Vec i )] tens j ) ) )
    : i low * _BIG_DIGITS << 1 j
    ( __big_write ( slice_prefix [u] out - size low ) ( __big_view . p quot ) tens )
    ( __big_write ( slice_window [u] out - size low low ) ( __big_view . p rem ) tens )
}

@ bigint_to_string BigInt x → String {
    : ( Slice i ) mag ( __big_view . x limbs )
    : i n ( slice_len [i] mag )
    ? == n 0 { ^ ( string_from `0` ) } {}
    // 64·log10(2) = 19.266 digits a limb: 1 + 1/71 groups of 19 hold them.
    // One place in front is for the sign.
    : i size + 1 * _BIG_DIGITS + + n / n 71 1
    : ( Vec u ) text ( vec_with_cap_packed [u] size )
    : b _ok ( vec_resize_zeroed [u] text size )
    : ( Slice u ) t ( slice_from_vec [u] text )
    : ( Slice u ) digits ( slice_window [u] t 1 - size 1 )
    ? < n _BIG_PRINT { ( __big_write_short digits mag ) } { ( __big_write digits mag ( __big_tens / + n 2 2 ) ) }
    : ~ i at 1
    ~ == ( slice_byte t at ) 48 { = at + at 1 }
    ? . x neg { = at - at 1 ( slice_put [u] t at # u 45 ) } {}
    ^ ( string_from_slice t at - size at )
}

// The magnitude whose digits in base 10^19 are `groups`, the lowest first;
// trimmed. By a word at a time.
@ __big_read_short ( Slice i ) groups → ( Vec i ) {
    : ~ i k ( slice_len [i] groups )
    : ( Vec i ) out ( __big_zeros k )
    : ( Slice i ) o ( __big_view out )
    : ~ i used 0
    ~ > k 0 {
        = k - k 1
        : u64 top ( __big_scale ( slice_prefix [i] o used ) ( __big_ten19 ) # u64 ( slice_at [i] groups k ) )
        ? != top 0 { ( slice_put [i] o used # i top ) = used + used 1 } {}
    }
    ( __big_trim out )
    ^ out
}

// The same, by halves while there are many.
@ __big_read ( Slice i ) groups ( Vec ( Vec i ) ) tens → ( Vec i ) {
    : i n ( slice_len [i] groups )
    ? < n _BIG_PARSE { ^ ( __big_read_short groups ) } {}
    : i j ( __big_log2 - n 1 )
    : i low << 1 j
    : ( Vec i ) hi ( __big_read ( slice_window [i] groups low - n low ) tens )
    : ( Vec i ) lo ( __big_read ( slice_prefix [i] groups low ) tens )
    // hi·10^(19·low) + lo
    : ( Vec i ) out ( __big_product ( __big_view hi ) ( __big_view ( vec_at [( Vec i )] tens j ) ) )
    : ( Slice i ) o ( __big_view out )
    : u64 _none ( __big_add_into o o ( __big_view lo ) )
    ( __big_trim out )
    ^ out
}

@ bigint_from_string s str → !BigInt ParseErr {
    : ( Slice u ) t ( slice_of_str str )
    : i n ( slice_len [u] t )
    ? == n 0 { ^ @ !BigInt ParseErr { F @ ParseErr { Empty } } } {}
    : i c ( slice_byte t 0 )
    : i from ? | == c 45 == c 43 1 0
    ? == from n { ^ @ !BigInt ParseErr { F @ ParseErr { Empty } } } {}
    // Groups of 19 digits, the lowest first.
    : ( Vec i ) groups ( __big_zeros / + - n from - _BIG_DIGITS 1 _BIG_DIGITS )
    : ~ i end n
    : ~ i k 0
    ~ > end from {
        : i start ? > - end _BIG_DIGITS from - end _BIG_DIGITS from
        : ( Slice u ) w ( slice_window [u] t start - end start )
        : ~ u64 g 0
        : ~ i q 0
        ~ < q ( slice_len [u] w ) {
            : i d - ( slice_byte w q ) 48
            ? | < d 0 > d 9 { ^ @ !BigInt ParseErr { F @ ParseErr { BadFormat } } } {}
            = g + * g 10 # u64 d
            = q + q 1
        }
        ( vec_put [i] groups k # i g )
        = k + k 1
        = end start
    }
    : ( Slice i ) g ( __big_view groups )
    : ( Vec i ) mag ? < k _BIG_PARSE ( __big_read_short g ) ( __big_read g ( __big_tens - k 1 ) )
    ^ @ !BigInt ParseErr { T ( __big_signed == c 45 mag ) }
}

// ── byte I/O + modular exponentiation (RSA / DH support) ──────────
// These let BigInt carry cryptographic integers (moduli, signatures)
// to and from their big-endian wire form and do s^e mod n.

// Big-endian bytes → non-negative BigInt.
@ bigint_from_bytes_be ( Vec u ) b → BigInt {
    : ( Slice u ) s ( slice_from_vec [u] b )
    : i n ( slice_len [u] s )
    : ( Vec i ) limbs ( __big_zeros / + n 7 8 )
    : ~ i k 0
    : ~ i end n
    ~ > end 0 {
        : ~ i at ? > end 8 - end 8 0
        : i start at
        : ~ i w 0
        ~ < at end { = w | << w 8 ( slice_byte s at ) = at + at 1 }
        ( vec_put [i] limbs k w )
        = k + k 1
        = end start
    }
    ( __big_trim limbs )
    ^ @ BigInt { F limbs }
}

// Non-negative BigInt → big-endian bytes, left-padded with zeros to at
// least `minlen` (use 0 for the minimal encoding). RSA wants the result
// padded to the modulus byte-length.
@ bigint_to_bytes_be BigInt x i minlen → ( Vec u ) {
    : ( Slice i ) a ( __big_view . x limbs )
    : i len / + ( __bigint_bitlen x ) 7 8
    : i outlen ? > minlen len minlen len
    : ( Vec u ) out ( vec_zeroed [u] outlen )
    : ( Slice u ) o ( slice_from_vec [u] out )
    : ~ i k 0
    ~ < k len {
        ( slice_put [u] o - - outlen 1 k # u & >> ( slice_at [i] a / k 8 ) * 8 % k 8 255 )
        = k + k 1
    }
    ^ out
}

// Bit length of a non-negative BigInt (0 → 0), whether or not its limbs are
// trimmed.
@ __bigint_bitlen BigInt x → i {
    : ( Slice i ) a ( __big_view . x limbs )
    : i n ( __big_len a )
    ? == n 0 { ^ 0 } {}
    ^ - * 64 n ( nurl_clz ( slice_at [i] a - n 1 ) )
}

// (a * b) mod m, for non-negative a and b, trimmed or not.
@ __mulmod BigInt a BigInt b BigInt m → BigInt {
    : ( Vec i ) t ( __big_product ( __big_view . a limbs ) ( __big_view . b limbs ) )
    ( __big_trim t )
    : __BigParts p ( __big_divide ( __big_view t ) ( __big_view . m limbs ) )
    ^ ( __big_signed F . p rem )
}

// Constant-time conditional swap of two NON-NEGATIVE BigInts' magnitudes.
// `bit` ∈ {0,1}: swap the limb contents iff bit == 1, with no branch on the
// bit (masked XOR swap). Both limb vectors are first zero-padded to a common
// length so the per-limb merge is uniform. Magnitude-only — the sign field is
// a by-value struct member and is not touched (modpow keeps everything ≥ 0).
@ __bigint_cswap BigInt a BigInt b i bit → v {
    : ( Vec i ) la . a limbs
    : ( Vec i ) lb . b limbs
    : i na ( vec_len [i] la )
    : i nb ( vec_len [i] lb )
    : i L ? > na nb na nb
    ~ < ( vec_len [i] la ) L { ( vec_push [i] la 0 ) }
    ~ < ( vec_len [i] lb ) L { ( vec_push [i] lb 0 ) }
    : i mask - 0 bit  // bit=1 → all ones, bit=0 → 0
    : ~ i k 0
    ~ < k L {
        : i av ( vec_at [i] la k )
        : i bv ( vec_at [i] lb k )
        : i t & mask ^^ av bv
        ( vec_put [i] la k ^^ av t )
        ( vec_put [i] lb k ^^ bv t )
        = k + k 1
    }
}

// Constant-time select of one of two NON-NEGATIVE BigInts: returns a fresh
// copy of `a` if bit == 1, else of `b`, with no branch on `bit` (per-limb
// masked merge over a common zero-padded length). Used by the branchless
// P-256 scalar-multiply point select.
@ bigint_cselect i bit BigInt a BigInt b → BigInt {
    : ( Vec i ) la . a limbs
    : ( Vec i ) lb . b limbs
    : i na ( vec_len [i] la )
    : i nb ( vec_len [i] lb )
    : i L ? > na nb na nb
    : i mask - 0 bit  // bit=1 → all ones, bit=0 → 0
    : ( Vec i ) out ( __big_zeros L )
    : ~ i k 0
    ~ < k L {
        : i av ? < k na ( vec_at [i] la k ) 0
        : i bv ? < k nb ( vec_at [i] lb k ) 0
        ( vec_put [i] out k | & mask av & ^^ mask -1 bv )
        = k + k 1
    }
    ( __big_trim out )
    ^ @ BigInt { F out }
}

// base^exp mod m (all non-negative), via the Montgomery powering ladder.
// Unlike textbook square-and-multiply — which multiplies only on 1-bits and
// runs for bit-length(exp) iterations — this performs EXACTLY two modular
// multiplies every iteration for a FIXED count — the modulus's bit length
// rounded up to a multiple of 16, or the exponent's when that is more —
// selecting registers with a
// constant-time swap. Every exponent bit counts, those above the
// modulus's bit length too (a blinded RSA exponent, d + r·φ, is wider
// than n); leading zero bits only square 1. For every exponent no wider
// than the modulus, then, neither the per-bit operation
// sequence nor the loop count depends on the secret exponent: a co-resident
// cache / SPA observer sees a uniform square-multiply trace regardless of the
// RSA private exponent d. (The underlying BigInt mul/rem are still operand-
// value-dependent in time — RSA base blinding covers that residual; see
// docs/CRYPTO.md §3.) The exponent here may be public (r^e) or secret
// (RSA d); the ladder is correct and CT-control-flow for both.
@ bigint_modpow BigInt base BigInt exp BigInt m → BigInt {
    : ~ BigInt R0 ( bigint_from_i 1 )
    : ~ BigInt R1 ( bigint_rem base m )
    : ( Vec i ) elimbs . exp limbs
    : i enl ( vec_len [i] elimbs )
    // (the exponent's length by sixteens, never its bits, can lengthen the
    // ladder)
    : i mw * 16 / + ( __bigint_bitlen m ) 15 16
    : i ew * 16 / + ( __bigint_bitlen exp ) 15 16
    : i bl ? > ew mw ew mw
    : ~ i i - bl 1
    ~ >= i 0 {
        : i li / i 64
        : i lv ? < li enl ( vec_at [i] elimbs li ) 0
        : i bit & 1 >> lv % i 64
        ( __bigint_cswap R0 R1 bit )
        : BigInt t1 ( __mulmod R0 R1 m )  // R1 ← R0·R1
        : BigInt t0 ( __mulmod R0 R0 m )  // R0 ← R0²
        = R1 t1
        = R0 t0
        ( __bigint_cswap R0 R1 bit )
        = i - i 1
    }
    ^ R0
}

// Modular inverse a^{-1} mod m via the iterative extended Euclidean
// algorithm. Returns 0 (the zero BigInt) when a is not invertible mod m
// (gcd(a, m) != 1). `m` must be positive; `a` is reduced into [0, m) first.
// Used for RSA blinding (unblinding by r^{-1}), where m = n is composite so
// Fermat inversion does not apply.
@ bigint_modinv BigInt a BigInt m → BigInt {
    : BigInt one ( bigint_from_i 1 )
    // old_r = a mod m, normalized non-negative; r = m.
    : ~ BigInt old_r ( bigint_rem a m )
    ? . old_r neg { : BigInt t ( bigint_add old_r m ) = old_r t } {}
    : ~ BigInt r ( bigint_clone m )
    : ~ BigInt old_s ( bigint_from_i 1 )
    : ~ BigInt s ( bigint_zero )
    ~ ! ( bigint_is_zero r ) {
        // (old_r, r) ← (r, old_r − q·r)
        : BigDivRem d ( bigint_divrem old_r r )
        = old_r r = r . d rem
        // (old_s, s) ← (s, old_s − q·s)
        : BigInt qs ( bigint_mul . d quot s )
        : BigInt ns ( bigint_sub old_s qs )
        = old_s s = s ns
    }
    : ~ BigInt res ( bigint_zero )
    ? == ( bigint_cmp old_r one ) 0 {
        // res = old_s mod m, normalized into [0, m).
        : BigInt sm ( bigint_rem old_s m )
        ? . sm neg { = res ( bigint_add sm m ) } { = res sm }
    } {}
    ^ res
}
