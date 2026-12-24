// packages/video/src/reader.nu — a video, one frame at a time.
//
// A VidReader joins a demuxer's stream to a decoder and hands out frames in
// the order they are shown. It holds what the decoder holds and nothing
// that grows with the video.
//
//   ( vid_reader src codecs threads )  → !VidReader VideoErr
//   ( vid_info r )                     → VidStream
//   ( vid_next r )                     → !?VidFrame VideoErr
//   ( vid_seek r pts )                 → !v VideoErr   the next frame is the
//                                                      one on screen at pts
//   ( vid_at r times )                 → v   only the frames on screen at
//                                            these times, each once
//   ( vid_spread r n )                 → !v VideoErr   only n frames, evenly
//                                            spread: the first in each nth
//                                            part of the video
//   ( vid_trouble r )                  → s   what was wrong on the way,
//                                            empty when nothing was
//
// Times are in the stream's ticks (vid_ts_from_ns turns seconds into them).
//
// A selection (vid_at, vid_spread) costs what it must: the reader
// looks ahead over packet headers for the frame each time asks for, jumps
// to the key packet before it unless it is already past that, leaves out
// the packets no other needs, and goes on from where it is when the next
// wanted frame is in the same stretch. Which frame that is follows from the
// timestamps, so it is the one a full decode would show. Where the decoder
// makes nothing of it, so is the one served in its place: then what was left
// out before it is decoded after all, once a stretch.
//
// Damage does not end the video. A packet that cannot be decoded is stepped
// over, its frame missing or marked `damaged`, and the first reason kept.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `err.nu`
$ `timebase.nu`
$ `source.nu`
$ `demux.nu`
$ `seek.nu`
$ `frame.nu`
$ `decode.nu`
$ `probe.nu`

// How many packets shown later than a candidate are looked at before the
// look-ahead is sure: no format here stores a picture more than 16 places
// from where it is shown. A container that has decoding times settles it
// sooner.
: i VID_REORDER 17

// A frame asked for: the last one shown at or before `at`, or, for a part of
// the video, the first one from `at` on and before `end`.
: VidWant { i at i end b first }

: VidReader {
    % VidDemuxer dmx
    i stream
    VidStream info
    % VidDecoder dec
    VidSeeker seeker
    b ended  // no packet is left
    b drained  // and the decoder knows
    i from  // frames shown before this are not wanted
    b sought  // it was just sought, and has not come yet
    i lead  // packets shown before the key packet decoding began at: they
    // need pictures that were never decoded
    // when only some frames are wanted
    b picking
    ( Vec VidWant ) wants  // the next one last
    ( Vec VidFrame ) held  // decoded on the way, later than the last one given
    ? VidFrame before  // the last one decoded that is shown before the target
    i begun  // the key packet decoding began at
    i whole  // the key packet from which on nothing was left out
    i known  // what is on screen up to this time has been answered
    i gop  // the key packet the decoder last passed, VID_TS_NONE before one
    i served  // the last frame given
    String trouble
}

@ vid_reader sink %VidSource src VidCodecs codecs i threads → !VidReader VideoErr {
    : ~ % VidDemuxer dmx \ ( vid_demux_open src )
    : i k ( vid_demux_video dmx )
    ? < k 0 { ^ @ !VidReader VideoErr { F ( vid_err_damaged `there is no video in the file` ) } } {}
    : VidStream info ( vid_demux_info dmx k )
    : %VidDecoder dec \ ( vid_codecs_open codecs info threads )
    : VidSeeker seeker ( vid_seeker_new dmx k )
    ^ @ !VidReader VideoErr { T @ VidReader {
            dmx k info dec seeker F F VID_TS_NONE F VID_TS_NONE
            F ( vec_new [VidWant] ) ( vec_new [VidFrame] ) @ ?VidFrame { F } VID_TS_NONE VID_TS_NONE VID_TS_NONE VID_TS_NONE VID_TS_NONE ( string_new )
        } }
}

