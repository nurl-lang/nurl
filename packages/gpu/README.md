# gpu

A backend-neutral GPU compute interface for NURL: kernels written in CUDA-C
run on CUDA, on the CPU, from a precompiled set linked into the binary, or
as WGSL compute shaders on WebGPU.

**Status:** stable. **Requires:** NURL 0.106.0 or later.

## Install

```toml
[dependencies]
gpu = "^0.19"
```

```nurl
$ `deps/gpu/src/gpu.nu`
```

Most programs use the safe, checked-kernel layer of the `gpukit` package on
top of this one. `nurlpkg install gpu` also installs the `gpu` demo
program (`src/main.nu`), which compiles and checks two kernels on a device.

## Example

```nurl
$ `stdlib/core/io.nu`
$ `stdlib/core/vec.nu`
$ `deps/gpu/src/gpu.nu`

// unsafe: compiles a fixed kernel and launches it on buffers of n floats
unsafe @ main → i {
    : Gpu g ( gpu_open ( gpu_best_device ) )
    ? ( gpu_ok g ) {} { ^ 1 }
    : GpuKernel k ( gpu_compile g
        `extern "C" __global__ void vadd(const float* a, const float* b, float* c, int n){
             int i = blockIdx.x*blockDim.x + threadIdx.x; if (i < n) c[i] = a[i] + b[i]; }`
        `vadd` )
    ? ( gpu_kernel_ok k ) {} { ^ 1 }

    : i n 1024
    : i bytes * n 4
    : GpuHost ha ( gpu_host_alloc bytes )
    : GpuHost hb ( gpu_host_alloc bytes )
    : GpuHost hc ( gpu_host_alloc bytes )
    : ~ i j 0
    ~ < j n {
        ( gpu_host_set_f32 ha j # f j )
        ( gpu_host_set_f32 hb j 2.0 )
        = j + j 1
    }
    : GpuBuffer da ( gpu_alloc g bytes )
    : GpuBuffer db ( gpu_alloc g bytes )
    : GpuBuffer dc ( gpu_alloc g bytes )
    : i _ua ( gpu_upload_host da ha )
    : i _ub ( gpu_upload_host db hb )

    : ( Vec i ) args ( vec_new [i] )
    ( vec_push [i] args ( gpu_arg_buffer da ) )
    ( vec_push [i] args ( gpu_arg_buffer db ) )
    ( vec_push [i] args ( gpu_arg_buffer dc ) )
    ( vec_push [i] args ( gpu_arg_i32 n ) )
    : i _l ( gpu_launch k ( gpu_grid n 256 ) 256 args )
    : i _s ( gpu_sync g )
    : i _d ( gpu_download_host hc dc )
    ( nurl_print ( nurl_str_float ( gpu_host_get_f32 hc 7 ) ) ) ( nurl_print `\n` )   // 9
    ^ 0   // every handle above is released by its owner
}
```

## Backends

```mermaid
flowchart TD
    O["gpu_open"] --> W{"gpu_force_webgpu or NURL_GPU=webgpu"}
    W -->|yes| B3["WebGPU (3)"]
    W -->|no| S{"gpu_force_static or NURL_GPU=static"}
    S -->|yes| B2["static (2)"]
    S -->|no| C{"NURL_GPU=cpu"}
    C -->|yes| B1["CPU (1)"]
    C -->|no| D{"CUDA device and context"}
    D -->|no| I{"NURL_GPU=cuda"}
    I -->|yes| X["not gpu_ok"]
    I -->|no| B1
    D -->|yes| N{"NVRTC, or NURL_GPU=cuda"}
    N -->|yes| B0["CUDA (0)"]
    N -->|no| B1
```

One backend serves the whole process: the first `gpu_open` that succeeds
chooses it, and a later one that would need another (a device that is not
there, beside one that is open) is not `gpu_ok`. The CPU and the static backend
give way to each other. `gpu_backend` reports it and
`gpu_is_cpu` is true for every backend but CUDA. A forced static backend
without a linked kernel set, or a forced WebGPU backend without a host or
adapter, gives a `Gpu` that is not `gpu_ok`, and so does `NURL_GPU=cuda`
without a device: standard error says once whether the program is linked
without CUDA, the driver or the device is missing, or the driver refused.
Where nothing is forced, the CPU backend takes CUDA's place.

**CUDA (0).** Kernels are compiled at run time by NVRTC to a
device-specific CUBIN (PTX when that fails) and run through the CUDA Driver
API, bound from NURL in `src/cuda.nu`. A device without NVRTC selects the
CPU backend with a message, unless `NURL_GPU=cuda` insists on CUDA.

