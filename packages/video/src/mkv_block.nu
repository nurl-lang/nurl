// packages/video/src/mkv_block.nu — frames out of clusters.
//
//   Cluster  Timestamp                       the cluster's time
//            SimpleBlock                     a frame, or several of one track
//            BlockGroup  Block Duration …    the same, with more said of it
//
// A block names its track, so every track's cursor steps over the blocks of
// the others by their headers.

$ `stdlib/core/vec.nu`
$ `err.nu`
$ `timebase.nu`
$ `source.nu`
$ `demux.nu`
$ `ebml.nu`
$ `mkv_track.nu`

: i __CLUSTER 524531317  // 1F43B675

// Where a track's walk stands.
: MkvAt {
    i cluster  // the cluster being read, 0 between clusters
    i next  // the next element of it, or of the segment
    i skip  // where in the next cluster to go on, plus one; 0: at its start
    i end  // the cluster's
    b open  // …and whether that is only a guess
    i time  // the cluster's
    i block  // the block whose frames are being handed out, 0 for none
    i frame  // …and which of them is next
}

@ _mkv_from i off → MkvAt { ^ @ MkvAt { 0 off 0 0 F 0 0 0 } }

@ _mkv_place MkvAt c → VidPlace { ^ @ VidPlace { . c cluster . c next . c skip . c end ? . c open 1 0 . c time . c block . c frame 0 0 0 0 } }

@ _mkv_at VidPlace p → MkvAt { ^ @ MkvAt { . p a . p b . p c . p d != 0 . p e . p f . p g . p h } }

// A block that has been read: its frames, and what is said of them all.
: MkvBlock {
    i at  // its element, 0 for none
    i track
    i time  // counted from the cluster's
    i flags
    i dur  // of all its frames, 0 when not said
    b key
    i data
    i end
    ( Vec i ) ends  // of every frame; the first begins at `data`
}

@ _mkv_no_block → MkvBlock { ^ @ MkvBlock { 0 0 0 0 0 F 0 0 ( vec_new [i] ) } }

// The block of the element `e`: which track's it is and what its header
// says. `track` 0 when the element holds none.
@ __mb_head inout VidPager p %VidSource src EbmlItem e → MkvBlock {
    : ~ MkvBlock b ( _mkv_no_block )
    : ~ EbmlItem inner e
    : ~ b simple == . e id 163  // A3
    ? ! simple {
        ? != . e id 160 { ^ b } {}  // A0
        = . b key T
        = inner ( _eb_item p src . e end . e end )
        : ~ EbmlItem x ( _eb_item p src . e body . e end )
        ~ != . x id 0 {
            ? == . x id 161 { = inner x } {}  // A1 Block
            ? == . x id 155 { = . b dur ( _eb_uint p src x ) } {}  // 9B
            ? == . x id 251 { = . b key F } {}  // FB ReferenceBlock
            = x ( _eb_item p src . x end . e end )
        }
    } {}
    ? == . inner id 0 { ^ b } {}
    : EbmlNum n ( _eb_num p src . inner body )
    : i at + . inner body . n width
    ? | == . n width 0 > + at 3 . inner end { ^ b } {}
    = . b at . e at
    = . b track . n value
    = . b time ( _vd_sign16 ( vid_pager_u16be p src at ) )
    = . b flags ( vid_pager_u8 p src + at 2 )
    ? simple { = . b key != 0 & . b flags 128 } {}
    = . b data + at 3
    = . b end . inner end
    ^ b
}

@ __mb_bad → !v VideoErr { ^ @ !v VideoErr { F ( vid_err_damaged `the frames in a block are longer than the block` ) } }

// Where each frame of the block ends. Up to 256 may share one ("lacing"),
// their sizes said in one of three ways, the last one's never.
@ __mb_frames inout VidPager p %VidSource src inout MkvBlock b → !v VideoErr {
    : i way & >> . b flags 1 3
    : ( Vec i ) ends . b ends
    ( vec_clear [i] ends )
    ? == way 0 { ( vec_push [i] ends . b end ) ^ @ !v VideoErr { T 0 } } {}
    ? >= . b data . b end { ^ ( __mb_bad ) } {}
    : i n + 1 ( vid_pager_u8 p src . b data )
    : ~ i at + . b data 1
    : ( Vec i ) sizes ( vec_new [i] )
    ? == way 2 {
        // all alike
        : i each / - . b end at n
        : ~ i k 1
        ~ < k n { ( vec_push [i] sizes each ) = k + k 1 }
    } {
        : ~ i size 0
        : ~ i k 1
        ~ < k n {
            ? == way 1 {
                // bytes of 255 and one below it, added up
                = size 0
                : ~ i c 255
                ~ & == c 255 < at . b end { = c ( vid_pager_u8 p src at ) = size + size c = at + at 1 }
            } {
                // the first as a number, each other as what it differs by
                : EbmlNum x ( _eb_num p src at )
                ? == . x width 0 { ^ ( __mb_bad ) } {}
                = at + at . x width
                = size ? == k 1 . x value + size - . x value - << 1 - * 7 . x width 1 1
            }
            ? | < size 0 > size - . b end at { ^ ( __mb_bad ) } {}
            ( vec_push [i] sizes size )
            = k + k 1
        }
    }
    = . b data at
    ~ s sizes {
        = at + at s
        ? > at . b end { ^ ( __mb_bad ) } {}
        ( vec_push [i] ends at )
    }
    ( vec_push [i] ends . b end )
    ^ @ !v VideoErr { T 0 }
}

