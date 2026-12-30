// font.nu — a TrueType reader: glyph outlines straight from the font file
// into the pen's path, with pair kerning. Quadratic curves, compound glyphs.

$ `gfx.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/core/vec.nu`

: Font { * u d i upm i nhm i lfmt i glyf i loca i hmtx i cmap i cfmt * i16 kern * i32 ascii }

// SAFETY: o lies in the file that d holds.
inline raw @ u8at * u d i o → i { ^ & # i . d o 255 }

// SAFETY: o + 1 lies in the file that d holds.
inline raw @ u16at * u d i o → i { ^ | << ( u8at d o ) 8 ( u8at d + o 1 ) }

// SAFETY: as u16at.
inline raw @ s16at * u d i o → i { : i v ( u16at d o ) ^ ? > v 32767 - v 65536 v }

// SAFETY: o + 3 lies in the file that d holds.
inline raw @ u32at * u d i o → i { ^ | << ( u16at d o ) 16 ( u16at d + o 2 ) }

// SAFETY: d holds a TrueType file, and tag is four letters.
raw @ __table * u d s tag → i {
    : i n ( u16at d 4 ) : *u t # *u tag
    : ~ i k 0
    ~ < k n {
        : i o + 12 * k 16
        ? & & == . d o . t 0 == . d + o 1 . t 1 & == . d + o 2 . t 2 == . d + o 3 . t 3 { ^ ( u32at d + o 8 ) } {}
        = k + k 1
    }
    ^ 0
}
// The whole file in memory, for the length of the run.
// SAFETY: len holds one i. The bytes are the caller's to keep; eight zeros
// follow them.
raw @ slurp s path * i len → *u {
    ?? ( read_file_bytes path ) {
        T v → {
            : i n ( vec_len [u] v )
            : *u p # *u ( nurl_alloc + n 8 )
            ( nurl_memcpy # s p # s ( vec_data [u] v ) n )
            ( nurl_memset # s + # i p n 0 8 )
            = . len 0 n
            ^ p
        }
        F e → { ( nurl_eprint `cannot read ` ) ( nurl_eprintln path ) = . len 0 0 ^ # *u ( nurl_alloc 8 ) }
    }
}

// SAFETY: the file is a sound TrueType font (the film's own, in assets/): its
// tables are read as they say they are.
raw @ font_load s path → *Font {
    : *i n # *i ( nurl_alloc 8 )
    : *u d ( slurp path n )
    ? == . n 0 0 { ( nurl_exit 1 ) } {}
    : *Font f # *Font ( nurl_alloc Z Font )
    = . f d d
    : i head ( __table d `head` ) : i hhea ( __table d `hhea` )
    = . f upm ( u16at d + head 18 ) = . f lfmt ( u16at d + head 50 )
    = . f nhm ( u16at d + hhea 34 )
    = . f glyf ( __table d `glyf` ) = . f loca ( __table d `loca` ) = . f hmtx ( __table d `hmtx` )
    : i cm ( __table d `cmap` )
    : i nt ( u16at d + cm 2 )
    : ~ i k 0
    = . f cfmt 0
    ~ < k nt {
        : i sub + cm ( u32at d + + cm 8 * k 8 )
        : i fm ( u16at d sub )
        ? | == fm 12 & == fm 4 != . f cfmt 12 { = . f cfmt fm = . f cmap sub } {}
        = k + k 1
    }
    = . f ascii # *i32 ( nurl_alloc 512 )
    = k 0
    ~ < k 128 { = . . f ascii k # i32 ( __lookup f k ) = k + k 1 }
    // kerning, by character pair
    = . f kern # *i16 ( nurl_alloc 32768 )
    ( nurl_memset # s . f kern 0 32768 )
    : i kt ( __table d `kern` )
    ? != kt 0 {
        : i np ( u16at d + kt 10 )
        : *i inv # *i ( nurl_alloc 524288 ) ( nurl_memset # s inv 0 524288 )
        = k 33 ~ < k 127 { : i g # i . . f ascii k ? > g 0 { = . inv g k } {} = k + k 1 }
        = k 0
        ~ < k np {
            : i o + + kt 18 * k 6
            : i a . inv ( u16at d o ) : i b . inv ( u16at d + o 2 )
            ? & > a 0 > b 0 { = . . f kern + * a 128 b # i16 ( s16at d + o 4 ) } {}
            = k + k 1
        }
        ( nurl_free # s inv )
    } {}
    ( nurl_free # s n )
    ^ f
}

// SAFETY: f comes from font_load, whose file holds the table it reads.
raw @ __lookup * Font f i ch → i {
    : *u d . f d : i t . f cmap
    ? == . f cfmt 12 {
        : i n ( u32at d + t 12 )
        : ~ i k 0
        ~ < k n {
            : i o + + t 16 * k 12
            ? & >= ch ( u32at d o ) <= ch ( u32at d + o 4 ) { ^ + ( u32at d + o 8 ) - ch ( u32at d o ) } {}
            = k + k 1
        }
        ^ 0
    } {}
    : i sc / ( u16at d + t 6 ) 2
    : ~ i k 0
    ~ < k sc {
        : i end ( u16at d + + t 14 * 2 k )
        ? <= ch end {
            : i so + + + t 16 * 2 sc * 2 k
            : i st ( u16at d so )
            ? < ch st { ^ 0 } {}
            : i dl ( u16at d + so * 2 sc )
            : i ro + so * 4 sc
            : i r ( u16at d ro )
            ? == r 0 { ^ & + ch dl 65535 } {}
            : i g ( u16at d + + ro r * 2 - ch st )
            ^ ? == g 0 0 & + g dl 65535
        } {}
        = k + k 1
    }
    ^ 0
}

// SAFETY: f comes from font_load; ch is not negative, and ascii holds 128.
raw @ gid * Font f i ch → i { ^ ? < ch 128 # i . . f ascii ch ( __lookup f ch ) }

// SAFETY: f comes from font_load; g is held below the number of widths.
raw @ adv * Font f i g → f {
    : i k ( imin g - . f nhm 1 )
    ^ / # f ( u16at . f d + . f hmtx * 4 k ) # f . f upm
}

// SAFETY: f comes from font_load, and g is one of its glyphs.
raw @ __goff * Font f i g → i {
    ^ ? == . f lfmt 0 * 2 ( u16at . f d + . f loca * 2 g ) ( u32at . f d + . f loca * 4 g )
}

// The outline of glyph g into the pen: em units scaled by (a b c d), y down.
// SAFETY: p comes from pen_new, f from font_load. Every list has as many
// places as the glyph says it has points; nesting stops at five.
raw @ __glyph * Pen p * Font f i g f a f b f c f dd f ox f oy i seg i depth → v {
    : i o0 ( __goff f g ) : i o1 ( __goff f + g 1 )
    ? | == o0 o1 > depth 4 { ^ } {}
    : *u d . f d
    : i o + . f glyf o0
    : i nc ( s16at d o )
    ? < nc 0 {
        : ~ i q + o 10
        : ~ b more T
        ~ more {
            : i fl ( u16at d q ) : i cg ( u16at d + q 2 )
            = q + q 4
            : ~ f ex 0.0 : ~ f ey 0.0
            ? != 0 & fl 1 { = ex # f ( s16at d q ) = ey # f ( s16at d + q 2 ) = q + q 4 } {
                : i bx ( u8at d q ) : i by ( u8at d + q 1 )
                = ex # f ? > bx 127 - bx 256 bx = ey # f ? > by 127 - by 256 by = q + q 2
            }
            : ~ f m0 1.0 : ~ f m1 0.0 : ~ f m2 0.0 : ~ f m3 1.0
            ? != 0 & fl 8 { = m0 / # f ( s16at d q ) 16384.0 = m3 m0 = q + q 2 } {}
            ? != 0 & fl 64 { = m0 / # f ( s16at d q ) 16384.0 = m3 / # f ( s16at d + q 2 ) 16384.0 = q + q 4 } {}
            ? != 0 & fl 128 {
                = m0 / # f ( s16at d q ) 16384.0 = m1 / # f ( s16at d + q 2 ) 16384.0
                = m2 / # f ( s16at d + q 4 ) 16384.0 = m3 / # f ( s16at d + q 6 ) 16384.0 = q + q 8
            } {}
            ( __glyph p f cg + * a m0 * c m1 + * b m0 * dd m1 + * a m2 * c m3 + * b m2 * dd m3
            + ox + * a ex * c ey + oy + * b ex * dd ey seg + depth 1 )
            = more != 0 & fl 32
        }
        ^
    } {}
    : i np + ( u16at d + + o 10 * 2 - nc 1 ) 1
    : i il ( u16at d + + o 10 * 2 nc )
    : ~ i q + + + o 12 * 2 nc il
    : *u fl # *u ( nurl_alloc np )
    : *f xs # *f ( nurl_alloc * 8 np ) : *f ys # *f ( nurl_alloc * 8 np )
    : ~ i k 0
    ~ < k np {
        : i v ( u8at d q ) = q + q 1
        = . fl k # u v = k + k 1
        ? != 0 & v 8 { : ~ i r ( u8at d q ) = q + q 1 ~ > r 0 { = . fl k # u v = k + k 1 = r - r 1 } } {}
    }
    : ~ i at 0
    = k 0
    ~ < k np {
        : i v & # i . fl k 255
        ? != 0 & v 2 { : i z ( u8at d q ) = q + q 1 = at ? != 0 & v 16 + at z - at z } {
            ? == 0 & v 16 { = at + at ( s16at d q ) = q + q 2 } {}
        }
        = . xs k # f at = k + k 1
    }
    = at 0 = k 0
    ~ < k np {
        : i v & # i . fl k 255
        ? != 0 & v 4 { : i z ( u8at d q ) = q + q 1 = at ? != 0 & v 32 + at z - at z } {
            ? == 0 & v 32 { = at + at ( s16at d q ) = q + q 2 } {}
        }
        : f x . xs k : f y # f at
        = . xs k + ox + * a x * c y
        = . ys k + oy + * b x * dd y
        = k + k 1
    }
    : ~ i s 0
    : ~ i ct 0
    ~ < ct nc {
        : i e ( u16at d + + o 10 * 2 ct )
        : i n + - e s 1
        ? >= n 2 {
            // start on a point of the curve
            : ~ i s0 0
            ~ & < s0 n == 0 & # i . fl + s s0 1 { = s0 + s0 1 }
            : ~ f sx 0.0 : ~ f sy 0.0
            ? < s0 n { = sx . xs + s s0 = sy . ys + s s0 } {
                = s0 0 = sx * 0.5 + . xs s . xs e = sy * 0.5 + . ys s . ys e
                = s0 -1
            }
            ( move_to p sx sy )
            : ~ i j 1
            : ~ b have F : ~ f hx 0.0 : ~ f hy 0.0
            : i base ? < s0 0 -1 s0
            : i cnt ? < s0 0 + n 1 n
            ~ <= j cnt {
                : b last & == j cnt T
                : i id + s % + base j n
                : b on | last != 0 & # i . fl id 1
                : f x ? last sx . xs id : f y ? last sy . ys id
                ? on {
                    ? have { ( quad_to p hx hy x y seg ) } { ( line_to p x y ) }
                    = have F
                } {
                    ? have { ( quad_to p hx hy * 0.5 + hx x * 0.5 + hy y seg ) } {}
                    = have T = hx x = hy y
                }
                = j + j 1
            }
            ( shut p )
        } {}
        = s + e 1
        = ct + ct 1
    }
    ( nurl_free # s fl ) ( nurl_free # s xs ) ( nurl_free # s ys )
}

inline @ __segs f size → i { ^ ? < size 26.0 3 ? < size 90.0 5 ? < size 300.0 9 18 }
// The points of a simple glyph: on the curve (kind 1) or steering it (kind 0),
// in em units, y up; `kind` 2 marks a contour's last point. Returns how many.
// SAFETY: f comes from font_load; xs, ys and kind hold as many as the glyph
// has points.
raw @ glyph_points * Font f i ch * f xs * f ys * i kind → i {
    : i g ( gid f ch )
    : i o0 ( __goff f g ) : *u d . f d : i o + . f glyf o0
    : i nc ( s16at d o )
    ? | == o0 ( __goff f + g 1 ) < nc 1 { ^ 0 } {}
    : i np + ( u16at d + + o 10 * 2 - nc 1 ) 1
    : ~ i q + + + o 12 * 2 nc ( u16at d + + o 10 * 2 nc )
    : ~ i k 0
    ~ < k np {
        : i v ( u8at d q ) = q + q 1 = . kind k v = k + k 1
        ? != 0 & v 8 { : ~ i r ( u8at d q ) = q + q 1 ~ > r 0 { = . kind k v = k + k 1 = r - r 1 } } {}
    }
    : ~ i at 0 = k 0
    ~ < k np { : i v . kind k
        ? != 0 & v 2 { : i z ( u8at d q ) = q + q 1 = at ? != 0 & v 16 + at z - at z } { ? == 0 & v 16 { = at + at ( s16at d q ) = q + q 2 } {} }
        = . xs k / # f at # f . f upm = k + k 1 }
    = at 0 = k 0
    ~ < k np { : i v . kind k
        ? != 0 & v 4 { : i z ( u8at d q ) = q + q 1 = at ? != 0 & v 32 + at z - at z } { ? == 0 & v 32 { = at + at ( s16at d q ) = q + q 2 } {} }
        = . ys k / # f at # f . f upm = k + k 1 }
    = k 0
    ~ < k np { = . kind k & . kind k 1 = k + k 1 }
    = k 0
    ~ < k nc { : i e ( u16at d + + o 10 * 2 k ) = . kind e | . kind e 2 = k + k 1 }
    ^ np
}
// One character with its origin at (x, y); returns the advance.
// SAFETY: as __glyph.
raw @ glyph * Pen p * Font f i ch f size f x f y → f {
    : i g ( gid f ch )
    : f k / size # f . f upm
    ( __glyph p f g k 0.0 0.0 ( neg k ) x y ( __segs size ) 0 )
    ^ * size ( adv f g )
}
// The character of UTF-8 text at byte `o`; the length goes to `. n 0`.
// SAFETY: t holds whole UTF-8 characters from o on, and n one i.
raw @ utf8 * u t i o * i n → i {
    : i c & # i . t o 255
    ? < c 128 { = . n 0 1 ^ c } {}
    ? < c 224 { = . n 0 2 ^ | << & c 31 6 & # i . t + o 1 63 } {}
    ? < c 240 { = . n 0 3 ^ | << & c 15 12 | << & # i . t + o 1 63 6 & # i . t + o 2 63 } {}
    = . n 0 4 ^ | << & c 7 18 | << & # i . t + o 1 63 12 | << & # i . t + o 2 63 6 & # i . t + o 3 63
}
// Text from byte `from` to byte `to` (-1: the end). Draws when `p` is set;
// returns the width. `track` is extra space between letters, in ems.
// SAFETY: str is whole UTF-8 with its zero; f comes from font_load, and p
// from pen_new where draw is set. kern holds 128 × 128.
raw @ text_run * Pen p * Font f s str i from i to f size f x f y f track b draw → f {
    : *u t # *u str
    : *i n # *i ( nurl_alloc 8 )
    : f k / size # f . f upm
    : ~ i o from : ~ f at 0.0 : ~ i prev 0
    ~ & | < to 0 < o to != . t o # u 0 {
        : i c ( utf8 t o n )
        ? & & > prev 0 < prev 128 < c 128 { = at + at * k # f . . f kern + * prev 128 c } {}
        ? & draw > c 32 { ( __glyph p f ( gid f c ) k 0.0 0.0 ( neg k ) + x at y ( __segs size ) 0 ) } {}
        = at + at * size + ( adv f ( gid f c ) ) track
        = prev c
        = o + o . n 0
    }
    ( nurl_free # s n )
    ^ at
}

// SAFETY: as text_run.
raw @ text * Pen p * Font f s str f size f x f y → f { ^ ( text_run p f str 0 -1 size x y 0.0 T ) }

// SAFETY: as text_run, which draws nothing here.
raw @ width * Font f s str f size → f { ^ ( text_run # *Pen 0 f str 0 -1 size 0.0 0.0 0.0 F ) }

// SAFETY: as text_run.
raw @ text_c * Pen p * Font f s str f size f x f y → v { : f w ( width f str size ) : f z ( text p f str size - x * 0.5 w y ) }

// SAFETY: as text_run.
raw @ text_r * Pen p * Font f s str f size f x f y → v { : f w ( width f str size ) : f z ( text p f str size - x w y ) }