**CPU (1).** The same CUDA-C kernels run on the host: each is wrapped in a
compatibility shim (`blockIdx`, `threadIdx`, `blockDim`, `gridDim` as
thread-locals; `__global__` and `__device__` as no-op macros) and a
generated grid loop, compiled to a shared object by the host C++ compiler
(`$CXX`, else `c++`; `clang++` on Windows), loaded with `dlopen` and run
with OpenMP across cores. A kernel that uses `__shared__` and
`__syncthreads()` runs each block's threads as fibers on one host thread.
`expf`, `logf`, `powf`, `sinf`, `cosf`, `tanhf`, `erff`, `log1pf` and
their relatives come from a deterministic implementation in double
precision, so a kernel gives the same bits on every host.

**Static (2).** Precompiled kernels linked into the binary (a generated
`kernels_static.c`; the `onnx` package's `tools/gen_static_kernels.nu`
writes one), for wasm builds and sealed binaries with no compiler and no
CUDA. `gpu_compile` looks a kernel up by name.

**WebGPU (3).** In a wasm module, a fixed set of WGSL kernels
(`web/kernels_wgsl.js`) runs through `navigator.gpu`, driven by host
imports the JavaScript embedder implements (`web/webgpu.js`, for a browser
worker or Deno). Device memory is a `GPUBuffer`; a buffer's handle is its
id shifted up 32 bits, so a view (handle plus byte offset) names the same
buffer at that offset. The readback (`mapAsync`) is bridged with Asyncify
so `gpu_download` is synchronous: build with `--asyncify-imports
env.wgpu_download` (`web/wgpu_asyncify.c` provides the unwind stack).
Kernels are looked up by entry name (a `gpukit` checked kernel by its name
without the `__gk<hash>` suffix), and `gpu_open` probes the set's sentinel
entry `GPU_WGSL_SENTINEL`. Each entry states the C parameter list it
implements (`sig`) and its buffers' WGSL names (`names`); the bindings and
argument decoding are generated from them, and the `onnx` package's
`tests/wgsl_census_test.nu` checks the set against that executor's kernel
census.

**Linking.** `nurl.sh` links `-lcuda` / `-lnvrtc` only when a program
references those symbols. Where libcuda or libnvrtc is absent, it links
`stdlib/cuda_stubs.o` / `stdlib/nvrtc_stubs.o` instead, whose functions
all fail, so the program links, loads and runs on the CPU backend.
`NURL_GPU_STUBS=1` links the stubs on any host, for a CPU-only binary.
libcuda ships with the NVIDIA driver; NVRTC (`libnvrtc`) comes with the
CUDA toolkit.

## API

`src/gpu.nu`. Functions marked `raw` trust their caller for what the
compiler cannot check (kernel source is sound, an address is live device
memory of the size a kernel indexes), so only an `unsafe` function may call
them; the `// SAFETY:` above each says what it requires. `Gpu`, `GpuKernel`,
`GpuBuffer`, `GpuTimer`, `GpuGraph`, `GpuCopy` and
`GpuPinned` are `raw` structs: a `GpuBuffer` comes from `gpu_alloc`, never from a
number. Everything else is safe to call.

What the device does after a call has returned holds what it uses: a `GpuXfer`
the memory and the buffers of its copies, a `GpuReading` the memory it reads
into, a `GpuGraph` the kernels in it and the buffers named to
`gpu_launch_held`. Device memory, page-locked memory and modules are released only
once every kernel under way is over, and never where nobody can say so: a device
that has failed keeps what its work has.

