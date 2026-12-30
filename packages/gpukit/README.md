# gpukit

The GPU-compute toolkit over the `gpu` package: a device kit with a kernel
cache and a memory pool, kernels a safe caller may write (checked
kernels), device-resident buffers with a dtype-generic kernel library for
CNN and transformer forward passes, and a per-kernel profiler.

**Status:** stable. **Requires:** NURL 0.106.0 or later (through the `gpu`
dependency).

## Install

```toml
[dependencies]
gpukit = "^0.13"
```

```nurl
$ `deps/gpukit/src/gpukit.nu`
```

| file | contents |
|---|---|
| `src/gpukit.nu` | the kit, `gk_run`, the memory pool |
| `src/checked.nu` | checked kernels (`gk_run_checked`, `gk_run_checked_dev`, `gk_record_dev` / `gk_replay`) |
| `src/kernels.nu` | ready-made f64 kernels over host `Vec`s |
| `src/dev.nu`, `src/devbuf.nu` | device-resident buffers (`GkBuf`, `GkHBuf`, `GkBBuf`), transfers, profiling |
| `src/devops.nu` | the `gkd_*` kernel library |

## Example

A checked kernel, from safe code; it runs on CUDA or, without a device, on
the `gpu` package's CPU backend:

```nurl
$ `stdlib/core/io.nu`
$ `stdlib/core/vec.nu`
$ `deps/gpukit/src/checked.nu`

@ main → i {
    : GpuKit kit ( gk_open_best )
    ? ( gk_ok kit ) {} { ^ 1 }
    : i n 1000
    : ~ ( Vec f ) xs ( vec_new [f] )
    : ~ i j 0
    ~ < j n { ( vec_push [f] xs # f j ) = j + j 1 }

    : ~ GkCall c ( gk_call_new )
    ( gk_call_in_f c `x` xs )
    ( gk_call_out_f c `y` ( vec_zeroed [f] n ) )
    ( gk_call_i64 c `n` n )
    ? ( gk_run_checked kit c `scale2` `ST(y, gid, 2.0 * LD(x, gid));` n 256 ) {} {
        ( nurl_eprintln ( gk_checked_error c ) )
        ^ 1
    }
    : ( Vec f ) ys ( gk_call_take_f c `y` )   // ys[k] = 2k
    ^ 0
}
```

## Kits and `gk_run`

| call | |
| --- | --- |
| `( gk_open ordinal )` → `GpuKit` | open a device (CUDA when present, else the CPU backend); check `gk_ok` |
| `( gk_open_best )` → `GpuKit` | `gk_open` of `gpu_best_device`: `$NURL_GPU_DEVICE`, else the highest compute capability, memory breaking ties |
| `( gk_ok kit )`, `( gk_backend kit )`, `( gk_device_name kit )` | status, backend name, device name |
| `( gk_sm_count kit )`, `( gk_compute_cap kit )`, `( gk_tensor_cores kit )`, `( gk_mem_free kit )`, `( gk_mem_total kit )` | device facts (`gk_tensor_cores`: CUDA sm_80 and up) |
| `( gk_bind_thread kit )` → `b` | make the device current on the calling thread (CUDA contexts are thread-local) |
| `( gk_sync kit )`, `( gk_async kit on )`, `( gk_autosync on )` | wait for launched work; with `gk_async` (one kit) or `gk_autosync F` (every kit), `gk_run_dev` and the `gkd_*` kernels stop syncing after each launch |
| `( gk_gpu kit )` → `Gpu` | the kit's device, for the `gpu` package's own calls (graphs, timers) |
| `( gk_kernel_count kit )` | kernels compiled so far |
| `( gk_close kit )` | early release (optional) |
| `( gk_grid n block )` → `i` | grid size for `n` threads |

`gk_run kit src name grid block call` (`raw`, so only `unsafe` code may
call it) compiles `src` once per name, allocates a device buffer per buffer
binding, uploads the inputs, passes the arguments in binding order,
launches, syncs and downloads the outputs:

<!-- doctest-file-prelude
$ `deps/gpukit/src/kernels.nu`
-->
```nurl unsafe params="GpuKit kit s src i n ( Vec f ) xs ( Vec f ) out"
: (Vec GkArg) call ( vec_new [GkArg] )
( vec_push [GkArg] call ( gk_in_f  xs ) )
( vec_push [GkArg] call ( gk_i64   n  ) )
( vec_push [GkArg] call ( gk_out_f out ) )
( gk_run kit src `my_kernel` ( gk_grid n 256 ) 256 call )
```

Bindings (`f` is a C `double`, `i` a C `long long`): `gk_in_f` / `gk_in_i`
(inputs), `gk_out_f` / `gk_out_i` (outputs, sized by the caller),
`gk_inout_f` / `gk_inout_i`, `gk_buf_in` / `gk_buf_out` (raw host bytes,
such as packed f32), and the scalars `gk_i64`, `gk_i32`, `gk_f32`.

## Ready-made f64 kernels

`src/kernels.nu`, over host `Vec f` (each returns F when the sizes do not fit):

```nurl params="( Vec f ) out ( Vec f ) a ( Vec f ) b ( Vec f ) x ( Vec f ) c i m i k i n"
: GpuKit kit ( gk_open 0 )
( gk_add_f kit out a b )                 // out = a + b   (also sub/mul/div)
( gk_map_f kit `relu` out x `x>0.0?x:0.0` )   // out[i] = f(x)
( gk_matmul_f kit c a b m k n )          // C[m×n] = A[m×k]·B[k×n]
: ?f s ( gk_reduce_sum_f kit x )         // Σ x
: ?f d ( gk_dot_f kit a b )              // a·b
```

## Device-resident buffers

A `GkBuf` is an element-typed device allocation (`GK_F32`, `GK_F64` or
`GK_I64`; `. b dptr`, `. b n` and `. b dtype` are plain fields) that stays
on the device between kernels:

- `gk_dbuf_new kit n dtype`, `gk_dbuf_upload` / `gk_dbuf_download` (an f64
  host `Vec`, converted), `gk_dbuf_upload_i` / `gk_dbuf_download_i` (exact
  i64), `gk_dbuf_upload_bytes` / `gk_dbuf_download_bytes` /
  `gk_dbuf_download_host`, `gk_dbuf_copy`;
- `gk_dbuf_upload_raw` (`raw`): bytes already in the element type, such as
  a memory-mapped f32 checkpoint, with no conversion;
- `gk_dbuf_upload_batch kit dsts srcs release` and `gk_upload_batch`: many
  views into many buffers in one staged pass;
- `gk_pinned kit bytes` and `gk_xfer kit ups dns`: page-locked memory and
  copies between it and buffers or views of them (`GkPinCopy { buf host
  off }`), both directions at once and beside running kernels;
  `gk_xfer_wait` finishes them, and a pool block a transfer uses goes back
  to the pool only after it;
- `gk_pinned_buf kit h off n dtype`: that memory as a buffer kernels read and
  write over the bus; `gk_mark kit` is the point behind what was launched so
  far (`gpu_mark_wait` waits for it), and `gk_xfer_after kit mark ups dns` copies
  from there on, beside the kernels launched since;
- `gk_graph_behind kit x` and `gk_xfer_behind kit first ups dns`: graphs, or
  another transfer, that the device begins when a transfer's uploads are over,
  with no wait on the host;
- `gk_launch_behind kit x`: the same for every launch from here on, a graph or
  not;
- `gk_pieces kit n bytes`: room for `n` pieces of page-locked memory that come
  and go (`gk_pieces_put t k h`), which a checked kernel reads as one row of
  bytes (`gk_call_pieces_in c name t`; `gk_pieces_at t k off` is where byte
  `off` of piece `k` is); a piece that is not there reads as zeros, and such a
  kernel writes to no page-locked memory;
