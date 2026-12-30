// packages/video/src/enc_picture.nu — a whole picture into a slice.
//
// Goes through the macroblocks row by row. Behind the row at hand the one
// before is filtered, and what no filter will touch again is handed out to
// the pictures that refer to this one; they are being coded at the same time
// on other threads, a few rows behind. How far down a vector may point is
// fixed by the size of the picture, so what comes out does not depend on who
// was faster.

$ `stdlib/core/vec.nu`
$ `stdlib/core/mem.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/arc.nu`
$ `stdlib/std/front.nu`
$ `stdlib/std/channel.nu`
$ `stdlib/std/thread.nu`
$ `h264_state.nu`
$ `h264_slice.nu`
$ `h264_cabac.nu`
$ `h264_tables.nu`
$ `h264_deblock.nu`
$ `h264_poc.nu`
$ `h264_motion.nu`
$ `h264_inter.nu`
$ `h264_mb.nu`
$ `enc_pen.nu`
$ `enc_sets.nu`
$ `enc_state.nu`
$ `enc_kept.nu`
$ `enc_mode.nu`

// What a picture came to.
: E4Coded {
    ( Vec u ) data  // the slice's NAL unit
    i check  // of the samples a decoder will have, where that was asked for
}

// Where the search of a reference may begin: a run of vectors of what was
// seen of the picture (enc_look.nu), stretched by num / 4.
: E4Hint { ( Front i32 ) seen i run i num }

// A picture to be coded: all it takes, and nothing that anyone else would
// change.
: E4Job {
    ( Arc E4Tables ) t
    E4Head head
    i w
    i h
    i width  // the part of it that is shown
    i height
    ( Front u ) source
    ( Arc ( Vec i32 ) ) qps
    ( Vec E4Kept ) refs0
    ( Vec E4Kept ) refs1
    ( Vec E4Hint ) hints  // for each of these
    ( FrontWriter u ) samples  // …of a picture that is kept, else empty
    ( FrontWriter i32 ) motion
    i uid
    i effort
    b check
    ( Channel E4Coded ) to
}

// Where a thread does it, one picture after another.
: E4Canvas {
    i w
    i h
    ( Vec u ) y
    ( Vec u ) cb
    ( Vec u ) cr
    ( Vec i32 ) motion
    H4Mbs mbs
    E4Work work
    E4Rows room
    ( Vec H4Edges ) edges
    ( Vec u ) out
    ( Vec u ) states
    Semaphore turn  // to be running
}

@ _e4_canvas Semaphore turn → E4Canvas {
    ^ @ E4Canvas {
        0 0 ( vec_new [u] ) ( vec_new [u] ) ( vec_new [u] ) ( vec_new [i32] ) ( _h4_mbs 0 0 1 ) ( _e4_work ) ( _e4_rows_room 0 )
        ( vec_new [H4Edges] ) ( vec_new [u] ) ( vec_zeroed [u] 1024 ) turn
    }
}

// More than any macroblock takes at the lowest quantiser there is.
: i __EP_MOST 900

@ __ep_fit inout E4Canvas v i w i h → v {
    ? & == . v w w == . v h h { ( _h4_mbs_clear . v mbs ) ^ } {}
    : i n * w h
    = . v w w
    = . v h h
    = . v y ( vec_zeroed [u] * 256 n )
    = . v cb ( vec_zeroed [u] * 64 n )
    = . v cr ( vec_zeroed [u] * 64 n )
    = . v motion ( vec_zeroed [i32] * H4_MOTION n )
    = . v mbs ( _h4_mbs w h 1 )
    = . v room ( _e4_rows_room w )
    = . v out ( vec_zeroed [u] + 256 * __EP_MOST n )
    ( vec_clear [H4Edges] . v edges )
    ( vec_push [H4Edges] . v edges @ H4Edges { 0 0 0 0 0 } )
}

// Rows of macroblocks further down than the one at hand its vectors may
// reach.
@ _e4_reach_of i h → i { : i r / + h 11 22 ^ ? < r 2 2 r }

