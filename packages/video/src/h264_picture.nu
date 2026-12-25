// packages/video/src/h264_picture.nu — a whole picture out of its slices.
//
// Goes through the macroblocks row by row. When a row is decoded, the one
// above it is filtered, and what no filter will touch again is published:
// from then on other pictures may be predicted from it, on this thread or
// another. A picture is one job with everything it needs in hand; what it
// gives is the same wherever and whenever it runs.

$ `stdlib/core/vec.nu`
$ `stdlib/core/mem.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/arc.nu`
$ `stdlib/std/front.nu`
$ `stdlib/std/atomic.nu`
$ `h264_bits.nu`
$ `h264_slice.nu`
$ `h264_cabac.nu`
$ `h264_state.nu`
$ `h264_tables.nu`
$ `h264_deblock.nu`
$ `h264_motion.nu`
$ `h264_inter.nu`
$ `h264_intra.nu`
$ `h264_refs.nu`
$ `h264_mb.nu`
$ `h264_recon.nu`

// One slice, ready to be decoded.
: H4Strip {
    ( Vec u ) data  // the NAL unit's payload and H4_PAD bytes
    i len
    i at  // the bit its macroblocks begin at
    i first
    i qp
    i cabac_set  // which contexts it starts from
    H4Slicing s
    H4Edges edges
    ( Arc ( Vec i32 ) ) scales
    ( Vec H4Pic ) refs0
    ( Vec H4Pic ) refs1
}

// A picture to be decoded: all it takes, and nothing that anyone else would
// change. So it does not matter which thread does it, or when.
: H4Job {
    ( Arc H4Tables ) t
    ( Vec H4Strip ) strips
    ( FrontWriter u ) samples
    ( FrontWriter i32 ) motion
    Atomic how  // of the H4Pic
    i w
    i h
    b grey
    ? H4Pic last  // what is missing is made up from
    b unsure  // the slices may name the wrong pictures
    b torn  // some slices were left out
}

// Where a thread does it, one picture after another.
: H4Canvas {
    ( FrontWriter u ) samples
    ( FrontWriter i32 ) motion
    H4Mbs mbs
    H4Work work
    ( Vec H4Edges ) edges  // by slice
    ( Vec H4Pic ) rests  // the pictures it refers to
    i w
    i h
    b grey
    i out  // rows published
    i next  // the macroblock that comes next
    i good  // how many of those before it were decoded, not made up
    b damaged
}

// Buffers of pictures no longer in use, for the next ones.
: H4Pools { ( FrontPool u ) samples ( FrontPool i32 ) motion }

@ _h4_pools i keep → H4Pools { ^ @ H4Pools { ( front_pool [u] keep ) ( front_pool [i32] keep ) } }

// How many samples of each plane, and how many words of motion, one row of
// macroblocks is.
@ __hc_lanes i w b grey → ( Vec i ) {
    : ( Vec i ) per ( vec_new [i] )
    ( vec_push [i] per * 256 w )
    ? ! grey { ( vec_push [i] per * 64 w ) ( vec_push [i] per * 64 w ) } {}
    ^ per
}

@ __hc_words i w → ( Vec i ) {
    : ( Vec i ) per ( vec_new [i] )
    ( vec_push [i] per * H4_MOTION w )
    ^ per
}

@ __hc_no_samples → ( FrontWriter u ) { ^ ( front_new [u] ( vec_new [u] ) 0 ( __hc_lanes 0 T ) ) }

@ __hc_no_motion → ( FrontWriter i32 ) { ^ ( front_new [i32] ( vec_new [i32] ) 0 ( __hc_words 0 ) ) }

@ _h4_canvas → H4Canvas {
    ^ @ H4Canvas {
        ( __hc_no_samples ) ( __hc_no_motion ) ( _h4_mbs 0 0 ) ( _h4_work ) ( vec_new [H4Edges] ) ( vec_new [H4Pic] )
        0 0 T 0 0 0 F
    }
}

