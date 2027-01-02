# Changelog

## [0.8.10] — 2027-01-02

### Fixed

- A PNG with more heads than one, or with something before its head, is refused, as its standard has it. The last head counted: who looked at the first to see how large a picture is before reading it could be misled.

## [0.8.9] — 2026-12-30

### Fixed

- A PNG whose packed data unfold to more than its picture needs is unpacked no further than twice the picture's rows and 1 MB: a small file could take gigabytes.

## [0.8.8] — 2026-12-30

### Performance

- A JPEG that is one sequential scan, as nearly all but progressive ones are, is turned to pixels while its rows come in, and keeps two rows of MCUs of its planes, not all of them: 27.5 MB at the highest for 3840 x 2160 where it took 39.4, and 5 to 13 % less time.

### Changed

- A second scan behind a sequential one of every component is not decoded over it: the picture is complete.

## [0.8.7] — 2026-12-30

### Performance

- A picture of planes (a JPEG, a video's frame) has its rows made where they belong; each was made beside it and copied: 12 % fewer instructions and 3 to 4 % less time for a baseline JPEG.

## [0.8.6] — 2026-12-30

### Performance

- A progressive JPEG takes 4 % less memory, as much as before 0.8.4: which coefficients of a block are not zero is noted where its samples come to be, and no longer in a table beside them.

## [0.8.5] — 2026-12-30

### Performance

- `jpeg_decode` no longer copies a plane that has the picture's size, the luma of nearly every JPEG, before it turns it to RGB: 3 % faster.

## [0.8.4] — 2026-12-29

Requires NURL 0.107.0: lanes of 8 and 16 bits in a `v256`.

### Performance

- PNG decode is 4 times as fast and takes 60 % of the memory: a 3840 × 2160 photo of 14.5 MB takes 42 ms where it took 170, and 69 MB where it took 117 (Sapphire Rapids Xeon, one thread). The scanline filters are undone in place, sixteen bytes or a whole pixel at a time, and a picture of eight bits a sample is the inflated data itself.
- JPEG decode is 2.5 times as fast: the same photo as a baseline JPEG of 1 MB takes 20 ms where it took 50, as a progressive one 40 where it took 105. A code and the value behind it come out of one lookup; the coefficients are stored where the inverse DCT takes them, which works in sixteen bits; a progressive scan goes from one coefficient that is not zero to the next. The pixels are the same.
- `image_new`, `ppm_decode` and `png_encode` copy rows and clear memory in one go.

### Changed

- The first coefficient of a damaged JPEG that runs past sixteen bits wraps, as in the reference library.

## [0.8.3] — 2026-12-28

### Changed

- The test references are made without Pillow's deprecated `mode` argument. The library is the same.

## [0.8.2] — 2026-12-24

### Changed

- The PNG header's size check ends with its own empty else block, which the
  next compiler asks of a `?` statement (AGORA-1380). No behaviour changed.

## [0.8.1] — 2026-12-24

### Changed

- `yuv_shrink` takes half the time, with the same result.

## [0.8.0] — 2026-12-23

Requires NURL 0.105.0.

### Added

- `yuv.nu`: planes of luma and chroma to a picture. `yuv_image` turns 4:2:0, 4:2:2, 4:4:4 or grey planes of 8 to 16 bits into RGB by an H.273 colour matrix and range, turned and mirrored on the way; `yuv_shrink` box-averages the planes first. The JPEG decoder and `packages/video` share it.
- `jpeg_info`, `jpeg_decode_into`, `jpeg_planes_image`: a JPEG's size without decoding, its YCbCr planes into a buffer the caller keeps, and those planes as a picture.
- A JPEG that leaves its Huffman tables out, as many webcams' Motion JPEG frames do, decodes with the standard ones. So does a sequential JPEG coded in several scans.

### Changed

- JPEG decode gives the pixels libjpeg-turbo and Pillow give, bit for bit (it was within 3 or 4 of them): the inverse DCT and the colour conversion are the reference library's, in integers.
- JPEG encode writes the coded data libjpeg-turbo writes for the same pixels, quality and subsampling, byte for byte: its integer transform, colour conversion, averaging and rounding.
- A JPEG whose file is too short for the picture it names is refused before anything is allocated, and so is one with more than 100 scans.

### Performance

- JPEG decode is about eight times as fast: a 1024 × 576 photo of 174 KB takes 9 ms where it took 69, a 1920 × 1080 one of 527 KB 29 ms where it took 243 (2.8 GHz Xeon, one thread, median of 3). Codes are looked up nine bits at a time, bits are taken in by words, and the inverse DCT, the upsampling and the colour conversion are vector code.
- JPEG encode is about seven times as fast: 13 ms for 1024 × 576 at quality 95 where it took 100, 44 ms for 1920 × 1080 where it took 336 (same machine, best of 15).

## [0.7.9] — 2026-12-02

### Changed

- `image_of` takes its pixel buffer as `sink`: the buffer moves into the image, as the comment always said. The compiler now reads a parameter handed back whole as lent unless it is `sink` (D4c), and an image must own its pixels.

## [0.7.8] — 2026-11-03

Requires NURL 0.86.0.

### Changed

- Builds with NURL 0.86.0 (Agora #422): the decoders assign their error message to the module global directly (`_img_set_err` is gone), so a literal is all the global ever holds.

## [0.7.7] — 2026-10-14

Requires NURL 0.73.0 (`slice_at`, `slice_put`, `rc_take`, `locked_take`).

### Changed

- Loops that read or wrote through `vec_data` pointers index slices (`slice_at` / `slice_put`, as fast as the pointers), and functions with nothing raw in them are no longer marked `unsafe`.
- No function is `unsafe` any more (16 were in 0.7.6): the JPEG decoder reads its input through a `Slice u` (0.3% fewer instructions, the same pixels).

## [0.7.6] — 2026-10-12

Requires NURL 0.73.0, in which a field written through a raw pointer
drops what it held, a mutable module global may own a `String`, a `Vec`
or a handle, and a foreign function may take an `inout` parameter.
The published 0.7.5 does not compile under it.

### Changed

- The JPEG decoder's coefficient planes are moved out by the store that
  empties the field; the `mem_take` before it is gone.

## [0.7.5] — 2026-10-11

Requires NURL 0.73.0, which allows `mem_forget`, `mem_take` and the
`rcbox` primitives only in `unsafe` code and reads a null library-handle
literal as raw memory. The published 0.7.4 does not compile under it.

### Changed

- The JPEG encoder builds its state as one literal, and `jpeg_encode_sub`
  hands the finished stream out by moving it — no `mem_take`, so it is
  safe code again.

## [0.7.4] — 2026-10-09

Requires NURL 0.72.0, which draws the raw-memory boundary at every call:
only an `unsafe` function may call one taking or handing back a raw
pointer (`*T`), build a library handle (a `Slice`, a `Vec`, …) field by
field, or call a C primitive that reads as far as its caller says. The
published 0.7.3 does not compile under 0.72.0. The functions that do are
declared `unsafe`. The progressive JPEG decoder takes the coefficient
planes out of the decoder for each scan, so the decoder and the plane a
block is decoded into are two values, not a value and a borrow of it, as
0.72.0's exclusivity rules require. Decoded images are unchanged.

## [0.7.3] — 2026-10-07

Requires NURL 0.71.0, whose ownership rules are on by default: the
functions that work with raw pointers are declared `unsafe`, and values
are read before they move rather than after. The published 0.7.2 does
not compile under 0.71.0.

## [0.7.2] — 2026-10-03

Nothing is released by hand any more. The public API is unchanged; the
package requires NURL 0.69.0.

- `Image` is a plain value whose pixels the compiler drops; `image_free` is
  an optional early release (empty). Every `image_free` / `vec_free` /
  `string_free` / `args_free` in the library, the CLI and the tests is gone.
- The JPEG decoder and encoder keep their state in a plain value on the
  stack, borrowed `inout` by every stage, instead of a `nurl_malloc` block
  freed by hand (`__jpg_free` / `__jpe_free` are gone); the decoder reads the
  caller's bytes through a view instead of a Vec handle per byte, and the
  encoder's output moves out instead of being copied. Byte-identical
  output; JPEG decode and encode stay within ±1 % of their instruction
  counts (2000×1500).
- The bicubic / Lanczos coefficient tables are Vecs instead of raw blocks,
  and the per-pixel scratch window is allocated once per axis instead of
  once per output pixel (−7.4 % instructions on a bicubic + Lanczos run,
  identical pixels). PPM header parsing and the CLI's `WxH` parser use
  `inout` integers instead of heap cells.

## 0.7.1

PNG: the zlib stream is decoded as a prefix, so the trailing adler32 no longer fails every file with "corrupt DEFLATE stream" (broken since NURL 0.65.0). JPEG: a corrupt DC category above 16 is rejected instead of panicking on a shift (#1143).

## 0.7.0

`image_free`, `__jpg_free` and `__jpe_free` now take **`sink`**
parameters.

The compiler-ownership hardening in the toolchain (#1107) reached these
signatures: a free function must consume the handle it releases, so the
checker can prove the caller cannot use it again. The change landed in the
monorepo at the time but this package was never republished, so the
registry has been serving 0.6.0 — the same version number, different
source — ever since. That is what this release closes.

For a caller the effect is the ownership rule, not the call: the value is
gone after the free, and using it again is now a compile error instead of a
use-after-free. Code that already treated it that way needs no edit.

## 0.6.0

- **`image_resize_lanczos` — Pillow's Lanczos-3, byte for byte.** The
  sinc(x)·sinc(x/3) kernel with support 3, on the same separable
  fixed-point machinery as `image_resize_bicubic` (which is unchanged:
  the two share coefficient generation and both passes, parameterised
  only by the kernel). Verified byte-identical to Pillow across the same
  case spread as bicubic plus a preprocessing-sized shrink. Same alpha
  caveat as bicubic: channels resampled independently, no premultiply.
- First consumer: map-anything's image preprocessing (the reference
  downscales with `PIL.Image.Resampling.LANCZOS`).

## 0.5.0

- **`image_resize_bicubic` — Pillow's resampler, byte for byte.** The
  resize every image pipeline outside this repo means by "resize": a
  separable cubic convolution whose kernel support scales with the
  reduction factor, so downscaling is genuinely anti-aliased rather than
  merely interpolated. Deliberately Pillow's arithmetic and not something
  close to it — the a = −0.5 kernel (torch's `interpolate(mode='bicubic')`
  uses a = −0.75 and will NOT agree; different kernels, not different
  roundings), `support = 2·max(1, in/out)` per axis, coefficients
  normalised over the clipped window, two 8-bit passes with 22-bit
  fixed-point coefficients rounded half-away-from-zero and the accumulator
  pre-loaded with half an lsb. Verified byte-identical to Pillow across
  up-, down- and mixed scaling and the degenerate 1-pixel cases for images
  with no alpha (1 and 3 channels). The point of matching exactly is that
  the reason to reach for bicubic is usually to reproduce what another
  tool already produced — a model's preprocessing, a reference render —
  and "close enough" is what such a comparison cannot use.
- **With alpha (2 or 4 channels) it deliberately does not match Pillow**,
  and the difference is worth knowing rather than discovering: Pillow
  PREMULTIPLIES alpha before resampling and un-premultiplies after, so a
  pixel's colour is weighted by its opacity. That is right when alpha
  means transparency and wrong when the channels are independent signals.
  This function does the latter — each channel resampled on its own.
  Premultiply before the call and divide after if you want Pillow's.
- First consumer: lingbot-map's frame preprocessing.

## 0.4.0

- **libjpeg-exact "fancy" chroma upsampling** — 2x1/2x2 expansion now uses
  libjpeg's default triangular filter (bit-matching jdsample.c, including
  the 1/2 and 8/7 rounding biases and edge clamping); other ratios keep box,
  as libjpeg does. 4:2:0 decode drops to IDCT-rounding distance from Pillow
  (synthetic max_diff 3, tolerance tightened 12 → 4; real photos max 3,
  mean ≈ 0.02). Both baseline and progressive decode benefit.
- **Consumers wired**: objdet 0.3.0 and yoloe 0.5.0 now decode/encode
  through this package (their private PPM/resize/draw copies are deleted) —
  both proven equivalent bit-for-bit on their preprocessing tensors, and
  yoloe verified live on GPU reading a JPEG and writing a mask-overlay PNG.

## 0.3.0

The "diamond" release: real-world coverage on every axis.

- **Progressive JPEG decode** (SOF2) — spectral selection + successive
  approximation, DC/AC first+refinement scans, EOB runs, restart intervals,
  interleaved and single-component scans. Bit-identical to the baseline
  decode of the same content; SOF1 (extended sequential) also accepted.
- **Baseline JPEG encode** — `jpeg_encode` / `jpeg_encode_sub` /
  `image_save_jpeg`: quality 1–100 (libjpeg-style scaling), 4:4:4 / 4:2:2 /
  4:2:0, Annex K quantisation + Huffman tables, JFIF headers. Loss profile
  matches Pillow's encoder.
- **Complete PNG decode** — bit depths 1/2/4/8/16, Adam7 interlacing, tRNS
  (palette alpha + grey/RGB colour keys → alpha channel), verified
  pixel-exact against a 16-case hand-crafted feature matrix.
- **Raster ops** (`ops.nu`) — `image_resize` (bilinear) /
  `image_resize_area` (box) / `image_resize_nearest`, crop, flips,
  rotations, `image_convert` (1/2/3/4 ch, BT.601), fill / rect / line
  drawing, alpha blit, packed `0xRRGGBBAA` pixel access. `image_get`/`set`
  are now bounds-checked (a write at x==width used to wrap to the next row).
- **`img` CLI** — `info` / `convert` / `resize` (keep-aspect `800x`/`x600`),
  `-q` quality, formats by extension.
- **`image_error`** — stb-style failure reason for every `None`.
- **Hardening** — deterministic fuzz harness (truncation / point / LCG
  sweeps, ASan+LSan, hang timeouts). Fixed a real infinite loop: baseline
  block decode never checked the Huffman decoder's corrupt-table return, so
  one flipped DHT byte spun forever. JPEG SOF now validates sampling
  factors and caps dimensions at 64 Mpx; PNG preflights inflated size
  before allocating the output raster; PPM caps dimensions.

## 0.2.0

- **Baseline JPEG decode** (`jpeg_decode`) — sequential-DCT Huffman JPEGs:
  8-bit greyscale or YCbCr, any 4:4:4 / 4:2:2 / 4:2:0 / 4:1:1 subsampling, and
  restart intervals. Full segment parser (DQT / DHT / SOF0 / DRI / SOS), a
  separable float IDCT, box chroma upsampling, and YCbCr→RGB. Matches Pillow
  (libjpeg) to within IDCT/upsampling rounding. `image_load` / `image_decode`
  sniff the JPEG SOI marker. Progressive / arithmetic / 12-bit / 4-component
  return a clean `None`.

## 0.1.0

- Initial release: the `Image` raster, PPM (P5/P6), and a full PNG codec
  (decode of 8-bit greyscale / RGB / palette / grey+alpha / RGBA with all five
  scanline filters; lossless 8-bit encode), plus `image_load` /
  `image_save_png` / `image_save_ppm`.
