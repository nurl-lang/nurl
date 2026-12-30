// s_race.nu — a race in real time, then the whole table. The numbers are the
// project's published ones (bench.nu).

$ `kit.nu`
$ `bench.nu`

: f PY 4.832676  // seconds Python takes for `lcg`
: f NU 0.041038  // seconds NURL takes for the same program

// 4.832 as text: seconds with three decimals.
@ secs f x → s {
    : i ms # i ( float_floor + * x 1000.0 0.0001 )
    : i r % ms 1000
    : s pad ? < r 10 `00` ? < r 100 `0` ``
    ^ ( nurl_str_cat ( nurl_str_cat ( nurl_str_int / ms 1000 ) `.` ) ( nurl_str_cat pad ( nurl_str_int r ) ) )
}

// SAFETY: c and p are W × H.
raw @ __track Cv c * Pen p f y f w f k Rgb col f al → v {
    ( rrect p 0.0 y w 30.0 15.0 ) ( paint c p ( hex 0x15201F ) al )
    ? > k 0.0 {
        : f e ( fmax 30.0 * w k )
        ( rrect p 0.0 y e 30.0 15.0 ) ( glow c p col * 0.45 al 12.0 )
        ( rrect p 0.0 y e 30.0 15.0 ) ( paint2 c p ( scale3 col 0.5 ) ( scale3 col 1.5 ) al F 1.0 0.0 )
    } {}
}

