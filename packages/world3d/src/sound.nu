// world3d/sound.nu — the sound of a world, made from a seed as its land is.
//
//   : ~ Mix m ( mix_new 60.0 )
//   ( sound_wind m 1 0.0 60.0 0.5 )            from, to (s), how loud
//   ( sound_stream m 2 10.0 30.0 0.4 )
//   ( sound_bird m 3 12.5 0.3 -0.6 )           when, how loud, where (-1 left … 1 right)
//   ( note_pad m 0.0 8.0 220.0 0.1 0.0 )       from, for (s), Hz, how loud, where
//   ( mix_room m 0.25 2.8 )                     how much of a hall, how long it rings
//   : ( Vec f ) out ( mix_out m )              left, right, left, …, never above 1
//
// 48000 samples a second, two channels.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/float.nu`
$ `deps/vmath/src/vmath.nu`
$ `deps/audio/src/wav.nu`
$ `deps/audio/src/resample.nu`

: i SOUND_RATE 48000

: f __TAU 6.283185307179586

: Mix { ( Vec f ) l ( Vec f ) r }

@ mix_new f seconds → Mix {
    : i n # i ( float_ceil * ( f_clamp seconds 0.0 86400.0 ) # f SOUND_RATE )
    ^ @ Mix { ( vec_zeroed [f] n ) ( vec_zeroed [f] n ) }
}

@ mix_len Mix m → i { ^ ( vec_len [f] . m l ) }

// The samples from `from` to `to` seconds that the mix has.
: _Span { i a i b }

@ __span Mix m f from f to → _Span {
    : i n ( mix_len m )
    : i a # i ( f_clamp * from # f SOUND_RATE 0.0 # f n )
    : i b # i ( f_clamp * to # f SOUND_RATE 0.0 # f n )
    ^ @ _Span { a ? < b a a b }
}

// Slow noise, 0 … 1, `hz` changes a second.
@ __slow i seed f t f hz → f { ^ ( f_clamp + 0.5 * 0.9 ( fbm3 seed ( v3 * t hz 0.37 0.71 ) 3 2.0 0.5 ) 0.0 1.0 ) }

