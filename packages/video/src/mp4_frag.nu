// packages/video/src/mp4_frag.nu — samples in fragments.
//
//   moof  traf  tfhd      a track's part of the fragment, and its defaults
//               tfdt      when it begins
//               trun …    runs of samples, their data one after the other
//
// A fragmented file has a moof before every second or so of media. They are
// read as the cursor comes to them.

$ `stdlib/core/vec.nu`
$ `err.nu`
$ `timebase.nu`
$ `source.nu`
$ `mp4_box.nu`
$ `mp4_samples.nu`
$ `mp4_track.nu`

// Before sample `k` of the run at `run` of the moof at `moof`, whose data
// is at `off`. With `run` 0: in no run, and `moof` is where to look for the
// next one.
: Mp4FragAt { i moof i run i k i off }

: Mp4Traf {
    i body
    i end
    i base  // what data offsets count from
    i dts  // VID_TS_NONE when it does not say
    Mp4Defaults dflt
}

// A run that has been read, so that its samples need not look it up again.
: Mp4Run {
    Mp4Box moof
    Mp4Traf traf
    i at  // the trun box, 0 for none
    i end
    i flags
    i count
    Mp4Table t
    i first  // the first sample's flags
    b loose  // samples may be shown before their decoding time
}

@ __mf_no_traf → Mp4Traf { ^ @ Mp4Traf { 0 0 0 VID_TS_NONE @ Mp4Defaults { 0 0 0 0 } } }

@ _mp4_no_run → Mp4Run { ^ @ Mp4Run { @ Mp4Box { 0 0 0 0 } ( __mf_no_traf ) 0 0 0 0 ( _mp4_no_table ) 0 F } }

// The next traf of track `id` in the moof `m`, from `from` on; `end` 0 when
// there is none.
@ __mf_traf inout VidPager p %VidSource src i id Mp4Defaults d Mp4Box m i from → !Mp4Traf VideoErr {
    : ~ i at from
    ~ T {
        : Mp4Box b ( _mp4_find p src at . m end ( _vd_fourcc `traf` ) )
        ? == . b name 0 { ^ @ !Mp4Traf VideoErr { T ( __mf_no_traf ) } } {}
        : Mp4Box h ( _mp4_find p src . b body . b end ( _vd_fourcc `tfhd` ) )
        ? & != . h name 0 == id ( vid_pager_u32be p src + . h body 4 ) {
            : i flags & ( vid_pager_u32be p src . h body ) 16777215
            : ~ i f + . h body 8
            : ~ i base . m at
            : ~ Mp4Defaults own d
            ? != 0 & flags 1 { = base ( vid_pager_u64be p src f ) = f + f 8 } {
                // Neither its own base nor the moof's: its data follows that
                // of the track before it.
                ? & == 0 & flags 131072 < . ( _mp4_find p src . m body . m end ( _vd_fourcc `traf` ) ) at . b at {
                    ^ @ !Mp4Traf VideoErr { F ( vid_err_unsupported `fragments whose data has no base of its own` ) }
                } {}
            }
            ? != 0 & flags 2 { = . own setup ( vid_pager_u32be p src f ) = f + f 4 } {}
            ? != 0 & flags 8 { = . own dur ( vid_pager_u32be p src f ) = f + f 4 } {}
            ? != 0 & flags 16 { = . own size ( vid_pager_u32be p src f ) = f + f 4 } {}
            ? != 0 & flags 32 { = . own flags ( vid_pager_u32be p src f ) } {}
            : Mp4Box dt ( _mp4_find p src . b body . b end ( _vd_fourcc `tfdt` ) )
            : i dts ? == . dt name 0 VID_TS_NONE ? == 1 ( vid_pager_u8 p src . dt body ) ( vid_pager_u64be p src + . dt body 4 ) ( vid_pager_u32be p src + . dt body 4 )
            ? & != dts VID_TS_NONE | < dts 0 > dts MP4_FAR { ^ @ !Mp4Traf VideoErr { F ( vid_err_damaged `a fragment's time is not one` ) } } {}
            ^ @ !Mp4Traf VideoErr { T @ Mp4Traf { . b body . b end base dts own } }
        } {}
        = at . b end
    }
    ^ @ !Mp4Traf VideoErr { T ( __mf_no_traf ) }
}

// The run whose trun box is the first in [from, end of the traf); `at` 0
// when there is none.
@ __mf_run inout VidPager p %VidSource src Mp4Box m Mp4Traf traf i from → Mp4Run {
    : Mp4Box b ( _mp4_find p src from . traf end ( _vd_fourcc `trun` ) )
    : ~ Mp4Run r ( _mp4_no_run )
    = . r moof m
    = . r traf traf
    ? == . b name 0 { ^ r } {}
    : i head ( vid_pager_u32be p src . b body )
    : i flags & head 16777215
    : i said ( vid_pager_u32be p src + . b body 4 )
    : ~ i at + . b body 8
    ? != 0 & flags 1 { = at + at 4 } {}
    = . r first . . traf dflt flags
    ? != 0 & flags 4 { = . r first ( vid_pager_u32be p src at ) = at + at 4 } {}
    // which of four numbers each sample has
    : i width * 4 + + & >> flags 8 1 & >> flags 9 1 + & >> flags 10 1 & >> flags 11 1
    = . r at - . b body 8
    = . r end . b end
    = . r flags flags
    ? > width 0 {
        = . r t ( _mp4_table at said width . b end )
        = . r count . . r t count
    } {
        // All alike, with no table to say how many there really are. They
        // have to fit in the file.
        : i size . . traf dflt size
        : i room ? < size 1 0 / ( vid_source_size src ) size
        = . r count ? > said room room said
    }
    // Version 1 is there for samples shown before their decoding time. The
    // runs to come may have some even if this one has none. Older writers
    // put them in version 0 as well.
    ? != 0 & flags 2048 {
        = . r loose != 0 >> head 24
        : i skip - width 4
        : ~ i k 0
        ~ & ! . r loose < k . r count {
            = . r loose < ( _vd_sign32 ( _mp4_entry p src . r t k skip ) ) 0
            = k + k 1
        }
    } {}
    ^ r
}

