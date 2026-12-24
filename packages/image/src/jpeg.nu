// image/jpeg.nu — JPEG decode: sequential and progressive (Huffman).
//
// Supports the JPEGs real encoders emit: 8-bit precision, Huffman coding,
// one component (grey) or three (YCbCr → RGB), any sampling factors from 1
// to 4, restart intervals, sequential frames (SOF0 / SOF1) in one scan or
// several, and progressive ones (SOF2) with spectral selection and
// successive approximation. The integer inverse DCT, the triangular chroma
// upsampling and the fixed-point colour conversion are the reference
// library's, so the pixels are the ones libjpeg, libjpeg-turbo and Pillow
// give by default, bit for bit.
//
//   ( jpeg_decode buf )            → ?Image
//   ( jpeg_info data )             → ?JpegInfo   size and planes, no decoding
//   ( jpeg_decode_into data f dst ) → i          the YCbCr planes, laid out as
//                                                `f` says: 0 failed, 1 whole,
//                                                2 the data ended early
//   ( jpeg_planes_image dst f )    → Image       those planes as a picture
//
// A video of JPEGs decodes each into one buffer it keeps, with no RGB in
// between: that is what the last three are for.
//
// Not supported (a clean None, with the reason in image_error): arithmetic
// coding, 12 bit, lossless and hierarchical frames, four components.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `core.nu`
$ `jpeg_std.nu`
$ `jpeg_bits.nu`
$ `jpeg_idct.nu`
$ `yuv.nu`

// More samples than this are refused before anything is allocated.
: i JPEG_MAX_PIXELS 67108864

// More scans than any encoder makes: a scan of a few bytes may walk every
// block of the picture, so their number is bounded.
: i JPEG_MAX_SCANS 100

// A JPEG's size and where each of its planes lies in one buffer of `size`
// bytes, padded to whole blocks.
: JpegInfo { YuvPic pic i size b progressive }

// A component as the scans see it.
: JComp {
    i id
    i tq  // its quantisation table
    i td  // its Huffman tables in this scan, DC and
    i ta  // AC
    i pred  // the last DC value
    i bw  // blocks in a row and in a column, padded to whole MCUs
    i bh
    i coefs  // its first coefficient in Jpeg.coefs
}

// The decoder's state: a plain value on jpeg_decode_into's stack, which
// every stage borrows `inout`. `data` is a view of the caller's bytes.
: Jpeg {
    ( Slice u ) data
    JpegInfo info
    ( Vec JComp ) comp
    ( Vec i32 ) qt  // four tables of 64, natural order
    ( Vec i32 ) huff  // eight tables, four DC then four AC
    i known  // bit t: Huffman table t is defined
    ( Vec i ) zz  // zigzag place to natural order, 16 past the end
    ( Vec i16 ) coefs  // progressive: every component's blocks
    i restart
    // the scan
    ( Vec i ) scomp
    i ss i se i ah i al
    i eobrun
    b short  // some scan's data ended before its blocks did
    i seen  // bit k: some scan of component k was decoded
}

@ __jpg_u16 ( Slice u ) d i p → i { ^ | << ( slice_byte d p ) 8 ( slice_byte d + p 1 ) }

// ── The frame header ────────────────────────────────────────────────

@ __jpg_mcus i size i max → i { ^ / + size - * max 8 1 * max 8 }

@ __jpg_plane_of YuvPic f i h i v i off → YuvPlane {
    ^ @ YuvPlane {
        off * * ( __jpg_mcus . f width . f hmax ) h 8
        / + * . f width h - . f hmax 1 . f hmax
        / + * . f height v - . f vmax 1 . f vmax
        h v
    }
}

// Its rows in the buffer, the padding included.
@ __jpg_rows YuvPic f YuvPlane p → i { ^ * * ( __jpg_mcus . f height . f vmax ) . p v 8 }

