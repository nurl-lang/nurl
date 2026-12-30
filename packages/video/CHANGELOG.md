# Changelog

## [0.8.3] — 2026-12-30

Requires NURL 0.106.0.

### Fixed

- Films whose pictures stand for hours have right times: the ticks of a picture could leave the file's 32 bits.
- `video join --fps` takes `29.97`, `23.976` and other decimals; it cut them to the whole number before the point.
- A film says at least level 3.1, which allows the vectors the encoder uses.

## [0.8.2] — 2026-12-30

Requires NURL 0.106.0. Depends on `audio` 0.9.3.

### Added

- Films: `vid_film`, `vid_film_image`, `vid_film_planes`, `vid_film_sound` and `vid_film_finish` write H.264 and AAC in MP4, picture by picture and sound as it comes. Constant quality (`crf`), as many threads as wanted with the same bytes at any number, BT.709 said in the stream and the file, the tables in front.
- The H.264 encoder behind it as a module of its own (`src/h264_enc.nu`): High profile, arithmetic coding, both transforms, I, P and B pictures in pyramids, three references, weights for fades, levels and ways of coding chosen by error and bits, quantisers by what is in a block and by what later pictures take from it, finer ones where it is dark and even.
- `video join` with `--crf`, `--audio sound.wav` and `--kbps`: images as an H.264 film with sound. `--fps` may then be a fraction, `24000/1001`.

## [0.8.1] — 2026-12-28

Requires NURL 0.106.0.

### Fixed

- The last pictures of an MP4 edit are handed out where they are shown earlier than they are decoded (negative composition offsets, as in CMAF files). The reader ended the edit at the first sample decoded at or after its end; a picture that an edit holds could be missing altogether.
- A fragmented MP4 whose next fragment cannot be read, on a disk or a network that fails, gives the error and can be read on later. It looked like the end of the video.

## [0.8.0] — 2026-12-25

Requires NURL 0.106.0.

### Added

- Interlaced H.264: pictures of one field, frames of macroblock pairs (MBAFF), and both in one stream, bit-exact with the 73 interlaced ones of the ITU's conformance streams. A frame holds both fields, woven together.
- `fields` of a `VidFrame`: whether it is one picture or two fields, and which of them comes first.
- A file that keeps the two fields of a frame in packets of their own, as some programs copy recordings, gives whole frames, and is sought by either field's time.

### Changed

- For those who write a decoder: `VidDecoder` has `vid_decode_part`, which says of the packet fed last whether it was half a frame, and `vid_decode_begins` may ask for the packet behind the one it is asked about.

## [0.7.0] — 2026-12-25

Requires NURL 0.106.0 (vectors of 8- and 16-bit lanes in `stdlib/core/slice.nu`).

### Added

- H.264, in pure NURL: Constrained Baseline, Main and High profile, progressive, 8 bits a sample, 4:2:0 or grey, bit-exact with the ITU's conformance streams. Anything else in H.264 is refused by name. The decoder is a module of its own (`src/h264.nu`, `vid_h264_codec`); a program that lists its codecs can leave it out.
- Pictures are decoded by several threads, as many as `vid_reader` is told, with the same frames at any number.

### Changed

- `vid_extract`, `vid_extract_count` and `video frames` read H.264 in AVI, MP4, MOV and Matroska themselves; ffmpeg is asked only for what the package cannot decode.

## [0.6.1] — 2026-12-24

### Fixed

- `packets` of an MP4 whose edit list shows several parts is 0, not known: it was the number of samples stored, though parts may leave some out and show others twice.

## [0.6.0] — 2026-12-24

### Added

- `vid_writer`, `vid_write`, `vid_write_at`, `vid_write_jpeg` and `vid_writer_finish`: pictures into a video file, Motion JPEG in AVI, MP4 or MOV, one by one. A picture can stay for several others. `vid_writer_like` and `vid_write_frame` keep the times of another video's frames. The file has its name only once it is whole.
- `video join <dir | images...> --out clip.mp4 --fps 10`: images as a video. Baseline JPEGs go in as they are.

### Changed

- Where the file itself cannot be read to its end, as on a failing disk, `vid_next` gives the frames there were and then an error; it said that the video was over. Damage in a video does not end it, as before.

