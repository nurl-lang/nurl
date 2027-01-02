// image/png.nu — PNG decode + encode over the stdlib DEFLATE codec.
//
// Decode: the full still-image feature matrix — every legal bit depth
// (1 / 2 / 4 / 8 / 16, deeper samples scaled to the 8-bit raster), every
// colour type (grey, RGB, palette → RGB, grey+alpha, RGBA), Adam7
// interlacing, and tRNS transparency (palette alpha and grey/RGB colour
// keys, which add an alpha channel to the output). All five scanline
// filters are reconstructed at any pixel width. Encode: 8-bit,
// non-interlaced, filter 0, colour type chosen from the image's channel
// count. Lossless — a decode→encode→decode round-trip reproduces the
// pixels exactly.
//
// `png_decode` returns None on malformed input; the codec never reads out
// of bounds.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/deflate.nu`
$ `core.nu`
$ `png_filter.nu`

// Raw samples-per-pixel for a PNG colour type (palette = 1 index byte).
@ __png_raw_ch i color → i {
    ? == color 0 { ^ 1 } {}
    ? == color 2 { ^ 3 } {}
    ? == color 3 { ^ 1 } {}
    ? == color 4 { ^ 2 } {}
    ? == color 6 { ^ 4 } {}
    ^ 0
}

// ── Decode ────────────────────────────────────────────────────────────

// Is depth legal for this colour type?
@ __png_depth_ok i color i depth → b {
    : b sub8 ? || || == depth 1 == depth 2 == depth 4 { T } { F }
    ? == color 0 { ^ ? || || sub8 == depth 8 == depth 16 { T } { F } } {}
    ? == color 3 { ^ ? || sub8 == depth 8 { T } { F } } {}
    ? || || == color 2 == color 4 == color 6 { ^ ? || == depth 8 == depth 16 { T } { F } } {}
    ^ F
}

// Scale a raw sample at `depth` bits to 0..255.
@ __png_scale8 i s i depth → i {
    ? == depth 1 { ^ * s 255 } {}
    ? == depth 2 { ^ * s 85 } {}
    ? == depth 4 { ^ * s 17 } {}
    ? == depth 16 { ^ >> s 8 } {}
    ^ s
}

// Raw sample `si` of a row.
inline @ __png_sample ( Slice u ) row i si i depth → i {
    ? == depth 8 { ^ ( slice_byte row si ) } {}
    ? == depth 16 { ^ | << ( slice_byte row * si 2 ) 8 ( slice_byte row + * si 2 1 ) } {}
    : i bitpos * si depth
    ^ & >> ( slice_byte row >> bitpos 3 ) & - - 8 depth & bitpos 7 63 - << 1 depth 1
}

// How many pixels of a pass (or of the whole image) lie across `size`, from
// `first` on, `step` apart.
inline @ __png_across i size i first i step → i { ^ ? <= size first 0 / + - size first - step 1 step }

// The bytes of a row of `pw` pixels.
inline @ __png_row_bytes i pw i color i depth → i { ^ / + * * pw ( __png_raw_ch color ) depth 7 8 }

// The filters of one (sub-)image pass undone: its rows lie one after the other
// from raw[offset] on, then. Returns the number of raw bytes consumed, or -1 on
// error.
@ __png_undo ( Slice u ) raw i offset i pw i ph i color i depth → i {
    ? | <= pw 0 <= ph 0 { ^ 0 } {}
    : i sbytes ( __png_row_bytes pw color depth )
    : i need * ph + sbytes 1
    ? > + offset need ( slice_len [u] raw ) { ^ -1 } {}
    : i bits * ( __png_raw_ch color ) depth
    ^ ? ( _png_unfilter raw offset ph sbytes >> + bits 7 3 ) need -1
}

