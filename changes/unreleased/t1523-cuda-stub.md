### Added

- **`cuMemHostGetDevicePointer` in the CUDA stubs** (stdlib/cuda_stubs.c,
  AGORA-1523): a program that uses the `gpu` package's page-locked buffers links
  on a machine without CUDA.
