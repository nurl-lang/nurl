# video

Video files as frames, in pure NURL: a pull API that hands out decoded
pictures from memory, upright and in the right colours, a writer that makes
films of pictures and sound (H.264 and AAC in MP4), and a command for both.

```
video frames walk.avi --fps 10        # -> walk_frames/000000.jpg ...
video frames trip.mp4 --out frames/   # a phone's clip, H.264 inside
video probe  walk.avi                 # what is in the file
video join   seen/ --out seen.mp4 --fps 10   # images as a video, Motion JPEG
video join   shots/ --out film.mp4 --fps 24 --crf 20 --audio score.wav   # as H.264, with sound
video walk.avi                        # shorthand for `frames`, fps 10
```

## What it reads

| | itself | through ffmpeg |
| --- | --- | --- |
| AVI, MP4, MOV, Matroska, WebM | yes | |
| Motion JPEG | yes | |
| H.264: Constrained Baseline, Main and High, progressive or interlaced, 8 bits, 4:2:0 or grey | yes | |
| any other container or codec | | `vid_extract`, `vid_extract_count` and the CLI, when `ffmpeg` is on PATH |

The H.264 decoder gives the samples the standard says, bit for bit, at any
number of threads. More than 8 bits a sample, 4:2:2 and 4:4:4, slice groups and
data partitioning are refused by name.

What it reads itself needs nothing installed. For anything else the calls
that write files run `ffmpeg` and say so; without it the error says what the
file is and what to install.

MP4 and MOV files may be whole or fragmented (DASH, CMAF), their headers at
either end. Edit lists are followed, also several, with pauses, held pictures
and stretches shown twice; a rotation or a mirror in the header turns the
picture. Matroska is read with frames laced into one block, bytes stripped from
every frame, and clusters of unknown size, and its Cues are used to seek.

## Frames in memory

```nurl
$ `deps/video/src/video.nu`

@ first_views s path → !i VideoErr {
    : ~ VidReader r \ ( vid_open path )
    \ ( vid_spread r 24 )                       // 24 frames over all of it
    : ~ i n 0
    ~ T {
        ?? \ ( vid_next r ) {
            F → { ^ @ !i VideoErr { T n } }
            T f → {
                : Image im ( vid_frame_image f 1024 )  // upright, long side ≤ 1024
                = n + n 1
            }
        }
    }
    ^ @ !i VideoErr { T n }
}
```

| Call | |
| --- | --- |
| `( vid_open path )` → `!VidReader VideoErr` | the first moving picture of a file |
| `( vid_info r )` → `VidStream` | codec, size, timebase, length, rotation, colour |
| `( vid_next r )` → `!?VidFrame VideoErr` | the next frame in the order they are shown, `F` after the last; an error when the file itself could not be read, after the frames that could |
| `( vid_seek r pts )` | go on from the frame on screen at `pts` |
| `( vid_at r times )` | from now on only the frames on screen at these times |
| `( vid_spread r n )` | from now on only `n` frames: the first in each nth part of the video |
| `( vid_rate r num den )` | from now on only the frames on screen every `den / num` seconds |
| `( vid_length r )` → `!i VideoErr` | the length in ticks |
| `( vid_trouble r )` → `s` | the first thing that was wrong on the way, empty when nothing was |

- **Time is exact.** A timestamp is a whole number of the stream's ticks;
  `vid_ts_to_ns`, `vid_ts_from_ns` and `vid_ts_rescale` convert it.
- **A selection decodes what it must.** The reader looks ahead over packet
  headers, jumps to the key packet before a wanted frame, and leaves out
  packets no other needs. The frames are the ones a full decode shows, also
  where some of the video cannot be decoded.
- **Memory does not grow with the video.** An index in the file stays there
  and is read by the page. Where there is none, a bounded list of places is:
  the first seek past what is known walks headers once, later ones jump.
- **Damage does not end the video.** What can be decoded is handed out, a
  frame partly made up is marked `damaged`, and `vid_trouble` says why.

### A frame

A `VidFrame` is a small value holding a share of its samples: copying or sending
it copies no sample, and the buffer returns to a pool with the last holder.

| Call | |
| --- | --- |
| `( vid_frame_image f maxside )` → `Image` | upright, the long side at most `maxside` (0: any); RGB, or one channel where the video is grey |
| `( vid_frame_luma f w h )` → `( Vec u )` | the brightness averaged down to w × h |
| `( vid_frame_view f )`, `( vid_frame_plane v k )` → `( Slice u )` | the samples of plane k as decoded, read-only; stride and size in `. f layout` |

The type holds 8 to 16 bits a sample and any chroma subsampling.

Interlaced video comes as whole frames too, two fields woven together: every
second row was taken half a frame later than the others. `. f fields` is 0 for
one picture, 1 when the upper field was first and 2 when it was the lower one.
Nothing is smoothed over: what moves has combs at its edges, and who does not
want them takes every second row of a plane.

The last argument of `vid_reader` is how many threads may decode; `vid_open`
allows one a processor. The frames are the same whatever it is.