// The colours of a palette's indices, four bytes each: red, green, blue and
// alpha; black for those it does not have.
@ __png_colours ( Vec u ) plte ( Vec i ) trns → ( Vec u ) {
    : ( Vec u ) all ( vec_zeroed [u] 1024 )
    : i plen ( vec_len [u] plte )
    : i tn ( vec_len [i] trns )
    : ~ i k 0
    ~ < k 256 {
        ? < * k 3 plen {
            ( vec_put [u] all * k 4 # u ( _byte plte * k 3 ) )
            ( vec_put [u] all + * k 4 1 # u ( _byte plte + * k 3 1 ) )
            ( vec_put [u] all + * k 4 2 # u ( _byte plte + * k 3 2 ) )
        } {}
        ( vec_put [u] all + * k 4 3 # u ? < k tn ( vec_at [i] trns k ) 255 )
        = k + k 1
    }
    ^ all
}

// One pass's rows, their filters undone, from raw[offset] on: every pixel to
// its place in `out`, at (x0, y0) and `dx` and `dy` apart.
@ __png_scatter ( Slice u ) raw i offset i W i H i x0 i y0 i dx i dy i color i depth ( Vec u ) plte ( Vec i ) trns ( Slice u ) out i outch → v {
    : i rch ( __png_raw_ch color )
    : i pw ( __png_across W x0 dx )
    : i ph ( __png_across H y0 dy )
    ? | <= pw 0 <= ph 0 { ^ } {}
    : i sbytes ( __png_row_bytes pw color depth )
    : ( Vec u ) colours ( __png_colours plte trns )
    : ( Slice u ) lut ( slice_window [u] ( slice_from_vec [u] colours ) 0 1024 )
    // (A key has one sample for each channel; what is missing is 0.)
    : i k0 ( __b_it trns 0 )
    : i k1 ( __b_it trns 1 )
    : i k2 ( __b_it trns 2 )
    : i across * W outch
    : i step * dx outch
    : ~ i j 0
    ~ < j ph {
        : ( Slice u ) row ( slice_window [u] raw + offset * j sbytes sbytes )
        : ( Slice u ) to ( slice_window [u] out * + y0 * j dy across across )
        : ~ i pos * x0 outch
        : ~ i i2 0
        ? == color 3 {
            ~ < i2 pw {
                : ( Slice u ) c ( slice_window [u] lut << ( __png_sample row i2 depth ) 2 4 )
                ( slice_put [u] to pos # u ( slice_byte c 0 ) )
                ( slice_put [u] to + pos 1 # u ( slice_byte c 1 ) )
                ( slice_put [u] to + pos 2 # u ( slice_byte c 2 ) )
                ? == outch 4 { ( slice_put [u] to + pos 3 # u ( slice_byte c 3 ) ) } {}
                = pos + pos step
                = i2 + i2 1
            }
        } {
            // Grey, RGB, grey and alpha, RGBA: every channel scaled, then an
            // alpha of 0 for the pixels of the key's colour.
            : b keyed > outch rch
            ~ < i2 pw {
                : ~ b opaque F
                : ~ i c 0
                ~ < c rch {
                    : i s ( __png_sample row + * i2 rch c depth )
                    ( slice_put [u] to + pos c # u ( __png_scale8 s depth ) )
                    ? != s ? == c 0 k0 ? == c 1 k1 k2 { = opaque T } {}
                    = c + c 1
                }
                ? keyed { ( slice_put [u] to + pos rch # u ? opaque 255 0 ) } {}
                = pos + pos step
                = i2 + i2 1
            }
        }
        = j + j 1
    }
}

// The seven passes of an interlaced image (Adam7): where each begins, and how
// far its pixels are apart.
: PngPass { i x i y i dx i dy }

@ __png_adam7 i k → PngPass {
    ^ ? == k 0 @ PngPass { 0 0 8 8 } ? == k 1 @ PngPass { 4 0 8 8 } ? == k 2 @ PngPass { 0 4 4 8 }
    ? == k 3 @ PngPass { 2 0 4 4 } ? == k 4 @ PngPass { 0 2 2 4 } ? == k 5 @ PngPass { 1 0 2 2 } @ PngPass { 0 1 1 2 }
}

// int-vector read for tRNS (0 out of range)
@ __b_it ( Vec i ) v i p → i {
    ?? ( vec_get [i] v p ) { T x → { ^ x } F _ → { ^ 0 } }
}

@ png_decode ( Vec u ) buf → ?Image {
    = __img_err ``
    : i n ( vec_len [u] buf )
    ? < n 8 { = __img_err `not a PNG` ^ @ ?Image { F } } {}
    // signature 137 80 78 71 13 10 26 10
    ? & == ( _byte buf 0 ) 137 & == ( _byte buf 1 ) 80 & == ( _byte buf 2 ) 78 & == ( _byte buf 3 ) 71 & == ( _byte buf 4 ) 13 & == ( _byte buf 5 ) 10 & == ( _byte buf 6 ) 26 == ( _byte buf 7 ) 10 {} {
        = __img_err `not a PNG`
        ^ @ ?Image { F }
    }

    : ~ i width 0
    : ~ i height 0
    : ~ i depth 0
    : ~ i color 0
    : ~ i interlace 0
    : ~ b have_ihdr F
    : ( Vec u ) zdata ( vec_new [u] )  // concatenated IDAT payloads
    : ( Vec u ) plte ( vec_new [u] )  // palette (RGB triples)
    : ( Vec u ) trnsb ( vec_new [u] )  // raw tRNS payload

    : ~ i p 8
    : ~ b going T
    ~ & going < + p 8 n {
        : i clen ( _u32be buf p )
        : i tpos + p 4
        : i t0 ( _byte buf tpos )
        : i t1 ( _byte buf + tpos 1 )
        : i t2 ( _byte buf + tpos 2 )
        : i t3 ( _byte buf + tpos 3 )
        : i dpos + p 8
        ? || < clen 0 > + dpos clen n { = going F } {
            // IHDR: one, and before all else, so that the size a file begins with is the size it has
            : b head & == t0 73 & == t1 72 & == t2 68 == t3 82
            ? == head have_ihdr {
                = __img_err `PNG: unsupported or malformed header`
                ^ @ ?Image { F }
            } {}
            ? head {
                = width ( _u32be buf dpos )
                = height ( _u32be buf + dpos 4 )
                = depth ( _byte buf + dpos 8 )
                = color ( _byte buf + dpos 9 )
                = interlace ( _byte buf + dpos 12 )
                = have_ihdr T
            } {}
            // PLTE
            ? & == t0 80 & == t1 76 & == t2 84 == t3 69 {
                : ~ i k 0
                ~ < k clen { ( vec_push [u] plte ( _byte buf + dpos k ) ) = k + k 1 }
            } {}
            // tRNS
            ? & == t0 116 & == t1 82 & == t2 78 == t3 83 {
                : ~ i k 0
                ~ < k clen { ( vec_push [u] trnsb ( _byte buf + dpos k ) ) = k + k 1 }
            } {}
            // IDAT
            ? & == t0 73 & == t1 68 & == t2 65 == t3 84 {
                // (All of them come to no more than what is left of the file.)
                ? == ( vec_len [u] zdata ) 0 { ( vec_reserve [u] zdata - n dpos ) } {}
                ( bytes_extend_slice zdata ( slice_window [u] ( slice_from_vec [u] buf ) dpos clen ) )
            } {}
            // IEND
            ? & == t0 73 & == t1 69 & == t2 78 == t3 68 { = going F } {}
            = p + + dpos clen 4  // skip data + CRC
        }
    }

    : ~ b hdr_ok have_ihdr
    ? & & > width 0 > height 0 & <= width 1000000 <= height 1000000 {} { = hdr_ok F }
    ? > * width height 268435456 { = hdr_ok F } {}  // ≤ 256 Mpx
    ? & hdr_ok & ( __png_depth_ok color depth ) <= interlace 1 {} { = hdr_ok F }
    ? hdr_ok {} {
        = __img_err `PNG: unsupported or malformed header`
        ^ @ ?Image { F }
    }

    // interpret tRNS for the colour type
    : ( Vec i ) trns ( vec_new [i] )
    : i tbn ( vec_len [u] trnsb )
    ? == color 3 {
        : ~ i k 0
        ~ < k tbn { ( vec_push [i] trns ( _byte trnsb k ) ) = k + k 1 }
    } {
        // grey / RGB colour keys are 16-bit big-endian samples
        : ~ i k 0
        ~ < + k 1 tbn {
            ( vec_push [i] trns + * ( _byte trnsb k ) 256 ( _byte trnsb + k 1 ) )
            = k + k 2
        }
    }
    : i tn ( vec_len [i] trns )
    // colour keys compare raw (undownscaled) samples; for depth < 16 the key
    // is stored at source precision already, so equality just works.

    : i rch ( __png_raw_ch color )
    : ~ i outch rch
    ? == color 3 { = outch ? > tn 0 { 4 } { 3 } } {
        ? & > tn 0 || == color 0 == color 2 { = outch + rch 1 } {}
    }

    // How many bytes the rows of every pass take.
    : i passes ? == interlace 0 1 7
    : ~ i want 0
    : ~ i k 0
    ~ < k passes {
        : PngPass a ? == interlace 0 @ PngPass { 0 0 1 1 } ( __png_adam7 k )
        : i pw ( __png_across width . a x . a dx )
        : i ph ( __png_across height . a y . a dy )
        ? & > pw 0 > ph 0 { = want + want * ph + 1 ( __png_row_bytes pw color depth ) } {}
        = k + k 1
    }

    // zlib: skip the 2-byte header and decode the stream's prefix — the
    // decoder stops at the final block, so the trailing adler32 is simply
    // not read (`inflate` itself insists on consuming every byte).
    // (Some writers pack more than the picture; a stream that goes on far past
    // twice its rows is not unfolded.)
    : !Inflated DeflateErr ir ( inflate_prefix_max zdata 2 + 1048576 * 2 want )
    : ~ ( Vec u ) raw ( vec_new [u] )
    : ~ b infl_ok F
    ?? ir {
        T d → { = raw . d bytes = infl_ok T }
        F _ → {}
    }
    ? infl_ok {} {
        = __img_err `PNG: corrupt DEFLATE stream`
        ^ @ ?Image { F }
    }

    // Preflight: the inflated stream must hold every pass's rows BEFORE the
    // output raster is allocated — a 12-byte IDAT must not cost a 1 GB
    // zero-fill just because the IHDR claims huge dimensions.
    : i rawlen ( vec_len [u] raw )
    ? < rawlen want {
        = __img_err `PNG: truncated pixel data`
        ^ @ ?Image { F }
    } {}

    // Rows of eight bits a sample are the image, once their filters are undone.
    ? & & == interlace 0 == depth 8 & != color 3 == outch rch {
        ? < ( __png_undo ( slice_from_vec [u] raw ) 0 width height color depth ) 0 {
            = __img_err `PNG: malformed pixel data`
            ^ @ ?Image { F }
        } {}
        ( vec_truncate [u] raw * * width height outch )
        // (A file may inflate to more than its picture; that is not kept with it.)
        ? > ( vec_cap [u] raw ) + 65536 * 2 ( vec_len [u] raw ) { ( vec_shrink_to_fit [u] raw ) } {}
        ^ @ ?Image { T ( image_of width height outch raw ) }
    } {}

    : ( Vec u ) out ( vec_zeroed [u] * * width height outch )
    : ~ i off 0
    = k 0
    ~ < k passes {
        : PngPass a ? == interlace 0 @ PngPass { 0 0 1 1 } ( __png_adam7 k )
        : ( Slice u ) rows ( slice_from_vec [u] raw )
        : i used ( __png_undo rows off ( __png_across width . a x . a dx ) ( __png_across height . a y . a dy ) color depth )
        ? < used 0 {
            = __img_err `PNG: malformed pixel data`
            ^ @ ?Image { F }
        } {}
        ( __png_scatter rows off width height . a x . a y . a dx . a dy color depth plte trns ( slice_from_vec [u] out ) outch )
        = off + off used
        = k + k 1
    }
    ^ @ ?Image { T ( image_of width height outch out ) }
}

// ── Encode ────────────────────────────────────────────────────────────

@ __png_color_for i ch → i {
    ? == ch 1 { ^ 0 } {}
    ? == ch 2 { ^ 4 } {}
    ? == ch 4 { ^ 6 } {}
    ^ 2
}

@ __png_chunk ( Vec u ) out s type ( Vec u ) data → v {
    ( _push_u32be out ( vec_len [u] data ) )
    : ( Vec u ) td ( vec_new [u] )
    ( bytes_extend_str td type )
    ( vec_extend [u] td data )
    ( bytes_extend_str out type )
    ( vec_extend [u] out data )
    ( _push_u32be out ( crc32 td ) )
}

// Encode an image as a non-interlaced, filter-0, 8-bit PNG.
@ png_encode Image im → ( Vec u ) {
    : i w . im width
    : i h . im height
    : i ch . im channels
    : i stride * w ch
    : ( Vec u ) out ( vec_new [u] )
    // signature
    ( vec_push [u] out 137 ) ( vec_push [u] out 80 ) ( vec_push [u] out 78 ) ( vec_push [u] out 71 )
    ( vec_push [u] out 13 ) ( vec_push [u] out 10 ) ( vec_push [u] out 26 ) ( vec_push [u] out 10 )
    // IHDR
    : ( Vec u ) ihdr ( vec_new [u] )
    ( _push_u32be ihdr w )
    ( _push_u32be ihdr h )
    ( vec_push [u] ihdr 8 )
    ( vec_push [u] ihdr ( __png_color_for ch ) )
    ( vec_push [u] ihdr 0 )
    ( vec_push [u] ihdr 0 )
    ( vec_push [u] ihdr 0 )
    ( __png_chunk out `IHDR` ihdr )
    // filtered scanlines (filter 0), then zlib-wrap
    : ( Vec u ) filt ( vec_zeroed [u] * h + stride 1 )
    : ( Slice u ) rows ( slice_from_vec [u] filt )
    : ( Slice u ) pixels ( slice_from_vec [u] . im data )
    : ~ i y 0
    ~ < y h {
        : i _n ( slice_copy [u] ( slice_window [u] rows + 1 * y + stride 1 stride ) ( slice_window [u] pixels * y stride stride ) )
        = y + y 1
    }
    : ( Vec u ) comp ( deflate filt )
    : ( Vec u ) idat ( vec_new [u] )
    ( vec_push [u] idat 120 )  // zlib CMF 0x78
    ( vec_push [u] idat 156 )  // FLG 0x9c
    ( vec_extend [u] idat comp )
    ( _push_u32be idat ( adler32 filt ) )
    ( __png_chunk out `IDAT` idat )
    // IEND
    : ( Vec u ) iend ( vec_new [u] )
    ( __png_chunk out `IEND` iend )
    ^ out
}