// Into the cluster at `e`. Where the cursor was sent to one of its blocks,
// the time is read before that.
@ __mb_enter inout VidPager p %VidSource src EbmlItem e inout MkvAt c → v {
    = . c cluster . e at
    = . c end . e end
    = . c open . e open
    = . c time 0
    = . c next . e body
    ? > . c skip 0 {
        : i to - + . e body . c skip 1
        = . c skip 0
        // The time comes before the blocks, or this is no place to begin.
        : ~ EbmlItem x ( _eb_item p src . e body . e end )
        ~ & | == . x id 191 == . x id 236 < . x end to { = x ( _eb_item p src . x end . e end ) }  // CRC-32, Void
        : EbmlItem there ( _eb_item p src to . e end )
        ? & & == . x id 231 >= to . x end | == . there id 163 == . there id 160 {
            = . c time ( _eb_uint p src x )
            = . c next to
        } {}
    } {}
}

// The next block of the track into `b`, and the cursor onto its first frame.
// F after the last.
@ __mb_seek inout VidPager p %VidSource src i segment_end i track inout MkvBlock b inout MkvAt c → !b VideoErr {
    ~ T {
        ? == . c cluster 0 {
            : EbmlItem e ( _eb_item p src . c next segment_end )
            ? . p failed { ^ @ !b VideoErr { F @ VideoErr { VideoIo ( string_from `cannot read the video` ) } } } {}
            ? == . e id 0 {
                : b clean >= . c next segment_end
                = . c next segment_end
                ? clean { ^ @ !b VideoErr { T F } } {}
                ^ @ !b VideoErr { F ( vid_err_damaged `the file is cut short or damaged between clusters` ) }
            } {}
            ? == . e id __CLUSTER { ( __mb_enter p src e c ) } { = . c next . e end }
            continue
        } {}
        : EbmlItem e ( _eb_item p src . c next . c end )
        ? . p failed { ^ @ !b VideoErr { F @ VideoErr { VideoIo ( string_from `cannot read the video` ) } } } {}
        // A cluster of unknown size ends where something begins that a
        // cluster cannot hold: only those have IDs of four bytes.
        ? | == . e id 0 & . c open >= . e id 268435456 {
            : b clean | != . e id 0 >= . c next . c end
            = . c cluster 0
            = . c next ? == . e id 0 . c end . e at
            ? ! clean { ^ @ !b VideoErr { F ( vid_err_damaged `a cluster is cut short or damaged` ) } } {}
            continue
        } {}
        = . c next . e end
        ? == . e id 231 { = . c time ( _eb_uint p src e ) } {}  // E7
        ? | == . e id 163 == . e id 160 {
            : ~ MkvBlock got ( __mb_head p src e )
            ? & != . got at 0 == . got track track {
                \ ( __mb_frames p src got )
                = . c block . e at
                = . c frame 0
                = b got
                ^ @ !b VideoErr { T T }
            } {}
        } {}
    }
    ^ @ !b VideoErr { T F }
}

// The next frame of the track, which is stream k; the cursor moves past it.
@ _mkv_frame inout VidPager p %VidSource src i segment_end i k MkvTrack t inout MkvBlock b inout MkvAt c → !?VidPacket VideoErr {
    ? & != . c block 0 != . b at . c block {
        // The cursor came from elsewhere, into the middle of a block.
        : i before . c frame
        : EbmlItem e ( _eb_item p src . c block . c end )
        = b ( __mb_head p src e )
        : i was . c block
        = . c block 0
        \ ( __mb_frames p src b )
        = . c block was
        = . c frame before
    } {}
    ? == . c block 0 { ? ! \ ( __mb_seek p src segment_end . t number b c ) { ^ ( vid_no_packet ) } {} } {}
    : i n ( vec_len [i] . b ends )
    : i f . c frame
    ? >= f n { = . c block 0 ^ @ !?VidPacket VideoErr { F ( vid_err_damaged `a block is not what it was` ) } } {}
    : i from ? == f 0 . b data ( vec_at [i] . b ends - f 1 )
    : i size - ( vec_at [i] . b ends f ) from
    = . c frame + f 1
    ? >= . c frame n { = . c block 0 } {}
    // How long all frames of the block last, and this one's share.
    : VidTimebase tb . . t info tb
    : i all ? != . b dur 0 . b dur ( vid_ts_scale * n . t each . tb den * . tb num 1000000000 )
    : b sane & >= all 0 <= all 1099511627776
    : i share ? sane / * all f n 0
    : i dur ? sane - / * all + f 1 n share 0
    : i first - + . c time . b time . t delay
    ? > . c time 1152921504606846976 { ^ @ !?VidPacket VideoErr { F ( vid_err_damaged `a cluster's time is not one` ) } } {}
    : i pts ? & > f 0 == all 0 VID_TS_NONE + first share
    ^ ( vid_some_packet @ VidPacket { k from + size ( vec_len [u] . t prefix ) pts VID_TS_NONE dur . b key != 0 & . b flags 8 F 0 } )
}
