// s_runs.nu — three things NURL already runs. The Game Boy is not a clip: the
// emulator (examples/gameboy) is part of this program and plays the game here.

$ `kit.nu`
$ `gb.nu`

: ~ s g_gbv 0
: i GB_SHOTS 150
// The game's picture `n` of those the scene shows.
// SAFETY: made once, kept to the end; no more than the block holds is copied
// in, and n is held in it.
raw @ gb_shot i n → *u {
    ? == # i g_gbv 0 {
        : ~ ( Vec u ) v ( vec_new [u] ) : ~ ( Vec i ) sound ( vec_new [i] )
        : *u p # *u ( nurl_alloc * GB_SHOTS GB_PIX )
        ( nurl_memset # s p 0 * GB_SHOTS GB_PIX )
        ? ( gb_play GB_SHOTS v sound ) { ( nurl_memcpy # s p # s ( vec_data [u] v ) ( imin ( vec_len [u] v ) * GB_SHOTS GB_PIX ) ) } {}
        = g_gbv # s p
    } {}
    ^ # *u + # i g_gbv * GB_PIX ( imax 0 ( imin n - GB_SHOTS 1 ) )
}

@ lcd i s → Rgb { ^ ?? s { 0 → ( hex 0xC9F7E6 ) 1 → ( hex 0x4FC9AE ) 2 → ( hex 0x17786E ) _ → ( hex 0x06302F ) } }

// SAFETY: c and p are W × H; x and e stay in the screen's 160 columns.
raw @ gameboy Cv c * Pen p f t f t0 f t1 i nf → v {
    : *u fb ( gb_shot # i * - t t0 60.0 )
    : f in ( ease_out / - t - t0 0.1 0.55 ) : f out ( ease_in ( lin - t1 0.28 t1 t ) )
    : f yaw + ( mix 1.0 0.28 in ) + * -0.16 ( lin t0 t1 t ) * -1.1 out
    : f pit ( mix -0.7 0.26 in )
    : f k * 5.6 ( mix 0.7 1.0 in )
    : f al - 1.0 out
    ( pen_id p ) ( disc p 540.0 1010.0 400.0 ) ( glow c p ( c_teal ) * 0.16 al 180.0 )
    // the case it sits in
    ( pose p * 700.0 out 50.0 40.0 yaw pit -0.03 k ) ( pen_move p -80.0 -72.0 )
    ( rrect p -11.0 -11.0 182.0 166.0 9.0 ) ( paint2 c p ( hex 0x1A2B2B ) ( hex 0x0A1213 ) al T 1.0 0.0 )
    ( frame p -11.0 -11.0 182.0 166.0 9.0 0.7 ) ( paint c p ( scale3 ( c_teal ) 0.9 ) al )
    // each shade stands a step higher; a step is cut in thin slices
    : i steps 5
    : ~ i sl 0
    ~ <= sl * 3 steps {
        : i lv / + sl - steps 1 steps
        : b top == % sl steps 0
        : f z * -3.4 # f sl
        : ~ i s ? top lv lv
        // the plane at depth z, turned with the rest
        : f cy ( float_cos yaw ) : f sy ( float_sin yaw ) : f cp ( float_cos pit ) : f sp ( float_sin pit )
        : f ox * z * sy cp : f oy * z ( neg sp ) : f oz * z * cy cp
        ( pose p + ox * 700.0 out + 50.0 oy oz yaw pit -0.03 k ) ( pen_move p -80.0 -72.0 )
        : ~ i y 0
        ~ < y 144 {
            : ~ i x 0
            ~ < x 160 {
                // runs of one kind become one box
                ? >= & # i . fb + * y 160 x 3 lv {
                    : ~ i e + x 1
                    ~ & < e 160 >= & # i . fb + * y 160 ( imin e 159 ) 3 lv { = e + e 1 }
                    ( rect p + # f x 0.06 + # f y 0.06 - # f - e x 0.12 0.88 )
                    = x e
                } { = x + x 1 }
            }
            = y + y 1
        }
        : Rgb col ( lcd lv )
        ( paint c p ? top ( scale3 col 1.05 ) ( scale3 col 0.34 ) al )
        = sl + sl 1
    }
    ( pose p 0.0 560.0 0.0 0.0 0.0 0.0 1.0 )
    ( word_in_c c p ( u8f ) `a Game Boy emulator, inside this film` 40.0 0.0 0.0 ( c_white ) * al ( lin + t0 0.35 + t0 0.6 t ) )
    ( word_in_c c p ( u5 ) `Tobu Tobu Girl © Tangram Games` 28.0 0.0 46.0 ( c_dim ) * al ( lin + t0 0.45 + t0 0.7 t ) )
}

// ── a language model ────────────────────────────────────────────
: i LAYERS 24

// Cells of a layer sit in a ragged block, never in the same place twice.
@ __cell_x i l i k → f { ^ * 34.0 + - # f % k 12 5.5 * 0.7 - ( rnd + * l 180 + k 5000 ) 0.5 }

@ __cell_y i k → f { ^ * 38.0 + - # f / k 12 7.0 * 0.5 - ( rnd + k 9100 ) 0.5 }

// SAFETY: c and p are W × H and the fonts are loaded.
raw @ model Cv c * Pen p f t f t0 f t1 → v {
    : f in ( ease_out / - t - t0 0.12 0.5 ) : f out ( ease_in ( lin - t1 0.25 t1 t ) ) : f al * in - 1.0 out
    : f yaw + 0.80 * 0.34 - t t0 : f cy ( float_cos yaw ) : f sy ( float_sin yaw )
    ( pen_id p )
    // 24 sheets of cells, one for each layer of the model; a thought runs
    // through them, twice while we look
    : f u * 1.55 - t t0
    : f head - * 27.0 - u ( float_floor u ) 1.5
    : ~ i pass 0
    ~ < pass 4 {
        : ~ i l 0
        ~ < l LAYERS {
            : f act ( float_exp * -0.55 ( sq - # f l head ) )
            : ~ i k 0
            ~ < k 180 {
                : i s + * l 180 k
                : b on & > act 0.12 > ( rnd * s 3 ) - 1.0 * 0.62 act
                : f x ( __cell_x l k ) : f y ( __cell_y k ) : f z * 52.0 - # f l 11.5
                : f x1 + * x cy * z sy : f d + + FOC 60.0 - * z cy * x sy
                : f sx + 540.0 / * FOC x1 d : f sy2 + 850.0 / * FOC + y * 0.20 - * z cy * x sy d
                ? & == pass 0 & on < l 23 {
                    // what it passes on to the next layer
                    : i j % # i * 180.0 ( rnd + * s 3 # i * 9.0 u ) 180
                    : f xb ( __cell_x + l 1 j ) : f zb + z 52.0
                    : f x2 + * xb cy * zb sy : f db + + FOC 60.0 - * zb cy * xb sy
                    ( stroke p sx sy2 + 540.0 / * FOC x2 db + 850.0 / * FOC + ( __cell_y j ) * 0.20 - * zb cy * xb sy db 1.5 )
                } {}
                ? & == pass 1 ! on { ( disc p sx sy2 / * FOC 3.6 d ) } {}
                ? & == pass 2 on { ( disc p sx sy2 / * FOC 7.5 d ) } {}
                ? & == pass 3 on { ( disc p sx sy2 / * FOC 4.2 d ) } {}
                = k + k 1
            }
            = l + l 1
        }
        ?? pass {
            0 → ( paint2 c p ( c_mint ) ( c_mint ) * 0.50 al T 0.0 0.0 )
            1 → ( paint c p ( scale3 ( c_teal ) 0.62 ) * 0.9 al )
            2 → ( glow c p ( c_mint ) * 0.55 al 5.0 )
            _ → ( paint c p ( scale3 ( c_white ) 2.4 ) al )
        }
        = pass + pass 1
    }
    ( pose p 0.0 + 430.0 * 80.0 - 1.0 in 0.0 -0.06 0.04 0.0 1.0 ) ( pen_move p -470.0 -150.0 )
    ( window c p 940.0 320.0 `nurllama · Qwen2.5 0.5B` al ( c_teal ) 1.2 )
    : f z ( text p ( m5 ) `> What makes good software?` 33.0 40.0 118.0 ) ( paint c p ( c_mint ) al )
    : i sh # i * 100.0 ( lin + t0 0.2 + t0 1.45 t )
    ( __stream c p `Good software is one that is easy` 180.0 sh al ) ( __stream c p `to use, maintain, and extend. It is` 228.0 - sh 33 al ) ( __stream c p `also free of bugs and errors.` 276.0 - sh 68 al )
}

// SAFETY: as text_run; str is ASCII, so any byte ends a character.
raw @ __stream Cv c * Pen p s str f y i sh f al → v {
    ? <= sh 0 { ^ } {}
    : f z ( text_run p ( m5 ) str 0 ( imin sh ( nurl_str_len str ) ) 33.0 40.0 y 0.0 T ) ( paint c p ( c_white ) al )
}

// ── a computer with nothing on it ───────────────────────────────
// SAFETY: c and p are W × H, the fonts and the timeline are loaded.
raw @ bare Cv c * Pen p f t f t0 f t1 → v {
    : f wit ( cue `f1` 15 ) : f os ( cue `f1` 17 )
    : f on ( lin t0 + t0 0.22 t )
    // the tube shuts off: to a line, to a dot
    : f o1 ( ease_io ( lin t1 + t1 0.14 t ) ) : f o2 ( ease_io ( lin + t1 0.12 + t1 0.30 t ) )
    : f h * ( mix 0.012 1.0 ( ease_out ( lin + t0 0.05 + t0 0.25 t ) ) ) ( mix 1.0 0.006 o1 )
    : f w * ( ease_out on ) ( mix 1.0 0.005 o2 )
    : f hw * 450.0 w : f hh * 335.0 h
    ( pose p 0.0 60.0 0.0 * 0.10 ( float_sin * 1.3 - t t0 ) 0.03 0.0 1.0 )
    ( rrect p - 0.0 hw - 0.0 hh * 2.0 hw * 2.0 hh ( fmin 34.0 hh ) ) ( glow c p ( c_mint ) + 0.16 * 0.9 o1 40.0 )
    ( rrect p - 0.0 hw - 0.0 hh * 2.0 hw * 2.0 hh ( fmin 34.0 hh ) )
    ( paint2 c p ( mix3 ( hex 0x0B2A27 ) ( scale3 ( c_white ) 3.0 ) ( fmax o1 - 1.0 on ) ) ( mix3 ( hex 0x061614 ) ( scale3 ( c_white ) 3.0 ) ( fmax o1 - 1.0 on ) ) 1.0 T 1.0 0.0 )
    ? & > h 0.9 < o1 0.05 {
        : ~ f y -330.0
        ~ < y 330.0 { ( rect p -450.0 y 900.0 2.0 ) = y + y 6.0 }
        ( paint c p ( c_bg ) 0.35 )
        : f q - t + t0 0.22
        : Rgb g ( scale3 ( c_mint ) 1.25 )
        : f z ( text p ( m8 ) `boot.elf` 44.0 -405.0 -250.0 ) ( paint c p ( scale3 ( c_white ) 1.1 ) 1.0 )
        ( text_r p ( m8 ) `296 KB` 44.0 405.0 -250.0 ) ( paint c p ( c_amber ) 1.0 )
        : i sh # i * 62.0 q
        ( __tty c p `Hello from a computer` -170.0 sh g )
        ( __tty c p `with no operating system.` -118.0 - sh 21 g )
        ( __tty c p `[nurl-exit] 0` -50.0 - sh 62 ( scale3 ( c_dim ) 1.2 ) )
        // what is not there
        : ~ i k 0
        ~ < k 3 {
            : f at + wit * 0.17 # f k
            : f r ( lin at + at 0.2 t )
            ? > r 0.0 {
                : s nm ?? k { 0 → `Linux` 1 → `Windows` _ → `macOS` }
                : f x - * 290.0 # f k 290.0
                ( text_c p ( u8f ) nm 62.0 x 130.0 ) ( paint c p ( scale3 ( c_white ) 0.55 ) ( sat * 2.0 r ) )
                : f u ( ease_out ( lin + at 0.12 + at 0.32 t ) )
                : f hwd * 0.56 ( width ( u8f ) nm 62.0 )
                ? > u 0.0 { ( stroke p - x hwd 118.0 - + x * * 2.0 hwd u hwd - 118.0 * 16.0 u 7.0 ) ( paint c p ( scale3 ( c_red ) 1.8 ) 1.0 ) } {}
            } {}
            = k + k 1
        }
        ( word_in_c c p ( u6 ) `The program is the whole machine.` 36.0 0.0 240.0 ( c_white ) ( lin os + os 0.25 t ) )
    } {}
}

// SAFETY: as text_run; str is ASCII, so any byte ends a character.
raw @ __tty Cv c * Pen p s str f y i sh Rgb col → v {
    ? <= sh 0 { ^ } {}
    : f z ( text_run p ( m5 ) str 0 ( imin sh ( nurl_str_len str ) ) 40.0 -405.0 y 0.0 T ) ( paint c p col 1.0 )
}

// SAFETY: c and p are W × H, the fonts and the timeline are loaded.
raw @ runs Cv c * Pen p f t i nf → v {
    : f a ( cue `f1` 0 ) : f b - ( cue `f1` 6 ) 0.08 : f d - ( cue `f1` 10 ) 0.08
    ( cv_fill c ( c_bg ) )
    ? < t b { ( gameboy c p t - a 0.15 b nf ) ^ } {}
    ? < t d { ( model c p t b d ) ^ } {}
    ( bare c p t d 54.85 )
}
