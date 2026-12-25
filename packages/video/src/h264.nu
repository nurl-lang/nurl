// packages/video/src/h264.nu — the H.264 decoder (ITU-T H.264 | ISO/IEC
// 14496-10): Constrained Baseline, Main and High, 8 bits, 4:2:0 and grey.
//
// An interlaced frame comes as two pictures, a field each, or as one whose
// macroblocks are taken in pairs. Either way a frame is what comes out, with
// the word that it holds two fields.
//
//   h264_bits, h264_sets, h264_slice     what the headers say
//   h264_poc, h264_refs                  time, and pictures referred to
//   h264_cavlc, h264_cabac, h264_syntax  the two entropy codings
//   h264_mb, h264_motion                 a macroblock's description
//   h264_recon, h264_intra, h264_inter,
//   h264_idct, h264_deblock              its samples
//   h264_picture, h264_crew              a picture out of slices, by whom
//
// This file takes packets apart into NAL units, puts slices together into
// pictures, keeps the ones others refer to, and hands them out in the order
// they are shown.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/mem.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/option.nu`
$ `stdlib/std/arc.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/front.nu`
$ `stdlib/std/atomic.nu`
$ `stdlib/std/channel.nu`
$ `err.nu`
$ `timebase.nu`
$ `demux.nu`
$ `frame.nu`
$ `decode.nu`
$ `h264_bits.nu`
$ `h264_sets.nu`
$ `h264_slice.nu`
$ `h264_poc.nu`
$ `h264_refs.nu`
$ `h264_state.nu`
$ `h264_tables.nu`
$ `h264_deblock.nu`
$ `h264_motion.nu`
$ `h264_mb.nu`
$ `h264_picture.nu`
$ `h264_crew.nu`

: i H4_NO_LEAD -9223372036854775808

: i H4_IN_LINE 2

// Slices in a picture: one a macroblock in 1080p. What is kept of each is
// many times its size in the file.
: i H4_MAX_SLICES 8192

// So many of them may be on their way, or those of one picture.
: i H4_MAX_STRIPS 1024

// More threads than this have nothing to do for the wait on each other, and
// each keeps a picture.
: i H4_MAX_THREADS 16

// A picture that waits for its turn to be shown. `how` it came out is known
// when it is finished.
: H4Shown { i poc VidFrame frame Atomic how b lost }

// One whose turn it is.
: H4Due { VidFrame frame Atomic how }

// The picture whose slices are coming in.
: H4Coming {
    H4Slice head  // of its first slice
    H4Sps sps
    H4Poc poc
    i uid
    VidPacket packet  // the one it began in
    b second  // the second field of the frame in `half`
}

// The first field of a frame while the second is still to come.
: H4Half {
    i field  // 1 the top one, 2 the bottom one
    i frame_num
    b used  // others refer to it
    H4Sps sps
    H4Poc poc
    i uid
    VidPacket packet
    H4Pic pic
    b lost
}

// The parameter sets as they came, to know one that says nothing new.
: H4SpsKept { H4Sps sps ( Vec u ) raw }

: H4PpsKept { H4Pps pps ( Vec u ) raw }

: VidH264 {
    VidStream info
    ( Arc H4Tables ) t
    H4Pools pools
    i length_bytes  // of the size before each NAL unit, 0 for start codes
    ( Vec ? H4SpsKept ) spss
    ( Vec ? H4PpsKept ) ppss
    ( Vec ? ( Arc ( Vec i32 ) ) ) scales  // of each, once a slice needs them
    b gaps  // one of them lets frame numbers be left out
    i mb_w i mb_h b grey  // of the pictures at hand
    ( Vec H4Ref ) refs
    H4PocState poc
    i last_frame_num  // of the last picture others refer to, -1 for none yet
    ? H4Pic last  // of those others refer to, to make up missing ones from:
    // the others may have been left out
    ? H4Half half
    ? H4Coming coming
    ( Vec H4Strip ) strips  // its slices
    b torn  // and some were left out
    VidPacket packet  // the packet at hand, one whole picture as a rule
    ( Vec u ) data  // its bytes
    H4Unit at  // the last unit of it that was taken
    i before  // pictures before it
    b joined  // it had the second field of a frame that began in another one
    H4Crew crew
    ( Vec ( Front u ) ) running  // the pictures being decoded, oldest first
    i abreast  // so many of them at once
    b draining  // what is due is waited for
    i uid
    i lead  // pictures shown before this refer to some from before decoding
    // began, and are not shown
    b begun  // since then there was a picture
    i kept  // pictures so far
    b unsure  // one that others refer to got lost: until the next key picture
    // the lists of what a picture refers to may name wrong ones
    ( Vec H4Shown ) waiting
    ( Vec H4Due ) ready
    i reorder  // how many may wait
    ? VideoErr trouble  // the first of the packet at hand
}

@ __h4_new VidStream f i threads → VidH264 {
    : ( Vec ? H4SpsKept ) spss ( vec_new [? H4SpsKept] )
    ~ < ( vec_len [? H4SpsKept] spss ) 32 { ( vec_push [? H4SpsKept] spss @ ?H4SpsKept { F } ) }
    : ( Vec ? H4PpsKept ) ppss ( vec_new [? H4PpsKept] )
    ~ < ( vec_len [? H4PpsKept] ppss ) 256 { ( vec_push [? H4PpsKept] ppss @ ?H4PpsKept { F } ) }
    : ( Vec ? ( Arc ( Vec i32 ) ) ) scales ( vec_new [? ( Arc ( Vec i32 ) )] )
    ~ < ( vec_len [? ( Arc ( Vec i32 ) )] scales ) 256 { ( vec_push [? ( Arc ( Vec i32 ) )] scales @ ?( Arc ( Vec i32 ) ) { F } ) }
    ^ @ VidH264 {
        f ( arc_new [H4Tables] ( _h4_tables ) ) ( _h4_pools 20 ) 0 spss ppss scales F 0 0 F ( vec_new [H4Ref] ) ( _h4_poc_start ) -1
        @ ?H4Pic { F } @ ?H4Half { F } @ ?H4Coming { F } ( vec_new [H4Strip] ) F @ VidPacket { 0 0 0 VID_TS_NONE VID_TS_NONE 0 F F F 0 } ( vec_new [u] ) @ H4Unit { 0 -1 F } 0 F ( _h4_crew threads ) ( vec_new [( Front u )] ) 1 F 0
        H4_NO_LEAD F 0 F ( vec_new [H4Shown] ) ( vec_new [H4Due] ) 0 @ ?VideoErr { F }
    }
}

@ __h4_note inout VidH264 d VideoErr e → v {
    ? ! ( opt_is_some [VideoErr] . d trouble ) { = . d trouble @ ?VideoErr { T e } } {}
}

// ── NAL units ───────────────────────────────────────────────────────

// Where the next start code (0 0 1) begins, or the end.
@ __h4_start_code ( Slice u ) d i from → i {
    : i n ( slice_len [u] d )
    : ~ i p + from 2
    ~ < p n {
        : i c ( slice_byte d p )
        ? > c 1 { = p + p 3 } {
            ? & == c 1 & == 0 ( slice_byte d - p 1 ) == 0 ( slice_byte d - p 2 ) { ^ - p 2 } {}
            = p + p 1
        }
    }
    ^ n
}

