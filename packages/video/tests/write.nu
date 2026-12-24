// packages/video/tests/write.nu — videos the package writes, read back.
//
//   write <dir> [<video> …]
//
// Pictures of several sizes and rates, some of them held, go into each
// container; its packets have to be those JPEGs at those times, and the
// decoder's frames what the JPEGs decode to. Of each <video> a copy is made
// whose frames are shown when the video's are. The files stay in <dir>, for
// ffprobe and ffmpeg to say the same of them.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/path.nu`
$ `deps/image/src/core.nu`
$ `deps/image/src/image.nu`
$ `deps/image/src/jpeg_enc.nu`
$ `../src/err.nu`
$ `../src/timebase.nu`
$ `../src/source.nu`
$ `../src/demux.nu`
$ `../src/probe.nu`
$ `../src/frame.nu`
$ `../src/reader.nu`
$ `../src/convert.nu`
$ `../src/video.nu`
$ `../src/writer.nu`

: Tally { i bad i good }

@ check inout Tally t b right s file s what → v {
    ? right { = . t good + . t good 1 ^ } {}
    = . t bad + . t bad 1
    ( nurl_print `  FAIL ` ) ( nurl_print file ) ( nurl_print `: ` ) ( nurl_print what ) ( nurl_print `\n` )
}

