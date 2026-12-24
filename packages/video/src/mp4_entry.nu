// packages/video/src/mp4_entry.nu — what an MP4 track is made of: its
// sample description (stsd) and its header's matrix.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `err.nu`
$ `timebase.nu`
$ `source.nu`
$ `demux.nu`
$ `mp4_box.nu`

@ __me_video i tag → s {
    ? | | == tag ( _vd_fourcc `avc1` ) == tag ( _vd_fourcc `avc3` ) == tag ( _vd_fourcc `dva1` ) { ^ `h264` } {}
    ? | == tag ( _vd_fourcc `hvc1` ) | == tag ( _vd_fourcc `hev1` ) | == tag ( _vd_fourcc `dvh1` ) == tag ( _vd_fourcc `dvhe` ) { ^ `hevc` } {}
    ? == tag ( _vd_fourcc `av01` ) { ^ `av1` } {}
    ? == tag ( _vd_fourcc `vp09` ) { ^ `vp9` } {}
    ? == tag ( _vd_fourcc `vp08` ) { ^ `vp8` } {}
    ? | == tag ( _vd_fourcc `jpeg` ) == tag ( _vd_fourcc `mjpa` ) { ^ `mjpeg` } {}
    ? == tag ( _vd_fourcc `mp4v` ) { ^ `mpeg4` } {}
    ? | == tag ( _vd_fourcc `s263` ) == tag ( _vd_fourcc `h263` ) { ^ `h263` } {}
    ? == tag ( _vd_fourcc `png ` ) { ^ `png` } {}
    ? == >> tag 8 >> ( _vd_fourcc `apch` ) 8 { ^ `prores` } {}
    ? == tag ( _vd_fourcc `encv` ) { ^ `encrypted video` } {}
    ^ ``
}

@ __me_sound i tag → s {
    ? == tag ( _vd_fourcc `mp4a` ) { ^ `aac` } {}
    ? | | == tag ( _vd_fourcc `sowt` ) == tag ( _vd_fourcc `twos` ) | == tag ( _vd_fourcc `lpcm` ) == tag ( _vd_fourcc `raw ` ) { ^ `pcm` } {}
    ? | == tag ( _vd_fourcc `in24` ) | == tag ( _vd_fourcc `in32` ) == tag ( _vd_fourcc `ipcm` ) { ^ `pcm` } {}
    ? | == tag ( _vd_fourcc `fl32` ) == tag ( _vd_fourcc `fl64` ) { ^ `pcm_float` } {}
    ? == tag ( _vd_fourcc `alac` ) { ^ `alac` } {}
    ? == tag ( _vd_fourcc `ac-3` ) { ^ `ac3` } {}
    ? == tag ( _vd_fourcc `ec-3` ) { ^ `eac3` } {}
    ? == tag ( _vd_fourcc `Opus` ) { ^ `opus` } {}
    ? == tag ( _vd_fourcc `fLaC` ) { ^ `flac` } {}
    ? | == tag ( _vd_fourcc `.mp3` ) == tag 1836253269 { ^ `mp3` } {}
    ? == tag ( _vd_fourcc `enca` ) { ^ `encrypted sound` } {}
    ^ ``
}

// An MPEG-4 elementary stream descriptor: nested tags, each length in bytes
// of seven bits. Answers the object type and leaves the decoder's setup in
// `setup`.
@ __me_esds ( Slice u ) d ( Vec u ) setup → i {
    : i n ( slice_len [u] d )
    : ~ i kind 0
    : ~ i p 4
    ~ < + p 2 n {
        : i tag ( slice_byte d p )
        = p + p 1
        : ~ i len 0
        : ~ i k 0
        : ~ b more T
        ~ & more < k 4 {
            : i c ( slice_byte d p )
            = p + p 1
            = len | << len 7 & c 127
            = more != 0 & c 128
            = k + k 1
        }
        ? == tag 3 {
            // ES_Descriptor: an id, then flags that say what else follows
            : i flags ( slice_byte d + p 2 )
            = p + p 3
            ? != 0 & flags 128 { = p + p 2 } {}
            ? != 0 & flags 64 { = p + + p 1 ( slice_byte d p ) } {}
            ? != 0 & flags 32 { = p + p 2 } {}
        } {
            ? == tag 4 {
                = kind ( slice_byte d p )
                = p + p 13
            } {
                ? == tag 5 {
                    : i take ? > len - n p - n p len
                    ? > take 0 { : i _n ( __me_append setup ( slice_window [u] d p take ) ) } {}
                    ^ kind
                } {}
                = p + p len
            }
        }
    }
    ^ kind
}

