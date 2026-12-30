// kit.nu — what the scenes share: the clock and its cues, the camera, text on
// planes in space, captions, code in colour, walls of code, and clouds of
// particles.

$ `gfx.nu`
$ `font.nu`
$ `stdlib/core/string.nu`

: i W 1080
: i H 1920
: f FOC 1700.0

: ~ s g_u5 0
: ~ s g_u6 0
: ~ s g_u8 0
: ~ s g_m5 0
: ~ s g_m8 0

// SAFETY: main has loaded the fonts.
raw @ u5 → *Font { ^ # *Font g_u5 }

// SAFETY: main has loaded the fonts.
raw @ u6 → *Font { ^ # *Font g_u6 }

// SAFETY: main has loaded the fonts.
raw @ u8f → *Font { ^ # *Font g_u8 }

// SAFETY: main has loaded the fonts.
raw @ m5 → *Font { ^ # *Font g_m5 }

// SAFETY: main has loaded the fonts.
raw @ m8 → *Font { ^ # *Font g_m8 }

@ c_bg → Rgb { ^ @ Rgb { 0.0021 0.0027 0.0036 } }

@ c_teal → Rgb { ^ ( hex 0x14B8A6 ) }

@ c_mint → Rgb { ^ ( hex 0x2DE2CD ) }

@ c_white → Rgb { ^ ( hex 0xF4F8F7 ) }

@ c_dim → Rgb { ^ ( hex 0x7F918F ) }

@ c_red → Rgb { ^ ( hex 0xFF5257 ) }

@ c_amber → Rgb { ^ ( hex 0xFFC45E ) }

@ c_gold → Rgb { ^ ( hex 0xE9C987 ) }

@ c_blue → Rgb { ^ ( hex 0x86D0FF ) }

@ c_violet → Rgb { ^ ( hex 0xB9A3FF ) }

@ same s a s b → b { ^ != 0 ( nurl_str_eq a b ) }

// ── the clock: every spoken word, with its time ─────────────────
: Word { f t0 f t1 s line i idx s txt b first }
: i WORDS 400
: ~ s g_words 0
: ~ i g_nwords 0

// SAFETY: timeline_load has run; g_nwords of them are there.
raw @ words → *Word { ^ # *Word g_words }

// SAFETY: the file is the film's own timeline.txt: six fields in a word's
// line. No more than WORDS are kept, and f has room for eight fields.
raw @ timeline_load s path → v {
    : *i n # *i ( nurl_alloc 8 )
    : *u d ( slurp path n )
    : *Word w # *Word ( nurl_alloc * WORDS Z Word )
    : ~ i k 0 : ~ i o 0 : i len . n 0
    ~ & < o len < k WORDS {
        : *i f # *i ( nurl_alloc 64 )
        : ~ i nf 0 : ~ i st o
        ~ & < o len != . d o # u 10 {
            ? & == . d o # u 32 < nf 5 { = . d o # u 0 = . f nf st = nf + nf 1 = st + o 1 } {}
            = o + o 1
        }
        = . f nf st = . d o # u 0 = o + o 1
        ? | == . d . f 0 # u 87 == . d . f 0 # u 88 {
            : *Word q # *Word + # i w * k Z Word
            = . q t0 ( num # s + # i d . f 1 ) = . q t1 ( num # s + # i d . f 2 )
            = . q line # s + # i d . f 3 = . q idx # i ( num # s + # i d . f 4 )
            = . q txt # s + # i d . f 5 = . q first == . d . f 0 # u 88
            = k + k 1
        } {}
        ( nurl_free # s f )
    }
    = g_words # s w = g_nwords k
}

@ num s t → f { ^ ?? ( float_parse t ) { T v → v F e → 0.0 } }
// When the voice starts word `k` of a line.
// SAFETY: timeline_load has run; j stays below g_nwords.
raw @ cue s line i k → f {
    : ~ i j 0
    ~ < j g_nwords {
        : *Word q # *Word + # i ( words ) * j Z Word
        ? & == . q idx k ( same . q line line ) { ^ . q t0 } {}
        = j + j 1
    }
    ( nurl_eprint `no cue ` ) ( nurl_eprintln line ) ( nurl_exit 1 ) ^ 0.0
}

// ── the camera ──────────────────────────────────────────────────
// Puts the pen on a plane in space: its middle at (x, y, z) from the centre
// of the frame (z away from the viewer), turned by yaw, pitch and roll, and
// drawn at scale `k`.
// SAFETY: p comes from pen_new: m holds nine.
raw @ pose * Pen p f x f y f z f yaw f pitch f roll f k → v {
    : f cy ( float_cos yaw ) : f sy ( float_sin yaw )
    : f cp ( float_cos pitch ) : f sp ( float_sin pitch )
    : f cr ( float_cos roll ) : f sr ( float_sin roll )
    // R = Ry · Rx · Rz, its first two columns
    : f r00 + * cy cr * * sy sp sr : f r01 + * cy ( neg sr ) * * sy sp cr
    : f r10 * cp sr : f r11 * cp cr
    : f r20 + * ( neg sy ) cr * * cy sp sr : f r21 + * sy sr * * cy sp cr
    : f d + FOC z : f q / k d
    : *f m . p m
    = . m 0 * q + * FOC r00 * 540.0 r20 = . m 1 * q + * FOC r01 * 540.0 r21 = . m 2 + 540.0 / * FOC x d
    = . m 3 * q + * FOC r10 * 960.0 r20 = . m 4 * q + * FOC r11 * 960.0 r21 = . m 5 + 960.0 / * FOC y d
    = . m 6 * q r20 = . m 7 * q r21 = . m 8 1.0
}
// A shake that dies out: `a` pixels at time 0.
@ shake f t f a i seed → f { ^ ? < t 0.0 0.0 * * a ( float_exp * t -7.0 ) ( noise1 seed * t 28.0 ) }

// ── text that arrives ───────────────────────────────────────────
// A word out of a blur: k 0 absent … 1 there.
// SAFETY: as paint2 and text_run.
raw @ word_in Cv c * Pen p * Font f s str f size f x f y Rgb col f k → v {
    ? <= k 0.0 { ^ } {}
    : f e ( ease_out k )
    : f z ( text p f str size x + y * * 0.22 size - 1.0 e )
    ( paint2 c p col col ( sat * k 1.6 ) T 1.0 * 9.0 - 1.0 e )
}

// SAFETY: as word_in.
raw @ word_in_c Cv c * Pen p * Font f s str f size f x f y Rgb col f k → v {
    ( word_in c p f str size - x * 0.5 ( width f str size ) y col k )
}

// ── captions ────────────────────────────────────────────────────
@ __ends s w → b {
    : i n ( nurl_str_len w )
    ? == n 0 { ^ T } {}
    : i c ( nurl_str_get w - n 1 )
    ^ | | == c 46 == c 63 | == c 33 | == c 58 == c 44
}

@ __strong s w → b {
    ^ | | ( same w `NURL.` ) ( same w `NURL` ) | | ( same w `NURL:` ) ( same w `certificate.` ) | | ( same w `proof` ) ( same w `prove` ) | ( same w `it.x` ) ( same w `hiding` )
}
// Covers what the pen holds from the top down, thinning to nothing.
// SAFETY: c is W × H, and rows 290 to 579 lie in it.
raw @ __fade Cv c * Pen p Rgb k f al → v {
    : ~ i y 290
    ~ < y 580 {
        : f u - 1.0 / # f - y 290 290.0
        : f32 a # f32 - 1.0 * al * * u u - 3.0 * 2.0 u
        : f32 b # f32 * . k g - 1.0 # f a
        : *f32 d # *f32 + # i . c px * 16 * y W
        : ~ i x 0
        ~ < x * 4 W { = . d x + * . d x a b = x + x 1 }
        = y + y 1
    }
}
// The phrase being said, a word at a time, at most two lines, above the scene.
// SAFETY: as word_in, after timeline_load; every word's number is held below
// g_nwords.
raw @ captions Cv c * Pen p f t f ybase f al f scrim → v {
    ( pen_id p )
    // the scene steps back behind the words
    ? > scrim 0.0 {
        ( rect p -10.0 -10.0 1100.0 300.0 ) ( paint c p ( c_bg ) scrim )
        ( __fade c p ( c_bg ) scrim )
    } {}
    : f size 78.0
    : ~ i j 0
    : ~ i a -1
    // the last word that has begun
    ~ < j g_nwords { : *Word q # *Word + # i ( words ) * j Z Word ? <= . q t0 + t 0.05 { = a j } {} = j + j 1 }
    ? < a 0 { ^ } {}
    // back to the start of its phrase, and on to the end
    : ~ i st a
    ~ & > st 0 ! . # *Word + # i ( words ) * st Z Word first { = st - st 1 }
    : ~ i en + a 1
    ~ & < en g_nwords ! . # *Word + # i ( words ) * ( imin en - g_nwords 1 ) Z Word first { = en + en 1 }
    // gone a moment after its last word, unless the next phrase takes over
    : *Word ql # *Word + # i ( words ) * - en 1 Z Word
    : f out ( ramp + . ql t1 0.55 + . ql t1 0.8 t )
    : f vis * al - 1.0 out
    ? <= vis 0.0 { ^ } {}
    // lay out: one line, or two of similar width
    : f sp * size 0.25
    : ~ f total 0.0
    = j st
    ~ < j en { : *Word q # *Word + # i ( words ) * j Z Word = total + + total sp ( width ( u8f ) . q txt size ) = j + j 1 }
    = total - total sp
    : ~ i br en
    ? > total 830.0 {
        : ~ f best 1.0e9 : ~ f run 0.0
        = j st
        ~ < j - en 1 {
            : *Word q # *Word + # i ( words ) * j Z Word
            = run + + run sp ( width ( u8f ) . q txt size )
            : f wd ( fmax run - total run )
            ? < wd best { = best wd = br + j 1 } {}
            = j + j 1
        }
    } {}
    : ~ i row 0 : ~ i from st
    ~ < from en {
        : i to ? == row 0 br en
        : ~ f lw 0.0
        = j from
        ~ < j to { : *Word q # *Word + # i ( words ) * j Z Word = lw + + lw sp ( width ( u8f ) . q txt size ) = j + j 1 }
        = lw - lw sp
        : ~ f x - 540.0 * 0.5 lw
        : f y + ybase * # f row 92.0
        = j from
        ~ < j to {
            : *Word q # *Word + # i ( words ) * j Z Word
            : f wd ( width ( u8f ) . q txt size )
            : f k ( sat / - + t 0.05 . q t0 0.14 )
            : f now - 1.0 ( ramp + . q t1 0.05 + . q t1 0.22 t )
            : Rgb full ? ( __strong . q txt ) ( scale3 ( c_mint ) 1.15 ) ( c_white )
            : Rgb rest ? ( __strong . q txt ) ( scale3 ( c_teal ) 0.8 ) ( scale3 ( c_white ) 0.42 )
            // a soft dark bed, so words stay readable on anything
            ? > k 0.0 {
                : f zz ( text p ( u8f ) . q txt size x + y * 17.0 - 1.0 ( ease_out k ) )
                ( paint2 c p ( c_bg ) ( c_bg ) * 0.55 * vis k T 1.0 9.0 )
                : f z2 ( text p ( u8f ) . q txt size x + y * 17.0 - 1.0 ( ease_out k ) )
                : Rgb col ( mix3 rest full now )
                ( paint2 c p col col * vis ( sat * k 1.5 ) T 1.0 * 8.0 - 1.0 ( ease_out k ) )
            } {}
            = x + + x wd sp
            = j + j 1
        }
        = from to = row + row 1
    }
}

// ── code, in colour ─────────────────────────────────────────────
// 0 plain, 1 sigil, 2 text, 3 number, 4 type, 5 comment, 6 name after ( or @
// SAFETY: t and out hold n bytes. k + 1 is compared with n, and k - 1 is read
// only after a letter.
raw @ classify * u t i n * u out → v {
    : ~ i k 0 : ~ i mode 0 : ~ i prev 32 : ~ i lead 0
    ~ < k n {
        : i c & # i . t k 255
        ? == mode 5 { = . out k # u 5 } {
            ? == mode 2 { = . out k # u 2 ? == c 96 { = mode 0 } {} } {
                ? & == c 47 & < + k 1 n == . t + k 1 # u 47 { = mode 5 = . out k # u 5 } {
                    ? == c 96 { = mode 2 = . out k # u 2 } {
                        : b al | | & >= c 97 <= c 122 & >= c 65 <= c 90 == c 95
                        : b dg & >= c 48 <= c 57
                        : b pal | | & >= prev 97 <= prev 122 & >= prev 65 <= prev 90 | == prev 95 & >= prev 48 <= prev 57
                        ? pal { = . out k ? | al dg . out - k 1 # u 1 } {
                            ? al {
                                : i nx ? < + k 1 n & # i . t + k 1 255 32
                                : b nal | | & >= nx 97 <= nx 122 & >= nx 65 <= nx 90 | == nx 95 & >= nx 48 <= nx 57
                                ? & ! nal | | | == c 105 == c 102 == c 98 | | == c 115 == c 118 == c 117 { = . out k # u 4 } {
                                    ? & >= c 65 <= c 90 { = . out k # u 4 } { = . out k ? == lead 1 # u 6 # u 0 }
                                }
                            } { = . out k ? dg # u 3 # u 1 }
                        }
                        ? != c 32 { = lead ? | == c 40 == c 64 1 0 } {}
                    }
                }
            }
        }
        = prev c
        = k + k 1
    }
}

@ class_rgb i k → Rgb {
    ^ ?? k {
        1 → ( hex 0x3BD4C2 )
        2 → ( hex 0xFFC98A )
        3 → ( hex 0xC4B1FF )
        4 → ( hex 0x86C9FF )
        5 → ( hex 0x5F7371 )
        6 → ( hex 0x8FF0E2 )
        _ → ( hex 0xD9E5E3 )
    }
}
// One line of code at (x, y), its first `shown` characters.
// SAFETY: as word_in; cl has a place for every byte of str.
raw @ code_line Cv c * Pen p s str f size f x f y i shown f al → v {
    : *u t # *u str : i n ( nurl_str_len str )
    ? == n 0 { ^ } {}
    : *u cl # *u ( nurl_alloc + n 1 )
    ( classify t n cl )
    : *i ln # *i ( nurl_alloc 8 )
    : f cw * size 0.6
    : ~ i k 0
    ~ < k 7 {
        : ~ i o 0 : ~ i col 0 : ~ b any F
        ~ & < o n < col shown {
            : i ch ( utf8 t o ln )
            ? & == & # i . cl o 255 k > ch 32 { : f z ( glyph p ( m5 ) ? == ch 183 96 ch size + x * # f col cw y ) = any T } {}
            = o + o . ln 0 = col + col 1
        }
        ? any { ( paint c p ( class_rgb k ) al ) } {}
        = k + k 1
    }
    ( nurl_free # s cl ) ( nurl_free # s ln )
}

@ cols s str → i { : ~ i k 0 : ~ i n 0 : i l ( nurl_str_len str ) ~ < k l { ? != 128 & ( nurl_str_get str k ) 192 { = n + n 1 } {} = k + k 1 } ^ n }

// A window with a title bar; the pen's plane is the panel's, origin top left.
// SAFETY: as word_in.
raw @ window Cv c * Pen p f w f h s title f al Rgb edge f lit → v {
    ( rrect p 0.0 0.0 w h 26.0 ) ( paint2 c p ( hex 0x10171A ) ( hex 0x0A0F11 ) * al 0.94 T 1.0 0.0 )
    ( rrect p 0.0 0.0 w 58.0 26.0 ) ( paint c p ( hex 0x1A2427 ) * al 0.55 )
    ( frame p 0.0 0.0 w h 26.0 2.0 ) ( paint c p ( scale3 edge lit ) * al 0.8 )
    ( disc p 34.0 30.0 8.0 ) ( paint c p ( hex 0x33494A ) al )
    ( disc p 62.0 30.0 8.0 ) ( paint c p ( hex 0x33494A ) al )
    ( disc p 90.0 30.0 8.0 ) ( paint c p ( hex 0x33494A ) al )
    ( text_c p ( m5 ) title 24.0 * 0.5 w 38.0 ) ( paint c p ( c_dim ) al )
}

// ── a wall of code ──────────────────────────────────────────────
// Ten thousand lines of this program's own source as a grid of characters,
// and a picture of each character at seven sizes. A pixel looks up what it
// sees of the wall, however far away it is.
: i GCOL 112
: i AW 32
: i AH 64
: ~ s g_grid 0
: ~ s g_gcls 0
: ~ i g_glines 0
: ~ s g_atlas 0
: ~ s g_ink 0

// SAFETY: the file is text. Rows and columns are counted before they are
// written, tc holds more than the 4,000 bytes a line is cut to, and slurp's
// zeros end a cut character.
raw @ grid_load s path → v {
    : *i n # *i ( nurl_alloc 8 )
    : *u d ( slurp path n )
    : i len . n 0
    : ~ i lines 0 : ~ i k 0
    ~ < k len { ? == . d k # u 10 { = lines + lines 1 } {} = k + k 1 }
    : *u g # *u ( nurl_alloc * lines GCOL ) ( nurl_memset # s g 32 * lines GCOL )
    : *u cl # *u ( nurl_alloc * lines GCOL ) ( nurl_memset # s cl 0 * lines GCOL )
    : *u tc # *u ( nurl_alloc 4096 )
    : ~ i o 0 : ~ i r 0
    ~ < r lines {
        : ~ i e o
        ~ & < e len != . d e # u 10 { = e + e 1 }
        : i ln ( imin - e o 4000 )
        ( classify # *u + # i d o ln tc )
        : ~ i q 0 : ~ i col 0
        ~ & < q ln < col GCOL {
            : i ch ( utf8 d + o q n )
            : i at + * r GCOL col
            = . g at ? & >= ch 32 < ch 127 # u ch ? == ch 8594 # u 126 ? == ch 9472 # u 45 # u 42
            = . cl at . tc q
            = q + q . n 0 = col + col 1
        }
        = o + e 1 = r + r 1
    }
    = g_grid # s g = g_gcls # s cl = g_glines lines
    ( __atlas_build )
}
// Offsets of the seven sizes in one character's picture: 32×64, 16×32 …
@ __moff i l → i { ^ ?? l { 0 → 0 1 → 2048 2 → 2560 3 → 2688 4 → 2720 5 → 2728 _ → 2730 } }

// SAFETY: main has loaded the fonts. A character's sizes take 2,730 of its
// 2,736 places.
raw @ __atlas_build → v {
    : *f32 a ( fbuf * 128 2736 )
    : *Pen p ( pen_new AW AH )
    : ~ i ch 33
    ~ < ch 127 {
        ( pen_id p )
        : f z ( glyph p ( m5 ) ? == ch 126 8594 ch 52.0 0.4 47.0 )
        ( shut p )
        : *f32 d # *f32 + # i a * 4 * ch 2736
        : *f32 cov # *f32 ( nurl_alloc * 4 2048 )
        ( _cover p cov 0 0 AW AH ) ( pen_bounds p )
        ( nurl_memcpy # s d # s cov 8192 ) ( nurl_free # s cov )
        : ~ i l 1 : ~ i w 16 : ~ i h 32
        ~ < l 6 {
            : *f32 s # *f32 + # i d * 4 ( __moff - l 1 )
            : *f32 o # *f32 + # i d * 4 ( __moff l )
            : ~ i y 0
            ~ < y h { : ~ i x 0 ~ < x w {
                    : i q + * * 2 y * 2 w * 2 x
                    = . o + * y w x * # f32 0.25 + + . s q . s + q 1 + . s + q * 2 w . s + + q * 2 w 1
                    = x + x 1
                } = y + y 1 }
            = l + l 1 = w / w 2 = h / h 2
        }
        = ch + ch 1
    }
    = g_atlas # s a
    : *f32 ink ( fbuf 32 )
    : ~ i k 0
    ~ < k 7 { : Rgb q ( class_rgb k ) = . ink * 4 k # f32 . q r = . ink + 1 * 4 k # f32 . q g = . ink + 2 * 4 k # f32 . q b = k + k 1 }
    = g_ink # s ink
}
// Coverage and colour of the wall at column u, line v; `lod` 0 is a character
// 64 pixels tall, each step half that.
// SAFETY: grid_load has run and `out` holds three. The column and the row are
// held in the grid, px and py in the character's picture.
inline raw @ wall_at * u g * u cl * f32 at * f32 ink i lines f u f v i lod * f32 out → v {
    : i cu # i ( float_floor u ) : i cv # i ( float_floor v )
    ? & & >= cu 0 < cu GCOL >= cv 0 {
        : i o + * % cv lines GCOL cu
        : i ch & # i . g o 255
        ? > ch 32 {
            : i l ( imin lod 5 )
            : i w >> 32 l : i h >> 64 l
            : i px ( imin - w 1 # i * - u # f cu # f w ) : i py ( imin - h 1 # i * - v # f cv # f h )
            : f32 a . at + + * ch 2736 ( __moff l ) + * py w px
            : i k << & # i . cl o 7 2
            = . out 0 + . out 0 * a . ink k = . out 1 + . out 1 * a . ink + k 1 = . out 2 + . out 2 * a . ink + k 2
        } {}
    } {}
}

// ── clouds ──────────────────────────────────────────────────────
// Points spread over a shape: x, y, z, and the way the surface faces there.
: Cloud { * f32 v i n }

// SAFETY: as fbuf.
raw @ cloud_new i n → Cloud { ^ @ Cloud { ( fbuf * 6 n ) n } }
// Fills a cloud from whatever path the pen holds (drawn in a w×h box): the
// front, the back and the walls of the shape cut `depth` thick.
// SAFETY: p comes from pen_new, is at least w × h, and holds a shape with an
// inside. Every list has a place for each pixel.
raw @ cloud_from_pen * Pen p i w i h f depth i n i seed → Cloud {
    : *f32 cov ( fbuf * w h )
    ( shut p ) ( _cover p cov 0 0 w h ) ( pen_bounds p )
    : Cloud c ( cloud_new n )
    : *f32 v . c v
    // the pixels inside, and those on the edge
    : *i32 in # *i32 ( nurl_alloc * 4 * w h ) : *i32 ed # *i32 ( nurl_alloc * 4 * w h )
    : ~ i ni 0 : ~ i ne 0
    : ~ i y 1
    ~ < y - h 1 { : ~ i x 1 ~ < x - w 1 {
            : i o + * y w x
            ? > . cov o # f32 0.5 {
                = . in ni # i32 o = ni + ni 1
                ? | | < . cov - o 1 # f32 0.5 < . cov + o 1 # f32 0.5 | < . cov - o w # f32 0.5 < . cov + o w # f32 0.5 { = . ed ne # i32 o = ne + ne 1 } {}
            } {}
            = x + x 1
        } = y + y 1 }
    : ~ i k 0
    ~ < k n {
        : i s + * k 5 seed
        : f pick ( rnd s )
        : b side < pick 0.34
        : i o ? side # i . ed # i * ( rnd + s 1 ) # f ne # i . in # i * ( rnd + s 1 ) # f ni
        : i ox % o w : i oy / o w
        : i q * 6 k
        : f zz ? side * depth - ( rnd + s 2 ) 0.5 ? < pick 0.8 * -0.5 depth * 0.5 depth
        = . v q # f32 - + # f ox ( rnd + s 3 ) * 0.5 # f w
        = . v + q 1 # f32 - + # f oy ( rnd + s 4 ) * 0.5 # f h
        = . v + q 2 # f32 zz
        ? side {
            : f gx # f - . cov - o 1 . cov + o 1
            : f gy # f - . cov - o w . cov + o w
            : f gl ( fmax 0.001 ( float_sqrt + * gx gx * gy gy ) )
            = . v + q 3 # f32 / gx gl = . v + q 4 # f32 / gy gl = . v + q 5 # f32 0.0
        } { = . v + q 5 # f32 ? < pick 0.8 -1.0 1.0 }
        = k + k 1
    }
    ( nurl_free # s cov ) ( nurl_free # s in ) ( nurl_free # s ed )
    ^ c
}
// The NURL mark, as in the project's logo file, 516 × 393 units, at the pen.
// SAFETY: p comes from pen_new.
raw @ logo_mark * Pen p → v {
    // the lower hook
    ( move_to p 365.750 230.197 ) ( line_to p 365.555 351.109 ) ( line_to p 365.900 420.969 ) ( line_to p 274.156 420.969 )
    ( line_to p 274.156 289.875 ) ( line_to p 148.115 388.410 ) ( line_to p 109.576 339.111 ) ( line_to p 190.537 275.820 )
    ( line_to p 0.012 275.820 ) ( line_to p 0.0 396.765 )
    ( cubic_to p 0.0 447.880 41.141 489.034 92.256 489.039 12 ) ( line_to p 396.764 489.068 )
    ( cubic_to p 447.879 489.068 489.034 447.927 489.039 396.812 12 ) ( line_to p 489.039 382.775 ) ( shut p )
    // the upper hook
    ( move_to p 92.303 0.0 ) ( cubic_to p 41.188 0.0 0.034 41.141 0.029 92.256 12 ) ( line_to p 0.017 213.248 ) ( line_to p 190.531 213.248 )
    ( line_to p 109.574 149.959 ) ( line_to p 148.111 100.660 ) ( line_to p 274.152 199.193 ) ( line_to p 274.152 68.099 )
    ( line_to p 365.896 68.099 ) ( line_to p 489.053 220.511 ) ( line_to p 489.065 92.302 )
    ( cubic_to p 489.065 41.187 447.922 0.034 396.807 0.029 12 ) ( shut p )
}

: f LOGO_W 489.0
: f LOGO_H 489.0

// ── the picture as text ─────────────────────────────────────────
// Repaints the canvas in characters of the program's own source, each cell
// taking the colour of what it covers. `size` 1 is 16×32 pixels a character,
// 2 is 8×16. Only rows y0..y1; k fades it in; `row` scrolls the source.
: ~ s g_cp 0

// SAFETY: c is W × H, grid_load has run, size is 1 or 2, and row lies less
// than a grid below zero. Each cell is cut to the picture.
raw

simd @ codeify Cv c i size i y0 i y1 f k i row f gain f floor_l → v {
    ? <= k 0.0 { ^ } {}
    : *u g # *u g_grid : *u cl # *u g_gcls : *f32 at # *f32 g_atlas : *f32 ink # *f32 g_ink
    : i lod size
    : i cw >> 32 lod : i chh >> 64 lod : i mo ( __moff lod )
    : f32 q # f32 / 1.0 # f * cw chh
    : f32 kk # f32 k : f32 kn # f32 - 1.0 k
    : ~ i cy / y0 chh
    ~ < * cy chh y1 {
        : ~ i cx 0
        ~ < * cx cw W {
            : ~ f32 r # f32 0.0 : ~ f32 gg # f32 0.0 : ~ f32 b # f32 0.0
            : i px * cx cw : i py * cy chh
            : i ey ( imin chh - H py ) : i ex ( imin cw - W px )
            : ~ i y 0
            ~ < y ey { : *f32 d # *f32 + # i . c px * 16 + px * + py y W : ~ i x 0
                ~ < x ex { : i o << x 2 = r + r . d o = gg + gg . d + o 1 = b + b . d + o 2 = x + x 1 } = y + y 1 }
            = r * r q = gg * gg q = b * b q
            : i ln % + + g_glines row + cy * 60 / cx GCOL g_glines
            : i o0 + * ln GCOL % cx GCOL
            : ~ i ch & # i . g o0 255
            : i cc << & # i . cl o0 7 2
            : f32 gn # f32 gain : f32 fl # f32 floor_l
            : f32 tr + * r gn * . ink cc fl : f32 tg + * gg gn * . ink + cc 1 fl : f32 tb + * b gn * . ink + cc 2 fl
            : f32 br * r # f32 0.10 : f32 bg * gg # f32 0.10 : f32 bb * b # f32 0.10
            = y 0
            ~ < y ey {
                : *f32 d # *f32 + # i . c px * 16 + px * + py y W
                : *f32 a # *f32 + # i at * 4 + + * ch 2736 mo * y cw
                : ~ i x 0
                ~ < x ex {
                    : i o << x 2
                    : f32 v ? > ch 32 . a x # f32 0.0
                    = . d o + * kn . d o * kk + br * v tr
                    = . d + o 1 + * kn . d + o 1 * kk + bg * v tg
                    = . d + o 2 + * kn . d + o 2 * kk + bb * v tb
                    = x + x 1
                }
                = y + y 1
            }
            = cx + cx 1
        }
        = cy + cy 1
    }
}
// Rows torn sideways, colours apart: a signal that slips.
// SAFETY: c and t are both W × H; columns are held in the row.
raw @ tear Cv c Cv t f amt i seed → v {
    ( cv_copy t c )
    : ~ i y 0
    ~ < y H {
        : i bh + 6 # i * 70.0 ( rnd + seed y )
        : f r ( rnd + + seed y 1 )
        : i dx ? > r 0.55 # i * * amt 240.0 - ( rnd + + seed y 2 ) 0.5 0
        : i ey ( imin H + y bh )
        ? != dx 0 {
            : i sp # i * amt 14.0
            : ~ i yy y
            ~ < yy ey {
                : *f32 s # *f32 + # i . t px * 16 * yy W
                : *f32 d # *f32 + # i . c px * 16 * yy W
                : ~ i x 0
                ~ < x W {
                    : i a ( imax 0 ( imin - W 1 - x dx ) ) : i a2 ( imax 0 ( imin - W 1 - - x dx sp ) )
                    = . d * 4 x . s * 4 a2
                    = . d + * 4 x 1 . s + * 4 a 1
                    = . d + * 4 x 2 . s + * 4 a 2
                    = x + x 1
                }
                = yy + yy 1
            }
        } {}
        = y ey
    }
}
// Puts local point (fx, fy) of a plane at (ox, oy) from the frame's centre.
// SAFETY: p comes from pen_new.
raw @ look * Pen p f fx f fy f ox f oy f oz f yaw f pitch f roll f k → v {
    ( pose p ox oy oz yaw pitch roll k ) ( pen_move p ( neg fx ) ( neg fy ) )
}
// Moves v towards w between a and b.
@ to f v f w f a f b f t → f { ^ ( mix v w ( ease_io ( lin a b t ) ) ) }