@ __ep_slicing E4Job j → H4Slicing {
    : E4Head h . j head
    : ( Vec i ) uids0 ( vec_new [i] )
    : ( Vec i ) uids1 ( vec_new [i] )
    ~ r . j refs0 { ( vec_push [i] uids0 . r uid ) }
    ~ r . j refs1 { ( vec_push [i] uids1 . r uid ) }
    : ( Vec i32 ) weights ( vec_zeroed [i32] 1024 )
    : ~ i a 0
    ~ < a ( vec_len [E4Kept] . j refs0 ) {
        : ~ i c 0
        ~ < c ( vec_len [E4Kept] . j refs1 ) {
            : i far ( _h4_stretch . h poc . ( vec_at [E4Kept] . j refs0 a ) poc . ( vec_at [E4Kept] . j refs1 c ) poc F )
            : i w >> far 2
            ( vec_put [i32] weights + * a 32 c # i32 ? | == far -10000 | < w -64 > w 128 32 w )
            = c + c 1
        }
        = a + a 1
    }
    ^ @ H4Slicing {
        . h kind F T F T F T . h refs0 . h refs1 0 0 2 weights 0 0 T T uids0 ( vec_new [i] ) uids1 @ H4Way { H4_WAY_SAME 0 0 }
    }
}

// Code the macroblocks of row `y`.
simd @ __ep_row inout E4Work w inout E4Scene sc inout E4Pen p i y → v {
    : i first * y . . sc h w
    : i kind . . sc h kind
    : ~ i x 0
    ~ < x . . sc h w {
        ( _h4_begin . w k . sc h + first x )
        : i want # i ( slice_at [i32] . sc qps + first x )
        : i least - . w last_qp 25
        : i most + . w last_qp 25
        = . w qp ? < want least least ? > want most most want
        = . w qp_c ( _h4_chroma_qp . . sc h chroma_qps . w qp 0 )
        = . w lambda ( _e4_lambda . w qp )
        = . w price # i * 256.0 ( pow 2.0 / # f - . w qp 12 6.0 )
        ? == kind H4_I { ( _e4_mb_i w sc p ) } ? == kind H4_P { ( _e4_mb_p w sc p ) } { ( _e4_mb_b w sc p ) }
        = x + x 1
        ? | < x . . sc h w < * 16 + y 1 . sc tall { ( _e4_not_final p ) } {}
    }
}

// What the samples would have to be for the weight to make them these.
@ __ep_unweigh ( Slice u ) s E4Weight t → ( Vec u ) {
    : ( Vec u ) to ( vec_with_cap [u] 256 )
    : ~ i k 0
    ~ < k 256 {
        : i v / + << - k . t luma_add . t shift / . t luma 2 . t luma
        ( vec_push [u] to # u ? < v 0 0 ? > v 255 255 v )
        = k + k 1
    }
    : ( Slice u ) table ( slice_from_vec [u] to )
    : ( Vec u ) out ( vec_with_cap [u] ( slice_len [u] s ) )
    = k 0
    ~ < k ( slice_len [u] s ) { ( vec_push [u] out ( slice_at [u] table # i ( slice_at [u] s k ) ) ) = k + k 1 }
    ^ out
}

@ __ep_hint E4Hint o i n Semaphore turn ( Vec i32 ) out → v {
    ( _e4_wait [i32] . o seen 1 turn )
    : ( FrontView i32 ) v ( front_view [i32] . o seen )
    : ( Slice i32 ) run ( slice_window [i32] ( front_lane [i32] v 0 ) * . o run n n )
    : ~ i k 0
    ~ < k n {
        : i32 mv ( slice_at [i32] run k )
        ( vec_push [i32] out ? == . o num 4 mv ( _h4_mv / * ( _h4_mv_x mv ) . o num 4 / * ( _h4_mv_y mv ) . o num 4 ) )
        = k + k 1
    }
}

@ __ep_look_up ( Vec E4Kept ) from i need i all Semaphore turn ( Vec ( FrontView u ) ) out → v {
    ~ r from {
        ( _e4_wait [u] . r samples ? < need all need all turn )
        ( vec_push [( FrontView u )] out ( front_view [u] . r samples ) )
    }
}

@ _e4_job inout E4Canvas v sink E4Job from → v {
    : ~ E4Job j from
    : ~ ( FrontWriter u ) samples ( mem_replace [( FrontWriter u )] . j samples ( _e4_no_samples ) )
    : ~ ( FrontWriter i32 ) motion ( mem_replace [( FrontWriter i32 )] . j motion ( _e4_no_motion ) )
    : i w . j w
    : i h . j h
    ( __ep_fit v w h )
    : E4Tables t ( arc_get [E4Tables] . j t )
    : E4Head head . j head
    : H4Slicing s ( __ep_slicing j )
    : ( Slice u ) states ( slice_from_vec [u] . v states )
    ( _h4_cabac_reset states . . t h starts ? == . head kind H4_I 0 1 . head qp )
    : ( Vec u ) said ( _e4_slice head )
    : i begin ( vec_len [u] said )
    : ( Slice u ) out ( slice_from_vec [u] . v out )
    : i _n ( slice_copy [u] out ( slice_from_vec [u] said ) )
    : ~ E4Pen p ( _e4_pen out begin states ( slice_from_vec [u] . . t h cabac ) ( slice_from_vec [i32] . t price ) )
    = . . v work last_qp . head qp
    = . . . v work k qp . head qp
    = . . . v work k qp_moved F
    = . . . v work k slice 0
    : ( FrontView u ) see ( front_view [u] . j source )
    : ( Slice i32 ) qps ( slice_from_vec [i32] ( arc_get [( Vec i32 )] . j qps ) )
    : ( Vec i32 ) hints ( vec_with_cap [i32] * * w h ( vec_len [E4Hint] . j hints ) )
    ~ one . j hints { ( __ep_hint one * w h . v turn hints ) }
    : ( Vec u ) like ( vec_new [u] )
    ? . . head weight on { ( vec_extend [u] like ( __ep_unweigh ( front_lane [u] see 0 ) . head weight ) ) } {}
    : i reach ( _e4_reach_of h )
    : ( Vec ( FrontView i32 ) ) moves ( vec_new [( FrontView i32 )] )
    : i units + h * 2 E4_MARGIN
    : ~ i kept 0
    : ~ i y 0
    ~ < y h {
        : ( Vec ( FrontView u ) ) looks ( vec_with_cap [( FrontView u )] 8 )
        : i need ? >= + + y reach 1 h units + + + y reach 1 E4_MARGIN
        ( __ep_look_up . j refs0 need units . v turn looks )
        ( __ep_look_up . j refs1 need units . v turn looks )
        : ( Vec E4Look ) planes ( vec_with_cap [E4Look] 8 )
        : ~ i k 0
        ~ look looks {
            : i n0 ( vec_len [E4Kept] . j refs0 )
            ( vec_push [E4Look] planes ( _e4_look look w ? < k n0 . ( vec_at [E4Kept] . j refs0 k ) uid . ( vec_at [E4Kept] . j refs1 - k n0 ) uid ) )
            = k + k 1
        }
        ( vec_clear [( FrontView i32 )] moves )
        ? > ( vec_len [E4Kept] . j refs1 ) 0 {
            : ( Front i32 ) f . ( vec_at [E4Kept] . j refs1 0 ) motion
            ( _e4_wait [i32] f + y 1 . v turn )
            ( vec_push [( FrontView i32 )] moves ( front_view [i32] f ) )
        } {}
        : ( Slice i32 ) col ? > ( vec_len [( FrontView i32 )] moves ) 0 ( front_lane [i32] ( vec_at [( FrontView i32 )] moves 0 ) 0 ) ( slice_empty [i32] )
        : H4Rows rows @ H4Rows { ( slice_from_vec [u] . v y ) ( slice_from_vec [u] . v cb ) ( slice_from_vec [u] . v cr ) ( slice_from_vec [i32] . v motion ) 0 }
        : ~ E4Scene sc @ E4Scene {
            ( _h4_scene s . t h ( slice_from_vec [i32] . t scales ) ( _h4_seen . v mbs ) w rows * 16 w @ H4Col { col w . s way } ( slice_empty [H4Plane] ) ( slice_empty [( Front u )] ) )
            ( front_lane [u] see 0 ) ? . . head weight on ( slice_from_vec [u] like ) ( front_lane [u] see 0 ) ( front_lane [u] see 1 ) ( front_lane [u] see 2 )
            qps ( slice_from_vec [i32] . t factors4 ) ( slice_from_vec [i32] . t factors8 ) ( slice_from_vec [f] . t worths4 ) ( slice_from_vec [f] . t worths8 )
            ( slice_from_vec [i32] . t price ) ( slice_from_vec [i32] . t reach )
            ( slice_from_vec [E4Look] planes ) ( slice_from_vec [i32] hints ) . head weight
            * w h - * 16 reach 2 * 16 h . j effort
        }
        ( __ep_row . v work sc p y )
        ( _h4_mbs_next_row . v mbs 1 )
        ? > y 0 { ( __ep_filter v t rows - y 1 ) } {}
        ? == + y 1 h { ( __ep_filter v t rows y ) } {}
        // what is finished now
        ? > ( front_units [u] ( front_reader [u] samples ) ) 0 {
            : i row * H4_MOTION w
            : i _m ( slice_copy [i32] ( slice_window [i32] ( front_rest [i32] motion 0 ) 0 row ) ( slice_window [i32] ( slice_from_vec [i32] . v motion ) * y row row ) )
            ( front_publish [i32] motion 1 )
            : i to ? == + y 1 h units ? < y 2 0 + y - E4_MARGIN 1
            ~ < kept to {
                ( _e4_keep_row . rows y . rows cb . rows cr w h kept 0 . v room samples )
                ( front_publish [u] samples 1 )
                = kept + kept 1
            }
        } {}
        = y + y 1
    }
    : i len ( _e4_final p )
    : i check ? . j check ( _e4_check v . j width . j height ) 0
    : b _sent ( chan_send [E4Coded] . j to @ E4Coded { ( _e4_nal ( _e4_slice_head head ) out len ) check } )
}

simd @ __ep_filter E4Canvas v E4Tables t H4Rows rows i y → v { ( _h4_deblock_row . v mbs . v edges . . t h edges . . t h chroma_qps rows y F F ) }

// A sum over the samples that are shown, for the tests.
@ _e4_check E4Canvas v i width i height → i {
    : ~ i a 1
    : ~ i lane 0
    ~ < lane 3 {
        : ( Slice u ) s ( slice_from_vec [u] ? == lane 0 . v y ? == lane 1 . v cb . v cr )
        : i stride * . v w ? == lane 0 16 8
        : i wide ? == lane 0 width / + width 1 2
        : i high ? == lane 0 height / + height 1 2
        : ~ i y 0
        ~ < y high {
            : ( Slice u ) r ( slice_window [u] s * y stride wide )
            : ~ i x 0
            ~ < x wide { = a & + * a 31 # i ( slice_at [u] r x ) 1152921504606846975 = x + x 1 }
            = y + y 1
        }
        = lane + lane 1
    }
    ^ a
}
