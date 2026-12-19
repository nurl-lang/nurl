# grad

Reverse-mode automatic differentiation over the `tensor` package: build a
computation with tape-recording ops, call `backward` once, and read the
gradient of every parameter; SGD and Adam, a bit-exact GPU replay of a
recorded episode, kernel fusion, and a CUDA-C emitter for scalar losses.

**Status:** stable. **Requires:** NURL 0.91.0 or later (through the `gpu`
dependency).

## Install

```toml
[dependencies]
grad = "^0.13"
```

```nurl
$ `deps/grad/src/grad.nu`
```

| file | contents |
|---|---|
| `src/grad.nu` | the tape, the ops, `backward` |
| `src/opt.nu` | SGD and Adam over the tape's parameters |
| `src/gput.nu` | the GPU replay engine and the device optimizer |
| `src/gpfuse.nu` | fused kernels generated from a captured program |
| `src/emitc.nu` | a scalar tape as CUDA-C source |

## Example

Fit `y = w·x` by SGD on the CPU tape:

```nurl
$ `stdlib/core/io.nu`
$ `stdlib/core/vec.nu`
$ `deps/tensor/src/tensor.nu`
$ `deps/grad/src/grad.nu`
$ `deps/grad/src/opt.nu`

@ shape1 i n → ( Vec i ) {
    : ( Vec i ) s ( vec_new [i] )
    ( vec_push [i] s n )
    ^ s
}

@ main → i {
    : ~ ( Vec f ) xv ( vec_new [f] )
    : ~ ( Vec f ) yv ( vec_new [f] )
    : ~ i k 0
    ~ < k 8 { ( vec_push [f] xv # f k ) ( vec_push [f] yv * 2.0 # f k ) = k + k 1 }

    : ~ GTape tp ( tape_new )
    : ( Vec f ) w0 ( vec_new [f] )
    ( vec_push [f] w0 0.0 )
    : GVar w ( grad_param tp ( tensor_from_data TE_F64 ( shape1 1 ) w0 ) )
    : ~ Opt o ( opt_sgd_new 0.01 )
    ( opt_add o tp w 0.0 )
    : i mark ( tape_mark tp )                 // after the parameters

    : ~ i step 0
    ~ < step 200 {
        : GVar x ( grad_const tp ( tensor_from_data TE_F64 ( shape1 8 ) ( vec_clone [f] xv ) ) )
        : GVar y ( grad_const tp ( tensor_from_data TE_F64 ( shape1 8 ) ( vec_clone [f] yv ) ) )
        : GVar loss ( g_mse tp ( g_mul tp x w ) y )   // w broadcasts over x
        : b _ok ( backward tp loss )
        ( opt_step o tp )
        ( tape_reset_to tp mark )             // drop the episode, keep w
        = step + step 1
    }
    ( nurl_print ( nurl_str_float ( g_scalar tp w ) ) ) ( nurl_print `\n` )   // ≈ 2
    ^ 0
}
```

## The tape

Define-by-run: every `g_*` op computes its value at once through the
`tensor` package and appends one node to a flat tape. Node inputs always
have smaller indices, so `backward` is one walk in reverse index order,
accumulating each node's gradient; a value used twice sums its gradients.

A `GTape` is a plain value that owns every value and gradient tensor:
builders take it `inout`, readers borrow it, and dropping it releases
everything. Storing it in another owner makes a copy, and nodes appended
to one copy are not seen through the other. `grad_param` and `grad_const`
copy the caller's tensor in; `gvar_value` and `grad_of` return borrowed
views, invalid once the tape is gone or reset past the node. `Opt`,
`GProg`, `GpOpt`, `GpPlan` and `GpFuse` are plain values too, taken
`inout` by the calls that change them; a `GProg` owns its device buffers.
`tape_free`, `opt_free`, `gput_free`, `gpopt_free`, `gpfuse_free` and
`gpfuse_close` are optional early releases.

The minibatch pattern: register the parameters, take `tape_mark`, then per
batch build the episode, `backward`, step the optimizer and
`tape_reset_to tp mark`, which drops the episode's nodes, zeroes the
remaining gradients and keeps the arena's capacity.

A shape mismatch poisons the tape (`tape_ok` is F and `backward` refuses)
instead of computing part of a result. Gradients follow requires-grad
propagation: they are computed and stored only where a parameter lies
upstream, so constant branches (a frozen base model, input batches) cost no
backward work or gradient memory; `grad_of` on such a node gives zeros.

## API

