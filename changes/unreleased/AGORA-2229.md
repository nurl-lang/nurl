### Changed

- **A program linked without CUDA can tell so** (AGORA-2229). `cuInit` of `stdlib/cuda_stubs.c` answers 34, the driver interface's code for a library that only stands in, where it answered 100 (no device). `packages/gpu` 0.19.13 uses it to say why `NURL_GPU=cuda` opens no device.