// In and out at the ends of a span, `ramp` seconds each.
@ __fade_at i k _Span s f ramp → f {
    : f e * ramp # f SOUND_RATE
    ^ ? <= e 1.0 1.0 * ( f_smoothstep 0.0 e # f - k . s a ) ( f_smoothstep 0.0 e # f - . s b k )
}

// A band of noise that wanders: a filter of two poles (Chamberlin's), its middle
// told anew every 64 samples.
@ __wander ( Slice f ) out i seed _Span s f lo f hi f sharp f hz f gain f gust f ramp → v {
    : ~ f low 0.0
    : ~ f band 0.0
    : ~ f g 0.0
    : ~ f c 0.1
    : ~ i x + 1 ( hash_mix seed )
    : ~ i k . s a
    ~ < k . s b {
        ? == 0 & - k . s a 63 {
            : f t / # f k # f SOUND_RATE
            : f w ( __slow seed t hz )
            = c * 2.0 ( float_sin / * 3.141592653589793 * lo ( float_pow / hi lo w ) # f SOUND_RATE )
            = g * * gain + - 1.0 gust * * gust 2.2 * w w ( __fade_at k s ramp )
        } {}
        = x ( hash_mix + x 0x1f1f1f1f1f1f1f1b )
        : f n - * 2.0 ( hash_u01 x ) 1.0
        = low + low * c band
        : f high - - n low * sharp band
        = band + band * c high
        ( slice_put [f] out k + ( slice_at [f] out k ) * g band )
        = k + k 1
    }
}

@ sound_wind inout Mix m i seed f from f to f loud → v {
    : _Span s ( __span m from to )
    : ( Slice f ) l ( slice_from_vec [f] . m l )
    : ( Slice f ) r ( slice_from_vec [f] . m r )
    // a deep moan, the rush of the air, and a thin whistle now and then
    ( __wander l + seed 1 s 70.0 190.0 0.9 0.13 * 0.85 loud 0.8 2.0 )
    ( __wander r + seed 2 s 70.0 190.0 0.9 0.13 * 0.85 loud 0.8 2.0 )
    ( __wander l + seed 3 s 260.0 900.0 0.7 0.21 * 0.5 loud 0.95 2.0 )
    ( __wander r + seed 4 s 260.0 900.0 0.7 0.21 * 0.5 loud 0.95 2.0 )
    ( __wander l + seed 5 s 900.0 2400.0 0.35 0.1 * 0.05 loud 1.0 3.0 )
    ( __wander r + seed 5 s 900.0 2400.0 0.35 0.1 * 0.04 loud 1.0 3.0 )
}

// Leaves and needles in the wind.
@ sound_leaves inout Mix m i seed f from f to f loud → v {
    : _Span s ( __span m from to )
    ( __wander ( slice_from_vec [f] . m l ) + seed 11 s 2600.0 5200.0 1.3 0.35 * 0.35 loud 0.95 2.0 )
    ( __wander ( slice_from_vec [f] . m r ) + seed 12 s 2600.0 5200.0 1.3 0.35 * 0.35 loud 0.95 2.0 )
}

// One tone that falls away, its pitch on the move: a drop, a crack, a chirp's part.
@ __blip Mix m f at f seconds f hz0 f hz1 f gain f pan → v {
    : _Span s ( __span m at + at seconds )
    : i n - . s b . s a
    ? < n 8 { ^ } {}
    : ( Slice f ) l ( slice_from_vec [f] . m l )
    : ( Slice f ) r ( slice_from_vec [f] . m r )
    : f gl * gain ( float_sqrt * 0.5 - 1.0 pan )
    : f gr * gain ( float_sqrt * 0.5 + 1.0 pan )
    : ~ f ph 0.0
    : ~ i k 0
    ~ < k n {
        : f x / # f k # f n
        = ph + ph / * __TAU + hz0 * - hz1 hz0 x # f SOUND_RATE
        : f e * ( f_min 1.0 * x 30.0 ) * - 1.0 x ( float_exp * -4.5 x )
        : f v * e ( float_sin ph )
        : i j + . s a k
        ( slice_put [f] l j + ( slice_at [f] l j ) * gl v )
        ( slice_put [f] r j + ( slice_at [f] r j ) * gr v )
        = k + k 1
    }
}

// Running water: a rush, and drops and bubbles in it.
@ sound_stream inout Mix m i seed f from f to f loud → v {
    : _Span s ( __span m from to )
    ( __wander ( slice_from_vec [f] . m l ) + seed 21 s 500.0 1100.0 1.1 0.9 * 0.3 loud 0.35 1.5 )
    ( __wander ( slice_from_vec [f] . m r ) + seed 22 s 500.0 1100.0 1.1 0.9 * 0.3 loud 0.35 1.5 )
    ( __wander ( slice_from_vec [f] . m l ) + seed 23 s 2200.0 4200.0 1.4 1.3 * 0.2 loud 0.4 1.5 )
    ( __wander ( slice_from_vec [f] . m r ) + seed 24 s 2200.0 4200.0 1.4 1.3 * 0.2 loud 0.4 1.5 )
    : ~ f t from
    : ~ i k 0
    ~ & < t to < k 2000000 {
        : f u ( rand_u01 seed * 5 k )
        : f hz ( float_exp ( rand_between seed + 1 * 5 k 5.9 7.9 ) )
        : f fd * ( f_smoothstep from + from 1.5 t ) ( f_smoothstep to - to 1.5 t )
        ( __blip m t ( rand_between seed + 2 * 5 k 0.012 0.07 ) hz * hz ( rand_between seed + 3 * 5 k 1.02 1.35 ) * * * 0.09 loud fd * u u ( rand_between seed + 4 * 5 k -0.8 0.8 ) )
        = t + t * -0.016 ( float_log ( f_max 1.0e-9 ( rand_u01 + seed 7 k ) ) )
        = k + k 1
    }
}

// A fire: a low flutter, and wood that cracks.
@ sound_fire inout Mix m i seed f from f to f loud → v {
    : _Span s ( __span m from to )
    ( __wander ( slice_from_vec [f] . m l ) + seed 31 s 60.0 210.0 0.8 3.1 * 0.6 loud 0.7 1.0 )
    ( __wander ( slice_from_vec [f] . m r ) + seed 32 s 60.0 210.0 0.8 3.1 * 0.6 loud 0.7 1.0 )
    : ~ f t from
    : ~ i k 0
    ~ & < t to < k 2000000 {
        : f u ( rand_u01 seed * 4 k )
        : f hz ( rand_between seed + 1 * 4 k 900.0 5200.0 )
        ( __blip m t ( rand_between seed + 2 * 4 k 0.002 0.012 ) hz * 0.6 hz * * 0.6 loud * u * u u ( rand_between seed + 3 * 4 k -0.5 0.5 ) )
        // cracks come in bursts
        : f busy ( __slow + seed 9 t 0.9 )
        = t + t * / -0.05 + 0.15 * 3.0 * busy busy ( float_log ( f_max 1.0e-9 ( rand_u01 + seed 8 k ) ) )
        = k + k 1
    }
}

// A phrase of a small bird; the seed is the singer.
@ sound_bird inout Mix m i seed f at f loud f pan → v {
    : i notes + 3 # i * 7.0 ( rand_u01 seed 0 )
    : f base ( rand_between seed 1 2300.0 4700.0 )
    : f step ( rand_between seed 2 0.07 0.19 )
    : f bend ( rand_between seed 3 -0.35 0.35 )
    : b trill > ( rand_u01 seed 4 ) 0.55
    : ~ f t at
    : ~ i k 0
    ~ < k notes {
        : f hz * base ( float_pow 2.0 / ( float_floor * 9.0 ( rand_u01 seed + 10 % k ? trill 2 7 ) ) 12.0 )
        : f len * step ( rand_between seed + 30 k 0.55 0.95 )
        ( __blip m t * 1.4 len hz * hz + 1.0 bend * 0.6 loud pan )
        ( __blip m t * 1.2 len * 2.0 hz * * 2.0 hz + 1.0 bend * 0.09 loud pan )
        = t + t step
        = k + k 1
    }
}

// ── music ──

@ __voice Mix m f from f seconds f hz f gain f pan f rise f fall ( @ f f f ) wave → v {
    : _Span s ( __span m from + from seconds )
    : ( Slice f ) l ( slice_from_vec [f] . m l )
    : ( Slice f ) r ( slice_from_vec [f] . m r )
    : f gl * gain ( float_sqrt * 0.5 - 1.0 pan )
    : f gr * gain ( float_sqrt * 0.5 + 1.0 pan )
    : i n - . s b . s a
    : ~ i k 0
    ~ < k n {
        : f t - / # f + . s a k # f SOUND_RATE from
        : f e * ( f_smoothstep 0.0 rise t ) ( f_smoothstep 0.0 fall - seconds t )
        : f v * e ( wave t hz )
        : i j + . s a k
        ( slice_put [f] l j + ( slice_at [f] l j ) * gl v )
        ( slice_put [f] r j + ( slice_at [f] r j ) * gr v )
        = k + k 1
    }
}

// Strings from far away: five voices a little apart, each with a few overtones that
// open slowly.
@ note_pad inout Mix m f from f seconds f hz f loud f pan → v {
    : ~ i v 0
    ~ < v 5 {
        : f d - # f v 2.0
        : f detune ( float_pow 2.0 / * d 0.055 12.0 )
        : f phase * 1.7 # f v
        ( __voice m from seconds * hz detune * 0.2 loud ( f_clamp + pan * 0.35 d -1.0 1.0 ) * 0.4 seconds * 0.45 seconds \ f t f h → f {
            : f a + phase * __TAU * h t
            : f open + 0.35 * 0.3 ( float_sin + phase * 0.6 t )
            ^ + + + ( float_sin a ) * * 0.5 open ( float_sin * 2.0 a ) * * 0.3 * open open ( float_sin + 0.4 * 3.0 a ) * * 0.12 open ( float_sin + 1.1 * 4.0 a )
        } )
        = v + v 1
    }
}

// A soft piano-like tone: a struck string's overtones, the high ones gone first.
@ note_key inout Mix m f from f seconds f hz f loud f pan → v {
    ( __voice m from seconds hz * 0.55 loud pan 0.004 0.25 \ f t f h → f {
        : f a * __TAU * h t
        : f slow / 220.0 h
        : f d ( float_exp / * -1.1 t ( float_sqrt slow ) )
        : f d2 * d d
        ^ + + + * d ( float_sin a ) * * 0.42 d2 ( float_sin * 2.001 a ) * * 0.2 * d2 d ( float_sin * 3.004 a ) * * 0.09 * d2 d2 ( float_sin * 4.01 a )
    } )
}

// A recording from `from` seconds on, at its own rate and with its own channels; more
// than two count as the first two.
@ mix_wav inout Mix m Wav w f from f loud → v {
    : i ch . w channels
    ? | < ch 1 <= . w rate 0 { ^ } {}
    : ~ i side 0
    ~ < side 2 {
        // (no more of it than the mix has room for)
        : f room - / # f ( mix_len m ) # f SOUND_RATE from
        : i has / ( vec_len [f] . w samples ) ch
        : f fits * ( f_max 0.0 + room 1.0 ) # f . w rate
        : i n ? < fits # f has # i fits has
        : ( Vec f ) one ( vec_with_cap [f] n )
        : ~ i k 0
        ~ < k n {
            // (a sample that is no number is silence, and spoils none beside it)
            : f v ( vec_at [f] . w samples + * k ch ? < side ch side 0 )
            ( vec_push [f] one ? == 0.0 * 0.0 v v 0.0 )
            = k + k 1
        }
        : ( Vec f ) x ? == . w rate SOUND_RATE one ( resample one . w rate SOUND_RATE )
        : ( Vec f ) to ? == side 0 . m l . m r
        : i a # i ( float_round * from # f SOUND_RATE )
        = k 0
        ~ < k ( vec_len [f] x ) {
            : i q + a k
            ? & >= q 0 < q ( vec_len [f] to ) { ( vec_put [f] to q + ( vec_at [f] to q ) * loud ( vec_at [f] x k ) ) } {}
            = k + k 1
        }
        = side + side 1
    }
}

// ── the room and the end ──

// A hall: eight loops of echo that feed each other (Jot's network), `wet` of the sound
// through it, `ring` seconds until it is silent.
@ mix_room inout Mix m f wet f ring → v {
    : [i lens [i | 1423 1637 1811 2053 2269 2473 2713 2971]
    : ( Vec ( Vec f ) ) lines ( vec_new [( Vec f )] )
    : ( Vec f ) keep ( vec_new [f] )
    ~ n lens {
        ( vec_push [( Vec f )] lines ( vec_zeroed [f] n ) )
        ( vec_push [f] keep ( float_pow 10.0 / * -3.0 # f n * # f SOUND_RATE ( f_max 0.1 ring ) ) )
    }
    : ( Vec i ) at ( vec_zeroed [i] 8 )
    : ( Vec f ) low ( vec_zeroed [f] 8 )
    : ( Vec f ) x ( vec_zeroed [f] 8 )
    : ( Slice f ) l ( slice_from_vec [f] . m l )
    : ( Slice f ) r ( slice_from_vec [f] . m r )
    : i n ( slice_len [f] l )
    : ~ i k 0
    ~ < k n {
        : f il ( slice_at [f] l k )
        : f ir ( slice_at [f] r k )
        : ~ f sum 0.0
        : ~ i j 0
        ~ < j 8 {
            : f v ( vec_at [f] ( vec_at [( Vec f )] lines j ) ( vec_at [i] at j ) )
            // (walls take the high tones first)
            : f q + ( vec_at [f] low j ) * 0.42 - v ( vec_at [f] low j )
            ( vec_put [f] low j q )
            ( vec_put [f] x j * q ( vec_at [f] keep j ) )
            = sum + sum ( vec_at [f] x j )
            = j + j 1
        }
        = sum * 0.25 sum
        : ~ f ol 0.0
        : ~ f or 0.0
        = j 0
        ~ < j 8 {
            : f xj ( vec_at [f] x j )
            : b left == 0 & j 1
            ( vec_put [f] ( vec_at [( Vec f )] lines j ) ( vec_at [i] at j ) + - xj sum ? left il ir )
            : i a + 1 ( vec_at [i] at j )
            ( vec_put [i] at j ? >= a . lens j 0 a )
            : f sg ? < j 4 1.0 -1.0
            ? left { = ol + ol * sg xj } { = or + or * sg xj }
            = j + j 1
        }
        ( slice_put [f] l k + il * * 0.5 wet ol )
        ( slice_put [f] r k + ir * * 0.5 wet or )
        = k + k 1
    }
}

@ __soft f x → f { : f a ( float_abs x ) ? <= a 0.7 { ^ x } {} : f y + 0.7 * 0.3 - 1.0 ( float_exp / - 0.7 a 0.3 ) ^ ? < x 0.0 - 0.0 y y }

// The first `fade_in` and the last `fade_out` seconds come and go.
@ mix_ends inout Mix m f fade_in f fade_out → v {
    : i n ( mix_len m )
    : f all / # f n # f SOUND_RATE
    : ~ i k 0
    ~ < k n {
        : f t / # f k # f SOUND_RATE
        : f g * ( f_smoothstep 0.0 fade_in t ) ( f_smoothstep 0.0 fade_out - all t )
        ( vec_put [f] . m l k * g ( vec_at [f] . m l k ) )
        ( vec_put [f] . m r k * g ( vec_at [f] . m r k ) )
        = k + k 1
    }
}

// Left, right, left, …; what would be above 1 is bent back under it.
@ mix_out Mix m → ( Vec f ) {
    : i n ( mix_len m )
    : ( Vec f ) out ( vec_with_cap [f] * 2 n )
    : ~ i k 0
    ~ < k n { ( vec_push [f] out ( __soft ( vec_at [f] . m l k ) ) ) ( vec_push [f] out ( __soft ( vec_at [f] . m r k ) ) ) = k + k 1 }
    ^ out
}
