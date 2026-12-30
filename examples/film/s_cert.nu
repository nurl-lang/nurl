// s_cert.nu — one command, and the program gets a certificate. The claims are
// the ones in life.cert/manifest.json, word for word.

$ `kit.nu`
$ `s_cut.nu`

// A ring of engraving, as on a banknote: one line that never repeats itself
// until it closes. `k` is how much of it is drawn.
// SAFETY: p comes from pen_new.
raw @ rosette * Pen p f x f y f r f a1 f n1 f a2 f n2 f ph f w f k i seg → v {
    : i n # i * k # f seg
    : ~ f px 0.0 : ~ f py 0.0
    : ~ i j 0
    ~ <= j n {
        : f th / * 6.283185307179586 # f j # f seg
        : f q + r + * a1 ( float_sin + * n1 th ph ) * a2 ( float_sin - * n2 th * 1.7 ph )
        : f nx + x * q ( float_cos th ) : f ny + y * q ( float_sin th )
        ? > j 0 { ( stroke p px py nx ny w ) } {}
        = px nx = py ny
        = j + j 1
    }
}

// SAFETY: p comes from pen_new.
raw @ braid * Pen p f x0 f y0 f x1 f y1 f amp f waves f ph f w f k → v {
    : f dx - x1 x0 : f dy - y1 y0 : f l ( float_sqrt + * dx dx * dy dy )
    : f nx / ( neg dy ) l : f ny / dx l
    : i seg # i / l 7.0 : i n # i * k # f seg
    : ~ f px x0 : ~ f py y0
    : ~ i j 0
    ~ <= j n {
        : f u / # f j # f seg
        : f q * amp ( float_sin + * * 6.283185307179586 waves u ph )
        : f ax + + x0 * dx u * nx q : f ay + + y0 * dy u * ny q
        ? > j 0 { ( stroke p px py ax ay w ) } {}
        = px ax = py ay = j + j 1
    }
}

: f DW 880.0
: f DH 1190.0
// What life.nu can never do, in the certificate's words.
@ never i k → s {
    ^ ?? k {
        0 → `open network connections`
        1 → `read files`
        2 → `create, write or remove files`
        3 → `start other programs`
        4 → `read the clock or sleep`
        _ → `read its command line`
    }
}