// The next NAL unit of a packet: where it lies, `size` -1 after the last,
// and whether the packet ends before it does.
: H4Unit { i from i size b short }

@ __h4_next_unit i length_bytes ( Slice u ) data H4Unit u → H4Unit {
    : i n ( slice_len [u] data )
    : i at + . u from . u size
    ? == length_bytes 0 {
        : i from + ( __h4_start_code data at ) 3
        ? >= from n { ^ @ H4Unit { n -1 F } } {}
        : ~ i end ( __h4_start_code data from )
        ~ & > end from == 0 ( slice_byte data - end 1 ) { = end - end 1 }
        ^ @ H4Unit { from - end from F }
    } {}
    ? > + at length_bytes n { ^ @ H4Unit { n -1 F } } {}
    : ~ i size 0
    : ~ i k 0
    ~ < k length_bytes { = size | << size 8 ( slice_byte data + at k ) = k + k 1 }
    : i left - - n at length_bytes
    ^ @ H4Unit { + at length_bytes ? > size left left size > size left }
}

@ __h4_unit_first → H4Unit { ^ @ H4Unit { 0 0 F } }

// Take the NAL units of a packet, or of a stream's setup, from behind `u`
// on. `sets_only`: parameter sets and nothing else. It stops where a picture
// is whole, for a packet may hold many; answers the last unit taken, with
// `size` -1 when that was all.
@ __h4_units inout VidH264 d ( Slice u ) data H4Unit from b sets_only → H4Unit {
    : i kept . d kept
    : ~ H4Unit u from
    ~ & >= . u size 0 == kept . d kept {
        = u ( __h4_next_unit . d length_bytes data u )
        ? . u short { ( __h4_note d ( vid_err_damaged `an H.264 packet is cut short` ) ) } {}
        ? > . u size 0 { ( __h4_unit d ( slice_window [u] data . u from . u size ) sets_only ) } {}
    }
    ^ u
}

@ __h4_unit inout VidH264 d ( Slice u ) unit b sets_only → v {
    : i head ( slice_byte unit 0 )
    : i kind & head 31
    : i ref_idc & >> head 5 3
    ? | == kind 7 == kind 8 {
        ?? ( __h4_set d unit kind ) { T _ → {} F e → { ( __h4_note d e ) } }
        ^
    } {}
    ? sets_only { ^ } {}
    ? | == kind 1 == kind 5 {
        ?? ( __h4_slice_unit d unit ref_idc == kind 5 ) { T _ → {} F e → { ( __h4_note d e ) } }
        ^
    } {}
    ? & >= kind 2 <= kind 4 { ( __h4_note d ( vid_err_unsupported `H.264 with data partitioning is not decoded here` ) ) } {}
    // the others: comments, delimiters, layers this decoder does not know
}

@ __h4_set inout VidH264 d ( Slice u ) unit i kind → !v VideoErr {
    : ( Vec u ) raw ( vec_new [u] )
    : i len ( _h4_unstuff ( slice_window [u] unit 1 - ( slice_len [u] unit ) 1 ) raw )
    : ~ H4Bits b ( _h4_bits ( slice_from_vec [u] raw ) len )
    ? == kind 7 {
        : H4Sps s \ ( _h4_sps b )
        : i id . s id
        : b known ?? ( vec_at [? H4SpsKept] . d spss id ) { T k → ( bytes_eq . k raw raw ) F → F }
        ? known { ^ @ !v VideoErr { T 0 } } {}
        // The picture at hand is over, and what was said with the old one
        // is not true with this one.
        ( __h4_finish d )
        : ~ i k 0
        ~ < k 256 {
            : b of ?? ( vec_at [? H4PpsKept] . d ppss k ) { T p → == . . p pps sps id F → F }
            ? of { ( vec_put [? H4PpsKept] . d ppss k @ ?H4PpsKept { F } ) } {}
            = k + k 1
        }
        ? . s gaps { = . d gaps T } {}
        ( vec_put [? H4SpsKept] . d spss id @ ?H4SpsKept { T @ H4SpsKept { s raw } } )
        ^ @ !v VideoErr { T 0 }
    } {}
    : i id ( _h4_ue b )
    : i sps_id ( _h4_ue b )
    ? | > id 255 > sps_id 31 { ^ @ !v VideoErr { F ( vid_err_damaged `an H.264 picture header is damaged` ) } } {}
    : b known ?? ( vec_at [? H4PpsKept] . d ppss id ) { T k → ( bytes_eq . k raw raw ) F → F }
    ? known { ^ @ !v VideoErr { T 0 } } {}
    ?? ( vec_at [? H4SpsKept] . d spss sps_id ) {
        F → { ^ @ !v VideoErr { F ( vid_err_damaged `an H.264 picture header belongs to no sequence` ) } }
        T s → {
            : H4Pps p \ ( _h4_pps b id sps_id . s sps )
            ( __h4_finish d )
            ( vec_put [? H4PpsKept] . d ppss id @ ?H4PpsKept { T @ H4PpsKept { p raw } } )
            ( vec_put [? ( Arc ( Vec i32 ) )] . d scales id @ ?( Arc ( Vec i32 ) ) { F } )
        }
    }
    ^ @ !v VideoErr { T 0 }
}

// The scaling factors of picture parameter set `p`.
@ __h4_scales_of inout VidH264 d H4Pps p → ( Arc ( Vec i32 ) ) {
    ?? ( vec_at [? ( Arc ( Vec i32 ) )] . d scales . p id ) { T s → { ^ ( arc_clone [( Vec i32 )] s ) } F → {} }
    : ( Arc ( Vec i32 ) ) made ( arc_new [( Vec i32 )] ( _h4_scales . p lists ) )
    ( vec_put [? ( Arc ( Vec i32 ) )] . d scales . p id @ ?( Arc ( Vec i32 ) ) { T ( arc_clone [( Vec i32 )] made ) } )
    ^ made
}

// ── Pictures ────────────────────────────────────────────────────────

// Whether slice `b` begins another picture than the one slice `a` is of
// (7.4.1.2.4).
@ __h4_another H4Slice a H4Slice b → b {
    ? | | != . a frame_num . b frame_num != . a pps . b pps != == . a ref_idc 0 == . b ref_idc 0 { ^ T } {}
    ? | | != . a poc_lsb . b poc_lsb != . a delta_bottom . b delta_bottom | != . a delta0 . b delta0 != . a delta1 . b delta1 { ^ T } {}
    ^ | != . a field . b field | != . a idr . b idr & . a idr != . a idr_id . b idr_id
}