// A start-of-frame segment's payload at `dp`.
@ __jpg_sof ( Slice u ) d i dp i dend b progressive → ?JpegInfo {
    : i h ( __jpg_u16 d + dp 1 )
    : i w ( __jpg_u16 d + dp 3 )
    : i nc ( slice_byte d + dp 5 )
    ? | | | | != 8 ( slice_byte d dp ) < w 1 < h 1 > * w h JPEG_MAX_PIXELS & != nc 1 != nc 3 { ^ @ ?JpegInfo { F } } {}
    ? > + + dp 6 * nc 3 dend { ^ @ ?JpegInfo { F } } {}
    : YuvPlane none @ YuvPlane { 0 0 0 0 1 1 }
    : ~ YuvPic f @ YuvPic { w h nc 8 1 1 none none none }
    : ~ i c 0
    ~ < c nc {
        : i hv ( slice_byte d + + dp 7 * c 3 )
        : i ch >> hv 4
        : i cv & hv 15
        ? | | | < ch 1 > ch 4 | < cv 1 > cv 4 > ( slice_byte d + + dp 8 * c 3 ) 3 { ^ @ ?JpegInfo { F } } {}
        ? > ch . f hmax { = . f hmax ch } {}
        ? > cv . f vmax { = . f vmax cv } {}
        = c + c 1
    }
    // A single component is coded block by block whatever factors it names.
    ? == nc 1 { = . f hmax 1 = . f vmax 1 } {}
    : ~ i size 0
    = c 0
    ~ < c nc {
        : i hv ? == nc 1 17 ( slice_byte d + + dp 7 * c 3 )
        : YuvPlane p ( __jpg_plane_of f >> hv 4 & hv 15 size )
        = size + size * . p stride ( __jpg_rows f p )
        ? == c 0 { = . f p0 p } { ? == c 1 { = . f p1 p } { = . f p2 p } }
        = c + c 1
    }
    ^ @ ?JpegInfo { T @ JpegInfo { f size progressive } }
}

// The blocks any JPEG of the picture has. A scan of several components codes
// some more, the padding, and scans of one do not.
@ __jpg_blocks YuvPic f → i {
    : ~ i n 0
    : ~ i k 0
    ~ < k . f planes {
        : YuvPlane p ( yuv_plane f k )
        = n + n * / + . p width 7 8 / + . p height 7 8
        = k + k 1
    }
    ^ n
}

// ── Walking the segments ────────────────────────────────────────────

// The segment at or after `p`: its marker, payload and end. `code` 0: the
// bytes there are no segment.
: JSeg { i code i dp i dend }

@ __jpg_segment ( Slice u ) d i from → JSeg {
    : i n ( slice_len [u] d )
    : JSeg bad @ JSeg { 0 0 0 }
    : ~ i p from
    ? != 255 ( slice_byte d p ) { ^ bad } {}
    ~ & < p n == 255 ( slice_byte d p ) { = p + p 1 }
    ? >= p n { ^ bad } {}
    : i m ( slice_byte d p )
    // TEM, RSTn, SOI and EOI stand alone
    ? | | == m 1 & >= m 208 <= m 217 == m 0 { ^ @ JSeg { m + p 1 + p 1 } } {}
    : i len ( __jpg_u16 d + p 1 )
    ? | < len 2 > + + p 1 len n { ^ bad } {}
    ^ @ JSeg { m + p 3 + + p 1 len }
}

@ __jpg_is_sof i m → b { ^ & & >= m 192 <= m 207 & & != m 196 != m 200 != m 204 }