| call | |
|---|---|
| `tape_new`, `tape_ok`, `tape_len`, `tape_mark`, `tape_reset_to tp mark`, `tape_free` | the tape |
| `grad_param tp t`, `grad_const tp t` → `GVar` | a parameter (gets a gradient) or a constant |
| `grad_const_lazy tp shape dtype` | a constant declared by shape, its values supplied after the device capture through `gput_set_input`; the CPU tape cannot evaluate through it |
| `tape_drop_consts tp` | after a successful device capture: free the host values of the constants |
| `gvar_value tp v`, `grad_of tp v` → `Tensor` | borrowed value and gradient |
| `g_scalar tp v` → `f` | the first element of a value (a scalar loss) |
| `g_add`, `g_sub`, `g_mul`, `g_div` | elementwise with numpy broadcasting; the backward sums over the broadcast axes |
| `g_neg`, `g_adds tp a s`, `g_muls tp a s` | negation, add and multiply by a scalar |
| `g_relu`, `g_sigmoid`, `g_tanh`, `g_exp`, `g_log`, `g_sqrt` | unary ops |
| `g_sum`, `g_mean`, `g_mse tp y t` | reductions over all axes, mean squared error |
| `g_matmul`, `g_bmm`, `g_transpose`, `g_reshape tp a shape` | linear algebra and shape |
| `g_softmax tp a axis`, `g_slice tp a starts stops`, `g_concat tp a b axis` | |
| `backward tp loss` → `b` | the gradients of every node upstream of `loss` |
| `opt_sgd_new lr`, `opt_adam_new lr`, `opt_add o tp p alpha`, `opt_set_clip o maxn`, `opt_step o tp`, `opt_t o` | optimizers (`src/opt.nu`) |

Forwards of matmul, bmm, broadcasting, softmax, slice and concat go
through the `tensor` package, so they have its semantics.

**Optimizers.** `opt_add` registers a parameter with its own L2
coefficient `alpha` (applied as `grad + alpha·w`; the loss is expected to
be mean-scaled). SGD: `w -= lr·g`. Adam: `m = β1·m + (1−β1)·g`,
`v = β2·v + (1−β2)·g²`, `w -= lr·√(1−β2ᵗ)/(1−β1ᵗ) · m/(√v + ε)` with
β1 = 0.9, β2 = 0.999, ε = 1e-8 (sklearn's placement of ε, not PyTorch's
corrected-v̂ form). `opt_set_clip` scales every gradient by `maxn/norm`
when their global L2 norm exceeds `maxn`. A parameter that `backward`
never reached is skipped.

## GPU replay

`src/gput.nu` runs a recorded episode on the device. The CPU tape is the
reference; `gput_capture kit tp loss` mirrors one episode (parameters,
constants, every node up to the loss) as a value and a gradient buffer per
node. The captured graph is static: per minibatch the caller uploads new
inputs, replays forward and backward, and steps the device optimizer.

<!-- doctest-prelude
$ `deps/grad/src/gput.nu`
-->
```nurl params="GpuKit kit GTape tp GVar loss f lr GVar W1 f alpha GVar X ( Vec f ) batch_rows b training"
: ~ GProg pg ( gput_capture kit tp loss )   // after one episode built on the CPU tape
: ~ GpOpt go ( gpopt_adam_new lr )
( gpopt_add go pg W1 alpha )                 // per parameter, as opt_add
~ training {
    ( gput_set_input pg X batch_rows )       // a new minibatch
    ( gput_forward pg ) ( gput_backward pg )
    ( gpopt_step go pg )
}
( gput_param_sync_host pg tp )               // trained weights back into the tape
```

| call | |
|---|---|
| `gput_capture kit tp loss`, `gput_capture_dt kit tp loss dtype` → `GProg` | capture in f64; `dtype` 1 is float32, 2 is float32 storage with f64 accumulation |
| `gput_ok pg` | the capture succeeded |
| `gput_set_input pg v data` | new values for a constant (or a lazy constant) |
| `gput_forward`, `gput_backward`, `gput_episode` | replay |
| `gput_graph_capture`, `gput_graph_capture_train` | the replay under one CUDA graph |
| `gput_loss`, `gput_value`, `gput_grad` | read back |
| `gput_param_sync_host pg tp` | trained parameters into the tape's tensors |
| `gpopt_sgd_new lr`, `gpopt_adam_new lr`, `gpopt_add go pg p alpha`, `gpopt_set_clip`, `gpopt_step go pg` | the device optimizer, as `src/opt.nu` |
| `gpopt_t`, `gpopt_set_t`, `gpopt_count`, `gpopt_m_download`, `gpopt_v_download`, `gpopt_m_upload`, `gpopt_v_upload` | Adam's step counter and moments (registration order), for checkpoints that resume bit-exactly |

Every kernel is a `gpukit` checked kernel, recorded on the first replay
and replayed after it. Each reproduces the CPU implementation's rounding
and order: accumulations use the `__d*_rn` intrinsics so nothing is fused
into an FMA, inner products and reductions run serially in the CPU's index
order, and Adam's `lr_t` is computed on the host as `src/opt.nu` computes
it. Two tiers:

- **exact:** relu, +, −, ×, ÷, sqrt, matmul, bmm, sum, mean, transpose,
  reshape, slice, concat, SGD and Adam are bit-identical to the CPU tape on
  CUDA and on the `gpu` package's CPU backend;
- **transcendental:** sigmoid, tanh, exp, log and softmax use the CPU
  formulas with the device's `exp`/`log`: bit-identical on the CPU backend,
  within 1e-12 relative on CUDA.

A float32 or mixed capture (`gput_capture_dt`, dtype 1 or 2) halves the
device memory of values and is not bit-equal to the f64 tape. Large f32 transfers (`gput_set_input`,
`gput_value`, `gput_grad`, `gput_param_sync_host`) go through a transient
staging buffer and a device cast kernel, and fall back to an element at a
time when the staging allocation fails.

## Fusion

`src/gpfuse.nu` generates fused kernels from a captured program. A maximal
run of row-local nodes (elementwise ops with `[B,c]`, `[c]` or `[1]`
operands, unary ops, and `act[B,k] · W[k,c]` with `W` a leaf) becomes one
kernel with a block per row and a barrier between nodes; the scalar tail
becomes a serial kernel. Every other node keeps its per-node kernel. Each
fused element is computed with the same expression and order as its
per-node kernel, so the results are bit-identical to the per-node replay.
The generated kernels are rewritten into `gpukit`'s checked subset before
they are compiled.

| call | |
|---|---|
| `gpfuse_open pg go` → `GpFuse`, `gpfuse_episode s pg go`, `gpfuse_active`, `gpfuse_close` | fused training episodes |
| `gpfuse_plan`, `gpfuse_plan_ok`, `gpfuse_plan_segs`, `gpfuse_plan_bnames`, `gpfuse_forward`, `gpfuse_backward`, `gpfuse_graph_capture_train` | the planner and its parts |
| `gpfuse_worthwhile pg` | F on the CPU backend, where fusion only adds barrier cost |

## C emitter

`gemit_cuda_grad tp loss pids lids lexprs has_v out` (`src/emitc.nu`) prints a recorded scalar tape as the
`__device__ void grad(...)` function the `swarm-mcp` package's
`compute_iterate` runs on every worker: the forward, the backward in
reverse order, and the parameter gradients. Parameters map to `p[j]` in
registration order, data leaves to C expressions the caller gives. Each
expression mirrors `src/grad.nu`'s arithmetic, so a host build with
`-ffp-contract=off` reproduces the tape bit for bit.

## Limits

- The CPU tape computes in f64.
- The device replay is a static graph: a new shape needs a new capture.
- Device capture needs a `TE_F64` tape, and `g_bmm` with both operands
  carrying the full batch; otherwise it fails with a message.
- Fusion is CUDA-only (`gpfuse_worthwhile`) and an explicit call per
  graph: a graph broken into many segments compiles many small kernels.
- `gemit_cuda_grad` accepts only single-element nodes and no linear
  algebra.

## Tests

- `tests/grad_test.nu`: every backward rule against central finite
  differences over composite graphs, and analytic identities checked
  bitwise (`d/dx Σx² == 2x`, an episode after `tape_reset_to` equal to the
  one before).
- `tests/oracle.sh` (with `tests/oracle_dump.nu`): one graph through every
  op, rebuilt in float64 PyTorch from the same input bits; skips without
  torch.
- `tests/train_test.nu`: an autoencoder trained with the mark/reset loop,
  and the SGD, Adam and clipping updates checked bitwise against hand
  computations.
- `tests/lora_block_test.nu`, `tests/lora_oracle.sh`: a Qwen2-style
  transformer block (RMSNorm, GQA attention with rotary embeddings and a
  causal mask, SwiGLU, cross-entropy) with LoRA adapters as the only
  parameters, against finite differences, the B = 0 initialisation
  identity, a PyTorch oracle and the device replay.
- `tests/gput_parity_test.nu`: the exact tier node by node, the
  transcendental tier, and a 40-step Adam run with L2 and clipping whose
  loss trace and parameters equal the CPU path; skips without a backend.
- `tests/gput_f32_test.nu`, `tests/gput_mixed_test.nu`,
  `tests/gput_f32_lora_oracle.sh`: float32 device storage.
- `tests/gpfuse_test.nu`: fused replay equal to the per-node replay on both
  backends.
- `tests/lazy_const_test.nu`, `tests/drop_consts_test.nu`: lazy constants
  and freeing constant values after capture.
- `tests/emitc_oracle.sh`: the emitted C, compiled with gcc, equal to the
  tape.
- `tests/gput_bench.nu`: times the CPU tape, the replay and fusion.