## [0.5.0] — 2026-12-24

### Added

- MP4 and MOV files: sample tables read by the page, whole or fragmented, edit lists with pauses, repeats and held pictures, rotation and mirror from the header, constant and compact sizes, 64-bit offsets. A seek goes through the runs of the tables, not through the samples. A packet an edit list does not show is marked `hidden`, one after a jump `cut`.
- Matroska and WebM files: lacing in all three ways, header stripping, clusters and segments of unknown size, codec delay, invisible frames, rotation, and the Cues for seeking.
- `vid_rate r num den`: only the frames on screen every `den / num` seconds.
- `VidDemuxer` has `vid_demux_index`, for a container that carries an index of its own, and `vid_demux_setup`, for one put together from parts that were coded with different setups: a packet's `setup` says which is its own.
- `video probe` names the container of any file it can read.

### Changed

- `vid_extract` reads Motion JPEG in MP4, MOV and Matroska itself, upright. It gives the frame on screen every `1 / fps` seconds and no frame twice.
- `VidDecoder` asks more of a codec: `vid_decode_begins` says whether decoding can begin with a packet the file marks as key, `vid_decode_setup` takes the setup of the packets that follow, `vid_decode_next` can answer with an error for a picture that nothing came of, and `vid_decode_reset` can keep the frames not taken yet.
- With a decoder that has threads a selection of frames is decoded ahead.
- `vid_trouble` tells what is wrong up to the last frame handed out, the first by its place in the video.
- When a file goes to ffmpeg, the progress line and the error say why.
- A damaged stretch of a file does not end the video: reading goes on behind it.

### Fixed

- What a selection takes grows with the video, not with how many frames are asked for, also where a long stretch does not decode or the file says that a frame stays for years.
- Pictures stored after a key frame and shown before it are decoded when reading goes straight on over that key frame.
- The list of places a seek starts from (`sparse.nu`) stays evenly spaced; the beginning of a video of many hours was hardly in it.
- An AVI whose index cannot be read still gives the streams that do without it.

## [0.4.0] — 2026-12-23

Requires NURL 0.106.0 (`stdlib/std/front.nu`) and image 0.8.

### Added

- Frames in memory. `vid_open` gives a `VidReader`; `vid_next` hands out frames in the order they are shown, `vid_seek` goes to a time, `vid_at` and `vid_spread` give only the frames on screen at given times or N spread over the whole video. A `VidFrame` is a shared, read-only view of its planes with an exact timestamp, rotation and colour; `vid_frame_image` makes it an upright RGB picture, `vid_frame_luma` its brightness at any size.
- The layers under it, for other containers and codecs to plug into: `VidSource`, `VidDemuxer`, `VidDecoder` and `VidCodec`. A program can list the codecs it wants and links only those.
- AVI: sound streams, files past the first gigabyte (`AVIX`), `rec ` lists, files cut short or still being written.
- `video probe` says what is in a file: every stream with its codec, size, rotation and length.

### Changed

- `vid_extract_count` picks its frames from an MJPEG AVI itself, scaled to `maxside`; it fell back to a fixed rate.
- An AVI that holds another codec is refused by name before ffmpeg is tried.
- Depends on image for JPEG decoding.

## [0.3.0] — 2026-11-22

### Added

- `vid_extract_count path count maxside outdir fallback_fps verbose`: about
  `count` frames spread evenly over the whole video, for callers that want
  coverage rather than a frame rate (two frames a second of a ten-minute walk
  is 1200 frames, and a cap on that keeps the opening). The duration is cut
  into `count` equal bins and the first frame of each bin is kept (an ffmpeg
  `select` filter, `-vsync vfr`), so one frame every 25 s works as well as ten
  a second and no frame is ever repeated: a clip with fewer frames than bins,
  or a variable-frame-rate stream, gives each of its frames once. It decodes
  the first moving video stream (`-map 0:V:0`, never an attached cover
  picture). The long side is optionally scaled down to `maxside`. An MJPEG AVI,
  or a video whose duration cannot be told, falls back to `vid_extract`.
