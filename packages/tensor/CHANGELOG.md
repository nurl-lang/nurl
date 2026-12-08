# Changelog

## [0.6.8] — 2026-12-07

### Changed

- Requires gpu 0.19 and gpukit 0.13 (a CUDA graph capture no longer
  nests inside an open stream capture). No code changed in this package.

## [0.6.7] — 2026-11-11

### Changed

- README: the examples compile as written. Each names what it is given
  and shows the import it needs (`stdlib/core/vec.nu`,
  `deps/tensor/src/dev.nu`). No code changed; the registry's 0.6.6
  carried the older README.

## [0.6.6] — 2026-10-14

### Changed

- Requires gpukit 0.11 (its kit state behind a lock; census accessors return a `String`).

## [0.6.5] — 2026-10-14

Requires NURL 0.73.0 with globals set at start (`: ( Locked T ) g ( make )`).

### Changed

- No `unsafe` function is left (6 in 0.6.4). The matmul GPU route's state
  and kit are one Locked global set at start: probing, adopting a kit and
  closing it no longer race a matmul on another thread, which took its
  kit from a raw global. `dtensor_gather` / `dtensor_scatter` compute the
  outer·axis·inner split as two products instead of poking them through a
  scratch buffer.

## [0.6.4] — 2026-10-12

Requires NURL 0.73.0, in which a field written through a raw pointer
drops what it held, a mutable module global may own a `String`, a `Vec`
or a handle, and a foreign function may take an `inout` parameter.
The published 0.6.3 does not compile under it.

### Changed

- The adopted GPU kit is a module global that owns it (an option: none
  until the route opens), where it was an `Arc` kept as a word.
- The device test buffers are `Vec`s.

## [0.6.3] — 2026-10-11

Requires NURL 0.73.0, which allows `mem_forget`, `mem_take` and the
`rcbox` primitives only in `unsafe` code and reads a null library-handle
literal as raw memory. The published 0.6.2 does not compile under it.

### Changed

- Requires gpukit 0.10.
- The adopted kit is kept as one owner behind a word made with
  `arc_into_word`.

## [0.6.2] — 2026-10-09

Requires NURL 0.72.0, which draws the raw-memory boundary at every call:
only an `unsafe` function may call one taking or handing back a raw
pointer (`*T`), build a library handle (a `Slice`, a `Vec`, …) field by
field, or call a C primitive that reads as far as its caller says. The
published 0.6.1 does not compile under 0.72.0. The functions that do are
declared `unsafe`. No change in behaviour.

## [0.6.1] — 2026-10-07

Requires NURL 0.71.0, whose ownership rules are on by default: the
functions that work with raw pointers are declared `unsafe`, and values
are read before they move rather than after. The published 0.6.0 does
not compile under 0.71.0. An elementwise broadcast read its output's
shape after the output tensor had adopted it; it reads it through the
tensor now.

## [0.6.0] — 2026-10-03

