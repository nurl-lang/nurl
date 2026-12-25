# Changelog

## [0.14.2] — 2026-12-25

### Changed

- Requires video 0.8, which also decodes interlaced H.264, as camcorders and television have it.

## [0.14.1] — 2026-12-25

### Changed

- Requires video 0.7, which decodes H.264: a phone's video is read without ffmpeg.

## [0.14.0] — 2026-12-24

### Changed

- A video's frames come straight out of the decoder, one at a time: Motion JPEG in MP4, MOV, Matroska and AVI needs no ffmpeg and leaves no files. For any other codec, and for a video of which nothing can be decoded here, ffmpeg writes them to `<video>_frames/`. What is damaged in a video is said, and the rest is used.
- With `--max-views` the sharpest of three candidates is found on the decoded brightness, and only that one becomes a picture.
- Requires recon-kit 0.2.

## [0.13.4] — 2026-12-24

### Changed

- Requires video 0.6. No code changed in this package.

## [0.13.3] — 2026-12-24

### Changed

- Requires video 0.5: `--video` reads Motion JPEG in MP4, MOV and Matroska without ffmpeg.

## [0.13.2] — 2026-12-23

Requires NURL 0.106.0.

### Changed

- Requires video 0.4 and image 0.8: frames and photos load about eight times as fast, and `--max-views` spreads the views over an MJPEG AVI as it does over any other video.

## [0.13.1] — 2026-12-07

### Changed

- Requires gpu 0.19 and gpukit 0.13 (a CUDA graph capture no longer
  nests inside an open stream capture). No code changed in this package.

## [0.13.0] — 2026-11-23

### Fixed

- **The camera poses were applied inverted.** The pose encoding decodes to
  camera→world (upstream corrected its docstrings to say so); the port read it as
  world→camera and inverted it, so every frame was rotated the wrong way round its
  own camera. A walk straight ahead hid it; a camera turning in place gave a fan of
  rotated copies of the room, and the courthouse's facades tangled. The test
  oracles had the same misreading (which is why they agreed) and now invert the pose
  before the reference's unprojection, as `demo.py` does. The README's picture is
  re-rendered from the courthouse example with the fix.

### Added

- `lingbot-map serve`: the recon-kit web service — upload a video or photos from a
  browser or a phone, jobs queue on disk and run one at a time, the cloud opens in
  the viewer or downloads, and a region of it becomes a 3-D object (`.glb`). The
  page shows this model's options: frames spread over the capture, input size
  (auto), confidence threshold, pixel stride, voxel fusion.
- `lingbot-map mesh <scene> -o object.glb [--box ...] [--res N]`, and `--scene FILE`
  to keep every frame's camera, depth, confident pixels and colours for it.
- `--max-views N`: N frames spread over the whole capture, the sharpest of each run,
  in order; a video is sampled across its length with three candidates per frame.
- `--image-size auto`: the largest input size that fits the device's free memory (a
  portrait video at 518 wants ~19 GB of KV cache).
- `--voxel M|auto`: fuse the cloud on a grid, one averaged point per cell.
- `-o` as a short `--out`.
- In the service: sharing (a read-only link without the sign-in), and limits that
  keep a cloud — confidence threshold 1.0–10 (10 keeps an eighth of the courthouse,
  20 almost nothing), pixel stride 1–4. `tests/app_test.sh` checks the options
  line and the limits.

## [0.12.3] — 2026-10-21

### Fixed

- Requires gpukit 0.11.13 (gpu 0.17.7): loading the checkpoint uploads tensor bytes
  straight from the mapped file, which the borrow checker refused as a write to an Arc's
  payload until gpu declared its upload path read-only. Compiles again.

## [0.12.2] — 2026-10-21

### Fixed

- Installable as a dependency: the sources in `src/` imported their siblings as
  `src/<name>.nu`, which resolves only with the package root as the working
  directory, not under a consumer's `deps/lingbot-map/`. They are written relative to
  the importing file (`<name>.nu`) now, which resolves in both layouts.

