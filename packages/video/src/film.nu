// packages/video/src/film.nu — pictures and sound as a film: H.264 and AAC
// in MP4.
//
//   ( vid_film path w h num den how )   → !VidFilm VideoErr
//   ( vid_film_how )                    → VidFilmHow   to begin with
//   ( vid_film_image f image )          → !v VideoErr   one more picture
//   ( vid_film_planes f samples )       → !v VideoErr   …as Y, Cb and Cr
//   ( vid_film_sound f samples )        → !v VideoErr   more sound
//   ( vid_film_finish f )               → !i VideoErr   pictures written
//
// `num / den` pictures a second, High profile, BT.709 in the limited range.
// Pictures and sound may be given in any order and at any pace. What is
// coded goes to a file beside the film's place, and at the end into the film
// itself, pictures and sound by turns and the tables in front. So memory
// holds the pictures the encoder looks ahead over and a few numbers for each
// sample, however long the film is; the disk holds the film twice while it
// is finished.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/sysinfo.nu`
$ `deps/image/src/core.nu`
$ `deps/audio/src/aac.nu`
$ `err.nu`
$ `timebase.nu`
$ `out_file.nu`
$ `mp4_write.nu`
$ `mp4_film.nu`
$ `h264_enc.nu`

: VidFilmHow {
    f crf  // constant quality, 1 to 51: lower is better and larger, 18 to 28 is usual
    i threads  // 0: one for each processor
    i keyint  // pictures from one that decoding can begin at to the next, at most; 0: ten seconds of them
    i rate  // of the sound, 32000, 44100 or 48000 samples a second; 0: a silent film
    i channels
    i kbps  // of the sound, a thousand bits a second; 0: 96 for each channel
}

@ vid_film_how → VidFilmHow { ^ @ VidFilmHow { 21.0 0 0 0 2 0 } }

: VidFilm {
    VidOutFile place
    VidOutFile spool  // what is coded, as it came
    E4Encoder pictures
    ( Vec AacEncoder ) voice  // one, or none
    VidFilmHow how
    i w
    i h
    i num
    i den
    i given
    i heard  // samples of sound of each channel
    ( Vec i32 ) sizes
    ( Vec i ) at  // where each is in the spool
    ( Vec i32 ) shifts
    ( Vec i ) keys
    ( Vec i32 ) sound_sizes
    ( Vec i ) sound_at
}

// Begin a film of w × h pictures, `num / den` of them a second. Where a side
// is odd the film's is one more, the last row or column twice.
@ vid_film s path i w i h i num i den VidFilmHow how → !VidFilm VideoErr {
    ? ! | | ( _vd_ends path `.mp4` ) ( _vd_ends path `.m4v` ) ( _vd_ends path `.mov` ) {
        ^ @ !VidFilm VideoErr { F ( vid_err_unsupported `a film is written as .mp4, .m4v or .mov` ) }
    } {}
    ? | | < w 2 < h 2 | > w 8192 > h 8192 { ^ @ !VidFilm VideoErr { F ( vid_err_limit `a picture of a film is 2 to 8192 samples a side` ) } } {}
    // (level 6.2 of the standard goes no further)
    ? > * / + w 15 16 / + h 15 16 139264 { ^ @ !VidFilm VideoErr { F ( vid_err_limit `a picture of a film has at most 8192 × 4320 samples` ) } } {}
    ? | | < num 1 < den 1 | > num 1000000 > den 1000000 { ^ @ !VidFilm VideoErr { F ( vid_err_limit `the picture rate of a film is a fraction of numbers from 1 to 1000000` ) } } {}
    // (written so that what is no number is refused, too)
    ? ! & >= . how crf 1.0 <= . how crf 51.0 { ^ @ !VidFilm VideoErr { F ( vid_err_limit `the quality of a film is 1 to 51` ) } } {}
    : ~ VidFilmHow own how
    ? < . how kbps 1 { = . own kbps * 96 . how channels } {}
    : ( Vec AacEncoder ) voice ( vec_new [AacEncoder] )
    ? != . how rate 0 {
        ?? ( aac_encoder . own rate . own channels . own kbps ) {
            T a → { ( vec_push [AacEncoder] voice a ) }
            F e → { ^ @ !VidFilm VideoErr { F ( vid_err_unsupported ( string_data e ) ) } }
        }
    } {}
    : i second / + num - den 1 den
    : i asked ? < . how keyint 1 * 10 second . how keyint
    // (the counters of a stream go no further)
    : i keyint ? > asked 250 250 asked
    : VidOutFile place \ ( _vd_file path )
    : VidOutFile spool \ ( _vd_file ( string_data ( string_concat ( string_from path ) ( string_from `.coded` ) ) ) )
    ^ @ !VidFilm VideoErr { T @ VidFilm {
            place spool
            ( h264_encoder w h num den @ E4How { . how crf ? < . how threads 1 ( sys_cpu_count ) . how threads keyint 2 F } )
            voice own w h num den 0 0
            ( vec_new [i32] ) ( vec_new [i] ) ( vec_new [i32] ) ( vec_new [i] ) ( vec_new [i32] ) ( vec_new [i] )
        } }
}

