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
//   ( vid_rate r num den )             → !v VideoErr   only the frames on
//                                            screen every den/num seconds
//   ( vid_trouble r )                  → s   what was wrong on the way,
//                                            empty when nothing was
//
// Times are in the stream's ticks (vid_ts_from_ns turns seconds into them).
//
// A selection (vid_at, vid_spread, vid_rate) costs what it must: the reader
// looks ahead over packet headers for the frame each time asks for, jumps
// to the key packet before it unless it is already past that, leaves out
// the packets no other needs, and goes on from where it is when the next
// wanted frame is in the same stretch. Which frame that is follows from the
// timestamps, so it is the one a full decode would show. Where the decoder
// makes nothing of it, so is the one served in its place: then what was left
// out before it is decoded after all, once a stretch.
//
// While all goes well the reader does not wait for a wanted frame before it
// feeds the decoder what the next ones need (`__rd_hurry`), so that all
// threads have work. At the first thing that is wrong it goes back to the
// frame not yet given and on from there one at a time.
//
// A container that only counts its packets (`counted`) does not say when a
// picture is shown; the decoder finds out. From such a one nothing is left
// out on the way to a frame, and it is taken where it comes out.
//
// A key packet is one the decoder agrees to begin with: files also mark such
// that need earlier ones, as where a picture is renewed bit by bit.
//
// Damage does not end the video. A packet that cannot be decoded is stepped
// over, its frame missing or marked `damaged`, and the first reason kept:
// the first by its place in the video, told once reading has come that far.
// A file that cannot be read is not damaged: then vid_next gives the frames
// there were, and in place of the end the error.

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

// Wanted frames that may be on their way at once.
: i __RD_MOST 8

// A frame asked for: the last one shown at or before `at`, or, for a part of
// the video, the first one from `at` on and before `end`.
: VidWant { i at i end b first }

// Which frames are asked for, worked out one at a time: the list is the
// caller's or none at all, however many frames that makes.
: | VidPick {
    PickAll
    PickTimes ( Vec i )
    PickParts i  // so many parts of one length
    PickRate i i  // so many frames in so many seconds
}

: VidReader {
    % VidDemuxer dmx
    i stream
    VidStream info
    % VidDecoder dec
    i setup  // which of the stream's setups it has
    VidSeeker seeker
    b ended  // no packet is left
    b drained  // and the decoder knows
    ? VidPacket waiting  // it begins something new, and the decoder still has
    // frames of what was before
    i from  // frames shown before this are not wanted
    b sought  // it was just sought, and has not come yet
    // key packets decoding can really begin with: the last one found so, and
    // up to where none after it is
    i sure
    i sure_to
    // when only some frames are wanted
    VidPick pick
    i asked  // how many of them are behind
    ( Vec VidFrame ) held  // decoded on the way, later than the last one given
    ? VidFrame before  // the last one decoded that is shown before the target
    i begun  // the key packet decoding began at
    i whole  // the key packet from which on nothing was left out
    i bare  // from the stretch reading went back to up to the one this key
    // packet begins nothing decodes: reading goes on through all of them
    i known  // what is on screen up to this time has been answered
    i coming  // no frame is shown between the last want and this time
    i fed  // when the packet decoded last was to be, VID_TS_NONE when not said
    // where a frame may be in two packets, the time of the packet before that
    // (whose frame it then is), and whether it was so yet
    i prior
    b parted
    i gop  // the key packet the decoder last passed, VID_TS_NONE before one
    i served  // the last frame given
    // while the next ones are decoded ahead
    b hurry
    i most  // so many of them at once
    ( Vec VidDue ) due
    ( Vec i ) soon  // shown after the last of them, and already fed
    String unread  // why a part of the file could not be read, empty when all could
    String trouble
    i troubled  // its place: when what is wrong was to be shown
    i near  // the last packet's time,
    i out  // the last frame's that the decoder gave,
    i given  // and that of the last one handed out
    i told  // or up to where there was none to hand out
}

// A frame that is on its way: when it is shown, which want it answers, what
// was answered before that, and whether its packet is fed.
: VidDue { i target i want i known b fed }