**Nothing is released by hand.** A `Tensor` and a `DTensor` are owning
structs: a Tensor's shape and data, and a DTensor's shape and device block
(a gpukit `GkBuf`, which goes back to the kit's pool), are released with
their last owner. `tensor_free` / `dtensor_free` are optional early
releases. The device-side ops take a `GpuKit` handle instead of `*GpuKit`
(gpukit's self-releasing kit); `tensor_use_gpu` holds one owner of the kit
it is handed, and `tensor_gpu_close` lets it go. The per-batch views of a
broadcast `dtensor_bmm` are gpukit views (`gk_buf_view`), which keep the
block they look into alive.

`tensor_reshape` now takes its `shape` as `sink`: it always consumed it
(adopted by the result, dropped on a size mismatch), and the signature says
so — which is also what lets the compiler release a shape whose reshape
failed or whose result was dropped (a kept, non-sink parameter stored into
an Option payload leaked).

## 0.5.0

`dtensor_free` and `tensor_free` now take **`sink`** parameters.

The compiler-ownership hardening in the toolchain (#1107) reached these
signatures: a free function must consume the handle it releases, so the
checker can prove the caller cannot use it again. The change landed in the
monorepo at the time but this package was never republished, so the
registry has been serving 0.4.5 — the same version number, different
source — ever since. That is what this release closes.

For a caller the effect is the ownership rule, not the call: the value is
gone after the free, and using it again is now a compile error instead of a
use-after-free. Code that already treated it that way needs no edit.

## 0.4.5

Dependency requirements now pin the **major**, matching the rest of the
registry packages:

- `gpukit` `^0.6` → `^0`

A minor release of a dependency is picked up on the next install now,
instead of stranding this package on the minor its requirement happened
to name. That was not hypothetical here: a registry install
resolved `gpukit` to a 0.6 series while the monorepo builds this package
against 0.7 — two different builds of the same commit.

No source change.

## 0.4.3

- Requirement widened to gpukit `^0.6`. No source change.

## 0.4.1

**The matmul GPU route is now explicit about its rules.** Since gpukit
0.4.2 the route is bit-identical to the sequential host loop (pure
speed); what remained was the hidden machinery around it:

- AUTO engages only on a REAL CUDA device. The lazy probe used to fall
  back to the gpu package's CPU backend, which silently spawned a C++
  compile + dlopen on the first big matmul of a GPU-less machine — a
  hidden side effect with no clear win over the plain loop. Gone.
- `NURL_TENSOR_GPU=0` disables the auto-probe (env opt-out).
- `tensor_use_gpu(kit)` opts in explicitly with a caller-opened kit
  (any backend — the caller chose); tensor adopts and later releases it.
- `tensor_gpu_off()` disables the route; `tensor_gpu_active()` reports
  it; `tensor_gpu_close()` (existing) releases and allows a re-probe.

## 0.4.0

M5 — the device layer grows to full ndarray coverage (over gpukit 0.4.0's
dev-layer op family; one broadcast implementation shared with the host
tensors — `_t_bshape` / `_t_eff_strides` / `_t_batch_eff` are now the
package-shared helpers):

- **Broadcast elementwise:** `dtensor_add/sub/mul/div` now broadcast with
  full numpy rules (≤6 dims). Same-shape pairs keep the plain kernel;
  everything else runs the stride-broadcast kernel (stride 0 = broadcast
  dim) in ONE launch — no materialised expansion.
- **`dtensor_bmm`** — batched matmul `[..,M,K]·[..,K,N] → [..,M,N]` with
  numpy batch broadcast. Uniform batches (both operands carry the batch,
  or one is a single matrix) run as one kernel launch; a general broadcast
  falls back to a per-batch matmul over device-pointer views — the same
  sequential-K kernel math either way.
- **`dtensor_gather` / `dtensor_scatter`** — along an axis with a host
  index vector: negative indices wrap (numpy/ONNX), out-of-range indices
  are REJECTED before anything touches the device; scatter returns a fresh
  tensor (duplicate-index write order unspecified, per ONNX).
- **`dtensor_conv2d` / `dtensor_conv2d_b` / `dtensor_maxpool2d`** — NCHW
  without the batch dim ([C,H,W]), symmetric zero padding, strides;
  `OH = (H + 2·ph − kh)/sh + 1`.
- Every entry point validates dtypes/shapes/axes and fails closed.
- Tests: 33 device checks vs numpy (f32 true-float32 + f64 + fail-closed
  guards) on CUDA; f64 rows bit-identical between the CUDA and CPU
  backends; ASan clean.

## 0.3.0

M3 — device-resident tensors (`src/dev.nu`).

- **`DTensor`** — a tensor whose data lives in GPU memory (a gpukit
  `GkBuf`): ops chain on the device with **no host roundtrips** — what a NN
  forward pass needs (upload weights once, stream activations through).
  Residency is explicit: `tensor_to_device kit t` / `dtensor_to_host kit d`;
  nothing syncs behind your back. `dtensor_free`, `dtensor_ok`,
  shape/size/dtype queries.
- Device ops (all `→ ?DTensor`): `dtensor_add/sub/mul/div` (same shape),
  `dtensor_adds/subs/muls/divs` (scalar), `dtensor_relu/sigmoid/exp/tanh/
  sqrt/log`, `dtensor_matmul` (2-D), `dtensor_softmax` (last axis, stable),
  `dtensor_sum → ?f`.
- **Numerics:** a TE_F32 DTensor computes IN float32 on the device
  (accumulation included) — true float32 semantics matching numpy float32 /
  onnxruntime. The HOST TE_F32 Tensor keeps its f64-compute + grid-rounding
  behaviour; elementwise results agree exactly, accumulations differ as
  documented. TE_F64 device ops are bit-compatible with host ops where the
  kernel accumulates sequentially.
- Verified on CUDA (RTX 4090) and the CPU backend: chained
  matmul→scale→tanh→softmax pipeline + a 128×64·64×96 float32-accumulation
  matmul — **12/12 vs numpy per dtype, ASan-clean**. Skips cleanly with no
  backend.

## 0.2.0

M2 — batched matmul, softmax, slicing, concat, argmax/argmin.

- `tensor_bmm a b` → `?Tensor` — N-D batched matmul. The last two dims are the
  matrix `(…,M,K)·(…,K,N)`; leading batch dims broadcast by the numpy rule.
- `tensor_softmax t axis` → `Tensor` — numerically stable softmax over one axis
  (subtracts the axis max before exp).
- `tensor_slice t starts stops` → `?Tensor` — per-dimension half-open slice
  `[start, stop)`; one `start`/`stop` entry per dim.
- `tensor_concat2 a b axis` → `?Tensor` — concatenate two tensors along an axis
  (all other dims must match).
- `tensor_argmax t axis keepdim` / `tensor_argmin t axis keepdim` → `Tensor` —
  index of the max/min along an axis (indices as f64; `keepdim` is a `b`).

Verified against numpy (incl. batch broadcasting): **25 / 25, ASan-clean.**

## 0.1.0

Initial release. The reusable ndarray layer: `Tensor` (row-major, f64 compute,
F32-grid dtype), creation (`arange`/`zeros`/`ones`/`full`/`from_data`), reshape /
transpose / permute, numpy-broadcasting elementwise + scalar ops, unary maps
(exp/log/sqrt/relu/sigmoid/tanh…), 2-D matmul (GPU via gpukit for large
problems), and axis/global reductions. Verified against numpy — 17 / 17,
ASan-clean.