- views that keep their block alive: `gk_buf_view b off n`,
  `gk_buf_view_as b byte_off n dtype` (none where the first element would not
  be aligned); `gk_buf_none dtype` (empty) and
  `gk_buf_wrap dptr n dtype` (`raw`, an unowned wrapper over foreign device
  memory);
- `GkHBuf` (half or bfloat16: `gk_hbuf_new`, `gk_hbuf_upload_bytes`) and
  `GkBBuf` (bytes: `gk_bbuf_new`, `gk_bbuf_upload_bytes`) for quantised
  and half-precision weights, read by checked kernels;
- `gk_run_dev` (`raw`): a cached kernel over raw device arguments.

The `gkd_*` library (`src/devops.nu`) works on `GkBuf`s. Each is a checked
kernel that validates buffers, dtypes and sizes and returns F rather than
launching on a wrong shape. These refuse `GK_I64` outputs:
`gkd_ew_bc`, `gkd_bmm`, `gkd_gemm`, the convolutions, `gkd_maxpool2d`,
`gkd_batchnorm`, `gkd_layernorm`, `gkd_leakyrelu`, `gkd_clip`, `gkd_erf`,
the attention kernels, `gkd_softmax_ax`, `gkd_resize_bilinear`,
`gkd_reducel2` and `gkd_eos_gather`; `gkd_rope2d` / `gkd_rope3d` take
`GK_F32` data. `GK_I64` holds indices and token ids: the index operand of
`gkd_gather` and `gkd_scatter`, the positions of the RoPE kernels,
`gkd_argmax`'s output, and the `[B, L]` token ids of `gkd_eos_gather`,
which selects from `[B, L, D]` features each row's features at the
position of its largest token id (CLIP's end-of-sequence read-out).

| family | kernels |
|---|---|
| elementwise | `gkd_add`, `gkd_sub`, `gkd_mul`, `gkd_div` (a 1-element second operand broadcasts), `gkd_ew`, `gkd_ew_bc` (N-D stride broadcast) |
| unary | `gkd_relu`, `gkd_sigmoid`, `gkd_exp`, `gkd_tanh`, `gkd_sqrt`, `gkd_log`, `gkd_erf`, `gkd_leakyrelu`, `gkd_clip`, `gkd_map` |
| linear algebra | `gkd_matmul`, `gkd_bmm` (batch broadcast), `gkd_gemm` (alpha, beta, transB, bias) |
| convolution | `gkd_conv2d`, `gkd_conv2d_dil`, `gkd_convtranspose2d`, `gkd_maxpool2d` (NCHW) |
| normalisation | `gkd_batchnorm`, `gkd_layernorm`, `gkd_softmax_rows`, `gkd_softmax_ax` |
| attention | `gkd_attention`, `gkd_attention_masked`, `gkd_attention_batch`, `gkd_attention_ok`, `gkd_rope2d`, `gkd_rope3d` |
| shape | `gkd_perm` (N-D transpose), `gkd_slice_ax`, `gkd_copy_ax` (concat), `gkd_expandlast`, `gkd_resize_nn`, `gkd_resize_bilinear` (both corner conventions) |
| indexing | `gkd_gather`, `gkd_scatter` (ONNX index semantics), `gkd_argmax`, `gkd_eos_gather` (see above) |
| reduction | `gkd_sum`, `gkd_reducel2` |

`gkd_attention` is fused scaled-dot-product attention,
`softmax(scale · Q·Kᵀ)·V` over `[heads, n, hd]` operands, with an online
softmax, so the `[heads, n, nkv]` score matrix is never allocated.
`gkd_attention_ok kit hd` says in advance whether it runs for a head
width. `gkd_attention_masked` adds a per-key additive bias (`heads/hpb`
rows of `nkv` floats: 0 keeps a key, -1e30 drops it), for padded batches;
`gkd_attention_batch` reads Q, K and V in the `[batch·n, heads·hd]` layout
linear layers produce.

On the CPU backend, `gkd_matmul`, `gkd_bmm` and `gkd_gemm` without transB
run a register-tiled kernel (one thread owns an 8 × 32 block of C). On
CUDA, `gkd_bmm` and `gkd_gemm` run a shared-memory tiled kernel with a
register tile when m ≥ 16, n ≥ 32 and k ≥ 16: a 64 × 64 tile, or for
`gkd_gemm` with m ≥ 512 and a grid of at least 128 tiles a 128 × 64 one.
When the tile does not apply and k ≥ 128, `gkd_gemm` runs a kernel with
one block per output. Other cases, and CUDA `gkd_matmul`, use one thread
per output.

## Memory

A `GpuKit` is a handle: every copy is the same kit, and its last owner
releases the cached kernels, the memory pool and the device. A `GkBuf`
holds its block and the kit it came from; its last owner (the buffer, a
copy or a view) hands the block back to the kit's pool, and the device
stays open until every buffer from it is gone. `gk_dbuf_free` and
`gk_close` are optional early releases.

**The pool.** A released block is kept for the next `gk_dbuf_new` of the
same size instead of being returned to the driver (`cuMemFree`
synchronises). `gk_pool F` turns pooling off; `gk_pool_release kit` hands
the idle blocks back, which is also what an allocation failure does before
it reports out of memory. Idle memory is bounded: `gk_pool_budget kit
bytes` sets the bound (0 = unlimited); without it the bound is
`$NURL_GK_POOL_MAX` bytes, else a quarter of device memory. Past the bound
the least recently idled blocks go back to the driver. `gk_pool_count` and
`gk_pool_idle_bytes` report what is held.

## Profiling

`gk_prof kit T` brackets every launch with a CUDA event pair and
accumulates device time per kernel; `gk_prof_report kit` prints the kernels
slowest first with call counts and shares, `gk_prof_total` the total, and
`gk_prof_reset` clears them:

```text
gpukit profile: 1113 ms of device time over 26 kernels
  30%  342121 us  1728 calls  197987 ns/call  gk32_gemm_smem
  21%  240305 us   432 calls  556263 ns/call  gk32_attn64_64
```

## Numerics

`gk_run` adds no arithmetic of its own: a kernel computes the same bits
through it as through hand-written `gpu_*` calls. `GK_F32` buffers hold
float32 and kernels compute in float32, accumulation included (numpy
float32 / onnxruntime semantics); `GK_F64` computes in double. The
elementwise kernels, `gk_matmul_f` and the tiled matmul, bmm and gemm sum
in ascending-K order, so they are bit-identical across CUDA and the CPU
backend and to a sequential host loop. Two exceptions: `gkd_attention`'s
online softmax rescales a running sum over key tiles (the same value to
f32 rounding, as torch's SDPA, but not bit-identical to `gkd_bmm` +
`gkd_softmax_ax`), and `gk_reduce_sum_f` / `gk_dot_f` combine per-thread
partial sums, which match a sequential sum to rounding only.

## Checked kernels

`gk_run` compiles whatever kernel source it is given, so only `unsafe`
code may call it. `gk_run_checked` (src/checked.nu) takes a kernel *body*
written in a subset that cannot address memory it was not handed
(`gk_run_checked` is `unsafe`, so it is safe to call). Buffers
are reached only through `LD(name, i)` and `ST(name, i, v)`, which check
every index against that buffer's length. The body sees its scalars by
name, plus `gid` and `nthreads`. It may declare scalar locals, branch,
loop and call math functions and the `__d*_rn` rounding intrinsics.
Anything that makes or follows an address is refused, with the reason in
`gk_checked_error`, before anything compiles. That covers pointers,
dereferences, `&`, `[]`, member access, the preprocessor, `asm`, `goto`,
reserved names and other calls. The Example above is one.

A load past the end reads the buffer's last element, and a store past it
is dropped. An output starts as the Vec it was bound with. Host data can
also be bound as views of the caller's storage, without a copy
(`gk_call_view_f`, `gk_call_view_out_f` and their `_i` forms).

### On device buffers

`gk_run_checked_dev` (and `gk_record_dev` / `gk_replay`, which bind and
check once and then only launch) take the kernel's source as text;
`gk_run_checked_dev_tagged` and `gk_record_dev_tagged` take a short tag and
a closure that makes the source the first time — for a kernel that is
generated, the tag naming everything the source depends on. They take
device-resident bindings:
`gk_call_dev_in` / `gk_call_dev` for f32/f64/i64 `GkBuf`s,
`gk_call_half_in` for half or bfloat16 `GkHBuf`s, and
`gk_call_bytes_in` / `gk_call_bytes` for `GkBBuf` byte buffers. On a byte
buffer `LD(q, i)` is the byte, `LD16` / `LD32` the aligned 16- or 32-bit
word holding byte `i`, and `F16(bits)` / `BF16(bits)` turn 16 bits into a
float; `ST` stores the low byte. `FKEY(x)` is a float's order-preserving
32-bit key (a long long): `FKEY(a) < FKEY(b)` exactly when `a < b`, equal
when `a == b` (−0 and +0 alike), for NaN-free values — an exact threshold
search over it is 32 halvings, whatever the values' spread. A quantised weight format is read this
way, without a pointer. `LD4(x, i, a, b, c, d)` loads the aligned group of
four f32 holding element `i` in one instruction (the buffer must be
16-byte aligned). Cooperative kernels have `SYNC()`, `SHARED_*` arrays
(up to 48 KB a block) and `SHFL_DOWN` / `SHFL_XOR`, under a rule the
checker proves: every `if` / `for` / `while` around one decides the same
for the whole block. Tensor-core matrix products are `MMA16816` (f16 in,
f32 accumulate), `IMMA16832` and `IMMA16816` (int8 in, s32 accumulate),
with `HPACK2`, `DP4A`, `PERM` and `LDQ` (the 16-byte group of a byte
buffer as four words); below sm_80 (`gk_tensor_cores` F) the MMAs are
built from shuffles, with the same sums.

**Helpers and vectors.** `FN(type, name, type a, type b) { ... }`, at the
body's own top level, declares a function the rest of the body calls:

```c
FN(float, sphere, vec3 p, float r) { return length(p) - r; }
FN(vec3, sky, vec3 d) { return mix(vec3(1.0f), vec3(0.3f, 0.5f, 1.0f), 0.5f + 0.5f * d.y); }
float d = sphere(vec3(LD(x, gid), 0.0f, 0.0f), 0.5f);
```

A helper sees the buffers and what is declared above it, by reference: one that
gives back several values writes them there. It may call the helpers above it,
not itself. It is inlined at every call. One that runs on to its end gives back
zero. `vec2`, `vec3` and `vec4` hold floats, reached as `.x` `.y` `.z` `.w`, one at
a time. They have `+ - * /` with each other and with a float, `dot`, `cross`,
`length`, `normalize`, `mix`, `clamp` (of floats), `reflect`, `fminf` and `fmaxf`;
`vec3(v2, z)` and `vec4(v3, w)` extend one. `LDV4(x, i)` loads what `LD4` does as a
`vec4`. `AS_UINT(f)` and `AS_FLOAT(u)` keep the 32 bits; `CLZ(u)` counts the zeros above
the highest bit set (32 for none), `POPC(u)` the bits set. A cooperative kernel
(`SYNC()`, shared arrays, shuffles) has neither helpers nor components, and a
static backend without C++ builds no kernel that uses them.

**Windows** make a loop's checks free. `WIN(w, buf, off, len);` (or
`WINS(w, buf, off, len, stride);`) checks a range of a device or byte
buffer once; `LD(w, i)` / `ST(w, i, v)` then index it from 0 and
`LEN(w)` is its length. A window that does not fit its buffer is empty.
A loop bounded by `LEN(w)` lets the compiler drop every per-load check:

```c
WIN(xr, x, row * n, n);
float ss = 0.0f;
for (int j = 0; j < LEN(xr); j++) { ss += LD(xr, j) * LD(xr, j); }
```

The check folds for a signed counter compared to `LEN`, so count with an
`int` (NVRTC also unrolls an `int` loop four times further than a
`long long` one). Inside `if (LEN(w) == 32) { … }` a constant bound
works too. `WIN2(w, buf, off, rows, stride, cols);` is the 2-D form
(`LD2(w, r, c)`, `ROWS(w)`, `COLS(w)`): a tile of a matrix, checked once.
`WIN3(w, buf, off, planes, pstride, rows, stride, cols);` is the 3-D one
(`LD3(w, p, r, c)`, `PLANES(w)`): an NCHW feature map, say. Each index is
checked against its own extent, so each check folds against whatever
bounds that index alone — a loop counter, a `continue` past the padding —
where one flattened index would need the compiler to reason about a sum.
A window may look into a shared array too: `WIN2(t, tile, 0, 64, 65, 64);`
then `LD2(t, row, d)` reads a padded tile with the column checked against
the loop that counts it and the row against the tile, so a thread's row
masked to the tile (`(tid / 16) & 15`) folds as well.

A kernel compiled per shape can go further: `gk_call_exact c` builds it
for its buffers' lengths (each a constant in the source and part of the
cache key; other lengths build another kernel), so with the dimensions
constant too every window is checked at compile time.