@ __h4_slice_unit inout VidH264 d ( Slice u ) unit i ref_idc b idr → !v VideoErr {
    : ( Vec u ) payload ( vec_new [u] )
    : i len ( _h4_unstuff ( slice_window [u] unit 1 - ( slice_len [u] unit ) 1 ) payload )
    : ~ H4Bits b ( _h4_bits ( slice_from_vec [u] payload ) len )
    : i which ( _h4_slice_pps b )
    ? | < which 0 > which 255 { ^ @ !v VideoErr { F ( vid_err_damaged `an H.264 slice header is damaged` ) } } {}
    : H4Pps pps \ ( __h4_pps_of d which )
    : H4Sps s \ ( __h4_sps_of d . pps sps )
    : H4Slice h \ ( _h4_slice b ref_idc idr s pps )
    // a second copy of something, in case the first is lost
    ? > . h redundant 0 { ^ @ !v VideoErr { T 0 } } {}
    : b new ?? . d coming { T c → ( __h4_another . c head h ) F → T }
    ? new {
        ( __h4_finish d )
        ( __h4_begin d s h )
    } {}
    // One that begins before the last one did, or one more than any level
    // comes to, adds nothing to the picture.
    : i n ( vec_len [H4Strip] . d strips )
    ? | >= n H4_MAX_SLICES & > n 0 < . h first . ( vec_at [H4Strip] . d strips - n 1 ) first { = . d torn T ^ @ !v VideoErr { T 0 } } {}
    ( __h4_decode d s pps h payload len )
    ^ @ !v VideoErr { T 0 }
}

@ __h4_pps_of VidH264 d i id → !H4Pps VideoErr {
    ?? ( vec_at [? H4PpsKept] . d ppss id ) {
        T k → {
            : H4PpsKept one k
            ^ @ !H4Pps VideoErr { T . one pps }
        }
        F → { ^ @ !H4Pps VideoErr { F ( vid_err_damaged `an H.264 slice belongs to no picture header` ) } }
    }
}

@ __h4_sps_of VidH264 d i id → !H4Sps VideoErr {
    ?? ( vec_at [? H4SpsKept] . d spss id ) {
        T k → {
            : H4SpsKept one k
            ^ @ !H4Sps VideoErr { T . one sps }
        }
        F → { ^ @ !H4Sps VideoErr { F ( vid_err_damaged `an H.264 slice belongs to no sequence` ) } }
    }
}

// How many pictures may have to wait for one shown before them: what the
// stream says, else as many as its level lets a decoder hold (table A-1).
@ __h4_may_wait H4Sps s → i {
    : i most / H4_MAX_HELD * . s mb_w . s mb_h
    ? >= . s reorder 0 { ^ ? < . s reorder most . s reorder most } {}
    ? == . s poc_type 2 { ^ 0 } {}
    : i l . s level
    : i blocks ? <= l 10 396 ? == l 11 ? . s constrained 396 900 ? <= l 20 2376 ? == l 21 4752 ? <= l 30 8100 ? == l 31 18000 ? == l 32 20480 ? <= l 41 32768 ? == l 42 34816 ? == l 50 110400 ? <= l 52 184320 696320
    : i n / blocks * . s mb_w . s mb_h
    : i held ? > n 16 16 ? < n 1 1 n
    ^ ? < held . s refs . s refs held
}

// Whether `h` begins the second field of the frame whose first one was just
// decoded.
@ __h4_is_second VidH264 d H4Sps s H4Slice h → b {
    ^ ?? . d half {
        F → F
        T x → & & & & == . h field - 3 . x field == . h frame_num . x frame_num ! . h idr == . x used != . h ref_idc 0
        & == . . x sps mb_w . s mb_w & == . . x sps mb_h . s mb_h == . . x sps chroma . s chroma
    }
}

@ __h4_begin inout VidH264 d H4Sps s H4Slice h → v {
    ? ( __h4_is_second d s h ) {
        : i uid ?? . d half { T x → . x uid F → 0 }
        = . d coming @ ?H4Coming { T @ H4Coming { h s ( _h4_poc s h . d poc ) uid . d packet T } }
        ^
    } {}
    ( __h4_no_second d )
    ? . h idr {
        // what came before is over
        ( __h4_all_out d )
        ( vec_clear [H4Ref] . d refs )
        = . d lead H4_NO_LEAD
    } {}
    : b grey == . s chroma 0
    ? | | != . s mb_w . d mb_w != . s mb_h . d mb_h != grey . d grey {
        // another size: nothing before can be referred to or shown again
        ( __h4_all_out d )
        ( vec_clear [H4Ref] . d refs )
        = . d last @ ?H4Pic { F }
        = . d mb_w . s mb_w
        = . d mb_h . s mb_h
        = . d grey grey
    } {}
    : i max << 1 . s frame_num_bits
    // Numbers left out: pictures that were dropped on purpose, or lost.
    ? & & ! . h idr >= . d last_frame_num 0 != . h frame_num . d last_frame_num {
        : ~ i n % + . d last_frame_num 1 max
        ? & ! . s gaps != n . h frame_num { = . d unsure T } {}
        : i missing % + - . h frame_num n max max
        // only the last ones can still be referred to
        ? > missing . s refs { = n % + - . h frame_num . s refs max max } {}
        ~ != n . h frame_num {
            ( __h4_fill_gap d s n max )
            = n % + n 1 max
        }
    } {}
    ? | . h idr & . . d packet key == . h kind H4_I { = . d unsure F } {}
    : H4Poc poc ( _h4_poc s h . d poc )
    ? ! . d begun {
        = . d begun T
        ? & | . . d info counted . . d packet key ! . h idr { = . d lead ( __h4_time d . . d packet pts poc ) } {}
    } {}
    : i uid ( __h4_new_uid d )
    = . d reorder ( __h4_may_wait s )
    = . d coming @ ?H4Coming { T @ H4Coming { h s poc uid . d packet F } }
}

// A picture that is not there takes a place among the references all the
// same. Its samples are those of the last one that is.
@ __h4_stand_in H4Pic p → H4Pic { ^ @ H4Pic { . p samples . p motion . p motion2 . p apart . p how T } }

// The next frame's number. A million frames later it comes again, when nobody
// remembers the first.
@ __h4_new_uid inout VidH264 d → i {
    = . d uid & + . d uid 1 1048575
    ^ . d uid
}

@ __h4_fill_gap inout VidH264 d H4Sps s i number i max → v {
    ?? . d last {
        F → {}
        T pic → {
            ( _h4_slide . d refs . s refs number max )
            : i uid ( __h4_new_uid d )
            ( vec_push [H4Ref] . d refs @ H4Ref { uid number -1 3 0 0 0 F 0 ( __h4_stand_in pic ) } )
        }
    }
    = . d last_frame_num number
}

// A reference list as pictures, and what is to be known of each: a number no
// other has, made of the frame's and the fields that are meant (as in
// h264_refs.nu); its order count, and its fields'; its long-term number, -1
// for none.
: H4List { ( Vec H4From ) from ( Vec i ) uids ( Vec i ) pocs ( Vec i ) longs ( Vec i ) tops ( Vec i ) bottoms }

@ __h4_no_list → H4List { ^ @ H4List { ( vec_new [H4From] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) } }