@ vid_reader sink %VidSource src VidCodecs codecs i threads → !VidReader VideoErr {
    : ~ % VidDemuxer dmx \ ( vid_demux_open src )
    : i k ( vid_demux_video dmx )
    ? < k 0 { ^ @ !VidReader VideoErr { F ( vid_err_damaged `there is no video in the file` ) } } {}
    : VidStream info ( vid_demux_info dmx k )
    : %VidDecoder dec \ ( vid_codecs_open codecs info threads )
    : VidSeeker seeker ( vid_seeker_new dmx k )
    ^ @ !VidReader VideoErr { T @ VidReader {
            dmx k info dec 0 seeker F F @ ?VidPacket { F } VID_TS_NONE F VID_TS_NONE VID_TS_NONE
            @ VidPick { PickAll } 0 ( vec_new [VidFrame] ) @ ?VidFrame { F } VID_TS_NONE VID_TS_NONE VID_TS_NONE VID_TS_NONE VID_TS_NONE VID_TS_NONE VID_TS_NONE F VID_TS_NONE VID_TS_NONE
            F ? > threads __RD_MOST __RD_MOST threads ( vec_new [VidDue] ) ( vec_new [i] )
            ( string_new ) ( string_new ) VID_TS_NONE VID_TS_NONE VID_TS_NONE VID_TS_NONE VID_TS_NONE
        } }
}

@ vid_info VidReader r → VidStream { ^ . r info }

// The decoder may be further than the frames handed out, how far is up to its
// threads. What is wrong there is told when they are there too.
@ vid_trouble VidReader r → s {
    ? & > . r troubled . r given > . r troubled . r told { ^ `` } {}
    ^ ( string_data . r trouble )
}

// `at`: its place.
@ __rd_note inout VidReader r VideoErr e i at → v {
    ( __rd_unread r e )
    ? & > ( string_len . r trouble ) 0 >= at . r troubled { ^ } {}
    = . r trouble ( vid_err_text e )
    = . r troubled at
}

// Whether reading can go on after `e`: behind damage, but not from a file
// that cannot be read.
@ __rd_unread inout VidReader r VideoErr e → v {
    ? > ( string_len . r unread ) 0 { ^ } {}
    ?? e { VideoIo m → { = . r unread ( string_from ( string_data m ) ) } _ → {} }
}

@ __rd_fatal VideoErr e → b { ^ ?? e { VideoDamaged _ → F _ → T } }

// The next packet of the video; F at its end. Damaged stretches are stepped
// over, and noted.
@ __rd_packet inout VidReader r → ?VidPacket {
    ~ ! . r ended {
        ?? ( vid_demux_next . r dmx . r stream ) {
            T got → {
                ?? got { T _ → {} F → { = . r ended T } }
                ^ got
            }
            F e → {
                = . r ended ( __rd_fatal e )
                ( __rd_note r e + . r near 1 )
            }
        }
    }
    ^ @ ?VidPacket { F }
}

// The decoder starts anew.
@ __rd_afresh inout VidReader r → v {
    ( vid_decode_reset . r dec > ( vec_len [VidDue] . r due ) 0 )
    = . r waiting @ ?VidPacket { F }
    = . r gop VID_TS_NONE
}

// The video goes on in another setup than it came in so far: a file put
// together from parts. F when the decoder cannot follow.
@ __rd_set_up inout VidReader r VidPacket p → b {
    : VidStream f ( vid_demux_setup . r dmx . r stream . p setup )
    ? == 0 ( nurl_str_eq ( string_data . f codec ) ( string_data . . r info codec ) ) {
        : String m ( string_from `the video goes on in another codec, ` )
        ( string_push_str m ( string_data . f tag ) )
        ( __rd_note r @ VideoErr { VideoUnsupported m } . p pts )
        ^ F
    } {}
    ?? ( vid_decode_setup . r dec f ) {
        T _ → { = . r setup . p setup ^ T }
        F e → { ( __rd_note r e . p pts ) ^ F }
    }
}

// Hand the decoder a packet, unless no other needs it and its own frame is
// shown before `only`, the first one wanted (VID_TS_NONE: all are).
@ __rd_feed inout VidReader r VidPacket p i only → v {
    = . r fed . p dts
    = . r prior . r near
    ? != . p pts VID_TS_NONE { = . r near . p pts } {}
    ?? ( vid_demux_read . r dmx p ) {
        F e → { ( __rd_note r e . p pts ) }
        T data → {
            ? & != . p setup . r setup ! ( __rd_set_up r p ) { ^ } {}
            : ( Slice u ) bytes ( slice_from_vec [u] data )
            ? & . p key | == . r gop VID_TS_NONE == ( vid_decode_begins . r dec bytes ( slice_empty [u] ) ) 1 {
                = . r gop . p pts
                ? <= . p pts . r bare { = . r whole . p pts } {}
            } {}
            : b left & & ! . r parted | . p hidden & != only VID_TS_NONE < . p pts only | == . r gop VID_TS_NONE > . r gop . r bare
            ? & left ( vid_decode_spare . r dec bytes ) { ^ } {}
            ?? ( vid_decode_feed . r dec p data ) { T _ → {} F e → { ( __rd_note r e . p pts ) } }
            ? == ( vid_decode_part . r dec ) 1 { = . r parted T } {}
        }
    }
}