// Buffers for a new picture.
@ _h4_samples_in H4Pools pools i w i h b grey → ( FrontWriter u ) {
    : i size * * w h ? grey 256 384
    : ( Vec u ) a ?? ( front_pool_take [u] . pools samples size ) { T x → x F → ( vec_zeroed [u] size ) }
    ^ ( front_new_in [u] . pools samples a h ( __hc_lanes w grey ) )
}

@ _h4_motion_in H4Pools pools i w i h → ( FrontWriter i32 ) {
    : i count * * w h H4_MOTION
    : ( Vec i32 ) a ?? ( front_pool_take [i32] . pools motion count ) { T x → x F → ( vec_zeroed [i32] count ) }
    ^ ( front_new_in [i32] . pools motion a h ( __hc_words w ) )
}

// Decode a picture, every row of it, whatever its slices are worth.
@ _h4_job inout H4Canvas v sink H4Job from → v {
    : ~ H4Job j from
    ? | != . v w . j w != . v h . j h { = . v mbs ( _h4_mbs . j w . j h ) } { ( _h4_mbs_clear . v mbs ) }
    = . v w . j w
    = . v h . j h
    = . v grey . j grey
    = . v samples ( mem_replace [( FrontWriter u )] . j samples ( __hc_no_samples ) )
    = . v motion ( mem_replace [( FrontWriter i32 )] . j motion ( __hc_no_motion ) )
    = . v out 0
    = . v next 0
    = . v good 0
    = . v damaged F
    ( vec_clear [H4Edges] . v edges )
    ( vec_clear [H4Pic] . v rests )
    : H4Tables t ( arc_get [H4Tables] . j t )
    ~ p . j strips {
        ( __hc_strip v p t . j last )
        ? | . j torn & . j unsure != . . v work used 0 { = . v damaged T } {}
    }
    : i good . v good
    ? < . v next * . v w . v h { ( __hc_conceal v t . j last * . v w . v h ) } {}
    // Whether a picture is what the stream meant is known when those it rests
    // on are finished. It is said before the last row is.
    ~ p . v rests {
        : b _whole ( front_wait [u] . p samples ( front_units [u] . p samples ) )
        ? | . p stand_in != ( atomic_load . p how ) 0 { = . v damaged T } {}
    }
    ( atomic_store . j how ? == good 0 | H4_HURT H4_VOID ? . v damaged H4_HURT 0 )
    ( front_publish [u] . v samples - . v h . v out )
    ( front_publish [i32] . v motion - . v h . v out )
    // let go of it all
    ( vec_clear [H4Pic] . v rests )
    = . v samples ( __hc_no_samples )
    = . v motion ( __hc_no_motion )
}