// Store the pictures that are coded.
@ __vf_take inout VidFilm f → !v VideoErr {
    : ~ b more T
    ~ more {
        ?? ( h264_packet . f pictures ) {
            F → { = more F }
            T p → {
                : i n ( vec_len [u] . p data )
                : ( Vec u ) head ( vec_new [u] )
                ( _vd_32 head n )
                ( vec_push [i] . f at . . f spool at )
                : i order ( vec_len [i32] . f sizes )
                ? . p key { ( vec_push [i] . f keys order ) } {}
                ( vec_push [i32] . f sizes # i32 + n 4 )
                ( vec_push [i32] . f shifts # i32 - + . p at _VF_LATE order )
                \ ( _vd_file_put . f spool head )
                \ ( _vd_file_put . f spool . p data )
            }
        }
    }
    ^ @ !v VideoErr { T 0 }
}

// So many pictures later than it is decoded the first one is shown.
: i _VF_LATE 2

// One more picture, grey, RGB or RGBA.
@ vid_film_image inout VidFilm f Image im → !v VideoErr {
    \ ( _vd_file_ready . f spool )
    ? | != . im width . f w != . im height . f h { ^ @ !v VideoErr { F ( vid_err_unsupported `a picture has another size than the film` ) } } {}
    : i ch . im channels
    ? | & & != ch 1 != ch 3 != ch 4 < ( vec_len [u] . im data ) * * . f w . f h ch { ^ @ !v VideoErr { F ( vid_err_unsupported `a picture of a film is grey, RGB or RGBA` ) } } {}
    ( h264_push . f pictures im )
    = . f given + . f given 1
    ^ ( __vf_take f )
}

// One more picture as 4:2:0 samples of BT.709 in the limited range: Y, then
// Cb and Cr of half the size, rounded up, each way, without gaps.
@ vid_film_planes inout VidFilm f ( Vec u ) samples → !v VideoErr {
    \ ( _vd_file_ready . f spool )
    ? != ( vec_len [u] samples ) + * . f w . f h * 2 * / + . f w 1 2 / + . f h 1 2 { ^ @ !v VideoErr { F ( vid_err_unsupported `a picture has another size than the film` ) } } {}
    ( h264_push_planes . f pictures samples )
    = . f given + . f given 1
    ^ ( __vf_take f )
}

@ __vf_hear inout VidFilm f ( Vec f ) samples b last → !v VideoErr {
    : ( Vec u ) out ( vec_new [u] )
    : ( Vec i32 ) sizes ( vec_new [i32] )
    : ~ AacEncoder a ?? ( vec_pop [AacEncoder] . f voice ) { T x → x F → { ^ @ !v VideoErr { T 0 } } }
    ? last { ( aac_finish a out sizes ) } { ( aac_push a samples out sizes ) }
    ( vec_push [AacEncoder] . f voice a )
    : ~ i at . . f spool at
    ~ n sizes {
        ( vec_push [i32] . f sound_sizes n )
        ( vec_push [i] . f sound_at at )
        = at + at # i n
    }
    ? == 0 ( vec_len [u] out ) { ^ @ !v VideoErr { T 0 } } {}
    ^ ( _vd_file_put . f spool out )
}

// More sound: samples from -1 to 1, the channels' by turns. It begins with
// the film; give it as it comes, or all at once.
@ vid_film_sound inout VidFilm f ( Vec f ) samples → !v VideoErr {
    \ ( _vd_file_ready . f spool )
    ? == 0 ( vec_len [AacEncoder] . f voice ) { ^ @ !v VideoErr { F ( vid_err_unsupported `this film was begun without sound` ) } } {}
    ? != 0 % ( vec_len [f] samples ) . . f how channels { ^ @ !v VideoErr { F ( vid_err_unsupported `the sound has not equally many samples of each channel` ) } } {}
    = . f heard + . f heard / ( vec_len [f] samples ) . . f how channels
    ^ ( __vf_hear f samples F )
}

// ── The end ─────────────────────────────────────────────────────────

// A stretch of the spool that goes into the film as a chunk.
: __VfChunk { i track i first i count i ns }

// Cut samples of a track, `ns` / `per` nanoseconds each, into half seconds.
@ __vf_cut i track i n i ns i per ( Vec __VfChunk ) out → v {
    : i most / * 500000000 per ns
    : i size ? < most 1 1 most
    : ~ i k 0
    ~ < k n {
        : i count ? < size - n k size - n k
        ( vec_push [__VfChunk] out @ __VfChunk { track k count ( vid_ts_scale k ns per ) } )
        = k + k size
    }
}

// The chunks of both tracks in the order of their times.
@ __vf_merge ( Vec __VfChunk ) a ( Vec __VfChunk ) b → ( Vec __VfChunk ) {
    : ( Vec __VfChunk ) out ( vec_new [__VfChunk] )
    : ~ i i0 0
    : ~ i j 0
    ~ | < i0 ( vec_len [__VfChunk] a ) < j ( vec_len [__VfChunk] b ) {
        : b first ? >= i0 ( vec_len [__VfChunk] a ) F ? >= j ( vec_len [__VfChunk] b ) T <= . ( vec_at [__VfChunk] a i0 ) ns . ( vec_at [__VfChunk] b j ) ns
        ? first { ( vec_push [__VfChunk] out ( vec_at [__VfChunk] a i0 ) ) = i0 + i0 1 } { ( vec_push [__VfChunk] out ( vec_at [__VfChunk] b j ) ) = j + j 1 }
    }
    ^ out
}

// Copy samples `first` on, `count` of them, from the spool to the film: runs
// that lie together at once.
@ __vf_copy inout VidOutFile place File from ( Vec i ) at ( Vec i32 ) sizes i first i count → !v VideoErr {
    : ~ i k first
    : i end + first count
    ~ < k end {
        : i begin ( vec_at [i] at k )
        : ~ i stop + begin # i ( vec_at [i32] sizes k )
        = k + k 1
        ~ & < k end == ( vec_at [i] at ? < k end k first ) stop { = stop + stop # i ( vec_at [i32] sizes k ) = k + k 1 }
        ?? ( file_read_at from begin - stop begin ) {
            T data → {
                ? != ( vec_len [u] data ) - stop begin { ^ @ !v VideoErr { F @ VideoErr { VideoIo ( string_from `cannot write the video: what was coded cannot be read again` ) } } } {}
                \ ( _vd_file_put place data )
            }
            F e → { ^ @ !v VideoErr { F ( vid_err_io `cannot write the video` e ) } }
        }
    }
    ^ @ !v VideoErr { T 0 }
}

@ __vf_tracks VidFilm f ( Vec __VfChunk ) chunks → ( Vec VidTrack ) {
    : ( Vec i32 ) counts0 ( vec_new [i32] )
    : ( Vec i32 ) counts1 ( vec_new [i32] )
    : ( Vec i ) places0 ( vec_new [i] )
    : ( Vec i ) places1 ( vec_new [i] )
    : ~ i at 0
    ~ c chunks {
        ( vec_push [i] ? == . c track 0 places0 places1 at )
        ( vec_push [i32] ? == . c track 0 counts0 counts1 # i32 . c count )
        : ~ i k 0
        ~ < k . c count { = at + at # i ( vec_at [i32] ? == . c track 0 . f sizes . f sound_sizes + . c first k ) = k + k 1 }
    }
    : ( Vec VidTrack ) out ( vec_new [VidTrack] )
    // (at least 10000 ticks a second, which is what players expect; fewer where a picture
    // stands so long that its ticks, and those of the few it is shown later, would not
    // fit the file's 32 bits)
    : i wanted ? < . f num 10000 / + 9999 . f num . f num 1
    : i fits / 50000000 . f den
    : i more ? > wanted fits ? < fits 1 1 fits wanted
    : i each * more . f den
    ( vec_push [VidTrack] out @ VidTrack {
        F ( _vd_avc_entry ( h264_side . f w ) ( h264_side . f h ) ( h264_setup . f pictures ) ) * more . f num each
        . f sizes . f shifts . f keys counts0 places0 * _VF_LATE each * . f given each ( h264_side . f w ) ( h264_side . f h )
    } )
    ? > ( vec_len [i32] . f sound_sizes ) 0 {
        : AacEncoder a ( vec_at [AacEncoder] . f voice 0 )
        ( vec_push [VidTrack] out @ VidTrack {
            T ( _vd_aac_entry . . f how rate . . f how channels * 1000 . . f how kbps ( aac_config a ) ) . . f how rate 1024
            . f sound_sizes ( vec_new [i32] ) ( vec_new [i] ) counts1 places1 ( aac_delay a ) . f heard 0 0
        } )
    } {}
    ^ out
}

// Complete the film and give it its name; how many pictures it has. Without
// one it is no film, and an older file stays.
@ vid_film_finish inout VidFilm f → !i VideoErr {
    \ ( _vd_file_ready . f place )
    \ ( _vd_file_ready . f spool )
    ? == 0 . f given { ^ @ !i VideoErr { F ( vid_err_unsupported `there is no picture for the film` ) } } {}
    ( h264_end . f pictures )
    \ ( __vf_take f )
    ? > . f heard 0 { \ ( __vf_hear f ( vec_new [f] ) T ) } {}
    \ ( _vd_file_close . f spool )
    : ( Vec __VfChunk ) seen ( vec_new [__VfChunk] )
    : ( Vec __VfChunk ) heard ( vec_new [__VfChunk] )
    ( __vf_cut 0 . f given * 1000000000 . f den . f num seen )
    ? > . f heard 0 { ( __vf_cut 1 ( vec_len [i32] . f sound_sizes ) 1024000000000 . . f how rate heard ) } {}
    : ( Vec __VfChunk ) chunks ( __vf_merge seen heard )
    \ ( _vd_file_put . f place ( _vd_film_head ( __vf_tracks f chunks ) . . f spool at ) )
    ?? ( file_open ( string_data . . f spool part ) ) {
        F e → { ^ @ !i VideoErr { F ( vid_err_io `cannot write the video` e ) } }
        T from → {
            ~ c chunks {
                ? == . c track 0 { \ ( __vf_copy . f place from . f at . f sizes . c first . c count ) } { \ ( __vf_copy . f place from . f sound_at . f sound_sizes . c first . c count ) }
            }
        }
    }
    \ ( _vd_file_close . f place )
    \ ( _vd_file_take . f place )
    ^ @ !i VideoErr { T . f given }
}