| function | purpose |
|---|---|
| `gpu_device_count → i` | CUDA devices visible to the process |
| `gpu_best_device → i` | `$NURL_GPU_DEVICE`, else the device with the highest compute capability (ties by memory) |
| `gpu_open ordinal → Gpu` | open a device (or the backend chosen above) and retain its primary context |
| `gpu_ok` / `gpu_name` / `gpu_sm_count` / `gpu_compute_cap` / `gpu_mem_free` / `gpu_mem_total` | status and device facts (0 where a backend has none) |
| `gpu_backend` / `gpu_is_cpu` / `gpu_force_static` / `gpu_force_webgpu` | the backend |
| `gpu_compile g src name → GpuKernel` (`raw`) | compile and load an `extern "C" __global__` entry; `gpu_kernel_ok` is false on an error (logged on stderr) |
| `gpu_alloc g bytes → GpuBuffer` | device memory (`dptr` 0 when the allocation failed) |
| `gpu_buffer_sub b off bytes` | a view of part of `b` that keeps `b`'s memory alive |
| `gpu_buffer_view g dptr bytes` (`raw`) | an unowned view of memory something else keeps alive |
| `gpu_host_alloc bytes → GpuHost` | zeroed host memory; `gpu_host_set_f32` / `get_f32` / `set_i32` / `get_i32` are bounds-checked |
| `gpu_host_f32` / `gpu_host_u8` | the host buffer as a checked `Slice` view |
| `gpu_host_of_vec v` / `gpu_host_fill_f32 n fill` | a host buffer from a byte `Vec` (no copy), or filled by a closure |
| `gpu_upload_host` / `gpu_download_host` | whole-buffer copies; a host buffer of another size is refused (-1) |
| `gpu_upload_vec` / `gpu_download_vec` / `gpu_upload_bytes` / `gpu_download_bytes` | the same with a byte `Vec` or a checked view |
| `gpu_bytes_f` / `gpu_bytes_i` / `gpu_bytes_f32` | a view of numbers as the bytes they are, for those |
| `gpu_upload_views g dsts srcs` | many views into many buffers in one staged pass |
| `gpu_upload_batch g items` (`raw`) | many host spans (`GpuCopy { dptr host bytes }`) into buffers of `g` in one pass through the pinned staging pair; `gpu_staging_free` releases the pair |
| `gpu_upload dst host` / `gpu_download host src` (`raw`) | copies from or to an address |
| `gpu_pinned g bytes → GpuPinned` | page-locked host memory the device copies to and from by itself (plain memory on the CPU backend); `gpu_pinned_ok` / `gpu_pinned_bytes` / `gpu_pinned_share` / `gpu_pinned_none`. The system can neither swap it out nor reclaim it: ask `sys_mem_available` first |
| `gpu_xfer g ups dns → GpuXfer` | copies between it and device buffers (`GpuPinCopy { dev host off }`), up and down at the same time and beside running kernels, started behind the work already submitted; `gpu_xfer_wait` finishes them (so does the last owner; `gpu_xfer_over` says that none runs, refused or not). A transfer keeps both sides of its copies alive; one that does not fit, or an upload and a download that share bytes, refuses the whole set |
| `gpu_pinned_addr g h → i` | where kernels find that memory: they read and write it over the bus (0: they cannot) |
| `gpu_pinned_buffer g h off bytes → GpuBuffer` | part of that memory as a buffer, which holds it |
| `gpu_pinned_i64 h off` / `gpu_pinned_put_i64 h off x` | a word of it, read or written by the host; outside it panics |
| `gpu_mark g → GpuMark` | a point behind the work submitted so far, started graphs included; `gpu_mark_wait` waits for it while the device goes on, `gpu_mark_share` holds it once more |
| `gpu_xfer_after g mark ups dns → GpuXfer` | `gpu_xfer` that begins at the mark: copies beside kernels already under way, which must neither read nor write what is copied |
| `gpu_xfer_behind g first ups dns → GpuXfer` | `gpu_xfer` that begins behind the uploads of the transfer `first`: a download over what they were read from, say |
| `gpu_pinned_read h reads nt → ( Vec i )` | a file read into it by `nt` threads (`GpuPinRead { at f off n }`, a `PFile` range each): the bytes each read got, -1 for a failure; reads that overlap or do not fit are refused |
| `gpu_pinned_read_start h reads nt → GpuReading` | `gpu_pinned_read` that returns at once; `gpu_pinned_read_over` asks, `gpu_pinned_read_wait` waits (so does the last owner) |
| `gpu_dtod dst src` (`raw`) | device to device, peer to peer across devices |
| `gpu_host_register p bytes` (`raw`) / `gpu_host_unregister p` | page-lock one host range (a mapped file) for direct DMA |
| `gpu_arg_buffer` / `gpu_arg_i32` / `gpu_arg_i64` / `gpu_arg_f32` | encode one kernel argument |
| `gpu_launch k grid block args → i` (`raw`) | a 1-D launch of `grid` blocks of `block` threads |
| `gpu_launch_held k grid block args held cells → i` (`raw`) | the same, naming the resources a graph being captured is to hold; `gpu_recording g` says whether one is, on `g`'s device |
| `gpu_grid n block → i` | ceil(n / block) |
| `gpu_sync g → i` | wait for submitted work (0 on success) |
| `gpu_bind_thread g → b` | make the CUDA context current on the calling thread (contexts are thread-local) |
| `gpu_timer_new` / `gpu_timer_mark` / `gpu_timer_ns` | CUDA events; 0 on other backends |
| `gpu_graph_begin` / `gpu_graph_end` / `gpu_graph_launch` | capture launches into a CUDA graph and replay them with one call; CUDA only |
| `gpu_graph_start g x` / `gpu_graph_wait g` | the same without waiting: the host goes on, and every other operation but a `gpu_xfer_after` waits for the graphs started before it; or wait here |
| `gpu_graph_behind g x → b` | graphs started from here on begin, on the device, once the uploads of the transfer `x` are over; the host waits for neither. For graphs only: `gpu_launch_behind`, or `gpu_xfer_wait`, before a launch that reads what it brings |
| `gpu_launch_behind g x → b` | the same for every launch from here on, a graph or not; where only graphs follow, `gpu_graph_behind`, for to start one the host waits for the launches before it |
| `gpu_close` / `gpu_free` / `gpu_kernel_free` / `gpu_host_free` / `gpu_timer_free` / `gpu_graph_free` | early release (optional) |

