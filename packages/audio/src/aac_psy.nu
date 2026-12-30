// packages/audio/src/aac_psy.nu — what the ear does not hear: how much noise
// each band of a spectrum hides, and where a sound begins so suddenly that a
// long block would smear noise out ahead of it.
//
// A band hides noise 29 dB below itself, and some in the bands beside it, less
// the further away they are: 15 dB a bark upwards, 30 downwards. Nothing below
// the threshold in quiet is heard at all, where the loudest sine there is
// stands for 96 dB. Samples are in units of 16 bits, so a full one is 32768.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/float.nu`

// For the bands of one length of block.
: AacEar {
    i m  // lines in a block
    ( Vec i ) at  // where each band begins, and the end of the last
    ( Vec f ) up  // what is left of a band's masking in the next one
    ( Vec f ) down  // …and in the one before
    ( Vec f ) quiet  // the threshold in quiet
}

@ __ap_bark f hz → f {
    ^ + * 13.0 ( atan2 * 0.00076 hz 1.0 ) * 3.5 ( atan2 * / hz 7500.0 / hz 7500.0 1.0 )
}

@ __ap_power f db → f { ^ ( pow 10.0 / db 10.0 ) }

// The threshold in quiet at a frequency, in dB (Terhardt's formula).
@ __ap_quiet f hz → f {
    : f k / ? < hz 20.0 20.0 hz 1000.0
    ^ + - * 3.64 ( pow k -0.8 ) * 6.5 ( float_exp * -0.6 * - k 3.3 - k 3.3 ) * 0.001 * * k k * k k
}

@ _aac_ear i rate i m ( Vec i ) at → AacEar {
    : i n - ( vec_len [i] at ) 1
    : f line / # f rate # f * 2 m
    // the energy of the loudest sine in a block's lines
    : f full * * 32768.0 32768.0 * # f m # f m
    : ( Vec f ) up ( vec_new [f] )
    : ( Vec f ) down ( vec_new [f] )
    : ( Vec f ) quiet ( vec_new [f] )
    : ~ f before 0.0
    : ~ i b 0
    ~ < b n {
        : f from * line # f ( vec_at [i] at b )
        : f to * line # f ( vec_at [i] at + b 1 )
        : f middle ( __ap_bark / + from to 2.0 )
        : f apart - middle before
        ( vec_push [f] up ( __ap_power * -15.0 apart ) )
        ( vec_push [f] down ( __ap_power * ? == m 1024 -30.0 -20.0 apart ) )
        = before middle
        : f a ( __ap_quiet from )
        : f z ( __ap_quiet to )
        : f c ( __ap_quiet / + from to 2.0 )
        : f least ? < a z ? < a c a c ? < z c z c
        ( vec_push [f] quiet * full ( __ap_power - least 96.0 ) )
        = b + b 1
    }
    ^ @ AacEar { m at up down quiet }
}

// The energies of the first `n` bands of `x`, and the noise each may have.
@ _aac_masks AacEar ear ( Slice f ) x i n ( Slice f ) energy ( Slice f ) mask → v {
    : ( Slice i ) at ( slice_from_vec [i] . ear at )
    : ~ i b 0
    ~ < b n {
        : ( Slice f ) o ( slice_window [f] x ( slice_at [i] at b ) - ( slice_at [i] at + b 1 ) ( slice_at [i] at b ) )
        : ~ f sum 0.0
        : ~ i k 0
        ~ < k ( slice_len [f] o ) { = sum + sum * ( slice_at [f] o k ) ( slice_at [f] o k ) = k + k 1 }
        ( slice_put [f] energy b sum )
        ( slice_put [f] mask b * sum 0.001258925 )
        = b + b 1
    }
    = b 1
    ~ < b n {
        : f more * ( slice_at [f] mask - b 1 ) ( vec_at [f] . ear up b )
        ? > more ( slice_at [f] mask b ) { ( slice_put [f] mask b more ) } {}
        = b + b 1
    }
    = b - n 2
    ~ >= b 0 {
        : f more * ( slice_at [f] mask + b 1 ) ( vec_at [f] . ear down + b 1 )
        ? > more ( slice_at [f] mask b ) { ( slice_put [f] mask b more ) } {}
        = b - b 1
    }
    = b 0
    ~ < b n {
        ? < ( slice_at [f] mask b ) ( vec_at [f] . ear quiet b ) { ( slice_put [f] mask b ( vec_at [f] . ear quiet b ) ) } {}
        = b + b 1
    }
}

// ── Sudden sounds ───────────────────────────────────────────────────

// How loud a channel was lately, above the bass.
: AacWatch {
    f x  // the last sample, before and after the filter
    f y
    f lately  // energy of 128 samples, a running mean
    f last  // of the 128 before
}

@ _aac_watch → AacWatch { ^ @ AacWatch { 0.0 0.0 0.0 0.0 } }

// Which of the eight parts of 1024 samples a sound begins in: bit k is set
// where part k has ten times the energy of what went before.
@ _aac_sudden inout AacWatch w ( Slice f ) x → i {
    : ~ i out 0
    : ~ f px . w x
    : ~ f py . w y
    : ~ i k 0
    ~ < k 8 {
        : ( Slice f ) o ( slice_window [f] x * 128 k 128 )
        : ~ f sum 0.0
        : ~ i j 0
        ~ < j 128 {
            : f now ( slice_at [f] o j )
            = py + * 0.7548 - now px * 0.5095 py
            = px now
            = sum + sum * py py
            = j + j 1
        }
        = . w lately + * 0.7 . w lately * 0.3 . w last
        ? & > sum * 10.0 . w lately > sum 300000.0 { = out | out << 1 k } {}
        = . w last sum
        = k + k 1
    }
    = . w x px
    // (so that silence does not end in numbers too small to be fast)
    = . w y ? & < py 0.0001 > py -0.0001 0.0 py
    ^ out
}
