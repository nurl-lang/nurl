// gfx.nu — the film's picture engine: a linear-light HDR canvas, anti-aliased
// path fills, particle splats, blur, bloom and the grade to 8-bit video.
// Nothing here draws through a library: pixels in memory, and arithmetic.

$ `stdlib/core/vec.nu`
$ `stdlib/std/float.nu`

// ── small maths ─────────────────────────────────────────────────
inline @ fmin f a f b → f { ^ ? < a b a b }

inline @ fmax f a f b → f { ^ ? > a b a b }

inline @ imin i a i b → i { ^ ? < a b a b }

inline @ imax i a i b → i { ^ ? > a b a b }

inline @ clamp f x f lo f hi → f { ^ ? < x lo lo ? > x hi hi x }

inline @ sat f x → f { ^ ? < x 0.0 0.0 ? > x 1.0 1.0 x }

inline @ mix f a f b f t → f { ^ + a * - b a t }

inline @ neg f x → f { ^ - 0.0 x }

inline @ sq f x → f { ^ * x x }
// 0 → 1 as x goes a → b, with a smooth start and end.
@ ramp f a f b f x → f { : f t ( sat / - x a - b a ) ^ * * t t - 3.0 * 2.0 t }
// 0 → 1 as x goes a → b, straight.
@ lin f a f b f x → f { ^ ( sat / - x a - b a ) }

@ ease_out f t → f { : f u - 1.0 ( sat t ) ^ - 1.0 * * * u u u u }

@ ease_in f t → f { : f u ( sat t ) ^ * * * u u u u }

@ ease_io f t → f { : f u ( sat t ) ^ ? < u 0.5 * * * 8.0 u u * u u - 1.0 * 8.0 * * - 1.0 u - 1.0 u * - 1.0 u - 1.0 u }
// Arrives with a small overshoot.
@ ease_back f t → f { : f u - ( sat t ) 1.0 ^ + 1.0 + * * * 2.4 u u u * * 1.4 u u }
// A bump: 0 → 1 at `a`, falling back over `d`.
@ hit f a f d f x → f { ^ ? < x a 0.0 ( float_exp / * -3.0 - x a d ) }

@ wave f x → f { ^ ( float_sin * x 6.283185307179586 ) }

// A number in [0, 1) that depends on n and nothing else.
inline @ rnd i n → f {
    : ~ i h * + n 1013904223 0x1E3779B97F4A7C15
    = h ^^ h & >> h 30 0x3FFFFFFFF
    = h * h 0x3F58476D1CE4E5B9
    = h ^^ h & >> h 27 0x1FFFFFFFFF
    = h * h 0x14D049BB133111EB
    = h ^^ h & >> h 31 0x1FFFFFFFF
    ^ * # f & h 0xFFFFFFFFFFFF 0.0000000000000035527136788005009
}
// The same, smooth along x.
@ noise1 i seed f x → f {
    : f fl ( float_floor x ) : f t - x fl
    : i k + * seed 7919 # i fl
    ^ - * 2.0 ( mix ( rnd k ) ( rnd + k 1 ) * * t t - 3.0 * 2.0 t ) 1.0
}

// ── colour, in linear light ─────────────────────────────────────
: Rgb { f r f g f b }

@ srgb1 f x → f { ^ ? <= x 0.04045 / x 12.92 ( float_pow / + x 0.055 1.055 2.4 ) }