## [0.12.1] — 2026-10-15

- No `unsafe` left. The 2-D and 3-D RoPE kernels moved into gpukit 0.11.4 as `gkd_rope2d` / `gkd_rope3d`, with the same source and the same checks. The device-block check's output is byte-identical.

## [0.12.0] — 2026-10-14

Requires NURL 0.73.0 with h268 closed, and gpukit 0.11.

### Fixed

- The parsed options held the model path, the output path, the viewer
  page and the listen address as views of strings the parser freed on
  its way out (`nurl_argv` hands back an owned copy): every later read
  of `--model`, `--out`, `--page` or `--host` read freed memory. The
  options own them now.

### Changed

- 2 `unsafe` functions left (66 in 0.11.2): the two RoPE kernel
  launches. The host reference code — LayerNorm, attention, the
  transformer block, the camera geometry, 2-D and 3-D RoPE, bicubic
  resampling, patch embedding — takes `( Slice f )` / `( Slice i )`
  views instead of raw pointers, scratch buffers are typed `Vec`s
  carved into windows, and an absent optional input (qk-norm, RoPE) is
  an empty slice rather than a null pointer. Outputs are bit-identical
  to 0.11.2 on every deterministic check.
- An `Lw` checkpoint is the shared mapping (`Pt`) beside its first
  failure in a `Locked`, where it was an `Arc` changed through
  `arc_ptr`. `lw_error` returns a `String`; `lw_f32_ptr` is
  `lw_f32_bytes`, a checked view of the tensor's bytes, uploaded with
  gpukit's `gk_dbuf_upload_bytes`; the converting read fills a slice
  (`pt_read_f64_into`).
- `pp_data` returns the frame's pixels as a `( Slice f )`.

## [0.11.2] — 2026-10-14

Requires NURL 0.73.0 (grammar v2.9 `raw`, `slice_window`, `file_is_open`).

### Changed

- The 2-D / 3-D RoPE kernels check their position buffers' dtype and length and skip a position past the cos/sin tables instead of reading beyond them. Needs gpukit 0.10.2.
- 2 more functions are `unsafe`/`raw` than in 0.11.1 (100 now): where they launch kernels of their own, the trust is now written down.
- Requires torchpt 0.4 (`pt_tensor_ptr` and `pt_read_f64` are `raw` there; the loaders that call them were already `unsafe`).

## [0.11.1] — 2026-10-12

### Changed

- `tests/aggcheck.nu` keeps its tap list in a `Vec` instead of a raw
  allocation it never released.

## [0.11.0] — 2026-10-11

Requires NURL 0.73.0, which allows `mem_forget`, `mem_take` and the
`rcbox` primitives only in `unsafe` code and reads a null library-handle
literal as raw memory. The published 0.10.2 does not compile under it.

### Changed

- `Lw` keeps its state in an `Arc` (stdlib/std/arc.nu) instead of an
  `rcbox`. The share and drop hooks are ordinary safe functions — the Arc
  does the counting — and so are the constructors that build one from a
  whole value; every copy is still the same state, and its last owner
  releases it.
- 2 fewer functions are `unsafe` than in 0.10.2.
- Its `--version` (or the version it reports) is read from `nurl.toml`
  with `( pkg_version )` instead of being written by hand, so it can no
  longer drift from the manifest.
- Requires torchpt 0.3 and gpukit 0.10.

### Removed

- `lw_none`: an `Lw` is always an open checkpoint.

## [0.10.2] — 2026-10-09

Requires NURL 0.72.0, which draws the raw-memory boundary at every call:
only an `unsafe` function may call one taking or handing back a raw
pointer (`*T`), build a library handle (a `Slice`, a `Vec`, …) field by
field, or call a C primitive that reads as far as its caller says. The
published 0.10.1 does not compile under 0.72.0. The functions that do
are declared `unsafe`. Bytes of a string are read through a
bounds-checked `Slice` of it (`slice_of_str`, `slice_byte`), where
`nurl_str_at` trusted the length its caller passed. No change in
behaviour.