@ vid_info VidReader r → VidStream { ^ . r info }

@ vid_trouble VidReader r → s { ^ ( string_data . r trouble ) }

@ __rd_note inout VidReader r VideoErr e → v {
    ? == 0 ( string_len . r trouble ) { = . r trouble ( vid_err_text e ) } {}
}

// The next packet of the video; F at its end, also at one that comes early.
@ __rd_packet inout VidReader r → ?VidPacket {
    ? . r ended { ^ @ ?VidPacket { F } } {}
    ?? ( vid_demux_next . r dmx . r stream ) {
        T got → {
            ?? got { T _ → {} F → { = . r ended T } }
            ^ got
        }
        F e → {
            ( __rd_note r e )
            = . r ended T
            ^ @ ?VidPacket { F }
        }
    }
}

// Hand the decoder a packet, unless no other needs it and its own frame is
// shown before `only`, the first one wanted (VID_TS_NONE: all are).
@ __rd_feed inout VidReader r VidPacket p i only → v {
    ? . p key { = . r gop . p pts = . r lead . p pts } {}
    ? & & ! . p key != . p pts VID_TS_NONE & != . r lead VID_TS_NONE < . p pts . r lead { ^ } {}
    ?? ( vid_demux_read . r dmx p ) {
        F e → { ( __rd_note r e ) }
        T data → {
            ? & & != only VID_TS_NONE < . p pts only ( vid_decode_spare . r dec ( slice_from_vec [u] data ) ) { ^ } {}
            ?? ( vid_decode_feed . r dec p data ) { T _ → {} F e → { ( __rd_note r e ) } }
        }
    }
}

// The next frame in order, wanted or not.
@ __rd_any inout VidReader r → ?VidFrame {
    ~ T {
        ?? ( vid_decode_next . r dec ) { T f → { ^ @ ?VidFrame { T f } } F → {} }
        ? . r drained { ^ @ ?VidFrame { F } } {}
        ?? ( __rd_packet r ) {
            T p → { ( __rd_feed r p VID_TS_NONE ) }
            F → { ( vid_decode_drain . r dec ) = . r drained T }
        }
    }
    ^ @ ?VidFrame { F }
}

// Decoding goes on from the key packet at or before `pts`. Answers its time.
@ __rd_jump inout VidReader r i pts → !i VideoErr {
    : i key \ ( vid_seeker_go . r seeker . r dmx pts )
    ( vid_decode_reset . r dec )
    = . r ended F
    = . r drained F
    = . r gop VID_TS_NONE
    = . r lead VID_TS_NONE
    ( vec_clear [VidFrame] . r held )
    = . r before @ ?VidFrame { F }
    = . r begun key
    = . r whole VID_TS_NONE
    ^ @ !i VideoErr { T key }
}

// ── Which frame a want means ────────────────────────────────────────

// Walk headers from the cursor to the frame `w` asks for; its timestamp, or
// VID_TS_NONE when there is none. The cursor is left where the walk ended.
@ __rd_find inout VidReader r VidWant w → !i VideoErr {
    : ~ i best VID_TS_NONE
    : ~ i past 0  // packets shown later than `at`: those before the best
    // and those behind it
    : ~ b more T
    ~ more {
        ?? \ ( vid_demux_next . r dmx . r stream ) {
            F → { = more F }
            T p → {
                : i t . p pts
                // A picture is never shown before it is decoded, so once
                // decoding time has passed, no candidate can follow.
                : i limit ? . w first best . w at
                ? & & != . p dts VID_TS_NONE != limit VID_TS_NONE > . p dts limit { = more F } {}
                ? & ! . p hidden != t VID_TS_NONE {
                    ? ( __rd_better w t best ) { = best t } {}
                    ? > t . w at { = past + past 1 } {}
                } {}
                ? & >= past VID_REORDER | ! . w first != best VID_TS_NONE { = more F } {}
            }
        }
    }
    ? & . w first >= best . w end { ^ @ !i VideoErr { T VID_TS_NONE } } {}
    ^ @ !i VideoErr { T best }
}