// A picture of nothing, finished.
@ _h4_grey_pic H4Pools pools i w i h b grey → H4Pic {
    : ~ ( FrontWriter u ) s ( _h4_samples_in pools w h grey )
    : ~ ( FrontWriter i32 ) m ( _h4_motion_in pools w h )
    : ~ i lane 0
    ~ < lane ? grey 1 3 {
        : ( Slice u ) d ( front_rest [u] s lane )
        : ~ i k 0
        ~ < k ( slice_len [u] d ) { ( slice_put [u] d k # u 128 ) = k + k 1 }
        = lane + lane 1
    }
    : ( Slice i32 ) mo ( front_rest [i32] m 0 )
    : ~ i k 0
    ~ < k ( slice_len [i32] mo ) { ( slice_put [i32] mo k ? < % k H4_MOTION H4_REFS # i32 0 # i32 -1 ) = k + k 1 }
    ( front_publish [u] s h )
    ( front_publish [i32] m h )
    ^ @ H4Pic { ( front_reader [u] s ) ( front_reader [i32] m ) ( atomic_new H4_HURT ) T }
}

@ __hc_rows H4Canvas v → H4Rows {
    ^ @ H4Rows {
        ( front_rest [u] . v samples 0 )
        ? . v grey ( slice_empty [u] ) ( front_rest [u] . v samples 1 )
        ? . v grey ( slice_empty [u] ) ( front_rest [u] . v samples 2 )
        ( front_rest [i32] . v motion 0 )
        . v out
    }
}

// Row `y` is decoded: filter the one above it, or at the end itself too, and
// publish what is finished, but for the last row.
@ __hc_row_done inout H4Canvas v H4Tables t i y → v {
    ( _h4_mbs_next_row . v mbs )
    ? > y 0 { ( __hc_filter v t - y 1 ) } {}
    : b last == + y 1 . v h
    ? last { ( __hc_filter v t y ) } {}
    : i ready ? last y - y 1
    ? > ready . v out {
        ( front_publish [u] . v samples - ready . v out )
        ( front_publish [i32] . v motion - ready . v out )
        = . v out ready
    } {}
}

simd @ __hc_filter H4Canvas v H4Tables t i y → v { ( _h4_deblock_row . v mbs . v edges . t edges . t chroma_qps ( __hc_rows v ) y . v grey ) }

// ── Slices ──────────────────────────────────────────────────────────

// How far a run through a row came.
: i __RUN_ROW 0  // to the end of the row
: i __RUN_END 1  // to the end of the slice
: i __RUN_BAD 2  // to where the data is damaged

// The pictures a slice refers to, by place: the first list's 16, then the
// second's.
@ __hc_fronts ( Vec H4Pic ) refs0 ( Vec H4Pic ) refs1 → ( Vec ( Front u ) ) {
    : ( Vec ( Front u ) ) out ( vec_with_cap [( Front u )] 32 )
    : i n0 ( vec_len [H4Pic] refs0 )
    : i n1 ( vec_len [H4Pic] refs1 )
    : ~ i k 0
    ~ < k ? > n1 0 + 16 n1 n0 {
        ( vec_push [( Front u )] out ? < k 16 . ( vec_at [H4Pic] refs0 ? < k n0 k 0 ) samples . ( vec_at [H4Pic] refs1 - k 16 ) samples )
        = k + k 1
    }
    ^ out
}

// How many rows of macroblocks further down than the one at hand its vectors
// may reach before they have to wait.
: i __HC_REACH 3

// Those pictures, each as far as row `y` needs it.
@ __hc_views ( Vec ( Front u ) ) fronts i y → ( Vec ( FrontView u ) ) {
    : ( Vec ( FrontView u ) ) out ( vec_with_cap [( FrontView u )] 32 )
    ~ f fronts {
        : i all ( front_units [u] f )
        : b _there ( front_wait [u] f ? < + y __HC_REACH all + y __HC_REACH all )
        ( vec_push [( FrontView u )] out ( front_view [u] f ) )
    }
    ^ out
}

@ __hc_planes ( Vec ( FrontView u ) ) looks i w i h b grey → ( Vec H4Plane ) {
    : ( Vec H4Plane ) out ( vec_with_cap [H4Plane] 96 )
    ~ look looks { ( _h4_planes look w h grey out ) }
    ^ out
}

// Decode macroblocks from the next one on, to the end of its row or of the
// slice. `skips` is how many more are skipped, -1 when that is still to be
// read (variable-length codes only).
simd @ __hc_run inout H4Canvas v H4Strip p H4Tables t ( Slice H4Plane ) planes ( Slice ( Front u ) ) fronts ( Slice i32 ) col inout H4Bits b inout H4Cabac c inout i skips → i {
    : ~ H4Scene sc ( _h4_scene . p s t ( slice_from_vec [i32] ( arc_get [( Vec i32 )] . p scales ) ) . v mbs ( __hc_rows v ) col planes fronts )
    : i end * . v w + 1 / . v next . v w
    ~ < . v next end {
        // one that is decoded already: the slices overlap
        ? >= ( slice_at [i32] . . sc m slice . v next ) # i32 0 { ^ __RUN_BAD } {}
        ( _h4_begin . v work sc . v next )
        : ~ b skip F
        ? != . sc kind H4_I {
            ? . sc cabac { = skip ( _h4_bin_skipped c . v work sc ) } {
                ? < skips 0 {
                    = skips ( _h4_ue b )
                    ? > skips - * . v w . v h . v next { ^ __RUN_BAD } {}
                } {}
                = skip > skips 0
            }
        } {}
        ? skip {
            ( _h4_skip . v work sc )
            = skips - skips 1
        } {
            : i how ( _h4_mb . v work sc b c )
            ? | == how 0 & ! . sc cabac ( _h4_short b ) {
                ( slice_put [i32] . . sc m slice . v next # i32 -1 )
                ^ __RUN_BAD
            } {}
            ? == how 2 {
                // raw samples begin at the next whole byte
                : i from / + ? . sc cabac ( _h4_cabac_at c ) . b at 7 8
                ? ! ( _h4_raw_samples . v work sc . b data from ) {
                    ( slice_put [i32] . . sc m slice . v next # i32 -1 )
                    ^ __RUN_BAD
                } {}
                : i behind + from ? . sc grey 256 384
                ? . sc cabac { ( _h4_cabac_start c behind ) } { = . b at * 8 behind }
            } {}
            = skips -1
        }
        ? != . . v work kind H4_PCM {
            ? ! ( _h4_samples . v work sc ) {
                ( slice_put [i32] . . sc m slice . v next # i32 -1 )
                ^ __RUN_BAD
            } {}
        } {}
        = . v next + . v next 1
        ? . sc cabac {
            ? ( _h4_final c ) { ^ __RUN_END } {}
            // far past the end nothing can be true any more
            ? > ( _h4_cabac_at c ) + . b end 64 { ^ __RUN_BAD } {}
        } {
            ? & <= skips 0 ! ( _h4_more b ) { ^ __RUN_END } {}
        }
    }
    ^ __RUN_ROW
}

// Decode a slice into the picture. What is missing before it is made up
// first.
@ __hc_strip inout H4Canvas v H4Strip p H4Tables t ? H4Pic last → v {
    : i total * . v w . v h
    = . . v work used 0
    ? | < . p first . v next >= . p first total { = . v damaged T ^ } {}
    ? > . p first . v next { ( __hc_conceal v t last . p first ) } {}
    = . . v work slice ( vec_len [H4Edges] . v edges )
    ( vec_push [H4Edges] . v edges . p edges )
    : ( Slice u ) data ( slice_from_vec [u] . p data )
    : ~ H4Bits b ( _h4_bits data . p len )
    = . b at . p at
    : ( Vec u ) states ( vec_zeroed [u] 1024 )
    : ~ H4Cabac c @ H4Cabac { data ( slice_from_vec [u] states ) ( slice_from_vec [u] . t cabac ) 0 0 0 0 }
    ? . . p s cabac {
        ( _h4_cabac_reset ( slice_from_vec [u] states ) . t starts . p cabac_set . p qp )
        ( _h4_cabac_start c / + . p at 7 8 )
    } {}
    = . . v work qp . p qp
    = . . v work qp_moved F
    : ( Vec ( Front u ) ) fronts ( __hc_fronts . p refs0 . p refs1 )
    : i begin . v next
    : ~ i skips -1
    : ~ i state __RUN_ROW
    ~ & == state __RUN_ROW < . v next total {
        : i y / . v next . v w
        : ( Vec ( FrontView u ) ) looks ( __hc_views fronts y )
        : ( Vec H4Plane ) planes ( __hc_planes looks . v w . v h . v grey )
        // B slices take motion from the first picture of their second list.
        ? > ( vec_len [H4Pic] . p refs1 ) 0 {
            : ( Front i32 ) f . ( vec_at [H4Pic] . p refs1 0 ) motion
            : b _there ( front_wait [i32] f + y 1 )
            : ( FrontView i32 ) moved ( front_view [i32] f )
            = state ( __hc_run v p t ( slice_from_vec [H4Plane] planes ) ( slice_from_vec [( Front u )] fronts ) ( front_lane [i32] moved 0 ) b c skips )
        } { = state ( __hc_run v p t ( slice_from_vec [H4Plane] planes ) ( slice_from_vec [( Front u )] fronts ) ( slice_empty [i32] ) b c skips ) }
        ? == . v next * . v w + y 1 { ( __hc_row_done v t y ) } {}
    }
    = . v good + . v good - . v next begin
    ( __hc_rest_on . . v work used . p refs0 . v rests )
    ( __hc_rest_on >> . . v work used 16 . p refs1 . v rests )
    ? == state __RUN_BAD {
        = . v damaged T
        // coefficients of the macroblock that broke off
        : ( Slice i32 ) rest ( slice_from_vec [i32] . . v work coef )
        : ~ i j 0
        ~ < j 384 { ( slice_put [i32] rest j # i32 0 ) = j + j 1 }
        = j 0
        ~ < j 16 { ( vec_put [i32] . . v work dc j # i32 0 ) = j + j 1 }
    } {}
}

// Note the pictures `used` names.
@ __hc_rest_on i used ( Vec H4Pic ) refs ( Vec H4Pic ) out → v {
    : ~ i k 0
    ~ < k ( vec_len [H4Pic] refs ) {
        ? != 0 & used << 1 k { ( vec_push [H4Pic] out ( vec_at [H4Pic] refs k ) ) } {}
        = k + k 1
    }
}

// ── What is missing ─────────────────────────────────────────────────

@ __hc_grey ( Slice u ) d i at i stride i w i h → v {
    : ~ i y 0
    ~ < y h {
        : ( Slice u ) o ( slice_window [u] d + at * y stride w )
        : ~ i x 0
        ~ < x w { ( slice_put [u] o x # u 128 ) = x + x 1 }
        = y + y 1
    }
}

// Make up the macroblocks up to `end`: the same place of the picture before,
// or grey when there is none.
@ __hc_conceal inout H4Canvas v H4Tables t ? H4Pic last i end → v {
    = . v damaged T
    // a slice of its own, with no filter
    : i number ( vec_len [H4Edges] . v edges )
    ( vec_push [H4Edges] . v edges @ H4Edges { 1 0 0 0 0 } )
    ~ < . v next end {
        : i y / . v next . v w
        ( __hc_made_up v number last ? < end * . v w + y 1 end * . v w + y 1 )
        ? == . v next * . v w + y 1 { ( __hc_row_done v t y ) } {}
    }
}

// The same within one row.
@ __hc_made_up inout H4Canvas v i number ? H4Pic last i end → v {
    : H4Rows r ( __hc_rows v )
    : i w . v w
    : i y / . v next w
    : i row - y . v out
    : i x % . v next w
    : i n - end . v next
    : ~ i lane 0
    ~ < lane ? . v grey 1 3 {
        : i side ? == lane 0 16 8
        : i stride * side w
        : ( Slice u ) d ? == lane 0 . r y ? == lane 1 . r cb . r cr
        ?? last {
            T p → {
                : b _there ( front_wait [u] . p samples + y 1 )
                : ( FrontView u ) see ( front_view [u] . p samples )
                ( _h4_copy ( front_lane [u] see lane ) + * * side y stride * side x stride d + * * side row stride * side x stride * side n side )
            }
            F → { ( __hc_grey d + * * side row stride * side x stride * side n side ) }
        }
        = lane + lane 1
    }
    ~ < . v next end {
        : i addr . v next
        : i at * H4_MOTION + * row w - addr * y w
        : ~ i j 0
        ~ < j H4_MOTION { ( slice_put [i32] . r motion + at j ? < j 32 # i32 0 # i32 -1 ) = j + j 1 }
        ( vec_put [i32] . . v mbs slice addr # i32 number )
        ( vec_put [i32] . . v mbs kind addr # i32 H4_SKIP )
        ( vec_put [i32] . . v mbs coded addr # i32 0 )
        ( vec_put [u] . . v mbs qp addr # u 0 )
        = . v next + addr 1
    }
}