@ jpeg_info ( Slice u ) d → ?JpegInfo {
    ? | != 255 ( slice_byte d 0 ) != 216 ( slice_byte d 1 ) { = __img_err `not a JPEG` ^ @ ?JpegInfo { F } } {}
    : ~ i p 2
    ~ T {
        : JSeg g ( __jpg_segment d p )
        ? | == . g code 0 == . g code 217 { = __img_err `JPEG: corrupt or unsupported stream` ^ @ ?JpegInfo { F } } {}
        ? ( __jpg_is_sof . g code ) {
            ? > . g code 194 {
                = __img_err `JPEG: unsupported coding (arithmetic, 12-bit or lossless)`
                ^ @ ?JpegInfo { F }
            } {}
            : ?JpegInfo f ( __jpg_sof d . g dp . g dend == . g code 194 )
            ?? f {
                T x → {
                    // Every block takes at least a bit, so a few bytes that
                    // name a huge picture allocate nothing.
                    ? > ( __jpg_blocks . x pic ) * ( slice_len [u] d ) 8 {
                        = __img_err `JPEG: too little data for the size it names`
                        ^ @ ?JpegInfo { F }
                    } {}
                }
                F → { = __img_err `JPEG: unsupported frame (precision, size, components or sampling)` }
            }
            ^ f
        } {}
        = p . g dend
    }
    ^ @ ?JpegInfo { F }
}

