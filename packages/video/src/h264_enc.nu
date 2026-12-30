// packages/video/src/h264_enc.nu — pictures into an H.264 stream.
//
// High profile: 8 × 8 and 4 × 4 transforms, arithmetic coding, P pictures
// with up to three references, B pictures in pyramids, one slice each.
// Pictures are given one by one and come out as packets some time later, in
// the order they are decoded. The same pictures give the same stream at any
// number of threads.
//
//   ( h264_encoder width height num den how )  → E4Encoder
//   ( h264_push e image )                      → v      one more picture
//   ( h264_push_planes e samples )             → v      …as Y, Cb and Cr
//   ( h264_packet e )                          → ?E4Packet   one that is due
//   ( h264_end e )                             → v      there is no more
//
//   ( h264_setup e )                           → ( Vec u )   what MP4 says of it

$ `stdlib/core/vec.nu`
$ `stdlib/core/mem.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/arc.nu`
$ `stdlib/std/front.nu`
$ `stdlib/std/channel.nu`
$ `deps/image/src/core.nu`
$ `h264_slice.nu`
$ `enc_sets.nu`
$ `enc_state.nu`
$ `enc_kept.nu`
$ `enc_source.nu`
$ `enc_look.nu`
$ `enc_plan.nu`
$ `enc_picture.nu`
$ `enc_crew.nu`

: E4How {
    f crf  // constant quality: 0 to 51, lower is better
    i threads
    i keyint  // pictures from one that refers to nothing to the next, at most
    i effort
    b check  // sum up what a decoder will show, for the tests
}

: E4Packet {
    ( Vec u ) data  // one NAL unit, without a length or a start code
    i at  // which picture it is, in the order they are shown
    i kind
    b key  // decoding can begin here
    i check
}

: __E4Wait { ( Channel E4Coded ) from i at i kind }

: E4Encoder {
    E4Shape shape
    E4How how
    ( Arc E4Tables ) t
    E4Crew crew
    ( FrontPool u ) pool
    ( FrontPool i32 ) words
    E4Pools pools
    ( Vec E4Shot ) line  // from the last one coded on, in the order they are shown
    i given  // pictures so far
    i seen  // …that are being looked at
    i named  // of `line`: those whose kind is known
    i sent  // …and those that are being coded
    b over
    i group  // the last picture found to begin a group
    i base  // …and the last coded one
    i groups
    ( Vec E4Kept ) refs
    i num
    i uid
    ( Vec __E4Wait ) waiting  // in the order they are decoded
    ( Vec u ) sps
    ( Vec u ) pps
}

// So many pictures behind a run are asked what they owe to it.
: i E4_HORIZON 36

// Pictures kept to refer to.
: i E4_REFS 4

// What a side of the picture is in the stream: with chroma of half the size
// only an even number can be said, so the last row or column of an odd one is
// there twice.
@ h264_side i n → i { ^ + n & n 1 }

@ h264_encoder i width i height i num i den E4How how → E4Encoder {
    : i w / + width 15 16
    : i h / + height 15 16
    : E4Shape s @ E4Shape { width height w h num den E4_REFS 2 }
    : i keep + E4_HORIZON 24
    ^ @ E4Encoder {
        s how ( arc_new [E4Tables] ( _e4_tables ) ) ( _e4_crew . how threads )
        ( front_pool [u] * 2 keep ) ( front_pool [i32] * 2 keep ) ( _e4_pools + 8 * 2 . how threads )
        ( vec_new [E4Shot] ) 0 0 0 0 F 0 0 0 ( vec_new [E4Kept] ) 0 1 ( vec_new [__E4Wait] ) ( _e4_sps s ) ( _e4_pps )
    }
}

@ h264_setup E4Encoder e → ( Vec u ) { ^ ( _e4_setup . e sps . e pps ) }

// ── In ──────────────────────────────────────────────────────────────