### Codecs

Each codec is a module of its own. `vid_open` knows all the package has; a
program that wants fewer lists them itself, and links only those:

```nurl
$ `deps/video/src/reader.nu`
$ `deps/video/src/mjpeg.nu`

@ open_mjpeg s path → !VidReader VideoErr {
    : ~ VidCodecs c ( vid_codecs_new )
    ( vid_codecs_add c ( vid_mjpeg_codec ) )
    : %VidSource src \ ( vid_source_file path )
    ^ ( vid_reader src c 1 )
}
```

| | |
| --- | --- |
| `vid_mjpeg_codec` | `src/mjpeg.nu` |
| `vid_h264_codec` | `src/h264.nu` |

Patents on H.264 may be in force in some countries. A program that lists its
codecs without `vid_h264_codec` contains nothing of the decoder, and one that
does not import `film.nu` or `h264_enc.nu` nothing of the encoder.

A new codec implements `VidDecoder` and `VidCodec` (`src/decode.nu`), a new
container `VidDemuxer` (`src/demux.nu`); neither knows the other.

### Packets

A demuxer can be used without a decoder: sound, a codec the package has no
decoder for, or a look at what is in a file.

```nurl
$ `deps/video/src/probe.nu`

@ sound_bytes s path → !i VideoErr {
    : ~ % VidDemuxer d \ ( vid_demux_open \ ( vid_source_file path ) )
    : ~ i k 0
    ~ & < k ( vid_demux_streams d ) ?? . ( vid_demux_info d k ) kind { VidIsAudio → F _ → T } { = k + k 1 }
    ? == k ( vid_demux_streams d ) { ^ @ !i VideoErr { T 0 } } {}
    : ~ i n 0
    ~ T {
        ?? \ ( vid_demux_next d k ) {
            F → { ^ @ !i VideoErr { T n } }
            T p → {
                : ( Vec u ) data \ ( vid_demux_read d p )
                = n + n ( vec_len [u] data )
            }
        }
    }
    ^ @ !i VideoErr { T n }
}
```

Every stream has a cursor of its own. A packet carries its size, times and
key flag, and is read only when asked for. PCM comes as it is stored;
`vid_demux_info` gives rate, channels, bits and the decoder's setup bytes.

## Frames as files

```text
( vid_extract path fps outdir verbose )   → !i String   frames kept
( vid_extract_count path count maxside outdir fallback_fps verbose )
                                          → !i String   frames kept
( vid_duration_s path )                   → f        seconds, -1.0 unknown
( vid_is_video path )                     → b        the extension is a video's
( vid_frames_dir path )                   → String   <dir>/<stem>_frames
( vid_avi_open path )                     → !VidAvi String
( vid_avi_fps_num v ) / ( vid_avi_fps_den v )   → i   the declared frame rate
( vid_avi_vstream v )                     → i        the video stream's index
( vid_avi_movi_off v ) / ( vid_avi_movi_end v ) → i  the first movi payload
( vid_avi_extract v outdir stride )       → !i String
```

`vid_extract` creates `outdir`, removes exactly the frames a previous
extraction left there (six digits + `.jpg`/`.png`, nothing else), and keeps
every `round(rate / fps)`-th frame of an MJPEG AVI, each JPEG as it was
recorded, or of any other video the frame on screen every `1 / fps` seconds.
`vid_extract_count` writes frames spread over the whole video, the
long side at most `maxside`.

## Writing a film

```nurl
$ `deps/video/src/film.nu`

// `shade k` makes picture k, `hear k` the sound that goes with it.
@ film s path i w i h i n ( @ Image i ) shade ( @ ( Vec f ) i ) hear → !i VideoErr {
    : ~ VidFilmHow how ( vid_film_how )
    = . how crf 20.0
    = . how rate 48000
    : ~ VidFilm f \ ( vid_film path w h 24 1 how )
    : ~ i k 0
    ~ < k n {
        \ ( vid_film_image f ( shade k ) )
        \ ( vid_film_sound f ( hear k ) )
        = k + k 1
    }
    ^ ( vid_film_finish f )
}
```

| Call | |
| --- | --- |
| `( vid_film path w h num den how )` → `!VidFilm VideoErr` | begin a film of `num / den` pictures a second, `.mp4`, `.m4v` or `.mov` |
| `( vid_film_image f image )` → `!v VideoErr` | one more picture: grey, RGB or RGBA (whose alpha is not looked at) |
| `( vid_film_planes f samples )` → `!v VideoErr` | …as 4:2:0 samples of BT.709 in the limited range: Y, Cb, Cr, without gaps |
| `( vid_film_sound f samples )` → `!v VideoErr` | more sound, a `( Vec f )` from -1 to 1, the channels' samples by turns; as it comes or all at once |
| `( vid_film_finish f )` → `!i VideoErr` | complete the file; how many pictures it has |
| `( vid_film_how )` → `VidFilmHow` | the settings to begin with |