// The cursor is in a run already read, or the run is read again.
@ __mf_load inout VidPager p %VidSource src i id Mp4Defaults d inout Mp4Run r inout Mp4FragAt c → !v VideoErr {
    ? & == . r at . c run == . . r moof at . c moof { ^ @ !v VideoErr { T 0 } } {}
    : Mp4Box m ( _mp4_box p src . c moof ( vid_source_size src ) )
    : i run . c run
    : ~ i at . m body
    ~ T {
        // Should it not be there any more, the next fragment is next.
        = . c run 0
        : Mp4Traf t \ ( __mf_traf p src id d m at )
        = . c run run
        ? | == . t end 0 & >= run . t body < run . t end {
            = r ( __mf_run p src m t run )
            ^ @ !v VideoErr { T 0 }
        } {}
        = at . t end
    }
    ^ @ !v VideoErr { T 0 }
}

// Into the next run that has samples. F when the file has no more.
@ __mf_advance inout VidPager p %VidSource src i id Mp4Defaults d inout Mp4Run r inout Mp4FragAt c inout i dts → !b VideoErr {
    : i size ( vid_source_size src )
    ~ T {
        : ~ b fresh F
        ? == . c run 0 {
            : Mp4Box m ( _mp4_find p src . c moof size ( _vd_fourcc `moof` ) )
            ? == . m name 0 { = . c moof size ^ @ !b VideoErr { T F } } {}
            // Should anything be wrong with this one, the next is next.
            = . c moof . m end
            : Mp4Traf t \ ( __mf_traf p src id d m . m body )
            ? == . t end 0 { continue } {}
            = r ( __mf_run p src m t . t body )
            = fresh T
        } {
            : Mp4Box m . r moof
            = . c run 0
            = . c moof . m end
            : ~ Mp4Traf t . r traf
            = r ( __mf_run p src m t . r end )
            ? == . r at 0 {
                : Mp4Traf u \ ( __mf_traf p src id d m . t end )
                ? == . u end 0 { continue } {}
                = r ( __mf_run p src m u . u body )
                = fresh T
            } {}
        }
        ? == . r at 0 { continue } {}
        : ~ i off . c off
        ? fresh {
            = off . . r traf base
            ? != . . r traf dts VID_TS_NONE { = dts . . r traf dts } {}
        } {}
        ? != 0 & . r flags 1 { = off + . . r traf base ( _vd_sign32 ( vid_pager_u32be p src + . r at 16 ) ) } {}
        // Data in file order, as every writer leaves it, is also what keeps
        // a small file from naming the same bytes over and over.
        ? | < off . c off > off size { ^ @ !b VideoErr { F ( vid_err_damaged `a fragment's data is not where the fragment says` ) } } {}
        = . c off off
        = . c moof . . r moof at
        = . c run . r at
        = . c k 0
        ? > . r count 0 { ^ @ !b VideoErr { T T } } {}
    }
    ^ @ !b VideoErr { T F }
}

// The sample at the cursor, which moves past it. F after the last. `dts` is
// the decoding time the cursor has come to.
@ _mp4_frag_sample inout VidPager p %VidSource src i id Mp4Defaults d i setups inout Mp4Run r inout Mp4FragAt c inout i dts → !?Mp4Sample VideoErr {
    ? != . c run 0 { \ ( __mf_load p src id d r c ) } {}
    ? | == . c run 0 >= . c k . r count {
        ? ! \ ( __mf_advance p src id d r c dts ) { ^ @ !?Mp4Sample VideoErr { T @ ?Mp4Sample { F } } } {}
    } {}
    : i k . c k
    : i flags . r flags
    : ~ i at 0
    : ~ i dur . . . r traf dflt dur
    ? != 0 & flags 256 { = dur ( _mp4_entry p src . r t k at ) = at + at 4 } {}
    : ~ i size . . . r traf dflt size
    ? != 0 & flags 512 { = size ( _mp4_entry p src . r t k at ) = at + at 4 } {}
    : ~ i how ? == k 0 . r first . . . r traf dflt flags
    // the first sample's own flags stand before the table's
    ? != 0 & flags 1024 { ? | != k 0 == 0 & flags 4 { = how ( _mp4_entry p src . r t k at ) } {} = at + at 4 } {}
    : i later ? != 0 & flags 2048 ( _vd_sign32 ( _mp4_entry p src . r t k at ) ) 0
    : i off . c off
    : i now dts
    = . c k + k 1
    = . c off + off size
    = dts + now dur
    ? | > dts MP4_FAR > . c off ( vid_source_size src ) {
        ^ @ !?Mp4Sample VideoErr { F ( vid_err_damaged `a fragment points outside the file` ) }
    } {}
    ? . p failed { ^ @ !?Mp4Sample VideoErr { F @ VideoErr { VideoIo ( string_from `cannot read the video` ) } } } {}
    // "not a sync sample", or "depends on others"
    : b key == 0 & how 16842752
    ^ @ !?Mp4Sample VideoErr { T @ ?Mp4Sample { T @ Mp4Sample { off size ? . r loose VID_TS_NONE now + now later dur key ( _mp4_setup . . . r traf dflt setup setups ) } } }
}