@ __jpg_dqt inout Jpeg j i dp i dend → b {
    : ~ i p dp
    ~ < p dend {
        : i pq >> ( slice_byte . j data p ) 4
        : i tq & ( slice_byte . j data p ) 15
        : i one ? == pq 0 1 2
        ? | | > pq 1 > tq 3 > + + p 1 * 64 one dend { ^ F } {}
        : ~ i k 0
        ~ < k 64 {
            : i at + + p 1 * k one
            : i val ? == pq 0 ( slice_byte . j data at ) ( __jpg_u16 . j data at )
            ( vec_put [i32] . j qt + * tq 64 ( vec_at [i] . j zz k ) # i32 val )
            = k + k 1
        }
        = p + + p 1 * 64 one
    }
    ^ T
}

@ __jpg_dht inout Jpeg j i dp i dend → b {
    : ~ i p dp
    ~ < p dend {
        : i tc >> ( slice_byte . j data p ) 4
        : i th & ( slice_byte . j data p ) 15
        ? | | > tc 1 > th 3 > + p 17 dend { ^ F } {}
        : ~ i total 0
        : ~ i k 1
        ~ <= k 16 { = total + total ( slice_byte . j data + p k ) = k + k 1 }
        ? > + + p 17 total dend { ^ F } {}
        : i t + * tc 4 th
        ? ! ( jhuff_build ( slice_from_vec [i32] . j huff ) t . j data + p 1 ) { ^ F } {}
        = . j known | . j known << 1 t
        = p + + p 17 total
    }
    ^ T
}

// ── Scans ───────────────────────────────────────────────────────────

// A scan header. F when it names a component, a table or a band there is
// none of.
@ __jpg_sos inout Jpeg j i dp i dend → b {
    : i ns ( slice_byte . j data dp )
    ? | | < ns 1 > ns . . . j info pic planes > + + dp 4 * ns 2 dend { ^ F } {}
    ( vec_clear [i] . j scomp )
    : i base + + dp 1 * ns 2
    = . j ss ( slice_byte . j data base )
    = . j se ( slice_byte . j data + base 1 )
    = . j ah >> ( slice_byte . j data + base 2 ) 4
    = . j al & ( slice_byte . j data + base 2 ) 15
    ? ! . . j info progressive { = . j ss 0 = . j se 63 = . j ah 0 = . j al 0 } {}
    ? | | | > . j se 63 > . j ss . j se > . j al 13 & == . j ss 0 & . . j info progressive != . j se 0 { ^ F } {}
    ? & != . j ss 0 != ns 1 { ^ F } {}
    = . j eobrun 0
    : ~ i s 0
    ~ < s ns {
        : i id ( slice_byte . j data + + dp 1 * s 2 )
        : i tabs ( slice_byte . j data + + dp 2 * s 2 )
        : ~ i ci -1
        : ~ i k 0
        ~ < k . . . j info pic planes {
            ? & < ci 0 == . ( vec_at [JComp] . j comp k ) id id { = ci k } {}
            = k + k 1
        }
        ? < ci 0 { ^ F } {}
        ~ x . j scomp { ? == x ci { ^ F } {} }
        ? | > >> tabs 4 3 > & tabs 15 3 { ^ F } {}
        // Which tables the band needs: DC for the first coefficient (its
        // refinement has none), AC for the others.
        : b dc & == . j ss 0 == . j ah 0
        : b ac > . j se 0
        ? & dc == 0 & 1 >> . j known >> tabs 4 { ^ F } {}
        ? & ac == 0 & 1 >> . j known + 4 & tabs 15 { ^ F } {}
        : ~ JComp c ( vec_at [JComp] . j comp ci )
        = . c td >> tabs 4
        = . c ta + 4 & tabs 15
        = . c pred 0
        ( vec_put [JComp] . j comp ci c )
        ( vec_push [i] . j scomp ci )
        = s + s 1
    }
    ^ T
}

@ __jpg_table ( Slice i32 ) huff i t → ( Slice i32 ) { ^ ( slice_window [i32] huff * t JHUFF_WORDS JHUFF_WORDS ) }

// A sequential block: the coefficients dequantised into `blk`, which is all
// zero before. Answers the last place written, -1 for a code or a category
// no table has.
inline @ __jpg_block inout JBits b ( Slice i32 ) dc ( Slice i32 ) ac ( Slice i32 ) q ( Slice i ) zz ( Slice i32 ) blk inout i pred → i {
    ( jbits_fill b )
    : i s ( jhuff_symbol b dc )
    ? | < s 0 > s 16 { ^ -1 } {}
    = pred + pred ( jbits_signed b s )
    ( slice_put [i32] blk 0 * # i32 pred ( slice_at [i32] q 0 ) )
    : ~ i k 1
    : ~ i last 0
    ~ < k 64 {
        ( jbits_fill b )
        : i rs ( jhuff_symbol b ac )
        ? < rs 0 { ^ -1 } {}
        : i n & rs 15
        ? == n 0 {
            ? != rs 240 { ^ last } {}
            = k + k 16
        } {
            = k + k >> rs 4
            : i at ( slice_at [i] zz k )
            ( slice_put [i32] blk at * # i32 ( jbits_signed b n ) ( slice_at [i32] q at ) )
            = last k
            = k + k 1
        }
    }
    ^ last
}

// The blocks of one component a scan of it alone codes: those that hold
// real samples, not the padding.
@ __jpg_own_blocks i size → i { ^ / + size 7 8 }

// One sequential scan straight into the samples.
@ __jpg_scan inout Jpeg j i at ( Slice u ) dst → i {
    : i ns ( vec_len [i] . j scomp )
    : YuvPic f . . j info pic
    : ( Slice i ) zz ( slice_from_vec [i] . j zz )
    : ( Slice i32 ) huff ( slice_from_vec [i32] . j huff )
    : ( Vec i32 ) blk_v ( vec_zeroed [i32] 64 )
    : ( Vec i32 ) tmp_v ( vec_zeroed [i32] 64 )
    : ( Slice i32 ) blk ( slice_from_vec [i32] blk_v )
    : ( Slice i32 ) tmp ( slice_from_vec [i32] tmp_v )
    : YuvPlane first ( yuv_plane f ( vec_at [i] . j scomp 0 ) )
    : i across ? == ns 1 ( __jpg_own_blocks . first width ) / . first stride * . first h 8
    : i down ? == ns 1 ( __jpg_own_blocks . first height ) / ( __jpg_rows f first ) * . first v 8
    : ~ JBits b ( jbits_at . j data at )
    : ~ i left . j restart
    : ~ i my 0
    ~ < my down {
        : ~ i mx 0
        ~ < mx across {
            ? > . j restart 0 {
                ? == left 0 {
                    ( jbits_restart b )
                    ~ ci . j scomp {
                        : ~ JComp c ( vec_at [JComp] . j comp ci )
                        = . c pred 0
                        ( vec_put [JComp] . j comp ci c )
                    }
                    = left . j restart
                } {}
                = left - left 1
            } {}
            ~ ci . j scomp {
                : ~ JComp c ( vec_at [JComp] . j comp ci )
                : YuvPlane p ( yuv_plane f ci )
                : ( Slice i32 ) dc ( __jpg_table huff . c td )
                : ( Slice i32 ) ac ( __jpg_table huff . c ta )
                : ( Slice i32 ) q ( slice_window [i32] ( slice_from_vec [i32] . j qt ) * . c tq 64 64 )
                : i nh ? == ns 1 1 . p h
                : i nv ? == ns 1 1 . p v
                : ~ i pred . c pred
                : ~ i v 0
                ~ < v nv {
                    : ~ i h 0
                    ~ < h nh {
                        : i last ( __jpg_block b dc ac q zz blk pred )
                        ? < last 0 { ^ 0 } {}
                        : i to + . p off + * * + * my nv v 8 . p stride * + * mx nh h 8
                        ? == last 0 {
                            ( jidct_flat # i ( slice_at [i32] blk 0 ) dst to . p stride )
                            ( slice_put [i32] blk 0 # i32 0 )
                        } {
                            ( jidct_block blk tmp dst to . p stride )
                            : ~ i k 0
                            ~ < k 64 { ( slice_put [i32] blk k # i32 0 ) = k + k 1 }
                        }
                        = h + h 1
                    }
                    = v + v 1
                }
                = . c pred pred
                ( vec_put [JComp] . j comp ci c )
            }
            = mx + mx 1
        }
        // Nothing left to decode: the rest of the picture is grey.
        ? ( jbits_done b ) { = . j short T ^ . b pos } {}
        = my + my 1
    }
    ? ( jbits_short b ) { = . j short T } {}
    ^ . b pos
}

// ── Progressive scans ───────────────────────────────────────────────
//
// A progressive frame sends the coefficients over several scans, each one
// band of them (ss..se) at one bit of precision (ah / al). They gather in
// Jpeg.coefs, in natural order, and are transformed after the last scan.

// The first coefficient: its value at reduced precision, then one more bit
// of it a scan.
inline @ __jpg_prog_dc inout JBits b ( Slice i16 ) blk ( Slice i32 ) dc i ah i al inout i pred → b {
    ( jbits_fill b )
    ? != ah 0 {
        ? == 1 ( jbits_take b 1 ) { ( slice_put [i16] blk 0 | ( slice_at [i16] blk 0 ) # i16 << 1 al ) } {}
        ^ T
    } {}
    : i s ( jhuff_symbol b dc )
    ? | < s 0 > s 16 { ^ F } {}
    = pred + pred ( jbits_signed b s )
    ( slice_put [i16] blk 0 # i16 << pred al )
    ^ T
}

// The other coefficients of a band, first scan of them.
inline @ __jpg_prog_first inout JBits b ( Slice i16 ) blk ( Slice i32 ) ac ( Slice i ) zz i ss i se i al inout i eobrun → b {
    ? > eobrun 0 { = eobrun - eobrun 1 ^ T } {}
    : ~ i k ss
    ~ <= k se {
        ( jbits_fill b )
        : i rs ( jhuff_symbol b ac )
        ? < rs 0 { ^ F } {}
        : i r >> rs 4
        : i n & rs 15
        ? != n 0 {
            = k + k r
            ( slice_put [i16] blk ( slice_at [i] zz k ) # i16 << ( jbits_signed b n ) al )
            = k + k 1
        } {
            ? == r 15 { = k + k 16 } {
                = eobrun + - << 1 r 1 ( jbits_take b r )
                ^ T
            }
        }
    }
    ^ T
}

// One more bit of a coefficient that is not zero.
inline @ __jpg_prog_fix inout JBits b ( Slice i16 ) blk i at i one → v {
    : i cur # i ( slice_at [i16] blk at )
    ? & == 1 ( jbits_bit b ) == 0 & ? < cur 0 - 0 cur cur one {
        ( slice_put [i16] blk at # i16 ? > cur 0 + cur one - cur one )
    } {}
}

// A band again, one bit finer: coefficients that become non-zero arrive
// with their place, and every one that already is gets its next bit.
@ __jpg_prog_refine inout JBits b ( Slice i16 ) blk ( Slice i32 ) ac ( Slice i ) zz i ss i se i al inout i eobrun → b {
    : i one << 1 al
    : ~ i k ss
    ? == eobrun 0 {
        : ~ b more T
        ~ & more <= k se {
            ( jbits_fill b )
            : i rs ( jhuff_symbol b ac )
            ? < rs 0 { ^ F } {}
            : ~ i r >> rs 4
            : ~ i val 0
            ? != & rs 15 0 {
                = val ? == 1 ( jbits_take b 1 ) one - 0 one
            } {
                ? < r 15 {
                    = eobrun + << 1 r ( jbits_take b r )
                    = more F
                } {}
            }
            ? more {
                : ~ b walking T
                ~ & walking <= k se {
                    : i at ( slice_at [i] zz k )
                    ? != 0 # i ( slice_at [i16] blk at ) { ( __jpg_prog_fix b blk at one ) } {
                        ? == r 0 {
                            ? != val 0 { ( slice_put [i16] blk at # i16 val ) } {}
                            = walking F
                        } { = r - r 1 }
                    }
                    = k + k 1
                }
            } {}
        }
    } {}
    ? > eobrun 0 {
        ~ <= k se {
            : i at ( slice_at [i] zz k )
            ? != 0 # i ( slice_at [i16] blk at ) { ( __jpg_prog_fix b blk at one ) } {}
            = k + k 1
        }
        = eobrun - eobrun 1
    } {}
    ^ T
}

@ __jpg_prog_scan inout Jpeg j i at → i {
    : i ns ( vec_len [i] . j scomp )
    : YuvPic f . . j info pic
    : ( Slice i ) zz ( slice_from_vec [i] . j zz )
    : ( Slice i16 ) coefs ( slice_from_vec [i16] . j coefs )
    : ( Slice i32 ) huff ( slice_from_vec [i32] . j huff )
    : YuvPlane first ( yuv_plane f ( vec_at [i] . j scomp 0 ) )
    : i across ? == ns 1 ( __jpg_own_blocks . first width ) / . first stride * . first h 8
    : i down ? == ns 1 ( __jpg_own_blocks . first height ) / ( __jpg_rows f first ) * . first v 8
    : ~ JBits b ( jbits_at . j data at )
    : ~ i left . j restart
    : ~ i eobrun 0
    : ~ i my 0
    ~ < my down {
        : ~ i mx 0
        ~ < mx across {
            ? > . j restart 0 {
                ? == left 0 {
                    ( jbits_restart b )
                    = eobrun 0
                    ~ ci . j scomp {
                        : ~ JComp c ( vec_at [JComp] . j comp ci )
                        = . c pred 0
                        ( vec_put [JComp] . j comp ci c )
                    }
                    = left . j restart
                } {}
                = left - left 1
            } {}
            ~ ci . j scomp {
                : ~ JComp c ( vec_at [JComp] . j comp ci )
                : YuvPlane p ( yuv_plane f ci )
                : i nh ? == ns 1 1 . p h
                : i nv ? == ns 1 1 . p v
                : ~ i pred . c pred
                : ~ i v 0
                ~ < v nv {
                    : ~ i h 0
                    ~ < h nh {
                        : i no + * + * my nv v . c bw + * mx nh h
                        : ( Slice i16 ) blk ( slice_window [i16] coefs + . c coefs * no 64 64 )
                        : b ok ? == . j ss 0 {
                            ( __jpg_prog_dc b blk ( __jpg_table huff . c td ) . j ah . j al pred )
                        } {
                            ? == . j ah 0 {
                                ( __jpg_prog_first b blk ( __jpg_table huff . c ta ) zz . j ss . j se . j al eobrun )
                            } {
                                ( __jpg_prog_refine b blk ( __jpg_table huff . c ta ) zz . j ss . j se . j al eobrun )
                            }
                        }
                        ? ! ok { ^ 0 } {}
                        = h + h 1
                    }
                    = v + v 1
                }
                = . c pred pred
                ( vec_put [JComp] . j comp ci c )
            }
            = mx + mx 1
        }
        ? ( jbits_done b ) { = . j short T ^ . b pos } {}
        = my + my 1
    }
    ? ( jbits_short b ) { = . j short T } {}
    ^ . b pos
}

// Room for a progressive frame's coefficients.
@ __jpg_prog_alloc inout Jpeg j → v {
    : ~ i total 0
    : ~ i k 0
    ~ < k . . . j info pic planes {
        : ~ JComp c ( vec_at [JComp] . j comp k )
        = . c coefs total
        = total + total * * . c bw . c bh 64
        ( vec_put [JComp] . j comp k c )
        = k + k 1
    }
    = . j coefs ( vec_zeroed [i16] total )
}

// After the last scan: dequantise and transform every block.
@ __jpg_prog_finish inout Jpeg j ( Slice u ) dst → v {
    : ( Vec i32 ) blk_v ( vec_zeroed [i32] 64 )
    : ( Vec i32 ) tmp_v ( vec_zeroed [i32] 64 )
    : ( Slice i32 ) blk ( slice_from_vec [i32] blk_v )
    : ( Slice i32 ) tmp ( slice_from_vec [i32] tmp_v )
    : ( Slice i16 ) coefs ( slice_from_vec [i16] . j coefs )
    : ~ i ci 0
    ~ < ci . . . j info pic planes {
        : JComp c ( vec_at [JComp] . j comp ci )
        : YuvPlane p ( yuv_plane . . j info pic ci )
        : ( Slice i32 ) q ( slice_window [i32] ( slice_from_vec [i32] . j qt ) * . c tq 64 64 )
        : ~ i by 0
        ~ < by . c bh {
            : ~ i bx 0
            ~ < bx . c bw {
                : ( Slice i16 ) from ( slice_window [i16] coefs + . c coefs * + * by . c bw bx 64 64 )
                : ~ i k 0
                ~ < k 64 { ( slice_put [i32] blk k * # i32 ( slice_at [i16] from k ) ( slice_at [i32] q k ) ) = k + k 1 }
                ( jidct_block blk tmp dst + . p off + * * by 8 . p stride * bx 8 . p stride )
                = bx + bx 1
            }
            = by + by 1
        }
        = ci + ci 1
    }
}

// ── Entry points ────────────────────────────────────────────────────

@ __jpg_new ( Slice u ) data JpegInfo f → Jpeg {
    ^ @ Jpeg {
        data f ( vec_new [JComp] )
        ( vec_zeroed [i32] 256 ) ( vec_zeroed [i32] * 8 JHUFF_WORDS ) 0
        ( jpeg_zigzag ) ( vec_new [i16] ) 0
        ( vec_new [i] ) 0 63 0 0
        0 F 0
    }
}

// The tables a JPEG that brings none of its own is coded with.
@ __jpg_std_tables inout Jpeg j → v {
    : ( Vec i ) tables ( jpeg_ints `0 1 4 5` )
    ~ t tables {
        : ( Vec i ) counts ( jpeg_std_bits t )
        : ( Vec i ) symbols ( jpeg_std_symbols t )
        : ( Vec u ) seg ( vec_new [u] )
        ~ n counts { ( vec_push [u] seg # u n ) }
        ~ x symbols { ( vec_push [u] seg # u x ) }
        ? ( jhuff_build ( slice_from_vec [i32] . j huff ) t ( slice_from_vec [u] seg ) 0 ) { = . j known | . j known << 1 t } {}
    }
}

// The components as the frame header at `dp` names them.
@ __jpg_components inout Jpeg j i dp → v {
    : ~ i k 0
    ~ < k . . . j info pic planes {
        : YuvPlane p ( yuv_plane . . j info pic k )
        : i o + + dp 6 * k 3
        ( vec_push [JComp] . j comp @ JComp {
            ( slice_byte . j data o ) ( slice_byte . j data + o 2 ) 0 0 0
            / . p stride 8 / ( __jpg_rows . . j info pic p ) 8 0
        } )
        = k + k 1
    }
    ? . . j info progressive { ( __jpg_prog_alloc j ) } {}
}

// Decode a JPEG's planes into `dst`, laid out as `f` — jpeg_info's answer
// for the same bytes — says. 0: it cannot be decoded; 1: decoded whole;
// 2: the data ended early, what is missing is mid-grey or coarser.
@ jpeg_decode_into ( Slice u ) data JpegInfo f ( Slice u ) dst → i {
    ? < ( slice_len [u] dst ) . f size { = __img_err `JPEG: the buffer is too small` ^ 0 } {}
    = __img_err `JPEG: corrupt or unsupported stream`
    : ~ Jpeg j ( __jpg_new data f )
    ( __jpg_std_tables j )
    : ~ i p 2
    : ~ b framed F
    : ~ i scans 0
    ~ T {
        : JSeg g ( __jpg_segment data p )
        : i m . g code
        = p . g dend
        ? | == m 0 == m 217 { break } {}
        ? == m 219 { ? ! ( __jpg_dqt j . g dp . g dend ) { ^ 0 } {} } {}
        ? == m 196 { ? ! ( __jpg_dht j . g dp . g dend ) { ^ 0 } {} } {}
        ? == m 221 { = . j restart ( __jpg_u16 data . g dp ) } {}
        ? & ( __jpg_is_sof m ) ! framed { ( __jpg_components j . g dp ) = framed T } {}
        ? == m 218 {
            ? | ! framed ! ( __jpg_sos j . g dp . g dend ) { ^ 0 } {}
            = scans + scans 1
            ? > scans JPEG_MAX_SCANS { = __img_err `JPEG: too many scans` ^ 0 } {}
            // A sequential scan that codes a component again would only
            // write the same samples twice.
            ? & ! . f progressive > scans . . f pic planes { break } {}
            ? == scans 1 { ( __jpg_grey dst . f size ) } {}
            : i after ? . f progressive ( __jpg_prog_scan j . g dend ) ( __jpg_scan j . g dend dst )
            ? == after 0 { ^ 0 } {}
            ~ c . j scomp { = . j seen | . j seen << 1 c }
            : ~ JBits b ( jbits_at data after )
            ? == 217 ( jbits_to_marker b ) { break } {}
            = p . b pos
        } {}
    }
    ? == scans 0 { ^ 0 } {}
    ? . f progressive { ( __jpg_prog_finish j dst ) } {}
    = __img_err ``
    // a component no scan came for is missing as well
    ^ ? | . j short != . j seen - << 1 . . f pic planes 1 2 1
}

// What a block no scan reaches reads as.
@ __jpg_grey ( Slice u ) dst i n → v {
    : ( Slice u ) d ( slice_prefix [u] dst n )
    : ~ i k 0
    ~ < k n { ( slice_put [u] d k 128 ) = k + k 1 }
}

@ jpeg_planes_image ( Slice u ) data JpegInfo f → Image { ^ ( yuv_image . f pic data data data ( yuv_jfif ) 0 F ) }

@ jpeg_decode ( Vec u ) buf → ?Image {
    = __img_err ``
    : ( Slice u ) data ( slice_from_vec [u] buf )
    ?? ( jpeg_info data ) {
        F → { ^ @ ?Image { F } }
        T f → {
            : ( Vec u ) planes ( vec_zeroed [u] . f size )
            ? == 0 ( jpeg_decode_into data f ( slice_from_vec [u] planes ) ) { ^ @ ?Image { F } } {}
            ^ @ ?Image { T ( jpeg_planes_image ( slice_from_vec [u] planes ) f ) }
        }
    }
}
