### Fixed

- **The nightly certificate coverage run fits its machine** (AGORA-1563).
  Four checks of up to 10 GB each could run at once on 16 GB, and the runner
  was killed. The tests corpus runs in a job of its own, one program at a
  time.