- `vid_duration_s path`: the length in seconds per ffprobe — the first moving
  video stream's own duration (a container's can be a longer audio track's),
  else the container's — -1.0 when unknown.

## [0.2.6] — 2026-11-11

### Changed

- README: the table of library functions is marked as text; it is a
  summary of signatures, not a NURL program. No code changed; the
  registry's 0.2.5 carried the older README.

## [0.2.5] — 2026-10-14

Requires NURL 0.73.0 (grammar v2.9 `raw`, `slice_window`, `file_is_open`).

### Changed

- An opened AVI keeps its state in a `Locked` (stdlib/std/thread.nu) instead of an `Arc` changed through a raw pointer, and its file is a `File` the state owns from the start (no zeroed placeholder). No function is `unsafe` any more.
- 11 fewer functions are `unsafe` than in 0.2.4 (0 left).

## [0.2.4] — 2026-10-12

Requires NURL 0.73.0, in which a standard-library handle holds its
state in a `( Shared T )` (stdlib/core/rcbox.nu): a zero handle is the
cast `# File # s 0`, no longer the literal `@ File { # s 0 }`. The
published 0.2.3 does not compile under it.

### Changed

- The zero `File` handle this package keeps until one
  is made is built with the cast. No change in behaviour.

## [0.2.3] — 2026-10-11

Requires NURL 0.73.0, which allows `mem_forget`, `mem_take` and the
`rcbox` primitives only in `unsafe` code and reads a null library-handle
literal as raw memory. The published 0.2.2 does not compile under it.

### Changed

- `VidAvi` keeps its state in an `Arc` (stdlib/std/arc.nu) instead of an
  `rcbox`. The share and drop hooks are ordinary safe functions — the Arc
  does the counting — and so are the constructors that build one from a
  whole value; every copy is still the same state, and its last owner
  releases it.
- One fewer function is `unsafe` than in 0.2.2.
- Its `--version` (or the version it reports) is read from `nurl.toml`
  with `( pkg_version )` instead of being written by hand, so it can no
  longer drift from the manifest.

## [0.2.2] — 2026-10-09

Requires NURL 0.72.0, which draws the raw-memory boundary at every call:
only an `unsafe` function may call one taking or handing back a raw
pointer (`*T`), build a library handle (a `Slice`, a `Vec`, …) field by
field, or call a C primitive that reads as far as its caller says. The
published 0.2.1 does not compile under 0.72.0. Bytes of a string are
read through a bounds-checked `Slice` of it (`slice_of_str`,
`slice_byte`), where `nurl_str_at` trusted the length its caller passed.
No change in behaviour.

## [0.2.1] — 2026-10-07

Requires NURL 0.71.0, whose ownership rules are on by default: the
functions that work with raw pointers are declared `unsafe`, and values
are read before they move rather than after. The published 0.2.0 does
not compile under 0.71.0.

## [0.2.0] — 2026-10-03

Nothing is released by hand any more.

- `VidAvi` is a handle over the opened AVI instead of a struct the caller
  had to `vid_avi_close`: every copy is the same open file, and the last
  owner closes it, as `vid_avi_close` did (which stays as an optional early
  release). `vid_avi_open` builds the handle first, so its error paths
  close the file by letting go of it. The stream metadata is read through
  `vid_avi_fps_num`, `vid_avi_fps_den`, `vid_avi_vstream`,
  `vid_avi_movi_off` and `vid_avi_movi_end` instead of struct fields.
- Every `string_free` / `vec_free` / `output_free` in the library and the
  CLI is gone; the compiler drops them.

## 0.1.0 — 2026-07-28

Extracted from `lingbot-map` 0.7.0, where it was `src/video.nu`; the
history of the code before this point is that package's.

- MJPEG-AVI frame extraction in pure NURL: RIFF walk for fps / stream /
  movi, `NNdc` chunks written as numbered JPEGs.
- ffmpeg fallback for every other container, with an actionable error
  when ffmpeg is absent.
- fps sampling (`round(src_fps/target)`, floor 1); re-extraction removes
  exactly the frames a previous run wrote before writing its own.
- CLI: `video frames <file> [--fps n] [--out dir] [--quiet]`,
  `video probe <file.avi>`, and `video <file.avi>` as shorthand.
