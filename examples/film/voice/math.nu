// math.nu: the arithmetic of the inner loops.
//
// Every loop here is plain NURL. `simd v4` compiles each function for the
// baseline CPU, AVX2 and AVX-512 and picks one when the program runs. The
// transcendental functions are computed in double from polynomials written out
// below, so no libm is involved, and rounded once to f32.

$ `stdlib/std/floatbits.nu`
$ `tensor.nu`

: f PI 3.141592653589793
: f PI_LO 1.2246467991473532e-16
: f INV_PI 0.3183098861837907
: f LN2_HI 0.6931471803691238
: f LN2_LO 1.9082149292705877e-10
: f INV_LN2 1.4426950408889634
// Adding this and taking it away again rounds a double to an integer.
: f SNAP 6755399441055744.0

// ── one value ────────────────────────────────────────────────────────

inline @ m_round f x → f { ^ - + x SNAP SNAP }

inline @ m_floor f x → f {
    : f r ( m_round x )
    ^ ? > r x - r 1.0 r
}

// A double that is a whole number, below 2^51, as an integer: its digits are
// the low bits of its sum with SNAP.
inline @ m_int f x → i { ^ - ( f64_to_bits + x SNAP ) 4843621399236968448 }

// Towards zero.
inline @ m_trunc f x → i { ^ ? < x 0.0 - 0 ( m_int ( m_floor - 0.0 x ) ) ( m_int ( m_floor x ) ) }

// sin x: x = n pi + r, sin x = (-1)^n sin r, |r| <= pi/2.
inline @ m_sin f x → f {
    : f n ( m_round * x INV_PI )
    : f r - - x * n PI * n PI_LO
    : f odd - n * 2.0 ( m_round * n 0.5 )
    : f sign - 1.0 * 2.0 * odd odd
    : f z * r r
    : f p8 + -7.647163731819816e-13 * z 2.8114572543455206e-15
    : f p7 + 1.6059043836821613e-10 * z p8
    : f p6 + -2.505210838544172e-08 * z p7
    : f p5 + 2.7557319223985893e-06 * z p6
    : f p4 + -0.0001984126984126984 * z p5
    : f p3 + 0.008333333333333333 * z p4
    : f p2 + -0.16666666666666666 * z p3
    ^ * sign + r * r * z p2
}

inline @ m_cos f x → f { ^ ( m_sin + x 1.5707963267948966 ) }

// e^x: x = n ln 2 + r, |r| <= ln 2 / 2. Outside -708 … 709 it is held there.
inline @ m_exp f x → f {
    : f lo ? < x -708.0 -708.0 x
    : f v ? > lo 709.0 709.0 lo
    : f t + * v INV_LN2 SNAP
    : f n - t SNAP
    : f r - - v * n LN2_HI * n LN2_LO
    : f p11 + 2.505210838544172e-08 * r 2.08767569878681e-09
    : f p10 + 2.755731922398589e-07 * r p11
    : f p9 + 2.7557319223985893e-06 * r p10
    : f p8 + 2.48015873015873e-05 * r p9
    : f p7 + 0.0001984126984126984 * r p8
    : f p6 + 0.001388888888888889 * r p7
    : f p5 + 0.008333333333333333 * r p6
    : f p4 + 0.041666666666666664 * r p5
    : f p3 + 0.16666666666666666 * r p4
    : f p2 + 0.5 * r p3
    : f p1 + 1.0 * r p2
    : f p0 + 1.0 * r p1
    : f two ( bits_to_f64 << + ( f64_to_bits t ) 1023 52 )
    ^ * two p0
}