@ __h4_listed H4List l H4From from i uid i poc i long i top i bottom → v {
    ( vec_push [H4From] . l from from )
    ( vec_push [i] . l uids uid )
    ( vec_push [i] . l pocs poc )
    ( vec_push [i] . l longs long )
    ( vec_push [i] . l tops top )
    ( vec_push [i] . l bottoms bottom )
}

// By how much chroma is out of place between the fields `own` and `other`
// (table 8-10): the rows of the one lie between those of the other.
@ __h4_nudge i own i other → i { ^ ? | == own 0 == own other 0 ? == own 1 -2 2 }

@ __h4_list inout VidH264 d H4Sps s H4Slice h i poc i l → H4List {
    : ( Vec i ) picks ( _h4_list . d refs h poc << 1 . s frame_num_bits l )
    : H4List out ( __h4_no_list )
    ~ p picks {
        // Where there is nothing to refer to the newest picture stands in.
        : i k ? >= p 0 ( _h4_pick_of p ) - ( vec_len [H4Ref] . d refs ) 1
        ? >= k 0 {
            : H4Ref r ( vec_at [H4Ref] . d refs k )
            : i fields ? >= p 0 ( _h4_pick_fields p ) ? == . h field 0 3 ? != . r alone 0 . r alone . h field
            ( __h4_listed out
            @ H4From { ? < p 0 ( __h4_stand_in . r pic ) . r pic ? | != . r alone 0 == fields 3 0 fields ( __h4_nudge . h field fields ) }
            + * 4 . r uid fields ( _h4_ref_poc r fields ) ? != 0 & . r longs fields . r long -1 . r top . r bottom )
        } { ( __h4_listed out @ H4From { ( __h4_stand_in ( __h4_grey d s ) ) . h field 0 } 3 0 -1 0 0 ) }
    }
    ^ out
}

// The list a field's macroblock in a frame of pairs has: of each frame the
// field of the same parity, `own`, and then the other one (8.4.2.1).
@ __h4_split H4List l i own → H4List {
    : H4List out ( __h4_no_list )
    : ~ i k 0
    ~ < k ( vec_len [H4From] . l from ) {
        : H4From from ( vec_at [H4From] . l from k )
        : ~ i j 0
        ~ < j 2 {
            : i field ? == j 0 own - 3 own
            : i top ( vec_at [i] . l tops k )
            : i bottom ( vec_at [i] . l bottoms k )
            ( __h4_listed out @ H4From { . from pic field ( __h4_nudge own field ) } | & ( vec_at [i] . l uids k ) -4 field ? == field 1 top bottom ( vec_at [i] . l longs k ) top bottom )
            = j + j 1
        }
        = k + k 1
    }
    ^ out
}

// A picture of nothing, for a stream that refers to one it never had.
@ __h4_grey inout VidH264 d H4Sps s → H4Pic {
    ?? . d last { T p → { ^ p } F → {} }
    : H4Pic p ( _h4_grey_pic . d pools . s mb_w . s mb_h == . s chroma 0 )
    = . d last @ ?H4Pic { T ( mem_dup p ) }
    ^ p
}

// How far a vector to the first picture is stretched on the way to `now`
// when it spans from one to the other (8.4.1.2.3); -10000 when it is not.
@ __h4_stretch i now i poc0 i poc1 b long → i {
    : i td ( __h4_hold - poc1 poc0 128 127 )
    ? | long == td 0 { ^ -10000 } {}
    : i tb ( __h4_hold - now poc0 128 127 )
    : i half / td 2
    : i tx / + 16384 ? < half 0 - 0 half half td
    ^ ( __h4_hold >> + * tb tx 32 6 1024 1023 )
}

inline @ __h4_hold i v i low i high → i { ^ ? < v - 0 low - 0 low ? > v high high v }

// What distances in time come to for a B slice: how vectors taken from
// another picture are stretched, and the weights of each pair of references
// when they go by distance.
@ __h4_stretches H4Slice h H4List l0 H4List l1 i now → ( Vec i ) {
    : ( Vec i ) out ( vec_new [i] )
    ? != . h kind H4_B { ^ out } {}
    : ~ i k 0
    ~ < k ( vec_len [i] . l0 pocs ) {
        ( vec_push [i] out ( __h4_stretch now ( vec_at [i] . l0 pocs k ) ( vec_at [i] . l1 pocs 0 ) >= ( vec_at [i] . l0 longs k ) 0 ) )
        = k + k 1
    }
    ^ out
}