@ __me_append ( Vec u ) out ( Slice u ) s → i {
    ( vec_extend [u] out ( slice_to_vec [u] s ) )
    ^ ( slice_len [u] s )
}

@ __me_object inout VidStream f i kind → v {
    ? | == kind 105 == kind 107 { = . f codec ( string_from `mp3` ) } {}
    ? == kind 108 { = . f codec ( string_from `mjpeg` ) } {}
    ? & >= kind 96 <= kind 106 { ? & >= kind 96 <= kind 101 { = . f codec ( string_from `mpeg2video` ) } { ? == kind 106 { = . f codec ( string_from `mpeg1video` ) } {} } } {}
}

// Boxes that are a decoder's setup and nothing else.
@ __me_is_setup i name → b {
    ? | | == name ( _vd_fourcc `avcC` ) == name ( _vd_fourcc `hvcC` ) | == name ( _vd_fourcc `av1C` ) == name ( _vd_fourcc `vpcC` ) { ^ T } {}
    ^ | | == name ( _vd_fourcc `dOps` ) == name ( _vd_fourcc `dfLa` ) == name ( _vd_fourcc `alac` )
}

// The boxes behind a sample description's fixed fields. `deeper`: also what
// is in a wrapper among them.
@ __me_children inout VidPager p %VidSource src i off i end inout VidStream f b deeper → !v VideoErr {
    : ~ i at off
    ~ T {
        : Mp4Box b ( _mp4_box p src at end )
        ? == . b name 0 { ^ @ !v VideoErr { T 0 } } {}
        : i n - . b end . b body
        : i nm . b name
        ? ( __me_is_setup nm ) {
            ? > n 1048576 { ^ @ !v VideoErr { F ( vid_err_damaged `the decoder setup in the file is not one` ) } } {}
            = . f setup \ ( vid_source_take src . b body n )
        } {}
        ? == nm ( _vd_fourcc `esds` ) {
            ? > n 1048576 { ^ @ !v VideoErr { F ( vid_err_damaged `the decoder setup in the file is not one` ) } } {}
            : ( Vec u ) d \ ( vid_source_take src . b body n )
            : ( Vec u ) setup ( vec_new [u] )
            ( __me_object f ( __me_esds ( slice_from_vec [u] d ) setup ) )
            = . f setup setup
        } {}
        // QuickTime wraps a sound's setup once more
        ? & deeper == nm ( _vd_fourcc `wave` ) { \ ( __me_children p src . b body . b end f F ) } {}
        ? & == nm ( _vd_fourcc `colr` ) >= n 10 {
            : i how ( vid_pager_u32be p src . b body )
            : b nclx == how ( _vd_fourcc `nclx` )
            ? | nclx == how ( _vd_fourcc `nclc` ) {
                = . f colour @ VidColour {
                    ( vid_pager_u16be p src + . b body 8 )
                    ( vid_pager_u16be p src + . b body 4 )
                    ( vid_pager_u16be p src + . b body 6 )
                    & nclx != 0 & ( vid_pager_u8 p src + . b body 10 ) 128
                }
            } {}
        } {}
        ? & == nm ( _vd_fourcc `pasp` ) >= n 8 {
            : VidTimebase shape ( vid_timebase ( vid_pager_u32be p src . b body ) ( vid_pager_u32be p src + . b body 4 ) )
            = . f sar_num . shape num
            = . f sar_den . shape den
        } {}
        = at . b end
    }
    ^ @ !v VideoErr { T 0 }
}

