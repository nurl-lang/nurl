// image/yuv.nu — planes of luma and chroma to an interleaved picture.
//
// What a JPEG and a video frame decode to: one plane of luma and two of
// chroma, often at half the size. Chroma is brought to full size one row at
// a time with libjpeg's triangular filter for the ratios that have one (2:1
// across, 2:1 down, both) and a plain repeat for any other, then turned to
// RGB in 16-bit fixed point, the picture rotated on the way out. With
// `yuv_jfif` the pixels of a JPEG are the ones libjpeg gives, bit for bit.
//
//   ( yuv_image pic y cb cr m turn mirror )  → Image
//   ( yuv_rows pic m ring )                  → YuvRows    the same, some rows at a time
//   ( yuv_shrink pic y cb cr w h )           → YuvSmall   box-averaged planes
//   ( yuv_matrix code full )                 → YuvMatrix  by H.273 code point

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/bytes.nu`
$ `core.nu`

// One component: rows of `width` samples, `stride` bytes apart, `height` of
// them, the first sample `off` bytes into its slice. It has `h` samples
// across for every `hmax` of the picture and `v` down for every `vmax`.
: YuvPlane { i off i stride i width i height i h i v }

: YuvPic {
    i width
    i height
    i planes  // 1 grey, 3 with chroma
    i depth  // bits a sample: 8 in a byte, more in two, low byte first
    i hmax
    i vmax
    YuvPlane p0
    YuvPlane p1
    YuvPlane p2
}

@ yuv_plane YuvPic f i k → YuvPlane { ^ ? == k 0 . f p0 ? == k 1 . f p1 . f p2 }

// R = ys (Y - y0) + rv Cr, G = … - gu Cb - gv Cr, B = … + bu Cb, all times
// 65536, chroma counted from its middle.
: YuvMatrix { i32 y0 i32 ys i32 rv i32 gu i32 gv i32 bu }

// BT.601 over the full range, with the constants every JPEG decoder uses.
@ yuv_jfif → YuvMatrix { ^ @ YuvMatrix { 0 65536 91881 22554 46802 116130 } }

@ __yuv_fix f x → i32 { ^ # i32 + * x 65536.0 0.5 }

// The matrix of an H.273 code point: 1 BT.709, 5 and 6 BT.601, 9 and 10
// BT.2020, 4 and 7 the two older ones. Any other is read as BT.709. `full`:
// luma and chroma use the whole range, not 16–235 and 16–240.
@ yuv_matrix i code b full → YuvMatrix {
    : b sd | == code 5 == code 6
    ? & sd full { ^ ( yuv_jfif ) } {}
    : b wide | == code 9 == code 10
    : f kr ? sd 0.299 ? wide 0.2627 ? == code 4 0.30 ? == code 7 0.212 0.2126
    : f kb ? sd 0.114 ? wide 0.0593 ? == code 4 0.11 ? == code 7 0.087 0.0722
    : f kg - - 1.0 kr kb
    : f ys ? full 1.0 / 255.0 219.0
    : f cs ? full 1.0 / 255.0 224.0
    : f rv * cs * 2.0 - 1.0 kr
    : f bu * cs * 2.0 - 1.0 kb
    ^ @ YuvMatrix {
        ? full # i32 0 # i32 16
        ( __yuv_fix ys ) ( __yuv_fix rv ) ( __yuv_fix / * bu kb kg ) ( __yuv_fix / * rv kr kg ) ( __yuv_fix bu )
    }
}

inline @ __yuv_clamp i32 v → u { ^ # u ? < v 0 0 ? > v 255 255 v }

// ── Chroma to full size, a row at a time ────────────────────────────

// The weighted column sums of two rows, 3 near + far, each end repeated
// once so that the filter across needs no test for the edge.
simd @ __yuv_sums ( Slice u ) near ( Slice u ) far ( Slice i16 ) sums i n → v {
    : ( Slice u ) a ( slice_prefix [u] near n )
    : ( Slice u ) b ( slice_prefix [u] far n )
    : ( Slice i16 ) s ( slice_window [i16] sums 1 n )
    : ~ i x 0
    ~ < x n { ( slice_put [i16] s x + * # i16 ( slice_at [u] a x ) 3 # i16 ( slice_at [u] b x ) ) = x + x 1 }
    ( slice_put [i16] sums 0 ( slice_at [i16] sums 1 ) )
    ( slice_put [i16] sums + n 1 ( slice_at [i16] sums n ) )
}

// One row alone, its ends repeated the same way.
simd @ __yuv_lift ( Slice u ) near ( Slice i16 ) sums i n → v {
    : ( Slice u ) a ( slice_prefix [u] near n )
    : ( Slice i16 ) s ( slice_window [i16] sums 1 n )
    : ~ i x 0
    ~ < x n { ( slice_put [i16] s x # i16 ( slice_at [u] a x ) ) = x + x 1 }
    ( slice_put [i16] sums 0 ( slice_at [i16] sums 1 ) )
    ( slice_put [i16] sums + n 1 ( slice_at [i16] sums n ) )
}

// Each of them becomes two samples, three parts its own and one its left or
// right neighbour's.
simd @ __yuv_across ( Slice i16 ) sums ( Slice u ) out i n i16 left i16 right i16 down → v {
    : ( Slice i16 ) s ( slice_prefix [i16] sums + n 2 )
    : ( Slice u ) o ( slice_prefix [u] out * n 2 )
    : ~ i x 0
    ~ < x n {
        : i16 mid * ( slice_at [i16] s + x 1 ) 3
        ( slice_put [u] o * x 2 # u >> + + mid ( slice_at [i16] s x ) left down )
        ( slice_put [u] o + * x 2 1 # u >> + + mid ( slice_at [i16] s + x 2 ) right down )
        = x + x 1
    }
}

// Two rows into one between them, nothing across.
simd @ __yuv_down ( Slice u ) near ( Slice u ) far ( Slice u ) out i n i32 bias → v {
    : ( Slice u ) a ( slice_prefix [u] near n )
    : ( Slice u ) b ( slice_prefix [u] far n )
    : ( Slice u ) o ( slice_prefix [u] out n )
    : ~ i x 0
    ~ < x n { ( slice_put [u] o x # u >> + + * # i32 ( slice_at [u] a x ) 3 # i32 ( slice_at [u] b x ) bias 2 ) = x + x 1 }
}

// Row `y` of plane `p` as bytes: the plane's own when it has them, else
// rounded to eight bits into `keep`. `ring`: see YuvRows.
@ __yuv_line ( Slice u ) data YuvPlane p i y i ring i depth ( Slice u ) keep → ( Slice u ) {
    : i at + . p off * ? == ring 0 y % y * ring . p v . p stride
    ? <= depth 8 { ^ ( slice_window [u] data at . p width ) } {}
    : ( Slice u ) from ( slice_window [u] data at * . p width 2 )
    : i half << 1 - depth 9
    : ~ i x 0
    ~ < x . p width {
        : i v >> + ( slice_u16_le from * x 2 ) half - depth 8
        ( slice_put [u] keep x # u ? > v 255 255 v )
        = x + x 1
    }
    ^ ( slice_prefix [u] keep . p width )
}

// Row `y` of the picture out of plane `p`, at full width: the plane's own where
// that has it, else in `out`. `sums` holds the plane's width and two more, `ka`
// and `kb` its width each.
@ __yuv_row ( Slice u ) data YuvPic f YuvPlane p i y i ring ( Slice u ) out ( Slice i16 ) sums ( Slice u ) ka ( Slice u ) kb → ( Slice u ) {
    : i cw . p width
    : b two_across & == * . p h 2 . f hmax > cw 2
    : b two_down == * . p v 2 . f vmax
    : b full_down == . p v . f vmax
    : i sy ? two_down / y 2 / * y . p v . f vmax
    : ( Slice u ) near ( __yuv_line data p sy ring . f depth ka )
    ? & == . p h . f hmax full_down { ^ near } {}
    ? & two_across full_down {
        ( __yuv_lift near sums cw )
        ( __yuv_across sums out cw 1 2 2 )
        ^ out
    } {}
    : i fy + sy ? == & y 1 0 -1 1
    ? & two_down | two_across == . p h . f hmax {
        : ( Slice u ) far ( __yuv_line data p ? | < fy 0 >= fy . p height sy fy ring . f depth kb )
        ? two_across {
            ( __yuv_sums near far sums cw )
            ( __yuv_across sums out cw 8 7 4 )
        } { ( __yuv_down near far out cw ? == & y 1 0 1 2 ) }
        ^ out
    } {}
    : ~ i x 0
    ~ < x . f width {
        ( slice_put [u] out x ( slice_at [u] near / * x . p h . f hmax ) )
        = x + x 1
    }
    ^ out
}

// ── To RGB ──────────────────────────────────────────────────────────

simd @ __yuv_rgb ( Slice u ) ly ( Slice u ) lb ( Slice u ) lr ( Slice u ) out i n YuvMatrix m → v {
    : ( Slice u ) a ( slice_prefix [u] ly n )
    : ( Slice u ) b ( slice_prefix [u] lb n )
    : ( Slice u ) c ( slice_prefix [u] lr n )
    : ( Slice u ) o ( slice_prefix [u] out * n 3 )
    : i32 ys . m ys
    : i32 rv . m rv
    : i32 gu . m gu
    : i32 gv . m gv
    : i32 bu . m bu
    : i32 base - 32768 * . m y0 ys
    : ~ i x 0
    ~ < x n {
        : i32 luma + * # i32 ( slice_at [u] a x ) ys base
        : i32 cb - # i32 ( slice_at [u] b x ) 128
        : i32 cr - # i32 ( slice_at [u] c x ) 128
        ( slice_put [u] o * x 3 ( __yuv_clamp >> + luma * cr rv 16 ) )
        ( slice_put [u] o + * x 3 1 ( __yuv_clamp >> - - luma * cb gu * cr gv 16 ) )
        ( slice_put [u] o + * x 3 2 ( __yuv_clamp >> + luma * cb bu 16 ) )
        = x + x 1
    }
}

// The same for a JPEG's constants (yuv_jfif), sixteen pixels at a time in lanes
// of sixteen bits. Each constant past what a lane holds comes apart: 1.402 Cr is
// Cr + 0.402 Cr, 1.772 Cb is 2 Cb - 0.228 Cb, 0.714 Cr is Cr - 0.286 Cr. Returns
// how many pixels are done.

// The sixteen bytes of `x` in lanes of sixteen bits.
inline @ __yuv_wide v128 x → v256 {
    : v128 zero ( nurl_v128_zero )
    ^ ( nurl_v256_join128 ( nurl_v128_unpacklo8 x zero ) ( nurl_v128_unpackhi8 x zero ) )
}

// x · by / 65536, rounded, for an `x` of nine bits.
inline @ __yuv_part v256 x i by → v256 {
    : v256 twice ( nurl_v256_mulhi16 ( nurl_v256_add16 x x ) ( nurl_v256_bcast16 & by 65535 ) )
    ^ ( nurl_v256_sra16 ( nurl_v256_add16 twice ( nurl_v256_bcast16 1 ) ) 1 )
}

// 0.286 Cr - 0.344 Cb, rounded, for four pixels in each half, `p` their pairs of
// Cb and Cr.
inline @ __yuv_green v256 p → v256 {
    ^ ( nurl_v256_sra32 ( nurl_v256_add32 ( nurl_v256_madd16 p ( nurl_v256_bcast32 | & -22554 65535 << 18734 16 ) ) ( nurl_v256_bcast32 32768 ) ) 16 )
}

// The bytes of `x` in the order `lo`, `hi`; 128 leaves a zero.
inline @ __yuv_order v128 x u64 lo u64 hi → v128 {
    : v128 order ( nurl_v128_set64 lo hi )
    : v128 none ( nurl_v128_eq8 order ( nurl_v128_bcast8 128 ) )
    ^ ( nurl_v128_andnot none ( nurl_v128_shuffle8 x order ) )
}

simd @ __yuv_rgb_jfif ( Slice u ) ly ( Slice u ) lb ( Slice u ) lr ( Slice u ) out i n → i {
    : ( Slice u ) a ( slice_prefix [u] ly n )
    : ( Slice u ) b ( slice_prefix [u] lb n )
    : ( Slice u ) c ( slice_prefix [u] lr n )
    : v256 middle ( nurl_v256_bcast16 128 )
    : i last - n 16
    : ~ i x 0
    ~ <= x last {
        : v256 y ( __yuv_wide ( slice_v128 a x ) )
        : v256 cb ( nurl_v256_sub16 ( __yuv_wide ( slice_v128 b x ) ) middle )
        : v256 cr ( nurl_v256_sub16 ( __yuv_wide ( slice_v128 c x ) ) middle )
        : v256 red ( nurl_v256_add16 y ( nurl_v256_add16 cr ( __yuv_part cr 26345 ) ) )
        : v256 blue ( nurl_v256_add16 y ( nurl_v256_add16 ( nurl_v256_add16 cb cb ) ( __yuv_part cb -14942 ) ) )
        : v256 part ( nurl_v256_packs32 ( __yuv_green ( nurl_v256_unpacklo16 cb cr ) ) ( __yuv_green ( nurl_v256_unpackhi16 cb cr ) ) )
        : v256 green ( nurl_v256_sub16 ( nurl_v256_add16 y part ) cr )
        // Three bytes a pixel: red and green in pairs, blue after each.
        : v256 rg ( nurl_v256_packus16 red green )
        : v256 bs ( nurl_v256_packus16 blue blue )
        : v128 rr ( nurl_v128_unpacklo64 ( nurl_v256_lo128 rg ) ( nurl_v256_hi128 rg ) )
        : v128 gg ( nurl_v128_unpackhi64 ( nurl_v256_lo128 rg ) ( nurl_v256_hi128 rg ) )
        : v128 bb ( nurl_v128_unpacklo64 ( nurl_v256_lo128 bs ) ( nurl_v256_hi128 bs ) )
        : v128 p ( nurl_v128_unpacklo8 rr gg )
        : v128 q ( nurl_v128_unpackhi8 rr gg )
        : ( Slice u ) o ( slice_window [u] out * x 3 48 )
        ( slice_put_v128 o 0 ( nurl_v128_or
        ( __yuv_order p # u64 0x0504800302800100 # u64 0x0A80090880070680 )
        ( __yuv_order bb # u64 0x8080018080008080 # u64 0x8004808003808002 ) ) )
        ( slice_put_v128 o 16 ( nurl_v128_or
        ( nurl_v128_or
        ( __yuv_order p # u64 0x800F0E800D0C800B # u64 0x8080808080808080 )
        ( __yuv_order q # u64 0x8080808080808080 # u64 0x0504800302800100 ) )
        ( __yuv_order bb # u64 0x0780800680800580 # u64 0x8080098080088080 ) ) )
        ( slice_put_v128 o 32 ( nurl_v128_or
        ( __yuv_order q # u64 0x0A80090880070680 # u64 0x800F0E800D0C800B )
        ( __yuv_order bb # u64 0x800C80800B80800A # u64 0x0F80800E80800D80 ) ) )
        = x + x 16
    }
    ^ x
}

// Grey over its range to the full one.
@ __yuv_grey ( Slice u ) ly ( Slice u ) out i n YuvMatrix m → v {
    : ( Slice u ) a ( slice_prefix [u] ly n )
    : ( Slice u ) o ( slice_prefix [u] out n )
    : i32 base - 32768 * . m y0 . m ys
    : ~ i x 0
    ~ < x n { ( slice_put [u] o x ( __yuv_clamp >> + * # i32 ( slice_at [u] a x ) . m ys base 16 ) ) = x + x 1 }
}

// Row `y` of a w × h picture into its turned place. A quarter turn sends a
// row to a column.
@ __yuv_place ( Slice u ) row ( Slice u ) out i ch i w i h i y i turn b mirror → v {
    : i ow ? == & turn 1 0 w h
    : i oh ? == & turn 1 0 h w
    // where pixel 0 goes, and how far to pixel 1
    : ~ i ox ? == turn 0 0 ? == turn 1 - - h 1 y ? == turn 2 - w 1 y
    : i oy ? == turn 0 y ? == turn 1 0 ? == turn 2 - - h 1 y - w 1
    : ~ i dx ? == turn 0 1 ? == turn 2 -1 0
    : i dy ? == turn 1 1 ? == turn 3 -1 0
    ? mirror { = ox - - ow 1 ox = dx - 0 dx } {}
    : i step * + * dy ow dx ch
    : ~ i at * + * oy ow ox ch
    : ~ i x 0
    ~ < x w {
        : ~ i c 0
        ~ < c ch { ( slice_put [u] out + at c ( slice_at [u] row + * x ch c ) ) = c + c 1 }
        = at + at step
        = x + x 1
    }
}

// What a row is made with: room for each plane's row at full width and for what
// it is made of, and whether the matrix is a JPEG's.
: YuvWork { i room ( Vec u ) rows ( Vec i16 ) sums b jfif }

@ __yuv_work YuvPic f YuvMatrix m → YuvWork {
    // A plane at half size may come out one sample wider than the picture.
    : i room + . f width 2
    : YuvMatrix usual ( yuv_jfif )
    ^ @ YuvWork {
        room ( vec_zeroed [u] * room 7 ) ( vec_zeroed [i16] room )
        & & & == . m y0 . usual y0 == . m ys . usual ys == . m rv . usual rv & & == . m gu . usual gu == . m gv . usual gv == . m bu . usual bu
    }
}

// Row `row` of the picture into `to`.
@ __yuv_make YuvWork k YuvPic f ( Slice u ) y ( Slice u ) cb ( Slice u ) cr YuvMatrix m i ring i row ( Slice u ) to → v {
    : i w . f width
    : i room . k room
    : ( Slice u ) all ( slice_from_vec [u] . k rows )
    : ( Slice i16 ) sums ( slice_from_vec [i16] . k sums )
    : ( Slice u ) kb ( slice_window [u] all * room 4 room )
    : ( Slice u ) ly ( __yuv_row y f . f p0 row ring ( slice_window [u] all 0 room ) sums ( slice_window [u] all * room 6 room ) kb )
    ? == . f planes 1 { ( __yuv_grey ly to w m ) ^ } {}
    : ( Slice u ) lb ( __yuv_row cb f . f p1 row ring ( slice_window [u] all room room ) sums ( slice_window [u] all * room 3 room ) kb )
    : ( Slice u ) lr ( __yuv_row cr f . f p2 row ring ( slice_window [u] all * room 2 room ) sums ( slice_window [u] all * room 5 room ) kb )
    : i done ? . k jfif ( __yuv_rgb_jfif ly lb lr to w ) 0
    : i left - w done
    ( __yuv_rgb ( slice_window [u] ly done left ) ( slice_window [u] lb done left ) ( slice_window [u] lr done left ) ( slice_window [u] to * done 3 * left 3 ) left m )
}

// A picture that is made from its first row to its last while its planes come
// in. Of the planes the rows that are needed are enough: with `ring` a plane has
// `ring` times its `v` rows, and row `y` stands where `y` modulo that is. 0: the
// planes are whole.
: YuvRows { YuvPic pic YuvMatrix m i ring YuvWork work ( Vec u ) out i done }

@ yuv_rows YuvPic f YuvMatrix m i ring → YuvRows {
    ^ @ YuvRows { f m ring ( __yuv_work f m ) ( vec_zeroed [u] * * . f width . f height ? == . f planes 1 1 3 ) 0 }
}

// The rows up to `end`, those that are not made yet.
@ yuv_rows_to inout YuvRows r ( Slice u ) y ( Slice u ) cb ( Slice u ) cr i end → v {
    : i bytes * . . r pic width ? == . . r pic planes 1 1 3
    : ( Slice u ) picture ( slice_from_vec [u] . r out )
    ~ < . r done end {
        ( __yuv_make . r work . r pic y cb cr . r m . r ring . r done ( slice_window [u] picture * . r done bytes bytes ) )
        = . r done + . r done 1
    }
}

@ yuv_rows_image sink YuvRows r → Image {
    ^ ( image_of . . r pic width . . r pic height ? == . . r pic planes 1 1 3 . r out )
}

// The planes as a picture: one channel for a grey one, RGB for the others,
// turned `turn` quarters clockwise and then flipped left to right when
// `mirror`.
@ yuv_image YuvPic f ( Slice u ) y ( Slice u ) cb ( Slice u ) cr YuvMatrix m i turn b mirror → Image {
    : i w . f width
    : i h . f height
    ? & == & turn 3 0 ! mirror {
        : ~ YuvRows r ( yuv_rows f m 0 )
        ( yuv_rows_to r y cb cr h )
        ^ ( yuv_rows_image r )
    } {}
    : i ch ? == . f planes 1 1 3
    : b turned & turn 1
    : ( Vec u ) out ( vec_zeroed [u] * * w h ch )
    : ( Vec u ) one ( vec_zeroed [u] * w ch )
    : YuvWork k ( __yuv_work f m )
    : ~ i row 0
    ~ < row h {
        ( __yuv_make k f y cb cr m 0 row ( slice_from_vec [u] one ) )
        ( __yuv_place ( slice_from_vec [u] one ) ( slice_from_vec [u] out ) ch w h row & turn 3 mirror )
        = row + row 1
    }
    ^ ( image_of ? turned h w ? turned w h ch out )
}

// ── Smaller planes ──────────────────────────────────────────────────

// Planes of their own, all at the size asked for.
: YuvSmall { YuvPic pic ( Vec u ) data }

// The box each of `to` samples covers in `from`: its first sample, the
// weights of the first and the last in 1/4096 of a sample, and how many.
: YuvBox { i first i n i32 head i32 tail }

@ __yuv_spans i from i to → ( Vec YuvBox ) {
    : ( Vec YuvBox ) out ( vec_with_cap [YuvBox] to )
    : ~ i k 0
    ~ < k to {
        // the box in 1/4096 of a source sample
        : i a / * * k from 4096 to
        : i b / * * + k 1 from 4096 to
        : i first >> a 12
        : ~ i last >> - b 1 12
        ? >= last from { = last - from 1 } {}
        : i n + - last first 1
        : i head - * + first 1 4096 a
        : i tail - b * last 4096
        ( vec_push [YuvBox] out @ YuvBox { first n # i32 ? == n 1 - b a head # i32 ? == n 1 0 tail } )
        = k + k 1
    }
    ^ out
}

// `acc` += row · weight.
simd @ __yuv_box_add ( Slice i32 ) acc ( Slice u ) row i32 weight → v {
    : i n ( slice_len [u] row )
    : ( Slice i32 ) a ( slice_prefix [i32] acc n )
    : ~ i x 0
    ~ < x n { ( slice_put [i32] a x + ( slice_at [i32] a x ) * # i32 ( slice_at [u] row x ) weight ) = x + x 1 }
}

// So many rows of samples a sum of 32 bits holds.
: i __YUV_ROWS32 8421504

// Move what is in `acc` to `far`, which holds any number of rows.
@ __yuv_box_carry ( Slice i32 ) acc ( Slice i ) far → v {
    : ~ i x 0
    ~ < x ( slice_len [i] far ) {
        ( slice_put [i] far x + ( slice_at [i] far x ) # i ( slice_at [i32] acc x ) )
        ( slice_put [i32] acc x 0 )
        = x + x 1
    }
}

// The rows of a box as one row of sums in 1/4096, the way across: each
// output is the weighted sum of its box. `whole` has the rows that are in the
// box as a whole, `ends` the first and the last by their weights; `far`, not
// empty in a very high picture only, has more of the whole ones.
@ __yuv_box_across ( Slice i32 ) whole ( Slice i32 ) ends ( Slice i ) far ( Slice YuvBox ) spans i high ( Slice u ) out → v {
    : ~ i k 0
    : i n ( slice_len [YuvBox] spans )
    ~ < k n {
        : YuvBox s ( slice_at [YuvBox] spans k )
        : i last - + . s first . s n 1
        : ~ i full 0
        : ~ i part 0
        : ~ i x + . s first 1
        ~ < x last {
            = full + full # i ( slice_at [i32] whole x )
            = part + part # i ( slice_at [i32] ends x )
            = x + x 1
        }
        : ~ i more 0
        ? > ( slice_len [i] far ) 0 {
            = more + * ( slice_at [i] far . s first ) # i . s head * ( slice_at [i] far last ) # i . s tail
            = x + . s first 1
            ~ < x last { = more + more * 4096 ( slice_at [i] far x ) = x + x 1 }
        } {}
        : i left + * 4096 # i ( slice_at [i32] whole . s first ) # i ( slice_at [i32] ends . s first )
        : i right + * 4096 # i ( slice_at [i32] whole last ) # i ( slice_at [i32] ends last )
        : i sum + + * left # i . s head * right # i . s tail * 4096 + + * 4096 full part more
        : i wide + + # i . s head # i . s tail * 4096 ? > . s n 2 - . s n 2 0
        : i area * wide high
        ( slice_put [u] out k # u / + sum / area 2 area )
        = k + k 1
    }
}

@ __yuv_box_clear ( Slice i32 ) v → v {
    : ~ i x 0
    ~ < x ( slice_len [i32] v ) { ( slice_put [i32] v x 0 ) = x + x 1 }
}

// Plane `p` of a picture `f`, averaged to w × h, into `out`.
@ __yuv_box ( Slice u ) data YuvPic f YuvPlane p i w i h ( Slice u ) out → v {
    : ( Vec YuvBox ) xs ( __yuv_spans . p width w )
    : ( Vec YuvBox ) ys ( __yuv_spans . p height h )
    : ( Vec i32 ) whole_v ( vec_zeroed [i32] . p width )
    : ( Vec i32 ) ends_v ( vec_zeroed [i32] . p width )
    : ( Vec u ) keep_v ( vec_zeroed [u] . p width )
    : ( Slice i32 ) whole ( slice_from_vec [i32] whole_v )
    : ( Slice i32 ) ends ( slice_from_vec [i32] ends_v )
    : ( Vec i ) far_v ( vec_zeroed [i] ? > . p height __YUV_ROWS32 . p width 0 )
    : ( Slice i ) far ( slice_from_vec [i] far_v )
    : ~ i row 0
    ~ < row h {
        : YuvBox s ( vec_at [YuvBox] ys row )
        ( __yuv_box_clear whole )
        ( __yuv_box_clear ends )
        : ~ i k 0
        ~ < k ( slice_len [i] far ) { ( slice_put [i] far k 0 ) = k + k 1 }
        = k 0
        ~ < k . s n {
            ? & > k 0 == 0 % k __YUV_ROWS32 { ( __yuv_box_carry whole far ) } {}
            : ( Slice u ) line ( __yuv_line data p + . s first k 0 . f depth ( slice_from_vec [u] keep_v ) )
            ? & > k 0 < k - . s n 1 { ( __yuv_box_add whole line 1 ) } { ( __yuv_box_add ends line ? == k 0 . s head . s tail ) }
            = k + k 1
        }
        : i high + + # i . s head # i . s tail * 4096 ? > . s n 2 - . s n 2 0
        ( __yuv_box_across whole ends far ( slice_from_vec [YuvBox] xs ) high ( slice_window [u] out * row w w ) )
        = row + row 1
    }
}

// The picture at w × h, each sample the average of the box it covers, all
// planes at full size and eight bits. Meant for making a picture smaller.
@ yuv_shrink YuvPic f ( Slice u ) y ( Slice u ) cb ( Slice u ) cr i w i h → YuvSmall {
    : i one * w h
    : ( Vec u ) data ( vec_zeroed [u] * one . f planes )
    : ( Slice u ) all ( slice_from_vec [u] data )
    ( __yuv_box y f . f p0 w h ( slice_window [u] all 0 one ) )
    ? > . f planes 1 {
        ( __yuv_box cb f . f p1 w h ( slice_window [u] all one one ) )
        ( __yuv_box cr f . f p2 w h ( slice_window [u] all * one 2 one ) )
    } {}
    : YuvPlane p @ YuvPlane { 0 w w h 1 1 }
    ^ @ YuvSmall { @ YuvPic { w h . f planes 8 1 1 p @ YuvPlane { one w w h 1 1 } @ YuvPlane { * one 2 w w h 1 1 } } data }
}

// …as a picture.
@ yuv_small_image YuvSmall s YuvMatrix m i turn b mirror → Image {
    : ( Slice u ) all ( slice_from_vec [u] . s data )
    ^ ( yuv_image . s pic all all all m turn mirror )
}
