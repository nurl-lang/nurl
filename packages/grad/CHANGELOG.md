# Changelog

## [0.13.6] — 2026-12-19

Requires NURL 0.91.0, through the `gpu` 0.19 dependency (`nurl-version` said 0.73.0).

### Changed

- README.md follows the package documentation skeleton: a compiling SGD example, the source files, the whole API of the tape, the optimizers, the GPU replay (with its f32 and mixed modes and the optimizer-state transfers), fusion and the C emitter, the two bit-exactness tiers, limits and every test; the milestone history, the "demo ladder", benchmark figures and measured error values removed. Header comments of `src/grad.nu` (binary ops broadcast), `src/gput.nu` (dtype 2, the CPU backend's transcendentals) and `src/emitc.nu` match the code. No code changed.

## [0.13.5] — 2026-12-07

### Changed

- Requires gpu 0.19 and gpukit 0.13 (a CUDA graph capture no longer
  nests inside an open stream capture). No code changed in this package.
- Requires tensor 0.6.8, the release on the same gpu and gpukit.

## [0.13.4] — 2026-11-11

### Changed

- README: the on-device training example compiles as written. `pg` and
  `go` are mutable bindings, the module is imported by the path a
  consumer has (`deps/grad/src/gput.nu`) and the example names what it is
  given. No code changed; the registry's 0.13.3 carried the older README.

## [0.13.3] — 2026-10-15

### Changed

- **The per-node device path has no `unsafe` left.** All 27 tape kernels (forward, backward, the optimizer) are gpukit checked kernels. They reach buffers only through `LD` / `ST`, which check every index against the buffer bound, so no launcher has to vouch for the sizes it passes. They are written once in f64; pure f32 goes through the same textual substitution as before, and mixed precision binds f32 buffers (loads widen, stores narrow). `_gp_run` is gone.
- Each node's launches are recorded on the first replay and replayed after it (`gk_record_dev` / `gk_replay`), as are the gradient zeroing, the loss seed and the optimizer step. A replay does no argument building. Records are cleared when `gpopt_add` / `gpopt_set_clip` change the step.
- The clip norm no longer reads a table of raw gradient addresses. One single-thread launch per active parameter adds its squared gradient to a one-element accumulator, in registration order, so the sum is the one the old kernel computed. The accumulator is f32 for a pure-f32 program and f64 otherwise.
- The single-thread sum (`sum` / `mean`) loads eight elements before adding them, in the same order.
- **gpfuse has no `unsafe` either, so grad has none** (3 → 0). The fusion passes still write plain CUDA C over node buffers, but that text is never launched. Each kernel is rewritten into gpukit's checked subset when the plan is built:
  - `v12[i]` becomes `LD(v12, i)` and `g7[i] = x;` becomes `ST(g7, i, x);`, with every `v<k>` / `g<k>` bound to node k's value or gradient.
  - The early-return guards become an enclosing `if`, single-statement loop bodies are braced, and CUDA's coordinates become the subset's.
  - Launches are recorded once and replayed.

  The plan no longer uploads tables of raw device addresses (`vtab`, `gtab`), and the one-launch zero fill over an address table is a generated checked kernel with one block per gradient, as before. The plan's source is no longer freed by hand.
- Verified: fused forward and backward are bit-identical to the per-node path on CUDA and the CPU backend (gpfuse 21/21), and the PyTorch oracles pass (f64, LoRA f64 and f32, emitted C bit-equal). The megakernel episode runs at 78–79 ms against 78 ms before.

### Verified

- Every test is identical on CUDA and on the CPU backend: grad 23, parity 15 (bit-for-bit against the CPU tape), f32 5, mixed 5, lora 11, train 7, gpfuse 21, lazy-const 7, drop-consts 6.
- `tests/gput_bench.nu` on an RTX 4090 (360 episodes): device replay 291 → 252 ms, graph-fused 237 → 220 ms, megakernel 78 → 77 ms.

## [0.13.2] — 2026-10-15

### Fixed

- `_gp_run` launched a kernel over whatever argument words it was handed, yet it was declared `unsafe @`, a promise to every caller. A program importing grad could call it from safe code with made-up device addresses. It is now `raw`, and the six launchers that build its arguments from a program's own buffers vouch for them (`unsafe`). Moving these kernels into gpukit's checked subset, which takes the vouching away, is the next step.
- The f32 and mixed-precision kernel sources were cached lazily in string globals. Two threads training at once could each build one and free the other's while it was launching from it. Both are now built once at start (`( Arc String )`, a few microseconds) and borrowed by every launch.

## [0.13.1] — 2026-10-15

### Changed

- The f32 upload / download helpers are plain calls to gpukit 0.11.1's
  `gk_dbuf_upload` / `gk_dbuf_download`, which do the staged device-side
  cast themselves: three `unsafe` functions fewer (6 to 3; what stays
  launches the fused kernels). Every test identical, timings at parity.
  Requires gpukit 0.11.1.

## [0.13.0] — 2026-10-14

### Changed

- The tape (`GTape`), the optimizer (`Opt`), the device replay (`GProg`, `GpOpt`) and the fused plan (`GpPlan`, `GpFuse`) are plain values passed `inout`, no longer handles over raw pointers: every op that records takes `inout GTape tp`, readers (`tape_ok`, `gvar_value`, `g_scalar`, `tape_len`, `tape_mark`) borrow it. 146 `unsafe` functions are down to 6 — the kernel launches and the f32 device transfers.
- `backward` allocates a node's input gradients before it reads the node's own, and accumulates through gradients already allocated (`_g_acc_into`), so nothing changes the tape while a gradient is read. Gradients are bit-identical to 0.12 on every test (finite differences, the analytic identities, the LoRA block, the autoencoder, the device parity suites), and training runs as fast (train_test 3.1 s either way).

### Migration

- Bind a tape `: ~ GTape tp ( tape_new )` and pass it as before; a closure that builds on a tape (closures cannot take `inout`) makes its own and hands it back with what it built (tests/grad_test.nu `GRun`).

## [0.12.2] — 2026-10-14

### Changed

- Requires gpukit 0.11 (its kit state behind a lock; census accessors return a `String`).

## [0.12.1] — 2026-10-14

Requires NURL 0.73.0 (grammar v2.9 `raw`, `slice_window`, `file_is_open`).

### Changed

- The f32 staging helpers vouch for the cast kernels they launch (gpukit 0.10.2's `gk_run_dev` is `raw`).
- 1 more functions are `unsafe`/`raw` than in 0.12.0 (158 now): where they launch kernels of their own, the trust is now written down.
- Requires gpu 0.17 (its handle structs are sealed and its address-taking functions `raw`); nothing here changed.

## [0.12.0] — 2026-10-12

Requires NURL 0.73.0, in which a field written through a raw pointer
drops what it held, a mutable module global may own a `String`, a `Vec`
or a handle, and a foreign function may take an `inout` parameter.
The published 0.11.3 does not compile under it.

### Changed

- The tape keeps every value, gradient and auxiliary record in a `Box`
  (its address stays put while the tape grows), where each was raw memory
  its `Drop` impl released by hand. The `Drop` impl is gone.
- The fused-kernel source caches are owned string globals.
- `grad_of` lends its result from the tape, and the borrow checker now
  knows it: a gradient read must end before the next `grad_of` on the
  same tape, which may add to it (the tests and the reference dump
  programs read one gradient at a time).
- Requires gpu 0.16.

## [0.11.3] — 2026-10-11

Requires NURL 0.73.0, which allows `mem_forget`, `mem_take` and the
`rcbox` primitives only in `unsafe` code and reads a null library-handle
literal as raw memory. The published 0.11.2 does not compile under it.

### Changed

- `GProg`, `GTape`, `GpFuse`, `GpOpt`, `GpPlan` and `Opt` keep their state
  in an `Arc` (stdlib/std/arc.nu) instead of an `rcbox`. The share and
  drop hooks are ordinary safe functions — the Arc does the counting — and
  so are the constructors that build one from a whole value; every copy is
  still the same state, and its last owner releases it.
- 7 fewer functions are `unsafe` than in 0.11.2.
- Requires gpu 0.15 and gpukit 0.10.

## [0.11.2] — 2026-10-09

Requires NURL 0.72.0, which draws the raw-memory boundary at every call:
only an `unsafe` function may call one taking or handing back a raw
pointer (`*T`), build a library handle (a `Slice`, a `Vec`, …) field by
field, or call a C primitive that reads as far as its caller says. The
published 0.11.1 does not compile under 0.72.0. The functions that do
are declared `unsafe`. No change in behaviour.

Loops that walked a string with `nurl_str_get` — which measures the
string from its start on every call, so a scan is quadratic in the
string's length, and nurlc 0.72 warns about the shape — read through a
view measured once (`slice_of_str` + `slice_byte`). No change in
behaviour.

## [0.11.1] — 2026-10-07

Requires NURL 0.71.0, whose ownership rules are on by default: the
functions that work with raw pointers are declared `unsafe`, and values
are read before they move rather than after. The published 0.11.0 does
not compile under 0.71.0.

## [0.11.0] — 2026-10-03

**Nothing is released by hand.** `GTape`, `Opt`, `GProg`, `GpOpt`, `GpPlan`
and `GpFuse` are handles over rcboxes instead of `*T` pointers: every copy
is the same object and the last owner releases it — the tape's value,
gradient and aux cells (a `% Drop`), the optimizer's moments, every device
buffer of a captured program, its CUDA graph and its hold on the kit.
`tape_free`, `opt_free`, `gput_free`, `gpopt_free`, `gpfuse_free` and
`gpfuse_close` are optional early releases. Callers change `*GTape` (etc.)
to `GTape`. New accessors for what callers read from the structs: `opt_t`
(Adam's step count), `gpfuse_plan_ok`, `gpfuse_plan_segs`,
`gpfuse_plan_bnames`; `grad_poison` lets a graph builder outside the package
poison the tape. The captured episode is a `GpuGraph` (the gpu package's
self-releasing graph handle), and the kernel-source rewrites hand back owned
Strings: building the f32 / mixed sources and the fused plan's dtype pass no
longer leak a String per substitution.

## 0.10.5

The cached kernel sources are kept for the program's lifetime with `mem_forget`; under NURL 0.67.0's auto-drop the String backing them was otherwise released while the global still pointed at it (#1143).

## 0.10.4

`gpfuse_free`, `gpopt_free`, `gput_free`, `opt_free`, `tape_free` now take a **`sink`** parameter.

The compiler-ownership hardening in toolchain 0.65.0 (#1107) reached these
signatures: a free function must consume the handle it releases, so the
checker can prove the caller cannot use it again. The change landed in the
monorepo at the time and this package was never republished, so the registry
has been serving 0.10.3 with different source ever since. That is what this
release closes.

For a caller the effect is the ownership rule, not the call: the value is
gone after the free, and using it again is now a compile error instead of a
use-after-free. Code that already treated it that way needs no edit.

## 0.10.3

Dependency requirements now pin the **major**, matching the rest of the
registry packages:

- `tensor` `^0.4` → `^0`
- `gpukit` `^0.6` → `^0`
- `gpu` `^0.11` → `^0`

A minor release of a dependency is picked up on the next install now,
instead of stranding this package on the minor its requirement happened
to name. That was not hypothetical here: a registry install
resolved `gpukit` to a 0.6 series while the monorepo builds this package
against 0.7 — two different builds of the same commit.

No source change.

## 0.10.2

The 0.10.1 release note below describes TWO leaks, but the second fix
(the string-literal-ternary workaround in `__gp_kn`) missed the 0.10.1
merge by minutes — the PR was merged between the branch's two pushes, so
the published 0.10.1 carries only leak 1's fix. 0.10.2 is that second
commit, cherry-picked: the `gpm_`/`gpf_` prefix is picked with a branch
into a `~ s` binding instead of a literal ternary in argument position
(the compiler never drops that ternary's temporary — critic.md
2026-08-10). Verified live: a 4B mixed run on 0.10.1 still leaked ~3.9
MB/step; the fixed build's tiny-tape repro is at the f64 noise floor.

## 0.10.1

**Two per-launch host leaks on the f32/mixed replay** — together ~10 MB
of host RAM per 36-layer training step, which is the kernel OOM killer
ending two five-hour Qwen3-4B finetunes (28 GB anon RSS on a 31 GB box)
before the arithmetic was anywhere near done.

Leak 1 (the big one): one String per kernel launch. `__gp_kn`
built the `gpf_`/`gpm_`-prefixed kernel name as an owned String but
returned a borrowed `s`, so nothing ever freed it — and it sat in the
f64 path's blind spot because there the function returned the caller's
own name. A 36-layer mixed finetune step is tens of thousands of
launches: ~10 MB of host RAM per step, which is the kernel OOM killer
ending a five-hour Qwen3-4B run at step ~1170 and again at ~2200 (28 GB
anon RSS on a 31 GB box) before the arithmetic was anywhere near done.
`__gp_kn` now returns an owned String for every dtype and `_gp_run`
frees it after the launch.

Leak 2 (found by the same census once leak 1 was gone): `string_from
? == dtype 2 'gpm_' 'gpf_'` — a string-literal ternary in argument
position is a COMPILER bug (critic.md 2026-08-10): the picked literal
materializes as an owned temporary that no drop is emitted for, ~32
bytes per launch. The prefix is now picked with a branch into a `~ s`
binding, which the compiler drops correctly.

Both found by RSS-slope bisection on the CPU backend plus an LD_PRELOAD
live-allocation census (per-step alloc/free of the corpus-window tensors
measured flat; the leaks scaled with launch count and only on dtype 1/2).
After both: 35 B/step residual on a 20k-step mixed loop — the f64
baseline's noise floor.

## 0.10.0

**Optimizer-state access + bulk f32 transfers — resumable checkpoints.**

A trainer checkpoint that restores only the parameter values is not a
resume: Adam's update reads the two moment vectors and the step counter,
and restarting them at zero warps the next ~100 updates (bias correction
alone scales the first step ~10×). New API, `pi` = `gpopt_add`
registration index:

- `gpopt_t` / `gpopt_set_t` — the step counter behind lr_t.
- `gpopt_count` — registered parameter count.
- `gpopt_m_download` / `gpopt_v_download` / `gpopt_m_upload` /
  `gpopt_v_upload` — the moment vectors, sized-checked, fails closed.

With f32 device storage (dtype 1/2) an f32 checkpoint file round-trips
losslessly, so a killed-and-resumed run replays the uninterrupted one bit
for bit (nurllama's finetune interrupt test: byte-identical adapters).

And the transfers that make a checkpoint affordable: `gput_set_input`,
`gput_value`, `gput_grad` and `gput_param_sync_host` used to convert f32
buffers on the host, one FFI call per element — minutes for the ~100M
elements a LoRA checkpoint walks, and the same cost again on every
per-step minibatch refresh. Large f32 buffers (> 4096 elements) now move
through a transient f64 staging buffer plus a device cast kernel: one
memcpy and one launch. Every failure path (staging allocation included —
a mid-training step can leave little free VRAM) falls back to the
per-element loop: slower, never wrong.

## 0.8.2

- Requirements widened to gpu `^0.11` / gpukit `^0.6`. No source change.

## 0.8.1

**Mixed precision — `gput_capture_dt(..., 2)` (Phase 3, piece 2).** A third
capture dtype: **f32 storage, f64 accumulation.** Every device buffer
(val / grad / optimizer moment) is f32 — exactly halving VRAM like pure
f32 (dtype 1) — but the arithmetic is untouched: accumulator locals stay
`double` and every op stays a `__d*_rn` f64 intrinsic (a float loaded from
a buffer promotes to double for the math and narrows on store). So a
matmul dot over K, a reduction over N, the global-norm over every
parameter, and the Adam update all accumulate in f64 while storing f32 —
killing the matmul-K swamping and clip-norm degeneracy that pure f32
suffers at scale, at zero extra memory.

Implemented as a targeted source substitution (`double*` → `float*` on
the buffer pointers only; the C style writes pointers `double*` and locals
`double `, so it is a pure text transform — no hand-authored kernels).
Kernel names carry a `gpm_` prefix; `gput_capture_dt`'s signature is
unchanged (dtype 2 is a new accepted value).

Measured (`gput_mixed_test`, RTX 4090 + CPU backend, wide AE, 80 steps),
worst parameter drift vs the f64 reference:

    pure f32 (dtype 1)   6.2e-4
    mixed    (dtype 2)   1.8e-5     (~35x closer, identical VRAM)

Pure f32 stays for short/small runs; mixed is the preferred path at scale.
(A follow-up can keep the Adam moments in f64 *storage* too — mixed
already accumulates the update in f64, but the m/v state is f32-stored,
the one remaining precision gap at extreme step counts.) Additive; the
f64 (dtype 0) and pure-f32 (dtype 1) paths are byte-unchanged
(gput_parity / gput_f32 / gpfuse tests green). Version 0.8.0 -> 0.8.1.

## 0.8.0

**`tape_drop_consts` — reclaim host RAM after a device capture (Phase 3,
piece 1).** A finetune holds its frozen base weights TWICE in f64 on the
host: once in the caller's model and again on the tape as `gop_const`
nodes. After `gput_capture` uploads every const to the device, the tape's
const value tensors are dead weight — device replay reads device buffers,
param sync-back touches only `gop_param` nodes, and `gput_set_input`
uploads freshly-recomputed rows straight to the device. `tape_drop_consts`
frees those const value tensors (null-safe: `tape_free`/`tape_reset_to`
re-read through the same guarded idiom), reclaiming the single largest
host allocation in a finetune.

Device `--f32` already halved VRAM; this attacks the HOST-RAM wall that
gates whether a large model's graph can even be built (peak host was ~2×
model-in-f64 — 0.5B ≈ 7 GB before activations). Only valid after a
successful device capture (the CPU tape can no longer forward/backward
once its const values are gone).

Verified: `drop_consts_test` (params + gradients survive, idempotent,
clean teardown) and `nurllama finetune_test` on SmolLM-135M — 17/17
byte-identical (CE 2.7488 → 4.38e-6, merged model 12/12), so freeing the
base does not perturb training. Version 0.7.0 -> 0.8.0.

## 0.7.0

**Megakernel fusion (`src/gpfuse.nu`, M8).** The GPU replay's wall on
small graphs is per-kernel launch latency — ~40 tiny dependent kernels
per episode, even under a CUDA graph. This generates anomaly's fused
aegpu shape FROM the captured tape instead of hand-writing it:

- **Row-space fusion** — a maximal consecutive run of row-local nodes
  (elementwise add/sub/mul/div, every unary, matmul `act[B,k]·W[k,c]`
  with a leaf `W`) becomes ONE generated kernel: block per row, threads
  stride each node's columns, `__syncthreads` between nodes. Backward
  splits into a row kernel (dActivations, hi→lo) and a param kernel
  (matmul dW and broadcast ew operands, serial over rows in
  `gp_bw_mm_b`/`gp_bw_accred` order).
- **Serial-space fusion** — the scalar tail (L2 sums, the final
  reduction, the loss ew chain) fuses into one single-block kernel.
- The whole episode — fused forward + backward + optimizer — runs under
  ONE CUDA graph (`gpfuse_graph_capture_train`). The N gradient zero
  fills collapse into one pointer-table kernel.

Every fused element uses the same intrinsic and inner-loop order as its
per-node kernel, so results are **bit-identical to the per-node replay**
and hold the same CPU-tape contract; `tests/gpfuse_test.nu` gates values
and gradients on both backends (bit-equal on cpu, 1e-12 on cuda). Nodes
outside the row/serial classes (attention bmm, softmax, slice/concat)
keep their per-node kernel automatically — a graph that fuses nothing
runs exactly as before.

Turnkey `gpfuse_open`/`gpfuse_episode`/`gpfuse_close` drive the same
three-call loop as the graph path with automatic fallback;
`gpfuse_worthwhile` gates production use to CUDA (the cpu backend has no
launch latency to remove). RTX 4090, d-64-32-64-d AE, batch 200, 360
episodes, all endpoints bit-equal to the CPU tape:

    cpu tape          1388 ms
    device replay      303 ms   4.6x
    per-node graph     236 ms   5.9x
    megakernel+graph    78 ms  17.8x

Fusion pays where a dense chain dominates (MLP/AE episodes). A graph whose
every segment is split by attention (bmm/softmax/slice) produces many tiny
fused kernels whose NVRTC compile cost can exceed the launch savings, so
such workloads are best left on the per-node path — the capability is an
explicit `gpfuse_open` call, not automatic, precisely so the caller
chooses per graph.

## 0.6.1

**f32 replay is now fast enough for a real model.** Two capture-time
costs that made f32 mode unusable on a 30-layer transformer are gone:

- `_gp_src` regenerated the entire f32 kernel source — ten full-source
  string passes over ~15 KB — on EVERY kernel launch (though only the
  kernel NAME feeds gpukit's cache), so a training run spent thousands of
  regenerations there. The source is constant; it is now built once and
  memoized. This was the whole slowdown: a nurllama LoRA finetune that
  stalled before step 10 now runs full speed (CE 5.86 -> 8.4e-5 in 40
  steps on SmolLM-135M).
- `_gp_upload_tensor`'s f32 path converted f64 -> f32 element-by-element
  on the host; it now uploads with a straight memcpy into a transient
  device buffer and converts with a kernel (`gp_f2f`), bounding both the
  host cost and the peak VRAM spike for large frozen weights.

No API or numerics change; gput_f32_test / gput_parity unchanged (5/5,
15/15).

## 0.6.0

**Float32 device replay.** `gput_capture_dt(kit, tp, loss, 1)` captures a
tape whose DEVICE replay runs in float32 — value, gradient, scratch and
optimizer-moment buffers are GK_F32, the kernels are the f32 variants
(derived from the f64 source by swapping the element type, the
round-to-nearest intrinsics and the libm transcendentals, and by
prefixing kernel names gp_ -> gpf_ so the two never collide in gpukit's
name-keyed cache). Device memory HALVES and the f32 ALUs run.

The CPU tape stays the f64 reference: an f32 program is NOT bit-equal
(that is the point). `tests/gput_f32_test.nu` trains a full AE both ways
and gates the gap at float32 tolerance — measured worst loss-trajectory
1e-5 relative and worst final-parameter 4e-4 relative over 30 Adam steps,
on CUDA and the CPU backend. The default (`gput_capture`) is unchanged
and stays bit-exact to the tape.

The host interface is untouched: `gput_set_input` / `gput_loss` /
`gput_grad` take and return f64, and gk_dbuf up/download convert. This is
the enabler for large-model finetune where f64 base weights would not fit
(a 0.5B model's ~4 GB of f64 consts becomes ~2 GB).

## 0.5.0

**Graph-fused episodes.** `gput_graph_capture(pg)` records one forward +
backward as a CUDA graph; `gput_graph_capture_train(pg, opt)` records the
WHOLE training episode including the optimizer update; `gput_episode(pg)`
replays it as ONE launch. The optimizer's per-step scalars (Adam lr_t,
the clip scale) moved into a small device ctl buffer — `gpopt_prepare` is
one 16-byte upload per step, and the clip scale is now computed ON the
device (`gp_clipcs`), so nothing inside the episode needs the host.
Bit-exactness is untouched: same kernels, same order, same values —
the bench gates the graph path's loss endpoints bitwise.

Honestly measured on the d-64-32-64-d AE bench (RTX 4090): per-node
replay 297 ms → graph-fused 236 ms (6.2× the CPU tape). The remaining
wall on tiny nets is GPU-side per-kernel latency (~40 small dependent
kernels), not host overhead — true kernel fusion is a future arc; the
graph win compounds with bigger nets where kernels do real work.

Requires gpu ^0.10 (CUDA Graphs). CPU-backend callers keep the
per-launch path automatically.

## 0.4.0

**`src/emitc.nu` — emit a recorded scalar tape as CUDA-C.**
`gemit_cuda_grad` walks a tape whose nodes are all single-element tensors
and prints the `__device__ void grad(long long x, double v, double* g,
const double* p)` function swarm-mcp's `compute_iterate` runs on every
worker: forward locals mirroring each op's exact arithmetic, a reverse
sweep under requires-grad propagation, and a `swarm_g_add` scatter per
parameter. Parameters bind to `p[j]` in list order; data leaves bind to
caller-supplied C expressions; frozen consts inline as round-trip float
literals. Distributed backward passes are now DERIVED from the tape, not
hand-written CUDA-C — the keystone plan's last missing verb.

- The C forms mirror grad.nu expression by expression, so a host build
  with `-ffp-contract=off` reproduces the tape bit for bit:
  `tests/emitc_oracle.sh` compiles the emitted function with gcc and
  asserts every parameter gradient is BIT-EQUAL to the tape's, on a loss
  touching every supported scalar op.
- Non-scalar nodes and linear-algebra ops are refused (emit returns F) —
  the per-example scalar loss is compute_iterate's shape.

## 0.3.0

**Requires-grad propagation (PyTorch's rule), on both engines.** A node
gets a gradient only if a PARAMETER lies in its ancestor cone. `backward`
computes a need set before the sweep and neither processes nodes outside
it nor accumulates into no-need inputs; the device engine additionally
allocates gradient BUFFERS only for backward-active nodes. Consequences:

- A frozen-const branch now costs nothing: no backward compute, no
  gradient memory. For LoRA over a large frozen model this is the
  difference between duplicating every base weight's size in gradient
  buffers (plus a full dW matmul per step for weights nobody updates)
  and paying only for the adapters. Parameter gradients and optimizer
  trajectories are bit-identical to 0.2.0 — const-side gradients never
  influenced them (leaves propagate nothing).
- Observable change: `grad_of` on an intermediate node with no parameter
  upstream now reports zeros (previously the true local gradient). The
  device engine's `gput_grad` mirrors that exactly.
- The const-zeroing backward epilogue is gone — nothing writes into
  no-need slots in the first place.

**The M6a LoRA transformer-block proof** (tests only): a Qwen2-style block
— RMSNorm, GQA attention with q/k/v bias + NEOX rotary embeddings + causal
mask, SwiGLU, lm_head, softmax cross-entropy — with LoRA pairs on
q/k/v/o/gate/up/down as the only parameters, expressed ENTIRELY in
existing ops (row reductions via ones-matmul, rotate-half via slice+concat,
GQA via per-head slices, CE pick via one-hot). Proven by finite differences
through the whole block (2e-7), the PEFT B=0 identity to the bit, a PyTorch
float64 oracle fed bit patterns (loss 3e-16, grads 1e-13), device replay
(bitwise on the CPU backend, 4e-14 on CUDA), and a 60-step on-device Adam
run (CE 2.65 → 0.92).

## 0.2.0

**The GPU replay engine (`src/gput.nu`) — device training, bit-exact.**
`gput_capture` mirrors one recorded episode (every node's value/gradient
buffer + kernel metadata) onto the device; per minibatch the caller uploads
fresh rows into their const slots, replays forward and backward with one
kernel launch per node, and steps the device optimizer (`gpopt_*`, opt.nu
mirrored: per-param L2, global-norm clip, host-pow Adam lr_t, the step
counter behind the heap pointer). Only the loss scalar returns per episode.

- **Bit-exactness, the aegpu discipline generalized per op**: explicit
  `__d*_rn` intrinsics (no fmad fusion), serial inner products and
  reductions in the CPU's documented index order, broadcast-reduce
  accumulation walking each slot's contributions in the CPU's row-major
  subsequence order. The exact tier — relu, +,−,×,÷, sqrt, matmul/bmm,
  sum/mean, transpose/reshape/slice/concat, SGD/Adam — is bit-equal to the
  CPU tape on BOTH backends; the transcendental tier (sigmoid/tanh/exp/
  log/softmax) mirrors the CPU formulas and is bit-equal on the gpu CPU
  backend, ~1 ulp on real CUDA.
- `tests/gput_parity_test.nu`: every node's forward value AND backward
  gradient bitwise vs the CPU tape (exact tier, both backends); trans tier
  pinned bitwise (cpu) / 1e-12 (cuda, measured ~2e-16); a 40-episode
  Adam+L2+clip training loop with a bit-equal loss trace and bit-equal
  final parameters.
- `tests/gput_bench.nu`: the d-64-32-64-d autoencoder, batch 200, 360
  episodes — ~5x over the CPU tape on an RTX 4090, loss endpoints
  bit-equal. (Per-node launches cannot fuse like anomaly/aegpu's
  four-kernel pipeline; the tape backend's win grows with the net.)
- Found and fixed upstream (gpu 0.9.1, gpukit 0.4.2, this package's new
  minimum): NVRTC fmad contraction made gpukit's f64 matmul/bmm kernels
  differ from the sequential host loop they claim to mirror — through
  tensor_matmul's silent >=100k-flop fast path, "CPU" tape results
  depended on whether a GPU was present. The kernels now spell their
  accumulation with rn intrinsics, and the gpu CPU backend gained the
  intrinsics + `-ffp-contract=off` so the discipline holds there too.
- Restrictions: TE_F64 tapes; g_bmm on the device requires both operands
  to carry the full batch. `gput_capture` fails closed with a message.

## 0.1.0

Reverse-mode automatic differentiation over `tensor`: define-by-run
tape-recording ops, one reverse sweep, exact gradients for every registered
parameter.

- **The tape**: a flat single-owner arena (`{op, a, b, scalar}` nodes + two
  parallel tensor arrays). No graph objects, no per-node closures; reverse
  index order is topological order, and the sweep order is deterministic.
  `grad_param`/`grad_const` copy in, `gvar_value`/`grad_of` lend borrows out,
  `tape_free` releases everything; `tape_mark`/`tape_reset_to` give the
  minibatch pattern (params survive, intermediates drop, arena capacity kept).
- **M1 op set (CPU)**: add/sub/mul/div (equal shapes), neg/adds/muls,
  relu/sigmoid/tanh/exp/log/sqrt (forwards mirror tensor's `__umap` formulas
  bit-for-bit), sum/mean (all axes), mse composite. Constants report zero
  gradient. A shape mismatch poisons the tape — `tape_ok` goes false and
  `backward` refuses — instead of half-computing.
- **Verification**: every rule double-checked — central finite differences
  over composite graphs (fan-out included) and analytic identities exact to
  the bit (`d/dx Σx² == 2x` bitwise; a post-reset episode bitwise equal to
  the pre-reset one).

M2 (same release): the linear-algebra spine.

- Binary ops broadcast with full numpy rules (forward through the tensor
  package); backward sums each input's contribution over its broadcast axes
  (`_g_acc_reduce`, one documented row-major accumulation order).
- `g_matmul` / `g_bmm` (dA = g·Bᵀ, dB = Aᵀ·g, serial inner sums),
  `g_transpose`, `g_reshape`, `g_softmax(axis)` (dx = y⊙(g − Σ g⊙y)),
  `g_slice` (backward scatters into the source window), `g_concat` (backward
  splits at the axis).
- Verification: 9 new finite-difference cases (23 checks total) and a
  **PyTorch float64 oracle** — one graph through every op, rebuilt in torch
  from the exact same input bits: loss agrees to ~1e-16 relative, every
  parameter gradient to ~1e-13.

M3 (same release): optimizers + the training-loop proof.

- `src/opt.nu`: SGD and Adam over tape parameters, per-parameter L2
  (`opt_add` — the param-groups need in miniature), optional global-norm
  clipping. Adam's step count lives behind the `*Opt` heap pointer (the
  frozen-t bug class cannot recur) and shares the ecosystem's Adam
  arithmetic (runtime `1−β` forms, matching mlp and the aegpu kernels).
- A parameter whose gradient backward() never touched is skipped, not
  decayed (PyTorch's None-grad rule).
- Verification: the two-step Adam trajectory, the SGD+weight-decay update
  and the clipped step are each asserted BIT-EXACT against hand-computed
  references; end to end, the d-64-32-64-d autoencoder trained with the
  mark/reset minibatch loop reaches 5.7e-5 MSE from 0.319 on a noisy 2-D
  manifold in 6-D (60 epochs, 360 episodes, arena healthy throughout).

Next: M4 mlp 0.3.0 refactored onto grad; M5 GPU backward.