## Environment

- `NURL_GK_POOL_MAX`: the pool's idle bound in bytes, when
  `gk_pool_budget` has not set one.
- `NURL_GPU`, `NURL_GPU_DEVICE`, `NURL_GPU_CACHE`, `NURL_GPU_DUMP`, `CXX`:
  see the `gpu` package.

## Limits

- `gk_run`, `gk_run_dev`, `gk_compile`, `gk_buf_in` / `gk_buf_out`,
  `gk_buf_wrap` and `gk_dbuf_upload_raw` are
  `raw`: their callers vouch for the kernel source or the address.
- A captured graph holds the device memory its launches use, not its contents:
  the block of a `GkBuf` let go of goes back to the pool, and the graph reads
  what the next buffer in it holds. Keep a graph's buffers for as long as it
  runs.
- Shared arrays in checked kernels are limited to 48 KB a block.
- Profiling and tensor cores are CUDA only.

## Tests

`./tests/gpukit_test.sh` builds `tests/demo.nu` (elementwise ops, maps and
the kernel cache, matmul, reductions, a kernel through `gk_run`) and runs
it on the default backend and, when a host C++ compiler is present, on the
CPU backend, checking each bit-identical result with `==` against a host
computation; it then runs `tests/devcheck.nu` (the device-resident layer)
against NumPy. The other programs in `tests/` check single features:
`checkedcheck.nu` (the subset and out-of-range behaviour),
`opscheck.nu` (the `gkd_*` family), `ropecheck.nu`, `mmacheck.nu`,
`immacheck.nu`, `ldqcheck.nu`, `permcheck.nu` and `multidev.nu` (two
devices in one process).

`./tests/stand_in_test.sh` runs the CUDA path with no device, on the `gpu`
package's stand-in for the driver: `tests/lifecheck.nu` (buffers, kernels,
tables and page-locked memory let go of under graphs, launches and copies that
nobody has waited for, and copies the driver refuses), the checked kernels, the
transfer, graph and two-device checks, and the `gpu` package's own.

`./tests/holes_test.sh`: each `tests/holes/*.nu` is safe code reaching for memory
it does not own through the package, which the compiler must refuse.
