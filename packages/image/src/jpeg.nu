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
    i bw  // blocks in a row and in a column, padded to whole MCUs
    i bh
    i first  // its first block in Jpeg.coefs
}

// The decoder's state: a plain value on jpeg_decode_into's stack, which
// every stage borrows `inout`. `data` is a view of the caller's bytes.
: Jpeg {
    ( Slice u ) data
    JpegInfo info
    ( Vec JComp ) comp
    ( Vec i32 ) qt  // four tables of 64, natural order
    ( Vec i16 ) steps  // the same, where jidct_places puts them
    i wide  // bit t: table t has a step of more than 255
    ( Vec i32 ) huff  // eight tables, four DC then four AC
    i known  // bit t: Huffman table t is defined
    ( Vec i ) zz  // zigzag place to natural order, 16 past the end
    ( Vec i ) places  // jidct_places
    ( Vec i ) order  // zigzag place to a coefficient's place in its block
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
        : ~ i most 0
        : ~ i k 0
        ~ < k 64 {
            : i at + + p 1 * k one
            : i val ? == pq 0 ( slice_byte . j data at ) ( __jpg_u16 . j data at )
            ( vec_put [i32] . j qt + * tq 64 ( vec_at [i] . j zz k ) # i32 val )
            ( vec_put [i16] . j steps + * tq 64 ( vec_at [i] . j order k ) # i16 val )
            = most | most val
            = k + k 1
        }
        = . j wide | & . j wide ^^ << 1 tq 15 ? > most 255 << 1 tq 0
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
        ( vec_put [JComp] . j comp ci c )
        ( vec_push [i] . j scomp ci )
        = s + s 1
    }
    ^ T
}

// What a scan needs of each of its components.
: JPart {
    i dc  // the place of its tables in Jpeg.huff
    i ac
    i q  // …and of its steps in Jpeg.steps and Jpeg.qt
    b quick  // jidct_small may be asked
    i off  // its samples
    i stride
    i first  // its blocks (progressive)
    i bw
    i nh  // how many blocks of it each unit of the scan has
    i nv
}

@ __jpg_parts inout Jpeg j → ( Vec JPart ) {
    : ( Vec JPart ) out ( vec_new [JPart] )
    : b alone == ( vec_len [i] . j scomp ) 1
    ~ ci . j scomp {
        : JComp c ( vec_at [JComp] . j comp ci )
        : YuvPlane p ( yuv_plane . . j info pic ci )
        ( vec_push [JPart] out @ JPart {
            * . c td JHUFF_WORDS * . c ta JHUFF_WORDS * . c tq 64 == 0 & 1 >> . j wide . c tq
            . p off . p stride . c first . c bw ? alone 1 . p h ? alone 1 . p v
        } )
    }
    ^ out
}

// The difference that comes next, added to `pred`; F for a code or a category no
// table has.
inline @ __jpg_dc inout JBits b ( Slice i32 ) dc inout i pred → b {
    ( jbits_fill b )
    : i e ( jhuff_whole b dc )
    ? != e 0 {
        = . b cnt - . b cnt & e 31
        = pred + pred >> e 16
        ^ T
    } {}
    : i s ( jhuff_symbol b dc )
    ? | < s 0 > s 16 { ^ F } {}
    = pred + pred ( jbits_signed b s )
    ^ T
}

// A sequential block: its coefficients into `blk`, which is all zero before.
// Answers whether any but the first came, -1 for a code or a category no table
// has.
inline @ __jpg_block inout JBits b ( Slice i32 ) dc ( Slice i32 ) ac ( Slice i ) order ( Slice i16 ) blk inout i pred → i {
    ? ! ( __jpg_dc b dc pred ) { ^ -1 } {}
    ( slice_put [i16] blk 0 # i16 pred )
    : ~ i k 1
    ~ < k 64 {
        ( jbits_fill b )
        : i e ( jhuff_whole b ac )
        ? != e 0 {
            = . b cnt - . b cnt & e 31
            = k + k & >> e 5 31
            ( slice_put [i16] blk & ( slice_at [i] order - k 1 ) 63 # i16 >> e 16 )
        } {
            : i rs ( jhuff_symbol b ac )
            ? < rs 0 { ^ -1 } {}
            : i n & rs 15
            ? == n 0 {
                ? != rs 240 { ^ ? > k 1 1 0 } {}
                = k + k 16
            } {
                = k + k >> rs 4
                ( slice_put [i16] blk & ( slice_at [i] order k ) 63 # i16 ( jbits_signed b n ) )
                = k + k 1
            }
        }
    }
    ^ 1
}

// The blocks of one component a scan of it alone codes: those that hold
// real samples, not the padding.
@ __jpg_own_blocks i size → i { ^ / + size 7 8 }

// How many units a scan has across and down.
: JUnits { i across i down }

@ __jpg_units inout Jpeg j → JUnits {
    : YuvPic f . . j info pic
    : YuvPlane first ( yuv_plane f ( vec_at [i] . j scomp 0 ) )
    ? == ( vec_len [i] . j scomp ) 1 { ^ @ JUnits { ( __jpg_own_blocks . first width ) ( __jpg_own_blocks . first height ) } } {}
    ^ @ JUnits { / . first stride * . first h 8 / ( __jpg_rows f first ) * . first v 8 }
}

// The tables that one block's transform needs.
: JSteps { ( Slice i16 ) steps ( Slice i32 ) qt ( Slice i ) places ( Slice i32 ) tmp }

// A block's coefficients to samples.
inline @ __jpg_samples ( Slice i16 ) blk JSteps t JPart c ( Slice u ) dst i to → v {
    ? & . c quick ( jidct_small blk ( slice_window [i16] . t steps . c q 64 ) dst to . c stride ) {} {
        ( jidct_block blk ( slice_window [i32] . t qt . c q 64 ) . t places . t tmp dst to . c stride )
    }
}

inline @ __jpg_clear ( Slice i16 ) blk → v {
    : v128 zero ( nurl_v128_zero )
    ( slice_put_v128_i16 blk 0 zero ) ( slice_put_v128_i16 blk 8 zero )
    ( slice_put_v128_i16 blk 16 zero ) ( slice_put_v128_i16 blk 24 zero )
    ( slice_put_v128_i16 blk 32 zero ) ( slice_put_v128_i16 blk 40 zero )
    ( slice_put_v128_i16 blk 48 zero ) ( slice_put_v128_i16 blk 56 zero )
}

// The rows of the picture that `n` rows of units have all samples for: where
// chroma is filtered down, the last one asks for the row below.
@ __jpg_ready YuvPic f i n → i {
    ? <= n 0 { ^ 0 } {}
    : i rows - * * n . f vmax 8 ? > . f vmax 1 1 0
    ^ ? < rows . f height rows . f height
}

// One sequential scan straight into the samples. Where `live` has a ring, `dst`
// has that many rows of units, and the picture is made of them as they come.
simd @ __jpg_scan inout Jpeg j i at ( Slice u ) dst inout YuvRows live → i {
    : ( Vec JPart ) parts_v ( __jpg_parts j )
    : ( Slice JPart ) parts ( slice_from_vec [JPart] parts_v )
    : JUnits units ( __jpg_units j )
    : ( Slice i ) order ( slice_window [i] ( slice_from_vec [i] . j order ) 0 80 )
    : ( Slice i32 ) huff ( slice_from_vec [i32] . j huff )
    : ( Vec i16 ) blk_v ( vec_zeroed [i16] 64 )
    : ( Slice i16 ) blk ( slice_window [i16] ( slice_from_vec [i16] blk_v ) 0 64 )
    : ( Vec i32 ) tmp_v ( vec_zeroed [i32] 128 )
    : JSteps tables @ JSteps { ( slice_from_vec [i16] . j steps ) ( slice_from_vec [i32] . j qt ) ( slice_from_vec [i] . j places ) ( slice_from_vec [i32] tmp_v ) }
    : ( Vec i ) preds_v ( vec_zeroed [i] 4 )
    : ( Slice i ) preds ( slice_from_vec [i] preds_v )
    : i restart . j restart
    : i ns ( slice_len [JPart] parts )
    : i ring / . live ring 8
    : ~ JBits b ( jbits_at . j data at )
    : ~ i left restart
    : ~ i my 0
    ~ < my . units down {
        : i ty ? == ring 0 my % my ring
        : ~ i mx 0
        ~ < mx . units across {
            ? > restart 0 {
                ? == left 0 {
                    ( jbits_restart b )
                    : ~ i s 0
                    ~ < s ns { ( slice_put [i] preds s 0 ) = s + s 1 }
                    = left restart
                } {}
                = left - left 1
            } {}
            : ~ i s 0
            ~ < s ns {
                : JPart c ( slice_at [JPart] parts s )
                : ( Slice i32 ) dc ( slice_window [i32] huff . c dc JHUFF_WORDS )
                : ( Slice i32 ) ac ( slice_window [i32] huff . c ac JHUFF_WORDS )
                : ~ i pred ( slice_at [i] preds s )
                : ~ i v 0
                ~ < v . c nv {
                    : ~ i h 0
                    ~ < h . c nh {
                        : i more ( __jpg_block b dc ac order blk pred )
                        ? < more 0 { ^ 0 } {}
                        : i to + . c off * 8 + * + * ty . c nv v . c stride + * mx . c nh h
                        ? == more 0 {
                            ( jidct_flat * # i ( slice_at [i16] blk 0 ) # i ( slice_at [i32] . tables qt . c q ) dst to . c stride )
                            ( slice_put [i16] blk 0 0 )
                        } {
                            ( __jpg_samples blk tables c dst to )
                            ( __jpg_clear blk )
                        }
                        = h + h 1
                    }
                    = v + v 1
                }
                ( slice_put [i] preds s pred )
                = s + s 1
            }
            = mx + mx 1
        }
        // Nothing left to decode: the rest of the picture is grey.
        ? ( jbits_done b ) {
            = . j short T
            : ~ i s 0
            ~ < s ns {
                : JPart c ( slice_at [JPart] parts s )
                : i row * * . c nv 8 . c stride
                ? == ring 0 { ( __jpg_grey dst + . c off * + my 1 row + . c off * . units down row ) } {}
                = s + s 1
            }
            ? > ring 0 { ( __jpg_grey_rows . . j info pic parts + my 1 . units down dst live ) } {}
            ^ . b pos
        } {}
        = my + my 1
        ? > ring 0 { ( yuv_rows_to live dst dst dst ? == my . units down . . . j info pic height ( __jpg_ready . . j info pic my ) ) } {}
    }
    ? ( jbits_short b ) { = . j short T } {}
    ^ . b pos
}

// The rows of units from `my` on as grey ones, where the picture is made as they
// come.
@ __jpg_grey_rows YuvPic pic ( Slice JPart ) parts i my i down ( Slice u ) dst inout YuvRows live → v {
    : ~ i k my
    ( yuv_rows_to live dst dst dst ? == k down . pic height ( __jpg_ready pic k ) )
    ~ < k down {
        : ~ i s 0
        ~ < s ( slice_len [JPart] parts ) {
            : JPart c ( slice_at [JPart] parts s )
            : i row * * . c nv 8 . c stride
            : i from + . c off * % k / . live ring 8 row
            ( __jpg_grey dst from + from row )
            = s + s 1
        }
        = k + k 1
        ( yuv_rows_to live dst dst dst ? == k down . pic height ( __jpg_ready pic k ) )
    }
}

// ── Progressive scans ───────────────────────────────────────────────
//
// A progressive frame sends the coefficients over several scans, each one
// band of them (ss..se) at one bit of precision (ah / al). They gather in
// Jpeg.coefs and are transformed after the last scan. Most of them stay 0 to
// the end. Which are not (a bit each, by zigzag place; not the first) stands where
// the block's first eight samples come to be, in the planes, which are written
// after the last scan: so a scan goes from one of those to the next, never looks at
// the others, and takes no memory for it.

// The first coefficient: its value at reduced precision, then one more bit
// of it a scan.
inline @ __jpg_prog_dc inout JBits b ( Slice i16 ) blk ( Slice i32 ) dc i ah i al inout i pred → b {
    ? != ah 0 {
        ? == 1 ( jbits_bit b ) { ( slice_put [i16] blk 0 | ( slice_at [i16] blk 0 ) # i16 << 1 al ) } {}
        ^ T
    } {}
    ? ! ( __jpg_dc b dc pred ) { ^ F } {}
    ( slice_put [i16] blk 0 # i16 << pred al )
    ^ T
}

// The bit of zigzag place `k`; those past the end mean the last.
inline @ __jpg_place i k → u64 { ^ << # u64 1 ? > k 63 63 k }

// The other coefficients of a band, first scan of them. `set` are the block's
// that are not 0; F at a code no table has.
inline @ __jpg_prog_first inout JBits b ( Slice i16 ) blk ( Slice i32 ) ac ( Slice i ) order i ss i se i al inout i eobrun inout u64 set → b {
    : ~ i k ss
    ~ <= k se {
        ( jbits_fill b )
        : i e ( jhuff_whole b ac )
        ? != e 0 {
            = . b cnt - . b cnt & e 31
            = k + k & >> e 5 31
            ( slice_put [i16] blk & ( slice_at [i] order - k 1 ) 63 # i16 << >> e 16 al )
            = set | set ( __jpg_place - k 1 )
        } {
            : i rs ( jhuff_symbol b ac )
            ? < rs 0 { ^ F } {}
            : i r >> rs 4
            : i n & rs 15
            ? != n 0 {
                = k + k r
                ( slice_put [i16] blk & ( slice_at [i] order k ) 63 # i16 << ( jbits_signed b n ) al )
                = set | set ( __jpg_place k )
                = k + k 1
            } {
                ? == r 15 { = k + k 16 } {
                    = eobrun + - << 1 r 1 ( jbits_take b r )
                    ^ T
                }
            }
        }
    }
    ^ T
}

// One more bit of each coefficient in `some`, the lowest place first.
inline @ __jpg_prog_fix inout JBits b ( Slice i16 ) blk ( Slice i ) order u64 some i one → v {
    : ~ u64 left some
    ~ != left # u64 0 {
        : i k # i ( nurl_ctz left )
        = left & left - left # u64 1
        ? == 1 ( jbits_bit b ) {
            : i at & ( slice_at [i] order k ) 63
            : i cur # i ( slice_at [i16] blk at )
            ? == 0 & ? < cur 0 - 0 cur cur one { ( slice_put [i16] blk at # i16 ? > cur 0 + cur one - cur one ) } {}
        } {}
    }
}

// A band again, one bit finer: coefficients that become non-zero arrive
// with their place, and every one that already is gets its next bit.
inline @ __jpg_prog_refine inout JBits b ( Slice i16 ) blk ( Slice i32 ) ac ( Slice i ) order i ss i se i al inout i eobrun inout u64 set → b {
    : i one << 1 al
    // (The places up to se.)
    : u64 band - << # u64 2 se # u64 1
    : ~ i k ss
    ? == eobrun 0 {
        ~ <= k se {
            ( jbits_fill b )
            : i rs ( jhuff_symbol b ac )
            ? < rs 0 { ^ F } {}
            : ~ i r >> rs 4
            : ~ i val 0
            ? != & rs 15 0 { = val ? == 1 ( jbits_take b 1 ) one - 0 one } {
                ? < r 15 {
                    = eobrun + << 1 r ( jbits_take b r )
                    break
                } {}
            }
            // On to the place of the next 0 but r, over those that are not.
            : u64 from << # u64 -1 k
            : ~ u64 zeros & & band from ^^ set # u64 -1
            ~ & > r 0 != zeros # u64 0 { = zeros & zeros - zeros # u64 1 = r - r 1 }
            : i to ? == zeros # u64 0 + se 1 # i ( nurl_ctz zeros )
            ( __jpg_prog_fix b blk order & & set from ? > to 63 # u64 -1 - << # u64 1 to # u64 1 one )
            ? & != val 0 <= to se {
                ( slice_put [i16] blk & ( slice_at [i] order to ) 63 # i16 val )
                = set | set << # u64 1 to
            } {}
            = k + to 1
        }
    } {}
    ? > eobrun 0 {
        ? <= k se { ( __jpg_prog_fix b blk order & & set band << # u64 -1 k one ) } {}
        = eobrun - eobrun 1
    } {}
    ^ T
}

simd @ __jpg_prog_scan inout Jpeg j i at ( Slice u ) dst → i {
    : ( Vec JPart ) parts_v ( __jpg_parts j )
    : ( Slice JPart ) parts ( slice_from_vec [JPart] parts_v )
    : JUnits units ( __jpg_units j )
    : ( Slice i ) order ( slice_window [i] ( slice_from_vec [i] . j order ) 0 80 )
    : ( Slice i16 ) coefs ( slice_from_vec [i16] . j coefs )
    : ( Slice i32 ) huff ( slice_from_vec [i32] . j huff )
    : ( Vec i ) preds_v ( vec_zeroed [i] 4 )
    : ( Slice i ) preds ( slice_from_vec [i] preds_v )
    : i restart . j restart
    : i ss . j ss
    : i se . j se
    : i ah . j ah
    : i al . j al
    : i ns ( slice_len [JPart] parts )
    : ~ JBits b ( jbits_at . j data at )
    : ~ i left restart
    : ~ i eobrun 0
    : ~ i my 0
    ~ < my . units down {
        : ~ i mx 0
        ~ < mx . units across {
            ? > restart 0 {
                ? == left 0 {
                    ( jbits_restart b )
                    = eobrun 0
                    : ~ i s 0
                    ~ < s ns { ( slice_put [i] preds s 0 ) = s + s 1 }
                    = left restart
                } {}
                = left - left 1
            } {}
            : ~ i s 0
            ~ < s ns {
                : JPart c ( slice_at [JPart] parts s )
                : ( Slice i32 ) dc ( slice_window [i32] huff . c dc JHUFF_WORDS )
                : ( Slice i32 ) ac ( slice_window [i32] huff . c ac JHUFF_WORDS )
                : ~ i pred ( slice_at [i] preds s )
                : ~ i v 0
                ~ < v . c nv {
                    : ~ i h 0
                    ~ < h . c nh {
                        : i no + . c first + * + * my . c nv v . c bw + * mx . c nh h
                        ? == ss 0 {
                            ? ! ( __jpg_prog_dc b ( slice_window [i16] coefs * no 64 64 ) dc ah al pred ) { ^ 0 } {}
                        } {
                            // (Within a run of blocks that have nothing new.)
                            : i to + . c off * 8 + * + * my . c nv v . c stride + * mx . c nh h
                            : ~ u64 set # u64 ( slice_u64_le dst to )
                            ? & > eobrun 0 | == ah 0 == set # u64 0 { = eobrun - eobrun 1 } {
                                : ( Slice i16 ) blk ( slice_window [i16] coefs * no 64 64 )
                                ? ! ? == ah 0 ( __jpg_prog_first b blk ac order ss se al eobrun set ) ( __jpg_prog_refine b blk ac order ss se al eobrun set ) { ^ 0 } {}
                                ( slice_put_u64_le dst to # i set )
                            }
                        }
                        = h + h 1
                    }
                    = v + v 1
                }
                ( slice_put [i] preds s pred )
                = s + s 1
            }
            = mx + mx 1
        }
        ? ( jbits_done b ) { = . j short T ^ . b pos } {}
        = my + my 1
    }
    ? ( jbits_short b ) { = . j short T } {}
    ^ . b pos
}

// Room for a progressive frame's coefficients, none of which is known yet.
@ __jpg_prog_alloc inout Jpeg j ( Slice u ) dst → v {
    : ~ i total 0
    : ~ i k 0
    ~ < k . . . j info pic planes {
        : ~ JComp c ( vec_at [JComp] . j comp k )
        = . c first total
        = total + total * . c bw . c bh
        ( vec_put [JComp] . j comp k c )
        : YuvPlane p ( yuv_plane . . j info pic k )
        : ~ i by 0
        ~ < by . c bh {
            : ( Slice u ) row ( slice_window [u] dst + . p off * * by 8 . p stride * . c bw 8 )
            : ~ i bx 0
            ~ < bx . c bw { ( slice_put_u64_le row * 8 bx 0 ) = bx + bx 1 }
            = by + by 1
        }
        = k + k 1
    }
    = . j coefs ( vec_zeroed [i16] * total 64 )
}

// After the last scan: transform every block.
@ __jpg_prog_finish inout Jpeg j ( Slice u ) dst → v {
    // (Every component, not those of the last scan.)
    ( vec_clear [i] . j scomp )
    : ~ i ci 0
    ~ < ci . . . j info pic planes { ( vec_push [i] . j scomp ci ) = ci + ci 1 }
    : ( Vec JPart ) parts ( __jpg_parts j )
    : ( Vec i32 ) tmp_v ( vec_zeroed [i32] 128 )
    : JSteps tables @ JSteps { ( slice_from_vec [i16] . j steps ) ( slice_from_vec [i32] . j qt ) ( slice_from_vec [i] . j places ) ( slice_from_vec [i32] tmp_v ) }
    : ( Slice i16 ) coefs ( slice_from_vec [i16] . j coefs )
    = ci 0
    ~ < ci . . . j info pic planes {
        : JPart c ( vec_at [JPart] parts ci )
        : i bh . ( vec_at [JComp] . j comp ci ) bh
        : ~ i by 0
        ~ < by bh {
            : ~ i bx 0
            ~ < bx . c bw {
                : i no + . c first + * by . c bw bx
                : i to + . c off * 8 + * by . c stride bx
                : i dc * # i ( slice_at [i16] coefs * no 64 ) # i ( slice_at [i32] . tables qt . c q )
                // (A first coefficient of no real picture goes the long way, where
                // it runs over as in the reference library.)
                ? & == ( slice_u64_le dst to ) 0 <= ? < dc 0 - 0 dc dc JIDCT_SMALL {
                    ( jidct_flat dc dst to . c stride )
                } { ( __jpg_samples ( slice_window [i16] coefs * no 64 64 ) tables c dst to ) }
                = bx + bx 1
            }
            = by + by 1
        }
        = ci + ci 1
    }
}

// ── Entry points ────────────────────────────────────────────────────

@ __jpg_new ( Slice u ) data JpegInfo f → Jpeg {
    : ( Vec i ) zz ( jpeg_zigzag )
    : ( Vec i ) places ( jidct_places )
    : ( Vec i ) order ( vec_with_cap [i] 80 )
    ~ n zz { ( vec_push [i] order ( vec_at [i] places n ) ) }
    ^ @ Jpeg {
        data f ( vec_new [JComp] )
        ( vec_zeroed [i32] 256 ) ( vec_zeroed [i16] 256 ) 0 ( vec_zeroed [i32] * 8 JHUFF_WORDS ) 0
        zz places order ( vec_new [i16] ) 0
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
@ __jpg_components inout Jpeg j i dp ( Slice u ) dst → v {
    : ~ i k 0
    ~ < k . . . j info pic planes {
        : YuvPlane p ( yuv_plane . . j info pic k )
        : i o + + dp 6 * k 3
        ( vec_push [JComp] . j comp @ JComp {
            ( slice_byte . j data o ) ( slice_byte . j data + o 2 ) 0 0
            / . p stride 8 / ( __jpg_rows . . j info pic p ) 8 0
        } )
        = k + k 1
    }
    ? . . j info progressive { ( __jpg_prog_alloc j dst ) } {}
}

// Decode a JPEG's planes into `dst`, laid out as `f` — jpeg_info's answer
// for the same bytes — says. 0: it cannot be decoded; 1: decoded whole;
// 2: the data ended early, what is missing is mid-grey or coarser.
@ jpeg_decode_into ( Slice u ) data JpegInfo f ( Slice u ) dst → i {
    : YuvPlane none @ YuvPlane { 0 0 0 0 1 1 }
    : ~ YuvRows no ( yuv_rows @ YuvPic { 0 0 1 8 1 1 none none none } ( yuv_jfif ) 0 )
    ^ ( __jpg_decode data f dst no )
}

// The same, and where `live` has a ring the picture with it (__jpg_scan).
@ __jpg_decode ( Slice u ) data JpegInfo f ( Slice u ) dst inout YuvRows live → i {
    ? < ( slice_len [u] dst ) . f size { = __img_err `JPEG: the buffer is too small` ^ 0 } {}
    = __img_err `JPEG: corrupt or unsupported stream`
    : ~ Jpeg j ( __jpg_new data f )
    ( __jpg_std_tables j )
    : ~ i p 2
    : ~ b framed F
    : ~ i scans 0
    : ~ b complete F
    ~ T {
        : JSeg g ( __jpg_segment data p )
        : i m . g code
        = p . g dend
        ? | == m 0 == m 217 { break } {}
        ? == m 219 { ? ! ( __jpg_dqt j . g dp . g dend ) { ^ 0 } {} } {}
        ? == m 196 { ? ! ( __jpg_dht j . g dp . g dend ) { ^ 0 } {} } {}
        ? == m 221 { = . j restart ( __jpg_u16 data . g dp ) } {}
        ? & ( __jpg_is_sof m ) ! framed { ( __jpg_components j . g dp dst ) = framed T } {}
        ? == m 218 {
            // (A sequential scan of every component was the picture.)
            ? complete { break } {}
            ? | ! framed ! ( __jpg_sos j . g dp . g dend ) { ^ 0 } {}
            = scans + scans 1
            ? > scans JPEG_MAX_SCANS { = __img_err `JPEG: too many scans` ^ 0 } {}
            // A sequential scan that codes a component again would only
            // write the same samples twice.
            ? & ! . f progressive > scans . . f pic planes { break } {}
            // What a scan may leave out is grey: whole planes, and the padding,
            // which only a scan of all components codes. (A progressive frame
            // comes out whole, whatever its scans had.)
            ? & & == scans 1 ! . f progressive != ( vec_len [i] . j scomp ) . . f pic planes { ( __jpg_grey dst 0 . f size ) } {}
            : i after ? . f progressive ( __jpg_prog_scan j . g dend dst ) ( __jpg_scan j . g dend dst live )
            ? == after 0 { ^ 0 } {}
            ~ c . j scomp { = . j seen | . j seen << 1 c }
            ? & ! . f progressive == ( vec_len [i] . j scomp ) . . f pic planes { = complete T } {}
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
@ __jpg_grey ( Slice u ) dst i from i to → v {
    : ( Slice u ) d ( slice_window [u] dst from - to from )
    : ~ i k 0
    ~ < k ( slice_len [u] d ) { ( slice_put [u] d k 128 ) = k + k 1 }
}

// Whether the picture is one sequential scan of every component. Then it is made
// while that is decoded, and of the planes two rows of units at a time are enough.
@ __jpg_one_scan ( Slice u ) data JpegInfo f → b {
    ? . f progressive { ^ F } {}
    : ~ i p 2
    : ~ b found F
    ~ T {
        : JSeg g ( __jpg_segment data p )
        ? | == . g code 0 == . g code 217 { break } {}
        ? == . g code 218 { = found == ( slice_byte data . g dp ) . . f pic planes break } {}
        = p . g dend
    }
    ^ found
}

: i JPEG_RING 2

// The planes of `f` as so many rows of units.
@ __jpg_ring JpegInfo f → JpegInfo {
    : ~ JpegInfo out f
    : ~ i size 0
    : ~ i k 0
    ~ < k . . f pic planes {
        : ~ YuvPlane p ( yuv_plane . f pic k )
        = . p off size
        = size + size * . p stride * * JPEG_RING 8 . p v
        ? == k 0 { = . . out pic p0 p } { ? == k 1 { = . . out pic p1 p } { = . . out pic p2 p } }
        = k + k 1
    }
    = . out size size
    ^ out
}

@ jpeg_planes_image ( Slice u ) data JpegInfo f → Image { ^ ( yuv_image . f pic data data data ( yuv_jfif ) 0 F ) }

@ jpeg_decode ( Vec u ) buf → ?Image {
    = __img_err ``
    : ( Slice u ) data ( slice_from_vec [u] buf )
    ?? ( jpeg_info data ) {
        F → { ^ @ ?Image { F } }
        T f → {
            ? ( __jpg_one_scan data f ) {
                : JpegInfo few ( __jpg_ring f )
                : ( Vec u ) rows ( vec_zeroed [u] . few size )
                : ~ YuvRows live ( yuv_rows . few pic ( yuv_jfif ) * JPEG_RING 8 )
                ? == 0 ( __jpg_decode data few ( slice_from_vec [u] rows ) live ) { ^ @ ?Image { F } } {}
                ^ @ ?Image { T ( yuv_rows_image live ) }
            } {}
            : ( Vec u ) planes ( vec_zeroed [u] . f size )
            ? == 0 ( jpeg_decode_into data f ( slice_from_vec [u] planes ) ) { ^ @ ?Image { F } } {}
            ^ @ ?Image { T ( jpeg_planes_image ( slice_from_vec [u] planes ) f ) }
        }
    }
}
