// packages/audio/src/aac_mdct.nu — from samples to a spectrum: the modified
// discrete cosine transform of AAC, in one block of 1024 lines or in eight of
// 128.
//
//   X[k] = 2 · Σ x[n] · w[n] · cos( 2π/N · (n + 1/2 + N/4) · (k + 1/2) )
//
// A block covers N = 2048 samples and moves on by half of that; the windows
// of neighbours fit together so that what each one folds over cancels out in
// the decoder. The folded block goes through a complex transform of a
// quarter of the length.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/float.nu`
$ `stdlib/std/fft.nu`

// What a block is, numbered as in the stream: long ones, eight short ones, and
// the long ones that lead into and out of those.
: i AAC_LONG 0
: i AAC_START 1
: i AAC_SHORT 2
: i AAC_STOP 3

// One length: `m` lines from 2 · m samples.
: AacTurn {
    i m
    FftPlan plan
    ( Vec f ) rise  // the first half of the window; the second is its mirror
    ( Vec f ) cos1  // the turn before and after the transform
    ( Vec f ) sin1
    ( Vec f ) fold
    ( Vec f ) re
    ( Vec f ) im
}

: AacMdct { AacTurn long AacTurn short ( Vec f ) wound }

@ __am_turn i m → AacTurn {
    : ( Vec f ) rise ( vec_with_cap [f] m )
    : ( Vec f ) c ( vec_with_cap [f] / m 2 )
    : ( Vec f ) s ( vec_with_cap [f] / m 2 )
    : ~ i k 0
    ~ < k m { ( vec_push [f] rise ( sin / * FFT_PI + # f k 0.5 # f * 2 m ) ) = k + k 1 }
    = k 0
    ~ < k / m 2 {
        : f a / * FFT_PI # f + * 8 k 1 # f * 8 m
        ( vec_push [f] c ( cos a ) )
        ( vec_push [f] s ( sin a ) )
        = k + k 1
    }
    ^ @ AacTurn { m ( fft_plan / m 2 ) rise c s ( vec_zeroed [f] m ) ( vec_zeroed [f] / m 2 ) ( vec_zeroed [f] / m 2 ) }
}

@ _aac_mdct → AacMdct { ^ @ AacMdct { ( __am_turn 1024 ) ( __am_turn 128 ) ( vec_zeroed [f] 2048 ) } }

// The lines of the 2 · m windowed samples `z`.
@ __am_lines AacTurn t ( Slice f ) z ( Slice f ) out → v {
    : i m . t m
    : i half / m 2
    : ( Slice f ) u ( slice_from_vec [f] . t fold )
    : ( Slice f ) re ( slice_from_vec [f] . t re )
    : ( Slice f ) im ( slice_from_vec [f] . t im )
    : ( Slice f ) c ( slice_from_vec [f] . t cos1 )
    : ( Slice f ) s ( slice_from_vec [f] . t sin1 )
    : i mid + m half
    : ~ i n 0
    ~ < n half {
        ( slice_put [f] u n - - 0.0 ( slice_at [f] z - - mid 1 n ) ( slice_at [f] z + mid n ) )
        ( slice_put [f] u + half n - ( slice_at [f] z n ) ( slice_at [f] z - - m 1 n ) )
        = n + n 1
    }
    = n 0
    ~ < n half {
        : f a * 2.0 ( slice_at [f] u * 2 n )
        : f b * 2.0 ( slice_at [f] u - - m 1 * 2 n )
        : f co ( slice_at [f] c n )
        : f si ( slice_at [f] s n )
        ( slice_put [f] re n + * a co * b si )
        ( slice_put [f] im n - * b co * a si )
        = n + n 1
    }
    ( fft_exec . t plan . t re . t im )
    = n 0
    ~ < n half {
        : f a ( slice_at [f] re n )
        : f b ( slice_at [f] im n )
        : f co ( slice_at [f] c n )
        : f si ( slice_at [f] s n )
        ( slice_put [f] out * 2 n + * a co * b si )
        ( slice_put [f] out - - m 1 * 2 n - * a si * b co )
        = n + n 1
    }
}

// One slope between two halves of 1024 samples: long, or a short one in the
// middle. `up` from 0 to 1.
@ __am_slope ( Slice f ) x ( Slice f ) z i at b up b steep AacMdct m → v {
    : ( Slice f ) long ( slice_from_vec [f] . . m long rise )
    : ( Slice f ) short ( slice_from_vec [f] . . m short rise )
    : ~ i n 0
    ~ < n 1024 {
        : i k ? up n - 1023 n
        : f w ? steep ? < k 448 0.0 ? < k 576 ( slice_at [f] short - k 448 ) 1.0 ( slice_at [f] long k )
        ( slice_put [f] z + at n * w ( slice_at [f] x + at n ) )
        = n + n 1
    }
}

// The 1024 lines of the 2048 samples `x`. Eight short blocks lie one after
// another, 128 lines each.
@ _aac_spectrum AacMdct m ( Slice f ) x i kind ( Slice f ) out → v {
    : ( Slice f ) z ( slice_from_vec [f] . m wound )
    ? != kind AAC_SHORT {
        ( __am_slope x z 0 T == kind AAC_STOP m )
        ( __am_slope x z 1024 F == kind AAC_START m )
        ( __am_lines . m long z out )
        ^
    } {}
    : ( Slice f ) rise ( slice_from_vec [f] . . m short rise )
    : ~ i w 0
    ~ < w 8 {
        : i from + 448 * 128 w
        : ~ i n 0
        ~ < n 128 {
            ( slice_put [f] z n * ( slice_at [f] rise n ) ( slice_at [f] x + from n ) )
            ( slice_put [f] z + 128 n * ( slice_at [f] rise - 127 n ) ( slice_at [f] x + + from 128 n ) )
            = n + n 1
        }
        ( __am_lines . m short ( slice_window [f] z 0 256 ) ( slice_window [f] out * 128 w 128 ) )
        = w + w 1
    }
}
