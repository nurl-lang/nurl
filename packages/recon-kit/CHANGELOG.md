# Changelog

## [0.2.3] — 2026-12-25

### Changed

- Requires video 0.8, which also decodes interlaced H.264, as camcorders and television have it.

## [0.2.2] — 2026-12-25

### Changed

- Requires video 0.7, which decodes H.264: a phone's video is read without ffmpeg.

## [0.2.1] — 2026-12-25

Requires NURL 0.106.0.

### Fixed

- `serve` finds its own program for a job's process on every platform, not only where there is a `/proc` (AGORA-1825), and an absolute data directory is taken for one on Windows.

## [0.2.0] — 2026-12-24

### Added

- `views.nu`: the pictures a run is made of, one at a time, from image files or straight out of a video — of each stretch the sharpest frame, measured on its brightness as decoded. A codec the video package has no decoder for goes through ffmpeg and files, and so does a video of which nothing can be decoded. `rv_trouble` says what was wrong on the way.
- `sh_measure`: the focus measure of a picture's brightness that is in memory.

## [0.1.5] — 2026-12-24

### Changed

- Requires video 0.6. No code changed in this package.

## [0.1.4] — 2026-12-24

### Changed

- Requires video 0.5: Motion JPEG in MP4, MOV and Matroska is read without ffmpeg.

## [0.1.3] — 2026-12-23

Requires NURL 0.106.0.

### Changed

- Requires video 0.4 and image 0.8. Scoring the candidate frames for sharpness and loading the kept ones take about an eighth of the JPEG decoding time.

## [0.1.2] — 2026-12-23

### Fixed

- **`sc_finish` answers F when the scene's last bytes did not reach the disk** (AGORA-1567). They were still in the file's buffer, and a full disk went unsaid.

## [0.1.1] — 2026-12-02

Requires NURL 0.96.0 (std/pfile descriptors close-on-exec, AGORA-1089).

### Changed

- Depends on glb `^0.2` (the version in the registry and in the tree; 0.1.0 named `^0.1`) and image 0.7.9.
- Every module compiles alone: `RkApp` moved into its own module, `src/app.nu`, which serve.nu and ui.nu both import.
- The data directory's lock (`<data>/serve.lock`) is kept from child processes by
  std/pfile itself, whose descriptors are now close-on-exec on every target
  (AGORA-1089); the server's own POSIX-only `fcntl` call is gone. On Windows a
  reconstruction child no longer inherits the lock either.

## [0.1.0] — 2026-11-23

### Added

- First release, out of map-anything 0.10.0: `rk_serve` (the web service, generalised
  over an `RkApp`), `ms_main` (3-D objects from a scene file), the scene file format,
  voxel fusion (`vx_*`) and the sharpest-frame choice (`sh_pick`).
- Sharing: a finished job's read-only link (`POST/DELETE /api/jobs/:id/share`,
  `/s/<token>` without the sign-in) — view and download the cloud and the object,
  change nothing; "Share", "Copy share link" and "Stop sharing" on the page. Tests run a test
  app that answers the model contract without a model: `tests/serve_test.sh`,
  `tests/mesh_test.sh`.
