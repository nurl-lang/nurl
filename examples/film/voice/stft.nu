// stft.nu: the short-time Fourier transform, digit for digit as onnxruntime
// computes it.
//
// Why digit for digit: the model takes the PHASE of every bin, and where a bin
// holds nothing (the silent ones, and the imaginary part of the first and the
// last always) its phase is the phase of the rounding noise. Two correct
// transforms that round differently give the model different noise. So this is
// Bluestein's algorithm in f32 over a radix-2 transform, with the operations
// in the order onnxruntime has them.

$ `tensor.nu`
$ `math.nu`

// Complex tables: real parts, then imaginary parts. `m` is a power of 2, 2 to
// the `bits`, and each table has `m` elements; `rev` holds numbers below `m`.
raw : Fft { i m i bits * f32 vr * f32 vi * i rev }

@ __bitrev i x i bits → i {
    : ~ i r 0
    : ~ i v x
    : ~ i k 0
    ~ < k bits { = r | << r 1 & v 1 = v >> v 1 = k + k 1 }
    ^ r
}

// SAFETY: `m` is a power of 2, so reversing `bits` bits of a number below it
// gives another below it. The caller lets the tables go with __fft_free.
raw @ __fft_new i m → *Fft {
    : *Fft t # *Fft ( nurl_zalloc Z Fft )
    : ~ i bits 0
    ~ < << 1 bits m { = bits + bits 1 }
    = . t m m
    = . t bits bits
    = . t vr ( floats m )
    = . t vi ( floats m )
    = . t rev ( words m )
    : *f32 vr . t vr
    : *f32 vi . t vi
    : *i rev . t rev
    : f32 tau # f32 * 2.0 # f # f32 PI
    : f32 unit # f32 / # f32 - 0.0 # f tau # f32 m
    : ~ i k 0
    ~ < k m {
        : i r ( __bitrev k bits )
        : f32 angle * # f32 k unit
        = . rev k r
        = . vr r # f32 ( m_cos # f angle )
        = . vi r # f32 ( m_sin # f angle )
        = k + k 1
    }
    // The sine onnxruntime gets for the third of 64 angles is one unit lower
    // in its last place than the true one rounded.
    ? == m 64 { = . vi 48 ( bits_to_f32 + ( f32_to_bits . vi 48 ) 1 ) } {}
    ^ t
}