@ __h4_distances H4List l0 H4List l1 i now → ( Vec i32 ) {
    : ( Vec i32 ) out ( vec_zeroed [i32] 1024 )
    : ~ i a 0
    ~ < a ( vec_len [i] . l0 pocs ) {
        : ~ i c 0
        ~ < c ( vec_len [i] . l1 pocs ) {
            : i far ( __h4_stretch now ( vec_at [i] . l0 pocs a ) ( vec_at [i] . l1 pocs c ) | >= ( vec_at [i] . l0 longs a ) 0 >= ( vec_at [i] . l1 longs c ) 0 )
            : i w >> far 2
            ( vec_put [i32] out + * a 32 c # i32 ? | == far -10000 | < w -64 > w 128 32 w )
            = c + c 1
        }
        = a + a 1
    }
    ^ out
}

// A slice's weights, for the two fields of each frame in its lists.
@ __h4_split_weights ( Vec i32 ) weights → ( Vec i32 ) {
    : ( Vec i32 ) out ( vec_zeroed [i32] 384 )
    : ~ i k 0
    ~ < k 384 {
        // 6 for a place, 32 places a list
        : i place / k 6
        ( vec_put [i32] out k ( vec_at [i32] weights + * 6 + & place 32 >> & place 31 1 % k 6 ) )
        = k + k 1
    }
    ^ out
}

@ __h4_far i a i b → i { ^ ? < a b - b a - a b }

// How the first picture of the second list is looked at for motion, from a
// frame's macroblock (`parity` 0) or a field's (table 8-6).
@ __h4_way H4Slice h H4List l1 i now i parity → H4Way {
    ? == ( vec_len [H4From] . l1 from ) 0 { ^ @ H4Way { H4_WAY_SAME parity 0 } } {}
    : b apart . . ( vec_at [H4From] . l1 from 0 ) pic apart
    : i nearer ? < ( __h4_far ( vec_at [i] . l1 tops 0 ) now ) ( __h4_far ( vec_at [i] . l1 bottoms 0 ) now ) 0 1
    ^ @ H4Way {
        ? == parity 0 ? apart H4_WAY_APART ? . h pairs H4_WAY_PAIRS H4_WAY_SAME ? apart H4_WAY_SAME H4_WAY_PAIRS
        parity nearer
    }
}

// What the macroblocks of a slice go by: a frame's (`parity` 0), or those of
// the top (1) or the bottom field (2), shown at `now`.
@ __h4_side H4Sps s H4Pps p H4Slice h H4List l0 H4List l1 i now i parity → H4Side {
    : i weighting ? > ( vec_len [i32] . h weights ) 0 1 ? & == . h kind H4_B == . p bipred 2 2 0
    : ( Vec i32 ) weights ? == weighting 2 ( __h4_distances l0 l1 now ) ? & == weighting 1 & . h pairs != parity 0 ( __h4_split_weights . h weights ) ( vec_clone [i32] . h weights )
    : H4Slicing slicing @ H4Slicing {
        . h kind == . s chroma 0 . p cabac != parity 0 . p dct8 . p intra_only_from_intra . s direct8
        ( vec_len [H4From] . l0 from ) ( vec_len [H4From] . l1 from ) . p cb_offset . p cr_offset
        weighting weights . h luma_shift . h chroma_shift
        . h spatial & > ( vec_len [i] . l1 longs ) 0 < ( _h4_first_or . l1 longs 0 ) 0
        ( vec_clone [i] . l0 uids ) ( __h4_stretches h l0 l1 now ) ( vec_clone [i] . l1 uids )
        ( __h4_way h l1 now parity )
    }
    ^ @ H4Side { slicing ( vec_clone [H4From] . l0 from ) ( vec_clone [H4From] . l1 from ) }
}

@ __h4_decode inout VidH264 d H4Sps s H4Pps p H4Slice h sink ( Vec u ) payload i len → v {
    : ( Arc ( Vec i32 ) ) scales ( __h4_scales_of d p )
    : H4Poc poc ?? . d coming { T c → . c poc F → @ H4Poc { 0 0 } }
    : i now ( _h4_poc_of poc )
    : H4List l0 ( __h4_list d s h now 0 )
    : H4List l1 ( __h4_list d s h now 1 )
    : ( Vec H4Side ) sides ( vec_new [H4Side] )
    ( vec_push [H4Side] sides ( __h4_side s p h l0 l1 now . h field ) )
    ? . h pairs {
        ( vec_push [H4Side] sides ( __h4_side s p h ( __h4_split l0 1 ) ( __h4_split l1 1 ) . poc top 1 ) )
        ( vec_push [H4Side] sides ( __h4_side s p h ( __h4_split l0 2 ) ( __h4_split l1 2 ) . poc bottom 2 ) )
    } {}
    : H4Strip strip @ H4Strip {
        payload len . h at . h first . h qp ? == . h kind H4_I 0 . h cabac_init
        @ H4Edges { . h deblock . h alpha . h beta . p cb_offset . p cr_offset } scales sides
    }
    ( vec_push [H4Strip] . d strips strip )
}

@ _h4_first_or ( Vec i ) v i other → i { ^ ? > ( vec_len [i] v ) 0 ( vec_at [i] v 0 ) other }

// ── A picture is whole ──────────────────────────────────────────────

// The picture coming in has all its slices: have it decoded, keep it for
// others to refer to, and put it in line to be shown. All of this follows
// from the headers alone, so it does not depend on how far the decoding is.
@ __h4_finish inout VidH264 d → v {
    : ?H4Coming had . d coming
    = . d coming @ ?H4Coming { F }
    ?? had {
        F → {}
        T c → {
            : ?H4Half half ? . c second ( mem_replace [? H4Half] . d half @ ?H4Half { F } ) @ ?H4Half { F }
            : H4Sps s . c sps
            : i field . . c head field
            : i w . s mb_w
            : i h ? == field 0 . s mb_h / . s mb_h 2
            : b grey == . s chroma 0
            : ( FrontWriter u ) samples ( _h4_samples_in . d pools w h grey )
            : ( FrontWriter i32 ) motion ( _h4_motion_in . d pools w h )
            : H4Pic pic @ H4Pic { ( front_reader [u] samples ) ( front_reader [i32] motion ) ( front_reader [i32] motion ) != field 0 ( atomic_new 0 ) F }
            : i slices ( vec_len [H4Strip] . d strips )
            // the two fields put together, and what to make up missing parts from
            : ~ ? H4Weave weave @ ?H4Weave { F }
            : ~ ? H4Pic whole @ ?H4Pic { F }
            : ~ ? H4From last ?? . d last { T p → @ ?H4From { T @ H4From { p field 0 } } F → @ ?H4From { F } }
            ?? half {
                F → {}
                T x → {
                    : H4Pic top ? == field 1 pic . x pic
                    : H4Pic bottom ? == field 1 . x pic pic
                    : ( FrontWriter u ) both ( _h4_samples_in . d pools w . s mb_h grey )
                    : H4Pic frame @ H4Pic { ( front_reader [u] both ) . top motion . bottom motion T ( atomic_new 0 ) F }
                    = weave @ ?H4Weave { T @ H4Weave { both . frame how top bottom } }
                    = whole @ ?H4Pic { T frame }
                    = last @ ?H4From { T @ H4From { . x pic 0 0 } }
                }
            }
            : H4Job job @ H4Job { . d t ( mem_replace [( Vec H4Strip )] . d strips ( vec_new [H4Strip] ) ) samples motion . pic how w h grey field . . c head pairs weave last . d unsure . d torn }
            = . d torn F
            ( _h4_crew_do . d crew job )
            ( vec_push [( Front u )] . d running ?? whole { T p → . p samples F → . pic samples } )
            ? == field 0 { ( __h4_keep d c pic ) } {
                ?? half {
                    F → { ( __h4_keep_half d c pic ) }
                    T x → { ?? whole { T p → { ( __h4_keep_both d c x p ) } F → {} } }
                }
            }
            = . d abreast ( __h4_most d s slices )
            ~ > ( vec_len [( Front u )] . d running ) . d abreast { ( __h4_settle d T ) }
        }
    }
}

// How many pictures are on their way at once: one a thread, and some that a
// thread finds when it is done; of large ones, and of such in many slices,
// no more than may be held.
@ __h4_most VidH264 d H4Sps s i slices → i {
    : i large / H4_MAX_HELD * . s mb_w . s mb_h
    : i cut / H4_MAX_STRIPS ? > slices 0 slices 1
    : i room ? < large cut large cut
    : i many ? > . . d crew threads 1 + . . d crew threads H4_IN_LINE 1
    ^ ? < many room many ? > room 1 room 1
}

// Forget the pictures that are finished; `wait` for the oldest first.
@ __h4_settle inout VidH264 d b wait → v {
    : ~ b more wait
    ~ > ( vec_len [( Front u )] . d running ) 0 {
        : ( Front u ) f ( vec_at [( Front u )] . d running 0 )
        ? more { : b _whole ( front_wait [u] f ( front_units [u] f ) ) } {}
        = more F
        ? < ( front_ready [u] f ) ( front_units [u] f ) { ^ } {}
        ?? ( vec_remove [( Front u )] . d running 0 ) { T _ → {} F → {} }
    }
}

// Whether a frame that begins with `c` is not to be shown. One shown before
// the first is expected to lack what it refers to. They come right after the
// first picture, before any that is shown later. Those may name it among what
// they refer to, and do not use it: where the stream promises that decoding
// can begin, they do not rest on it.
@ __h4_leads inout VidH264 d H4Coming c → b {
    : i when ( __h4_time d . . c packet pts . c poc )
    : b lost < when . d lead
    ? > when . d lead { = . d lead H4_NO_LEAD } {}
    ^ lost
}

// The picture `c`, the fields `fields` of frame `c.uid`, is one others refer
// to. `pic` holds all of the frame, or that field `alone`. Answers its order
// counts, which begin again when it cleared what was before it.
@ __h4_refer inout VidH264 d H4Coming c H4Pic pic i fields i alone → H4Poc {
    : H4Slice h . c head
    : H4Sps s . c sps
    : i max << 1 . s frame_num_bits
    : ~ H4Poc poc . c poc
    : ~ i number . h frame_num
    : ~ i long -1
    ? . h idr {
        ( vec_clear [H4Ref] . d refs )
        ? . h long { = long 0 } {}
    } {
        : H4Marked m ( _h4_mark . d refs h max . c uid )
        = long . m long
        ? . m cleared {
            // nothing before this picture counts any more, its own
            // number and time least of all
            ( __h4_all_out d )
            = poc ( _h4_poc_cleared . d poc poc )
            = . d lead H4_NO_LEAD
            = number 0
        } {}
    }
    : i shorts ? < long 0 fields 0
    : i longs ? < long 0 0 fields
    : i known ( _h4_ref_of . d refs . c uid )
    ? >= known 0 {
        // the first field is one as well
        ( vec_update [H4Ref] . d refs known \ inout H4Ref r → v {
            = . r shorts | . r shorts shorts
            = . r longs | . r longs longs
            ? >= long 0 { = . r long long } {}
            ? == fields 1 { = . r top . poc top } { = . r bottom . poc bottom }
        } )
    } {
        // Kept by its order in time, or whatever a damaged stream comes to:
        // never more than the stream has room for.
        ? | . h sliding >= ( vec_len [H4Ref] . d refs ) ? < . s refs 1 1 . s refs { ( _h4_slide . d refs . s refs number max ) } {}
        ( vec_push [H4Ref] . d refs @ H4Ref { . c uid number long shorts longs . poc top . poc bottom T alone ( mem_dup pic ) } )
    }
    = . d last_frame_num number
    ^ poc
}

// A picture that is not shown may be referred to by some that are, and does
// not count against them.
@ __h4_forgiven H4Pic p b lost → H4Pic { ^ ? lost @ H4Pic { . p samples . p motion . p motion2 . p apart ( atomic_new 0 ) F } p }

@ __h4_show inout VidH264 d H4Sps s VidPacket packet H4Poc poc H4Pic pic i fields b lost → v {
    ( vec_push [H4Shown] . d waiting @ H4Shown { ( _h4_poc_of poc ) ( __h4_frame . d info s packet pic fields ) . pic how lost } )
    ~ > ( vec_len [H4Shown] . d waiting ) . d reorder { ( __h4_one_out d ) }
}

@ __h4_keep inout VidH264 d H4Coming c H4Pic pic → v {
    = . d kept + . d kept 1
    : b lost ( __h4_leads d c )
    : ~ H4Poc poc . c poc
    ? != . . c head ref_idc 0 {
        : H4Pic kept ( __h4_forgiven pic lost )
        = poc ( __h4_refer d c kept 3 0 )
        = . d last @ ?H4Pic { T kept }
    } {}
    // One picture's rows are all taken at once, unless it says that some are
    // later than others or is coded as if they were.
    : b woven & ! . . c sps frames_only | . . c head pairs != . poc top . poc bottom
    ( __h4_show d . c sps . c packet poc pic ? woven ( __h4_first_field poc ) 0 lost )
}

// Which field of a frame comes first in time.
@ __h4_first_field H4Poc p → i { ^ ? < . p bottom . p top 2 1 }

// The first field of a frame: the second may refer to it, all others wait for
// both.
@ __h4_keep_half inout VidH264 d H4Coming c H4Pic pic → v {
    = . d kept + . d kept 1
    : b lost ( __h4_leads d c )
    : i field . . c head field
    : b used != . . c head ref_idc 0
    : ~ H4Poc poc . c poc
    ? used { = poc ( __h4_refer d c ( __h4_forgiven pic lost ) field field ) } {}
    // a picture that cleared all before it is number 0 from then on
    : i number ? used . d last_frame_num . . c head frame_num
    = . d half @ ?H4Half { T @ H4Half { field number used . c sps poc . c uid . c packet pic lost } }
}

// The second field of the frame that began with `x`; `whole` is both.
@ __h4_keep_both inout VidH264 d H4Coming c H4Half x H4Pic whole → v {
    = . d kept + . d kept 1
    : i field . . c head field
    : H4Pic kept ( __h4_forgiven whole . x lost )
    : ~ H4Poc second . c poc
    : b used != . . c head ref_idc 0
    ? used { = second ( __h4_refer d c kept field 0 ) } {}
    ( __h4_complete d . c uid kept )
    ? | used . x used { = . d last @ ?H4Pic { T kept } } {}
    : H4Poc poc ? == field 1 @ H4Poc { . second top . . x poc bottom } @ H4Poc { . . x poc top . second bottom }
    : ~ VidPacket packet . x packet
    ? != . packet off . . c packet off {
        = . d joined T
        = . packet dur + . packet dur . . c packet dur
    } {}
    ( __h4_show d . x sps packet poc whole . x field . x lost )
}

// The frame `uid` among the references is all there.
@ __h4_complete inout VidH264 d i uid H4Pic whole → v {
    : i k ( _h4_ref_of . d refs uid )
    ? >= k 0 { ( vec_update [H4Ref] . d refs k \ inout H4Ref r → v { = . r pic ( mem_dup whole ) = . r alone 0 } ) } {}
}

// No second field came: the first one is all there is of its frame.
@ __h4_no_second inout VidH264 d → v {
    ?? ( mem_replace [? H4Half] . d half @ ?H4Half { F } ) {
        F → {}
        T x → {
            : H4Sps s . x sps
            : ( Front u ) samples ( _h4_lone . d pools . x pic . s mb_w . s mb_h == . s chroma 0 )
            : H4Pic whole @ H4Pic { samples . . x pic motion . . x pic motion T . . x pic how F }
            : H4Pic kept ( __h4_forgiven whole . x lost )
            ( __h4_complete d . x uid kept )
            ? . x used { = . d last @ ?H4Pic { T kept } } {}
            ( __h4_show d s . x packet . x poc whole 0 . x lost )
        }
    }
}

// When a picture is shown: by the container, or in the stream's own count
// where there are no other times.
@ __h4_time VidH264 d i pts H4Poc poc → i { ^ ? | . . d info counted == pts VID_TS_NONE ( _h4_poc_of poc ) pts }

// Which of two pictures is shown first: by the container's times, which hold
// where the order counts begin anew with a picture that got lost, or by those
// where there are no others.
@ __h4_before VidH264 d H4Shown a H4Shown b → b {
    : i ta . . a frame pts
    : i tb . . b frame pts
    ^ ? | . . d info counted == ta tb < . a poc . b poc < ta tb
}

// The one to be shown first leaves the line. Where the container only counts
// its packets it takes the lowest number with it.
@ __h4_one_out inout VidH264 d → v {
    : ~ i first 0
    : ~ i low 0
    : ~ i k 1
    ~ < k ( vec_len [H4Shown] . d waiting ) {
        : H4Shown s ( vec_at [H4Shown] . d waiting k )
        ? ( __h4_before d s ( vec_at [H4Shown] . d waiting first ) ) { = first k } {}
        ? < . . s frame pts . . ( vec_at [H4Shown] . d waiting low ) frame pts { = low k } {}
        = k + k 1
    }
    ? & . . d info counted != low first {
        : i a . . ( vec_at [H4Shown] . d waiting low ) frame pts
        : i b . . ( vec_at [H4Shown] . d waiting first ) frame pts
        ( vec_update [H4Shown] . d waiting first \ inout H4Shown s → v { = . . s frame pts a } )
        ( vec_update [H4Shown] . d waiting low \ inout H4Shown s → v { = . . s frame pts b } )
    } {}
    ?? ( vec_remove [H4Shown] . d waiting first ) {
        T s → { ? ! . s lost { ( vec_push [H4Due] . d ready @ H4Due { . s frame . s how } ) } {} }
        F → {}
    }
}

@ __h4_all_out inout VidH264 d → v { ~ > ( vec_len [H4Shown] . d waiting ) 0 { ( __h4_one_out d ) } }

@ __h4_frame VidStream f H4Sps s VidPacket p H4Pic pic i fields → VidFrame {
    : b grey == . s chroma 0
    : i stride * 16 . s mb_w
    : i half / stride 2
    : i at / + . s crop_x * . s crop_y half 2
    : VidPlane y @ VidPlane { 0 + . s crop_x * . s crop_y stride stride . s width . s height }
    : i cw / + . s width 1 2
    : i ch / + . s height 1 2
    : VidPlane cb ? grey ( vid_plane_none ) @ VidPlane { 1 at half cw ch }
    : VidPlane cr ? grey ( vid_plane_none ) @ VidPlane { 2 at half cw ch }
    // The container's word counts where it says something, the stream's own
    // else.
    : b said | != . . f colour matrix 2 != . . f colour primaries 2
    : b shaped != . f sar_num . f sar_den
    ^ @ VidFrame {
        . pic samples @ VidLayout { ? grey 1 3 8 ? grey 0 1 ? grey 0 1 y cb cr ( vid_plane_none ) }
        . s width . s height . p pts . p dur . f tb . f rotation . f mirror
        ? shaped . f sar_num . s sar_num ? shaped . f sar_den . s sar_den
        ? said . f colour . s colour fields . p key . p hidden F
    }
}

// ── The decoder ─────────────────────────────────────────────────────

// On with the packet at hand, to the end of its next picture.
@ __h4_go_on inout VidH264 d → v {
    : ( Vec u ) data ( mem_replace [( Vec u )] . d data ( vec_new [u] ) )
    = . d at ( __h4_units d ( slice_from_vec [u] data ) . d at F )
    ? >= . . d at size 0 { = . d data data ^ } {}
    ( __h4_finish d )
    // What comes after a lost key picture refers to it, and finds others.
    ? & . . d packet key == . d before . d kept { = . d unsure T } {}
}

% VidDecoder VidH264 {
    @ vid_decode_setup inout VidH264 self VidStream f → !v VideoErr {
        = . self info ( mem_dup f )
        ^ ( __h4_set_up self )
    }
    @ vid_decode_feed inout VidH264 self VidPacket p sink ( Vec u ) data → !v VideoErr {
        ~ >= . . self at size 0 { ( __h4_go_on self ) }
        = . self trouble @ ?VideoErr { F }
        = . self packet ( mem_dup p )
        = . self data data
        = . self at ( __h4_unit_first )
        = . self before . self kept
        = . self joined F
        = . self draining F
        ( __h4_go_on self )
        : ?VideoErr e . self trouble
        = . self trouble @ ?VideoErr { F }
        ?? e { T x → { ^ @ !v VideoErr { F x } } F → { ^ @ !v VideoErr { T 0 } } }
    }
    @ vid_decode_part VidH264 self → i { ^ ? >= . . self at size 0 0 ? ( opt_is_some [H4Half] . self half ) 1 ? . self joined 2 0 }
    @ vid_decode_next inout VidH264 self → !?VidFrame VideoErr {
        ~ == 0 ( vec_len [H4Due] . self ready ) {
            ?? ( mem_replace [? VideoErr] . self trouble @ ?VideoErr { F } ) {
                T e → { ^ @ !?VidFrame VideoErr { F e } }
                F → {}
            }
            ? < . . self at size 0 {
                = . self draining F
                ^ @ !?VidFrame VideoErr { T @ ?VidFrame { F } }
            } {}
            // the packet at hand has more
            ( __h4_go_on self )
        }
        // Not finished: while there are threads with nothing to do, more
        // packets are better than waiting.
        ( __h4_settle self F )
        : ( Front u ) mem . . ( vec_at [H4Due] . self ready 0 ) frame mem
        : i units ( front_units [u] mem )
        ? & & & < . . self at size 0 ! . self draining < ( front_ready [u] mem ) units < ( vec_len [( Front u )] . self running ) . self abreast {
            ^ @ !?VidFrame VideoErr { T @ ?VidFrame { F } }
        } {}
        : b _whole ( front_wait [u] mem units )
        ?? ( vec_remove [H4Due] . self ready 0 ) {
            F → { ^ @ !?VidFrame VideoErr { T @ ?VidFrame { F } } }
            T due → {
                : i how ( atomic_load . due how )
                ? != 0 & how H4_VOID { ^ @ !?VidFrame VideoErr { F ( vid_err_damaged `an H.264 picture could not be decoded` ) } } {}
                : ~ VidFrame f . due frame
                = . f damaged != 0 & how H4_HURT
                ^ @ !?VidFrame VideoErr { T @ ?VidFrame { T f } }
            }
        }
    }
    @ vid_decode_drain inout VidH264 self → v {
        ~ >= . . self at size 0 { ( __h4_go_on self ) }
        ( __h4_no_second self )
        ( __h4_all_out self )
        = . self draining T
    }
    @ vid_decode_reset inout VidH264 self b keep → v {
        // with what there still is of the packet at hand
        = . . self at size -1
        = . self coming @ ?H4Coming { F }
        = . self half @ ?H4Half { F }
        ( vec_clear [H4Strip] . self strips )
        = . self torn F
        ( vec_clear [H4Shown] . self waiting )
        ? ! keep { ( vec_clear [H4Due] . self ready ) } {}
        = . self draining F
        ( vec_clear [H4Ref] . self refs )
        = . self poc ( _h4_poc_start )
        = . self last_frame_num -1
        = . self last @ ?H4Pic { F }
        = . self lead H4_NO_LEAD
        = . self begun F
        = . self unsure F
        // What the stream said of its parameter sets on the way here is not
        // true there; what the container says is.
        : !v VideoErr _said ( __h4_set_up self )
    }
    @ vid_decode_begins VidH264 self ( Slice u ) data ( Slice u ) next → i {
        ? ! ( __h4_begins . self length_bytes data ) { ^ 0 } {}
        // A field that clears nothing may be the second one of its frame.
        // Then the next packet does not go with it.
        ?? ( __h4_only self data ) {
            F → { ^ 1 }
            T a → {
                ? | . a idr == . a field 0 { ^ 1 } {}
                ? == ( slice_len [u] next ) 0 { ^ 2 } {}
                ^ ?? ( __h4_only self next ) {
                    F → 0
                    T b → ? & & == . b field - 3 . a field == . b frame_num . a frame_num == == . a ref_idc 0 == . b ref_idc 0 1 0
                }
            }
        }
    }
    // (Where numbers are left out even a picture nothing refers to may say so,
    // and pushes others out of the references.)
    @ vid_decode_spare VidH264 self ( Slice u ) data → b { ^ & ! . self gaps ( __h4_spare . self length_bytes data ) }
}

// Whether every slice in a packet is one nothing refers to, and there is no
// parameter set among them. A packet with no slice is a picture that got
// lost, of which the decoder has to know.
@ __h4_spare i length_bytes ( Slice u ) data → b {
    : ~ b slices F
    : ~ H4Unit u ( __h4_next_unit length_bytes data ( __h4_unit_first ) )
    ~ >= . u size 0 {
        : i head ( slice_byte data . u from )
        : i kind & head 31
        ? > . u size 0 {
            ? | == kind 7 == kind 8 { ^ F } {}
            ? & >= kind 1 <= kind 5 {
                ? != 0 & head 96 { ^ F } {}
                = slices T
            } {}
        } {}
        = u ( __h4_next_unit length_bytes data u )
    }
    ^ slices
}

// The header of the first slice in a packet, unless another picture follows in
// it, or it cannot be told what it says.
@ __h4_only VidH264 d ( Slice u ) data → ?H4Slice {
    : ~ ? H4Slice out @ ?H4Slice { F }
    : ~ H4Unit u ( __h4_next_unit . d length_bytes data ( __h4_unit_first ) )
    ~ >= . u size 0 {
        : i head ( slice_byte data . u from )
        : i kind & head 31
        ? & > . u size 1 | == kind 1 == kind 5 {
            : ( Vec u ) payload ( vec_new [u] )
            : i some - . u size 1
            // (as much as a header can be)
            : i len ( _h4_unstuff ( slice_window [u] data + . u from 1 ? < some 4096 some 4096 ) payload )
            : ~ H4Bits b ( _h4_bits ( slice_from_vec [u] payload ) len )
            : i which ( _h4_slice_pps b )
            ? | < which 0 > which 255 { ^ @ ?H4Slice { F } } {}
            ?? ( __h4_head_of d b which & 3 >> head 5 == kind 5 ) {
                F → { ^ @ ?H4Slice { F } }
                T h → {
                    ? ?? out { T a → ( __h4_another a h ) F → F } { ^ @ ?H4Slice { F } } {}
                    = out @ ?H4Slice { T h }
                }
            }
        } {}
        = u ( __h4_next_unit . d length_bytes data u )
    }
    ^ out
}

@ __h4_head_of VidH264 d inout H4Bits b i which i ref_idc b idr → ?H4Slice {
    ?? ( __h4_pps_of d which ) {
        F _ → {}
        T pps → {
            ?? ( __h4_sps_of d . pps sps ) {
                F _ → {}
                T s → { ?? ( _h4_slice b ref_idc idr s pps ) { T h → { ^ @ ?H4Slice { T h } } F _ → {} } }
            }
        }
    }
    ^ @ ?H4Slice { F }
}

// Whether a packet needs none before it: the slices of its first picture
// refer to no other. (The second field of a frame may refer to the first.)
// Files, and x264 among those who write them, also mark a picture as key from
// which on every part is renewed once in the pictures that follow.
@ __h4_begins i length_bytes ( Slice u ) data → b {
    : ~ b intra F
    : ~ H4Unit u ( __h4_next_unit length_bytes data ( __h4_unit_first ) )
    ~ >= . u size 0 {
        : i kind & ( slice_byte data . u from ) 31
        ? & > . u size 1 | == kind 1 == kind 5 {
            // its first two numbers: where it begins, and its kind
            : ( Vec u ) head ( vec_new [u] )
            : i some - . u size 1
            : i len ( _h4_unstuff ( slice_window [u] data + . u from 1 ? < some 16 some 16 ) head )
            : ~ H4Bits b ( _h4_bits ( slice_from_vec [u] head ) len )
            ? & == ( _h4_ue b ) 0 intra { ^ T } {}
            : i said % ( _h4_ue b ) 5
            ? | == said H4_P == said H4_B { ^ F } {}
            = intra T
        } {}
        = u ( __h4_next_unit length_bytes data u )
    }
    ^ intra
}

// Take the setup in `info`. Damage in it is no reason to stop: the stream
// may repeat what is lost.
@ __h4_set_up inout VidH264 d → !v VideoErr {
    : ( Vec u ) setup ( vec_clone [u] . . d info setup )
    = . d length_bytes 0
    ( __h4_setup d ( slice_from_vec [u] setup ) )
    ?? ( mem_replace [? VideoErr] . d trouble @ ?VideoErr { F } ) {
        T x → { ?? x { VideoDamaged _ → {} _ → { ^ @ !v VideoErr { F x } } } }
        F → {}
    }
    ^ @ !v VideoErr { T 0 }
}

// The setup a container keeps beside the packets: the parameter sets, and how
// long the sizes before NAL units are (ISO/IEC 14496-15). Without one they
// come in the stream.
@ __h4_setup inout VidH264 d ( Slice u ) setup → v {
    : i n ( slice_len [u] setup )
    ? | < n 7 != ( slice_byte setup 0 ) 1 { : H4Unit _all ( __h4_units d setup ( __h4_unit_first ) T ) ^ } {}
    = . d length_bytes + 1 & ( slice_byte setup 4 ) 3
    : ~ i at 5
    : ~ i list 0
    ~ < list 2 {
        : i many & ( slice_byte setup at ) ? == list 0 31 255
        = at + at 1
        : ~ i k 0
        ~ & < k many <= + at 2 n {
            : i size | << ( slice_byte setup at ) 8 ( slice_byte setup + at 1 )
            = at + at 2
            ? & > size 0 <= size - n at { ( __h4_unit d ( slice_window [u] setup at size ) T ) } {}
            = at + at size
            = k + k 1
        }
        = list + list 1
    }
}

: VidH264Codec { b _any }

% VidCodec VidH264Codec {
    @ vid_codec_name VidH264Codec self → s { ^ `h264` }
    // A stream that cannot be decoded is refused here, if its setup says so.
    @ vid_codec_open VidH264Codec self VidStream f i threads → !% VidDecoder VideoErr {
        : ~ VidH264 d ( __h4_new ( mem_dup f ) ? > threads H4_MAX_THREADS H4_MAX_THREADS threads )
        \ ( __h4_set_up d )
        ^ @ !% VidDecoder VideoErr { T ( dyn VidDecoder d ) }
    }
}

@ vid_h264_codec → %VidCodec { ^ ( dyn VidCodec @ VidH264Codec { T } ) }
