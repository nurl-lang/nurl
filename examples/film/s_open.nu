// s_open.nu — "Your AI just wrote ten thousand lines of code": a hall whose
// walls are source code, then one point of light, then many, then a name.

$ `kit.nu`

// How far the camera has flown at time t, and how fast it goes.
@ __fly f t → f {
    : f stop 2.95
    // full speed, then a hard brake over 0.45 s, then a drift
    : f v 21.0
    ^ ? < t stop * v t + + * v stop * * v 0.13 - 1.0 ( float_exp / - stop t 0.13 ) * 0.22 - t stop
}

// SAFETY: c is W × H and grid_load has run; acc holds four, of which three
// are used.
raw

simd @ hall Cv c f t f shutter i frame → v {
    : *u g # *u g_grid : *u cl # *u g_gcls : *f32 at # *f32 g_atlas : *f32 ink # *f32 g_ink
    : i lines g_glines
    : f cz ( __fly t )
    : f mot - ( __fly + t shutter ) cz
    : f roll + * 0.10 ( float_sin * t 0.9 ) * 0.05 ( float_sin * t 2.3 )
    : f cr ( float_cos roll ) : f sr ( float_sin roll )
    : f ox * 0.22 ( float_sin * t 0.8 ) : f oy * 0.25 ( float_cos * t 0.7 )
    : f fo 860.0
    : f hw 1.0 : f hh 1.7
    // the lights go out, near to far, on "nobody does"
    : f off ( lin 4.55 5.45 t )
    : f dark * off 16.0
    : f dim ( mix 1.0 0.62 ( ramp 2.9 3.4 t ) )
    : *f32 acc # *f32 ( nurl_alloc 16 )
    : ~ i y 0
    ~ < y H {
        : ~ i x 0
        : *f32 d # *f32 + # i . c px * 16 * y W
        ~ < x W {
            : f sx / - + # f x 0.5 540.0 fo : f sy / - + # f y 0.5 900.0 fo
            : f dx - * sx cr * sy sr : f dy + * sx sr * sy cr
            : f tx / ? > dx 0.0 - hw ox + hw ox ( fmax ( float_abs dx ) 0.00001 )
            : f ty / ? > dy 0.0 - hh oy + hh oy ( fmax ( float_abs dy ) 0.00001 )
            : b side < tx ty
            : f q ? side tx ty
            = . acc 0 # f32 0.0 = . acc 1 # f32 0.0 = . acc 2 # f32 0.0
            ? < q 30.0 {
                // pixels to one unit of wall here, across and along the hall
                : f pxu / fo q
                : f slope ? side / ( float_abs dx ) 1.0 / ( float_abs dy ) 1.0
                : f along / q * fo ( fmax slope 0.0001 )
                : f chpx * 0.05 pxu
                : ~ i lod 0
                : ~ f z 40.0
                ~ & > z chpx < lod 5 { = lod + lod 1 = z * z 0.5 }
                : f span + along mot
                : i taps ( imin 9 + 2 # i * span ? side 60.0 34.0 )
                : ~ i k 0
                : f j0 ( rnd + * + * y W x 31 frame )
                ~ < k taps {
                    : f o * span - / + # f k j0 # f taps 0.5
                    : f wz + + cz q o
                    : f wx - * dx q ( neg ox ) : f wy - * dy q ( neg oy )
                    ? side {
                        : f u0 * wz 40.0
                        : f page ( float_floor / u0 96.0 )
                        : f u1 - u0 * page 96.0
                        : f u ? > dx 0.0 - 95.99 u1 u1
                        : f v + + * + wy hh 20.0 * page 71.0 ? > dx 0.0 4100.0 300.0
                        ( wall_at g cl at ink lines u v lod acc )
                    } {
                        : f u * + wx hw 44.0
                        : f v ? > dy 0.0 - 9000.0 * wz 20.0 + 2000.0 * wz 20.0
                        ( wall_at g cl at ink lines u v lod acc )
                    }
                    = k + k 1
                }
                : f fog ( float_exp * q -0.17 )
                : f lit ( sat * 1.1 - + q 0.4 dark )
                // bands of light run down the hall with the camera
                : f wz + cz q
                : f band + 0.62 * 1.5 ( float_pow + 0.5 * 0.5 ( float_sin + * wz 0.55 * t 2.0 ) 6.0 )
                : f kk / * * * * 2.9 fog lit band dim # f taps
                = . acc 0 # f32 * kk # f . acc 0 = . acc 1 # f32 * kk # f . acc 1 = . acc 2 # f32 * kk # f . acc 2
            } {}
            // the far end glows a little
            : f hz * 0.05 * ( float_exp / * -1.0 + * sx sx * * sy sy 0.6 0.05 ) - 1.0 off
            : i p << x 2
            = . d p + + # f32 0.0021 . acc 0 # f32 * hz 0.10
            = . d + p 1 + + # f32 0.0027 . acc 1 # f32 * hz 0.75
            = . d + p 2 + + # f32 0.0036 . acc 2 # f32 * hz 0.68
            = x + x 1
        }
        = y + y 1
    }
    ( nurl_free # s acc )
}

@ thousands i n → s {
    ? < n 1000 { ^ ( nurl_str_int n ) } {}
    : i r % n 1000
    : s head ( nurl_str_cat ( nurl_str_int / n 1000 ) `,` )
    : s pad ? < r 10 `00` ? < r 100 `0` ``
    ^ ( nurl_str_cat head ( nurl_str_cat pad ( nurl_str_int r ) ) )
}

// SAFETY: as word_in.
raw @ hall_type Cv c * Pen p f t → v {
    ( pen_id p )
    : f go ( ramp 4.5 4.95 t )
    : f al - 1.0 go
    ? <= al 0.0 { ^ } {}
    : i n # i * 10000.0 ( ease_io ( lin 0.0 2.25 t ) )
    : s num ( thousands n )
    : f pop + 1.0 * 0.05 ( hit t 2.25 0.5 )
    : f y 985.0
    ( pose p 0.0 25.0 * 40.0 - 1.0 pop 0.0 0.0 0.0 pop )
    ( text_c p ( u8f ) num 250.0 0.0 60.0 ) ( paint2 c p ( c_bg ) ( c_bg ) * 0.8 al T 1.0 26.0 )
    ( text_c p ( u8f ) num 250.0 0.0 60.0 ) ( paint2 c p ( scale3 ( c_white ) 1.1 ) ( scale3 ( c_mint ) 0.95 ) al T 1.0 0.0 )
    ( text_c p ( u6 ) `lines written` 52.0 0.0 140.0 ) ( paint c p ( scale3 ( c_white ) 0.75 ) al )
    // how many of them were read
    : f k ( lin 3.0 3.3 t )
    ? > k 0.0 {
        ( word_in_c c p ( u8f ) `0` 190.0 0.0 390.0 ( scale3 ( c_red ) 1.25 ) k )
        ( word_in_c c p ( u6 ) `lines read` 52.0 0.0 462.0 ( scale3 ( c_red ) 0.8 ) ( lin 3.08 3.38 t ) )
    } {}
}

// ── one light, then many, then NURL ─────────────────────────────
: ~ s g_logo 0
: i LOGO_N 900000

// SAFETY: p comes from pen_new and is larger than the 1,002 pixels drawn.
// Made once, kept to the end.
raw @ logo_cloud * Pen p → *Cloud {
    ? == # i g_logo 0 {
        ( pen_id p ) ( pen_scale p 2.0 2.0 ) ( pen_move p 6.0 6.0 )
        ( logo_mark p )
        : *Cloud b # *Cloud ( nurl_alloc Z Cloud )
        : Cloud k ( cloud_from_pen p 1002 1002 130.0 LOGO_N 11 )
        = . b v . k v = . b n . k n
        = g_logo # s b
        ( pen_id p )
    } {}
    ^ # *Cloud g_logo
}
// Where agent k is at time t: orbits that tighten as the work begins.
// SAFETY: out holds four.
raw @ agent i k f t f t0 f t1 * f out → v {
    : f born + t0 * 1.1 ( rnd * k 3 )
    : f a + * 6.2832 ( rnd + 1 * k 3 ) * - t t0 + 0.7 * 1.5 ( rnd + 2 * k 7 )
    : f tilt * 3.1416 ( rnd + 5 * k 11 )
    : f grow ( ease_out / - t born 1.2 )
    : f close ( ramp - t1 1.3 t1 t )
    : f r * * grow + 170.0 * 300.0 ( rnd + 3 * k 13 ) ( mix 1.0 0.25 close )
    : f x * r ( float_cos a ) : f y * * r ( float_sin a ) ( float_cos tilt ) : f z * * r ( float_sin a ) ( float_sin tilt )
    : f yaw * 0.35 - t t0
    = . out 0 + * x ( float_cos yaw ) * z ( float_sin yaw )
    = . out 1 y
    = . out 2 - * z ( float_cos yaw ) * x ( float_sin yaw )
    = . out 3 ? < t born 0.0 ( sat * 3.0 - t born )
}

// SAFETY: c is W × H; splat leaves out what is off the picture.
raw @ dot3 Cv c f x f y f z Rgb k f a f yc → v {
    : f d + FOC z
    ( splat . c px W H + 540.0 / * FOC x d + yc / * FOC y d * a . k r * a . k g * a . k b )
}

// SAFETY: c and p are W × H and the fonts are loaded; o holds eight.
raw

simd @ name Cv c * Pen p f t i sub → v {
    ( cv_fill c ( c_bg ) )
    : f t0 ( cue `b1` 1 ) : f ta ( cue `b1` 5 ) : f tb ( cue `b1` 9 ) : f tn ( cue `b1` 17 )
    : *f o # *f ( nurl_alloc 64 )
    : Rgb te ( c_mint )
    : f yc 930.0
    : f born ( ramp 5.75 6.3 t )
    : f gone ( ramp - tn 0.5 tn t )
    // the first light
    ? & > born 0.0 < gone 1.0 {
        : f b * born - 1.0 gone
        : f pulse + 1.0 * 0.12 ( float_sin * t 7.0 )
        : ~ i k 0
        ~ < k 9000 {
            : f r * * 46.0 ( float_pow ( rnd k ) 3.0 ) pulse : f a * 6.2832 ( rnd + k 50000 )
            ( splat . c px W H + 540.0 * r ( float_cos a ) + yc * r ( float_sin a ) * b 0.05 * b 0.085 * b 0.08 )
            = k + k 1
        }
        ( disc p 540.0 yc * 9.0 pulse ) ( paint c p ( scale3 ( c_white ) 9.0 ) b )
        ( disc p 540.0 yc * 46.0 pulse ) ( glow c p te * 0.35 b 16.0 )
    } {}
    // the agents, their trails and what ties them to the first
    ? & > t - ta 0.2 < gone 1.0 {
        : i na 46
        : f fade - 1.0 gone
        : ~ i k 0
        ~ < k na {
            : ~ i h 0
            ~ < h 150 {
                ( agent k - t * # f h 0.0035 - ta 0.1 tn o )
                : f a * * * fade . o 3 ( sq - 1.0 / # f h 150.0 ) 0.9
                ? > a 0.0 { ( dot3 c . o 0 . o 1 . o 2 te a yc ) } {}
                = h + h 1
            }
            ( agent k t - ta 0.1 tn o )
            : f v * fade . o 3
            ? > v 0.0 {
                : f d + FOC . o 2 : f sx + 540.0 / * FOC . o 0 d : f sy + yc / * FOC . o 1 d
                : f sz / * FOC 7.0 d
                ( disc p sx sy sz ) ( paint c p ( scale3 ( c_white ) 4.0 ) v )
                ( disc p sx sy * 3.0 sz ) ( glow c p te * 0.4 v 7.0 )
                ( stroke p 540.0 yc sx sy 1.6 ) ( paint2 c p te te * 0.16 v T 0.0 0.0 )
            } {}
            = k + k 1
        }
    } {}
    ( nurl_free # s o )
    // the swarm becomes the mark
    ? > t - tn 1.9 { ( mark c p t tn yc sub ) } {}
}
// The mark made of light: it gathers until `tn`, and holds.
// SAFETY: as name. A grain is six floats, and j stays below their number.
raw

simd @ mark Cv c * Pen p f t f tn f yc i sub → v {
    : *f o # *f ( nurl_alloc 64 ) : f ta - ( cue `b1` 5 ) 0.1
    : *Cloud cl ( logo_cloud p )
    : *f32 v . cl v
    : i n . cl n
    : f after - t tn
    : f yaw + ( mix -1.9 -0.42 ( ease_out / - t - tn 1.5 2.2 ) ) * 0.24 ( fmax 0.0 after )
    : f pit ( mix 0.5 0.12 ( ease_out / - t - tn 1.5 2.0 ) )
    : f cy ( float_cos yaw ) : f sy ( float_sin yaw ) : f cp ( float_cos pit ) : f sp ( float_sin pit )
    : f k * 0.70 + 1.0 * 0.07 ( hit t tn 0.5 )
    : f flash ( hit t tn 0.35 )
    : f push * 26.0 flash
    : ~ i j 0
    ~ < j n {
        : *f32 q # *f32 + # i v * 24 j
        : f h0 ( rnd * j 3 ) : f h1 ( rnd + 1 * j 3 ) : f h2 ( rnd + 2 * j 3 )
        // each grain leaves in its own time and all are home on the beat
        : f s ( sat / - t - tn - 1.9 * 1.15 h0 - 1.9 * 1.15 h0 )
        : f e ? >= t tn 1.0 * * * s s s + 10.0 * s - * 6.0 s 15.0
        ? > s 0.0 {
            : f g - 1.0 e
            // it leaves the agent that carried it, and bends on the way
            : i ag # i * h1 46.0
            ? < e 1.0 { ( agent ag + - tn 1.9 * 1.15 h0 ta tn o ) } {}
            : f bow * 210.0 ( float_sin * 3.1416 e )
            : f wa + * 6.2832 ( rnd + ag 900 ) * 2.6 e
            : f jt * 34.0 * g - h2 0.5
            : f bx * k # f . q 0 : f by * k # f . q 1 : f bz * k # f . q 2
            : f nx # f . q 3 : f ny # f . q 4 : f nz # f . q 5
            : f px + bx * push * nx h1 : f py + by * push * ny h1 : f pz + bz * push * nz h1
            // turn the mark, not the shell
            : f x1 + * px cy * pz sy : f z1 - * pz cy * px sy
            : f y1 - * py cp * z1 sp : f z2 + * py sp * z1 cp
            : f mx + + * x1 e * g . o 0 + * bow ( float_cos wa ) jt
            : f my + + * y1 e * g . o 1 + * bow ( float_sin wa ) * 34.0 * g - ( rnd + j 77 ) 0.5
            : f mz + * z2 e * g . o 2
            // light from the upper left, towards the viewer
            : f lx1 + * nx cy * nz sy : f lz1 - * nz cy * nx sy
            : f ly1 - * ny cp * lz1 sp : f lz2 + * ny sp * lz1 cp
            : f dif ( fmax 0.0 + + * lx1 -0.50 * ly1 -0.62 * lz2 -0.60 )
            : f rim ( float_pow ( fmax 0.0 - 1.0 ( float_abs lz2 ) ) 2.0 )
            : f spc ( float_pow ( fmax 0.0 + + * lx1 -0.28 * ly1 -0.36 * lz2 -0.89 ) 26.0 )
            : f face ? > lz2 0.05 0.08 1.0
            : f swp ( float_exp * -14.0 ( sq - / + # f . q 0 * 0.6 # f . q 1 900.0 - * 1.5 after 0.35 ) )
            : f lum * face + + + 0.13 * 0.55 * swp ? < lz2 -0.5 1.0 0.0 * 1.05 dif + * 0.55 rim * 2.6 spc
            : f b * 0.21 ( mix 0.30 lum e )
            : f b2 * b + 1.0 * 3.0 flash
            : f w ( sat + * 0.35 spc * 0.5 flash )
            ( splat . c px W H + 540.0 / * FOC mx + FOC mz + yc / * FOC my + FOC mz
            * b2 ( mix 0.10 0.95 w ) * b2 ( mix 0.86 1.0 w ) * b2 ( mix 0.72 1.0 w ) )
        } {}
        = j + j 1
    }
    // the beat it lands on
    ? & > after 0.03 < after 0.8 {
        : f u / after 0.8
        : f r * 1150.0 ( ease_out u )
        ( disc p 540.0 yc r ) ( rrect_hole p - 540.0 - r 5.0 - yc - r 5.0 * 2.0 - r 5.0 * 2.0 - r 5.0 - r 5.0 )
        ( paint2 c p ( c_mint ) ( c_mint ) * 0.55 ( sq - 1.0 u ) T 0.0 ( mix 1.0 5.0 u ) )
    } {}
    ( nurl_free # s o )
}
