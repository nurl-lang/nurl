// image/jpeg_enc.nu — baseline JPEG (JFIF) encode.
//
// Writes the interoperable core of the format: baseline sequential DCT,
// 8-bit, Huffman-coded with the ITU T.81 Annex K standard tables, Annex K
// quantisation tables scaled by a libjpeg-style quality factor (1–100).
// Greyscale images (1/2 channels) encode as one component; colour (3/4)
// as YCbCr with 4:4:4, 4:2:2 or 4:2:0 subsampling — chroma is box-averaged
// before encoding. Alpha channels are dropped. Colour conversion, averaging,
// transform (jpeg_fdct.nu) and rounding are the reference library's, so the
// coded data is the same as libjpeg-turbo writes for the same pixels.
//
//   ( jpeg_encode im 90 )          → ( Vec u )   4:2:0 below quality 90,
//                                                4:4:4 from 90 up
//   ( jpeg_encode_sub im 85 2 )    → ( Vec u )   subsampling forced:
//                                                0 = 4:4:4, 1 = 4:2:2, 2 = 4:2:0
//
// A decode→encode→decode round trip stays within normal JPEG loss for the
// chosen quality; the output decodes in libjpeg/Pillow and in this
// package's own jpeg_decode.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/bytes.nu`
$ `core.nu`
$ `jpeg_std.nu`
$ `jpeg_fdct.nu`

// ── Tables ────────────────────────────────────────────────────────────

// Base quantisation tables, natural (row-major) order.
@ __jpe_qbase_luma → ( Vec i ) {
    ^ ( jpeg_ints `16 11 10 16 24 40 51 61 12 12 14 19 26 58 60 55 14 13 16 24 40 57 69 56 14 17 22 29 51 87 80 62 18 22 37 56 68 109 103 77 24 35 55 64 81 104 113 92 49 64 78 87 103 121 120 101 72 92 95 98 112 100 103 99` )
}

@ __jpe_qbase_chroma → ( Vec i ) {
    ^ ( jpeg_ints `17 18 24 47 99 99 99 99 18 21 26 66 99 99 99 99 24 26 56 99 99 99 99 99 47 66 99 99 99 99 99 99 99 99 99 99 99 99 99 99 99 99 99 99 99 99 99 99 99 99 99 99 99 99 99 99 99 99 99 99 99 99 99 99` )
}

// A Huffman table by symbol: the code, shifted up by five, and its length.
// `t` as in jpeg_std_bits.
@ __jpe_codes i t → ( Vec i ) {
    : ( Vec i ) out ( vec_zeroed [i] 256 )
    : ( Vec i ) bits ( jpeg_std_bits t )
    : ( Vec i ) vals ( jpeg_std_symbols t )
    : ~ i code 0
    : ~ i k 0
    : ~ i len 1
    ~ <= len 16 {
        : ~ i c 0
        ~ < c ( vec_at [i] bits - len 1 ) {
            ( vec_put [i] out ( vec_at [i] vals k ) | << code 5 len )
            = code + code 1
            = k + k 1
            = c + c 1
        }
        = code << code 1
        = len + len 1
    }
    ^ out
}

// libjpeg quality scaling: 1..100 → per-entry scale, clamped to 1..255.
@ __jpe_scale_q ( Vec i ) base i quality → ( Vec i ) {
    : i q ? < quality 1 1 ? > quality 100 100 quality
    : i sf ? < q 50 / 5000 q - 200 * 2 q
    : ( Vec i ) out ( vec_with_cap [i] 64 )
    ~ x base {
        : i v / + * x sf 50 100
        ( vec_push [i] out ? < v 1 1 ? > v 255 255 v )
    }
    ^ out
}

// ── Encoder state ─────────────────────────────────────────────────────

// One of the two sets of tables, luma's and chroma's.
: JTables {
    ( Vec i ) quant  // natural order
    ( Vec i32 ) per  // the same for jfdct_block
    ( Vec i ) dc
    ( Vec i ) ac
}

@ __jpe_tables i quality b chroma → JTables {
    : ( Vec i ) quant ( __jpe_scale_q ? chroma ( __jpe_qbase_chroma ) ( __jpe_qbase_luma ) quality )
    ^ @ JTables { quant ( jfdct_divisors quant ) ( __jpe_codes ? chroma 1 0 ) ( __jpe_codes ? chroma 5 4 ) }
}