@ hex i c → Rgb {
    ^ @ Rgb { ( srgb1 / # f & >> c 16 255 255.0 ) ( srgb1 / # f & >> c 8 255 255.0 ) ( srgb1 / # f & c 255 255.0 ) }
}

@ scale3 Rgb c f k → Rgb { ^ @ Rgb { * . c r k * . c g k * . c b k } }

@ mix3 Rgb a Rgb b f t → Rgb { ^ @ Rgb { ( mix . a r . b r t ) ( mix . a g . b g t ) ( mix . a b . b b t ) } }

// ── the canvas ──────────────────────────────────────────────────
// Four f32 a pixel (red, green, blue, spare), linear light, no upper bound.
: Cv { * f32 px i w i h }

// SAFETY: n is not negative; the n zeroed floats are the caller's to keep.
raw @ fbuf i n → *f32 { : *f32 p # *f32 ( nurl_alloc * n 4 ) ( nurl_memset # s p 0 * n 4 ) ^ p }

// SAFETY: w and h are positive. The canvas lives as long as the program.
raw @ cv_new i w i h → Cv { ^ @ Cv { ( fbuf * 4 * w h ) w h } }

// SAFETY: c comes from cv_new: 16 bytes a pixel, all of them written.
raw @ cv_clear Cv c → v { ( nurl_memset # s . c px 0 * 16 * . c w . c h ) }

// SAFETY: d and s come from cv_new with the same size.
raw @ cv_copy Cv d Cv s → v { ( nurl_memcpy # s . d px # s . s px * 16 * . s w . s h ) }

// SAFETY: c comes from cv_new; o + 2 stays below 4 w h.
raw

simd @ cv_fill Cv c Rgb k → v {
    : *f32 p . c px : i n * . c w . c h
    : f32 r # f32 . k r : f32 g # f32 . k g : f32 b # f32 . k b
    : ~ i j 0
    ~ < j n { : i o << j 2 = . p o r = . p + o 1 g = . p + o 2 b = j + j 1 }
}

// SAFETY: c comes from cv_new; j stays below 4 w h.
raw

simd @ cv_scale Cv c f k → v {
    : *f32 p . c px : i n * 4 * . c w . c h : f32 q # f32 k
    : ~ i j 0
    ~ < j n { = . p j * . p j q = j + j 1 }
}
// d += s · k
// SAFETY: d and s come from cv_new with the same size.
raw

simd @ cv_add Cv d Cv s f k → v {
    : *f32 p . d px : *f32 q . s px : i n * 4 * . d w . d h : f32 w # f32 k
    : ~ i j 0
    ~ < j n { = . p j + . p j * . q j w = j + j 1 }
}
// d = d (1-k) + s k
// SAFETY: d and s come from cv_new with the same size.
raw

simd @ cv_mix Cv d Cv s f k → v {
    : *f32 p . d px : *f32 q . s px : i n * 4 * . d w . d h : f32 w # f32 k
    : ~ i j 0
    ~ < j n { = . p j + . p j * - . q j . p j w = j + j 1 }
}

// ── paths ───────────────────────────────────────────────────────
// A path is a list of screen-space edges, added up as signed area (the
// coverage a pixel gets is exact, so an edge is smooth at any angle).
// `m` is the 3×3 matrix every point goes through on its way in, perspective
// included: text and boxes lie on any plane in space and stay sharp.
: Pen {
    * f m
    * f32 acc i w i h
    f x0 f y0 f x1 f y1  // bounds of what was added
    f sx f sy f lx f ly  // the contour's start and last point, local
    f px f py  // the last point on screen
    b open
}
: ~ s g_pen 0
: ~ s g_cov 0

// SAFETY: w and h are positive. acc has three columns and a row to spare,
// which __edge relies on.
raw @ pen_new i w i h → *Pen {
    : *Pen p # *Pen ( nurl_alloc Z Pen )
    ( nurl_memset # s p 0 Z Pen )
    = . p m # *f ( nurl_alloc 72 )
    = . p acc ( fbuf * + w 3 + h 1 ) = . p w w = . p h h
    ( pen_id p ) ( pen_bounds p )
    ^ p
}

// SAFETY: p comes from pen_new.
raw @ pen_bounds * Pen p → v { = . p x0 1.0e9 = . p y0 1.0e9 = . p x1 -1.0e9 = . p y1 -1.0e9 = . p open F }

// SAFETY: p comes from pen_new: m holds nine.
raw @ pen_id * Pen p → v {
    : *f m . p m
    = . m 0 1.0 = . m 1 0.0 = . m 2 0.0 = . m 3 0.0 = . m 4 1.0 = . m 5 0.0 = . m 6 0.0 = . m 7 0.0 = . m 8 1.0
}
// m = m · t, for the affine t = (a c e / b d f / 0 0 1)
// SAFETY: p comes from pen_new: r + 2 stays below nine.
raw @ pen_mul * Pen p f a f b f c f d f e f g → v {
    : *f m . p m
    : ~ i r 0
    ~ < r 3 {
        : i o * r 3
        : f m0 . m o : f m1 . m + o 1 : f m2 . m + o 2
        = . m o + * m0 a * m1 b
        = . m + o 1 + * m0 c * m1 d
        = . m + o 2 + m2 + * m0 e * m1 g
        = r + r 1
    }
}

// SAFETY: as pen_mul.
raw @ pen_move * Pen p f x f y → v { ( pen_mul p 1.0 0.0 0.0 1.0 x y ) }

// SAFETY: as pen_mul.
raw @ pen_scale * Pen p f x f y → v { ( pen_mul p x 0.0 0.0 y 0.0 0.0 ) }

// SAFETY: as pen_mul.
raw @ pen_rot * Pen p f a → v { : f c ( float_cos a ) : f s ( float_sin a ) ( pen_mul p c s ( neg s ) c 0.0 0.0 ) }

// SAFETY: p comes from pen_new, and `to` holds nine.
raw @ pen_save * Pen p * f to → v { : *f m . p m : ~ i k 0 ~ < k 9 { = . to k . m k = k + k 1 } }

// SAFETY: p comes from pen_new, and `from` holds nine.
raw @ pen_load * Pen p * f from → v { : *f m . p m : ~ i k 0 ~ < k 9 { = . m k . from k = k + k 1 } }

// One edge in screen space, into the accumulation buffer.
// SAFETY: p comes from pen_new. Rows are cut to 0 .. h, columns to 0 .. w,
// and the last write is at column w + 1; a NaN stops at the cast to an
// integer.
raw @ __edge * Pen p f ax f ay f bx f by → v {
    ? == ay by { ^ } {}
    : f dir ? < ay by 1.0 -1.0
    : f tx ? < ay by ax bx : f ty ? < ay by ay by
    : f ux ? < ay by bx ax : f uy ? < ay by by ay
    : f hf # f . p h : f wf # f . p w
    ? | >= ty hf <= uy 0.0 { ^ } {}
    : f k / - ux tx - uy ty
    : ~ f x ? < ty 0.0 - tx * ty k tx
    : i y0 # i ( fmax ty 0.0 )
    : i y1 # i ( float_ceil ( fmin uy hf ) )
    : *f32 a . p acc
    : i st + . p w 3
    : ~ i y y0
    ~ < y y1 {
        : f yf # f y
        : f dy - ( fmin + yf 1.0 uy ) ( fmax yf ty )
        : f xn + x * k dy
        : f d * dy dir
        : f c0 ( clamp ( fmin x xn ) 0.0 wf )
        : f c1 ( clamp ( fmax x xn ) 0.0 wf )
        : i i0 # i c0
        : f f0 # f i0
        : i i1 # i ( float_ceil c1 )
        : i o + * y st i0
        ? <= i1 + i0 1 {
            : f xm - * 0.5 + c0 c1 f0
            = . a o + . a o # f32 - d * d xm
            = . a + o 1 + . a + o 1 # f32 * d xm
        } {
            : f s / 1.0 - c1 c0
            : f g0 - c0 f0
            : f a0 * * 0.5 s ( sq - 1.0 g0 )
            : f g1 + - c1 # f i1 1.0
            : f am * * 0.5 s ( sq g1 )
            = . a o + . a o # f32 * d a0
            ? == i1 + i0 2 {
                = . a + o 1 + . a + o 1 # f32 * d - - 1.0 a0 am
            } {
                : f a1 * s - 1.5 g0
                = . a + o 1 + . a + o 1 # f32 * d - a1 a0
                : f32 ds # f32 * d s
                : i last - i1 i0
                : ~ i q 2
                ~ < q - last 1 { = . a + o q + . a + o q ds = q + q 1 }
                : f a2 + a1 * # f - last 3 s
                = . a + o - last 1 + . a + o - last 1 # f32 * d - - 1.0 a2 am
            }
            = . a + o - i1 i0 + . a + o - i1 i0 # f32 * d am
        }
        = x xn
        = y + y 1
    }
}

// SAFETY: p comes from pen_new; __edge cuts what is off the picture.
raw @ __to * Pen p f x f y b draw → v {
    : *f m . p m
    : ~ f sx + . m 2 + * . m 0 x * . m 1 y
    : ~ f sy + . m 5 + * . m 3 x * . m 4 y
    : f w + . m 8 + * . m 6 x * . m 7 y
    ? != w 1.0 { : f iw / 1.0 ( fmax w 0.0001 ) = sx * sx iw = sy * sy iw } {}
    = sx ( clamp sx -30000.0 30000.0 ) = sy ( clamp sy -30000.0 30000.0 )
    ? draw { ( __edge p . p px . p py sx sy ) } {}
    = . p px sx = . p py sy
    ? < sx . p x0 { = . p x0 sx } {}
    ? > sx . p x1 { = . p x1 sx } {}
    ? < sy . p y0 { = . p y0 sy } {}
    ? > sy . p y1 { = . p y1 sy } {}
    = . p lx x = . p ly y
}

// SAFETY: as __to.
raw @ line_to * Pen p f x f y → v { ( __to p x y T ) }

// SAFETY: as __to.
raw @ shut * Pen p → v { ? . p open { ( __to p . p sx . p sy T ) = . p open F } {} }

// SAFETY: as __to.
raw @ move_to * Pen p f x f y → v { ( shut p ) ( __to p x y F ) = . p sx x = . p sy y = . p open T }

// SAFETY: as __to; n is positive.
raw @ quad_to * Pen p f cx f cy f x f y i n → v {
    : f ax . p lx : f ay . p ly
    : ~ i k 1
    ~ <= k n {
        : f t / # f k # f n : f u - 1.0 t
        : f a * u u : f b * * 2.0 u t : f c * t t
        ( __to p + + * a ax * b cx * c x + + * a ay * b cy * c y T )
        = k + k 1
    }
}

// SAFETY: as __to; n is positive.
raw @ cubic_to * Pen p f cx f cy f ex f ey f x f y i n → v {
    : f ax . p lx : f ay . p ly
    : ~ i k 1
    ~ <= k n {
        : f t / # f k # f n : f u - 1.0 t
        : f a * * u u u : f b * * * 3.0 u u t : f c * * * 3.0 u t t : f d * * t t t
        ( __to p + + + * a ax * b cx * c ex * d x + + + * a ay * b cy * c ey * d y T )
        = k + k 1
    }
}

// SAFETY: as __to.
raw @ rect * Pen p f x f y f w f h → v {
    ( move_to p x y ) ( line_to p + x w y ) ( line_to p + x w + y h ) ( line_to p x + y h ) ( shut p )
}

// SAFETY: as __to.
raw @ rrect * Pen p f x f y f w f h f r → v {
    : f q ( fmin r * 0.5 ( fmin w h ) ) : f k * q 0.5523
    : f x1 + x w : f y1 + y h
    ( move_to p + x q y ) ( line_to p - x1 q y )
    ( cubic_to p - x1 - q k y x1 + y - q k x1 + y q 8 ) ( line_to p x1 - y1 q )
    ( cubic_to p x1 - y1 - q k - x1 - q k y1 - x1 q y1 8 ) ( line_to p + x q y1 )
    ( cubic_to p + x - q k y1 x - y1 - q k x - y1 q 8 ) ( line_to p x + y q )
    ( cubic_to p x + y - q k + x - q k y + x q y 8 ) ( shut p )
}
// The same box, wound the other way: subtracts, to make a frame.
// SAFETY: as __to.
raw @ rrect_hole * Pen p f x f y f w f h f r → v {
    : f q ( fmin r * 0.5 ( fmin w h ) ) : f k * q 0.5523
    : f x1 + x w : f y1 + y h
    ( move_to p + x q y ) ( cubic_to p + x - q k y x + y - q k x + y q 8 ) ( line_to p x - y1 q )
    ( cubic_to p x - y1 - q k + x - q k y1 + x q y1 8 ) ( line_to p - x1 q y1 )
    ( cubic_to p - x1 - q k y1 x1 - y1 - q k x1 - y1 q 8 ) ( line_to p x1 + y q )
    ( cubic_to p x1 + y - q k - x1 - q k y - x1 q y 8 ) ( shut p )
}

// SAFETY: as __to.
raw @ frame * Pen p f x f y f w f h f r f t → v {
    ( rrect p x y w h r ) ( rrect_hole p + x t + y t - w * 2.0 t - h * 2.0 t ( fmax 0.0 - r t ) )
}

// SAFETY: as __to.
raw @ disc * Pen p f x f y f r → v {
    : i n ( imin 400 ( imax 12 # i * 5.0 ( float_sqrt ( fmax r 1.0 ) ) ) )
    ( move_to p + x r y )
    : ~ i k 1
    ~ < k n { : f a / * 6.283185307179586 # f k # f n ( line_to p + x * r ( float_cos a ) + y * r ( float_sin a ) ) = k + k 1 }
    ( shut p )
}
// A straight stroke from a to b, t wide.
// SAFETY: as __to.
raw @ stroke * Pen p f ax f ay f bx f by f t → v {
    : f dx - bx ax : f dy - by ay : f l ( fmax 0.00001 ( float_sqrt + * dx dx * dy dy ) )
    : f nx / * * -0.5 t dy l : f ny / * * 0.5 t dx l
    ( move_to p + ax nx + ay ny ) ( line_to p + bx nx + by ny ) ( line_to p - bx nx - by ny ) ( line_to p - ax nx - ay ny ) ( shut p )
}

// Paint what the pen holds, and empty it. `over` 1 covers, 0 adds light.
// `soft` blurs the shape's edge by that many pixels.
// SAFETY: c and p have the same size and fx_init had it too, so the box, cut
// to the canvas, fits g_cov and acc.
raw @ paint2 Cv c * Pen p Rgb ca Rgb cb f al b vert f over f soft → v {
    ( shut p )
    : i pad # i ( float_ceil * soft 3.2 )
    : i x0 ( imax 0 - # i ( float_floor ( clamp . p x0 -100.0 30000.0 ) ) pad )
    : i y0 ( imax 0 - # i ( float_floor ( clamp . p y0 -100.0 30000.0 ) ) pad )
    : i x1 ( imin . c w + + # i ( float_ceil ( clamp . p x1 -100.0 30000.0 ) ) 1 pad )
    : i y1 ( imin . c h + + # i ( float_ceil ( clamp . p y1 -100.0 30000.0 ) ) 1 pad )
    ? | <= . p x1 . p x0 | <= x1 x0 <= y1 y0 {
        // nothing on screen; what clipping left in the buffer goes
        ? > . p x1 . p x0 {
            : i ay ( imax 0 # i ( clamp . p y0 0.0 # f . p h ) ) : i by ( imin . p h + 1 # i ( clamp . p y1 0.0 # f . p h ) )
            ? > by ay { ( nurl_memset # s + # i . p acc * 4 * ay + . p w 3 0 * 4 * - by ay + . p w 3 ) } {}
        } {}
        ( pen_bounds p ) ^
    } {}
    : i bw - x1 x0 : i bh - y1 y0
    : *f32 cov # *f32 g_cov
    ( _cover p cov x0 y0 bw bh )
    ? > soft 0.2 { ( _soften cov bw bh soft ) } {}
    : f gx0 ( fmax . p x0 0.0 ) : f gy0 . p y0
    : f gs ? vert ( fmax 1.0 - . p y1 . p y0 ) ( fmax 1.0 - . p x1 . p x0 )
    ( __blend c cov x0 y0 bw bh ca cb al vert over ? vert gy0 gx0 gs )
    ( pen_bounds p )
}

// SAFETY: the box lies in the pen's w × h, and cov holds bw × bh.
raw

simd @ _cover * Pen p * f32 cov i x0 i y0 i bw i bh → v {
    : i st + . p w 3
    : *f32 a . p acc
    : ~ i y 0
    ~ < y bh {
        : i o * + y y0 st
        : *f32 d # *f32 + # i cov * 4 * y bw
        : ~ f32 s # f32 0.0
        // an edge left of the box still counts towards it
        : ~ i x 0
        ~ < x x0 { = s + s . a + o x = . a + o x # f32 0.0 = x + x 1 }
        = x 0
        ~ < x bw {
            : i q + o + x x0
            = s + s . a q
            = . a q # f32 0.0
            : f32 v ? < s # f32 0.0 - # f32 0.0 s s
            = . d x ? > v # f32 1.0 # f32 1.0 v
            = x + x 1
        }
        : i rest - - st x0 bw
        ? > rest 0 { ( nurl_memset # s + # i a * 4 + o + x0 bw 0 * 4 rest ) } {}
        = y + y 1
    }
}

// SAFETY: the box lies in c, and cov holds bw × bh.
raw

simd @ __blend Cv c * f32 cov i x0 i y0 i bw i bh Rgb ca Rgb cb f al b vert f over f g0 f gs → v {
    : f32 r0 # f32 . ca r : f32 g0c # f32 . ca g : f32 b0 # f32 . ca b
    : f32 dr # f32 - . cb r . ca r : f32 dg # f32 - . cb g . ca g : f32 db # f32 - . cb b . ca b
    : f32 one # f32 1.0 : f32 ov # f32 over : f32 aa # f32 al
    : f32 zero # f32 0.0
    : ~ i y 0
    ~ < y bh {
        : *f32 d # *f32 + # i . c px * 16 + x0 * + y y0 . c w
        : *f32 v # *f32 + # i cov * 4 * y bw
        : f32 ty # f32 ( sat / - + # f + y y0 0.5 g0 gs )
        : f32 gi # f32 / 1.0 gs : f32 go # f32 / - + # f x0 0.5 g0 gs
        : ~ i x 0
        ~ < x bw {
            : f32 a * . v x aa
            : f32 tx + go * # f32 x gi
            : f32 tc ? < tx zero zero ? > tx one one tx
            : f32 t ? vert ty tc
            : f32 k - one * a ov
            : i o << x 2
            = . d o + * . d o k * a + r0 * dr t
            = . d + o 1 + * . d + o 1 k * a + g0c * dg t
            = . d + o 2 + * . d + o 2 k * a + b0 * db t
            = x + x 1
        }
        = y + y 1
    }
}

: ~ s g_tmp 0
// Three box blurs, close to a Gaussian of `r` pixels.
// SAFETY: v holds w × h, no more than fx_init's size, which g_tmp has.
raw @ _soften * f32 v i w i h f r → v {
    : i n ( imax 1 # i ( float_round r ) )
    : ~ i k 0
    ~ < k 2 { ( __box_h v w h n ) ( __box_v v w h n ) = k + k 1 }
}

// SAFETY: v holds w × h and g_tmp a row; every index is compared with w
// first.
raw @ __box_h * f32 v i w i h i r → v {
    : *f32 t # *f32 g_tmp : f32 q # f32 / 1.0 # f + * 2 r 1
    : ~ i y 0
    ~ < y h {
        : *f32 p # *f32 + # i v * 4 * y w
        ( nurl_memcpy # s t # s p * 4 w )
        : ~ f32 s # f32 0.0
        : ~ i x 0
        ~ < x ( imin w + r 1 ) { = s + s . t x = x + x 1 }
        = x 0
        ~ < x w {
            = . p x * s q
            ? < + x + r 1 w { = s + s . t + x + r 1 } {}
            ? >= - x r 0 { = s - s . t - x r } {}
            = x + x 1
        }
        = y + y 1
    }
}

// SAFETY: v holds w × h and g_tmp as much; every row is compared with h
// first.
raw

simd @ __box_v * f32 v i w i h i r → v {
    // running sums of whole rows
    : *f32 t # *f32 g_tmp : f32 q # f32 / 1.0 # f + * 2 r 1
    ( nurl_memcpy # s t # s v * 4 * w h )
    : *f32 s # *f32 ( nurl_alloc * 4 w )
    ( nurl_memset # s s 0 * 4 w )
    : ~ i y 0
    ~ < y ( imin h + r 1 ) { : *f32 a # *f32 + # i t * 4 * y w : ~ i x 0 ~ < x w { = . s x + . s x . a x = x + x 1 } = y + y 1 }
    = y 0
    ~ < y h {
        : *f32 o # *f32 + # i v * 4 * y w
        : ~ i x 0
        ~ < x w { = . o x * . s x q = x + x 1 }
        ? < + y + r 1 h { : *f32 a # *f32 + # i t * 4 * + y + r 1 w = x 0 ~ < x w { = . s x + . s x . a x = x + x 1 } } {}
        ? >= - y r 0 { : *f32 a # *f32 + # i t * 4 * - y r w = x 0 ~ < x w { = . s x - . s x . a x = x + x 1 } } {}
        = y + y 1
    }
    ( nurl_free # s s )
}

// SAFETY: as paint2.
raw @ paint Cv c * Pen p Rgb k f al → v { ( paint2 c p k k al T 1.0 0.0 ) }

// SAFETY: as paint2.
raw @ glow Cv c * Pen p Rgb k f al f soft → v { ( paint2 c p k k al T 0.0 soft ) }

// ── particles ───────────────────────────────────────────────────
// Light added at a point, shared among the four pixels around it.
// SAFETY: px holds 4 w h. The test leaves ix + 1 below w and iy + 1 below h.
inline raw @ splat * f32 px i w i h f x f y f r f g f b → v {
    ? & & > x 0.5 < x - # f w 1.5 & > y 0.5 < y - # f h 1.5 {
        : f u - x 0.5 : f v - y 0.5
        : i ix # i u : i iy # i v
        : f fx - u # f ix : f fy - v # f iy
        : i o << + ix * iy w 2
        : i o2 + o << w 2
        : f a * - 1.0 fx - 1.0 fy : f e * fx - 1.0 fy : f c * - 1.0 fx fy : f d * fx fy
        = . px o + . px o # f32 * r a = . px + o 1 + . px + o 1 # f32 * g a = . px + o 2 + . px + o 2 # f32 * b a
        = . px + o 4 + . px + o 4 # f32 * r e = . px + o 5 + . px + o 5 # f32 * g e = . px + o 6 + . px + o 6 # f32 * b e
        = . px o2 + . px o2 # f32 * r c = . px + o2 1 + . px + o2 1 # f32 * g c = . px + o2 2 + . px + o2 2 # f32 * b c
        = . px + o2 4 + . px + o2 4 # f32 * r d = . px + o2 5 + . px + o2 5 # f32 * g d = . px + o2 6 + . px + o2 6 # f32 * b d
    } {}
}

// ── blur of a whole canvas, bloom, grade ────────────────────────
// SAFETY: s is at least twice as wide and high as d.
raw

simd @ __half Cv d Cv s → v {
    : i w . d w : i h . d h : i sw . s w
    : f32 q # f32 0.25
    : ~ i y 0
    ~ < y h {
        : *f32 a # *f32 + # i . s px * 16 * * 2 y sw
        : *f32 b # *f32 + # i . s px * 16 * + * 2 y 1 sw
        : *f32 o # *f32 + # i . d px * 16 * y w
        : ~ i x 0
        ~ < x w {
            : i j << x 2 : i k << x 3
            = . o j * q + + . a k . a + k 4 + . b k . b + k 4
            = . o + j 1 * q + + . a + k 1 . a + k 5 + . b + k 1 . b + k 5
            = . o + j 2 * q + + . a + k 2 . a + k 6 + . b + k 2 . b + k 6
            = x + x 1
        }
        = y + y 1
    }
}
// A binomial blur, 1 4 6 4 1 both ways, in place through `t`.
// SAFETY: t holds as much as c, and c is four pixels wide or more.
raw

simd @ __tent Cv c Cv t → v {
    : i w . c w : i h . c h : i n * 4 w
    : *f32 p . c px : *f32 q . t px
    : f32 a # f32 0.0625 : f32 b # f32 0.25 : f32 e # f32 0.375
    : ~ i y 0
    ~ < y h {
        : *f32 s # *f32 + # i p * 4 * y n
        : *f32 d # *f32 + # i q * 4 * y n
        : ~ i j 8
        ~ < j - n 8 {
            = . d j + + * a + . s - j 8 . s + j 8 * b + . s - j 4 . s + j 4 * e . s j
            = j + j 1
        }
        = j 0
        ~ < j 8 { = . d j . s j = . d - - n 1 j . s - - n 1 j = j + j 1 }
        = y + y 1
    }
    = y 0
    ~ < y h {
        : *f32 s0 # *f32 + # i q * 4 * ( imax 0 - y 2 ) n
        : *f32 s1 # *f32 + # i q * 4 * ( imax 0 - y 1 ) n
        : *f32 s2 # *f32 + # i q * 4 * y n
        : *f32 s3 # *f32 + # i q * 4 * ( imin - h 1 + y 1 ) n
        : *f32 s4 # *f32 + # i q * 4 * ( imin - h 1 + y 2 ) n
        : *f32 d # *f32 + # i p * 4 * y n
        : ~ i j 0
        ~ < j n { = . d j + + * a + . s0 j . s4 j * b + . s1 j . s3 j * e . s2 j = j + j 1 }
        = y + y 1
    }
}
// d += k · s, s half the size, smoothly enlarged
// SAFETY: d and s come from cv_new; both columns and both rows are held
// inside s.
raw

simd @ __up Cv d Cv s f k → v {
    : i w . d w : i h . d h : i sw . s w : i sh . s h
    : f32 kk # f32 k
    : ~ i y 0
    ~ < y h {
        : f sy - * 0.5 + # f y 0.5 0.5
        : i y0 ( imax 0 ( imin - sh 1 # i ( float_floor ( fmax 0.0 sy ) ) ) ) : i y1 ( imin - sh 1 + y0 1 )
        : f32 fy # f32 ( sat - sy # f y0 ) : f32 gy - # f32 1.0 fy
        : *f32 a # *f32 + # i . s px * 16 * y0 sw
        : *f32 b # *f32 + # i . s px * 16 * y1 sw
        : *f32 o # *f32 + # i . d px * 16 * y w
        : ~ i x 0
        ~ < x w {
            // odd x sits at 1/4 right of its half-pixel, even at 1/4 left
            : i sx ( imin - sw 1 >> x 1 )
            : i nb ? == & x 1 0 ( imax 0 - sx 1 ) ( imin - sw 1 + sx 1 )
            : f32 n # f32 0.75 : f32 m # f32 0.25
            : i j << x 2 : i p << sx 2 : i q << nb 2
            : ~ i c 0
            ~ < c 3 {
                : f32 va + * n . a + p c * m . a + q c
                : f32 vb + * n . b + p c * m . b + q c
                = . o + j c + . o + j c * kk + * va gy * vb fy
                = c + c 1
            }
            = x + x 1
        }
        = y + y 1
    }
}

: Fx { Cv a1 Cv a2 Cv a3 Cv a4 Cv a5 Cv a6 Cv t }
: ~ s g_fx 0

// SAFETY: w and h are 64 or more. Called once, before anything is painted.
raw @ fx_init i w i h → v {
    : *Fx x # *Fx ( nurl_alloc Z Fx )
    = . x a1 ( cv_new >> w 1 >> h 1 ) = . x a2 ( cv_new >> w 2 >> h 2 ) = . x a3 ( cv_new >> w 3 >> h 3 )
    = . x a4 ( cv_new >> w 4 >> h 4 ) = . x a5 ( cv_new >> w 5 >> h 5 ) = . x a6 ( cv_new >> w 6 >> h 6 )
    = . x t ( cv_new >> w 1 >> h 1 )
    = g_fx # s x
    = g_cov # s ( fbuf * + w 8 + h 8 )
    = g_tmp # s ( fbuf * + w 8 + h 8 )
}

// SAFETY: c is one of the halves a1 .. a6, so the spare one is large enough.
raw @ __t Cv c → Cv { : *Fx x # *Fx g_fx ^ @ Cv { . . x t px . c w . c h } }
// Light spills over: k of the picture's energy goes to a wide halo.
// SAFETY: c has the size fx_init was given.
raw @ bloom Cv c f k → v {
    : *Fx x # *Fx g_fx
    ( __half . x a1 c ) ( __tent . x a1 ( __t . x a1 ) )
    ( __half . x a2 . x a1 ) ( __tent . x a2 ( __t . x a2 ) )
    ( __half . x a3 . x a2 ) ( __tent . x a3 ( __t . x a3 ) )
    ( __half . x a4 . x a3 ) ( __tent . x a4 ( __t . x a4 ) )
    ( __half . x a5 . x a4 ) ( __tent . x a5 ( __t . x a5 ) )
    ( __half . x a6 . x a5 ) ( __tent . x a6 ( __t . x a6 ) )
    ( __up . x a5 . x a6 1.0 ) ( __up . x a4 . x a5 0.9 ) ( __up . x a3 . x a4 0.85 ) ( __up . x a2 . x a3 0.8 ) ( __up . x a1 . x a2 0.75 )
    ( __up c . x a1 k )
}
// The whole canvas out of focus: 0 sharp, 1 half-size blur, up to 5.
// SAFETY: c has the size fx_init was given.
raw @ defocus Cv c f amt → v {
    ? < amt 0.02 { ^ } {}
    : *Fx x # *Fx g_fx
    ( __half . x a1 c ) ( __tent . x a1 ( __t . x a1 ) ) ( __tent . x a1 ( __t . x a1 ) )
    ? < amt 1.0 { ( cv_scale c - 1.0 amt ) ( __up c . x a1 amt ) ^ } {}
    ( __half . x a2 . x a1 ) ( __tent . x a2 ( __t . x a2 ) ) ( __tent . x a2 ( __t . x a2 ) )
    ? < amt 2.0 { : f t - amt 1.0 ( cv_scale . x a1 - 1.0 t ) ( __up . x a1 . x a2 t ) ( cv_clear c ) ( __up c . x a1 1.0 ) ^ } {}
    ( __half . x a3 . x a2 ) ( __tent . x a3 ( __t . x a3 ) ) ( __tent . x a3 ( __t . x a3 ) )
    ? < amt 3.0 { : f t - amt 2.0 ( cv_scale . x a2 - 1.0 t ) ( __up . x a2 . x a3 t ) } {
        ( __half . x a4 . x a3 ) ( __tent . x a4 ( __t . x a4 ) ) ( __tent . x a4 ( __t . x a4 ) )
        : f t ( sat - amt 3.0 ) ( cv_scale . x a3 - 1.0 t ) ( __up . x a3 . x a4 t )
        ( cv_clear . x a2 ) ( __up . x a2 . x a3 1.0 )
    }
    ( cv_clear . x a1 ) ( __up . x a1 . x a2 1.0 ) ( cv_clear c ) ( __up c . x a1 1.0 )
}

: ~ s g_lut 0

// SAFETY: k stays below the 4,098 entries.
raw @ __lut_init → v {
    : *f32 l # *f32 ( nurl_alloc * 4 4098 )
    : ~ i k 0
    ~ < k 4098 {
        // square-root spacing: steps are even where the eye is
        : f v ( sq / # f k 4096.0 )
        = . l k # f32 * 255.0 ? <= v 0.0031308 * v 12.92 - * 1.055 ( float_pow v 0.4166666666666667 ) 0.055
        = k + k 1
    }
    = g_lut # s l
}
// Linear light to 8-bit sRGB, rows y0..y1: highlights roll off, corners fall
// away a little, and fine grain keeps dark gradients from banding.
// SAFETY: out holds 3 w h bytes. A value is at most 1 when the table is read,
// so qi + 1 is at most 4,096.
raw

simd @ grade Cv c * u out i frame f vig f grain → v {
    ? == # i g_lut 0 { ( __lut_init ) } {}
    : *f32 l # *f32 g_lut
    : i w . c w : i h . c h
    : *f32 row # *f32 ( nurl_alloc * 16 w )
    : *u32 rs # *u32 ( nurl_alloc * 4 * 3 w )
    : f32 zero # f32 0.0 : f32 one # f32 1.0 : f32 kn # f32 0.8 : f32 kr # f32 0.2
    : f32 dsz # f32 4095.0 : f32 gr # f32 / grain 4294967296.0 : f32 half # f32 0.5
    : f32 inv # f32 / 2.0 # f w
    : ~ i j 0
    ~ < j * 3 w { = . rs j # u32 # i * 4294967295.0 ( rnd + j * frame 100003 ) = j + j 1 }
    : ~ i y 0
    ~ < y h {
        : *f32 s # *f32 + # i . c px * 16 * y w
        : *u o # *u + # i out * 3 * y w
        : f yy / * 2.0 - # f y * 0.5 # f h # f h
        : f32 y2 # f32 * yy yy : f32 vg # f32 vig
        : ~ i x 0
        ~ < x w {
            : f32 xx - * # f32 x inv one
            : f32 v * # f32 1.14 - one * vg + * xx xx y2
            : i a << x 2
            : f32 r * . s a v : f32 g * . s + a 1 v : f32 b * . s + a 2 v
            // what is brighter than the screen turns towards white
            : f32 mx ? > r g r g
            : f32 pk ? > mx b mx b
            : f32 ex ? > pk one * # f32 0.18 - pk one zero
            : f32 ec ? > ex one one ex
            : f32 r1 + r * ec - pk r : f32 g1 + g * ec - pk g : f32 b1 + b * ec - pk b
            // shoulder above 0.8
            : f32 dr - r1 kn : f32 dg - g1 kn : f32 db - b1 kn
            = . row a ? > dr zero + kn * kr / dr + dr kr ? < r1 zero zero r1
            = . row + a 1 ? > dg zero + kn * kr / dg + dg kr ? < g1 zero zero g1
            = . row + a 2 ? > db zero + kn * kr / db + db kr ? < b1 zero zero b1
            = x + x 1
        }
        = x 0
        ~ < x * 4 w { = . row x * dsz # f32 ( sqrtf . row x ) = x + x 1 }
        = x 0
        ~ < x w {
            : ~ i ch 0
            ~ < ch 3 {
                : i k + * 3 x ch
                : f32 q . row + << x 2 ch
                : i qi # i q
                : f32 fr - q # f32 qi
                : f32 v0 . l qi
                : f32 v1 . l + qi 1
                // xorshift noise, one stream a column
                : ~ u32 n . rs k
                = n ^^ n << n 13 = n ^^ n >> n 17 = n ^^ n << n 5
                = . rs k n
                : f32 val + + v0 * - v1 v0 fr + half * gr - # f32 # i n # f32 2147483648.0
                : i iv # i ? < val zero zero val
                = . o k # u ? > iv 255 255 iv
                = ch + ch 1
            }
            = x + x 1
        }
        = y + y 1
    }
    ( nurl_free # s row ) ( nurl_free # s rs )
}

& `m` @ sqrtf f32 x → f32

& `c` @ write i32 fd s buf i n → i

// SAFETY: p holds n bytes; write reads no more than are left.
raw @ put_frame * u p i n → b {
    : ~ i at 0
    ~ < at n { : i k ( write 1 # s + # i p at - n at ) ? <= k 0 { ^ F } {} = at + at k }
    ^ T
}

& `c` @ open in s path i32 flags ... → i32

& `c` @ pread i32 fd s buf i n i off → i

& `c` @ pwrite i32 fd s buf i n i off → i