Results are 0 on success unless stated. Every handle is a small value
struct whose raw fields (`. b dptr`, `. k func`) can be read freely and
whose `own` field holds the resource: every copy is the same resource, and
its last owner releases it (device memory freed, module unloaded, event or
graph destroyed, context retain released). Each resource also holds its
context, so a buffer may outlive the `Gpu` it came from.

**Kernel arguments.** `gpu_launch` takes a `Vec i` built with the
`gpu_arg_*` encoders, one value per `i64` cell, and passes CUDA the
`void**` array pointing at the cells; the CPU backend receives the same
array. A `float` parameter must be encoded with `gpu_arg_f32`, which
stores its 32-bit IEEE-754 pattern.

## Kernel cache

Compiled kernels are cached on disk, keyed by the BLAKE3 hash of the
source and the target: `cuda-sm<cc>-<hash>.cubin` (or `.ptx`) for a CUDA
device of compute capability `cc`, `cpu-<hash>.so` (`.dll` on Windows) for
the CPU backend, whose key includes the compiler flags. The directory is
`$NURL_GPU_CACHE`, else `$XDG_CACHE_HOME/nurl-gpu`, else
`~/.cache/nurl-gpu` (`%LOCALAPPDATA%\nurl-gpu` on Windows for the CPU
backend). Entries are written to a temporary file and renamed, so
concurrent processes are safe.

## Environment

| variable | effect |
|---|---|
| `NURL_GPU` | `webgpu`, `static` or `cpu` forces that backend; the checks run in the diagram's order, WebGPU (`gpu_force_webgpu` or `webgpu`), then static (`gpu_force_static` or `static`), then CPU, so the first that applies wins; `cuda` insists on CUDA: without a device or a context `gpu_open` gives a `Gpu` that is not `gpu_ok`, and without NVRTC every compile fails |
| `NURL_GPU_DEVICE` | the ordinal `gpu_best_device` returns |
| `NURL_GPU_CACHE` | the kernel cache directory; `off` disables the cache |
| `NURL_GPU_DUMP` | a directory: every CUDA kernel's source is written there as `<name>.<hash>.cu` |
| `CXX` | the CPU backend's C++ compiler |
| `NURL_GPU_STUBS` | at link time (`nurl.sh`): link the CUDA stubs even where libcuda exists |

## Limits

- Launches are 1-D (`grid` × `block` along x).
- Timers and graphs exist only on CUDA.
- What host memory holds while something else writes it is any mixture of the
  old and the new: nothing keeps two threads that share a `GpuHost`, a
  `GpuPinned` or (on the CPU backend) a `GpuBuffer` from writing it at once, nor
  the host from reading what a transfer still brings. `gpu_xfer_wait`,
  `gpu_mark_wait` and `gpu_sync` say when it is whole. A single word through
  `gpu_pinned_i64` / `gpu_pinned_put_i64` is always one or the other.
- The CPU backend needs a C++ compiler on `PATH` at run time (cached
  objects are reused).
- The WebGPU and static backends run only the kernels in their sets.

## Tests

- `tests/gpu_test.nu`: argument encoding, grid arithmetic, the backend
  choice, the deterministic math checksums on the CPU backend, and
  checks on a CUDA device, which skip without one.
- `tests/holes_test.sh`: each `tests/holes/*.nu` is safe code reaching for
  memory it does not own through the package; each must be refused by the
  compiler with the one error it names (`// REFUSED:`) and build once its
  functions are `unsafe`, or, where marked `// RUNS:`, stop with a bounds panic.
- `tests/sim/`: a stand-in for the CUDA driver and NVRTC, which runs kernels on
  the host, starts every piece of work late, and ends the program at the first
  use of memory, a module or an event that is gone. `eval
  "$(tests/sim/build.sh DIR)"` makes the builds and runs after it use it; the
  `gpukit` package's `tests/stand_in_test.sh` runs both packages' checks there.
- `tests/webgpu_copy_test.mjs`: the WebGPU host's buffer copies, with `node` alone.
- `tests/webgpu_test.sh`: that, then every WGSL kernel on a real WebGPU device (Deno,
  or headless Chrome through `tests/webgpu_chrome.mjs`, on a GPU or
  SwiftShader) against a JavaScript reference of its CUDA-C; skips without
  either.