// SAFETY: `t` came from __fft_new and is not used again.
raw @ __fft_free * Fft t → v {
    ( drop_floats . t vr )
    ( drop_floats . t vi )
    ( drop_words . t rev )
    ( nurl_free # s t )
}

// SAFETY: the caller has `m` elements at each of the four, the outputs apart
// from the inputs. `e` and `o` are below `m`, and `a` and `b` are `bits` bits
// long with 2 to the `bits` at most `m`.
raw @ __fft_run * Fft t * f32 ar * f32 ai * f32 yr * f32 yi → v {
    : i m . t m
    : *i rev . t rev
    : *f32 vr . t vr
    : *f32 vi . t vi
    : ~ i k 0
    ~ < k m { = . yr k . ar . rev k = . yi k . ai . rev k = k + k 1 }
    : ~ i size 2
    : ~ i bits 1
    ~ <= size m {
        : i mid / size 2
        = k 0
        ~ < k mid {
            : i a ( __bitrev k bits )
            : i b ( __bitrev + mid k bits )
            : f32 ar1 . vr a
            : f32 ai1 . vi a
            : f32 br1 . vr b
            : f32 bi1 . vi b
            : ~ i e k
            ~ < e m {
                : i o + e mid
                : f32 er . yr e
                : f32 ei . yi e
                : f32 or . yr o
                : f32 oi . yi o
                = . yr e + er - * ar1 or * ai1 oi
                = . yi e + ei + * ar1 oi * ai1 or
                = . yr o + er - * br1 or * bi1 oi
                = . yi o + ei + * br1 oi * bi1 or
                = e + e size
            }
            = k + k 1
        }
        = size * size 2
        = bits + bits 1
    }
}

// 1: the first and the last bin have the phase PyTorch gives them, pi where
// their value is negative, in place of the sign of the rounding noise.
: ~ i g_clean_phase 0

// SAFETY: as ops.nu's op_ functions. There are as many frames of `n` as fit in
// `x`; `m` is at least 2 n - 1, no less than n or than the bins. Each piece has
// its own four buffers.
raw @ op_stft * Ten x * Ten hop * Ten window → *Ten {
    : i n . window n
    ( need & & & == . hop n 1 >= n 1 == ( dim x 0 ) 1 >= . x n n `a signal the transform does not know` )
    : i step . ( ti hop ) 0
    ( need > step 0 `a transform that does not move on` )
    : i frames + / - . x n n step 1
    : i bins + / n 2 1
    : *Ten t ( ten_head F32 4 )
    : *i d . t d
    = . d 0 1
    = . d 1 frames
    = . d 2 bins
    = . d 3 2
    ( ten_room t )
    : ~ i m 1
    ~ < m - * 2 n 1 { = m * m 2 }
    : *Fft fft ( __fft_new m )
    // The chirp, and the transform of its conjugate.
    : *f32 cr ( floats m )
    : *f32 ci ( floats m )
    : *f32 br ( floats m )
    : *f32 bi ( floats m )
    : f32 minus_pi # f32 - 0.0 PI
    : ~ i k 0
    ~ < k n {
        : f32 q # f32 k
        : f32 e / * * minus_pi q q # f32 n
        = . cr k # f32 ( m_cos # f e )
        = . ci k # f32 ( m_sin # f e )
        = . br k . cr k
        = . bi k # f32 - 0.0 # f . ci k
        = k + k 1
    }
    = k + - m n 1
    ~ < k m { = . br k . br - m k = . bi k . bi - m k = k + k 1 }
    : *f32 fr ( floats m )
    : *f32 fi ( floats m )
    ( __fft_run fft br bi fr fi )
    : *f32 sig ( tf x )
    : *f32 win ( tf window )
    : *f32 out ( tf t )
    : f32 scale # f32 / 1.0 # f m
    ( par frames 256 \ i lo i hi → v {
        : *f32 ar ( floats m )
        : *f32 ai ( floats m )
        : *f32 pr ( floats m )
        : *f32 pi ( floats m )
        : ~ i g lo
        ~ < g hi {
            : *f32 from ( fat sig * g step )
            : ~ i j 0
            ~ < j n {
                : f32 v * . from j . win j
                = . ar j * v . cr j
                = . ai j * v . ci j
                = j + j 1
            }
            ~ < j m { = . ar j # f32 0.0 = . ai j # f32 0.0 = j + j 1 }
            ( __fft_run fft ar ai pr pi )
            = j 0
            ~ < j m {
                : f32 u . pr j
                : f32 w . pi j
                = . pr j - * u . fr j * w . fi j
                = . pi j + * u . fi j * w . fr j
                = j + j 1
            }
            // The same forward transform again: the inverse, back to front.
            ( __fft_run fft pr pi ar ai )
            : *f32 y ( fat out * * g bins 2 )
            = j 0
            ~ < j bins {
                : i r % - m j m
                : f32 u * . ar r scale
                : f32 w * . ai r scale
                = . y * 2 j - * u . cr j * w . ci j
                = . y + * 2 j 1 + * u . ci j * w . cr j
                = j + j 1
            }
            ? == g_clean_phase 1 {
                = . y 1 # f32 0.000000000000000000000000000001
                = . y - * 2 bins 1 . y 1
            } {}
            = g + g 1
        }
        ( drop_floats ar )
        ( drop_floats ai )
        ( drop_floats pr )
        ( drop_floats pi )
    } )
    ( __fft_free fft )
    ( drop_floats cr )
    ( drop_floats ci )
    ( drop_floats br )
    ( drop_floats bi )
    ( drop_floats fr )
    ( drop_floats fi )
    ^ t
}
