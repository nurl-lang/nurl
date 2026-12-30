// sound.nu — the film's sound: every note, drum, impact and whoosh is worked
// out here sample by sample, the narrator is laid over it, and the whole is
// mixed and limited.
//
//   sound <voice folder> <out.f32>     48 kHz stereo, 32-bit float
//
// It reads the same timeline.txt as film.nu, and leaves the notes it played
// (cache/notes.f32), the voice and the mix behind for the film to draw.

$ `gfx.nu`
$ `font.nu`
$ `kit.nu`
$ `gb.nu`

: f SR 48000.0
: i LEN 3696000  // 77 s

// The buses: two channels each. dry, to the hall, to the echo, effects.
: ~ s b_dry 0
: ~ s b_rev 0
: ~ s b_dly 0
: ~ s b_fx 0
: ~ s b_log 0
: ~ i g_log 0

// SAFETY: main has made the bus.
raw @ bus s b → *f32 { ^ # *f32 b }

// SAFETY: b is a bus, two times LEN long; `at` is compared with both ends.
inline raw @ put * f32 b i at f l f r → v {
    ? & >= at 0 < at LEN { : i o << at 1 = . b o + . b o # f32 l = . b + o 1 + . b + o 1 # f32 r } {}
}

@ hz f m → f { ^ * 440.0 ( float_pow 2.0 / - m 69.0 12.0 ) }

// SAFETY: main has made the log; what does not fit is left out.
raw @ note_log f t f d f m i kind → v {
    ? >= g_log 10000 { ^ } {}
    : *f32 a # *f32 b_log : i o * 4 g_log
    = . a o # f32 t = . a + o 1 # f32 d = . a + o 2 # f32 m = . a + o 3 # f32 # f kind
    = g_log + g_log 1
}
// A sawtooth without the harsh edge a naive one has.
inline @ saw f p f dt → f {
    : f v - * 2.0 p 1.0
    ^ ? < p dt { : f q / p dt ^ - v - - + q q * q q 1.0 } ? > p - 1.0 dt { : f q / - p 1.0 dt ^ - v + + * q q + q q 1.0 } v
}

@ fc_g f fc → f { ^ ( float_tan * 3.141592653589793 / ( clamp fc 20.0 20000.0 ) SR ) }

// ── instruments ─────────────────────────────────────────────────
// Two saws through a filter that closes: strings plucked.
// SAFETY: main has made the buses; put leaves out what is off their ends.
raw @ pluck f t f m f vel f bright f dec f pan f send → v {
    ( note_log t dec m 0 )
    : *f32 d ( bus b_dry ) : *f32 rv ( bus b_rev ) : *f32 dl ( bus b_dly )
    : i s0 # i * t SR : i n # i * * 3.2 dec SR
    : f d1 / * ( hz m ) 1.0028 SR : f d2 / * ( hz m ) 0.9972 SR
    : ~ f p1 0.13 : ~ f p2 0.61 : ~ f z1 0.0 : ~ f z2 0.0 : ~ f g 0.0 : ~ f a1 0.0 : ~ f a2 0.0 : ~ f a3 0.0
    : f gl ( float_sqrt - 1.0 pan ) : f gr ( float_sqrt pan )
    : ~ i k 0
    ~ < k n {
        : f x / # f k SR
        ? == & k 15 0 {
            = g ( fc_g + * bright ( float_exp / * -1.0 x * 0.45 dec ) + 180.0 * 1.2 ( hz m ) )
            = a1 / 1.0 + 1.0 * g + g 0.75 = a2 * g a1 = a3 * g a2
        } {}
        : f v + ( saw p1 d1 ) * 0.8 ( saw p2 d2 )
        : f v3 - v z2 : f v1 + * a1 z1 * a2 v3 : f v2 + + z2 * a2 z1 * a3 v3
        = z1 - * 2.0 v1 z1 = z2 - * 2.0 v2 z2
        : f e * * vel ( sat * x 400.0 ) ( float_exp / * -1.0 x dec )
        : f o * * v2 e 0.5
        ( put d + s0 k * o gl * o gr )
        ( put rv + s0 k * * o gl send * * o gr send ) ( put dl + s0 k * * o gr * 0.7 send * * o gl * 0.7 send )
        = p1 + p1 d1 ? >= p1 1.0 { = p1 - p1 1.0 } {}
        = p2 + p2 d2 ? >= p2 1.0 { = p2 - p2 1.0 } {}
        = k + k 1
    }
}
// Seven saws spread across the room, slow to arrive.
// SAFETY: main has made the buses; put leaves out what is off their ends, and
// ph and dt hold seven.
raw @ pad f t f len f m f vel f bright f att → v {
    ( note_log t len m 1 )
    : *f32 d ( bus b_dry ) : *f32 rv ( bus b_rev )
    : f rel 0.6
    : i s0 # i * t SR : i n # i * + len rel SR
    : *f ph # *f ( nurl_alloc 56 ) : *f dt # *f ( nurl_alloc 56 )
    : ~ i j 0
    ~ < j 7 { = . ph j ( rnd + j # i * m 13.0 ) = . dt j / * ( hz m ) + 1.0 * 0.0034 - # f j 3.0 SR = j + j 1 }
    : ~ f l1 0.0 : ~ f l2 0.0 : ~ f r1 0.0 : ~ f r2 0.0 : ~ f g 0.0 : ~ f a1 0.0 : ~ f a2 0.0 : ~ f a3 0.0
    : ~ i k 0
    ~ < k n {
        : f x / # f k SR
        ? == & k 31 0 { = g ( fc_g * bright + 0.55 + * 0.45 ( sat / x + att 0.01 ) * 0.12 ( float_sin * x 1.9 ) ) = a1 / 1.0 + 1.0 * g + g 1.2 = a2 * g a1 = a3 * g a2 } {}
        : ~ f vl 0.0 : ~ f vr 0.0
        = j 0
        ~ < j 7 {
            : f w ( saw . ph j . dt j )
            : f pn / # f j 6.0
            = vl + vl * w - 1.0 pn = vr + vr * w pn
            = . ph j + . ph j . dt j ? >= . ph j 1.0 { = . ph j - . ph j 1.0 } {}
            = j + j 1
        }
        : f q3 - vl l2 : f q1 + * a1 l1 * a2 q3 : f q2 + + l2 * a2 l1 * a3 q3 = l1 - * 2.0 q1 l1 = l2 - * 2.0 q2 l2
        : f w3 - vr r2 : f w1 + * a1 r1 * a2 w3 : f w2 + + r2 * a2 r1 * a3 w3 = r1 - * 2.0 w1 r1 = r2 - * 2.0 w2 r2
        : f e * * * vel 0.16 ( sat / x ( fmax att 0.003 ) ) ( sat / - + len rel x rel )
        ( put d + s0 k * q2 e * w2 e ) ( put rv + s0 k * * 0.45 q2 e * * 0.45 w2 e )
        = k + k 1
    }
    ( nurl_free # s ph ) ( nurl_free # s dt )
}

// SAFETY: main has made the buses; put leaves out what is off their ends.
raw @ bass f t f len f m f vel f bright → v {
    ( note_log t len m 2 )
    : *f32 d ( bus b_dry )
    : i s0 # i * t SR : i n # i * + len 0.05 SR
    : f dt / ( hz m ) SR
    : ~ f p 0.0 : ~ f z1 0.0 : ~ f z2 0.0 : ~ f g 0.0 : ~ f a1 0.0 : ~ f a2 0.0 : ~ f a3 0.0
    : ~ i k 0
    ~ < k n {
        : f x / # f k SR
        ? == & k 15 0 { = g ( fc_g + 90.0 * bright ( float_exp * x -9.0 ) ) = a1 / 1.0 + 1.0 * g + g 0.8 = a2 * g a1 = a3 * g a2 } {}
        : f v ( saw p dt )
        : f v3 - v z2 : f v1 + * a1 z1 * a2 v3 : f v2 + + z2 * a2 z1 * a3 v3 = z1 - * 2.0 v1 z1 = z2 - * 2.0 v2 z2
        : f e * * vel ( sat * x 300.0 ) ( sat / - + len 0.05 x 0.05 )
        : f o * e + * 0.55 v2 * 0.5 ( float_sin * TAU p )
        ( put d + s0 k o o )
        = p + p dt ? >= p 1.0 { = p - p 1.0 } {}
        = k + k 1
    }
}
// A struck bell: one sine bending another.
// SAFETY: main has made the buses; put leaves out what is off their ends.
raw @ bell f t f m f vel f dec f send → v {
    ( note_log t * 0.4 dec m 3 )
    : *f32 d ( bus b_dry ) : *f32 rv ( bus b_rev ) : *f32 dl ( bus b_dly )
    : i s0 # i * t SR : i n # i * * 5.0 dec SR
    : f w / * TAU ( hz m ) SR
    : ~ i k 0
    ~ < k n {
        : f x / # f k SR
        : f e * * 0.62 vel ( float_exp / * -1.0 x dec )
        : f md * * 2.2 ( float_exp / * -3.0 x dec ) ( float_sin * * w 3.5 # f k )
        : f o * * e ( sat * x 900.0 ) + * 0.8 ( float_sin + * w # f k md ) * 0.2 ( float_sin * * w 2.0 # f k )
        : f o2 * * e ( sat * x 900.0 ) + * 0.8 ( float_sin + * * w 1.0015 # f k md ) * 0.2 ( float_sin * * w 2.0 # f k )
        ( put d + s0 k * 0.7 o * 0.7 o2 ) ( put rv + s0 k * o send * o2 send ) ( put dl + s0 k * * 0.4 o send * * 0.4 o2 send )
        = k + k 1
    }
}

: ~ s b_kick 0

// SAFETY: main has made the buses; q is compared with both ends of b_kick.
raw @ kick f t f vel → v {
    : *f32 d ( bus b_fx ) : *f32 kk # *f32 b_kick
    : i s0 # i * t SR : i n # i * 0.42 SR
    : ~ f p 0.0
    : ~ i k 0
    ~ < k n {
        : f x / # f k SR
        = p + p / + 43.0 * 150.0 ( float_exp * x -34.0 ) SR
        : f o * vel + * * 0.95 ( float_sin * TAU p ) ( float_exp * x -9.0 ) * * 0.25 - ( rnd + k 5 ) 0.5 ( float_exp * x -300.0 )
        ( put d + s0 k o o )
        : i q + s0 k ? & >= q 0 < q LEN { = . kk q # f32 ( fmax # f . kk q * vel ( float_exp * x -7.5 ) ) } {}
        = k + k 1
    }
}
// Noise through a band that may move: hats, claps, wind.
// SAFETY: main has made the buses; put leaves out what is off their ends.
raw @ hiss f t f len f vel f f0 f f1 f reso i shape f pan0 f pan1 f send i seed → v {
    : *f32 d ( bus b_fx ) : *f32 rv ( bus b_rev )
    : i s0 # i * t SR : i n # i * len SR
    : ~ f z1 0.0 : ~ f z2 0.0 : ~ f g 0.0 : ~ f a1 0.0 : ~ f a2 0.0 : ~ f a3 0.0
    : ~ i k 0
    ~ < k n {
        : f u / # f k # f n
        ? == & k 15 0 { = g ( fc_g * f0 ( float_pow / f1 f0 u ) ) = a1 / 1.0 + 1.0 * g + g reso = a2 * g a1 = a3 * g a2 } {}
        : f v - * 2.0 ( rnd + k * seed 7919 ) 1.0
        : f v3 - v z2 : f v1 + * a1 z1 * a2 v3 : f v2 + + z2 * a2 z1 * a3 v3 = z1 - * 2.0 v1 z1 = z2 - * 2.0 v2 z2
        : f e ?? shape {
            0 → * ( sat * # f k 0.01 ) ( float_exp * u -5.0 )  // struck
            1 → ( sq ( float_sin * 3.14159 ( float_pow u 0.8 ) ) )  // passes by
            2 → * * u u u  // rises
            _ → ( sat * 20.0 ( fmin u - 1.0 u ) )  // holds
        }
        : f o * * v1 e vel
        : f pn ( mix pan0 pan1 u )
        ( put d + s0 k * o ( float_sqrt - 1.0 pn ) * o ( float_sqrt pn ) ) ( put rv + s0 k * o send * o send )
        = k + k 1
    }
}

// SAFETY: main has made the buses.
raw @ hat f t f vel i seed → v { ( hiss t 0.07 * vel 0.9 9500.0 9000.0 0.7 0 0.35 0.65 0.02 seed ) }

// SAFETY: main has made the buses.
raw @ clap f t f vel i seed → v {
    ( hiss t 0.03 * vel 0.8 1500.0 1400.0 0.8 0 0.4 0.6 0.1 seed ) ( hiss + t 0.012 0.03 * vel 0.8 1500.0 1400.0 0.8 0 0.6 0.4 0.1 + seed 1 )
    ( hiss + t 0.024 0.24 vel 1700.0 1200.0 0.9 0 0.5 0.5 0.35 + seed 2 )
}
// The floor moves.
// SAFETY: main has made the buses; put leaves out what is off their ends.
raw @ boom f t f vel f dec → v {
    : *f32 d ( bus b_fx ) : *f32 rv ( bus b_rev )
    : i s0 # i * t SR : i n # i * * 4.0 dec SR
    : ~ f p 0.0 : ~ i k 0
    ~ < k n {
        : f x / # f k SR
        = p + p / + 31.0 * 62.0 ( float_exp * x -9.0 ) SR
        : f o * * vel ( float_exp / * -1.0 x dec ) ( float_tanh * 1.7 ( float_sin * TAU p ) )
        ( put d + s0 k o o ) ( put rv + s0 k * 0.18 o * 0.18 o )
        = k + k 1
    }
    ( hiss t 0.9 * vel 0.55 900.0 120.0 1.2 0 0.5 0.5 0.5 # i * t 100.0 )
}

@ float_tanh f x → f { : f a ( float_exp x ) : f b ( float_exp ( neg x ) ) ^ / - a b + a b }

// SAFETY: main has made the buses.
raw @ whoosh f t f len f vel f a f b → v { ( hiss t len vel a b 0.6 1 0.15 0.85 0.3 # i * t 97.0 ) }

// SAFETY: main has made the buses; put leaves out what is off their ends.
raw @ tick f t f m f vel → v {
    : *f32 d ( bus b_fx ) : i s0 # i * t SR : f w / * TAU ( hz m ) SR
    : ~ i k 0
    ~ < k 1900 { : f o * * vel ( float_exp * # f k -0.0042 ) ( float_sin * w # f k ) ( put d + s0 k o o ) = k + k 1 }
}

// SAFETY: main has made the buses.
raw @ keys f t0 f t1 i n f vel → v {
    : ~ i k 0
    ~ < k n { : f t + t0 * - t1 t0 / + # f k * 0.6 ( rnd + k 31 ) # f n
        ( hiss t 0.022 * vel + 0.6 * 0.6 ( rnd + k 7 ) + 1900.0 * 2200.0 ( rnd * k 3 ) 1500.0 0.35 0 0.45 0.55 0.06 + k 400 ) = k + k 1 }
}
// A tone that slides from one pitch to another.
// SAFETY: main has made the buses; put leaves out what is off their ends.
raw @ slide f t f len f m0 f m1 f vel i kind → v {
    : *f32 d ( bus b_fx ) : *f32 rv ( bus b_rev ) : i s0 # i * t SR : i n # i * len SR
    : ~ f p 0.0 : ~ i k 0
    ~ < k n {
        : f u / # f k # f n : f dt / ( hz ( mix m0 m1 u ) ) SR
        : f w ?? kind { 0 → ( float_sin * TAU p ) _ → ( saw p dt ) }
        : f e * vel ( sat * 30.0 ( fmin u - 1.0 u ) )
        ( put d + s0 k * w e * w e ) ( put rv + s0 k * * 0.25 w e * * 0.25 w e )
        = p + p dt ? >= p 1.0 { = p - p 1.0 } {}
        = k + k 1
    }
}
// A broken signal: short random tones and holes.
// SAFETY: main has made the buses.
raw @ glitch f t f len f vel i seed → v {
    : ~ f x 0.0 : ~ i k 0
    ~ < x len {
        : f d + 0.012 * 0.05 ( rnd + seed k )
        : f r ( rnd + + seed k 500 )
        ? > r 0.35 { ( slide + t x d + 40.0 * 55.0 r + 40.0 * 55.0 ( rnd + + seed k 900 ) * vel r 1 ) } { ( hiss + t x d vel 3000.0 6000.0 0.4 3 0.2 0.8 0.05 + seed k ) }
        = x + x d = k + k 1
    }
}

// ── harmony ─────────────────────────────────────────────────────
// Four chords, two seconds each: Am F C G. Note j of chord c, from the root up.
@ chord i c i j → f {
    : i oct * 12 / j 3
    : i n ?? c {
        0 → ?? % j 3 { 0 → 57 1 → 60 _ → 64 }
        1 → ?? % j 3 { 0 → 53 1 → 57 _ → 60 }
        2 → ?? % j 3 { 0 → 48 1 → 52 _ → 55 }
        _ → ?? % j 3 { 0 → 55 1 → 59 _ → 62 }
    }
    ^ # f + n oct
}

@ bar_chord f t → i { ^ % # i ( float_floor * 0.5 + t 0.001 ) 4 }

// SAFETY: main has made the buses.
raw @ arp f t0 f t1 f step f vel0 f vel1 f bright i spread → v {
    : ~ f t t0 : ~ i k 0
    ~ < t - t1 0.01 {
        : f u / - t t0 - t1 t0
        : i j ?? % k 8 { 0 → 0 1 → 2 2 → 4 3 → 5 4 → 3 5 → 4 6 → 2 _ → 1 }
        ( pluck t + 12.0 ( chord ( bar_chord t ) % j + spread 1 ) ( mix vel0 vel1 u ) bright 0.16 ( mix 0.25 0.75 ( rnd + k 60 ) ) 0.30 )
        = t + t step = k + k 1
    }
}

// SAFETY: main has made the buses.
raw @ bassline f t0 f t1 f step f vel f bright → v {
    : ~ f t t0
    ~ < t - t1 0.01 { ( bass t * 0.86 step - ( chord ( bar_chord t ) 0 ) 24.0 vel bright ) = t + t step }
}

// SAFETY: main has made the buses.
raw @ pads f t0 f t1 f vel f bright → v {
    : ~ f t t0
    ~ < t - t1 0.01 {
        : f e ( fmin t1 * 2.0 + ( float_floor * 0.5 + t 0.001 ) 1.0 ) : i c ( bar_chord t )
        : ~ i j 0 ~ < j 4 { ( pad t - e t ( chord c j ) vel bright 0.25 ) = j + j 1 }
        ( pad t - e t - ( chord c 0 ) 12.0 vel * 0.5 bright 0.1 )
        = t e
    }
}

// SAFETY: main has made the buses.
raw @ drums f t0 f t1 f vel b claps b hats → v {
    : ~ f t t0 : ~ i k 0
    ~ < t - t1 0.01 {
        ( kick t vel )
        ? & claps == % k 2 1 { ( clap t * vel 0.30 + k 700 ) } {}
        ? hats { ( hat + t 0.25 * vel 0.32 + k 800 ) ( hat + t 0.125 * vel 0.10 + k 900 ) ( hat + t 0.375 * vel 0.13 + k 1000 ) } {}
        = t + t 0.5 = k + k 1
    }
}
// The name, in four notes.
// SAFETY: main has made the buses.
raw @ motif f t f step f vel → v {
    ( bell t 79.0 vel 0.9 0.5 ) ( bell + t step 84.0 vel 0.9 0.5 ) ( bell + t * 2.0 step 86.0 vel 0.9 0.5 ) ( bell + t * 3.0 step 91.0 vel 1.4 0.6 )
}

// SAFETY: main has made the buses.
raw @ big f t f vel → v {
    ( boom t vel 0.9 )
    : ~ i j 0 ~ < j 6 { ( pad t 1.8 ( chord 2 j ) * 0.9 vel 3200.0 0.02 ) = j + j 1 }
    ( pad t 1.9 36.0 vel 900.0 0.01 ) ( hiss t 1.6 * 0.28 vel 7000.0 3000.0 1.2 0 0.3 0.7 0.5 77 )
}

// SAFETY: main has made the buses, and the timeline is loaded.
raw @ score → v {
    // 1 — the hall: speed, then the brake
    ( bassline 0.0 2.9 0.125 0.42 1500.0 ) ( drums 0.0 2.9 0.75 F T ) ( arp 0.0 2.875 0.125 0.30 0.55 3800.0 5 )
    ( hiss 0.0 2.95 0.50 300.0 7000.0 0.8 2 0.3 0.7 0.3 1 ) ( whoosh 0.0 1.0 0.5 500.0 1800.0 ) ( whoosh 1.1 1.0 0.5 500.0 2200.0 ) ( whoosh 2.0 0.95 0.6 600.0 3000.0 )
    ( boom 0.0 0.55 0.5 )
    ( slide 2.93 0.55 57.0 21.0 0.35 1 ) ( boom 2.95 0.95 0.8 )
    ( pad 3.0 2.6 33.0 0.42 420.0 0.5 ) ( pad 3.2 2.3 70.0 0.20 1500.0 1.0 )
    ( tick 3.25 45.0 0.5 ) ( boom 3.9 0.30 0.25 ) ( boom 4.12 0.22 0.25 )
    : ~ i k 0
    ~ < k 5 { : f t + 4.55 * 0.18 # f k ( boom t 0.42 0.14 ) ( hiss t 0.10 0.8 1100.0 500.0 0.35 0 0.5 0.5 0.5 + 20 k ) = k + k 1 }

    // 2 — one light, many, a name
    ( bell 5.8 81.0 0.30 1.4 0.8 ) ( bell 6.5 88.0 0.16 1.2 0.8 )
    ( pad 6.0 5.0 45.0 0.55 700.0 2.0 ) ( pad 7.0 2.0 60.0 0.35 1400.0 1.0 ) ( pad 9.0 2.0 59.0 0.45 2200.0 0.8 ) ( pad 9.0 2.0 67.0 0.4 2400.0 0.8 )
    : f ta ( cue `b1` 5 )
    = k 0
    ~ < k 46 { : f t + ta * 1.1 ( rnd * k 3 ) ( bell t + 72.0 # f ?? % * k 5 7 { 0 → 0 1 → 3 2 → 7 3 → 10 4 → 12 5 → 15 _ → 19 } 0.045 0.35 0.7 ) = k + k 1 }
    ( arp 8.5 11.0 0.125 0.12 0.45 4200.0 5 ) ( hiss 9.1 1.9 0.75 400.0 9000.0 0.8 2 0.7 0.3 0.4 2 ) ( slide 9.6 1.4 45.0 69.0 0.10 1 )
    ( big 11.0 0.62 ) ( motif 11.5 0.125 0.32 )

    // 3 — the slip
    : f hd ( cue `b2` 4 )
    ( glitch hd 0.16 0.20 100 ) ( hiss hd 0.95 0.10 5200.0 5200.0 0.15 3 0.4 0.6 0.1 3 ) ( glitch + hd 0.76 0.18 0.18 300 )
    ( keys + hd 0.12 + hd 0.8 26 0.35 )

    // 4 — the mistake
    ( whoosh 13.65 0.5 0.45 400.0 1600.0 ) ( boom 13.9 0.35 0.3 )
    ( keys 14.0 15.35 34 0.42 )
    ( bassline 14.0 18.5 0.25 0.36 700.0 ) ( drums 14.0 18.5 0.62 F T ) ( pads 14.0 18.5 0.35 900.0 )
    ( bell ( cue `c1` 7 ) 88.0 0.18 0.3 0.4 ) ( slide ( cue `c1` 7 ) 0.4 84.0 60.0 0.10 0 )
    : f hk ( cue `c1` 17 )
    ( whoosh - ( cue `c1` 9 ) 0.15 0.5 0.6 500.0 2600.0 ) ( hiss ( cue `c1` 9 ) - hk ( cue `c1` 9 ) 0.7 200.0 3000.0 0.6 2 0.9 0.5 0.4 15 )
    ( boom hk 0.9 0.7 ) ( glitch hk 0.35 0.22 700 ) ( pad hk 0.8 57.0 0.6 2600.0 0.01 ) ( pad hk 0.8 58.0 0.6 2600.0 0.01 ) ( pad hk 0.8 63.0 0.5 2600.0 0.01 )
    : f wn ( cue `c2` 1 )
    ( boom - wn 0.02 1.0 0.6 ) ( hiss - wn 0.02 0.25 0.9 2600.0 700.0 0.4 0 0.5 0.5 0.5 9 ) ( keys wn + wn 0.85 30 0.25 )
    ( whoosh ( cue `c2` 5 ) 0.45 0.6 500.0 2600.0 ) ( tick ( cue `c2` 9 ) 93.0 0.30 ) ( tick + ( cue `c2` 9 ) 0.09 93.0 0.30 )
    ( pads 20.0 24.0 0.32 1100.0 ) ( bassline 20.0 24.0 0.25 0.30 600.0 ) ( drums 20.0 24.0 0.55 F T )
    : f fx + ( cue `c2` 11 ) 0.2
    ( whoosh fx 0.5 0.6 700.0 4000.0 ) ( bell ( cue `c2` 15 ) 76.0 0.30 0.5 0.5 ) ( bell + ( cue `c2` 15 ) 0.125 81.0 0.34 0.9 0.6 )

    // 5 — the certificate
    ( pads 24.0 27.0 0.40 1300.0 ) ( arp 24.0 27.0 0.25 0.22 0.42 2600.0 4 ) ( keys ( cue `d1` 4 ) + ( cue `d1` 4 ) 0.42 22 0.42 )
    : f ac + ( cue `d1` 4 ) 0.6
    ( bell ac 84.0 0.2 0.25 0.3 ) ( tick + ac 0.14 88.0 0.18 ) ( tick + ac 0.26 88.0 0.18 ) ( tick + ac 0.38 88.0 0.18 )
    ( hiss 25.4 1.6 0.7 400.0 9000.0 0.8 2 0.3 0.7 0.4 5 )
    ( boom 27.0 0.9 0.8 ) ( hiss 27.0 1.4 0.25 7000.0 3000.0 1.2 0 0.3 0.7 0.5 78 )
    ( pads 27.0 34.7 0.52 1900.0 ) ( bassline 27.0 34.5 0.25 0.36 900.0 ) ( drums 27.0 34.5 0.80 T T ) ( arp 27.0 34.5 0.125 0.24 0.34 3600.0 5 )
    ( whoosh - ( cue `d2` 0 ) 0.15 0.9 0.7 600.0 3800.0 ) ( __stamp + ( cue `d2` 3 ) 0.55 ) ( __stamp + ( cue `d2` 3 ) 1.45 ) ( __stamp ( cue `d2` 12 ) )
    = k 0
    ~ < k 5 { ( tick + ( cue `d2` 12 ) * 0.17 # f k + 81.0 * 2.0 # f k 0.24 ) = k + k 1 }
    ( whoosh - ( cue `d2` 20 ) 0.25 0.5 0.5 800.0 3600.0 ) ( bell ( cue `d2` 20 ) 88.0 0.26 0.5 0.5 )
    ( pads 34.7 36.0 0.35 700.0 ) ( whoosh 35.55 0.7 0.8 1800.0 200.0 ) ( hiss 35.0 1.0 0.5 500.0 7000.0 0.8 2 0.5 0.5 0.4 6 )
    ( big 36.0 0.85 ) ( motif 36.5 0.125 0.24 )

    // 6 — the race
    ( pad 38.0 2.0 45.0 0.5 500.0 0.5 ) ( hiss 38.6 1.4 0.6 300.0 6000.0 0.7 2 0.5 0.5 0.3 7 )
    ( bell 38.5 69.0 0.30 0.12 0.2 ) ( bell 39.0 69.0 0.30 0.12 0.2 ) ( bell 39.5 69.0 0.30 0.12 0.2 )
    ( bell 40.0 81.0 0.40 0.5 0.4 ) ( boom 40.0 0.8 0.5 ) ( whoosh 39.98 0.7 0.9 900.0 5000.0 )
    ( bell 40.04 88.0 0.42 1.0 0.6 ) ( bell 40.04 93.0 0.30 1.0 0.6 )
    ( drums 40.0 48.0 0.85 T T ) ( bassline 40.0 48.0 0.125 0.36 1200.0 ) ( pads 40.0 48.0 0.45 1700.0 ) ( arp 40.0 48.0 0.125 0.24 0.36 4000.0 5 )
    ( hit_x ( cue `e2` 4 ) 0.5 )
    : f tb ( cue `e3` 0 )
    = k 0
    ~ < k 25 { ( tick + tb + 0.24 * 0.118 # f k + 69.0 # f ?? % k 5 { 0 → 0 1 → 3 2 → 5 3 → 7 _ → 10 } 0.20 ) = k + k 1 }
    ( bell 44.833 57.0 0.35 0.5 0.4 ) ( bell 44.95 52.0 0.30 0.7 0.4 )
    ( boom ( cue `e3` 11 ) 0.85 0.6 ) ( hiss - ( cue `e3` 11 ) 1.2 1.2 0.45 500.0 8000.0 0.8 2 0.5 0.5 0.4 8 )

    // 7 — what it runs
    ( whoosh 48.2 0.5 0.6 600.0 2400.0 ) ( drums 48.0 50.0 0.5 F T )
    ( __game 48.35 50.40 0.34 )
    : f am - ( cue `f1` 6 ) 0.08 : f bo - ( cue `f1` 10 ) 0.08
    ( whoosh - am 0.2 0.45 0.6 700.0 3000.0 ) ( pad am - bo am 53.0 0.5 1500.0 0.1 ) ( pad am - bo am 60.0 0.4 1800.0 0.1 ) ( pad am - bo am 64.0 0.4 1800.0 0.1 )
    = k 0
    ~ < k 30 { ( bell + am * 0.055 # f k + 72.0 # f ?? % * k 7 5 { 0 → 0 1 → 4 2 → 7 3 → 9 _ → 12 } 0.07 0.10 0.4 ) = k + k 1 }
    ( boom bo 0.7 0.25 ) ( slide bo 0.25 30.0 84.0 0.08 0 ) ( bell + bo 0.3 81.0 0.20 0.10 0.1 )
    : ~ f th + bo 0.2 ( slide th - 54.85 th 31.0 31.0 0.09 1 )
    ( keys + bo 0.25 + bo 1.2 24 0.30 )
    = k 0
    ~ < k 3 { ( whoosh + + ( cue `f1` 15 ) 0.10 * 0.17 # f k 0.2 0.8 1500.0 4500.0 ) ( tick + + ( cue `f1` 15 ) 0.2 * 0.17 # f k 50.0 0.4 ) = k + k 1 }
    ( slide 54.85 0.30 96.0 24.0 0.30 0 ) ( hiss 54.85 0.12 0.8 3000.0 300.0 0.5 0 0.5 0.5 0.1 11 )

    // 8 — the secret. First nothing; then back through time
    = k 0
    ~ < k 27 { : f t + 55.2 * 0.05 # f k ( slide t 0.05 + 70.0 * 22.0 ( rnd * k 9 ) + 58.0 * 34.0 ( rnd * k 11 ) 0.12 1 ) = k + k 1 }
    ( hiss 55.2 1.35 0.45 1200.0 4200.0 0.4 3 0.2 0.8 0.1 12 ) ( boom 56.55 0.7 0.3 ) ( tick 56.55 40.0 0.6 )
    ( pad 56.7 4.9 33.0 0.38 360.0 1.2 ) ( pad 57.2 4.3 52.0 0.25 700.0 2.0 ) ( pad 59.0 2.6 64.0 0.22 1300.0 1.4 )
    ( hiss 57.0 4.6 0.40 90.0 2600.0 0.8 2 0.4 0.6 0.5 13 ) ( boom ( cue `g2` 7 ) 0.55 0.9 ) ( bell ( cue `g2` 7 ) 88.0 0.10 1.4 0.9 )
    : f e1 - ( cue `g3` 0 ) 0.10 : f e2 - ( cue `g3` 2 ) 0.10 : f e3 - ( cue `g3` 4 ) 0.10
    ( boom e1 0.95 0.6 ) ( bell e1 79.0 0.42 1.0 0.6 ) ( pad e1 0.75 48.0 0.7 2400.0 0.01 ) ( pad e1 0.75 55.0 0.6 2400.0 0.01 ) ( whoosh e1 0.6 0.7 2600.0 500.0 )
    ( boom e2 0.95 0.6 ) ( bell e2 84.0 0.42 1.0 0.6 ) ( pad e2 0.75 53.0 0.7 2600.0 0.01 ) ( pad e2 0.75 60.0 0.6 2600.0 0.01 )
    ( boom e3 0.95 0.5 ) ( bell e3 86.0 0.42 0.7 0.5 ) ( pad e3 0.62 55.0 0.7 2800.0 0.01 ) ( pad e3 0.62 62.0 0.6 2800.0 0.01 ) ( arp 63.75 64.45 0.125 0.35 0.45 4200.0 5 )
    // the voice alone; the fourth note of the name answers it
    ( bell 66.0 91.0 0.15 2.0 0.9 )

    // 9 — the way out
    ( pads 66.5 70.0 0.36 1000.0 ) ( arp 66.5 70.0 0.25 0.16 0.24 2200.0 4 ) ( bassline 67.0 70.0 0.5 0.26 500.0 )
    = k 0
    ~ < k 6 { ( tick + ( cue `h1` 2 ) * 0.20 # f k 74.0 0.16 ) = k + k 1 }
    ( whoosh 70.2 0.45 0.5 500.0 2200.0 ) ( pads 70.5 72.5 0.45 1500.0 ) ( pad 72.5 1.9 45.0 0.16 500.0 0.1 ) ( drums 70.5 72.5 0.70 F T ) ( bassline 70.5 72.5 0.25 0.32 800.0 ) ( arp 70.5 72.5 0.125 0.18 0.30 3000.0 5 )
    ( whoosh - ( cue `h2` 4 ) 0.1 0.3 0.7 1200.0 4200.0 ) ( tick + ( cue `h2` 4 ) 0.12 81.0 0.3 )
    ( hiss 71.4 1.1 0.5 400.0 7000.0 0.8 2 0.3 0.7 0.4 14 ) ( keys 73.32 73.74 9 0.30 )
    ( big 74.5 1.0 ) ( motif + 74.5 0.5 0.125 0.34 ) ( pad 76.2 0.7 48.0 0.4 1200.0 0.3 ) ( pad 76.2 0.7 55.0 0.3 1200.0 0.3 )
}

// SAFETY: main has made the buses.
raw @ __stamp f t → v { ( boom t 0.5 0.18 ) ( hiss t 0.09 0.9 1800.0 900.0 0.35 0 0.5 0.5 0.4 41 ) ( bell t 86.0 0.16 0.3 0.4 ) }

// SAFETY: main has made the buses.
raw @ hit_x f t f v → v { ( boom t v 0.4 ) ( hiss t 0.7 * v 0.3 6000.0 2500.0 1.0 0 0.4 0.6 0.5 42 ) }
// The Game Boy's own sound chip, as the emulator plays it.
// SAFETY: main has made the buses; the samples are read with a check.
raw @ __game f t0 f t1 f vel → v {
    : *f32 d ( bus b_fx )
    : ~ ( Vec u ) pictures ( vec_new [u] ) : ~ ( Vec i ) sound ( vec_new [i] )
    ? ( gb_play + 2 # i * - t1 t0 60.0 pictures sound ) {} { ^ }
    : i a0 # i * t0 SR : i n ( imin ( vec_len [i] sound ) - # i * t1 SR a0 )
    : ~ i k 0
    ~ < k n {
        : i w ( vec_at [i] sound k )
        : i l0 & w 65535 : i r0 & >> w 16 65535
        : f l / # f ? > l0 32767 - l0 65536 l0 32768.0 : f r / # f ? > r0 32767 - r0 65536 r0 32768.0
        : f e ( sat * 0.0004 # f ( imin k - n k ) )
        ( put d + a0 k * * l vel e * * r vel e )
        = k + k 1
    }
}

// ── rooms ───────────────────────────────────────────────────────
// Eight combs and four all-passes a side: a hall.
// SAFETY: src and dst are buses. Each delay line wraps before its end.
raw @ hall_in * f32 src * f32 dst f wet → v {
    : *i cl # *i ( nurl_alloc 64 ) : *i al # *i ( nurl_alloc 32 )
    = . cl 0 1215 = . cl 1 1293 = . cl 2 1390 = . cl 3 1476 = . cl 4 1548 = . cl 5 1623 = . cl 6 1695 = . cl 7 1760
    = . al 0 605 = . al 1 480 = . al 2 371 = . al 3 245
    : ~ i ch 0
    ~ < ch 2 {
        : *f32 acc ( fbuf LEN )
        : ~ i c 0
        ~ < c 8 {
            : i n + . cl c * ch 23 : *f32 b ( fbuf n ) : ~ i p 0 : ~ f32 lp # f32 0.0
            : f32 fb # f32 0.875 : f32 da # f32 0.28 : f32 db # f32 0.72
            : ~ i k 0
            ~ < k LEN {
                : f32 y . b p
                = lp + * y db * lp da
                = . b p + . src + * 2 k ch * lp fb
                = . acc k + . acc k y
                = p + p 1 ? >= p n { = p 0 } {}
                = k + k 1
            }
            ( nurl_free # s b ) = c + c 1
        }
        = c 0
        ~ < c 4 {
            : i n + . al c * ch 23 : *f32 b ( fbuf n ) : ~ i p 0 : f32 h # f32 0.5
            : ~ i k 0
            ~ < k LEN { : f32 y . b p : f32 x . acc k = . acc k - y x = . b p + x * y h = p + p 1 ? >= p n { = p 0 } {} = k + k 1 }
            ( nurl_free # s b ) = c + c 1
        }
        : f32 w # f32 * wet 0.125
        : ~ i k 0
        ~ < k LEN { : i o + * 2 k ch = . dst o + . dst o * w . acc k = k + k 1 }
        ( nurl_free # s acc ) = ch + ch 1
    }
}
// Echoes a dotted eighth apart, from side to side.
// SAFETY: src and dst are buses; the delay line wraps before its end.
raw @ echo_in * f32 src * f32 dst f wet → v {
    : i n 18000 : *f32 b ( fbuf * 2 n ) : ~ i p 0 : f32 w # f32 wet : f32 fb # f32 0.42
    : ~ i k 0
    ~ < k LEN {
        : f32 l . b * 2 p : f32 r . b + * 2 p 1
        = . dst * 2 k + . dst * 2 k * w l = . dst + * 2 k 1 + . dst + * 2 k 1 * w r
        = . b * 2 p + . src * 2 k * r fb = . b + * 2 p 1 + . src + * 2 k 1 * l fb
        = p + p 1 ? >= p n { = p 0 } {} = k + k 1
    }
}

// ── the narrator ────────────────────────────────────────────────
// The samples of a WAV file, 16-bit or float, as floats.
// SAFETY: n holds one i. A part of the file is read no further than the file
// goes.
raw @ wav_in s path * i n → *f32 {
    : *i ln # *i ( nurl_alloc 8 ) : *u d ( slurp path ln )
    : ~ i o 12 : ~ i fm 1 : ~ * f32 out # *f32 0
    = . n 0 0
    ~ < + o 8 . ln 0 {
        : i said | | | & # i . d + o 4 255 << & # i . d + o 5 255 8 << & # i . d + o 6 255 16 << & # i . d + o 7 255 24
        : i sz ( imin said - . ln 0 + o 8 )
        ? & == . d o # u 102 == . d + o 1 # u 109 { = fm & # i . d + o 8 255 } {}
        ? & == . d o # u 100 & == . d + o 1 # u 97 == . d + o 2 # u 116 {
            : i cnt ? == fm 1 / sz 2 / sz 4
            = out ( fbuf + cnt 4 ) = . n 0 cnt
            : ~ i k 0
            ? == fm 1 { : *i16 q # *i16 + + # i d o 8 ~ < k cnt { = . out k # f32 / # f # i . q k 32768.0 = k + k 1 } } { ( nurl_memcpy # s out # s + + # i d o 8 * 4 cnt ) }
        } {}
        = o + + o 8 + sz & sz 1
    }
    ^ out
}

// SAFETY: v holds LEN, and the file is the film's own timeline.txt: five
// fields in a phrase's line, times that are not negative. Every sample's
// place is compared with both ends.
raw @ narrator s dir * f32 v → v {
    : *i n # *i ( nurl_alloc 8 ) : *u d ( slurp `timeline.txt` n ) : i len . n 0
    : ~ i o 0
    ~ < o len {
        : *i a # *i ( nurl_alloc 64 ) : ~ i nf 0 : ~ i st o
        ~ & < o len != . d o # u 10 { ? & == . d o # u 32 < nf 4 { = . d o # u 0 = . a nf st = nf + nf 1 = st + o 1 } {} = o + o 1 }
        = . a nf st = . d o # u 0 = o + o 1
        ? == . d . a 0 # u 83 {
            : s name # s + # i d . a 1
            : f from ( num # s + # i d . a 2 ) : f to ( num # s + # i d . a 3 ) : f at ( num # s + # i d . a 4 )
            : *i wn # *i ( nurl_alloc 8 )
            : *f32 w ( wav_in ( nurl_str_cat dir ( nurl_str_cat `/` ( nurl_str_cat name `.wav` ) ) ) wn )
            // 24 kHz to 48 kHz, by a four-point curve through the samples
            : i k0 # i * at SR : i cnt # i * - to from SR
            : ~ i k 0
            ~ < k cnt {
                : f x + * from 24000.0 * 0.5 # f k
                : i i1 # i x : f u - x # f i1
                ? & >= i1 1 < + i1 2 . wn 0 {
                    : f p0 # f . w - i1 1 : f p1 # f . w i1 : f p2 # f . w + i1 1 : f p3 # f . w + i1 2
                    : f y + p1 * * 0.5 u + - p2 p0 * u + - + * 2.0 p0 * 4.0 p2 + * 5.0 p1 p3 * u - + * 3.0 - p1 p2 p3 p0
                    : f e ( sat / # f ( imin k - cnt k ) 240.0 )
                    ? < + k0 k LEN { = . v + k0 k + . v + k0 k # f32 * y e } {}
                } {}
                = k + k 1
            }
        } {}
    }
}
// Clears the rumble, lifts what makes words clear, evens the level.
// SAFETY: v holds LEN.
raw @ polish * f32 v → v {
    : ~ f hp 0.0 : ~ f lx 0.0 : ~ f lo 0.0 : ~ f env 0.0
    : ~ i k 0
    ~ < k LEN {
        : f x # f . v k
        = hp + * 0.9905 hp - x lx = lx x
        = lo + lo * 0.32 - hp lo
        : f y + hp * 0.38 - hp lo
        : f a ( float_abs y )
        = env + env * ? > a env 0.02 0.00022 - a env
        : f g ? > env 0.09 ( float_pow / 0.09 env 0.45 ) 1.0
        = . v k # f32 * 1.9 * y g
        = k + k 1
    }
}

// SAFETY: every bus is made here at its full length, before anything writes
// to it; pk is `la` longer than LEN.
unsafe @ main → i {
    ? < ( nurl_argc ) 3 { ( nurl_eprintln `usage: sound <voice folder> <out.f32>` ) ^ 2 } {}
    ( timeline_load `timeline.txt` )
    = b_dry # s ( fbuf * 2 LEN ) = b_rev # s ( fbuf * 2 LEN ) = b_dly # s ( fbuf * 2 LEN ) = b_fx # s ( fbuf * 2 LEN )
    = b_kick # s ( fbuf LEN ) = b_log # s ( fbuf 40000 )
    ( score )
    : *f32 v ( fbuf LEN )
    ( narrator ( nurl_argv 1 ) v ) ( polish v )
    : *f32 dry ( bus b_dry ) : *f32 fx ( bus b_fx ) : *f32 kk # *f32 b_kick
    ( echo_in ( bus b_dly ) dry 0.35 ) ( echo_in ( bus b_dly ) ( bus b_rev ) 0.12 )
    : *f32 wet ( fbuf * 2 LEN ) ( hall_in ( bus b_rev ) wet 1.0 )
    : *f32 vs ( fbuf * 2 LEN ) : ~ i k 0
    ~ < k LEN { = . vs * 2 k # f32 * 0.05 # f . v k = . vs + * 2 k 1 . vs * 2 k = k + k 1 }
    ( hall_in vs wet 0.7 )
    : *f32 mx ( fbuf * 2 LEN )
    : ~ f duck 0.0 : ~ f env 0.0
    = k 0
    ~ < k LEN {
        // the music makes room: for the drum, and for every word
        : f a ( float_abs # f . v k )
        = env ( fmax a * env 0.99994 )
        : f want ( sat * env 7.0 )
        = duck + duck * ? > want duck 0.0012 0.00012 - want duck
        : f side - 1.0 * 0.55 # f . kk k
        : f gm * 0.52 * side - 1.0 * 0.56 duck : f gx * 0.62 - 1.0 * 0.46 duck : f gw * 0.40 - 1.0 * 0.42 duck
        : i l * 2 k : i r + l 1
        = . mx l # f32 + + + * gm # f . dry l * gx # f . fx l * gw # f . wet l # f . v k
        = . mx r # f32 + + + * gm # f . dry r * gx # f . fx r * gw # f . wet r # f . v k
        = k + k 1
    }
    : *f32 mu ( fbuf LEN ) = k 0
    ~ < k LEN { = . mu k # f32 * 0.5 - + # f . mx * 2 k # f . mx + * 2 k 1 * 2.0 # f . v k = k + k 1 }
    ( __save `cache/music.f32` mu * 4 LEN )
    // the limiter looks 4 ms ahead, so it never clips and never pumps
    : f ceil 0.84 : i la 192 : f gain 1.12
    : *f32 pk ( fbuf + LEN la )
    = k 0
    ~ < k LEN { = . pk k # f32 * gain ( fmax ( float_abs # f . mx * 2 k ) ( float_abs # f . mx + * 2 k 1 ) ) = k + k 1 }
    : ~ f g 1.0 : ~ f hold 1.0
    : *f32 ou ( fbuf * 2 LEN ) : *f32 mono ( fbuf LEN )
    = k 0
    ~ < k LEN {
        : f p # f . pk + k la
        : f need ? > p ceil / ceil p 1.0
        ? < need hold { = hold need } { = hold ( fmin 1.0 + hold 0.0000045 ) }
        = g + g * ? < hold g 0.028 0.0004 - hold g
        : f fade ( sat / # f - LEN k 24000.0 )
        : f l ( clamp * * * gain g fade # f . mx * 2 k -0.97 0.97 ) : f r ( clamp * * * gain g fade # f . mx + * 2 k 1 -0.97 0.97 )
        = . ou * 2 k # f32 l = . ou + * 2 k 1 # f32 r = . mono k # f32 * 0.5 + l r
        = k + k 1
    }
    ( __save ( nurl_argv 2 ) ou * 8 LEN ) ( __save `cache/mix.f32` mono * 4 LEN ) ( __save `cache/voice.f32` v * 4 LEN )
    ( __save `cache/notes.f32` # *f32 b_log * 16 g_log )
    ( nurl_print `notes: ` ) ( nurl_println_int g_log )
    ^ 0
}

// SAFETY: d holds n bytes; write reads no more than are left.
raw @ __save s path * f32 d i n → v {
    : i32 fd ( open path # i32 577 # i32 420 )
    : ~ i at 0
    ~ < at n { : i k ( write fd # s + # i d at - n at ) ? <= k 0 { = at n } { = at + at k } }
}