// What the decoder has finished, if anything. What is wrong with it is noted.
@ __rd_out inout VidReader r → ?VidFrame {
    ~ T {
        ?? ( vid_decode_next . r dec ) {
            F e → { ( __rd_note r e + . r out 1 ) }
            T got → {
                ?? got {
                    F → {}
                    T f → {
                        = . r out . f pts
                        ? . f damaged { ( __rd_note r ( vid_err_damaged `a picture is damaged or lacks a part` ) . f pts ) } {}
                    }
                }
                ^ got
            }
        }
    }
    ^ @ ?VidFrame { F }
}

// The next frame in order, wanted or not.
@ __rd_any inout VidReader r → ?VidFrame {
    ~ T {
        ?? ( __rd_out r ) { T f → { ^ @ ?VidFrame { T f } } F → {} }
        ?? . r waiting {
            T p → {
                ( __rd_afresh r )
                ( __rd_feed r p VID_TS_NONE )
                continue
            }
            F → {}
        }
        ? . r drained { ^ @ ?VidFrame { F } } {}
        ?? ( __rd_packet r ) {
            T p → {
                ? . p cut { ( vid_decode_drain . r dec ) = . r waiting @ ?VidPacket { T p } } { ( __rd_feed r p VID_TS_NONE ) }
            }
            F → { ( vid_decode_drain . r dec ) = . r drained T }
        }
    }
    ^ @ ?VidFrame { F }
}

// Whether decoding can begin with the packet at the cursor.
@ __rd_begins inout VidReader r → b {
    : VidPlace here ( vid_demux_tell . r dmx . r stream )
    : ~ b yes T
    ?? ( vid_demux_next . r dmx . r stream ) {
        F _ → {}
        T got → {
            ?? got {
                F → {}
                // (with another setup it could not be read)
                T p → {
                    ? == . p setup . r setup {
                        ?? ( vid_demux_read . r dmx p ) {
                            F _ → {}
                            T data → {
                                : i said ( vid_decode_begins . r dec ( slice_from_vec [u] data ) ( slice_empty [u] ) )
                                = yes ? == said 2 ( __rd_begins_two r data . p setup ) != said 0
                            }
                        }
                    } {}
                }
            }
        }
    }
    ( vid_demux_go . r dmx . r stream here )
    ^ yes
}

// The same for `data`, which was at the cursor, and the packet behind it.
@ __rd_begins_two inout VidReader r ( Vec u ) data i setup → b {
    ?? ( vid_demux_next . r dmx . r stream ) {
        F _ → {}
        T got → {
            ?? got {
                F → {}
                T p → {
                    ? & == . p setup setup ! . p cut {
                        ?? ( vid_demux_read . r dmx p ) {
                            F _ → {}
                            T next → { ^ == 1 ( vid_decode_begins . r dec ( slice_from_vec [u] data ) ( slice_from_vec [u] next ) ) }
                        }
                    } {}
                }
            }
        }
    }
    ^ T
}

// To the key packet decoding begins at for the frame at `pts`, and its
// time. Where packets are only counted, some of the numbers from a key
// packet on are those of pictures that need the ones before it; far enough
// behind it there are none.
@ __rd_go inout VidReader r i pts → !i VideoErr {
    : ~ i from ? & . . r info counted > pts 0 - pts VID_REORDER pts
    : ~ i no VID_TS_NONE  // the last one that is none
    ~ T {
        : i key \ ( vid_seeker_go . r seeker . r dmx from )
        // Each is looked at once: between `sure` and `sure_to` there is none.
        ? & > key . r sure <= key . r sure_to { = from . r sure } {
            ? | | == key VID_TS_NONE == key . r sure ( __rd_begins r ) {
                ? | != no VID_TS_NONE != key . r sure {
                    = . r sure_to ? & == key . r sure > . r sure_to no . r sure_to ? > no key no key
                    = . r sure key
                } {}
                ^ @ !i VideoErr { T key }
            } {}
            ? == no VID_TS_NONE { = no key } {}
            = from - key 1
        }
    }
    ^ @ !i VideoErr { T VID_TS_NONE }
}

// Decoding goes on from the key packet at or before `pts`. Answers its time.
@ __rd_jump inout VidReader r i pts → !i VideoErr {
    : i key \ ( __rd_go r pts )
    ( __rd_afresh r )
    = . r ended F
    = . r drained F
    // (what is on its way may be among them)
    ? == 0 ( vec_len [VidDue] . r due ) { ( vec_clear [VidFrame] . r held ) } {}
    = . r before @ ?VidFrame { F }
    = . r begun key
    = . r whole VID_TS_NONE
    = . r fed VID_TS_NONE
    = . r out VID_TS_NONE
    ^ @ !i VideoErr { T key }
}