// Whether a frame at `t` answers `w` better than the one at `best`.
@ __rd_better VidWant w i t i best → b {
    ? . w first { ^ & >= t . w at | == best VID_TS_NONE < t best } {}
    ^ & <= t . w at | == best VID_TS_NONE > t best
}

// The time of the packet `w` asks for, and the reader where decoding goes on
// to it: ahead of here when that is nearer than the key packet before it.
// VID_TS_NONE when there is none, or when it is the frame given last.
@ __rd_aim inout VidReader r VidWant w → !i VideoErr {
    : VidPlace here ( vid_demux_tell . r dmx . r stream )
    : i key \ ( vid_seeker_go . r seeker . r dmx . w at )
    : b onward & != . r gop VID_TS_NONE | == key VID_TS_NONE <= key . r gop
    ? onward { ( vid_demux_go . r dmx . r stream here ) } {}
    : ~ i target \ ( __rd_find r w )
    // Already decoded, being stored earlier than it is shown?
    ? onward {
        ~ f . r held { ? ( __rd_better w . f pts target ) { = target . f pts } {} }
        // …or is it the one given last?
        ? & != . r served VID_TS_NONE ( __rd_better w . r served target ) { = target . r served } {}
    } {}
    ? | == target VID_TS_NONE | == target . r served & . w first >= target . w end {
        ( vid_demux_go . r dmx . r stream here )
        ^ @ !i VideoErr { T VID_TS_NONE }
    } {}
    ? onward { ( vid_demux_go . r dmx . r stream here ) } { : i _k \ ( __rd_jump r target ) }
    ^ @ !i VideoErr { T target }
}

// Serve one want: the frame, or F when it is the one given last or there is
// none in its part.
@ __rd_serve inout VidReader r VidWant want → !?VidFrame VideoErr {
    : ?VidFrame none @ ?VidFrame { F }
    : i known . r known
    = . r known . want at
    : ~ i at . want at
    ~ T {
        : i target \ ( __rd_aim r @ VidWant { at . want end . want first } )
        ? == target VID_TS_NONE { ^ @ !?VidFrame VideoErr { T none } } {}
        ( __rd_until r target F )
        ?? ( __rd_take_held r target ) {
            T f → {
                = . r served target
                // on screen, until another one decodes
                ( __rd_passed r f )
                ^ @ !?VidFrame VideoErr { T @ ?VidFrame { T f } }
            }
            F → {}
        }
        // The decoder made nothing of it. The first of a part is then the
        // next one…
        ? . want first { = at + target 1 continue } {}
        // …and on screen is still what was there before: maybe one that was
        // left out.
        ? | == . r whole VID_TS_NONE != . r whole . r gop {
            : i _k \ ( __rd_jump r target )
            ( __rd_until r target T )
            = . r whole . r gop
        } {}
        ?? . r before {
            T f → {
                ? == . f pts . r served { ^ @ !?VidFrame VideoErr { T none } } {}
                = . r served . f pts
                ^ @ !?VidFrame VideoErr { T @ ?VidFrame { T f } }
            }
            F → {}
        }
        // Nothing since the key packet: go back past it, but not to what the
        // want before this one has answered.
        ? == . r begun VID_TS_NONE { ^ @ !?VidFrame VideoErr { T none } } {}
        = at - . r begun 1
        = . r gop VID_TS_NONE
        ? <= at known { ^ @ !?VidFrame VideoErr { T none } } {}
    }
    ^ @ !?VidFrame VideoErr { T none }
}