// The first sample description at `off`: the codec, its setup, the size or
// the sound's format.
@ _mp4_entry_into inout VidPager p %VidSource src i off i end inout VidStream f → !v VideoErr {
    : Mp4Box b ( _mp4_box p src off end )
    ? == . b name 0 { ^ @ !v VideoErr { F ( vid_err_damaged `a track has no sample description` ) } } {}
    : i at . b body
    = . f tag ( _vd_fourcc_text . b name )
    ?? . f kind {
        VidIsVideo → {
            = . f codec ( string_from ( __me_video . b name ) )
            = . f width ( vid_pager_u16be p src + at 24 )
            = . f height ( vid_pager_u16be p src + at 26 )
            ^ ( __me_children p src + at 78 . b end f T )
        }
        VidIsAudio → {
            = . f codec ( string_from ( __me_sound . b name ) )
            : i version ( vid_pager_u16be p src + at 8 )
            = . f channels ( vid_pager_u16be p src + at 16 )
            = . f bits ( vid_pager_u16be p src + at 18 )
            = . f rate ( vid_pager_u16be p src + at 24 )
            ? == version 2 {
                = . f channels ( vid_pager_u32be p src + at 40 )
                = . f bits ( vid_pager_u32be p src + at 48 )
                = . f rate 0
            } {}
            // these say their size by name
            ? == . b name ( _vd_fourcc `in24` ) { = . f bits 24 } {}
            ? | == . b name ( _vd_fourcc `in32` ) == . b name ( _vd_fourcc `fl32` ) { = . f bits 32 } {}
            ? == . b name ( _vd_fourcc `fl64` ) { = . f bits 64 } {}
            ^ ( __me_children p src + at ? == version 1 44 ? == version 2 64 28 . b end f T )
        }
        _ → {}
    }
    ^ @ !v VideoErr { T 0 }
}

// ── Which way is up ─────────────────────────────────────────────────

// The 2 × 2 part of a transformation, in 1/65536: a point (x, y) of the
// picture goes to (a x + c y, b x + d y).
: Mp4Matrix { i a i b i c i d }

@ _mp4_straight → Mp4Matrix { ^ @ Mp4Matrix { 65536 0 0 65536 } }

@ _mp4_matrix inout VidPager p %VidSource src i off → Mp4Matrix {
    ^ @ Mp4Matrix {
        ( _vd_sign32 ( vid_pager_u32be p src off ) )
        ( _vd_sign32 ( vid_pager_u32be p src + off 4 ) )
        ( _vd_sign32 ( vid_pager_u32be p src + off 12 ) )
        ( _vd_sign32 ( vid_pager_u32be p src + off 16 ) )
    }
}

// First `m`, then `n`. The products fit: each factor has 32 bits.
@ _mp4_then Mp4Matrix m Mp4Matrix n → Mp4Matrix {
    ^ @ Mp4Matrix {
        + >> * . m a . n a 16 >> * . m b . n c 16
        + >> * . m a . n b 16 >> * . m b . n d 16
        + >> * . m c . n a 16 >> * . m d . n c 16
        + >> * . m c . n b 16 >> * . m d . n d 16
    }
}

@ __me_abs i x → i { ^ ? < x 0 - 0 x x }

// The quarter turns clockwise and the flip after them that `m` comes to. A
// matrix that turns by anything else is taken for the nearest.
@ _mp4_upright Mp4Matrix m inout VidStream f → v {
    : b lying > + ( __me_abs . m b ) ( __me_abs . m c ) + ( __me_abs . m a ) ( __me_abs . m d )
    ? lying {
        // the picture's x goes down (b > 0) or up
        : b down > . m b 0
        : b left < . m c 0
        = . f rotation ? down 1 3
        = . f mirror == down ! left
    } {
        : b up >= . m d 0
        : b right >= . m a 0
        = . f rotation ? up 0 2
        = . f mirror != right up
    }
}