## [0.10.1] — 2026-10-07

Requires NURL 0.71.0, whose ownership rules are on by default: the
functions that work with raw pointers are declared `unsafe`, and values
are read before they move rather than after. The published 0.10.0 does
not compile under 0.71.0.

## [0.10.0] — 2026-10-03

Requires NURL 0.69.0, gpukit ^0.9, torchpt ^0.2 and ply ^0.3.
The command line is unchanged; the library API changed incompatibly.

### Changed (API)

**Nothing is released by hand.**

- The checkpoint is an `Lw` handle instead of a `*Lw` pointer:
  `lw_open s → !*Lw String` → `lw_open s → !Lw String`, and every `lw_*`
  accessor takes `Lw` by value. Every copy is the same mapping and its last
  owner unmaps it; `lw_close` is now an optional early release (`sink Lw`)
  and `lw_none` is the empty slot.
- A preprocessed frame is a plain `Frame` value: `pp_load → !*Frame String`
  → `!Frame String`; `pp_width`/`pp_height`/`pp_data` take `Frame`.
  `pp_free` is removed.
- Every function that took `* GpuKit` takes gpukit 0.9's `GpuKit` handle
  (`ag_load`, `ag_forward_one`, `ch_load`, `ch_forward`, `dn_load`,
  `dn_forward`, `dp_load`, `dp_forward`, `lm_ws_new`, `lm_kv_new`,
  `lm_block_forward`, `lm_rope2d`/`lm_rope3d`, `lmw_upload`, `lmw_block`, …).
- The models' value structs (`Agg`, `Dino`, `CamHead`, `ChWs`, `Dpt`,
  `LmBlk`, `LmWs`, `LmKv`) hold device buffers that release themselves, so
  `ag_free`, `dn_free`, `ch_free`, `ch_ws_free`, `dp_free`, `lm_blk_free`,
  `lm_ws_free` and `lm_kv_free` are removed. Drop the calls.

### Fixed

- Every host scratch block (geometry, resampler, PLY emitter, CLI
  per-frame buffers) is a Vec, so no early-return path can leak one.

## 0.9.9

Frame lists are compacted with `vec_replace` and trimmed with `vec_truncate` under NURL 0.67.0's element-dropping containers (#1143).

## 0.9.8

`--version` reported 0.9.6 while the manifest said 0.9.7.

The string is a literal in the source and nothing derives it from `nurl.toml`,
so the bump to 0.9.7 moved one and not the other. A published version cannot be
replaced, only superseded — which is what this is.

## 0.9.7

`ag_free`, `ch_free`, `ch_ws_free`, `dn_free`, `dp_free`, `lm_blk_free` and 5 more now take a **`sink`** parameter.

