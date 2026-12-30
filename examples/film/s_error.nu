// s_error.nu — a mistake, and what the compiler does about it. The program,
// the message and the fix are the real ones: `nurl game.nu` prints them.

$ `kit.nu`
$ `s_cut.nu`

@ game_line i k b fixed → s {
    ^ ?? k {
        1 → `$ ·stdlib/core/vec.nu·`
        3 → `@ save sink ( Vec i ) scores → i {`
        4 → `    ^ ( vec_len [i] scores )`
        5 → `}`
        7 → `@ main → i {`
        8 → `    : ~ ( Vec i ) scores ( vec_new [i] )`
        9 → `    ( vec_push [i] scores 9001 )`
        10 → ? fixed `    : i saved ( save ( mem_dup scores ) )` `    : i saved ( save scores )`
        11 → `    ( nurl_println_int ( vec_at [i] scores 0 ) )`
        12 → `    ^ - saved 1`
        13 → `}`
        _ → ``
    }
}

: f CS 29.0
: f CX 74.0

@ row_y i k → f { ^ + 108.0 * 46.0 # f - k 1 }

@ col_x i k → f { ^ + CX * 17.4 # f k }

// SAFETY: c and p are W × H, the fonts and the timeline are loaded.
raw @ mistake Cv c * Pen p f t i nf → v {
    : f a0 ( cue `c1` 0 ) : f use ( cue `c1` 3 ) : f gave ( cue `c1` 7 ) : f old ( cue `c1` 9 ) : f hack ( cue `c1` 17 )
    : f no ( cue `c2` 0 ) : f wont ( cue `c2` 1 ) : f pts ( cue `c2` 5 ) : f spot ( cue `c2` 8 ) : f says ( cue `c2` 11 ) : f inst ( cue `c2` 15 )
    ? & > t - old 0.12 < t - no 0.12 { ( hacked c p t - old 0.12 hack ) ^ } {}
    ( cv_fill c ( c_bg ) )
    : f bad * ( ramp - old 0.2 + old 0.5 t ) - 1.0 ( ramp inst + inst 0.35 t )
    : f good ( ramp inst + inst 0.35 t )
    // a floor of light behind it all
    ( pen_id p ) ( disc p 540.0 980.0 420.0 )
    ( glow c p ( mix3 ( mix3 ( c_teal ) ( c_red ) bad ) ( c_mint ) good ) + 0.05 * 0.07 bad 190.0 )

    // the camera: over the code, down to the culprit, back to see both
    : ~ f fx 480.0 : ~ f fy 360.0 : ~ f k 0.90 : ~ f oy -20.0 : ~ f yaw -0.34 : ~ f pit 0.16 : ~ f rol -0.03
    = yaw ( to yaw -0.12 - a0 0.3 + a0 1.3 t )
    = fx ( to fx 520.0 - use 0.2 + use 0.6 t ) = fy ( to fy 520.0 - use 0.2 + use 0.6 t ) = k ( to k 1.12 - use 0.2 + use 0.6 t )
    = yaw ( to yaw 0.14 - gave 0.3 + gave 0.7 t )
    = fx ( to fx 480.0 - old 0.1 + old 0.8 t ) = fy ( to fy 380.0 - old 0.1 + old 0.8 t ) = k ( to k 0.94 - old 0.1 + old 0.8 t )
    = oy ( to oy -120.0 - no 0.25 + no 0.35 t ) = yaw ( to yaw -0.10 - no 0.25 + no 0.35 t ) = pit ( to pit 0.06 - no 0.25 + no 0.35 t ) = k ( to k 0.93 - no 0.25 + no 0.35 t )
    : f z1 ( ease_io ( lin pts - spot 0.05 t ) ) : f z2 ( ease_io ( lin - says 0.15 + says 0.45 t ) )
    : f zm * z1 - 1.0 z2
    = fx ( mix fx 720.0 zm ) = fy ( mix fy 566.0 zm ) = k ( mix k 1.62 zm ) = oy ( mix oy -60.0 zm ) = yaw ( mix yaw 0.10 zm )
    = rol ( to rol 0.0 pts spot t )
    : f slam + ( shake - t + wont 0.05 26.0 5 ) ( shake - t hack 14.0 9 )
    ( look p fx fy slam + oy * 0.6 slam 0.0 yaw pit rol k )
    : *f at # *f ( nurl_alloc 72 ) ( pen_save p at )

    : f in ( ease_out / - t - a0 0.35 0.7 )
    : Rgb edge ( mix3 ( mix3 ( c_teal ) ( c_red ) bad ) ( c_mint ) good )
    ( window c p 960.0 726.0 `game.nu` in edge + 0.5 * 1.3 + bad good )

    // the agent types it
    : ~ i typed # i * 330.0 ( lin - a0 0.25 + use 0.15 t )
    : ~ i r 1
    : f lfix ( lin + says 0.22 inst t )
    ~ <= r 13 {
        : s ln ( game_line r > lfix 0.98 )
        : i n ( cols ln )
        : f y ( row_y r )
        // the two lines the story is about
        : f hot ? == r 11 * bad - 1.0 good 0.0
        ? > hot 0.0 { ( rrect p 14.0 - y 33.0 932.0 45.0 8.0 ) ( paint c p ( c_red ) * 0.22 hot ) } {}
        ? & == r 10 > good 0.0 { ( rrect p 14.0 - y 33.0 932.0 45.0 8.0 ) ( paint c p ( c_mint ) * 0.20 good ) } {}
        ( text_r p ( m5 ) ( nurl_str_int r ) 22.0 52.0 y ) ( paint c p ( hex 0x3F5452 ) in )
        ? > typed 0 { ( code_line c p ln CS CX y typed 1.0 ) } {}
        ? & > typed 0 < typed n {
            ( rect p ( col_x typed ) - y 24.0 15.0 31.0 ) ( paint c p ( scale3 ( c_mint ) 1.6 ) 1.0 )
        } {}
        = typed - typed n
        = r + r 1
    }

    // the scores: a thing with one owner. It goes when it is given away.
    : f give ( ease_io ( lin - gave 0.1 + gave 0.5 t ) )
    : f show * ( ramp - use 0.1 + use 0.2 t ) - 1.0 ( ramp - no 0.3 no t )
    ? > show 0.0 {
        // empty places: where it was, and where it is asked for
        : f sx10 ( col_x 21 ) : f sx11 ( col_x 36 )
        : f y10 ( row_y 10 ) : f y11 ( row_y 11 )
        ( frame p - sx11 7.0 - y11 29.0 118.0 38.0 9.0 2.5 )
        ( paint c p ( mix3 ( c_mint ) ( scale3 ( c_red ) 1.6 ) give ) show )
        ? > give 0.02 { ( frame p - sx10 7.0 - y10 29.0 118.0 38.0 9.0 2.0 ) ( paint c p ( c_dim ) * * 0.7 give show ) } {}
        // the value itself leaves with `save`
        : f gx ( mix sx10 760.0 give ) : f gy ( mix y10 - y10 330.0 give )
        : f sc ( mix 1.0 0.7 give )
        : f va * show - 1.0 ( ramp + gave 0.25 + gave 0.75 t )
        ( rrect p - gx 9.0 - gy 33.0 * sc 124.0 * sc 44.0 11.0 ) ( glow c p ( c_mint ) * 0.55 va 9.0 )
        ( rrect p - gx 9.0 - gy 33.0 * sc 124.0 * sc 44.0 11.0 ) ( paint c p ( scale3 ( c_mint ) 1.5 ) va )
        : f z ( text p ( m8 ) `scores` * sc CS gx - gy 2.0 ) ( paint c p ( c_bg ) va )
    } {}

    // the exact spot: line 11, column 35
    : f mk ( ramp + pts 0.1 + pts 0.5 t )
    ? & > mk 0.0 < good 1.0 {
        : f x ( col_x 36 ) : f y ( row_y 11 )
        : f al * mk - 1.0 good
        ( rrect p - x 8.0 - y 31.0 * mk 120.0 42.0 8.0 ) ( glow c p ( c_red ) * 0.5 al 14.0 )
        ( frame p - x 8.0 - y 31.0 * mk 120.0 42.0 8.0 3.0 ) ( paint c p ( scale3 ( c_red ) 2.2 ) al )
    } {}

    // the fix flies from the message into line 10
    ? & > lfix 0.0 < lfix 1.0 {
        : f u ( ease_io lfix )
        ( pen_id p )
        : f px ( mix 330.0 592.0 u ) : f py - ( mix 1500.0 880.0 u ) * 120.0 ( float_sin * 3.1416 u )
        ( pen_move p px py ) ( pen_rot p * -0.10 ( float_sin * 3.1416 u ) ) ( pen_scale p ( mix 1.25 0.95 u ) ( mix 1.25 0.95 u ) )
        ( __chip c p 1.0 )
    } {}

    // ── the terminal ──
    : f up ( ease_out / - t - no 0.2 0.45 )
    ? > up 0.0 {
        : f away * zm 700.0
        ( pose p * 0.4 slam + + ( mix 1150.0 520.0 up ) away * 0.3 slam 0.0 ( mix 0.3 0.05 up ) -0.05 0.0 1.0 )
        ( pen_move p -480.0 -250.0 )
        ( window c p 960.0 520.0 `terminal` up ( mix3 ( c_red ) ( c_mint ) good ) 1.4 )
        : f z1t ( text p ( m5 ) `$ nurl game.nu` 32.0 44.0 116.0 ) ( paint c p ( c_white ) up )
        ? < good 0.5 {
            : f e1 - wont 0.05
            ( word_in c p ( m8 ) `game.nu:11:5: error:` 40.0 44.0 184.0 ( scale3 ( c_red ) 1.5 ) ( lin e1 + e1 0.15 t ) )
            : i sh # i * 150.0 ( lin e1 + e1 0.9 t )
            ( __say c p `'scores' is used after it was moved:` 240.0 sh )
            ( __say c p `at line 10 it was handed to 'save',` 288.0 - sh 36 )
            ( __say c p `which takes it over. … hand on a copy` 336.0 - sh 71 )
            ( __say c p `and keep the original:` 384.0 - sh 108 )
            ? & > sh 128 <= lfix 0.0 {
                : *f mm # *f ( nurl_alloc 72 ) ( pen_save p mm )
                ( pen_move p 236.0 446.0 )
                : f pulse ( ramp says + says 0.3 t )
                ( pen_scale p + 1.0 * 0.12 pulse + 1.0 * 0.12 pulse )
                ( __chip c p ( mix 0.35 1.0 pulse ) )
                ( pen_load p mm ) ( nurl_free # s mm )
            } {}
        } {
            ( word_in c p ( m8 ) `Done: game` 62.0 44.0 260.0 ( scale3 ( c_mint ) 1.6 ) ( lin + inst 0.1 + inst 0.3 t ) )
            ( word_in c p ( m5 ) `The mistake never ran.` 34.0 44.0 330.0 ( c_white ) ( lin + inst 0.2 + inst 0.45 t ) )
        }
    } {}
    ( nurl_free # s at )
    // the wrong turn: everything leans red and slips
    : f gl ( hit t hack 0.22 )
    ? & > bad 0.0 < t no {
        ( pen_id p ) ( rect p 0.0 0.0 1080.0 1920.0 ) ( paint2 c p ( scale3 ( c_red ) 0.0 ) ( scale3 ( c_red ) 0.35 ) * * 0.16 bad + 0.55 * 0.45 ( float_cos * t 21.0 ) T 0.0 0.0 )
    } {}
}

// SAFETY: as text_run: o stops at the text's zero, and never inside a
// character.
raw @ __say Cv c * Pen p s str f y i shown → v {
    ? <= shown 0 { ^ } {}
    : *u u # *u str
    : ~ i o 0 : ~ i n 0
    ~ & < n shown != . u o # u 0 { = o + o 1 ? != 128 & # i . u o 192 { = n + n 1 } {} }
    : f z ( text_run p ( m5 ) str 0 o 34.0 44.0 y 0.0 T )
    ( paint c p ( c_white ) 0.92 )
}

// SAFETY: as word_in.
raw @ __chip Cv c * Pen p f lit → v {
    ( rrect p -196.0 -38.0 392.0 60.0 14.0 ) ( glow c p ( c_mint ) * 0.35 lit 16.0 )
    ( rrect p -196.0 -38.0 392.0 60.0 14.0 ) ( paint c p ( mix3 ( hex 0x123B38 ) ( scale3 ( c_mint ) 1.35 ) lit ) 1.0 )
    ( text_c p ( m8 ) `( mem_dup scores )` 34.0 0.0 4.0 ) ( paint c p ( mix3 ( c_mint ) ( c_bg ) lit ) 1.0 )
}