@ picture i w i h i k → Image {
    : ( Vec u ) px ( vec_with_cap [u] * 3 * w h )
    : ~ i y 0
    ~ < y h {
        : ~ i x 0
        ~ < x w {
            ( vec_push [u] px # u + * 5 x * 9 k )
            ( vec_push [u] px # u ^^ * 3 x * 7 y )
            ( vec_push [u] px # u + y * 40 k )
            = x + x 1
        }
        = y + y 1
    }
    ^ ( image_of w h 3 px )
}

// `n` pictures, every third held for two more: the slots they are shown at.
@ slot_of i k b held → i { ^ ? held + k * 2 / + k 0 3 k }

@ make s path i w i h i num i den i n b held ( Vec ( Vec u ) ) coded → !i VideoErr {
    : ~ VidWriter o \ ( vid_writer path w h num den 88 )
    : ~ i k 0
    ~ < k n {
        : Image im ( picture w h k )
        ( vec_push [( Vec u )] coded ( jpeg_encode im 88 ) )
        \ ( vid_write_at o ( slot_of k held ) im )
        = k + k 1
    }
    ^ ( vid_writer_finish o )
}

@ read_back inout Tally t s path i num i den i n b held ( Vec ( Vec u ) ) coded → !v VideoErr {
    : ~ % VidDemuxer d \ ( vid_demux_open \ ( vid_source_file path ) )
    : VidStream f ( vid_demux_info d 0 )
    ( check t & == 1 ( vid_demux_streams d ) != 0 ( nurl_str_eq ( string_data . f codec ) `mjpeg` ) path `one stream of Motion JPEG` )
    : ~ i k 0
    : ~ b more T
    ~ more {
        ?? \ ( vid_demux_next d 0 ) {
            F → { = more F }
            T p → {
                ? < k n {
                    : ( Vec u ) data \ ( vid_demux_read d p )
                    ( check t ( bytes_eq data ( vec_at [( Vec u )] coded k ) ) path `a packet is the picture that was written` )
                    // seconds as one fraction: slot · den / num
                    ( check t == * * . p pts . . f tb num num * * ( slot_of k held ) den . . f tb den path `a picture is shown when it was to be` )
                } {}
                = k + k 1
            }
        }
    }
    ( check t == k n path `all pictures are there` )
    ^ @ !v VideoErr { T 0 }
}

@ one inout Tally t s dir s name i w i h i num i den i n b held → v {
    : String path ( path_join dir name )
    : ( Vec ( Vec u ) ) coded ( vec_new [( Vec u )] )
    ?? ( make ( string_data path ) w h num den n held coded ) {
        T got → { ( check t == got n name `so many were written` ) }
        F e → { ( check t F name ( string_data ( vid_err_text e ) ) ) }
    }
    ?? ( read_back t ( string_data path ) num den n held coded ) {
        T _ → {}
        F e → { ( check t F name ( string_data ( vid_err_text e ) ) ) }
    }
}

// Every frame's time from the first one on, and how long it is shown, in
// ticks of 1/90000 s.
@ times_of s path → !( Vec i ) VideoErr {
    : ( Vec i ) out ( vec_new [i] )
    : ~ VidReader r \ ( vid_open path )
    : ~ i first 0
    : ~ b more T
    ~ more {
        ?? \ ( vid_next r ) {
            F → { = more F }
            T one → {
                ? == 0 ( vec_len [i] out ) { = first . one pts } {}
                ( vec_push [i] out ( vid_ts_rescale - . one pts first . one tb @ VidTimebase { 1 90000 } ) )
                ( vec_push [i] out ( vid_ts_rescale . one dur . one tb @ VidTimebase { 1 90000 } ) )
            }
        }
    }
    ^ @ !( Vec i ) VideoErr { T out }
}

// A video of small pictures shown when the frames of the one at `path` are.
@ follow s path s copy → !i VideoErr {
    : ~ VidReader r \ ( vid_open path )
    : ~ VidWriter w \ ( vid_writer_like copy ( vid_info r ) 16 16 80 )
    : ~ i k 0
    : ~ b more T
    ~ more {
        ?? \ ( vid_next r ) {
            F → { = more F }
            T one → { \ ( vid_write_frame w one ( picture 16 16 k ) ) = k + k 1 }
        }
    }
    ^ ( vid_writer_finish w )
}

@ followed inout Tally t s dir s path → v {
    : String copy ( path_join dir ( string_data ( path_basename path ) ) )
    ( string_push_str copy `.mp4` )
    ?? ( follow path ( string_data copy ) ) {
        T _ → {}
        F e → { ( check t F path ( string_data ( vid_err_text e ) ) ) }
    }
    : ( Vec i ) want ?? ( times_of path ) { T v → v F _ → ( vec_new [i] ) }
    : ( Vec i ) got ?? ( times_of ( string_data copy ) ) { T v → v F _ → ( vec_new [i] ) }
    ( check t & > ( vec_len [i] want ) 0 == ( vec_len [i] want ) ( vec_len [i] got ) path `a copy has as many frames` )
    : ~ b same T
    : ~ i k 0
    ~ < k ( vec_len [i] want ) {
        // a frame ends where the next one begins, whatever the source says
        ? & != 1 & k 1 != ( vec_at [i] want k ) ? < k ( vec_len [i] got ) ( vec_at [i] got k ) -1 { = same F } {}
        = k + k 1
    }
    ( check t same path `each at the time of the frame it follows` )
}

@ refused inout Tally t s dir → v {
    : String odd ( path_join dir `clip.mkv` )
    ( check t ?? ( vid_writer ( string_data odd ) 16 16 25 1 90 ) { T _ → F F _ → T } `clip.mkv` `a container it cannot write is refused` )
    : String none ( path_join dir `none.mp4` )
    ( check t ?? ( vid_writer ( string_data none ) 0 16 25 1 90 ) { T _ → F F _ → T } `none.mp4` `a picture without samples is refused` )
    ( check t ?? ( vid_writer ( string_data none ) 16 16 0 1 90 ) { T _ → F F _ → T } `none.mp4` `a rate of nothing is refused` )
    ?? ( vid_writer ( string_data none ) 16 16 25 1 90 ) {
        F _ → { ( check t F `none.mp4` `it opens` ) }
        T w0 → {
            : ~ VidWriter w w0
            ( check t ?? ( vid_write w ( picture 18 16 0 ) ) { T _ → F F _ → T } `none.mp4` `a picture of another size is refused` )
            ( check t ?? ( vid_write_jpeg w ( bytes_from_str `no picture` ) ) { T _ → F F _ → T } `none.mp4` `what is no JPEG is refused` )
        }
    }
    // dropped without an end, it leaves neither the file nor its beginning
    ( check t ! | ( file_exists ( string_data none ) ) ( file_exists ( string_data ( path_join dir `none.mp4.part` ) ) ) `none.mp4` `an unfinished one leaves nothing` )
}

// What cannot be written: a full disk, a name that is a directory's.
@ unwritable inout Tally t s dir → v {
    : String taken ( path_join dir `taken.mp4` )
    ( check t ?? ( dir_create ( string_data taken ) ) { T _ → T F _ → F } `taken.mp4` `(a directory is made)` )
    ( check t ?? ( vid_writer ( string_data taken ) 16 16 25 1 90 ) { T _ → F F _ → T } `taken.mp4` `a directory's name is refused at once` )
    ?? ( dir_remove ( string_data taken ) ) { T _ → {} F _ → {} }
    ? ! ( file_exists `/dev/full` ) { ^ } {}
    : String full ( path_join dir `full.mp4` )
    : String part ( path_join dir `full.mp4.part` )
    ? != 0 # i ( symlink `/dev/full` ( string_data part ) ) { ^ } {}
    ?? ( vid_writer ( string_data full ) 64 48 25 1 90 ) {
        F _ → { ( check t F `full.mp4` `it opens` ) }
        T w0 → {
            : ~ VidWriter w w0
            : ~ i k 0
            : ~ b going T
            ~ & going < k 1000 {
                ?? ( vid_write w ( picture 64 48 k ) ) { T _ → {} F _ → { = going F } }
                = k + k 1
            }
            ( check t ! going `full.mp4` `a full disk is told` )
            ( check t ?? ( vid_write w ( picture 64 48 0 ) ) { T _ → F F _ → T } `full.mp4` `nothing is written behind a gap` )
            ( check t ?? ( vid_writer_finish w ) { T _ → F F _ → T } `full.mp4` `nor is such a file completed` )
        }
    }
    ( check t & ! ( file_exists ( string_data full ) ) == 0 ( nurl_path_type ( string_data part ) ) `full.mp4` `and nothing is left of it` )
}

// A picture that is held for longer than a minute, at a rate whose ticks are
// no whole number of milliseconds.
@ long_held inout Tally t s dir s name → v {
    : String path ( path_join dir name )
    ?? ( vid_writer ( string_data path ) 16 16 30000 1001 90 ) {
        F e → { ( check t F name ( string_data ( vid_err_text e ) ) ) }
        T w0 → {
            : ~ VidWriter w w0
            ( check t ?? ( vid_write w ( picture 16 16 0 ) ) { T _ → T F _ → F } name `the first` )
            ( check t ?? ( vid_write_at w 5000 ( picture 16 16 1 ) ) { T _ → T F _ → F } name `the next one, 5000 pictures later` )
            ( check t ?? ( vid_write_at w 9000000000 ( picture 16 16 2 ) ) { T _ → F F _ → T } name `one years later is refused` )
            ( check t ?? ( vid_writer_finish w ) { T n → == n 2 F _ → F } name `and the video is still whole` )
        }
    }
    : ( Vec i ) times ?? ( times_of ( string_data path ) ) { T v → v F _ → ( vec_new [i] ) }
    // (a picture is 3003 ticks of 1/90000 s)
    ( check t & == 4 ( vec_len [i] times ) == 15015000 ( vec_at [i] times 2 ) name `shown when it was to be` )
}

@ main → i {
    : s dir ( nurl_argv 1 )
    : ~ Tally t @ Tally { 0 0 }
    ( one t dir `plain.avi` 48 32 25 1 20 F )
    ( one t dir `plain.mp4` 48 32 25 1 20 F )
    ( one t dir `plain.mov` 48 32 25 1 20 F )
    ( one t dir `CAPITALS.MP4` 48 32 25 1 3 F )
    ( one t dir `Capitals.Avi` 48 32 25 1 3 F )
    ( one t dir `ntsc.avi` 50 34 30000 1001 7 F )
    ( one t dir `ntsc.mp4` 50 34 30000 1001 33 F )
    ( one t dir `held.avi` 33 17 10 1 12 T )
    ( one t dir `held.mp4` 33 17 10 1 12 T )
    ( one t dir `single.mp4` 16 16 1 1 1 F )
    ( one t dir `single.avi` 16 16 1 1 1 F )
    ( long_held t dir `long.avi` )
    ( long_held t dir `long.mp4` )
    ( refused t dir )
    ( unwritable t dir )
    : ~ i k 2
    ~ < k ( nurl_argc ) { ( followed t dir ( nurl_argv k ) ) = k + k 1 }
    ( nurl_print ( nurl_str_int . t good ) ) ( nurl_print ` checks\n` )
    ^ ? == . t bad 0 0 1
}