@ __he_give inout E4Encoder e ? Image im ( Vec u ) planes → v {
    : E4Shape s . e shape
    : E4Fresh fresh ( _e4_fresh . e pool . e words . s w . s h )
    : E4Source source ( _e4_fresh_source fresh )
    ( _e4_crew_do . e crew ( _e4_task_make @ E4Make { fresh im planes . s width . s height . s w . s h } ) )
    // what is seen of it is known later: until then an empty one stands there
    ( vec_push [E4Shot] . e line @ E4Shot { . e given source ( front_reader [i32] ( _e4_no_motion ) ) -1 F 0 0 } )
    = . e given + . e given 1
    ( __he_plan e )
}

// One more picture, of the stream's size.
@ h264_push inout E4Encoder e Image im → v { ( __he_give e @ ?Image { T im } ( vec_new [u] ) ) }

// The same as 4:2:0 samples of BT.709 in the limited range: Y, then Cb and
// Cr, without gaps.
@ h264_push_planes inout E4Encoder e ( Vec u ) planes → v { ( __he_give e @ ?Image { F } planes ) }

@ h264_end inout E4Encoder e → v {
    = . e over T
    ( __he_plan e )
}

// ── What is to be done ──────────────────────────────────────────────

// The place in `line` of picture `at`.
inline @ __he_place E4Encoder e i at → i { ^ - at - . e given ( vec_len [E4Shot] . e line ) }

@ __he_near E4Encoder e i at → ?E4Source {
    ? | < at 0 >= at . e given { ^ @ ?E4Source { F } } {}
    ^ @ ?E4Source { T . ( vec_at [E4Shot] . e line ( __he_place e at ) ) source }
}

// Look at every picture whose neighbours are there.
@ __he_scan inout E4Encoder e → v {
    ~ < . e seen - . e given ? . e over 0 E4_AHEAD {
        : i at . e seen
        : ( Vec ? E4Source ) back ( vec_new [? E4Source] )
        : ( Vec ? E4Source ) ahead ( vec_new [? E4Source] )
        : ~ i k 1
        // (what lies before the group is of no use, but it is not known yet
        // where that begins)
        ~ <= k E4_BACK { ( vec_push [? E4Source] back ( __he_near e ? >= ( __he_place e - at k ) 0 - at k -1 ) ) = k + k 1 }
        = k 1
        ~ <= k E4_AHEAD { ( vec_push [? E4Source] ahead ( __he_near e + at k ) ) = k + k 1 }
        : ( FrontWriter i32 ) to ( _e4_seen_writer . e words . . e shape w . . e shape h )
        : i place ( __he_place e at )
        : E4Source own ( mem_dup . ( vec_at [E4Shot] . e line place ) source )
        : b _put ( vec_set [E4Shot] . e line place @ E4Shot { at ( mem_dup own ) ( front_reader [i32] to ) -1 F 0 0 } )
        ( _e4_crew_do . e crew ( _e4_task_scan @ E4Scan { . . e shape w . . e shape h own back ahead to } ) )
        = . e seen + . e seen 1
    }
}

// Whether picture `k` of `line` begins a group.
@ __he_opens inout E4Encoder e i k → b {
    : E4Shot x ( vec_at [E4Shot] . e line k )
    ? == . x at 0 { ^ T } {}
    : i since - . x at . e group
    ? >= since . . e how keyint { ^ T } {}
    // (soon after the last one it is no more than a picture hard to predict)
    ^ & >= since E4_GROUP ( _e4_new_scene x * . . e shape w . . e shape h )
}

: i E4_GROUP 12

@ __he_plan inout E4Encoder e → v {
    ( __he_scan e )
    : ~ b more T
    ~ more {
        // (those looked at just now are left alone for a while, so that nobody
        // sleeps for them)
        : i left - - ( __he_place e . e seen ) . e named ? . e over 0 . . e how threads
        ? | <= left 0 & < left E4_RUN ! . e over { = more F } {
            // up to where the next group begins
            : ~ i free 0
            ~ & & < free E4_RUN < free left ! ( __he_opens e + . e named free ) { = free + free 1 }
            ? == free 0 {
                : i place . e named
                = . e group . ( vec_at [E4Shot] . e line place ) at
                : b _put ( vec_update [E4Shot] . e line place \ inout E4Shot x → v { = . x kind H4_I = . x kept T } )
                = . e named + . e named 1
            } {
                : i len ( _e4_run_length . e line - . e named 1 free * . . e shape w . . e shape h )
                ( _e4_name_run . e line - . e named 1 len )
                = . e named + . e named len
            }
        }
    }
    = more T
    ~ more { = more ( __he_send e ) }
    // what is coded is only looked back at by those not yet looked at
    : i done - ( __he_place e ? < . e seen + ( __he_first e ) . e sent . e seen + ( __he_first e ) . e sent ) E4_BACK
    ? > done 0 {
        = . e line ( vec_split_off_packed [E4Shot] . e line done )
        = . e named - . e named done
        = . e sent - . e sent done
    } {}
}

