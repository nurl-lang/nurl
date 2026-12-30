// s_reveal.nu — what the film was hiding: the picture is this program's own
// source, and so is everything else in it.

$ `kit.nu`
$ `s_open.nu`

// ── the film's own frames, kept as it is made ───────────────────
: i TW 54
: i TH 96
: i MW 216
: i MH 384
: ~ i g_fs -1
: ~ i g_fm -1

@ keep_open → v {
    = g_fs # i ( open `cache/small.rgb` # i32 66 # i32 420 )
    = g_fm # i ( open `cache/mid.rgb` # i32 66 # i32 420 )
}

// SAFETY: o holds W × H pixels, d w × h, and k times w and h is no more than
// W and H.
raw @ __shrink * u o * u d i w i h i k → v {
    : ~ i y 0
    ~ < y h { : ~ i x 0 ~ < x w { : ~ i ch 0 ~ < ch 3 {
                : ~ i s 0 : ~ i a 0
                ~ < a 4 { : i yy + * y k / + * a k 1 4 : ~ i b 0
                    ~ < b 4 { = s + s & # i . o + * 3 + * yy W + * x k / + * b k 1 4 ch 255 = b + b 1 } = a + a 1 }
                = . d + * 3 + * y w x ch # u >> s 4
                = ch + ch 1 } = x + x 1 } = y + y 1 }
}

// SAFETY: out holds W × H pixels, and `a` the larger of the two copies.
raw @ keep * u out i n → v {
    ? < g_fs 0 { ^ } {}
    : *u a # *u ( nurl_alloc * 3 * MW MH )
    ( __shrink out a TW TH 20 ) : i z1 ( pwrite # i32 g_fs # s a * 3 * TW TH * n * 3 * TW TH )
    ( __shrink out a MW MH 5 ) : i z2 ( pwrite # i32 g_fm # s a * 3 * MW MH * n * 3 * MW MH )
    ( nurl_free # s a )
}

: ~ s g_unlut 0

// SAFETY: made once; k stays below 256.
raw @ unlut → *f32 {
    ? == # i g_unlut 0 { : *f32 l ( fbuf 256 ) : ~ i k 0 ~ < k 256 { = . l k # f32 ( srgb1 / # f k 255.0 ) = k + k 1 } = g_unlut # s l } {}
    ^ # *f32 g_unlut
}
// A kept frame, filling the canvas.
// SAFETY: c is W × H. m holds one picture, zero where the file ends early; x0
// + 1 and y0 + 1 are held in it.
raw

simd @ show_kept Cv c i n f k → v {
    : *u m # *u ( nurl_alloc * 3 * MW MH )
    ( nurl_memset # s m 0 * 3 * MW MH )
    : i z ( pread # i32 g_fm # s m * 3 * MW MH * n * 3 * MW MH )
    : *f32 l ( unlut ) : f32 kk # f32 k
    : ~ i y 0
    ~ < y H {
        : f sy ( fmax 0.0 - / # f y 5.0 0.4 ) : i y0 ( imin # i sy - MH 2 ) : f32 fy # f32 - sy # f y0
        : *f32 d # *f32 + # i . c px * 16 * y W
        : ~ i x 0
        ~ < x W {
            : f sx ( fmax 0.0 - / # f x 5.0 0.4 ) : i x0 ( imin # i sx - MW 2 ) : f32 fx # f32 - sx # f x0
            : i o * 3 + * y0 MW x0
            : ~ i ch 0
            ~ < ch 3 {
                : f32 a . l & # i . m + o ch 255 : f32 b . l & # i . m + + o 3 ch 255
                : f32 e . l & # i . m + + o * 3 MW ch 255 : f32 g . l & # i . m + + + o * 3 MW 3 ch 255
                : f32 u + a * - b a fx : f32 v + e * - g e fx
                = . d + << x 2 ch * kk + u * - v u fy
                = ch + ch 1
            }
            = x + x 1
        }
        = y + y 1
    }
    ( nurl_free # s m )
}

// ── back to the moment it slipped ───────────────────────────────
: i SLIP 792  // frame 13.2 s
// SAFETY: c, tmp and p are W × H and the fonts are loaded.
raw @ rewind Cv c Cv tmp * Pen p f t i nf → v {
    : f u ( ease_io ( lin 55.2 56.55 t ) )
    : i n # i ( mix 3285.0 # f SLIP u )
    // the frames run together, so that bright ones among dark ones do not flash
    ( cv_clear c )
    : f wide * 420.0 ( float_sin * 3.1416 u )
    : ~ i j 0
    ~ < j 9 {
        : i at + n # i * wide / - # f j 4.0 8.0
        ( show_kept tmp ( imax SLIP ( imin 3285 at ) ) 1.0 ) ( cv_add c tmp * 0.111 ( mix 0.85 0.42 ( float_sin * 3.1416 u ) ) )
        = j + j 1
    }
    ( tear c tmp + 0.25 * 0.6 ( float_sin * 3.1416 u ) / nf 2 )
    ( pen_id p )
    : ~ i k 0
    ~ < k 5 { : f y * 1920.0 - + * 0.2 # f k * t 1.7 ( float_floor + * 0.2 # f k * t 1.7 ) ( rect p 0.0 y 1080.0 26.0 ) = k + k 1 }
    ( paint2 c p ( c_white ) ( c_white ) 0.07 T 0.0 6.0 )
    // «
    = k 0
    ~ < k 2 { : f x + 452.0 * 88.0 # f k ( move_to p + x 80.0 900.0 ) ( line_to p x 960.0 ) ( line_to p + x 80.0 1020.0 ) ( shut p ) = k + k 1 }
    ( paint2 c p ( c_white ) ( c_white ) 0.9 T 1.0 0.0 )
    : i sc / n 60
    ( text_c p ( m8 ) ( nurl_str_cat ? < sc 10 `0:0` `0:` ( nurl_str_int sc ) ) 60.0 540.0 1110.0 ) ( paint c p ( c_white ) 0.9 )
}

// The picture as text one can fly into: `zoom` 1 is the whole frame, and the
// camera closes on column `fu`, row `fv`.
// SAFETY: c and p are W × H, the fonts and the grid are loaded, and row lies
// less than a grid below zero; mx and my are held in the picture.
raw @ text_picture Cv c * Pen p i row f zoom f fu f fv f lift f glowk → v {
    : *u m # *u ( nurl_alloc * 3 * MW MH )
    ( nurl_memset # s m 0 * 3 * MW MH )
    : i z ( pread # i32 g_fm # s m * 3 * MW MH * SLIP * 3 * MW MH )
    : *f32 l ( unlut ) : *u g # *u g_grid : *u cl # *u g_gcls
    : f cw * 16.0 zoom : f chh * 32.0 zoom
    : f x0 - 540.0 * fu cw : f y0 - 960.0 * fv chh
    : f size / cw 0.6
    : ~ i cy 0
    ~ < cy 60 {
        : f y + y0 * # f cy chh
        ? & > y - 0.0 chh < y 1920.0 {
            : ~ i cx 0
            ~ < cx 68 {
                : f x + x0 * # f cx cw
                ? & > x - 0.0 cw < x 1080.0 {
                    : i o + * % + + g_glines row cy g_glines GCOL cx
                    : i ch & # i . g o 255
                    ? > ch 32 {
                        : i mx ( imin - MW 1 # i * 3.2 + # f cx 0.5 ) : i my ( imin - MH 1 # i * 6.4 + # f cy 0.5 )
                        : i q * 3 + * my MW mx
                        : Rgb pic @ Rgb { # f . l & # i . m q 255 # f . l & # i . m + q 1 255 # f . l & # i . m + q 2 255 }
                        : f lum + + . pic r . pic g . pic b
                        : Rgb own ( class_rgb & # i . cl o 7 )
                        // from the picture's light to the text's own colours
                        : Rgb col ( mix3 ( mix3 ( scale3 pic 1.6 ) ( scale3 own 0.12 ) ( sat - 1.0 * 6.0 lum ) ) own lift )
                        : f zz ( glyph p ( m5 ) ? == ch 126 8594 ch size x + y * 0.76 chh )
                        ( paint c p col 1.0 )
                    } {}
                } {}
                = cx + cx 1
            }
        } {}
        = cy + cy 1
    }
    ( nurl_free # s m )
}
// The source line that holds `needle`.
// SAFETY: the grid is loaded, and needle is no longer than a row.
raw @ find_line s needle → i {
    : *u n # *u needle : i nl ( nurl_str_len needle ) : *u g # *u g_grid
    : ~ i r 0
    ~ < r g_glines {
        : ~ i k 0
        ~ & < k nl == . g + * r GCOL k . n k { = k + k 1 }
        ? == k nl { ^ r } {}
        = r + 1 r
    }
    ^ 0
}

// SAFETY: c and p are W × H; the fonts, the timeline and the grid are loaded.
raw @ inside Cv c * Pen p f t i nf → v {
    ( cv_fill c ( c_bg ) )
    : f cam ( cue `g2` 0 ) : f ed ( cue `g2` 4 ) : f you ( cue `g2` 7 ) : f prog ( cue `g2` 11 )
    : i row - ( find_line `// You are inside this program.` ) 30
    // a fall into one line; and, when it has been read, through it
    : f u ( ease_io ( lin - cam 0.35 + you 0.35 t ) )
    : f gone ( ease_in ( lin + prog 0.62 + prog 1.02 t ) )
    : f zoom * * ( float_exp * u 0.70 ) + 1.0 * 0.05 ( lin you + prog 0.6 t ) ( float_exp * 2.6 gone )
    ( text_picture c p row zoom ( mix 33.75 15.5 u ) ( mix 30.0 30.5 u ) ( ramp 0.30 0.95 u ) 0.0 )
    // and the line lights up
    : f lit ( ramp - you 0.05 + you 0.3 t )
    ? > lit 0.0 {
        ( pen_id p )
        : f chh * 32.0 zoom : f cw * 0.5 chh
        : s line `// You are inside this program.`
        : f x - 540.0 * 15.5 cw
        : f y + 960.0 * chh - 0.76 0.5
        ( rrect p - x * 0.5 cw - y * 0.86 chh * cw 32.0 * 1.2 chh * 0.3 cw ) ( paint c p ( c_bg ) lit )
        ( rrect p - x * 0.5 cw - y * 0.86 chh * cw 32.0 * 1.2 chh * 0.3 cw ) ( glow c p ( c_teal ) * 0.35 lit 14.0 )
        ( rrect p - x * 0.5 cw - y * 0.86 chh * cw 32.0 * 1.2 chh * 0.3 cw ) ( paint c p ( hex 0x0D3A36 ) lit )
        : f z ( text p ( m5 ) line / cw 0.6 x y ) ( paint c p ( scale3 ( c_mint ) 2.0 ) lit )
    } {}
}

// ── every frame ─────────────────────────────────────────────────
: i NF 4620
: i WC 90  // 90 × 52 frames of 9 × 16 make a square
: i WR 52
: ~ s g_wall 0

// SAFETY: made once; pread is given the room that is left.
raw @ wall_load → v {
    ? != # i g_wall 0 { ^ } {}
    : i sz * 3 * TW TH
    : *u a # *u ( nurl_alloc * NF sz ) ( nurl_memset # s a 0 * NF sz )
    : ~ i at 0
    ~ < at * NF sz { : i k ( pread # i32 g_fs # s + # i a at - * NF sz at at ) ? <= k 0 { = at * NF sz } { = at + at k } }
    = g_wall # s a
}

: ~ s g_mask 0
// Is this place of the wall inside the mark?
// SAFETY: p is W × H, larger than the mask. Made once.
raw @ mask_load * Pen p → v {
    ? != # i g_mask 0 { ^ } {}
    ( pen_id p ) ( pen_move p 3.0 1.7 ) ( pen_scale p 0.1718 0.0994 ) ( logo_mark p )
    : *f32 m ( fbuf * WC WR ) ( shut p ) ( _cover p m 0 0 WC WR ) ( pen_bounds p ) ( pen_id p )
    = g_mask # s m
}

// SAFETY: c and p are W × H. n is compared with NF before the wall and the
// mask are read, and lu and lv are below 1.
raw

simd @ every_frame Cv c * Pen p f t f t0 i nf → v {
    ( wall_load ) ( mask_load p )
    : *u a # *u g_wall : *f32 m # *f32 g_mask : *f32 l ( unlut )
    : f u ( ease_out / - t t0 0.95 )
    // the wall is WC × WR frames, each 9 × 16; it starts on one and falls back
    : f wd ( mix 26.0 930.0 u ) : f roll ( mix 0.35 -0.05 u ) : f yaw ( mix 0.55 -0.10 u )
    : f cr ( float_cos roll ) : f sr ( float_sin roll )
    : f cu ( mix 41.5 45.0 u ) : f cv ( mix 18.4 26.0 u )
    : f lit ( ramp 0.35 0.9 u )
    : i sz * 3 * TW TH
    : f px / wd 1080.0
    : i ss ? > px 0.5 2 2
    : ~ i y 0
    ~ < y H {
        : *f32 d # *f32 + # i . c px * 16 * y W
        : ~ i x 0
        ~ < x W {
            : ~ f r 0.0 : ~ f g 0.0 : ~ f b 0.0
            : ~ i s 0
            ~ < s 4 {
                : f sx * px - + # f x * 0.5 + 0.5 # f & s 1 540.0 : f sy * px - + # f y * 0.5 + 0.5 # f >> s 1 1030.0
                : f k / 1.0 + 1.0 * 0.0011 * yaw sx
                : f gx * k - * sx cr * sy sr : f gy * k + * sx sr * sy cr
                : f fu + cu / gx 9.6 : f fv + cv / gy 16.6
                ? & & > fu 0.0 < fu # f WC & > fv 0.0 < fv # f WR {
                    : i iu # i fu : i iv # i fv
                    : f lu * 1.0667 - fu # f iu : f lv * 1.0375 - fv # f iv
                    ? & < lu 1.0 < lv 1.0 {
                        : i n + * iv WC iu
                        ? < n NF {
                            : i o + * n sz * 3 + * # i * lv # f TH TW # i * lu # f TW
                            : f in # f . m n
                            : f q ( mix 1.0 + 0.10 * 2.1 in lit )
                            = r + r * q # f . l & # i . a o 255 = g + g * q + # f . l & # i . a + o 1 255 * * 0.10 in lit = b + b * q + # f . l & # i . a + o 2 255 * * 0.09 in lit
                        } {}
                    } {}
                } {}
                = s + s 1
            }
            : i o << x 2
            = . d o # f32 + 0.0021 * 0.25 r = . d + o 1 # f32 + 0.0027 * 0.25 g = . d + o 2 # f32 + 0.0036 * 0.25 b
            = x + x 1
        }
        = y + y 1
    }
}

// ── every letter ────────────────────────────────────────────────
// SAFETY: c and p are W × H and the fonts are loaded. The lists hold 512, and
// a g has fewer points.
raw @ every_letter Cv c * Pen p f t f t0 → v {
    ( cv_fill c ( c_bg ) )
    : *f xs # *f ( nurl_alloc 4096 ) : *f ys # *f ( nurl_alloc 4096 ) : *i kd # *i ( nurl_alloc 4096 )
    : *Font fo ( u8f )
    : f size 1050.0
    : f k ( ease_out / - t t0 0.5 )
    : f push + 1.0 * 0.10 ( lin t0 + t0 1.0 t )
    ( pose p 0.0 90.0 0.0 ( mix 0.7 -0.12 k ) 0.05 ( mix 0.12 0.0 k ) * push ( mix 1.5 1.0 k ) )
    // graph paper
    : ~ i q -12
    ~ <= q 12 { ( stroke p * 90.0 # f q -1000.0 * 90.0 # f q 1000.0 1.4 ) ( stroke p -1000.0 * 90.0 # f q 1000.0 * 90.0 # f q 1.4 ) = q + q 1 }
    ( paint c p ( scale3 ( c_teal ) 0.35 ) 0.5 )
    : i ch 103
    : f w * size ( adv fo ( gid fo ch ) )
    : f ox * -0.5 w : f oy 180.0
    : f z ( glyph p fo ch size ox oy ) ( paint2 c p ( scale3 ( c_teal ) 0.75 ) ( scale3 ( c_teal ) 0.28 ) ( ramp + t0 0.25 + t0 0.8 t ) T 1.0 0.0 )
    : i n ( glyph_points fo ch xs ys kd )
    // the outline, curve by curve, then what steers it
    : i shown # i * # f n ( ease_out / - t t0 0.6 )
    : ~ i j 0 : ~ i st 0
    ~ < j n {
        : i nx ? != 0 & . kd j 2 st + j 1
        ? & < j shown & != 0 & . kd j 1 F {} {}
        : f ax + ox * size . xs j : f ay - oy * size . ys j
        : f bx + ox * size . xs nx : f by - oy * size . ys nx
        ? < j shown { ( stroke p ax ay bx by 2.4 ) } {}
        ? != 0 & . kd j 2 { = st + j 1 } {}
        = j + j 1
    }
    ( paint c p ( c_amber ) 0.55 )
    = j 0
    ~ < j n { ? & < j shown == 0 & . kd j 1 { ( disc p + ox * size . xs j - oy * size . ys j 9.0 ) } {} = j + j 1 }
    ( paint c p ( scale3 ( c_amber ) 1.6 ) 1.0 )
    = j 0
    ~ < j n { ? & < j shown != 0 & . kd j 1 { : f x + ox * size . xs j : f y - oy * size . ys j ( rect p - x 10.0 - y 10.0 20.0 20.0 ) } {} = j + j 1 }
    ( paint c p ( scale3 ( c_mint ) 2.0 ) 1.0 )
    ( nurl_free # s xs ) ( nurl_free # s ys ) ( nurl_free # s kd )
}

// ── every note, and the voice ───────────────────────────────────
: Note { f t0 f d f pitch i kind }
: ~ s g_notes 0
: ~ i g_nnotes 0
: ~ s g_voice 0
: ~ i g_nvoice 0
: ~ s g_mix 0

// SAFETY: sound.nu wrote the files, 16 bytes a note and 4 a sample. Read
// once, kept to the end.
raw @ sound_load → v {
    ? != # i g_notes 0 { ^ } {}
    : *i n # *i ( nurl_alloc 8 )
    : *f32 a # *f32 ( slurp `cache/notes.f32` n ) = g_nnotes / . n 0 16 = g_notes # s a
    = g_voice # s ( slurp `cache/voice.f32` n ) = g_nvoice / . n 0 4
    = g_mix # s ( slurp `cache/mix.f32` n )
}

// SAFETY: c and p are W × H; j stays below the number of notes.
raw @ every_note Cv c * Pen p f t f t0 → v {
    ( sound_load )
    ( cv_fill c ( c_bg ) )
    : *f32 a # *f32 g_notes
    : f k ( ease_out / - t t0 0.5 )
    ( pose p 0.0 60.0 0.0 ( mix -0.9 -0.30 k ) ( mix 0.3 0.12 k ) 0.0 1.0 )
    : f sc 300.0
    : f from - t 1.9 : f to + t 2.6
    : ~ i q 0
    ~ < q 13 { ( stroke p -900.0 - 420.0 * 70.0 # f q 1100.0 - 420.0 * 70.0 # f q 1.4 ) = q + q 1 }
    ( paint c p ( scale3 ( c_teal ) 0.3 ) 0.6 )
    // the real score: every note this film's music plays around now
    : ~ i pass 0
    ~ < pass 4 {
        : ~ i j 0
        ~ < j g_nnotes {
            : f n0 # f . a * 4 j : f nd # f . a + 1 * 4 j : f np # f . a + 2 * 4 j : i kd # i . a + 3 * 4 j
            // the piece has a rest here; what is shown is its loudest minute, bar for bar
            : f s0 + n0 18.0
            ? & > + s0 nd from < s0 to {
                : f x * sc - s0 t : f y - 420.0 * 11.6 - np 28.0
                : b now & <= s0 t > + s0 ( fmax nd 0.12 ) t
                : i cls ? now 3 % kd 3
                ? == cls pass { ( rrect p x - y 5.0 ( fmax 12.0 - * sc nd 4.0 ) 10.0 4.0 ) } {}
            } {}
            = j + j 1
        }
        : Rgb col ?? pass { 0 → ( scale3 ( c_teal ) 0.9 ) 1 → ( c_violet ) 2 → ( c_amber ) _ → ( scale3 ( c_white ) 3.0 ) }
        ( paint c p col ? == pass 3 1.0 0.8 )
        = pass + pass 1
    }
    ( rect p -2.0 -480.0 4.0 960.0 ) ( paint c p ( scale3 ( c_white ) 1.6 ) 0.9 )
}

// SAFETY: c and p are W × H and the fonts are loaded; q is compared with the
// samples there are.
raw @ this_voice Cv c * Pen p f t f t0 → v {
    ( sound_load )
    ( cv_fill c ( c_bg ) )
    ( pen_id p )
    : *f32 v # *f32 g_voice
    : f in ( ramp - t0 0.35 t0 t )
    // the sound itself, 0.36 s of it, as a thread of light
    : i mid # i * t 48000.0
    : ~ i lay 0
    ~ < lay 3 {
        : ~ f px 0.0 : ~ f py 960.0
        : f amp ?? lay { 0 → 900.0 1 → 620.0 _ → 340.0 }
        : ~ i x 0
        ~ <= x 540 {
            : i at + mid * 32 - x 270
            : ~ f s 0.0 : ~ i j 0
            ~ < j 16 { : i q + at * 2 j ? & >= q 0 < q g_nvoice { = s + s # f . v q } {} = j + j 1 }
            : f env ( float_exp * -5.0 ( sq / - # f x 270.0 270.0 ) )
            : f nx * 2.0 # f x : f ny + 985.0 * * amp env / s 16.0
            ? > x 0 { ( stroke p px py nx ny ? == lay 0 5.0 2.2 ) } {}
            = px nx = py ny = x + x 1
        }
        ( paint2 c p ( scale3 ( c_mint ) ?? lay { 0 → 2.4 1 → 1.0 _ → 0.5 } ) ( scale3 ( c_mint ) ?? lay { 0 → 2.4 1 → 1.0 _ → 0.5 } ) * in ?? lay { 0 → 1.0 1 → 0.5 _ → 0.35 } T 0.0 0.0 )
        = lay + lay 1
    }
    : f q ( cue `g3` 7 )
    ( word_in_c c p ( u6 ) `ˈiːvən ðɪs vˈɔɪs` 58.0 540.0 1390.0 ( scale3 ( c_white ) 0.9 ) ( lin - t0 0.05 + t0 0.25 t ) )
    ( word_in_c c p ( u5 ) `sound by sound, computed by a NURL program` 32.0 540.0 1450.0 ( c_dim ) ( lin + t0 0.1 + t0 0.4 t ) )
}

// SAFETY: as word_in.
raw @ __tag Cv c * Pen p s str f t f t0 → v {
    ( pen_id p )
    ( word_in_c c p ( u6 ) str 36.0 540.0 1560.0 ( scale3 ( c_white ) 0.8 ) ( lin t0 + t0 0.3 t ) )
}

// SAFETY: c, tmp and p are W × H; the fonts, the timeline and the grid are
// loaded.
raw @ reveal Cv c Cv tmp * Pen p f t i nf → v {
    : f g2 - ( cue `g2` 0 ) 0.35
    : f e1 - ( cue `g3` 0 ) 0.10 : f e2 - ( cue `g3` 2 ) 0.10 : f e3 - ( cue `g3` 4 ) 0.10 : f e4 - ( cue `g3` 6 ) 0.30
    ? < t 55.2 { ( cv_fill c ( c_bg ) ) ^ } {}
    ? < t 56.55 { ( rewind c tmp p t nf ) ^ } {}
    ? < t e1 { ( inside c p t nf ) ^ } {}
    ? < t e2 { ( every_frame c p t e1 nf ) ( __tag c p `4,620 of them, each one computed` t + e1 0.2 ) ^ } {}
    ? < t e3 { ( every_letter c p t e2 ) ( __tag c p `drawn from the points in its font file` t + e2 0.2 ) ^ } {}
    ? < t e4 { ( every_note c p t e3 ) ( __tag c p `synthesised, sample by sample` t + e3 0.2 ) ^ } {}
    ( this_voice c p t + e4 0.30 )
}