// Decode up to the packet shown at `target` and hold what comes out from
// there on. `all`: leave nothing out on the way.
@ __rd_until inout VidReader r i target b all → v {
    ~ f . r held { ? == . f pts target { ^ } {} }
    : ~ b more T
    ~ more {
        ?? ( __rd_packet r ) {
            F → { = more F }
            T p → {
                : b each | all & != . r whole VID_TS_NONE == . r whole . r gop
                ( __rd_feed r p ? each VID_TS_NONE target )
                ? == . p pts target { = more F } {}
            }
        }
        ( __rd_collect r target )
    }
    ( vid_decode_drain . r dec )
    ( __rd_collect r target )
}

@ __rd_collect inout VidReader r i target → v {
    : ~ b more T
    ~ more {
        ?? ( vid_decode_next . r dec ) {
            T f → { ( __rd_hold r f target ) }
            F → { = more F }
        }
    }
}

// Keep a frame that came out on the way to `target`.
@ __rd_hold inout VidReader r VidFrame f i target → v {
    ? < . f pts target { ( __rd_passed r f ) ^ } {}
    // More than any format stores out of order comes from a damaged file.
    ? < ( vec_len [VidFrame] . r held ) VID_REORDER { ( vec_push [VidFrame] . r held f ) } {}
}

// Of the frames shown before the target the last one is remembered.
@ __rd_passed inout VidReader r VidFrame f → v {
    : i last ?? . r before { T b → . b pts F → VID_TS_NONE }
    ? >= . f pts last { = . r before @ ?VidFrame { T f } } {}
}

// The held frame shown at `target`; those before it are let go.
@ __rd_take_held inout VidReader r i target → ?VidFrame {
    : ~ ? VidFrame out @ ?VidFrame { F }
    : ( Vec VidFrame ) held . r held
    = . r held ( vec_new [VidFrame] )
    ~ f held {
        ? == . f pts target { = out @ ?VidFrame { T f } } {
            ? > . f pts target { ( vec_push [VidFrame] . r held f ) } { ( __rd_passed r f ) }
        }
    }
    ^ out
}

// ── The calls ───────────────────────────────────────────────────────

// The next frame; F after the last.
@ vid_next inout VidReader r → !?VidFrame VideoErr {
    ? . r picking {
        ~ T {
            ?? ( vec_pop [VidWant] . r wants ) {
                F → { ^ @ !?VidFrame VideoErr { T @ ?VidFrame { F } } }
                T w → {
                    : ?VidFrame got \ ( __rd_serve r w )
                    ?? got { T f → { ^ @ !?VidFrame VideoErr { T @ ?VidFrame { T f } } } F → {} }
                }
            }
        }
    } {}
    ~ T {
        : ?VidFrame got ( __rd_any r )
        : i at ?? got { T f → ? . f hidden VID_TS_NONE . f pts F → VID_TS_NONE }
        : b ended ?? got { T _ → F F → T }
        ? & . r sought | ended > at . r from {
            // the frame sought could not be decoded
            \ ( __rd_sought r at )
            continue
        } {}
        ? ended { ^ @ !?VidFrame VideoErr { T got } } {}
        : b hidden ?? got { T f → . f hidden F → F }
        ? & ! hidden | == . r from VID_TS_NONE >= at . r from {
            = . r sought F
            ^ @ !?VidFrame VideoErr { T got }
        } {}
    }
    ^ @ !?VidFrame VideoErr { T @ ?VidFrame { F } }
}

// Instead of the frame sought, which does not decode, reading goes on from
// the one a full decode has on screen there, or else from the one at `next`.
@ __rd_sought inout VidReader r i next → !v VideoErr {
    = . r sought F
    = . r served VID_TS_NONE
    = . r known VID_TS_NONE
    = . r gop VID_TS_NONE
    : ?VidFrame shown \ ( __rd_serve r @ VidWant { . r from 0 F } )
    : i to ?? shown { T f → . f pts F → next }
    ? != to VID_TS_NONE { : i _k \ ( __rd_jump r to ) = . r from to } {}
    ^ @ !v VideoErr { T 0 }
}

