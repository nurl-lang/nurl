# Changelog

## [0.3.1] — 2026-12-07

### Changed

- Requires tensor 0.6.8 and grad 0.13.5, the releases built on gpu 0.19 and
  gpukit 0.13, so one dependency graph holds a single gpu and gpukit.
  No code changed in this package.

## [0.3.0] — 2026-10-14

### Changed

- Follows grad 0.13: the builders (`nn_const`, `nn_param`, `nn_ones`, `nn_linear`, `nn_linear_bias`, …) take the tape `inout`.

## [0.2.3] — 2026-10-14

Requires NURL 0.73.0.

### Changed

- The block tests collect the adapter ids in a Vec instead of raw cells; no function is `unsafe` any more, tests included.
- 3 fewer functions are `unsafe` than in 0.2.2 (0 left).

## [0.2.2] — 2026-10-12

Requires NURL 0.73.0, in which a field written through a raw pointer
drops what it held, a mutable module global may own a `String`, a `Vec`
or a handle, and a foreign function may take an `inout` parameter.
The published 0.2.1 does not compile under it.

### Changed

- The block test and the `nn_dump` reference program read one gradient
  at a time (grad's `grad_of` lends from the tape).
- Requires grad 0.12.


## [0.2.1] — 2026-10-07

Requires NURL 0.71.0, whose ownership rules are on by default: the
functions that work with raw pointers are declared `unsafe`, and values
are read before they move rather than after. The published 0.2.0 does
not compile under 0.71.0.

## [0.2.0] — 2026-10-03

**Nothing is released by hand.** Every layer takes the tape as grad 0.11's
`GTape` handle instead of a `* GTape` pointer: `nn_const`, `nn_param`,
`nn_ones`, `nn_linear`, `nn_linear_bias`, `nn_lora_linear`, `nn_rmsnorm`,
`nn_layernorm`, `nn_silu`, `nn_swiglu`, `nn_softmax`, `nn_rope`, `nn_head`,
`nn_gqa_attention`, `nn_cross_entropy` and `nn_cross_entropy_rows`
(`* GTape tp` → `GTape tp`). Callers pass the `GTape` that `tape_new`
returns. Requires grad ^0.11 and tensor ^0.6.

The layers no longer free their scratch (the const tensors handed to
`grad_const` / `grad_param`, the ones vector, the slice start/size vectors):
the compiler drops them. Results are unchanged — the PyTorch oracle
(`tests/nn_oracle.sh`) still agrees to ~1e-13 on all 14 adapter gradients.