inline @ __he_first E4Encoder e → i { ^ - . e given ( vec_len [E4Shot] . e line ) }

// Have the next run coded, if enough is known of what follows it.
@ __he_send inout E4Encoder e → b {
    : i from . e sent
    ? >= from . e named { ^ F } {}
    : ~ i last from
    ~ == . ( vec_at [E4Shot] . e line last ) kind H4_B { = last + last 1 }
    // up to the next group, or the horizon
    : ~ i to last
    ~ & & < + to 1 . e named < - to last E4_HORIZON != . ( vec_at [E4Shot] . e line + to 1 ) kind H4_I { = to + to 1 }
    : b enough | . e over | < + to 1 . e named >= - to last E4_HORIZON
    ? ! enough { ^ F } {}
    // (whole runs only)
    ~ == . ( vec_at [E4Shot] . e line to ) kind H4_B { = to - to 1 }
    : i n * . . e shape w . . e shape h
    : ( Vec f ) owed ( _e4_owed . e line from to . . e shape w . . e shape h )
    : ( Vec i ) coded ( _e4_order . e line from last )
    ~ k coded {
        : E4Shot x ( vec_at [E4Shot] . e line k )
        : ( Vec i32 ) qps ( _e4_qps x + . . e how crf E4_CRF_OVER ( slice_window [f] ( slice_from_vec [f] owed ) * n - k from n ) )
        ( __he_code e x qps )
    }
    = . e sent + last 1
    ^ T
}

// What a quality of 0 is above a quantiser of 0, before anything is owed.
: f E4_CRF_OVER 4.0

// ── One picture ─────────────────────────────────────────────────────

// The nearest `most` references on one side of order count `poc`, as places
// in `refs`.
@ __he_nearest ( Vec E4Kept ) refs i poc b before i most → ( Vec i ) {
    : ( Vec i ) out ( vec_new [i] )
    : ~ i edge poc
    ~ < ( vec_len [i] out ) most {
        : ~ i best -1
        : ~ i at 0
        : ~ i k 0
        ~ < k ( vec_len [E4Kept] refs ) {
            : i p . ( vec_at [E4Kept] refs k ) poc
            ? & ? before < p edge > p edge | < best 0 ? before > p at < p at { = best k = at p } {}
            = k + k 1
        }
        ? < best 0 { ^ out } {}
        ( vec_push [i] out best )
        = edge at
    }
    ^ out
}

@ __he_hint E4Shot x i distance → E4Hint {
    ? > distance 0 { ^ @ E4Hint { . x seen * 2 - ? > distance E4_BACK E4_BACK distance 1 ? > distance E4_BACK distance 4 } } {}
    : i d - 0 distance
    ^ @ E4Hint { . x seen * 2 + E4_BACK - ? > d E4_AHEAD E4_AHEAD d 1 ? > d E4_AHEAD * 2 d 4 }
}