// The encoder's state: a plain value on jpeg_encode_sub's stack, which
// every stage borrows `inout`; the compiler drops its tables when the
// encode returns, and the finished stream moves out.
: JEnc {
    ( Vec u ) out
    i acc  // bits not written yet, the last one at bit 0
    i cnt  // how many
    JTables luma
    JTables chroma
    ( Vec i ) zz
    ( Vec i32 ) work  // for jfdct_block; the block's coefficients come first
}

// ── Bit writer (MSB first, 0xFF byte-stuffed) ─────────────────────────

// The n low bits of v, 1 to 27 of them.
inline @ __jpe_put inout JEnc e i v i n → v {
    = . e acc | << . e acc n v
    = . e cnt + . e cnt n
    ? >= . e cnt 32 { ( __jpe_spill e ) } {}
}

// Write the 32 oldest bits.
@ __jpe_spill inout JEnc e → v {
    = . e cnt - . e cnt 32
    : i w & >> . e acc . e cnt 4294967295
    : ( Vec u ) out . e out
    : ~ i k 24
    ~ >= k 0 {
        : i b & >> w k 255
        ( vec_push [u] out # u b )
        ? == b 255 { ( vec_push [u] out # u 0 ) } {}
        = k - k 8
    }
}

// What is left, filled up with ones to a whole byte.
@ __jpe_flush inout JEnc e → v {
    : i fill & - 0 . e cnt 7
    = . e acc | << . e acc fill - << 1 fill 1
    = . e cnt + . e cnt fill
    ~ > . e cnt 0 {
        = . e cnt - . e cnt 8
        : i b & >> . e acc . e cnt 255
        ( vec_push [u] . e out # u b )
        ? == b 255 { ( vec_push [u] . e out # u 0 ) } {}
    }
}

// ── Entropy-code one quantised block ──────────────────────────────────

// How many bits |v| takes.
inline @ __jpe_nbits i v → i { ^ - 64 # i ( nurl_clz # u64 ? < v 0 - 0 v v ) }

// v's own bits after its size: itself, or one less when it is negative.
inline @ __jpe_own i v i size → i { ^ & + v >> v 63 - << 1 size 1 }

// The block in `work`, row after row, its DC coefficient as the difference
// from `pred`; the DC coefficient itself is handed back.
@ __jpe_code_block inout JEnc e JTables t i pred → i {
    : ( Slice i32 ) q ( slice_prefix [i32] ( slice_from_vec [i32] . e work ) 64 )
    : ( Slice i ) zz ( slice_prefix [i] ( slice_from_vec [i] . e zz ) 64 )
    : ( Slice i ) ac ( slice_prefix [i] ( slice_from_vec [i] . t ac ) 256 )
    : i dc # i ( slice_at [i32] q 0 )
    : i diff - dc pred
    : i ds ( __jpe_nbits diff )
    : i dcode ( vec_at [i] . t dc ds )
    ( __jpe_put e | << >> dcode 5 ds ( __jpe_own diff ds ) + & dcode 31 ds )
    : ~ i run 0
    : ~ i z 1
    ~ < z 64 {
        : i v # i ( slice_at [i32] q & ( slice_at [i] zz z ) 63 )
        ? == v 0 { = run + run 1 } {
            ~ >= run 16 {
                : i zrl ( slice_at [i] ac 240 )
                ( __jpe_put e >> zrl 5 & zrl 31 )
                = run - run 16
            }
            : i size ( __jpe_nbits v )
            : i code ( slice_at [i] ac & | << run 4 size 255 )
            ( __jpe_put e | << >> code 5 size ( __jpe_own v size ) + & code 31 size )
            = run 0
        }
        = z + z 1
    }
    ? > run 0 { : i eob ( slice_at [i] ac 0 ) ( __jpe_put e >> eob 5 & eob 31 ) } {}
    ^ dc
}

// ── Headers ───────────────────────────────────────────────────────────

@ __jpe_marker ( Vec u ) out i m → v {
    ( vec_push [u] out 255 ) ( vec_push [u] out m )
}

@ __jpe_headers inout JEnc e i W i H i nc i hs i vs → v {
    : ( Vec u ) out . e out
    ( __jpe_marker out 216 )  // SOI
    // APP0 JFIF
    ( __jpe_marker out 224 )
    ( _push_u16be out 16 )
    ( bytes_extend_str out `JFIF` )
    ( vec_push [u] out 0 ) ( vec_push [u] out 1 ) ( vec_push [u] out 1 )
    ( vec_push [u] out 0 )
    ( _push_u16be out 1 ) ( _push_u16be out 1 )
    ( vec_push [u] out 0 ) ( vec_push [u] out 0 )
    // DQT (luma; chroma too when colour)
    ( __jpe_marker out 219 )
    ( _push_u16be out + 2 * + 1 64 ? == nc 3 { 2 } { 1 } )
    ( vec_push [u] out 0 )
    : ~ i z 0
    ~ < z 64 { ( vec_push [u] out # u ( vec_at [i] . . e luma quant ( vec_at [i] . e zz z ) ) ) = z + z 1 }
    ? == nc 3 {
        ( vec_push [u] out 1 )
        : ~ i z2 0
        ~ < z2 64 { ( vec_push [u] out # u ( vec_at [i] . . e chroma quant ( vec_at [i] . e zz z2 ) ) ) = z2 + z2 1 }
    } {}
    // SOF0
    ( __jpe_marker out 192 )
    ( _push_u16be out + 8 * nc 3 )
    ( vec_push [u] out 8 )
    ( _push_u16be out H )
    ( _push_u16be out W )
    ( vec_push [u] out nc )
    ( vec_push [u] out 1 )
    ( vec_push [u] out | << hs 4 vs )
    ( vec_push [u] out 0 )
    ? == nc 3 {
        ( vec_push [u] out 2 ) ( vec_push [u] out 17 ) ( vec_push [u] out 1 )
        ( vec_push [u] out 3 ) ( vec_push [u] out 17 ) ( vec_push [u] out 1 )
    } {}
    // DHT
    ( __jpe_dht e 0 0 ( jpeg_std_bits 0 ) ( jpeg_std_symbols 0 ) )
    ( __jpe_dht e 1 0 ( jpeg_std_bits 4 ) ( jpeg_std_symbols 4 ) )
    ? == nc 3 {
        ( __jpe_dht e 0 1 ( jpeg_std_bits 1 ) ( jpeg_std_symbols 0 ) )
        ( __jpe_dht e 1 1 ( jpeg_std_bits 5 ) ( jpeg_std_symbols 5 ) )
    } {}
    // SOS
    ( __jpe_marker out 218 )
    ( _push_u16be out + 6 * nc 2 )
    ( vec_push [u] out nc )
    ( vec_push [u] out 1 ) ( vec_push [u] out 0 )
    ? == nc 3 {
        ( vec_push [u] out 2 ) ( vec_push [u] out 17 )
        ( vec_push [u] out 3 ) ( vec_push [u] out 17 )
    } {}
    ( vec_push [u] out 0 ) ( vec_push [u] out 63 ) ( vec_push [u] out 0 )
}

// One DHT segment.
@ __jpe_dht inout JEnc e i class i id ( Vec i ) bits ( Vec i ) vals → v {
    : ( Vec u ) out . e out
    : i nv ( vec_len [i] vals )
    ( __jpe_marker out 196 )
    ( _push_u16be out + + 2 17 nv )
    ( vec_push [u] out | << class 4 id )
    : ~ i L 0
    ~ < L 16 { ( vec_push [u] out # u ( vec_at [i] bits L ) ) = L + L 1 }
    : ~ i k 0
    ~ < k nv { ( vec_push [u] out # u ( vec_at [i] vals k ) ) = k + k 1 }
}

// ── Planes ────────────────────────────────────────────────────────────

// Luma and the two colour differences of one row of RGB samples `ch` apart,
// in 16-bit fixed point.
inline @ __jpe_row ( Slice u ) rgb i ch ( Slice u ) y ( Slice u ) cb ( Slice u ) cr i w → v {
    : ( Slice u ) s ( slice_prefix [u] rgb * w ch )
    : ( Slice u ) oy ( slice_prefix [u] y w )
    : ( Slice u ) ob ( slice_prefix [u] cb w )
    : ( Slice u ) or ( slice_prefix [u] cr w )
    : ~ i x 0
    ~ < x w {
        : i32 r # i32 ( slice_at [u] s * x ch )
        : i32 g # i32 ( slice_at [u] s + * x ch 1 )
        : i32 b # i32 ( slice_at [u] s + * x ch 2 )
        ( slice_put [u] oy x # u >> + + + * r 19595 * g 38470 * b 7471 32768 16 )
        // half the range up, and just under one half to round by
        ( slice_put [u] ob x # u >> + + + * r -11059 * g -21709 * b 32768 8421375 16 )
        ( slice_put [u] or x # u >> + + + * r 32768 * g -27439 * b -5329 8421375 16 )
        = x + x 1
    }
}

simd @ __jpe_row3 ( Slice u ) rgb ( Slice u ) y ( Slice u ) cb ( Slice u ) cr i w → v { ( __jpe_row rgb 3 y cb cr w ) }

simd @ __jpe_row4 ( Slice u ) rgb ( Slice u ) y ( Slice u ) cb ( Slice u ) cr i w → v { ( __jpe_row rgb 4 y cb cr w ) }

// Averages of two samples, and of two by two. Halves go down and up by
// turns, so that no picture gets lighter.
simd @ __jpe_halve ( Slice u ) a ( Slice u ) out i n → v {
    : ( Slice u ) s ( slice_prefix [u] a * n 2 )
    : ( Slice u ) o ( slice_prefix [u] out n )
    : ~ i x 0
    ~ < x n {
        : i32 sum + # i32 ( slice_at [u] s * x 2 ) # i32 ( slice_at [u] s + * x 2 1 )
        ( slice_put [u] o x # u >> + sum # i32 & x 1 1 )
        = x + x 1
    }
}

simd @ __jpe_quarter ( Slice u ) a ( Slice u ) b ( Slice u ) out i n → v {
    : ( Slice u ) s ( slice_prefix [u] a * n 2 )
    : ( Slice u ) t ( slice_prefix [u] b * n 2 )
    : ( Slice u ) o ( slice_prefix [u] out n )
    : ~ i x 0
    ~ < x n {
        : i32 up + # i32 ( slice_at [u] s * x 2 ) # i32 ( slice_at [u] s + * x 2 1 )
        : i32 low + # i32 ( slice_at [u] t * x 2 ) # i32 ( slice_at [u] t + * x 2 1 )
        ( slice_put [u] o x # u >> + + up low # i32 + 1 & x 1 2 )
        = x + x 1
    }
}

// The last sample of a row again up to its end.
@ __jpe_stretch ( Slice u ) row i w → v {
    : u last ( slice_at [u] row - w 1 )
    : ~ i x w
    ~ < x ( slice_len [u] row ) { ( slice_put [u] row x last ) = x + x 1 }
}

// The planes a picture is coded from, each whole blocks wide and high.
: JPlanes { ( Vec u ) y ( Vec u ) cb ( Vec u ) cr i y_w i c_w }

@ __jpe_planes Image im i hs i vs i mcux i mcuy b grey → JPlanes {
    : i w . im width
    : i h . im height
    : i ch . im channels
    : i y_w * * mcux hs 8
    : i y_h * * mcuy vs 8
    : i c_w ? grey 0 * mcux 8
    : i c_h ? grey 0 * mcuy 8
    : JPlanes p @ JPlanes { ( vec_zeroed [u] * y_w y_h ) ( vec_zeroed [u] * c_w c_h ) ( vec_zeroed [u] * c_w c_h ) y_w c_w }
    : ( Slice u ) px ( slice_from_vec [u] . im data )
    : ( Slice u ) y ( slice_from_vec [u] . p y )
    // two rows of each difference at full size, averaged as they fill up
    : ( Vec u ) wide ( vec_zeroed [u] ? grey 0 * 4 y_w )
    : ( Slice u ) full ( slice_from_vec [u] wide )
    : ~ i r 0
    ~ < r h {
        : ( Slice u ) src ( slice_window [u] px * r * w ch * w ch )
        : ( Slice u ) row ( slice_window [u] y * r y_w y_w )
        ? grey {
            : ~ i x 0
            ~ < x w { ( slice_put [u] row x ( slice_at [u] src * x ch ) ) = x + x 1 }
        } {
            : i at * & r - vs 1 * 2 y_w
            : ( Slice u ) b ( slice_window [u] full at y_w )
            : ( Slice u ) c ( slice_window [u] full + at y_w y_w )
            ? == ch 3 { ( __jpe_row3 src row b c w ) } { ( __jpe_row4 src row b c w ) }
            ( __jpe_stretch b w )
            ( __jpe_stretch c w )
            : b last == + r 1 h
            ? | last == & r - vs 1 - vs 1 { ( __jpe_chroma p full / r vs hs vs & last == & r - vs 1 0 ) } {}
        }
        ( __jpe_stretch row w )
        = r + r 1
    }
    ( __jpe_deepen y y_w h y_h )
    ? ! grey {
        ( __jpe_deepen ( slice_from_vec [u] . p cb ) c_w / + h - vs 1 vs c_h )
        ( __jpe_deepen ( slice_from_vec [u] . p cr ) c_w / + h - vs 1 vs c_h )
    } {}
    ^ p
}

// Row `r` of both chroma planes, from the one or two rows in `full`. `lone`:
// the picture ended after the first of two, which then stands for both.
@ __jpe_chroma JPlanes p ( Slice u ) full i r i hs i vs b lone → v {
    : i w . p c_w
    : i step . p y_w
    : ~ i k 0
    ~ < k 2 {
        : ( Slice u ) out ( slice_window [u] ( slice_from_vec [u] ? == k 0 . p cb . p cr ) * r w w )
        : ( Slice u ) a ( slice_window [u] full * k step step )
        ? == hs 1 { : i _n ( slice_copy [u] out a ) } {
            ? == vs 1 { ( __jpe_halve a out w ) } { ( __jpe_quarter a ? lone a ( slice_window [u] full * + 2 k step step ) out w ) }
        }
        = k + k 1
    }
}

// The last of `have` rows again up to `want` of them.
@ __jpe_deepen ( Slice u ) plane i w i have i want → v {
    : ~ i r have
    ~ < r want {
        : i _n ( slice_copy [u] ( slice_window [u] plane * r w w ) ( slice_window [u] plane * - r 1 w w ) )
        = r + r 1
    }
}

// ── Public entry ──────────────────────────────────────────────────────

// Transform and code the block at `at` of a plane.
inline @ __jpe_block inout JEnc e JTables t ( Slice u ) plane i at i stride i pred → i {
    ( jfdct_block plane at stride ( slice_from_vec [i32] . t per ) ( slice_from_vec [i32] . e work ) )
    ^ ( __jpe_code_block e t pred )
}

// A block outside the picture that fills up its MCU: no difference from the
// one before it, and nothing else.
@ __jpe_no_block inout JEnc e JTables t → v {
    : i dc ( vec_at [i] . t dc 0 )
    ( __jpe_put e >> dc 5 & dc 31 )
    : i eob ( vec_at [i] . t ac 0 )
    ( __jpe_put e >> eob 5 & eob 31 )
}

// subsamp: 0 = 4:4:4, 1 = 4:2:2, 2 = 4:2:0 (ignored for greyscale).
@ jpeg_encode_sub Image im i quality i subsamp → ( Vec u ) {
    : i w . im width
    : i h . im height
    ? || <= w 0 <= h 0 { ^ ( vec_new [u] ) } {}
    : b grey <= . im channels 2
    : i nc ? grey 1 3
    : i hs ? | grey == subsamp 0 1 2
    : i vs ? & ! grey == subsamp 2 2 1
    : i mcux / + w - * hs 8 1 * hs 8
    : i mcuy / + h - * vs 8 1 * vs 8
    // blocks of luma that hold some of the picture
    : i across / + w 7 8
    : i down / + h 7 8
    : ~ JEnc e @ JEnc {
        ( vec_with_cap [u] + 1024 / * w h 4 ) 0 0
        ( __jpe_tables quality F ) ( __jpe_tables quality T )
        ( jpeg_zigzag ) ( vec_zeroed [i32] 128 )
    }
    ( __jpe_headers e w h nc hs vs )
    : JPlanes p ( __jpe_planes im hs vs mcux mcuy grey )
    : ( Slice u ) y ( slice_from_vec [u] . p y )
    : ( Slice u ) cb ( slice_from_vec [u] . p cb )
    : ( Slice u ) cr ( slice_from_vec [u] . p cr )
    : JTables luma . e luma
    : JTables chroma . e chroma
    : i y_w . p y_w
    : i c_w . p c_w
    : ~ i dc_y 0
    : ~ i dc_b 0
    : ~ i dc_r 0
    : ~ i my 0
    ~ < my mcuy {
        : ~ i mx 0
        ~ < mx mcux {
            : ~ i by * my vs
            ~ < by * + my 1 vs {
                : ~ i bx * mx hs
                ~ < bx * + mx 1 hs {
                    ? & < bx across < by down { = dc_y ( __jpe_block e luma y * 8 + * by y_w bx y_w dc_y ) } { ( __jpe_no_block e luma ) }
                    = bx + bx 1
                }
                = by + by 1
            }
            ? ! grey {
                : i at * 8 + * my c_w mx
                = dc_b ( __jpe_block e chroma cb at c_w dc_b )
                = dc_r ( __jpe_block e chroma cr at c_w dc_r )
            } {}
            = mx + mx 1
        }
        = my + my 1
    }
    ( __jpe_flush e )
    ( __jpe_marker . e out 217 )  // EOI
    // the stream moves out of the encoder, not copied
    ^ . e out
}

// Quality-driven default: 4:2:0 below 90, 4:4:4 from 90 up (mirrors what
// mainstream encoders pick at high quality).
@ jpeg_encode Image im i quality → ( Vec u ) {
    ^ ( jpeg_encode_sub im quality ? >= quality 90 { 0 } { 2 } )
}