// The same for a look ahead, which notes no damage.
@ __rd_ahead inout VidReader r → ?VidPacket {
    ~ T {
        ?? ( vid_demux_next . r dmx . r stream ) {
            T got → { ^ got }
            F e → { ( __rd_unread r e ) ? ( __rd_fatal e ) { ^ @ ?VidPacket { F } } {} }
        }
    }
    ^ @ ?VidPacket { F }
}

// ── Which frame a want means ────────────────────────────────────────

// Walk headers from the cursor to the frame `w` asks for; its timestamp, or
// VID_TS_NONE when there is none. The cursor is left where the walk ended.
@ __rd_find inout VidReader r VidWant w → !i VideoErr {
    : ~ i best VID_TS_NONE
    : ~ i past 0  // packets shown later than `at`: those before the best
    // and those behind it
    : ~ i next 9223372036854775807  // the first of them
    : ~ b more T
    ~ more {
        ?? ( __rd_ahead r ) {
            F → { = more F }
            T p → {
                : i t . p pts
                // A picture is never shown before it is decoded, so once
                // decoding time has passed, no candidate can follow.
                : i limit ? . w first best . w at
                ? & & != . p dts VID_TS_NONE != limit VID_TS_NONE > . p dts limit {
                    = more F
                    ? < . p dts next { = next . p dts } {}
                } {}
                ? & ! . p hidden != t VID_TS_NONE {
                    ? ( __rd_better w t best ) { = best t } {}
                    ? > t . w at {
                        = past + past 1
                        ? < t next { = next t } {}
                    } {}
                } {}
                ? & >= past VID_REORDER | ! . w first != best VID_TS_NONE { = more F } {}
            }
        }
    }
    = . r coming next
    ? & . w first >= best . w end { ^ @ !i VideoErr { T VID_TS_NONE } } {}
    ^ @ !i VideoErr { T best }
}

// The next one after `w`, if there is also one at `t`.
@ __rd_sooner VidWant w i t i next → i { ^ ? & > t . w at < t next t next }

// The same from the key packet before `w`. Where decoding can begin nothing
// need be shown yet: an edit may begin with packets that are hidden. Then
// the frame on screen is from before that key packet.
@ __rd_find_back inout VidReader r VidWant w → !i VideoErr {
    : ~ i before . w at
    ~ T {
        : i key \ ( __rd_go r before )
        : i target \ ( __rd_find r w )
        ? | != target VID_TS_NONE | . w first == key VID_TS_NONE { ^ @ !i VideoErr { T target } } {}
        = before - key 1
    }
    ^ @ !i VideoErr { T VID_TS_NONE }
}

// Whether a frame at `t` answers `w` better than the one at `best`.
@ __rd_better VidWant w i t i best → b {
    ? . w first { ^ & >= t . w at | == best VID_TS_NONE < t best } {}
    ^ & <= t . w at | == best VID_TS_NONE > t best
}

// Whether decoding goes on from where it is to a frame that begins at `key`.
@ __rd_onward VidReader r i key → b {
    ^ & != . r gop VID_TS_NONE | | == key VID_TS_NONE <= key . r gop <= key . r bare
}