// SAFETY: c and p are W × H, the fonts and the timeline are loaded; m holds
// nine.
raw @ paper Cv c * Pen p f t f al → v {
    : f tc ( cue `d1` 11 )
    : f draw ( ease_io ( lin - tc 0.35 + tc 1.1 t ) )
    : f p1 + ( cue `d2` 3 ) 0.5 : f nv ( cue `d2` 5 ) : f li ( cue `d2` 12 ) : f go ( cue `d2` 20 ) : f rd ( cue `d3` 5 )
    ( rrect p 0.0 0.0 DW DH 18.0 ) ( paint2 c p ( hex 0x0D2422 ) ( hex 0x071514 ) al T 1.0 0.0 )
    // the engraving
    : Rgb ink ( scale3 ( c_teal ) 0.62 )
    : ~ i k 0
    ~ < k 14 {
        ( rosette p * 0.5 DW 610.0 + 150.0 * 9.0 # f k + 34.0 * 2.0 # f k 9.0 26.0 15.0 * 0.22 # f k 0.9 draw 720 )
        = k + k 1
    }
    ( paint c p ink * 0.40 al )
    = k 0
    ~ < k 7 {
        : f ph * 0.9 # f k
        ( braid p 34.0 34.0 - DW 34.0 34.0 13.0 26.0 ph 1.3 draw )
        ( braid p - DW 34.0 34.0 - DW 34.0 - DH 34.0 13.0 33.0 ph 1.3 draw )
        ( braid p - DW 34.0 - DH 34.0 34.0 - DH 34.0 13.0 26.0 ph 1.3 draw )
        ( braid p 34.0 - DH 34.0 34.0 34.0 13.0 33.0 ph 1.3 draw )
        = k + k 1
    }
    ( paint2 c p ( scale3 ( c_gold ) 0.85 ) ( scale3 ( c_teal ) 1.0 ) * 0.85 al T 1.0 0.0 )
    ( frame p 60.0 60.0 - DW 120.0 - DH 120.0 6.0 1.6 ) ( paint c p ( c_gold ) * * 0.6 draw al )

    : f a * al ( ramp - tc 0.1 + tc 0.3 t )
    : f xc * 0.5 DW
    // head
    : *f m # *f ( nurl_alloc 72 ) ( pen_save p m )
    ( pen_move p - xc 27.0 96.0 ) ( pen_scale p 0.110 0.110 ) ( logo_mark p ) ( pen_load p m )
    ( paint c p ( scale3 ( c_mint ) 1.2 ) a )
    : f lw ( text_run # *Pen 0 ( u6 ) `CERTIFICATE` 0 -1 27.0 0.0 0.0 0.34 F )
    : f z0 ( text_run p ( u6 ) `CERTIFICATE` 0 -1 27.0 - xc * 0.5 lw 196.0 0.34 T ) ( paint c p ( c_gold ) a )
    ( text_c p ( u8f ) `life.nu` 92.0 xc 284.0 ) ( paint2 c p ( c_white ) ( mix3 ( c_white ) ( c_mint ) 0.4 ) a T 1.0 0.0 )

    // claim 1
    : f focus1 * ( ramp - p1 0.2 + p1 0.2 t ) - 1.0 ( ramp - li 0.6 - li 0.2 t )
    : f focus2 ( ramp - li 0.4 li t )
    : f a1 * a - 1.0 * 0.55 * focus2 - 1.0 ( ramp - rd 0.6 rd t )
    ( __claim c p t `Memory safety` `It never reads or writes memory` `it does not own, on any run.` 372.0 p1 a1 focus1 )
    ( __claim c p t `No leaks` `Everything it allocates` `it has released when it ends.` 530.0 + p1 0.95 a1 * 0.5 focus1 )
    // claim 3
    : f a3 * a ( ramp - li 0.8 - li 0.2 t )
    ? > a3 0.0 {
        ( __head c p `What it never does` 688.0 a3 ( lin li + li 0.3 t ) focus2 )
        = k 0
        ~ < k 5 {
            : f y + 742.0 * 50.0 # f k
            : f in ( lin + li * 0.17 # f k + + li * 0.17 # f k 0.25 t )
            : f hot ? == k 0 * ( ramp - go 0.12 + go 0.05 t ) - 1.0 ( ramp + go 1.4 + go 1.8 t ) 0.0
            ? > hot 0.0 { ( rrect p 92.0 - y 36.0 - DW 184.0 50.0 10.0 ) ( paint c p ( scale3 ( c_mint ) 1.2 ) * hot 0.95 ) } {}
            : Rgb col ( mix3 ( c_white ) ( c_bg ) hot )
            ? > in 0.0 {
                // a cross that is struck, not typed
                : f u ( ease_out * in 1.4 )
                ( stroke p 108.0 - y 22.0 + 108.0 * 18.0 u + - y 22.0 * 18.0 u 4.0 ) ( stroke p 126.0 - y 22.0 - 126.0 * 18.0 u + - y 22.0 * 18.0 u 4.0 )
                ( paint c p ( mix3 ( scale3 ( c_red ) 1.4 ) ( c_bg ) hot ) a3 )
                : f z ( text p ( u6 ) ( never k ) 32.0 146.0 y ) ( paint c p col * a3 ( sat * 1.5 in ) )
            } {}
            = k + k 1
        }
    } {}
    // foot
    : f sx - DW 158.0 : f sy - DH 150.0
    : f sd ( ease_io ( lin - rd 0.5 + rd 0.4 t ) )
    ? > sd 0.0 {
        = k 0
        ~ < k 5 { ( rosette p sx sy + 44.0 * 7.0 # f k 6.0 18.0 3.0 11.0 * 0.5 # f k 1.4 sd 360 ) = k + k 1 }
        ( paint c p ( c_gold ) * al 0.95 )
        ( pen_save p m ) ( pen_move p - sx 22.0 - sy 22.0 ) ( pen_scale p 0.09 0.09 ) ( logo_mark p ) ( pen_load p m )
        ( paint c p ( scale3 ( c_gold ) 1.3 ) * al sd )
    } {}
    : f z3 ( text p ( u6 ) `Checked by the Lean 4 kernel` 28.0 100.0 - DH 142.0 ) ( paint c p ( c_white ) * a 0.8 )
    : f z4 ( text p ( u5 ) `not tested: proved` 28.0 100.0 - DH 104.0 ) ( paint c p ( c_gold ) * a 0.8 )
    ( nurl_free # s m )
}

// SAFETY: as word_in.
raw @ __head Cv c * Pen p s name f y f al f k f focus → v {
    : f z ( text p ( u8f ) name 34.0 100.0 y ) ( paint c p ( mix3 ( c_gold ) ( scale3 ( c_gold ) 1.35 ) focus ) al )
    ? > k 0.0 {
        : f u ( ease_back k )
        : f cx - DW 178.0 : f cy - y 12.0
        ( rrect p - cx * 78.0 u - cy * 23.0 u * 156.0 u * 46.0 u 23.0 )
        ( glow c p ( c_mint ) * * 0.35 al ( hit k 0.0 1.2 ) 14.0 )
        ( rrect p - cx * 78.0 u - cy * 23.0 u * 156.0 u * 46.0 u 23.0 ) ( paint c p ( scale3 ( c_mint ) 1.1 ) al )
        ( text_c p ( u8f ) `PROVED` * 28.0 ( fmax 0.05 u ) cx + cy 10.0 ) ( paint c p ( c_bg ) al )
    } {}
}

// SAFETY: as word_in.
raw @ __claim Cv c * Pen p f t s name s l1 s l2 f y f at f al f focus → v {
    ( __head c p name y al ( lin + at 0.05 + at 0.4 t ) focus )
    : f z ( text p ( u6 ) l1 34.0 100.0 + y 48.0 ) : f z2 ( text p ( u6 ) l2 34.0 100.0 + y 90.0 )
    ( paint c p ( mix3 ( scale3 ( c_white ) 0.75 ) ( scale3 ( c_white ) 1.05 ) focus ) al )
}

// ── Conway's Game of Life, the program being certified ──────────
: i LW 72
: i LH 96
: ~ s g_life 0

// SAFETY: gen is not negative. The field has 200 generations; neighbours wrap
// round.
raw @ __life i gen → *u {
    : i n * LW LH
    ? == # i g_life 0 {
        : *u a # *u ( nurl_alloc * n 200 )
        : ~ i k 0 ~ < k n { = . a k # u ? < ( rnd * 7 k ) 0.31 1 0 = k + k 1 }
        : ~ i g 1
        ~ < g 200 {
            : *u o # *u + # i a * n - g 1 : *u d # *u + # i a * n g
            : ~ i y 0
            ~ < y LH { : ~ i x 0 ~ < x LW {
                    : ~ i s 0 : ~ i dy -1
                    ~ <= dy 1 { : ~ i dx -1 ~ <= dx 1 {
                            ? | != dx 0 != dy 0 { = s + s # i . o + * % + + y dy LH LH LW % + + x dx LW LW } {}
                            = dx + dx 1 } = dy + dy 1 }
                    = . d + * y LW x # u ? | == s 3 & == s 2 == # i . o + * y LW x 1 1 0
                    = x + x 1 } = y + y 1 }
            = g + g 1
        }
        = g_life # s a
    } {}
    ^ # *u + # i g_life * n ( imin gen 199 )
}

// SAFETY: c and p are W × H; both generations are below 200.
raw @ life_floor Cv c * Pen p f t f al → v {
    : i gen # i * t 12.0
    : *u a ( __life % gen 198 ) : *u b ( __life + % gen 198 1 )
    : f u - * t 12.0 # f gen
    : ~ i y 0
    ~ < y LH { : ~ i x 0 ~ < x LW {
            : f v ( mix # f # i . a + * y LW x # f # i . b + * y LW x u )
            ? > v 0.02 { : f q * 9.0 v ( rect p - * 24.0 # f x q - * 24.0 # f y q * 2.0 q * 2.0 q ) } {}
            = x + x 1 } = y + y 1 }
    ( paint c p ( scale3 ( c_teal ) 0.9 ) al )
}

// SAFETY: c and p are W × H; the fonts, the timeline and the grid are loaded.
raw @ certificate Cv c * Pen p f t i nf → v {
    : f a0 ( cue `d1` 0 ) : f one ( cue `d1` 4 ) : f gets ( cue `d1` 9 ) : f tc ( cue `d1` 11 )
    : f p1 ( cue `d2` 0 ) : f li ( cue `d2` 11 ) : f go ( cue `d2` 19 ) : f dn ( cue `d3` 0 ) : f rd ( cue `d3` 5 )
    : f tz ( cue `d2` 0 ) : f tq ( cue `d2` 3 )
    ? & > t - tz 0.05 < t + tq 0.42 { ( theorems c p t - tz 0.05 + tq 0.42 ) ^ } {}
    ( cv_fill c ( c_bg ) )
    // the program runs behind everything
    ( pose p 0.0 300.0 900.0 0.0 -1.02 0.0 1.75 ) ( pen_move p * -12.0 # f LW + * -12.0 # f LH * 14.0 - t a0 )
    ( life_floor c p t * 0.30 ( ramp - a0 0.3 + a0 0.6 t ) )
    ( defocus c ( mix 0.5 1.7 ( ramp gets tc t ) ) )

    // the command
    : f in ( ease_out / - t - a0 0.25 0.5 )
    : f bk ( ease_io ( lin - tc 0.5 + tc 0.35 t ) )
    ? < bk 1.0 {
        ( look p 480.0 210.0 0.0 + ( mix 220.0 20.0 in ) * 520.0 bk * 500.0 bk ( mix 0.4 -0.10 in ) * 0.3 bk 0.0 1.0 )
        ( window c p 960.0 430.0 `terminal` * in - 1.0 bk ( c_teal ) 1.2 )
        : s cmd `$ nurl --certify life.nu life`
        : i sh # i * 31.0 ( lin - one 0.35 + one 0.45 t )
        : f z ( text_run p ( m5 ) cmd 0 ( imax 2 ( imin sh ( nurl_str_len cmd ) ) ) 46.0 48.0 140.0 0.0 T ) ( paint c p ( c_white ) * in - 1.0 bk )
        ? & < sh 30 > sh 0 { ( rect p + 48.0 * 27.6 # f ( imax 2 sh ) 104.0 22.0 44.0 ) ( paint c p ( scale3 ( c_mint ) 1.5 ) in ) } {}
        : f o1 + one 0.6
        ( word_in c p ( m8 ) `accepted` 40.0 48.0 214.0 ( scale3 ( c_mint ) 1.4 ) * ( lin o1 + o1 0.2 t ) - 1.0 bk )
        ( word_in c p ( m5 ) `  M.safe  proved` 38.0 48.0 268.0 ( c_white ) * ( lin + o1 0.12 + o1 0.32 t ) - 1.0 bk )
        ( word_in c p ( m5 ) `  M.leak  proved` 38.0 48.0 318.0 ( c_white ) * ( lin + o1 0.24 + o1 0.44 t ) - 1.0 bk )
        ( word_in c p ( m5 ) `  N.cap   proved` 38.0 48.0 368.0 ( c_white ) * ( lin + o1 0.36 + o1 0.56 t ) - 1.0 bk )
    } {}

    // code nobody has to read any more
    : f cd ( ramp - dn 0.35 + dn 0.25 t )
    ? > cd 0.0 {
        : f fall ( ease_in ( lin - rd 0.35 + rd 0.35 t ) )
        : *Pen q p
        ( pose q ( mix -900.0 -250.0 ( ease_out cd ) ) + 40.0 * 1500.0 fall * 420.0 fall 0.62 0.0 * -0.35 fall 1.0 )
        ( pen_move q -420.0 -560.0 )
        : ~ i r 0
        ~ < r 26 {
            ( code_line c p ( __src_line + 610 r ) 25.0 0.0 * 44.0 # f r 60 * * 0.75 cd - 1.0 fall )
            = r + r 1
        }
    } {}

    // the document
    : f u ( lin - tc 0.42 + tc 0.35 t )
    ? > u 0.0 {
        : f e ( ease_out u )
        : ~ f yaw ( mix 1.5 -0.13 e ) : ~ f k ( mix 0.55 0.93 e ) : ~ f fx 440.0 : ~ f fy 595.0 : ~ f oy 130.0 : ~ f ox 0.0 : ~ f pit ( mix -0.4 0.05 e )
        = yaw + yaw * 0.05 ( float_sin * - t tc 0.9 )
        // in on the first claims, down to the list, back out
        = k ( to k 1.10 - p1 0.05 + p1 0.8 t ) = fy ( to fy 440.0 - p1 0.05 + p1 0.8 t ) = yaw ( to yaw 0.06 - p1 0.05 + p1 0.8 t )
        = fy ( to fy 800.0 - li 0.35 + li 0.45 t ) = yaw ( to yaw -0.06 - li 0.35 + li 0.45 t )
        = k ( to k 0.72 - dn 0.4 + dn 0.3 t ) = fy ( to fy 595.0 - dn 0.4 + dn 0.3 t ) = ox ( to ox 215.0 - dn 0.4 + dn 0.3 t ) = yaw ( to yaw -0.38 - dn 0.4 + dn 0.3 t )
        = k ( to k 0.83 - rd 0.3 + rd 0.35 t ) = oy ( to oy 62.0 - rd 0.3 + rd 0.35 t ) = ox ( to ox 0.0 - rd 0.3 + rd 0.35 t ) = yaw ( to yaw 0.0 - rd 0.3 + rd 0.35 t ) = pit ( to pit 0.0 - rd 0.3 + rd 0.35 t )
        ( look p fx fy ox oy 0.0 yaw pit 0.0 k )
        ( rrect p 0.0 0.0 DW DH 18.0 ) ( glow c p ( c_teal ) + 0.10 * 0.25 + ( hit t tc 0.5 ) ( hit t + rd 0.05 0.8 ) 44.0 )
        ( paper c p t ( sat * 2.0 u ) )
        // light runs across the paper as it turns
        : f gx * 1500.0 - ( lin - tc 0.2 + tc 0.9 t ) 0.3
        ( __gleam c p gx * 0.10 ( hit t tc 0.7 ) )
        : f g2 * 1500.0 - ( lin rd + rd 1.0 t ) 0.3
        ? > t rd { ( __gleam c p g2 0.10 ) } {}
    } {}
    : f th ( lin + rd 0.55 + rd 0.9 t )
    ? > th 0.0 {
        ( pen_id p )
        ( word_in_c c p ( u6 ) `Every claim is marked:` 38.0 540.0 1590.0 ( scale3 ( c_white ) 0.75 ) th )
        ( word_in_c c p ( u8f ) `proved, assumed or open` 46.0 540.0 1648.0 ( scale3 ( c_mint ) 1.1 ) ( lin + rd 0.65 + rd 1.0 t ) )
    } {}
}

// SAFETY: c and p are W × H.
raw @ __gleam Cv c * Pen p f x f al → v {
    : f a ( clamp - x 160.0 0.0 DW ) : f b ( clamp x 0.0 DW ) : f a2 ( clamp - x 360.0 0.0 DW ) : f b2 ( clamp - x 200.0 0.0 DW )
    ? > b a2 { ( move_to p a 0.0 ) ( line_to p b 0.0 ) ( line_to p b2 DH ) ( line_to p a2 DH ) ( shut p ) ( paint2 c p ( c_white ) ( c_white ) al T 0.0 18.0 ) } {}
}
// Line r of the wall of code, as text.
// SAFETY: the grid is loaded and has row r. A character takes three bytes at
// most, and the zero has its place.
raw @ __src_line i r → s {
    : *u g # *u g_grid
    : *u o # *u ( nurl_alloc * 3 + GCOL 1 )
    : ~ i k 0 : ~ i n 0
    ~ < k GCOL { : u ch . g + * r GCOL k ? == ch # u 126 { = . o n # u 226 = . o + n 1 # u 134 = . o + n 2 # u 146 = n + n 3 } { = . o n ch = n + n 1 } = k + k 1 }
    ~ & > n 0 == . o - n 1 # u 32 { = n - n 1 }
    = . o n # u 0
    ^ # s o
}