// SAFETY: c and p are W × H, the fonts and the timeline are loaded.
raw @ race Cv c * Pen p f t i nf → v {
    : f e1 ( cue `e1` 0 ) : f pyw ( cue `e1` 5 ) : f go ( cue `e1` 6 ) : f nd ( cue `e2` 0 ) : f still ( cue `e2` 4 )
    : f e3 ( cue `e3` 0 ) : f inn ( cue `e3` 4 ) : f mat ( cue `e3` 11 ) : f bth ( cue `e3` 15 )
    ( cv_fill c ( c_bg ) )
    : f run - t go
    : f nk ( sat / run NU ) : f pk ( sat / run PY )
    : f don ( ramp + go NU + + go NU 0.1 t )
    : f up ( ease_io ( lin - e3 0.35 + e3 0.35 t ) )
    ( pen_id p ) ( disc p 540.0 1080.0 380.0 ) ( glow c p ( c_teal ) + 0.05 * 0.16 ( hit t + go NU 0.7 ) 190.0 )

    // speed: streaks on the road while anybody runs
    : f roll ( ramp - go 0.05 + go 0.2 t )
    ? & > roll 0.0 < up 1.0 {
        : ~ i k 0
        ~ < k 260 {
            : f z0 - * 2600.0 ( rnd * 3 k ) 0.0
            : f x * 1500.0 - ( rnd + 1 * 3 k ) 0.5
            : f y + 300.0 * 420.0 ( rnd + 2 * 3 k )
            : f ph + * run 2600.0 z0
            : f z - 2400.0 - ph * 2600.0 ( float_floor / ph 2600.0 )
            : f d1 + FOC z : f d2 + FOC - z 260.0
            ( stroke p + 540.0 / * FOC x d1 + 960.0 / * FOC y d1 + 540.0 / * FOC x d2 + 960.0 / * FOC y d2 2.2 )
            = k + k 1
        }
        ( paint2 c p ( c_teal ) ( c_mint ) * * 0.38 roll - 1.0 up T 0.0 0.0 )
    } {}

    // ── the two lanes ──
    : f in ( ease_out / - t - e1 0.45 0.6 )
    : f al * in - 1.0 up
    : f sl ( shake - t + go NU 16.0 3 )
    ? > al 0.0 {
        ( pose p 0.0 + + 60.0 sl * -260.0 up 0.0 ( mix 0.5 -0.10 in ) 0.05 0.0 1.0 )
        ( pen_move p -450.0 -330.0 )
        : f z0 ( text p ( u6 ) `one program, two languages, real time` 36.0 0.0 0.0 ) ( paint c p ( c_dim ) al )
        : f lp + 0.35 * 0.65 ( ramp - pyw 0.1 pyw t )
        : f z1 ( text p ( u8f ) `Python` 76.0 0.0 150.0 ) ( paint c p ( scale3 ( c_amber ) lp ) al )
        ( text_r p ( m8 ) ( secs * pk PY ) 92.0 852.0 150.0 ) ( paint c p ( scale3 ( c_white ) lp ) al )
        : f z2 ( text p ( u6 ) `s` 44.0 862.0 150.0 ) ( paint c p ( c_dim ) al )
        ( __track c p 186.0 900.0 pk ( c_amber ) al )
        : f z3 ( text p ( u8f ) `NURL` 76.0 0.0 392.0 ) ( paint c p ( scale3 ( c_mint ) + 0.6 * 0.7 don ) al )
        ( text_r p ( m8 ) ( secs * nk NU ) 92.0 852.0 392.0 ) ( paint c p ( mix3 ( c_white ) ( scale3 ( c_mint ) 1.5 ) don ) al )
        : f z4 ( text p ( u6 ) `s` 44.0 862.0 392.0 ) ( paint c p ( c_dim ) al )
        ( __track c p 428.0 900.0 nk ( c_mint ) al )
        // over before it began
        : f fl ( hit t + go NU 0.45 )
        ? & > run NU > fl 0.01 { ( rrect p 0.0 428.0 900.0 30.0 15.0 ) ( glow c p ( scale3 ( c_mint ) 3.0 ) * fl al 30.0 ) } {}
        : f dk ( lin nd + nd 0.2 t )
        ? > dk 0.0 {
            : f q ( ease_back dk )
            ( rrect p 262.0 * 1.0 330.0 196.0 74.0 37.0 ) ( paint c p ( scale3 ( c_mint ) 1.1 ) * al dk )
            ( text_c p ( u8f ) `DONE` * 50.0 ( fmax 0.1 q ) 360.0 385.0 ) ( paint c p ( c_bg ) * al dk )
        } {}
        : f sk ( lin - still 0.15 + still 0.15 t )
        ? > sk 0.0 {
            ( word_in_c c p ( u8f ) `118×` 210.0 450.0 690.0 ( scale3 ( c_white ) 1.1 ) * sk al )
            ( word_in_c c p ( u6 ) `faster on this benchmark (lcg)` 36.0 450.0 754.0 ( c_dim ) * sk al )
        } {}
    } {}

    // ── the table ──
    ? > up 0.0 {
        // Python is still at it, in the corner
        ( pose p 0.0 -365.0 0.0 0.0 0.0 0.0 1.0 ) ( pen_move p -460.0 0.0 )
        : f fin ( ramp + go PY + + go PY 0.12 t )
        : f fl ( hit t + go PY 0.6 )
        : s who ? > fin 0.5 `Python, finally` `Python, still running`
        : f z5 ( text p ( u6 ) who 32.0 0.0 0.0 ) ( paint c p ( mix3 ( c_amber ) ( scale3 ( c_amber ) 2.0 ) * fin fl ) * up 0.9 )
        ( text_r p ( m8 ) ( nurl_str_cat ( secs * pk PY ) ` s` ) 34.0 920.0 0.0 ) ( paint c p ( c_white ) * up 0.9 )
        ( rrect p 0.0 18.0 920.0 8.0 4.0 ) ( paint c p ( hex 0x1C2827 ) up )
        ( rrect p 0.0 18.0 * 920.0 pk 8.0 4.0 ) ( paint c p ( scale3 ( c_amber ) + 1.0 * 2.0 * fin fl ) up )

        ( pose p 0.0 ( mix 420.0 105.0 up ) 0.0 ( mix 0.4 0.0 up ) ( mix 0.5 0.0 up ) 0.0 1.0 )
        ( pen_move p -480.0 -400.0 )
        : f win ( ramp - mat 0.1 + mat 0.35 t )
        : ~ i k 0 : ~ i score 0
        ~ < k 25 {
            : f x * 194.0 # f % k 5 : f y * 152.0 # f / k 5
            : f at + e3 + 0.10 * 0.118 # f k
            : f q ( lin at + at 0.28 t )
            : f a ( b_nurl k ) : f b ( b_c k ) : f r ( b_rust k )
            : b ok <= a * 1.03 ( fmin b r )
            ? & ok > q 0.6 { = score + score 1 } {}
            ? > q 0.0 {
                : f e ( ease_out q )
                : f lit ? ok ( ramp 0.5 1.0 q ) 0.0
                ( rrect p x y 184.0 142.0 14.0 ) ( paint2 c p ( mix3 ( hex 0x141D1E ) ( hex 0x0F3C38 ) lit ) ( mix3 ( hex 0x0E1516 ) ( hex 0x0A2523 ) lit ) * e 0.97 T 1.0 0.0 )
                ( frame p x y 184.0 142.0 14.0 2.0 ) ( paint c p ( mix3 ( hex 0x2B3A3A ) ( scale3 ( c_mint ) + 0.9 * 0.8 win ) lit ) e )
                : s nm ( b_name k )
                : f fs ( fmin 21.0 / * 21.0 162.0 ( width ( u6 ) nm 21.0 ) )
                : f z ( text p ( u6 ) nm fs + x 12.0 + y 30.0 ) ( paint c p ( mix3 ( c_dim ) ( c_white ) lit ) e )
                : f mx ( fmax a ( fmax b r ) )
                ( __bar c p + x 12.0 + y 52.0 * * 158.0 / a mx e ( scale3 ( c_mint ) 1.2 ) e )
                ( __bar c p + x 12.0 + y 80.0 * * 158.0 / b mx e ( hex 0x7E8E8D ) e )
                ( __bar c p + x 12.0 + y 108.0 * * 158.0 / r mx e ( hex 0xB57A55 ) e )
            } {}
            = k + k 1
        }
        // the key
        ( pose p 0.0 540.0 0.0 0.0 0.0 0.0 1.0 )
        : f ky ( ramp e3 + e3 0.5 t )
        ( disc p -170.0 -8.0 9.0 ) ( paint c p ( scale3 ( c_mint ) 1.2 ) ky ) : f y1 ( text p ( u6 ) `NURL` 28.0 -150.0 2.0 ) ( paint c p ( c_white ) ky )
        ( disc p -30.0 -8.0 9.0 ) ( paint c p ( hex 0x7E8E8D ) ky ) : f y2 ( text p ( u6 ) `C` 28.0 -10.0 2.0 ) ( paint c p ( c_white ) ky )
        ( disc p 60.0 -8.0 9.0 ) ( paint c p ( hex 0xB57A55 ) ky ) : f y3 ( text p ( u6 ) `Rust` 28.0 80.0 2.0 ) ( paint c p ( c_white ) ky )
        ( text_c p ( u5 ) `shorter is faster` 24.0 0.0 38.0 ) ( paint c p ( c_dim ) ky )
        // the verdict, over the table
        ? > win 0.0 {
            : f z ( ease_back ( lin - mat 0.05 + mat 0.35 t ) )
            ( pose p 0.0 100.0 0.0 0.0 0.0 0.0 ( fmax 0.2 z ) )
            ( disc p 0.0 -40.0 250.0 ) ( paint2 c p ( c_bg ) ( c_bg ) * 0.9 win T 1.0 80.0 )
            ( text_c p ( u8f ) ( nurl_str_int score ) 330.0 0.0 40.0 ) ( paint2 c p ( scale3 ( c_white ) 1.15 ) ( scale3 ( c_mint ) 1.1 ) win T 1.0 0.0 )
            ( text_c p ( u8f ) `of 25` 76.0 0.0 128.0 ) ( paint c p ( c_white ) win )
        } {}
        : f nt ( ramp mat + mat 0.4 t )
        ( pose p 0.0 655.0 0.0 0.0 0.0 0.0 1.0 )
        ( text_c p ( u5 ) `“matches”: within 3% of the faster one. Medians, 30 Dec 2026,` 25.0 0.0 0.0 )
        ( text_c p ( u5 ) `NURL 0.107.1, clang 23, rustc 1.101, GitHub Actions` 25.0 0.0 34.0 )
        ( paint c p ( c_dim ) nt )
    } {}
}

// SAFETY: c and p are W × H.
raw @ __bar Cv c * Pen p f x f y f w Rgb col f al → v { ( rrect p x y ( fmax 6.0 w ) 16.0 5.0 ) ( paint c p col al ) }
