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
//   ( yuv_shrink pic y cb cr w h )           → YuvSmall   box-averaged planes
//   ( yuv_matrix code full )                 → YuvMatrix  by H.273 code point

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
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
simd @ __yuv_sums ( Slice u ) near ( Slice u ) far ( Slice i32 ) sums i n → v {
    : ( Slice u ) a ( slice_prefix [u] near n )
    : ( Slice u ) b ( slice_prefix [u] far n )
    : ( Slice i32 ) s ( slice_window [i32] sums 1 n )
    : ~ i x 0
    ~ < x n { ( slice_put [i32] s x + * # i32 ( slice_at [u] a x ) 3 # i32 ( slice_at [u] b x ) ) = x + x 1 }
    ( slice_put [i32] sums 0 ( slice_at [i32] sums 1 ) )
    ( slice_put [i32] sums + n 1 ( slice_at [i32] sums n ) )
}

// One row alone, its ends repeated the same way.
simd @ __yuv_lift ( Slice u ) near ( Slice i32 ) sums i n → v {
    : ( Slice u ) a ( slice_prefix [u] near n )
    : ( Slice i32 ) s ( slice_window [i32] sums 1 n )
    : ~ i x 0
    ~ < x n { ( slice_put [i32] s x # i32 ( slice_at [u] a x ) ) = x + x 1 }
    ( slice_put [i32] sums 0 ( slice_at [i32] sums 1 ) )
    ( slice_put [i32] sums + n 1 ( slice_at [i32] sums n ) )
}

// Each of them becomes two samples, three parts its own and one its left or
// right neighbour's.
simd @ __yuv_across ( Slice i32 ) sums ( Slice u ) out i n i32 left i32 right i32 down → v {
    : ( Slice i32 ) s ( slice_prefix [i32] sums + n 2 )
    : ( Slice u ) o ( slice_prefix [u] out * n 2 )
    : ~ i x 0
    ~ < x n {
        : i32 mid * ( slice_at [i32] s + x 1 ) 3
        ( slice_put [u] o * x 2 # u >> + + mid ( slice_at [i32] s x ) left down )
        ( slice_put [u] o + * x 2 1 # u >> + + mid ( slice_at [i32] s + x 2 ) right down )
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
// rounded to eight bits into `keep`.
@ __yuv_line ( Slice u ) data YuvPlane p i y i depth ( Slice u ) keep → ( Slice u ) {
    ? <= depth 8 { ^ ( slice_window [u] data + . p off * y . p stride . p width ) } {}
    : ( Slice u ) from ( slice_window [u] data + . p off * y . p stride * . p width 2 )
    : i half << 1 - depth 9
    : ~ i x 0
    ~ < x . p width {
        : i v >> + ( slice_u16_le from * x 2 ) half - depth 8
        ( slice_put [u] keep x # u ? > v 255 255 v )
        = x + x 1
    }
    ^ ( slice_prefix [u] keep . p width )
}

// Row `y` of the picture out of plane `p`, at full width, into `out`. `sums`
// holds the plane's width and two more, `ka` and `kb` its width each.
@ __yuv_row ( Slice u ) data YuvPic f YuvPlane p i y ( Slice u ) out ( Slice i32 ) sums ( Slice u ) ka ( Slice u ) kb → v {
    : i cw . p width
    : b two_across & == * . p h 2 . f hmax > cw 2
    : b two_down == * . p v 2 . f vmax
    : b full_down == . p v . f vmax
    : i sy ? two_down / y 2 / * y . p v . f vmax
    : ( Slice u ) near ( __yuv_line data p sy . f depth ka )
    ? & == . p h . f hmax full_down {
        : i _c ( slice_copy [u] out near )
        ^
    } {}
    ? & two_across full_down {
        ( __yuv_lift near sums cw )
        ( __yuv_across sums out cw 1 2 2 )
        ^
    } {}
    : i fy + sy ? == & y 1 0 -1 1
    ? & two_down | two_across == . p h . f hmax {
        : ( Slice u ) far ( __yuv_line data p ? | < fy 0 >= fy . p height sy fy . f depth kb )
        ? two_across {
            ( __yuv_sums near far sums cw )
            ( __yuv_across sums out cw 8 7 4 )
        } { ( __yuv_down near far out cw ? == & y 1 0 1 2 ) }
        ^
    } {}
    : ~ i x 0
    ~ < x . f width {
        ( slice_put [u] out x ( slice_at [u] near / * x . p h . f hmax ) )
        = x + x 1
    }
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

// The planes as a picture: one channel for a grey one, RGB for the others,
// turned `turn` quarters clockwise and then flipped left to right when
// `mirror`.
@ yuv_image YuvPic f ( Slice u ) y ( Slice u ) cb ( Slice u ) cr YuvMatrix m i turn b mirror → Image {
    : i w . f width
    : i h . f height
    : i ch ? == . f planes 1 1 3
    : b turned & turn 1
    : ( Vec u ) out ( vec_zeroed [u] * * w h ch )
    : ( Slice u ) o ( slice_from_vec [u] out )
    // A plane at half size may come out one sample wider than the picture.
    : i room + w 2
    : ( Vec u ) rows ( vec_zeroed [u] * room 5 )
    : ( Vec u ) rgb ( vec_zeroed [u] * w ch )
    : ( Vec i32 ) sums_v ( vec_zeroed [i32] room )
    : ( Slice u ) all ( slice_from_vec [u] rows )
    : ( Slice u ) ly ( slice_window [u] all 0 room )
    : ( Slice u ) lb ( slice_window [u] all room room )
    : ( Slice u ) lr ( slice_window [u] all * room 2 room )
    : ( Slice u ) ka ( slice_window [u] all * room 3 room )
    : ( Slice u ) kb ( slice_window [u] all * room 4 room )
    : ( Slice i32 ) sums ( slice_from_vec [i32] sums_v )
    : b straight & == & turn 3 0 ! mirror
    : ~ i row 0
    ~ < row h {
        : ( Slice u ) to ? straight ( slice_window [u] o * * row w ch * w ch ) ( slice_from_vec [u] rgb )
        ( __yuv_row y f . f p0 row ly sums ka kb )
        ? == ch 1 { ( __yuv_grey ly to w m ) } {
            ( __yuv_row cb f . f p1 row lb sums ka kb )
            ( __yuv_row cr f . f p2 row lr sums ka kb )
            ( __yuv_rgb ly lb lr to w m )
        }
        ? ! straight { ( __yuv_place to o ch w h row & turn 3 mirror ) } {}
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
            : ( Slice u ) line ( __yuv_line data p + . s first k . f depth ( slice_from_vec [u] keep_v ) )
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
