// packages/video/src/h264_picture.nu — a whole picture out of its slices.
//
// Goes through the macroblocks row by row. When a row is decoded, the one
// above it is filtered, and what no filter will touch again is published:
// from then on other pictures may be predicted from it, on this thread or
// another. A picture is one job with everything it needs in hand; what it
// gives is the same wherever and whenever it runs.
//
// A field is a picture of its own, half as high, in a buffer of its own. The
// second one of a frame also puts the two together, row by row, for a frame
// is what later pictures refer to and what is shown.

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
$ `h264_pairs.nu`
$ `h264_pairs_edge.nu`
$ `h264_motion.nu`
$ `h264_inter.nu`
$ `h264_intra.nu`
$ `h264_refs.nu`
$ `h264_mb.nu`
$ `h264_recon.nu`

// What the macroblocks of a slice go by, and the pictures they refer to.
: H4Side {
    H4Slicing s
    ( Vec H4From ) refs0
    ( Vec H4From ) refs1
}

// One slice, ready to be decoded.
: H4Strip {
    ( Vec u ) data  // the NAL unit's payload and H4_PAD bytes
    i len
    i at  // the bit its macroblocks begin at
    i first
    i qp
    i cabac_set  // which contexts it starts from
    H4Edges edges
    ( Arc ( Vec i32 ) ) scales
    ( Vec H4Side ) sides  // one; three in a frame of pairs, for a frame's macroblocks, a top field's and a bottom field's
}

// Two fields that become a frame.
: H4Weave {
    ( FrontWriter u ) samples  // the frame's
    Atomic how  // and how it came out
    H4Pic top
    H4Pic bottom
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
    i field  // 0 a frame, 1 a top field, 2 a bottom one
    b pairs  // a frame of pairs
    ? H4Weave weave  // the second field of a frame
    ? H4From last  // what is missing is made up from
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
    ? H4Weave weave
    i woven  // rows of the field that are in the frame
    i w
    i h
    b grey
    i field
    b pairs
    H4Grid grid  // what is around a macroblock of a pair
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
        ( __hc_no_samples ) ( __hc_no_motion ) ( _h4_mbs 0 0 1 ) ( _h4_work ) ( vec_new [H4Edges] ) ( vec_new [H4Pic] )
        @ ?H4Weave { F } 0 0 0 T 0 F ( _h4_grid ) 0 0 0 F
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
    : i tall ? . j pairs 2 1
    ? | | != . v w . j w < . . v mbs h . j h < . . v mbs tall tall { = . v mbs ( _h4_mbs . j w . j h tall ) } { ( _h4_mbs_clear . v mbs ) }
    = . v w . j w
    = . v h . j h
    = . v grey . j grey
    = . v field . j field
    = . v pairs . j pairs
    = . v weave ( mem_replace [? H4Weave] . j weave @ ?H4Weave { F } )
    = . v woven 0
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
    ( __hc_weave v . v h )
    // let go of it all
    = . v weave @ ?H4Weave { F }
    ( vec_clear [H4Pic] . v rests )
    = . v samples ( __hc_no_samples )
    = . v motion ( __hc_no_motion )
}

// ── Two fields, one frame ───────────────────────────────────────────

// Put the fields' rows of macroblocks up to `to` into the frame. The other
// field was begun before this one.
@ __hc_weave inout H4Canvas v i to → v {
    : i from . v woven
    ? >= from to { ^ } {}
    : ~ H4Weave one ?? ( mem_replace [? H4Weave] . v weave @ ?H4Weave { F } ) { T weave → weave F → { ^ } }
    ( __hc_put_field . one samples 0 . one top from to . v w . v grey )
    ( __hc_put_field . one samples 1 . one bottom from to . v w . v grey )
    ? == to . v h { ( atomic_store . one how | ( atomic_load . . one top how ) ( atomic_load . . one bottom how ) ) } {}
    ( front_publish [u] . one samples * 2 - to from )
    = . v woven to
    = . v weave @ ?H4Weave { T one }
}