// The time of the packet `w` asks for, and the reader where decoding goes on
// to it: ahead of here when that is nearer than the key packet before it.
// VID_TS_NONE when there is none, or when it is the frame given last.
@ __rd_aim inout VidReader r VidWant w → !i VideoErr {
    : VidPlace here ( vid_demux_tell . r dmx . r stream )
    : i key \ ( __rd_go r . w at )
    : b onward ( __rd_onward r key )
    : b counted . . r info counted
    ? & onward ! counted { ( vid_demux_go . r dmx . r stream here ) } {}
    : ~ i target ? onward \ ( __rd_find r w ) \ ( __rd_find_back r w )
    // Already decoded, being stored earlier than it is shown?
    ? & onward ! counted {
        : ~ i next . r coming
        ~ f . r held {
            ? ( __rd_better w . f pts target ) { = target . f pts } {}
            = next ( __rd_sooner w . f pts next )
        }
        = . r coming next
        // …or is it the one given last?
        ? & != . r served VID_TS_NONE ( __rd_better w . r served target ) { = target . r served } {}
    } {}
    // Some may still be with the decoder, and when they are shown is not
    // known until it has none: a tick later, at the least.
    ? & counted | ! . r ended > ( vec_len [VidFrame] . r held ) 0 { = . r coming + . w at 1 } {}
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
    ? ! . want first { = . r told . want at } {}
    : ~ i at . want at
    : ~ i bare VID_TS_NONE
    ~ T {
        : i target \ ( __rd_aim r @ VidWant { at . want end . want first } )
        ? == target VID_TS_NONE {
            ? . want first { = . r told - . want end 1 } {}
            ^ @ !?VidFrame VideoErr { T none }
        } {}
        : i found ( __rd_until r target F )
        ? . want first {
            // the second half of a frame that began before the part
            ? != found target { = at + target 1 continue } {}
        } { ? == found . r served { ^ @ !?VidFrame VideoErr { T none } } {} }
        ?? ( __rd_take_held r found ) {
            T f → {
                = . r served found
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
        ? & ! . . r info counted | == . r whole VID_TS_NONE != . r whole . r gop {
            : i _k \ ( __rd_jump r target )
            : i _found ( __rd_until r target T )
            = . r whole . r gop
        } {}
        ( __rd_past r target )
        ?? . r before {
            T f → {
                ? <= . f pts . r served { ^ @ !?VidFrame VideoErr { T none } } {}
                = . r served . f pts
                ^ @ !?VidFrame VideoErr { T @ ?VidFrame { T f } }
            }
            F → {}
        }
        // Nothing since the key packet: go back past it, but not to what the
        // want before this one has answered. Reading then goes on through
        // here once more, but not a third time for the next want.
        ? | == . r begun VID_TS_NONE <= - . r begun 1 known { ^ @ !?VidFrame VideoErr { T none } } {}
        ? == bare VID_TS_NONE { = bare . r begun } {}
        = at - . r begun 1
        = . r gop VID_TS_NONE
        = . r bare bare
    }
    ^ @ !?VidFrame VideoErr { T none }
}

// Decode up to the packet shown at `target` and hold what comes out from
// there on. `all`: leave nothing out on the way. Answers the frame's time: it
// is an earlier one where the packet has its second half.
@ __rd_until inout VidReader r i target b all → i {
    : b counted . . r info counted
    ? ( __rd_reached r target counted ) { ^ target } {}
    : ~ i found target
    : ~ b more T
    : ~ b here F
    ~ more {
        ?? ( __rd_packet r ) {
            F → { = more F }
            T p → {
                ? . p cut { ( __rd_cut r target ) } {}
                : b each | | all counted & != . r whole VID_TS_NONE == . r whole . r gop
                ( __rd_feed r p ? each VID_TS_NONE target )
                ? & & ! counted ! . p hidden == . p pts target {
                    = here T
                    ? == ( vid_decode_part . r dec ) 2 { = found . r prior } {}
                } {}
                // with the packet that has the other half
                ? & here != ( vid_decode_part . r dec ) 1 { = more F } {}
            }
        }
        ( __rd_collect r found )
        ? & counted ( __rd_reached r target T ) { ^ target } {}
    }
    ( vid_decode_drain . r dec )
    ( __rd_collect r found )
    ^ found
}

// Whether the frame at `target` is held, or, where frames come out in order
// for sure, one behind it.
@ __rd_reached VidReader r i target b ordered → b {
    ~ f . r held { ? | == . f pts target & ordered > . f pts target { ^ T } {} }
    ^ F
}

// A packet that has nothing to do with those before it comes.
@ __rd_cut inout VidReader r i target → v {
    ( vid_decode_drain . r dec )
    ( __rd_collect r target )
    ( __rd_afresh r )
}

// Decode on until no frame shown before `target` can come any more. Where
// frames come out in order for sure, that is so when one behind it has.
@ __rd_past inout VidReader r i target → v {
    ? . . r info counted { ^ } {}
    : ~ i later 0  // packets, for the frames come when the threads are done
    ~ & ! . r ended | == ( vid_decode_part . r dec ) 1 & <= . r fed target < later VID_REORDER {
        ?? ( __rd_packet r ) {
            F → { = . r fed 9223372036854775807 }
            T p → {
                ? . p cut { ( __rd_cut r target ) } {}
                ( __rd_feed r p VID_TS_NONE )
                ? & ! . p hidden > . p pts target { = later + later 1 } {}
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
        ?? ( __rd_out r ) {
            T f → { ? ! . f hidden { ( __rd_hold r f target ) } {} }
            F → { = more F }
        }
    }
}

// Keep a frame that came out on the way to `target`.
@ __rd_hold inout VidReader r VidFrame f i target → v {
    ? < . f pts target { ( __rd_passed r f ) ^ } {}
    // More than any format stores out of order, twice, come from a damaged
    // file.
    ? & < ( vec_len [VidFrame] . r held ) * 2 VID_REORDER ! ( __rd_reached r . f pts F ) { ( vec_push [VidFrame] . r held f ) } {}
}

// Of the frames shown before the target the last one is remembered, and of
// several at one time the first, as above.
@ __rd_passed inout VidReader r VidFrame f → v {
    ? ?? . r before { T b → > . f pts . b pts F → T } { = . r before @ ?VidFrame { T f } } {}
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

// ── The same ahead of time ──────────────────────────────────────────

// The next frame of a selection, as __rd_serve would give them one by one. F
// after the last, or, with `hurry` gone, where something is not as expected:
// then that way goes on from the frame that was due.
@ __rd_hurry inout VidReader r → !?VidFrame VideoErr {
    : ~ b wants T
    ~ T {
        ? > ( string_len . r trouble ) 0 { ( __rd_calm r ) ^ @ !?VidFrame VideoErr { T @ ?VidFrame { F } } } {}
        : ?VidFrame first ( __rd_first_due r )
        ?? first { T f → { ^ @ !?VidFrame VideoErr { T first } } F → {} }
        : i n ( vec_len [VidDue] . r due )
        ? & > n 0 ! . ( vec_at [VidDue] . r due - n 1 ) fed {
            ? ! ( __rd_due_feed r ) { ^ @ !?VidFrame VideoErr { T @ ?VidFrame { F } } } {}
        } {
            ? & wants < n . r most { = wants \ ( __rd_plan r ) } {
                ? == n 0 { ^ @ !?VidFrame VideoErr { T @ ?VidFrame { F } } } {}
                // all is fed, so the decoder has the frame or never will
                ? ! ( __rd_due_wait r ) {
                    ( vid_decode_drain . r dec )
                    ? ! ( __rd_due_wait r ) { ( __rd_calm r ) ^ @ !?VidFrame VideoErr { T @ ?VidFrame { F } } } {}
                } {}
            }
        }
    }
    ^ @ !?VidFrame VideoErr { T @ ?VidFrame { F } }
}

// Give up what is on its way: the first of it is asked for again.
@ __rd_calm inout VidReader r → v {
    = . r hurry F
    ? > ( vec_len [VidDue] . r due ) 0 {
        : VidDue d ( vec_at [VidDue] . r due 0 )
        = . r asked . d want
        = . r known . d known
    } {}
    = . r coming VID_TS_NONE
    ( vec_clear [VidDue] . r due )
    ( vec_clear [i] . r soon )
    ( vec_clear [VidFrame] . r held )
    ( string_clear . r trouble )
    ( __rd_afresh r )
}

// The frame that is due first, when it has come out.
@ __rd_first_due inout VidReader r → ?VidFrame {
    ? == 0 ( vec_len [VidDue] . r due ) { ^ @ ?VidFrame { F } } {}
    : i target . ( vec_at [VidDue] . r due 0 ) target
    : ~ i k 0
    ~ < k ( vec_len [VidFrame] . r held ) {
        ? == . ( vec_at [VidFrame] . r held k ) pts target {
            ?? ( vec_remove [VidDue] . r due 0 ) { T _ → {} F → {} }
            = . r served target
            ^ ( vec_remove [VidFrame] . r held k )
        } {}
        = k + k 1
    }
    ^ @ ?VidFrame { F }
}

// Find the next frame that is wanted, and where decoding goes on to it. F
// when nothing more is.
@ __rd_plan inout VidReader r → !b VideoErr {
    ~ T {
        : i before . r asked
        : i known . r known
        ?? ( __rd_want r ) {
            F → { ^ @ !b VideoErr { T F } }
            T w → {
                : i n ( vec_len [VidDue] . r due )
                : i last ? > n 0 . ( vec_at [VidDue] . r due - n 1 ) target . r served
                : VidPlace here ( vid_demux_tell . r dmx . r stream )
                : i key \ ( __rd_go r . w at )
                : b onward ( __rd_onward r key )
                ? onward { ( vid_demux_go . r dmx . r stream here ) } {}
                : ~ i target ? onward \ ( __rd_find r w ) \ ( __rd_find_back r w )
                : ~ b fed F
                ? onward {
                    : ~ i next . r coming
                    ~ t . r soon {
                        ? ( __rd_better w t target ) { = target t = fed T } {}
                        = next ( __rd_sooner w t next )
                    }
                    = . r coming next
                    ? & != last VID_TS_NONE ( __rd_better w last target ) { = target last } {}
                } {}
                = . r known . w at
                ? | | == target VID_TS_NONE == target last & . w first >= target . w end {
                    // the one before it answers this too, or nothing does
                    ( vid_demux_go . r dmx . r stream here )
                } {
                    ? onward { ( vid_demux_go . r dmx . r stream here ) } {
                        ( vid_decode_drain . r dec )
                        : i _k \ ( __rd_jump r target )
                        ( vec_clear [i] . r soon )
                    }
                    ( vec_push [VidDue] . r due @ VidDue { target before known fed } )
                    // what is shown before it is of no use any more
                    : ( Vec i ) soon . r soon
                    = . r soon ( vec_new [i] )
                    ~ t soon { ? > t target { ( vec_push [i] . r soon t ) } {} }
                    : ( Vec VidFrame ) held . r held
                    = . r held ( vec_new [VidFrame] )
                    ~ f held { ( __rd_due_hold r f ) }
                    ^ @ !b VideoErr { T T }
                }
            }
        }
    }
    ^ @ !b VideoErr { T F }
}

// Keep a frame if it is due, or shown after all that are.
@ __rd_due_hold inout VidReader r VidFrame f → v {
    : i n ( vec_len [VidDue] . r due )
    : ~ b use > . f pts ? > n 0 . ( vec_at [VidDue] . r due - n 1 ) target . r served
    ~ d . r due { ? == . d target . f pts { = use T } {} }
    ? & & use < ( vec_len [VidFrame] . r held ) + n * 2 VID_REORDER ! ( __rd_reached r . f pts F ) { ( vec_push [VidFrame] . r held f ) } {}
}

// One packet more towards the last frame that is due. F when it is nothing
// that can be waited for, and this way is given up.
@ __rd_due_feed inout VidReader r → b {
    : i at - ( vec_len [VidDue] . r due ) 1
    : ~ VidDue d ( vec_at [VidDue] . r due at )
    ?? ( __rd_packet r ) {
        // (its packet was seen on the look ahead)
        F → { ( __rd_note r ( vid_err_damaged `a packet of the video is gone` ) . d target ) }
        T p → {
            ? . p cut {
                ( vid_decode_drain . r dec )
                ( __rd_afresh r )
            } {}
            ( __rd_feed r p . d target )
            : i part ( vid_decode_part . r dec )
            // (the second half of the frame that is due comes right after it)
            : b half & == part 2 == . r prior . d target
            : b here | half & ! . p hidden == . p pts . d target
            ? & & ! . p hidden > . p pts . d target != part 2 { ( vec_push [i] . r soon . p pts ) } {}
            ? & here == part 1 { ^ T } {}
            ? & & here ! half == part 2 {
                // what was meant is the frame this is a part of: maybe one
                // that is due already, or that was given. (The first one of a
                // part is another one.)
                ? ?? . r pick { PickParts _ → T _ → F } { ( __rd_calm r ) ^ F } {}
                : i last ? > at 0 . ( vec_at [VidDue] . r due - at 1 ) target . r served
                ? == last . r prior { ?? ( vec_remove [VidDue] . r due at ) { T _ → {} F → {} } ^ T } {}
                = . d target . r prior
                ( vec_put [VidDue] . r due at @ VidDue { . d target . d want . d known F } )
            } {}
            : ~ b more T
            ~ more { ?? ( __rd_out r ) { T f → { ? ! . f hidden { ( __rd_due_hold r f ) } {} } F → { = more F } } }
            ? here {
                ( vec_put [VidDue] . r due at @ VidDue { . d target . d want . d known T } )
                // no need to see what else could be shown before it
                ( vid_decode_drain . r dec )
            } {}
        }
    }
    ^ T
}

// Wait for the next frame the decoder has; F when it has none.
@ __rd_due_wait inout VidReader r → b {
    ?? ( __rd_out r ) {
        F → { ^ F }
        T f → { ? ! . f hidden { ( __rd_due_hold r f ) } {} ^ T }
    }
}

// ── The calls ───────────────────────────────────────────────────────

// The next thing asked for; F when all of it is served.
@ __rd_want inout VidReader r → ?VidWant {
    : i start . . r info start
    : i length . . r info duration
    ~ T {
        : i k . r asked
        = . r asked + k 1
        ?? . r pick {
            PickAll → { ^ @ ?VidWant { F } }
            PickTimes times → {
                ? >= k ( vec_len [i] times ) { ^ @ ?VidWant { F } } {}
                ^ @ ?VidWant { T @ VidWant { ( vec_at [i] times k ) 0 F } }
            }
            PickParts n → {
                ? >= k n { ^ @ ?VidWant { F } } {}
                // ceilings: the first tick that lies in the part
                : i from + start ( __rd_part length k n )
                : i to + start ( __rd_part length + k 1 n )
                // a part shorter than a tick has none
                ? > to from { ^ @ ?VidWant { T @ VidWant { from ? == + k 1 n 9223372036854775807 to T } } } {}
            }
            PickRate num den → {
                // to the first step the next frame can be on screen at,
                // however long that is: a tick may have many steps, or a step
                // many ticks
                : i steps * num . . . r info tb num
                : i ticks * den . . . r info tb den
                : i next . r coming
                ? == next 9223372036854775807 { ^ @ ?VidWant { F } } {}
                : i far ? > next start - ( vid_ts_scale - next start steps ticks ) + / / steps 2 ticks 3 0
                : i n ? > far k far k
                = . r asked + n 1
                : i t ( vid_ts_scale n ticks steps )
                ? >= t length { ^ @ ?VidWant { F } } {}
                ^ @ ?VidWant { T @ VidWant { + start t 0 F } }
            }
        }
    }
    ^ @ ?VidWant { F }
}

// The next frame; F after the last, an error where the file could not be read
// to its end.
@ vid_next inout VidReader r → !?VidFrame VideoErr {
    : ?VidFrame got ?? ( __rd_next r ) {
        T one → one
        F e → { ( __rd_unread r e ) ^ @ !?VidFrame VideoErr { F e } }
    }
    ?? got {
        T f → { ? > . f pts . r given { = . r given . f pts } {} }
        F → {
            ? . r drained { = . r told 9223372036854775807 } {}
            ? > ( string_len . r unread ) 0 { ^ @ !?VidFrame VideoErr { F @ VideoErr { VideoIo ( string_from ( string_data . r unread ) ) } } } {}
        }
    }
    ^ @ !?VidFrame VideoErr { T got }
}

@ __rd_next inout VidReader r → !?VidFrame VideoErr {
    : b all ?? . r pick { PickAll → T _ → F }
    ? & ! all . r hurry {
        : ?VidFrame got \ ( __rd_hurry r )
        ? | . r hurry ?? got { T _ → T F → F } { ^ @ !?VidFrame VideoErr { T got } } {}
    } {}
    ~ ! all {
        ?? ( __rd_want r ) {
            F → { ^ @ !?VidFrame VideoErr { T @ ?VidFrame { F } } }
            T w → {
                : ?VidFrame got \ ( __rd_serve r w )
                ?? got { T f → { ^ @ !?VidFrame VideoErr { T @ ?VidFrame { T f } } } F → {} }
            }
        }
    }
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
    = . r pick @ VidPick { PickAll }
    ( vec_clear [VidDue] . r due )
    : ~ i target \ ( __rd_find_back r @ VidWant { pts 0 F } )
    ? == target VID_TS_NONE { = target \ ( __rd_find_back r @ VidWant { pts 9223372036854775807 T } ) } {}
    : i _j \ ( __rd_jump r ? == target VID_TS_NONE pts target )
    = . r from target
    = . r sought != target VID_TS_NONE
    ^ @ !v VideoErr { T 0 }
}

@ __rd_pick inout VidReader r sink VidPick what → v {
    = . r pick what
    = . r asked 0
    = . r served VID_TS_NONE
    = . r known VID_TS_NONE
    = . r coming VID_TS_NONE
    = . r gop VID_TS_NONE
    = . r bare VID_TS_NONE
    ( vec_clear [VidFrame] . r held )
    ( vec_clear [VidDue] . r due )
    ( vec_clear [i] . r soon )
    // from a file that is as it should be, and says when frames are shown
    = . r hurry & & > . r most 1 ! . . r info counted == 0 ( string_len . r trouble )
}

// From now on only the frames on screen at `times` (ascending), a frame
// that serves two of them once.
@ vid_at inout VidReader r sink ( Vec i ) times → v { ( __rd_pick r @ VidPick { PickTimes times } ) }

// From now on only `n` frames spread evenly over the video: it is cut into
// n parts of one length, and each gives the first frame shown in it. A part
// no frame begins in gives none.
@ vid_spread inout VidReader r i n → !v VideoErr {
    : i _l \ ( vid_length r )
    ( __rd_pick r @ VidPick { PickParts n } )
    ^ @ !v VideoErr { T 0 }
}

// From now on only the frames on screen every den / num seconds, from the
// first on: `num` frames in `den` seconds, or all of them where there are
// fewer. Both are 1 to 2^31 - 1.
@ vid_rate inout VidReader r i num i den → !v VideoErr {
    : i _l \ ( vid_length r )
    : VidTimebase each ( vid_timebase num den )
    ( __rd_pick r @ VidPick { PickRate . each num . each den } )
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
        ?? ( vid_demux_next . r dmx . r stream ) {
            F e → { ? ( __rd_fatal e ) { ^ @ !i VideoErr { F e } } {} }
            T got → {
                ?? got {
                    F → { ^ @ !i VideoErr { T end } }
                    T p → {
                        : i e ? == . p pts VID_TS_NONE end + . p pts . p dur
                        ? & ! . p hidden > e end { = end e } {}
                    }
                }
            }
        }
    }
    ^ @ !i VideoErr { T end }
}