@ __he_code inout E4Encoder e E4Shot x ( Vec i32 ) qps → v {
    : E4Shape s . e shape
    : b idr == . x kind H4_I
    ? idr {
        ( vec_clear [E4Kept] . e refs )
        = . e num 0
        = . e groups + . e groups 1
        = . e base . x at
    } {}
    : i poc ? idr 0 * 2 - . x at . e base
    : ( Vec i ) near0 ? idr ( vec_new [i] ) ( __he_nearest . e refs poc T ? == . x kind H4_P 3 2 )
    : ( Vec i ) near1 ? == . x kind H4_B ( __he_nearest . e refs poc F 1 ) ( vec_new [i] )
    : ( Vec E4Kept ) refs0 ( vec_new [E4Kept] )
    : ( Vec E4Kept ) refs1 ( vec_new [E4Kept] )
    : ( Vec E4Hint ) hints ( vec_new [E4Hint] )
    : ( Vec i ) order ( vec_new [i] )
    : ~ b plain T
    ~ k near0 {
        : E4Kept r ( vec_at [E4Kept] . e refs k )
        : i back - . e num . r num
        ? & > ( vec_len [i] order ) 0 != back + 1 ( vec_len [i] order ) { = plain F } {}
        ? & == ( vec_len [i] order ) 0 != back 1 { = plain F } {}
        ( vec_push [i] order back )
        ( vec_push [E4Hint] hints ( __he_hint x / - poc . r poc 2 ) )
        ( vec_push [E4Kept] refs0 r )
    }
    ~ k near1 {
        : E4Kept r ( vec_at [E4Kept] . e refs k )
        ( vec_push [E4Hint] hints ( __he_hint x / - poc . r poc 2 ) )
        ( vec_push [E4Kept] refs1 r )
    }
    // (a B slice's lists are in this order unsaid)
    ? | plain != . x kind H4_P { ( vec_clear [i] order ) } {}
    : ~ i sum 0
    ~ q qps { = sum + sum # i q }
    : i mean / sum * . s w . s h
    : ( FrontWriter u ) samples ? . x kept ( _e4_kept_samples . e pools . s w . s h ) ( _e4_no_samples )
    : ( FrontWriter i32 ) motion ? . x kept ( _e4_kept_motion . e pools . s w . s h ) ( _e4_no_motion )
    : ( Front u ) see ( front_reader [u] samples )
    : ( Front i32 ) moved ( front_reader [i32] motion )
    : ( Channel E4Coded ) to ( chan_new [E4Coded] )
    ( vec_push [__E4Wait] . e waiting @ __E4Wait { ( mem_dup to ) . x at . x kind } )
    : E4Head head @ E4Head { . x kind idr & . e groups 1 . x kept & . e num - << 1 E4_NUM_BITS 1 & poc - << 1 E4_POC_BITS 1 ( vec_len [E4Kept] refs0 ) ( vec_len [E4Kept] refs1 ) order ? == . x kind H4_P ( _e4_fade x * . s w . s h ) ( _e4_no_weight ) mean }
    ( _e4_crew_do . e crew ( _e4_task_code @ E4Job {
        ( mem_dup . e t ) head . s w . s h ( h264_side . s width ) ( h264_side . s height ) . . x source samples ( arc_new [( Vec i32 )] qps ) refs0 refs1 hints samples motion . e uid . . e how effort . . e how check to
    } ) )
    ? . x kept {
        ? >= ( vec_len [E4Kept] . e refs ) . s refs { : ?E4Kept _oldest ( vec_remove [E4Kept] . e refs 0 ) } {}
        ( vec_push [E4Kept] . e refs @ E4Kept { see moved . e uid poc . e num } )
        = . e num + . e num 1
    } {}
    = . e uid + . e uid 1
}

// ── Out ─────────────────────────────────────────────────────────────

// The next packet, once so many more are on their way that nobody would be
// kept waiting for it; after the end each of them until there is none.
@ h264_packet inout E4Encoder e → ?E4Packet {
    : i n ( vec_len [__E4Wait] . e waiting )
    ? | == n 0 & ! . e over < n * 3 . . e how threads { ^ @ ?E4Packet { F } } {}
    ?? ( vec_remove [__E4Wait] . e waiting 0 ) {
        F → { ^ @ ?E4Packet { F } }
        T w → {
            ?? ( chan_recv [E4Coded] . w from ) {
                T c → { ^ @ ?E4Packet { T @ E4Packet { . c data . w at . w kind == . w kind H4_I . c check } } }
                F → { ^ @ ?E4Packet { F } }
            }
        }
    }
}