| `VidFilmHow` | | |
| --- | --- | --- |
| `crf` | 21.0 | constant quality, 1 to 51: lower is better and larger. The numbers mean about what x264's do |
| `threads` | 0 | how many may run at once; 0: one for each processor |
| `keyint` | 0 | pictures from one that decoding can begin at to the next, 250 at most; 0: ten seconds of them |
| `rate`, `channels` | 0, 2 | of the sound: 32000, 44100 or 48000 samples a second, 1 or 2 channels; rate 0 is a silent film |
| `kbps` | 0 | of the sound, 32 to 160 for each channel; 0: 96 for each |

- **The stream** is H.264, High profile, 8 bits, 4:2:0, progressive, which
  browsers, phones and televisions play. BT.709 in the limited range is said in
  the stream and in the file. With chroma of half the size a picture has an
  even number of rows and columns: the last one of an odd size is there twice.
- **The tables lie in front** (`moov` before `mdat`), so that a player on the
  network begins at once, and pictures and sound lie side by side, half a second
  of each by turns, however they were given.
- **Memory does not grow with the film**, but for a few dozen bytes a picture. The
  encoder looks 36 pictures ahead and has some more in work: about 1 GB for
  1920 × 1080 on 12 threads. What is coded waits in a file beside the film, so the
  disk holds the film twice while it is finished.
- **The same pictures give the same file**, whatever the number of threads.
- **Dark, even places** get finer quantisers than the rest: in a sky at night
  a step of one level is seen.
- The file has its name only once it is finished. Until then it is in a
  directory of its own beside its place, `video.part.` and six letters, which a
  writer that is dropped before removes.

`h264_enc.nu` is the encoder without a container: `h264_encoder`, `h264_push`,
`h264_packet` and `h264_end` turn pictures into NAL units.

What the encoder does: pictures that refer to nothing where the scene changes,
P and B pictures in pyramids of up to four, chosen by what they leave to be
coded; three references, weighted where the picture fades; blocks of 16 to 8
samples a side to a quarter of a sample; 4 × 4 and 8 × 8 transforms; the choice
among them by squared error and bits; levels chosen by the same measure;
quantisers by how busy a block is and by how much later pictures take from it.
It does not cut blocks smaller than 8 × 8, code interlaced pictures, or keep to a
bit rate.

## Writing Motion JPEG

```nurl
$ `deps/video/src/writer.nu`

@ write_all ( Vec Image ) pictures s path → !i VideoErr {
    : Image first ( vec_at [Image] pictures 0 )
    : ~ VidWriter w \ ( vid_writer path . first width . first height 25 1 90 )
    : ~ i k 0
    ~ < k ( vec_len [Image] pictures ) {
        \ ( vid_write w ( vec_at [Image] pictures k ) )
        = k + k 1
    }
    ^ ( vid_writer_finish w )
}
```

| Call | |
| --- | --- |
| `( vid_writer path w h num den quality )` → `!VidWriter VideoErr` | begin a video of `num / den` pictures a second, JPEGs of this quality (1 to 100); `.avi`, `.mp4`, `.m4v` or `.mov` |
| `( vid_write w image )` | one more picture |
| `( vid_write_at w slot image )` | …shown from `slot` on, counted in pictures; the one before stays until then |
| `( vid_write_jpeg w bytes )` | …that is a JPEG already |
| `( vid_writer_like path stream w h quality )`, `( vid_write_frame w frame image )` | pictures that are shown when the frames of another video are: exactly in MP4, at its average rate in AVI |
| `( vid_writer_finish w )` → `!i VideoErr` | complete the file; how many pictures it has |

Every picture stands alone. VLC, mpv and ffmpeg play it in all three
containers; browsers do not. The file has its name only once it is finished, as
a film has. An AVI file ends at 4 GB, an MP4 does not.

## Damaged and hostile files

Every size, count and offset in a file is checked before it is used, and
nothing is allocated for bytes that are not there. `tests/fuzz.nu` damages
files with knowledge of their structure and runs under AddressSanitizer,
UndefinedBehaviorSanitizer and LeakSanitizer.

## Tests

```
./tests/video_test.sh
```

The 206 conformance streams the ITU publishes for H.264.1 are checked with
`H264_CONFORMANCE=<dir>` (`tests/h264_official.py`): the 178 of them that are
in scope decode to the published samples, the others are refused. Streams that
x264 codes with random settings are held against ffmpeg's decode, and so are
interlaced ones that `tests/h264_fields.py` writes bit by bit, with pictures of
one field, of a frame and of macroblock pairs in any order.

Films made at random (`tests/encode.nu`) are decoded by ffmpeg and by this
package, and both have to give the samples the encoder expected; films made of
images and a WAV (`tests/film_check.py`) are asked for their times, colours and
sound, to the sample.

Other fixtures are made on the spot (`tests/make_avi.py`, and ffmpeg where it is
installed). Packets are compared with ffprobe's, byte for byte, and every way
to pick frames with a full decode. `tests/make_mp4.py` and `tests/make_mkv.py`
put files together at random and hold the packets against the list each was
made from.
