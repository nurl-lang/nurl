// s_cut.nu — two short looks away from the page: memory taken over, and the
// theorems a certificate stands on.

$ `kit.nu`

: i MC 30
: i MR 46
// Memory as a field of cells. One was given back; something else moves in,
// and what it touches turns.
// SAFETY: c and p are W × H and the fonts are loaded; m holds nine, and a
// byte's two digits lie in dg.
raw @ hacked Cv c * Pen p f t f t0 f th → v {
    ( cv_fill c ( c_bg ) )
    : f in ( ease_out / - t t0 0.7 )
    : f q - t th
    : f hx 16.0 : f hy 25.0
    : f grab ( ramp + t0 0.55 + t0 0.95 t )
    : f z ( mix 900.0 -150.0 ( ease_io ( lin - t0 0.2 + th 0.25 t ) ) )
    : f sh ( shake q 22.0 4 )
    ( pose p + -40.0 sh + 150.0 sh z ( mix -0.35 0.12 ( lin t0 + th 0.8 t ) ) -0.78 0.10 1.0 )
    ( pen_move p * -62.0 hx * -62.0 hy )
    : f wavef * 24.0 ( ease_out / q 0.9 )
    : ~ i pass 0
    ~ < pass 4 {
        : ~ i r 0
        ~ < r MR { : ~ i k 0 ~ < k MC {
                : f dx - # f k hx : f dy - # f r hy
                : f d + ( float_sqrt + * dx dx * dy dy ) * 1.6 ( rnd + * r 97 k )
                : b hole & == k 16 == r 25
                : b hit2 & > q 0.0 < d wavef
                : b hot & hit2 > d - wavef 3.0
                : i cls ? hole ? > grab 0.5 2 3 ? hot 2 ? hit2 1 0
                ? == cls pass {
                    : f s ? hole 27.0 + 23.0 * 4.0 ( float_sin + * t 3.0 * 6.28 ( rnd + * r 31 k ) )
                    ( rrect p - * 62.0 # f k s - * 62.0 # f r s * 2.0 s * 2.0 s 9.0 )
                } {}
                = k + k 1 } = r + r 1 }
        ?? pass {
            0 → ( paint c p ( scale3 ( c_teal ) 0.55 ) in )
            1 → ( paint c p ( scale3 ( c_red ) 0.55 ) 1.0 )
            2 → ( paint c p ( scale3 ( c_red ) 2.4 ) 1.0 )
            _ → ( pen_bounds p )
        }
        = pass + pass 1
    }
    // bytes on the cells near by
    : ~ i r 18
    ~ < r 33 { : ~ i k 9 ~ < k 24 {
            ? ! & == k 16 == r 25 {
                : i v # i * 255.0 ( rnd + * r 57 * k 13 )
                : s dg `0123456789ABCDEF`
                : f x - * 62.0 # f k 14.0 : f y + * 62.0 # f r 8.0
                : f a1 ( glyph p ( m8 ) ( nurl_str_get dg / v 16 ) 24.0 x y ) : f a2 ( glyph p ( m8 ) ( nurl_str_get dg % v 16 ) 24.0 + x 14.4 y )
            } {}
            = k + k 1 } = r + r 1 }
    ( paint c p ( scale3 ( c_white ) 0.9 ) * 0.75 in )
    // the empty place
    : *f m . p m
    : f lx * 62.0 hx : f ly * 62.0 hy
    ( frame p - lx 30.0 - ly 30.0 60.0 60.0 9.0 4.0 ) ( paint c p ( mix3 ( scale3 ( c_white ) 2.0 ) ( scale3 ( c_red ) 3.0 ) grab ) in )
    : f w + + * . m 6 lx * . m 7 ly . m 8
    : f tx / + + * . m 0 lx * . m 1 ly . m 2 w : f ty / + + * . m 3 lx * . m 4 ly . m 5 w
    // what comes for it
    : f go ( lin + t0 0.15 + t0 1.0 t )
    ? > go 0.0 {
        : ~ i j 0
        ~ < j 60000 {
            : f h ( rnd * 5 j ) : f h1 ( rnd + 1 * 5 j ) : f h2 ( rnd + 2 * 5 j )
            : f u ( sat - * 2.1 go * 1.1 h )
            ? & > u 0.0 | < u 1.0 < h1 0.25 {
                : f e * u u
                : f sx + 1180.0 * 260.0 - h1 0.5 : f sy + 330.0 * 520.0 - h2 0.5
                : f cx + 520.0 * 500.0 - h2 0.5 : f cy + 420.0 * 200.0 - h1 0.5
                : f v - 1.0 e
                : f jx * * 46.0 - ( rnd + 3 * 5 j ) 0.5 + 0.25 v : f jy * * 46.0 - ( rnd + 4 * 5 j ) 0.5 + 0.25 v
                : f x + + + * * v v sx * * * 2.0 v e cx * * e e tx jx : f y + + + * * v v sy * * * 2.0 v e cy * * e e ty jy
                ( splat . c px W H x y 0.42 0.045 0.05 )
            } {}
            = j + j 1
        }
        ( disc p 0.0 0.0 0.1 ) ( pen_bounds p )
        ( pen_id p ) ( disc p tx ty * 60.0 grab ) ( glow c p ( c_red ) * 0.8 grab 30.0 )
    } {}
}

// ── ten thousand theorems ───────────────────────────────────────
@ thm i k → s {
    ^ ?? k {
        0 → `A2.memory_safe`
        1 → `A2.no_leak_end`
        2 → `A3.claim_made_full`
        3 → `C.cert_safe`
        4 → `C.cert3_race`
        5 → `C.caps_runs`
        6 → `D.checkCFGs_sound`
        7 → `A2.no_leak_at`
        _ → `A2.no_leak_panic`
    }
}

: i THM 10266

// SAFETY: o holds three.
raw @ __place i k * f o → v {
    // seven clusters, one for each part of the proof, along the flight
    : i g # i * 7.0 ( float_pow ( rnd * 4 k ) 0.8 )
    : f a * 6.2832 ( rnd + 1 * 4 k ) : f cz - * 2.0 ( rnd + 2 * 4 k ) 1.0
    : f r * 330.0 ( float_cbrt ( rnd + 3 * 4 k ) )
    : f s ( float_sqrt ( fmax 0.0 - 1.0 * cz cz ) )
    = . o 0 + * 330.0 ( float_sin * 2.1 # f g ) * * r s ( float_cos a )
    = . o 1 + * 420.0 ( float_cos * 1.7 # f g ) * * r s ( float_sin a )
    = . o 2 + * 430.0 # f g * r cz
}

// SAFETY: c and p are W × H and the fonts are loaded; a and b hold four.
raw @ theorems Cv c * Pen p f t f t0 f t1 → v {
    ( cv_fill c ( c_bg ) )
    : *f a # *f ( nurl_alloc 32 ) : *f b # *f ( nurl_alloc 32 )
    : f u - t t0
    : f fly - * 1150.0 u 700.0
    : f roll * 0.16 - u 0.8 : f cr ( float_cos roll ) : f sr ( float_sin roll )
    : f in ( ramp t0 + t0 0.15 t )
    // what follows from what: links to theorems near by
    : ~ i k 0
    ~ < k 5200 {
        ( __place k a ) ( __place + k * 7 + 1 % k 5 b )
        : f dx - . a 0 . b 0 : f dy - . a 1 . b 1 : f dz - . a 2 . b 2
        ? < + + * dx dx * dy dy * dz dz 62000.0 {
            : f z1 - . a 2 fly : f z2 - . b 2 fly
            ? & > z1 60.0 > z2 60.0 {
                : f q1 / 900.0 z1 : f q2 / 900.0 z2
                : f x1 * q1 - * . a 0 cr * . a 1 sr : f y1 * q1 + * . a 0 sr * . a 1 cr
                : f x2 * q2 - * . b 0 cr * . b 1 sr : f y2 * q2 + * . b 0 sr * . b 1 cr
                ? & < ( float_abs x1 ) 1500.0 < ( float_abs x2 ) 1500.0 {
                    ( stroke p + 540.0 x1 + 1000.0 y1 + 540.0 x2 + 1000.0 y2 ( clamp * 1.4 q1 0.7 4.0 ) )
                } {}
            } {}
        } {}
        = k + k 1
    }
    ( paint2 c p ( c_teal ) ( c_teal ) * 0.30 in T 0.0 0.0 )
    // each theorem a point of light; it flares as it is checked
    = k 0
    ~ < k THM {
        ( __place k a )
        : f z - . a 2 fly
        ? > z 50.0 {
            : f q / 900.0 z
            : f x + 540.0 * q - * . a 0 cr * . a 1 sr : f y + 1000.0 * q + * . a 0 sr * . a 1 cr
            : f when * 1.15 ( rnd + k 88001 )
            : f fl ? < u when 0.0 ( float_exp * -6.0 - u when )
            : f on ? < u when 0.35 1.0
            : f far ( sat / 1500.0 z )
            : f r ( clamp * 3.6 q 1.0 15.0 )
            ? & > x -20.0 & < x 1100.0 & > y -20.0 < y 1940.0 {
                ( disc p x y * r + 1.0 * 0.9 fl )
                ( paint c p ( scale3 ( mix3 ( c_mint ) ( c_white ) fl ) * far + * 0.9 on * 5.0 fl ) in )
            } {}
        } {}
        = k + k 1
    }
    // some of their names, as the proof writes them
    = k 0
    ~ < k 9 {
        ( __place + 40 * k 311 a )
        : f zz + - . a 2 fly 300.0
        ? & > zz 260.0 < zz 1250.0 {
            : f q / 900.0 zz
            : f x + 540.0 * q * 0.62 . a 0 : f y + 1000.0 * q * 0.8 . a 1
            : f al * in * ( ramp 260.0 500.0 zz ) - 1.0 ( ramp 900.0 1250.0 zz )
            ( text_c p ( m8 ) ( thm k ) ( clamp * 40.0 q 16.0 84.0 ) x y ) ( paint2 c p ( c_bg ) ( c_bg ) * 0.7 al T 1.0 8.0 )
            ( text_c p ( m8 ) ( thm k ) ( clamp * 40.0 q 16.0 84.0 ) x y ) ( paint c p ( scale3 ( c_white ) 1.1 ) al )
        } {}
        = k + k 1
    }
    ( nurl_free # s a ) ( nurl_free # s b )
    // the count
    : f n ( ease_out / u 1.0 )
    ( pen_id p )
    ( rrect p 60.0 1240.0 960.0 320.0 160.0 ) ( paint2 c p ( c_bg ) ( c_bg ) * 0.88 in T 1.0 60.0 )
    : i cnt ( imin THM # i * # f THM n )
    : s ct ( nurl_str_cat ( nurl_str_int / cnt 1000 ) ( nurl_str_cat `,` ( nurl_str_cat ? < % cnt 1000 10 `00` ? < % cnt 1000 100 `0` `` ( nurl_str_int % cnt 1000 ) ) ) )
    ( text_c p ( u8f ) ? < cnt 1000 ( nurl_str_int cnt ) ct 200.0 540.0 1430.0 ) ( paint2 c p ( c_bg ) ( c_bg ) * 0.95 in T 1.0 44.0 )

    ( text_c p ( u8f ) ? < cnt 1000 ( nurl_str_int cnt ) ct 200.0 540.0 1430.0 ) ( paint2 c p ( scale3 ( c_white ) 1.1 ) ( scale3 ( c_mint ) 1.0 ) in T 1.0 0.0 )
    ( text_c p ( u6 ) `machine-checked theorems` 50.0 540.0 1510.0 ) ( paint c p ( c_white ) * 0.9 in )
}