// Copy the rows of macroblocks `from` to `to` of field `p` to every second row
// of what is left of the frame, `odd` 0 or 1 the first.
@ __hc_put_field ( FrontWriter u ) frame i odd H4Pic p i from i to i w b grey → v {
    : b _there ( front_wait [u] . p samples to )
    : ( FrontView u ) see ( front_view [u] . p samples )
    : ~ i lane 0
    ~ < lane ? grey 1 3 {
        : i side ? == lane 0 16 8
        : i step * side w
        ( _h4_copy ( front_lane [u] see lane ) * * from side step step ( front_rest [u] frame lane ) * odd step * 2 step step * side - to from )
        = lane + lane 1
    }
}

// A frame of which only one field came: its rows, each of them twice.
@ _h4_lone H4Pools pools H4Pic field i w i h b grey → ( Front u ) {
    : ~ ( FrontWriter u ) samples ( _h4_samples_in pools w h grey )
    ( __hc_put_field samples 0 field 0 / h 2 w grey )
    ( __hc_put_field samples 1 field 0 / h 2 w grey )
    ( front_publish [u] samples h )
    ^ ( front_reader [u] samples )
}

// ── Buffers ─────────────────────────────────────────────────────────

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
    ^ @ H4Pic { ( front_reader [u] s ) ( front_reader [i32] m ) ( front_reader [i32] m ) F ( atomic_new H4_HURT ) T }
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
    : i tall ( __hc_tall v )
    ( _h4_mbs_next_row . v mbs tall )
    ? > y 0 { ( __hc_filter v t - y tall ) } {}
    : b last == + y tall . v h
    ? last { ( __hc_filter v t y ) } {}
    : i ready ? last y - y tall
    ? > ready . v out {
        ( front_publish [u] . v samples - ready . v out )
        ( front_publish [i32] . v motion - ready . v out )
        = . v out ready
        ( __hc_weave v ready )
    } {}
}

// So many rows of macroblocks are decoded together.
inline @ __hc_tall H4Canvas v → i { ^ ? . v pairs 2 1 }

simd @ __hc_filter H4Canvas v H4Tables t i y → v {
    ? . v pairs { ( _h4_deblock_pairs . v mbs . v edges . t edges . t chroma_qps ( __hc_rows v ) y . v grey ) ^ } {}
    ( _h4_deblock_row . v mbs . v edges . t edges . t chroma_qps ( __hc_rows v ) y . v grey != . v field 0 )
}

// ── Slices ──────────────────────────────────────────────────────────

// How far a run through a row came.
: i __RUN_ROW 0  // to the end of the row
: i __RUN_END 1  // to the end of the slice
: i __RUN_BAD 2  // to where the data is damaged

// The pictures a slice refers to: the first list's, then the second's.
@ __hc_fronts H4Side s → ( Vec ( Front u ) ) {
    : ( Vec ( Front u ) ) out ( vec_with_cap [( Front u )] 64 )
    ~ r . s refs0 { ( vec_push [( Front u )] out . . r pic samples ) }
    ~ r . s refs1 { ( vec_push [( Front u )] out . . r pic samples ) }
    ^ out
}

// How many rows of macroblocks further down than the one at hand its vectors
// may reach before they have to wait.
: i __HC_REACH 3

// A row of `rows`, in a picture of `units`: where the row `y` ends there.
@ __hc_across i y i rows i units → i { ^ / + * + y 1 units - rows 1 rows }

// Those pictures, each as far as row `y` of `rows` needs it.
@ __hc_views ( Vec ( Front u ) ) fronts i y i rows → ( Vec ( FrontView u ) ) {
    : ( Vec ( FrontView u ) ) out ( vec_with_cap [( FrontView u )] 64 )
    ~ f fronts {
        : i all ( front_units [u] f )
        : i far ( __hc_across + y - __HC_REACH 1 rows all )
        : b _there ( front_wait [u] f ? < far all far all )
        ( vec_push [( FrontView u )] out ( front_view [u] f ) )
    }
    ^ out
}