// Go to the frame on screen at `pts` (the first one, before any), and on
// from there with every frame.
@ vid_seek inout VidReader r i pts → !v VideoErr {
    = . r picking F
    : i _k \ ( vid_seeker_go . r seeker . r dmx pts )
    : ~ i target \ ( __rd_find r @ VidWant { pts 0 F } )
    ? == target VID_TS_NONE {
        : i _k2 \ ( vid_seeker_go . r seeker . r dmx pts )
        = target \ ( __rd_find r @ VidWant { pts 9223372036854775807 T } )
    } {}
    : i _j \ ( __rd_jump r ? == target VID_TS_NONE pts target )
    = . r from target
    = . r sought != target VID_TS_NONE
    ^ @ !v VideoErr { T 0 }
}

@ __rd_pick inout VidReader r ( Vec VidWant ) wants → v {
    // served from the end, so the first one goes last
    : ( Vec VidWant ) turned ( vec_new [VidWant] )
    : ~ i k ( vec_len [VidWant] wants )
    ~ > k 0 { = k - k 1 ( vec_push [VidWant] turned ( vec_at [VidWant] wants k ) ) }
    = . r wants turned
    = . r picking T
    = . r served VID_TS_NONE
    = . r known VID_TS_NONE
    = . r gop VID_TS_NONE
    ( vec_clear [VidFrame] . r held )
}

// From now on only the frames on screen at `times` (ascending), a frame
// that serves two of them once.
@ vid_at inout VidReader r ( Vec i ) times → v {
    : ( Vec VidWant ) wants ( vec_new [VidWant] )
    ~ t times { ( vec_push [VidWant] wants @ VidWant { t 0 F } ) }
    ( __rd_pick r wants )
}

// From now on only `n` frames spread evenly over the video: it is cut into
// n parts of one length, and each gives the first frame shown in it. A part
// no frame begins in gives none.
@ vid_spread inout VidReader r i n → !v VideoErr {
    : i length \ ( vid_length r )
    : i start . . r info start
    : ( Vec VidWant ) wants ( vec_new [VidWant] )
    : ~ i k 0
    ~ < k n {
        // ceilings: the first tick that lies in the part
        : i a + start ( __rd_part length k n )
        : i b2 + start ( __rd_part length + k 1 n )
        ? > b2 a { ( vec_push [VidWant] wants @ VidWant { a ? == + k 1 n 9223372036854775807 b2 T } ) } {}
        = k + k 1
    }
    ( __rd_pick r wants )
    ^ @ !v VideoErr { T 0 }
}

// length · k / n, rounded up. (vid_ts_scale rounds to nearest.)
@ __rd_part i length i k i n → i {
    : i q / length n
    : i m % length n
    ^ + * q k / + * m k - n 1 n
}

// The video's length in ticks: what the container says, else the end of its
// last frame, found by walking there once.
@ vid_length inout VidReader r → !i VideoErr {
    ? > . . r info duration 0 { ^ @ !i VideoErr { T . . r info duration } } {}
    : VidPlace here ( vid_demux_tell . r dmx . r stream )
    : !i VideoErr found ( __rd_end r )
    // Reading goes on where it was, whatever came of it.
    ( vid_demux_go . r dmx . r stream here )
    : i end \ found
    : i length - end . . r info start
    = . . r info duration length
    ^ @ !i VideoErr { T length }
}

// Walk to the end from the last key packet known; when the last frame ends.
@ __rd_end inout VidReader r → !i VideoErr {
    : i _k \ ( vid_seeker_go . r seeker . r dmx 9223372036854775807 )
    : ~ i end . . r info start
    ~ T {
        ?? \ ( vid_demux_next . r dmx . r stream ) {
            F → { ^ @ !i VideoErr { T end } }
            T p → {
                : i e ? == . p pts VID_TS_NONE end + . p pts . p dur
                ? & ! . p hidden > e end { = end e } {}
            }
        }
    }
    ^ @ !i VideoErr { T end }
}