The compiler-ownership hardening in toolchain 0.65.0 (#1107) reached these
signatures: a free function must consume the handle it releases, so the
checker can prove the caller cannot use it again. The change landed in the
monorepo at the time and this package was never republished, so the registry
has been serving 0.9.6 with different source ever since. That is what this
release closes.

For a caller the effect is the ownership rule, not the call: the value is
gone after the free, and using it again is now a compile error instead of a
use-after-free. Code that already treated it that way needs no edit.

## 0.9.6

**Do not use 0.9.5.** It shipped the pin change below with a stale
`--version` literal — the binary announced `0.9.4`, a version whose
contents it does not have. A published version can be yanked but never
replaced, so the correction is this release: identical content, and
`--version` prints `0.9.6`.

## 0.9.5

Dependency requirements now pin the **major**, matching the rest of the
registry packages:

- `torchpt` `^0.1` → `^0`
- `hub` `^0.1` → `^0`
- `gpukit` `^0.6.2` → `^0`
- `image` `^0.6` → `^0`
- `ply` `^0.2` → `^0`
- `video` `^0.1` → `^0`

A minor release of a dependency is picked up on the next install now,
instead of stranding this package on the minor its requirement happened
to name. That was not hypothetical here: a registry install
resolved `gpukit` to a 0.6 series while the monorepo builds this package
against 0.7 — two different builds of the same commit.

No source change.

## 0.9.4

- Requires `http ^0` instead of `^0.3`. http has been 0.4.0 since #1014
  and 0.4.0 is what this package is built and tested against in the
  repo, but the manifest still asked for `^0.3` — so an install from the
  registry resolved http 0.3.2 and compiled against different code than
  anything here was tested on. `nurlpkg publish` refuses on exactly that
  mismatch, which is how it surfaced. The caret sits on the major so a
  0.x minor release of http cannot silently re-open the same gap in
  every consumer.
- `--version` reports the manifest version.

## 0.9.3 — 2026-08-16

- `--version` printed `0.9.1`. The literal is hand-written and nothing
  derived it from the manifest, so it had drifted; 0.9.2 shipped
  announcing the wrong number and a published version can be yanked,
  never replaced. Fixed, and the CI gate that compares the two now
  covers this spelling as well as the `cli_new` one.

## 0.9.2 — 2026-08-16

- **The package could not be built by any toolchain.** Two `?`
  statements carried a stray fourth block (`? okp {} { … } {}`), which
  the n-ary arity check has rejected as a hard error since the compiler
  made that trap fatal — so `nurlpkg install lingbot-map` failed at
  `src/aggregator.nu` and had done since 0.9.1 was published. The stray
  blocks are gone. Found by installing every registry package against a
  fresh toolchain; the third site in the same file was a compiler false
  positive (a ternary ending a loop condition) and is fixed there.

## 0.9.0 — 2026-07-29

- Viewer: `--host`/`--addr` (bind address, default 127.0.0.1) and
  `--tls` (self-signed HTTPS) on both `lingbot-map view` and `--view`,
  riding on ply 0.2.0.

## 0.8.0

**The PLY writer, the viewer and the video extractor are their own
packages.** `src/video.nu` is now the `video` package (MJPEG-AVI frame
extraction in pure NURL, ffmpeg fallback), and the PLY section of
`src/main.nu` plus `src/viewer.nu` / `views/viewer.html` are now the
`ply` package (streaming writer with the patched vertex count, the
embedded WebGL viewer, `vw_serve`). Both were general-purpose code that
had nothing lingbot-shaped in them; they now version and improve on
their own, and this package consumes them as ordinary dependencies.

Behaviour is unchanged — same flags, same output bytes, same viewer —
with one visible exception: the viewer page's title is now "ply viewer"
rather than "lingbot-map viewer" (the HUD names the cloud being shown,
as before). The PLY comment line still says `lingbot-map, pure NURL`.

## 0.7.0

**A run that cannot fit says so, with the numbers.** A phone video is
portrait, a portrait frame crops to 518x518 = 1375 tokens against a
landscape frame's 783, and past the 72-frame window the KV caches want
~1.75x the memory — on a 24 GB card, 111 portrait frames need 19.0 GB of
cache with ~18.7 GB free once the checkpoint is resident. Through 0.6.0
that failed as three bare lines:

    lingbot-map: aggregator failed
    lingbot-map: camera head failed
    lingbot-map: depth head failed

— the first because a device allocation failed without saying so, the
other two because the stage messages printed even for stages that were
skipped. Now the run is costed BEFORE the first allocation:

    lingbot-map: this run does not fit on the device.
      frames        111 of 518x518 = 1375 tokens each
      caches need   19.0 GB
      device free   18.7 GB of 23.5 GB
    Ways to fit:
      --image-size 392   fewer tokens per frame (392 = 28 patches)
      --stride 2         half the frames
      --max-frames N     reconstruct a shorter stretch

**`--image-size N`** (and the reference's `--image_size`) is the real
resolution lever: the input width, a multiple of 14, default 518.
Smaller means fewer tokens and a smaller cache — 392 fits the same 111
portrait frames on the same card, and completes them in 41 s. The model
handles the size at runtime through the position-grid resample; notably
the reference's own `--image_size` flag cannot actually do this (a
GCTStream built at another size rejects the checkpoint — pos_embed 1370
vs 785 rows), so the comparison harness drives the reference the only
way that works: build at 518, preprocess at the requested size.

Verified against the reference at 392 on portrait frames: median
5.9e-4, point counts within 0.04%, VERDICT match.

Stage messages now name only the stage that actually failed. Needs
gpukit 0.6.2 (`gk_mem_free`/`gk_mem_total`, backed by `cuMemGetInfo` on
CUDA and /proc/meminfo on the CPU backends — gpu 0.11.1). The preproc
oracle now includes a portrait frame, which the crop path had never been
tested with.

## 0.6.0

**Video input.** Shoot a video, hand the file over:

    lingbot-map --view walk.mp4
    lingbot-map --fps 5 walk.avi

Frames are extracted into `<video>_frames/` next to the file — the same
place `demo.py` leaves them — and then the ordinary pipeline runs, so
`--max-frames`, `--stride` and everything else apply to a video
unchanged. `--fps` (default 10) samples the stream by its own frame
rate: every `round(src_fps / fps)`-th frame, the arithmetic `demo.py`
uses.

Two decode paths, deliberately:

- **MJPEG in AVI is parsed by lingbot-map itself, in pure NURL.** An AVI
  is a RIFF tree and an MJPEG chunk is a complete JPEG, which
  `packages/image` already decodes — extraction is a container walk, not
  a codec. Cameras, OBS and ffmpeg can all record MJPEG.
- **Everything else** (H.264, HEVC, VP9, ...) delegates to `ffmpeg` when
  it is on PATH — a from-scratch H.264 decoder is not this package's
  fight, and the reference makes the same call by shelling out to
  OpenCV. Without ffmpeg the error says exactly what to install or how
  to record instead.

Re-extraction replaces the previous frames rather than mixing with them,
so a shorter run cannot inherit a longer one's tail. Verified end to
end: the reference run on the same extracted JPEGs agrees with the
port's video-input cloud at median 2.9e-4 (VERDICT match) — the video
path adds nothing beyond the JPEG encode itself. Suite step 22 builds an
MJPEG AVI from scratch (`tests/make_avi.py`, Pillow + struct, no
ffmpeg) and checks the fps stride, the files and the replacement
behaviour, with no checkpoint and no GPU.

## 0.5.0

**The reconstruction holds together now.** Through 0.4.x each frame's
cloud was correct on its own and the frames were placed slightly wrong
relative to each other, compounding down the sequence — by 20 frames the
centroid sat 1.8e-1 of the scene's own scale away, and a long walk read
as rubble rather than a street.

The camera head was running **cacheless**: every frame's pose was
estimated from that frame's camera token alone, attending to itself. The
reference's `CameraCausalHead` is causal *across frames* — the trunk
attends over every previous frame's camera token, with a separate KV
cache per refinement pass (pass i of frame N attends to the pass-i
tokens of frames 0..N), and its eviction guard is `tokens-per-frame > 1`,
which a one-token-per-frame stream never satisfies, so those caches
intentionally hold the entire trajectory. The port now does exactly
that: sixteen caches (4 passes x 4 trunk blocks), rows appended after
rope at the frame's own position, attention over the full prefix.

Measured over the whole deliverable, same frames, same checkpoint:

| | 0.4.x | 0.5.0 |
|---|---:|---:|
| 20-frame median displacement | 3.0e-3 | **2.4e-4** |
| 20-frame centroid drift | 2.6e-2 | **1.2e-4** |
| per-frame scale vs reference | 0.91-1.05 | **0.9997-1.0003** |
| error growth down the sequence | compounds | **flat** |

Frame 0's pose is bit-for-bit what it was (2.3e-7 vs the reference) —
a cacheless head and a causal one are the same thing for one frame,
which is also why the per-frame test suite never caught this. Step 20's
sequence tolerance tightens from 5e-3 to 1e-3 accordingly.

The viewer gains a `roll` URL parameter alongside
`yaw/pitch/dist/ps/trim`: the world frame is the first camera's, and a
hand-held first frame is rarely level, so orbiting alone cannot square a
tilted scene. The README's image is regenerated from the fixed
reconstruction with the exact parameters in its caption. No format
changes; the PLY is as in 0.4.2.

## 0.4.2

**The viewer looked like it hung, at every cloud size.** The cloud
downloaded, the message changed to "building the point buffer...", and
that is where it stayed — for ever. Reported from a real browser; every
automated check had been passing throughout.

The cloud was in fact loading and rendering perfectly the whole time,
behind an opaque overlay that never went away. `el.hidden = true` sets an
attribute, and the UA stylesheet turns that into `display: none` with a
plain type selector — which **any** author rule outranks. `#status` set
`display: grid`, an ID rule, so it won. The loading screen stayed on top
of a finished render at `z-index: 5`.

One line fixes it, and every page should carry it:

```css
[hidden] { display: none !important; }
```

**Two things about how this got missed, because they are the real
lesson.** The render check reads the GL framebuffer with `gl.readPixels`,
so it saw a perfect cloud and never saw the DOM stacked on top of it — it
answers "did the GPU draw", not "can a person see it". And when Chrome's
`--screenshot` kept returning the loading screen while `--dump-dom`
showed the page settled with 590 002 points parsed, that was diagnosed as
a stale compositor frame in Chrome. It was not. The screenshot was
photographing the actual bug, faithfully, every time; the DOM check was
reading the `hidden` attribute, which was the one thing that was true and
meaningless. The comments and notes that blamed Chrome are corrected.

`tests/viewer_shot.sh` now also asserts the overlay's **computed**
`display` is `none`, which is the thing the attribute could not tell it.
Verified against a copy of the 0.4.1 page: it fails with `the loading
overlay is still VISIBLE (display: grid)` while simultaneously reporting
138 304 lit pixels — the exact shape of the bug.

## 0.4.1

**0.4.0 printed the wrong version.** `--version` said `lingbot-map 0.3.0`
on a binary that had the viewer in it: the string lives in `src/main.nu`,
the real version lives in `nurl.toml`, and bumping one did not touch the
other. Nothing anywhere compared them, so it published clean and only
turned up when the installed 0.4.0 was asked what it was.

Fixed, and the suite now compares the two — a version that disagrees with
the manifest fails the build rather than shipping.

Also here: the README shows what the viewer actually looks like
([`docs/viewer.png`](docs/viewer.png), 286 frames of the courthouse walk)
and spells out how to open it — the command, the address it prints, and
what every control does. The viewer takes `?yaw=&pitch=&dist=&ps=&trim=`
so a particular view can be linked to.

## 0.4.0

**You can look at the output now.** The reference's `demo.py` ends in a
viser web viewer; this ended in a PLY and the advice to bring your own.

- **`lingbot-map view cloud.ply`** serves a viewer on
  `http://127.0.0.1:8080`: drag to orbit, wheel to zoom, shift-drag to
  pan. One self-contained HTML page drawing the cloud through WebGL —
  no CDN, no dependency, nothing fetched from anywhere. It is compiled
  into the binary, so an installed tool needs no files beside it.
- **`--view`** goes from frames to a viewer in one command, opening it
  the moment the cloud is written, which is what `demo.py` does.
- **Trim far points** is the control that matters, and it defaults to
  hiding the farthest 2%: on every example scene that is sky the depth
  head placed a long way off, and it is the difference between a legible
  first frame and a white wall. **Density** thins the cloud on a slow
  machine — the points are shuffled once on load, so any fraction of them
  is a sample of the whole scene rather than the start of the walk.
  **Colour** switches between the frames' own RGB, height and distance.
- Reads any `lingbot-map` PLY, binary or `--ascii`.

One thing worth writing down, because it is silent when wrong: the model
works in OpenCV camera axes, where **y points down**. A viewer that
assumes y-up renders the reconstruction upside down with the sky
underneath it — which looks wrong, but not obviously so. The reference
does the same thing with `up_dir = -R[:, 1]`.

Suite step 21 serves a synthetic cloud, renders it in a real headless
browser and counts lit pixels. It needs no checkpoint, no GPU and no
torch, and it exists because a viewer whose HUD reports half a million
points over an empty canvas is indistinguishable from a working one in
the DOM.

## 0.3.0

The model was right and the front door was not. `lingbot-map --model
<ckpt>` printed the usage and left the reader to work out which line
applied to them; this is the release where the command explains itself.

- **`lingbot-map <frames-dir>` is the whole command.** A directory as a
  positional argument is the frames; `--model` is now optional and
  resolves through [hub](../hub) — `$LINGBOT_MAP_MODEL`, else
  `~/.nurl/models/lingbot-map/lingbot-map.pt`, else
  `robbyant/lingbot-map/lingbot-map.pt` is fetched once and cached. A
  Hugging Face ref works as `--model` too.
- **Errors name what is wrong.** No frames, an unknown option, a missing
  value, a frame that does not exist, a directory with nothing in it —
  each says so and shows the command that would have worked, instead of
  reprinting the usage. `--help` is a real help page with examples and
  exits 0; `--version` was missing entirely.
- **A mistyped option is an error**, not a frame filename that fails
  much later as a missing file. Frame paths are all checked *before* the
  4.6 GB checkpoint is read, so a typo costs nothing.
- **The reference's spellings are accepted** — `--model_path`,
  `--image_folder`, `--conf_threshold`, `--first_k` — so a `demo.py`
  command line mostly transfers.
- **`--stride <n>`**, the reference's own frame subsampling, which had no
  equivalent here: `--stride 20` reconstructs a 286-frame walk from 15
  frames in 4 s. It applies *after* `--max-frames`, in the order
  `demo.py` applies `--first_k` and `--stride`, so thirty frames at a
  stride of three is ten.
- **`--conf` defaults to 1.5**, which is `demo.py`'s own
  `--conf_threshold`. It was 2.0, described in a comment as the
  reference's default, which it is not. At the same threshold the cloud
  is byte-for-byte what 0.2.1 produced.
- **Frame directories are listed with `dir_list`, not `fs_glob`.** The
  glob did not descend through a symlinked directory, so pointing at a
  linked frame folder reported "no .png or .jpg" and stopped. `.jpeg` is
  recognised now, and the extension match is case-insensitive. Each
  directory is sorted on its own before being appended, so naming two of
  them keeps them in the order given.
- **The run says what it is doing**: the checkpoint it chose, the frame
  count and the output path up front, and frames, points and elapsed time
  at the end.
- The README is now about using it. The porting war stories moved to
  [`docs/porting-notes.md`](docs/porting-notes.md) intact.

No change to the model, the kernels or the numerics.

**And one thing that is not a feature.** Turning "as fast as the
reference" into a measurement — `tests/ref_cloud.py` drives
`~/dev/lingbot-map` through its own `inference_streaming` and writes the
same cloud, `tests/cmp_cloud.py` compares them, and both are step 20 of
the suite — turned up something the per-module tests cannot see:

- **The port is 3.4–9.2x faster end to end**, mostly because the 4.6 GB
  checkpoint reads in 1.6 s against `torch.load`'s ~12.6 s. On inference
  alone the two are within about 5%.
- **One frame agrees to 2.3e-5.** Over a sequence the reconstruction
  drifts: by 20 frames the centroid is 1.8e-1 of the scene's own scale
  away and the cloud is ~9% smaller. The depth is right — point counts
  agree to one part in 30 000 — and the poses are not.
- **That drift is not the arithmetic.** Perturbing the reference's input
  by 3e-4, the size of the port's own activation-level disagreement,
  moves the reference's 20-frame cloud by 3.9e-5. The port is ~600x
  further away than the model's conditioning explains.
- Separately, `demo.py` runs the first 8 frames as one bidirectional
  block (`--num_scale_frames`); the port is causal from frame 0, which is
  worth 3.3% of the cloud on 12 frames.

Neither is a regression — both predate 0.2.0 — and neither is fixed here.
They are now measured, written down in the README under "How close is it
really", and pinned by a test, which is the prerequisite for fixing them.

## 0.2.1

- **Parity.** 0.2.0 shipped without the two gpukit kernels that close the
  last of the gap — the retiled fused attention and the shape-specialised
  convolution — because the commit carrying them missed the merge. With
  gpukit 0.6.1 the comparable slice is **138 ms a frame against the
  reference's 141**, f32 on both sides, where 0.2.0 was 172 ms. Requires
  gpukit `^0.6.1`; no source change here beyond the requirement and the
  README's numbers.

## 0.2.0

The port was correct and slow; this is the release where it is fast.
Measured on an RTX 4090 in f32, model load excluded on both sides, it is
**at parity with the reference**: 138 ms a frame against its 141, ahead
on the camera head (16 ms vs 54) and behind on the aggregator and depth
head. End to end, eight frames went **38.2 s -> 3.2 s** and the 4.6 GB
checkpoint load 25 s -> 1.6 s.

Almost all of the work landed in [gpukit](../gpukit) 0.6.0 and
[gpu](../gpu) 0.11.0, because every gap this hit is one any GPU package
hits — a tiled GEMM, fused attention, a caching device allocator,
per-kernel profiling. What is here:

- **The checkpoint is read straight into device memory.** The load path
  widened every f32 weight to f64, transposed the four hot Linear
  weights on the host with a column-strided write per element, and
  narrowed them again on upload. Now the mapped bytes go to the device
  as they are and the transpose is a permute kernel.
- **Two per-frame constants are built once.** The DPT
  positional-embedding grid is a pure function of (channels, height,
  width, aspect) — rebuilding it was ~10 million host `sin`/`cos` a
  frame. The DINOv2 position grid is a bicubic resample over 1024
  channels and a pure function of (gh, gw) — another 53 ms a frame.
  Together a third of the frame, both bit-identical.
- **Binary PLY by default**, `--ascii` for the text form. Formatting
  three coordinates per point cost 15 us a point — 470 ms a frame at the
  default stride, more than the depth head. The end-to-end test checks
  both formats agree.
- **`--profile`** prints per-stage frame timings and the kernel profile.
- **`--frames` and the device choice**: the run opens the strongest GPU
  on the box rather than ordinal 0, which on a machine with an old card
  beside a new one is whichever the driver enumerated first.

Numerics are unchanged or better: 18/18 against the real model, with the
aggregator at 5.291e-6 and the end-to-end depth at 1.505e-5. Everything
except the fused attention is bit-identical to the 0.1.0 kernels — the
`depthcheck` dump is byte-for-byte what a pristine 0.1.0 build produces.

## 0.1.0

First release: the Geometric Context Transformer end to end in pure
NURL — checkpoint reader, preprocessing, DINOv2 trunk, streaming
aggregator with a sliding-window KV cache, camera head, DPT depth head,
geometry, and a CLI that writes a point cloud. Every stage checked
against the reference PyTorch implementation.
