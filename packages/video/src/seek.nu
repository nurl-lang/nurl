// packages/video/src/seek.nu — to the key packet before a time.
//
// Containers differ in what index they carry, and some carry none. This
// needs only what every demuxer has: walk the packets, and go back to a
// place seen before. A VidSeeker remembers the places of key packets as walks
// pass them, a bounded number of them (sparse.nu). The first seek past what
// is known walks on from there over packet headers, once; after that a seek
// is a jump and a short walk, however long the video is. Where the demuxer
// can name a place by the file's own index the walk begins there, and the
// first one is short too.

$ `stdlib/core/vec.nu`
$ `err.nu`
$ `timebase.nu`
$ `sparse.nu`
$ `demux.nu`

: VidSeeker {
    i stream
    VidPlace first  // before the first packet
    ( VidSparse VidPlace ) keys  // by the key packets' timestamps
    // once a walk has reached the end: the last key packet of all
    b ended
    VidPlace last
    i last_pts
}

// For stream `k`, whose cursor has not moved yet.
@ vid_seeker_new %VidDemuxer d i k → VidSeeker {
    ^ @ VidSeeker { k ( vid_demux_tell d k ) ( vid_sparse_new [VidPlace] ) F ( vid_place_zero ) VID_TS_NONE }
}

// The next packet, over damaged stretches: they are met again, and told, by
// whoever decodes.
@ __sk_next inout %VidDemuxer d i k → !?VidPacket VideoErr {
    ~ T {
        ?? ( vid_demux_next d k ) {
            T got → { ^ @ !?VidPacket VideoErr { T got } }
            F e → { ?? e { VideoDamaged _ → {} _ → { ^ @ !?VidPacket VideoErr { F e } } } }
        }
    }
    ^ ( vid_no_packet )
}

// Go where the file's index says, if a key packet is there and is not shown
// too late.
@ __sk_indexed VidSeeker s inout %VidDemuxer d i pts → b {
    ?? ( vid_demux_index d . s stream pts ) {
        F → { ^ F }
        T at → {
            ( vid_demux_go d . s stream at )
            : ?VidPacket got ?? ( vid_demux_next d . s stream ) { T x → x F _ → @ ?VidPacket { F } }
            ( vid_demux_go d . s stream at )
            ^ ?? got { T p → & . p key & != . p pts VID_TS_NONE <= . p pts pts F → F }
        }
    }
}

// Put the stream's cursor before the last key packet shown at or before
// `pts`, or before the first packet of all. Answers that packet's time,
// VID_TS_NONE when there was no key packet that early.
@ vid_seeker_go inout VidSeeker s inout %VidDemuxer d i pts → !i VideoErr {
    ? & . s ended >= pts . s last_pts {
        ( vid_demux_go d . s stream . s last )
        ^ @ !i VideoErr { T . s last_pts }
    } {}
    : ~ VidPlace best . s first
    : ~ i best_pts VID_TS_NONE
    ? ! ( __sk_indexed s d pts ) {
        ( vid_demux_go d . s stream ?? ( vid_sparse_find [VidPlace] . s keys pts ) { T p → p F → best } )
    } {}
    : ~ b more T
    ~ more {
        : VidPlace before ( vid_demux_tell d . s stream )
        ?? \ ( __sk_next d . s stream ) {
            F → {
                = more F
                ? != best_pts VID_TS_NONE { = . s ended T = . s last best = . s last_pts best_pts } {}
            }
            T p → {
                ? & . p key != . p pts VID_TS_NONE {
                    ? > . p pts pts { = more F } {
                        = best before
                        = best_pts . p pts
                        ( vid_sparse_note [VidPlace] . s keys . p pts before )
                    }
                } {}
            }
        }
    }
    ( vid_demux_go d . s stream best )
    ^ @ !i VideoErr { T best_pts }
}
