### Fixed

- **`tools/cuda_stubs_check.sh` runs where only LLVM's tools are installed.** build.sh's `cuda-stubs-check` step called binutils' `nm`. The playground API image (`nurlapi/Dockerfile`) installs the pinned LLVM toolchain and no binutils, so its `build.sh --no-tests` stopped at that step and the v0.100.0 api-deploy failed. The check now uses `nm` where it is available, otherwise `llvm-nm`, which lists symbols in the same format; `$NM` overrides both.