// a b + c, rounded once to f32.
inline @ m_fma f32 a f32 b f32 c → f32 { ^ # f32 + * # f a # f b # f c }

inline @ m_sigmoid f x → f { ^ / 1.0 + 1.0 ( m_exp - 0.0 x ) }

// atan t for |t| <= tan(pi/8), the Taylor series.
inline @ __atan_small f t → f {
    : f z * t t
    : f a14 + 0.034482758620689655 * z -0.03225806451612903
    : f a13 + -0.037037037037037035 * z a14
    : f a12 + 0.04 * z a13
    : f a11 + -0.043478260869565216 * z a12
    : f a10 + 0.047619047619047616 * z a11
    : f a9 + -0.05263157894736842 * z a10
    : f a8 + 0.058823529411764705 * z a9
    : f a7 + -0.06666666666666667 * z a8
    : f a6 + 0.07692307692307693 * z a7
    : f a5 + -0.09090909090909091 * z a6
    : f a4 + 0.1111111111111111 * z a5
    : f a3 + -0.14285714285714285 * z a4
    : f a2 + 0.2 * z a3
    : f a1 + -0.3333333333333333 * z a2
    ^ + t * t * z a1
}

@ m_atan f x → f {
    ? != x x { ^ x } {}
    : f a ? < x 0.0 - 0.0 x x
    : b flip > a 1.0
    : f t ? flip / 1.0 a a
    : b mid > t 0.4142135623730951
    : f s ? mid / - t 1.0 + t 1.0 t
    : f v + ? mid 0.7853981633974483 0.0 ( __atan_small s )
    : f w ? flip - 1.5707963267948966 v v
    ^ ? < x 0.0 - 0.0 w w
}

// Newton's iteration from an estimate made by halving the exponent.
@ m_sqrt f x → f {
    ? > x 0.0 {} { ^ ? == x 0.0 x / 0.0 0.0 }
    : ~ f y ( bits_to_f64 + >> ( f64_to_bits x ) 1 2303591209400008704 )
    : ~ i k 0
    ~ < k 5 { = y * 0.5 + y / x y = k + k 1 }
    ^ y
}

// ── one operand ──────────────────────────────────────────────────────
//
// The v_ functions are the inner loops and check nothing: the caller has
// already compared `n` with the blocks its pointers lead into. `y` may be one
// of the inputs, element for element, and overlaps them in no other way.

// SAFETY: the caller has `n` elements at `y` and at `a`.
simd v4 raw @ v_sin * f32 y * f32 a i n → v {
    : ~ i k 0
    ~ < k n { = . y k # f32 ( m_sin # f . a k ) = k + k 1 }
}

// SAFETY: the caller has `n` elements at `y` and at `a`.
simd v4 raw @ v_cos * f32 y * f32 a i n → v {
    : ~ i k 0
    ~ < k n { = . y k # f32 ( m_cos # f . a k ) = k + k 1 }
}

// SAFETY: the caller has `n` elements at `y` and at `a`.
simd v4 raw @ v_exp * f32 y * f32 a i n → v {
    : ~ i k 0
    ~ < k n { = . y k # f32 ( m_exp # f . a k ) = k + k 1 }
}

// The rational function onnxruntime takes for tanh, in f32, bit for bit. The
// model's unvoiced stretches are the tanh of one constant, and the noise the
// STFT then rounds that constant to is part of the sound (stft.nu).
// SAFETY: the caller has `n` elements at `y` and at `a`.
simd v4 raw @ v_tanh * f32 y * f32 a i n → v {
    : f32 nine 9.0
    : f32 minus_nine -9.0
    : f32 a13 -2.76076847742355e-16
    : f32 a11 2.00018790482477e-13
    : f32 a9 -8.60467152213735e-11
    : f32 a7 5.12229709037114e-08
    : f32 a5 1.48572235717979e-05
    : f32 a3 6.37261928875436e-04
    : f32 a1 4.89352455891786e-03
    : f32 b6 1.19825839466702e-06
    : f32 b4 1.18534705686654e-04
    : f32 b2 2.26843463243900e-03
    : f32 b0 4.89352518554385e-03
    : ~ i k 0
    ~ < k n {
        : f32 u . a k
        : f32 lo ? < u minus_nine minus_nine u
        : f32 x ? > lo nine nine lo
        : f32 z * x x
        : f32 p11 ( m_fma z a13 a11 )
        : f32 p9 ( m_fma p11 z a9 )
        : f32 p7 ( m_fma p9 z a7 )
        : f32 p5 ( m_fma p7 z a5 )
        : f32 p3 ( m_fma p5 z a3 )
        : f32 p1 ( m_fma p3 z a1 )
        : f32 q4 ( m_fma z b6 b4 )
        : f32 q2 ( m_fma q4 z b2 )
        : f32 q0 ( m_fma q2 z b0 )
        = . y k / * p1 x q0
        = k + k 1
    }
}

// SAFETY: the caller has `n` elements at `y` and at `a`.
simd v4 raw @ v_sigmoid * f32 y * f32 a i n → v {
    : ~ i k 0
    ~ < k n { = . y k # f32 ( m_sigmoid # f . a k ) = k + k 1 }
}

// SAFETY: the caller has `n` elements at `y` and at `a`.
raw @ v_atan * f32 y * f32 a i n → v {
    : ~ i k 0
    ~ < k n { = . y k # f32 ( m_atan # f . a k ) = k + k 1 }
}

// SAFETY: the caller has `n` elements at `y` and at `a`.
raw @ v_sqrt * f32 y * f32 a i n → v {
    : ~ i k 0
    ~ < k n { = . y k # f32 ( m_sqrt # f . a k ) = k + k 1 }
}

// SAFETY: the caller has `n` elements at `y` and at `a`.
simd v4 raw @ v_floor * f32 y * f32 a i n → v {
    : ~ i k 0
    ~ < k n { = . y k # f32 ( m_floor # f . a k ) = k + k 1 }
}

// Halves go to the even neighbour, as ONNX has it.
// SAFETY: the caller has `n` elements at `y` and at `a`.
simd v4 raw @ v_round * f32 y * f32 a i n → v {
    : ~ i k 0
    ~ < k n { = . y k # f32 ( m_round # f . a k ) = k + k 1 }
}

// SAFETY: the caller has `n` elements at `y` and at `a`.
simd v4 raw @ v_leaky * f32 y * f32 a f32 slope i n → v {
    : f32 zero 0.0
    : ~ i k 0
    ~ < k n {
        : f32 x . a k
        = . y k ? < x zero * slope x x
        = k + k 1
    }
}

// SAFETY: the caller has `n` elements at `y`.
simd v4 raw @ v_fill * f32 y f32 x i n → v {
    : ~ i k 0
    ~ < k n { = . y k x = k + k 1 }
}

// ── two operands; a step of 0 is one value for the whole run ─────────

// SAFETY: the caller has `n` elements at `y`, and at each input `n` where its
// step is 1 or one where it is 0. No other step comes: plan_bcast makes none.
simd v4 raw @ v_add * f32 y * f32 a i sa * f32 b i sb i n → v {
    : ~ i k 0
    ? == sb 0 {
        : f32 c . b 0
        ~ < k n { = . y k + . a * k sa c = k + k 1 }
    } ? == sa 0 {
        : f32 c . a 0
        ~ < k n { = . y k + c . b k = k + k 1 }
    } {
        ~ < k n { = . y k + . a k . b k = k + k 1 }
    }
}

// SAFETY: as v_add.
simd v4 raw @ v_sub * f32 y * f32 a i sa * f32 b i sb i n → v {
    : ~ i k 0
    ? == sb 0 {
        : f32 c . b 0
        ~ < k n { = . y k - . a * k sa c = k + k 1 }
    } ? == sa 0 {
        : f32 c . a 0
        ~ < k n { = . y k - c . b k = k + k 1 }
    } {
        ~ < k n { = . y k - . a k . b k = k + k 1 }
    }
}

// SAFETY: as v_add.
simd v4 raw @ v_mul * f32 y * f32 a i sa * f32 b i sb i n → v {
    : ~ i k 0
    ? == sb 0 {
        : f32 c . b 0
        ~ < k n { = . y k * . a * k sa c = k + k 1 }
    } ? == sa 0 {
        : f32 c . a 0
        ~ < k n { = . y k * c . b k = k + k 1 }
    } {
        ~ < k n { = . y k * . a k . b k = k + k 1 }
    }
}

// SAFETY: as v_add.
simd v4 raw @ v_div * f32 y * f32 a i sa * f32 b i sb i n → v {
    : ~ i k 0
    ? == sb 0 {
        : f32 c . b 0
        ~ < k n { = . y k / . a * k sa c = k + k 1 }
    } ? == sa 0 {
        : f32 c . a 0
        ~ < k n { = . y k / c . b k = k + k 1 }
    } {
        ~ < k n { = . y k / . a k . b k = k + k 1 }
    }
}

// ── the two loops that convolutions, products and LSTMs are made of ──

// y[k] += w0 x0[at + k] + … + w7 x7[at + k]
// SAFETY: the caller has eight addresses at `x`, each of a row of at least
// at + n elements, eight weights at `w`, and `n` elements at `y`, in no row.
simd v4 raw @ v_axpy8 * f32 y * i x i at * f32 w i n → v {
    : *f32 x0 ( fat # *f32 . x 0 at )
    : *f32 x1 ( fat # *f32 . x 1 at )
    : *f32 x2 ( fat # *f32 . x 2 at )
    : *f32 x3 ( fat # *f32 . x 3 at )
    : *f32 x4 ( fat # *f32 . x 4 at )
    : *f32 x5 ( fat # *f32 . x 5 at )
    : *f32 x6 ( fat # *f32 . x 6 at )
    : *f32 x7 ( fat # *f32 . x 7 at )
    : f32 w0 . w 0
    : f32 w1 . w 1
    : f32 w2 . w 2
    : f32 w3 . w 3
    : f32 w4 . w 4
    : f32 w5 . w 5
    : f32 w6 . w 6
    : f32 w7 . w 7
    : ~ i k 0
    ~ < k n {
        : f32 a + * w0 . x0 k * w1 . x1 k
        : f32 b + * w2 . x2 k * w3 . x3 k
        : f32 c + * w4 . x4 k * w5 . x5 k
        : f32 d + * w6 . x6 k * w7 . x7 k
        = . y k + . y k + + a b + c d
        = k + k 1
    }
}

// SAFETY: the caller has `n` elements at `y` and at `x`.
simd v4 raw @ v_axpy * f32 y * f32 x f32 w i n → v {
    : ~ i k 0
    ~ < k n { = . y k + . y k * w . x k = k + k 1 }
}

// y[0 … n) += sum of w[j] x[j][at … at + n) over the m rows whose addresses
// are in x.
// SAFETY: as v_axpy8, with `m` addresses and `m` weights: `j` stays below `m`.
raw @ v_rows * f32 y * i x i at * f32 w i m i n → v {
    : ~ i j 0
    ~ <= + j 8 m { ( v_axpy8 y ( iat x j ) at ( fat w j ) n ) = j + j 8 }
    ~ < j m { ( v_axpy y ( fat # *f32 . x j at ) . w j n ) = j + j 1 }
}

// Sums are taken in double: a row's thousand terms then lose nothing.
// SAFETY: the caller has `n` elements at `a`.
raw @ v_sum * f32 a i n → f {
    : ~ f s0 0.0
    : ~ f s1 0.0
    : ~ f s2 0.0
    : ~ f s3 0.0
    : ~ i k 0
    ~ <= + k 4 n {
        = s0 + s0 # f . a k
        = s1 + s1 # f . a + k 1
        = s2 + s2 # f . a + k 2
        = s3 + s3 # f . a + k 3
        = k + k 4
    }
    ~ < k n { = s0 + s0 # f . a k = k + k 1 }
    ^ + + s0 s1 + s2 s3
}

// SAFETY: the caller has `n` elements at `a` and at `b`.
raw @ v_dot * f32 a * f32 b i n → f {
    : ~ f s0 0.0
    : ~ f s1 0.0
    : ~ f s2 0.0
    : ~ f s3 0.0
    : ~ i k 0
    ~ <= + k 4 n {
        = s0 + s0 * # f . a k # f . b k
        = s1 + s1 * # f . a + k 1 # f . b + k 1
        = s2 + s2 * # f . a + k 2 # f . b + k 2
        = s3 + s3 * # f . a + k 3 # f . b + k 3
        = k + k 4
    }
    ~ < k n { = s0 + s0 * # f . a k # f . b k = k + k 1 }
    ^ + + s0 s1 + s2 s3
}