// …as planes, three of each.
@ __hc_planes H4Side s ( Vec ( Front u ) ) fronts ( Vec ( FrontView u ) ) looks i w b grey → ( Vec H4Plane ) {
    : ( Vec H4Plane ) out ( vec_with_cap [H4Plane] 96 )
    : i n0 ( vec_len [H4From] . s refs0 )
    : ~ i k 0
    ~ look looks {
        : H4From r ? < k n0 ( vec_at [H4From] . s refs0 k ) ( vec_at [H4From] . s refs1 - k n0 )
        ( _h4_planes look w ( front_units [u] ( vec_at [( Front u )] fronts k ) ) grey . r half . r nudge out )
        = k + k 1
    }
    ^ out
}

// How the first picture of the second list moved: which of its fields'
// motion is wanted, where it has two.
@ __hc_moved H4Side s → ( Front i32 ) {
    : H4From r ( vec_at [H4From] . s refs1 0 )
    : H4Way way . . s s way
    : b second & . . r pic apart ? == . way kind H4_WAY_APART == . way nearer 1 == . r half 2
    ^ ? second . . r pic motion2 . . r pic motion
}

// Decode macroblocks from the next one on, to the end of its row or of the
// slice. `skips` is how many more are skipped, -1 when that is still to be
// read (variable-length codes only).
simd @ __hc_run inout H4Canvas v H4Slicing s ( Slice i32 ) scales H4Tables t ( Slice H4Plane ) planes ( Slice ( Front u ) ) fronts ( Slice i32 ) moved inout H4Bits b inout H4Cabac c inout i skips → i {
    : ~ H4Scene sc ( _h4_scene s t scales ( _h4_seen . v mbs ) . v w ( __hc_rows v ) * 16 . v w @ H4Col { moved . v w . s way } planes fronts )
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

// Those two pictures' motion as far as row `y` needs it: one, or none where
// no slice looks at it.
@ __hc_moves H4Canvas v H4Side side i y → ( Vec ( FrontView i32 ) ) {
    : ( Vec ( FrontView i32 ) ) out ( vec_new [( FrontView i32 )] )
    ? > ( vec_len [H4From] . side refs1 ) 0 {
        : ( Front i32 ) f ( __hc_moved side )
        : b _there ( front_wait [i32] f ( __hc_across y . v h ( front_units [i32] f ) ) )
        ( vec_push [( FrontView i32 )] out ( front_view [i32] f ) )
    } {}
    ^ out
}

// How a slice's pictures moved, from `moves`.
@ __hc_col H4Canvas v H4Side side ( Vec ( FrontView i32 ) ) moves → H4Col {
    ^ @ H4Col { ? > ( vec_len [( FrontView i32 )] moves ) 0 ( front_lane [i32] ( vec_at [( FrontView i32 )] moves 0 ) 0 ) ( slice_empty [i32] ) . v w . . side s way }
}

// __hc_run for a frame of pairs: to the end of the row of pairs whose upper
// macroblocks are row `y`. `whole`, `top` and `bottom` are what the
// macroblocks of the frame and of the two fields go by.
simd @ __hc_run_pairs inout H4Canvas v H4Side whole H4Side top H4Side bottom ( Slice i32 ) scales H4Tables t i y inout H4Bits b inout H4Cabac c inout i skips → i {
    : i w . v w
    : ( Vec ( Front u ) ) fronts0 ( __hc_fronts whole )
    : ( Vec ( Front u ) ) fronts1 ( __hc_fronts top )
    : ( Vec ( Front u ) ) fronts2 ( __hc_fronts bottom )
    : ( Vec ( FrontView u ) ) looks0 ( __hc_views fronts0 + y 1 . v h )
    : ( Vec ( FrontView u ) ) looks1 ( __hc_views fronts1 + y 1 . v h )
    : ( Vec ( FrontView u ) ) looks2 ( __hc_views fronts2 + y 1 . v h )
    : ( Vec H4Plane ) planes0 ( __hc_planes whole fronts0 looks0 w . v grey )
    : ( Vec H4Plane ) planes1 ( __hc_planes top fronts1 looks1 w . v grey )
    : ( Vec H4Plane ) planes2 ( __hc_planes bottom fronts2 looks2 w . v grey )
    : ( Vec ( FrontView i32 ) ) moves0 ( __hc_moves v whole + y 1 )
    : ( Vec ( FrontView i32 ) ) moves1 ( __hc_moves v top + y 1 )
    : ( Vec ( FrontView i32 ) ) moves2 ( __hc_moves v bottom + y 1 )
    : H4Rows r ( __hc_rows v )
    : H4Seen g ( _h4_seen . . v grid mbs )
    : ( Slice i32 ) moved ( slice_from_vec [i32] . . v grid motion )
    // it finds how its neighbours moved in the grid, its samples in the picture
    : H4Rows near @ H4Rows { . r y . r cb . r cr moved . r first }
    : ~ H4Scene sc0 ( _h4_scene . whole s t scales g 3 near * 16 w ( __hc_col v whole moves0 ) ( slice_from_vec [H4Plane] planes0 ) ( slice_from_vec [( Front u )] fronts0 ) )
    : ~ H4Scene sc1 ( _h4_scene . top s t scales g 3 near * 32 w ( __hc_col v top moves1 ) ( slice_from_vec [H4Plane] planes1 ) ( slice_from_vec [( Front u )] fronts1 ) )
    : ~ H4Scene sc2 ( _h4_scene . bottom s t scales g 3 near * 32 w ( __hc_col v bottom moves2 ) ( slice_from_vec [H4Plane] planes2 ) ( slice_from_vec [( Front u )] fronts2 ) )
    : H4Around a @ H4Around { ( _h4_seen . v mbs ) . r motion . r first w g moved . sc0 cabac != . sc0 kind H4_I . sc0 constrained }
    ~ < . v next * w + y 2 {
        : H4Pair p @ H4Pair { / - . v next * w y 2 y }
        : i addr + * y w . p x
        ? >= ( slice_at [i32] . . a m slice addr ) # i32 0 { ^ __RUN_BAD } {}
        ? < ( _h4_pair . v work a p sc0 sc1 sc2 b c skips ) 2 {
            ( slice_put [i32] . . a m slice addr # i32 -1 )
            ( slice_put [i32] . . a m slice + addr w # i32 -1 )
            ^ __RUN_BAD
        } {}
        = . v next + . v next 2
        ? . sc0 cabac {
            ? ( _h4_final c ) { ^ __RUN_END } {}
            ? > ( _h4_cabac_at c ) + . b end 64 { ^ __RUN_BAD } {}
        } {
            ? & <= skips 0 ! ( _h4_more b ) { ^ __RUN_END } {}
        }
    }
    ^ __RUN_ROW
}

// Decode a slice into the picture. What is missing before it is made up
// first.
@ __hc_strip inout H4Canvas v H4Strip p H4Tables t ? H4From last → v {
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
    : H4Side side ( vec_at [H4Side] . p sides 0 )
    : ( Slice i32 ) scales ( slice_from_vec [i32] ( arc_get [( Vec i32 )] . p scales ) )
    ? . . side s cabac {
        ( _h4_cabac_reset ( slice_from_vec [u] states ) . t starts . p cabac_set . p qp )
        ( _h4_cabac_start c / + . p at 7 8 )
    } {}
    = . . v work qp . p qp
    = . . v work qp_moved F
    : ( Vec ( Front u ) ) fronts ( __hc_fronts side )
    : i begin . v next
    : ~ i skips -1
    : ~ i state __RUN_ROW
    ? . v pairs {
        : H4Side top ( vec_at [H4Side] . p sides 1 )
        : H4Side bottom ( vec_at [H4Side] . p sides 2 )
        ~ & == state __RUN_ROW < . v next total {
            : i y * 2 / . v next * 2 . v w
            = state ( __hc_run_pairs v side top bottom scales t y b c skips )
            ? == . v next * . v w + y 2 { ( __hc_row_done v t y ) } {}
        }
    } {}
    ~ & & ! . v pairs == state __RUN_ROW < . v next total {
        : i y / . v next . v w
        : ( Vec ( FrontView u ) ) looks ( __hc_views fronts y . v h )
        : ( Vec H4Plane ) planes ( __hc_planes side fronts looks . v w . v grey )
        // B slices take motion from the first picture of their second list.
        ? > ( vec_len [H4From] . side refs1 ) 0 {
            : ( Front i32 ) f ( __hc_moved side )
            : b _there ( front_wait [i32] f ( __hc_across y . v h ( front_units [i32] f ) ) )
            : ( FrontView i32 ) moved ( front_view [i32] f )
            = state ( __hc_run v . side s scales t ( slice_from_vec [H4Plane] planes ) ( slice_from_vec [( Front u )] fronts ) ( front_lane [i32] moved 0 ) b c skips )
        } { = state ( __hc_run v . side s scales t ( slice_from_vec [H4Plane] planes ) ( slice_from_vec [( Front u )] fronts ) ( slice_empty [i32] ) b c skips ) }
        ? == . v next * . v w + y 1 { ( __hc_row_done v t y ) } {}
    }
    = . v good + . v good - . v next begin
    ( __hc_rest_on . . v work used . side refs0 . v rests )
    ( __hc_rest_on >> . . v work used ( vec_len [H4From] . side refs0 ) . side refs1 . v rests )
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
@ __hc_rest_on i used ( Vec H4From ) refs ( Vec H4Pic ) out → v {
    : ~ i k 0
    ~ < k ( vec_len [H4From] refs ) {
        ? != 0 & used << 1 k { ( vec_push [H4Pic] out . ( vec_at [H4From] refs k ) pic ) } {}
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
@ __hc_conceal inout H4Canvas v H4Tables t ? H4From last i end → v {
    = . v damaged T
    // a slice of its own, with no filter
    : i number ( vec_len [H4Edges] . v edges )
    ( vec_push [H4Edges] . v edges @ H4Edges { 1 0 0 0 0 } )
    : i tall ( __hc_tall v )
    ~ < . v next end {
        : i y * tall / . v next * tall . v w
        : i stop * . v w + y tall
        ( __hc_made_up v number last ? < end stop end stop )
        ? == . v next stop { ( __hc_row_done v t y ) } {}
    }
}

// The same within one row, or one row of pairs.
@ __hc_made_up inout H4Canvas v i number ? H4From last i end → v {
    : H4Rows r ( __hc_rows v )
    : i w . v w
    : i tall ( __hc_tall v )
    : i y * tall / . v next * tall w
    : i x / - . v next * y w tall
    : i n / - end . v next tall
    : i row - y . v out
    : ~ i lane 0
    ~ < lane ? . v grey 1 3 {
        : i side ? == lane 0 16 8
        : i stride * side w
        : ( Slice u ) d ? == lane 0 . r y ? == lane 1 . r cb . r cr
        ?? last {
            T from → {
                : ( Front u ) f . . from pic samples
                : b _there ( front_wait [u] f ( __hc_across - + y tall 1 . v h ( front_units [u] f ) ) )
                : ( FrontView u ) see ( front_view [u] f )
                : i rows ? == . from half 0 1 2
                : i first ? == . from half 2 stride 0
                ( _h4_copy ( front_lane [u] see lane ) + + first * * * side y stride rows * side x * rows stride d + * * side row stride * side x stride * side n * tall side )
            }
            F → { ( __hc_grey d + * * side row stride * side x stride * side n * tall side ) }
        }
        = lane + lane 1
    }
    : ~ i k 0
    ~ < k * tall n {
        : i addr + * + y % k tall w + x / k tall
        : i at * H4_MOTION - addr * . v out w
        : ~ i j 0
        ~ < j H4_MOTION { ( slice_put [i32] . r motion + at j ? < j 32 # i32 0 # i32 -1 ) = j + j 1 }
        ( vec_put [i32] . . v mbs slice addr # i32 number )
        ( vec_put [i32] . . v mbs kind addr # i32 H4_SKIP )
        ( vec_put [i32] . . v mbs coded addr # i32 0 )
        ( vec_put [u] . . v mbs qp addr # u 0 )
        = k + k 1
    }
    = . v next end
}
