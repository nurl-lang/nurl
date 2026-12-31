# Changelog

## [0.19.13] — 2027-01-01

### Changed

- **Breaking:** `NURL_GPU=cuda` without a CUDA device opens no device (`gpu_ok` is
  F), as `NURL_GPU=static` and `NURL_GPU=webgpu` do without theirs, and standard
  error says why: the program is linked without CUDA, there is no driver or device,
  or the driver refused. It computed on the CPU and said nothing. A run that may
  use either leaves `NURL_GPU` unset. `gpu_pick_backend` answers 0 (CUDA) for no
  device where CUDA is insisted on. (AGORA-2229)

## [0.19.12] — 2026-12-31

### Fixed

- Memory may be made, released and waited for while a CUDA graph is captured, as
  0.19.11 promised. On a real driver the first such call was refused and the graph
  was lost (`gpu_graph_end` gave none): the capture was opened in the thread-local
  mode. It is relaxed now, and `gpu_sync` waits for the package's own streams
  instead of the context, which a driver refuses in any mode. (AGORA-2230)
- `tests/sim`, the stand-in for the driver, refuses what a driver of API 13.2
  refuses during a capture, in each of the three modes, and loses the graph.

## [0.19.11] — 2026-12-30

What the device still uses is held, whatever a program lets go of. No signature
changed; `gpu_upload`, `gpu_download` and `gpu_host_register` are `raw`, as
their callers always had to vouch for the address.

### Fixed

- A captured graph holds its kernels and the memory its launches used. Launching
  one after a kernel or a buffer had gone ran code and wrote memory that was
  freed.
- Page-locked memory and modules are released once every kernel under way is
  over, in every context. Only started graphs were waited for, so the last owner
  of a `GpuPinned` could unlock and free memory a launched kernel was writing.
- A transfer or a staged upload of which the driver refuses one copy waits for
  the copies it had started, also while a graph is being captured.
- A transfer, `gpu_graph_behind`, a timer mark and a batch of uploads made while a
  graph is being captured are no part of the graph. Their events went into it.
- A capture is its own device's. While one was open, launches on every other
  device were sent to its stream and failed, and `gpu_graph_end` on another device
  closed it.
- Device memory is freed once the kernels under way are over; what the driver's
  documentation says of a free does not include that wait. Where a wait fails
  (a device that has failed), nothing the work may still use is released:
  memory, module, graph, page lock and context stay.
- `gpu_dtod` between ranges that overlap goes through memory of its own, and on
  WebGPU so does one between two parts of a buffer, which WebGPU refuses.
- What is asked of a `Gpu` that is not ok is asked of no device: a timer, a graph,
  `gpu_sync` and the memory figures went to the one bound last.
- Two threads that launch at once each have their own argument layer. They shared
  one, and a kernel could start with the other's arguments.
- `gpu_open` of a device that is not there, beside one that is open, gives a `Gpu`
  that is not ok. It switched the process to the CPU backend, which took the
  addresses of the live buffers for the host's.
- Copies on the CPU backend may overlap.
- A cached PTX file that does not end in a zero is not handed to the driver.

### Changed

- The backend chosen, the captured stream, the staging pair and what a graph is
  to hold are out of a program's reach: safe code could assign the globals.
- A buffer of the CPU backend starts as zeros, and so does page-locked memory.
  A failed `gpu_alloc` has no bytes.
- An upload of 64 MB or more goes through the same staged stream as a batch.

### Added

- `gpu_xfer_over x`: no copy of a transfer is under way any more, whether each
  could run or not.
- `gpu_pinned_buffer`: part of page-locked memory as a buffer that holds it.
- `gpu_download_bytes`, `gpu_bytes_f`, `gpu_bytes_i`, `gpu_bytes_f32`,
  `gpu_launch_held`, `gpu_recording`.
- `tests/sim`: a stand-in for the CUDA driver.

## [0.19.10] — 2026-12-29

### Added

- `gpu_pinned_bytes_at` and `gpu_pinned_f32_at`: a part of page-locked memory as
  the host reads and writes it, as bytes or as f32, so that the CPU can compute
  over what the device copies from.

## [0.19.9] — 2026-12-28

### Changed

- The kernels' math header compiles without a warning under GCC. No result changed.

## [0.19.8] — 2026-12-28

### Added

- `gpu_launch_behind g x` (AGORA-1933): everything launched from here on,
  kernels one by one as well as graphs, begins on the device once the
  transfer's uploads are there. The host waits for neither.

## [0.19.7] — 2026-12-23

### Added

- `gpu_graph_behind g x` (AGORA-1565): the graphs started from here on begin,
  on the device, once the transfer's uploads are there. The host launches them
  while the copies run and waits for neither.
- `gpu_xfer_behind g first ups dns`: a `gpu_xfer` that begins behind another's
  uploads, whatever else is under way.

## [0.19.6] — 2026-12-23

Requires NURL 0.106.0 (a CUDA stub for `cuMemHostGetDevicePointer`).

### Added

- **Graphs the host does not wait for** (AGORA-1523). `gpu_graph_start g x`
  launches a captured graph and returns; it runs behind the graphs started
  before it. Whatever else is done on the device — an upload, a download, a
  copy, a launch, a capture, a free, `gpu_sync` — waits for them first by
  itself, so a program that starts instead of launching reads the same results.
  `gpu_graph_wait` waits and nothing else. `gpu_graph_launch` is the two in one,
  as before.
- **Marks**: `gpu_mark g` is a point behind the work submitted so far, started
  graphs included; `gpu_mark_wait` waits for it while the device goes on with
  what came after. `gpu_xfer_after g mark ups dns` is a `gpu_xfer` that begins at
  the mark instead of behind everything submitted: copies beside kernels that
  are already under way.
- `gpu_pinned_addr g h`: where kernels find page-locked memory. They read it
  at the rate of a copy (12.2 GB/s on a PCIe 3.0 x16 link). `gpu_pinned_i64` and
  `gpu_pinned_put_i64` read and write a word of it from the host, checked.

## [0.19.5] — 2026-12-22

Requires NURL 0.106.0 (`PFILE_READ_DIRECT`).

### Added

- **Transfers that run beside the kernels** (AGORA-1429). `gpu_pinned g
  bytes` is page-locked host memory; `gpu_xfer g ups dns` starts copies
  between it and device buffers, up and down at the same time, behind the
  work already submitted and beside what is submitted next;
  `gpu_xfer_wait` finishes them. Every range is checked against both sides
  before anything is submitted, an upload and a download that share bytes
  are refused (nothing orders the two), and a transfer keeps the memory and the
  buffers of its copies alive until it is over, so no copy runs into memory
  that was let go. On a PCIe 3.0 x16 link: 12.3 GB/s up, 11.9 down, 17.2
  both at once. On the CPU backend the copies are done by the call.
  The memory is faulted in as the process's own and then registered: the
  driver's lock is held 0.1 s a GiB, where `cuMemHostAlloc` held it for
  0.35 s, in which no other thread's launch gets through.
- `gpu_pinned_read h reads nt`: ranges of files read into such memory by
  `nt` threads; reads that overlap, or do not fit, are refused.
  `gpu_pinned_read_start` returns at once, `gpu_pinned_read_over` asks and
  `gpu_pinned_read_wait` waits: a disk works beside the kernels.

## [0.19.4] — 2026-12-19

Requires NURL 0.91.0.

### Changed

- README.md describes the package as it is: the four backends and how `gpu_open` chooses one, the whole public API with what is `raw`, the kernel cache's file names and directories, the environment variables, the stub linking, limits and the tests; a compiling example that runs on the CPU backend. The stale "v0.1.0 PoC" status, roadmap and design notes are removed. The header comment of `src/gpu.nu` names the four backends, and the comments of `gpu_open`, `gpu_compile` and the kernel cache sit on their functions and match them. No code changed.

## [0.19.3] — 2026-12-18

Requires NURL 0.91.0.

### Removed

- `gpu_vmm_*` (0.19.2, never published, AGORA-1344): nurllama's growing
  context now makes its buffers anew instead (gpukit's safe `gk_dbuf_new`),
  so the package's driver layer keeps the unsafe surface it had — the
  cuMem* bindings and their owner are gone.

## [0.19.2] — 2026-12-18

Requires NURL 0.91.0.

### Added

- **Growable device memory** (`gpu_vmm_reserve`, `gpu_vmm_commit`,
  `gpu_vmm_trim`, `gpu_vmm_committed`, `gpu_vmm_ptr`, AGORA-1341): an
  address range reserved once whose backing grows and shrinks at its end
  in chunks (CUDA's virtual memory management: cuMemAddressReserve /
  cuMemCreate / cuMemMap / cuMemSetAccess / cuMemUnmap). The address
  never moves, so a buffer over it — and every recorded launch and CUDA
  graph that reads it — stays valid while memory is added or given back.
  CUDA only: elsewhere a reservation is refused and the caller allocates
  as before. The FFI and the reservation's owner (`GpuVmmImpl`, whose drop
  unmaps every chunk and frees the range) are the package's raw driver
  layer, as its other CUDA bindings. `tests/gpu_test.nu` (`[vmm]`):
  reserve, commit, the address stays, bytes survive a growth and a trim
  of what came after, a commit past the reservation is refused.

## [0.19.1] — 2026-12-07

### Fixed

- `gpu_graph_begin`'s one-capture check, the driver's begin and the
  publish of its stream are one step under a lock, so two threads on two
  devices cannot both pass the check and both open a capture.
  `gpu_graph_end` reads and clears the capture under the same lock.
- README: `gpu_upload_batch` and `gpu_buffer_view` are listed with the
  `Gpu` they take since 0.18.0.

## [0.19.0] — 2026-12-05

### Added

- `gpu_compute_cap g`: the device's compute capability as major·10 + minor
  (89 for an RTX 4090, 52 for a GTX 970), 0 off CUDA. What a kernel family
  keys on — the tensor cores' `m16n8k16` MMAs exist from 80.

### Fixed

- `gpu_graph_begin` refuses (F) while another capture is open: a second
  begin, on another device, replaced the stream launches ride and the
  first capture was never ended. One capture at a time per process.

## [0.18.0] — 2026-12-05

Several devices in one process. Every call made through a handle now binds
the context that handle lives in, so nothing relies on whichever context
the thread last had current — with two devices, an allocation, a launch or
a copy for one used to land on the other.

### Changed (breaking)

- A `GpuBuffer` and a `GpuKernel` carry their context (`ctx`). Uploads,
  downloads and launches bind it first; allocation, compiling, sync,
  memory queries, timers and graphs bind the `Gpu`'s; a resource let go
  binds its own before the driver frees it.
- `gpu_buffer_view g dptr bytes` takes the `Gpu` whose memory the view is
  (was `gpu_buffer_view dptr bytes`).
- `gpu_dtod dst src` copies from a `GpuBuffer` (was a raw source address).
  `-1` when `src` holds fewer bytes than `dst`. Across two devices it is a
  peer copy (`cuMemcpyPeer`, staged through the host where the devices
  have no peer access), ordered after all work already submitted on either
  device and before any submitted after it.
- `gpu_upload_batch g items` and `gpu_upload_views g dsts srcs` take the
  device the destinations are on; `gpu_upload_views` refuses a buffer of
  another one.
- Each context captures and launches its graphs on a stream of its own (a
  stream belongs to one context). A context reset by its last release
  forgets its stream, so one retained again gets a new one.
- The pinned staging pair and a registered host range are `PORTABLE`:
  pinned for every device's context.

Migration: pass the device to `gpu_buffer_view` / `gpu_upload_batch` /
`gpu_upload_views` (`gk_gpu kit` from gpukit); give `gpu_dtod` the source
buffer (`gpu_buffer_view g dptr bytes` over a raw address). gpukit 0.12.0
is migrated.

### Fixed

- A download through another device's current context answered success
  with stale bytes (measured: `cuMemcpyDtoH` returned 0, the data wrong).
  It cannot happen now: the transfer binds its buffer's context.

### Tests

- Two devices are tested through gpukit (its `tests/multidev.nu`), whose
  transfers, launches, copies and graphs are this layer's calls. A test
  here would need an `unsafe` function for its raw pointers and launches.

## [0.17.12] — 2026-12-04

### Added

- `gpu_sm_count`: the device's streaming multiprocessors (CUDA attribute
  `MULTIPROCESSOR_COUNT`; 0 on the CPU and WebGPU backends) — what a
  persistent kernel sizes its grid by. nurllama's stream-K GEMM is the
  first user.

### Changed

- A captured graph is uploaded to the device once, when it is
  instantiated (`cuGraphUpload`): a 1000-node graph's every launch paid
  ~0.44 ms of host time for it before. Needs a toolchain whose
  `cuda_stubs` carries `cuGraphUpload` (added alongside) to link where
  there is no CUDA driver.
- `gpu_graph_launch` first drains the legacy stream: the graph's own
  stream is non-blocking, so an upload the graph reads (a pageable
  `cuMemcpyHtoD`, which may return before its DMA lands) was not ordered
  before it.

## [0.17.11] — 2026-12-02

### Added

- `NURL_GPU_DUMP=<dir>` keeps every CUDA kernel's source as
  `<dir>/<name>.<source hash>.cu` when it is loaded — to read what a
  generator wrote, or to compile it with `nvcc -Xptxas -v` and see its
  registers. Two sources of one entry name both stay; a dump that cannot
  be written is reported on stderr and the compile goes on.

## [0.17.10] — 2026-12-01

### Fixed

- **A copy to or from a CPU-backend buffer moves every byte.** The CPU
  backend's upload and download copied `bytes / 4` 32-bit words, dropping
  the last 1–3 bytes of a range that is not a whole number of words. A
  GGUF weight uploaded through a half or byte view is `nbytes` long, which
  is 2 mod 4 whenever the block size is (Q4_0, IQ4_NL: 18 bytes; Q5_0: 22;
  Q3_K: 110; Q6_K: 210) and the block count is odd — the tensor's last
  block then read what the pool had left in its final two bytes: for Q3_K
  its scale, so the last output row came out as noise, differently on
  every run. Only the CPU backend; CUDA copied every byte. Found by
  nurllama's `tests/quant_mv_test.sh`.

## [0.17.9] — 2026-11-28

### Fixed

- **A double kernel on the CPU backend gives the same bits on every host**
  (AGORA-568). 0.17.8 did this for the float functions; a kernel's `exp`,
  `log`, `pow`, `sin`, `cos`, `tanh`, `erf`, `erfc`, `expm1` and `log1p`
  of a double still came from the host's libm. They now come from
  `stdlib/nurl_detmath.h`, which `cpu_detmath` carries as text
  (`tools/gen_detmath.py` copies it; CI checks the copy): musl's
  table-driven `exp`, `log` and `pow` on their paths without fma, and
  fdlibm's others, using IEEE + − × ÷ only. tanh is fdlibm's above 0.55
  with its division compensated, and its Taylor series below, where
  fdlibm's form was up to 2 ulp off. Against a 64-bit-mantissa reference
  over 8 million samples each, the largest errors are exp 0.507, log
  0.517, pow 0.509, sin 0.768, cos 0.783, tanh 0.816, erf 0.994, expm1
  0.819 and log1p 0.863 ulp, and erfc 2.89 ulp near 2 (glibc's is 3.46).
  The NURL runtime's `float_exp` and `float_log` run the same code, so a
  CPU-backend kernel equals `grad`'s CPU tape bit for bit on every host,
  and the tape and the fused kernels of `grad`'s gpfuse test now give the
  same digest on Linux and on Windows (they differed). `expm1f` and `erfcf`
  join the float set as the double function rounded once. In
  C (the static backend), `exp`, `log`, … of a float are the float
  functions, as in CUDA and in the C++ backend, through `_Generic`; the
  static file also turns fma contraction off for GCC and clang, as the
  JIT backend's -ffp-contract=off does.
  Kernel time on 4M elements, 16 threads (best of 9, median of three
  alternated rounds), main → this: an exp/log kernel (gpfuse's ops)
  12.8 → 10.2 ms on Linux (g++, glibc) and 11.6 → 9.8 ms on Windows
  (clang++, UCRT); sin + cos 5.3 → 5.7 ms and 6.8–8.1 → 7.5–7.8 ms;
  pow + tanh + erf 8.1 → 8.9 ms and 8.6–9.3 → 10.1–11.1 ms (glibc's and
  UCRT's use fma, which these cannot without giving other bits on a host
  that lacks it). A kernel that calls them compiles 20–90 ms slower the
  first time (they are inlined where libm was called); the object is
  cached after that.
  Rare paths (log near 1, exp's overflow and underflow, the Payne–Hanek
  reduction) are functions of their own, so a loop that inlines log is not
  turned into straight-line code that runs both paths.

## [0.17.8] — 2026-11-11

Requires NURL 0.91.0 (stdlib/std/sysinfo.nu's `sys_os` and host memory;
the NVRTC stubs' `nvrtcVersion`).

### Fixed

- **The CPU backend gives the same bits on every host** (Agora #548). A
  kernel's `expf`, `logf`, `powf`, `sinf`, `cosf`, `tanhf`, `erff` and
  `log1pf` came from the host's libm, and glibc, UCRT and macOS round them
  differently: nurllama's tiny glm_moe_dsa checkpoint gave logits up to
  2.4e-6 apart on Linux and Windows. They now come from `cpu_detmath`,
  pushed after the shim and before every kernel (and into the static
  header's output). Each is computed in double with IEEE + − × ÷ only
  and rounded once to float. sin and cos reduce by an exact three-part
  Cody–Waite below 2^19 and by an integer Payne–Hanek above. The results
  are the correctly rounded float in all but a few of 8 million sampled
  inputs (against the host's double functions). In C++, `exp`, `log`, …
  of a float are the float functions, as in CUDA. The checkpoint's
  154 880 logits are now byte-identical on Linux and Windows, as are a
  2-million-input hash of every function across clang++, g++, -O0 and
  -O3. Warm `logits` time is unchanged: Linux 804 → 779 ms (interleaved
  best of 8), Windows 1531 → 1495 ms (best of 5). expf, logf, powf,
  tanhf and log1pf are faster than glibc's; sinf and cosf are 1.4–2×
  slower in isolation.

- **A CUDA device with no NVRTC runs on the CPU backend** (Agora #549).
  On a driver-only host (WSL, or a box with the NVIDIA driver and no CUDA
  toolkit), nurl.sh links the NVRTC stubs, and `gpu_open` still took CUDA
  because a device and a context were there. Every `gpu_compile` then
  failed (`[gpu/cuda] nvrtcCreateProgram failed`), so the program had a
  GPU it could not use where a working CPU backend was one choice away.
  `gpu_open` now asks `nvrtcVersion` once (the stubs answer with an
  error). A device with no compiler for its kernels opens the CPU backend
  and says so in one line. `NURL_GPU=cuda` insists on CUDA, the old
  behaviour. The choice is `gpu_pick_backend device nvrtc insist`, and
  tests/gpu_test.nu covers it with no GPU. On WSL with an RTX A2000 and
  no NVRTC, gpu_test went from 3 FAILED to ALL PASS.

- **The CPU backend runs on native Windows** (Agora #547). It could not
  compile a single kernel there: `cpu_compile` handed system() a POSIX
  shell line (`${CXX:-c++} … -fPIC -shared -o k.so`), which cmd.exe does
  not understand, and a block with a `__syncthreads()` ran its threads as
  ucontext fibers, which Windows does not have. The compiler is now
  `$CXX`, else `c++`, or `clang++` on Windows. On Windows the line is
  cmd.exe's (quoted paths, no `-fPIC`), the object is a DLL that exports
  `__cpu_launch`, OpenMP is clang's libomp, and the cache lives in
  `%LOCALAPPDATA%
url-gpu`. A block's threads run as Win32 fibers, one per
  thread slot, made once per host thread and reused by every block. The
  barrier scheduling is now one `__nurl_run_block` in the kernel header
  for both platforms, so the generated launcher is the same text
  everywhere. Linux kernels and their speed are unchanged (nurllama's
  tiny MoE logits are byte-identical to 0.17.7's; warm run median 28.0 →
  28.2 ms, inside the noise).
- **`gpu_mem_free` / `gpu_mem_total` know the host's memory on Windows and
  macOS.** The CPU backends read `/proc/meminfo`, so they answered 0 on
  every other system, and nurllama computed room for "-21845 routed
  experts". They now ask `sys_mem_available` / `sys_mem_total`:
  MemAvailable on Linux, GlobalMemoryStatusEx on Windows, the VM page
  counts on macOS and FreeBSD. 0 still means "cannot say" (wasm).

## [0.17.7] — 2026-10-21

### Fixed

- **Uploading from a frozen buffer was refused.** The foreign declarations that only READ host
  memory — `cuMemcpyHtoD_v2` / `cuMemcpyHtoDAsync_v2`'s source, `wgpu_upload`'s host buffer,
  `nurl_peek_i32` / `nurl_peek_f32`'s base — did not say so, and an unmarked `*u` is taken to be
  written through. So `gpu_upload`, and every upload built on it (gpukit's
  `gk_dbuf_upload_bytes`), counted as changing its host argument, and the borrow checker
  refused an upload from an Arc's payload — a mapped checkpoint's tensor bytes — as a write to
  frozen memory: lingbot-map and map-anything stopped compiling. They are marked `in` now.
- `gpu_host_fill_f32 n fill`: `n` f32 cells, written by `fill` before the buffer becomes a
  `GpuHost`. A GpuHost's memory is the payload of the Arc its copies share, so writing through
  `gpu_host_f32`'s view of one is refused as a change to frozen memory; this builds the value
  first and wraps it whole.

## [0.17.6] — 2026-10-16

- **Fixed: every WebGPU build failed at run time** ("no WGSL kernel named gk32_gemm_tiled__gk…") since gpukit's kernels became checked kernels. The WGSL set (`web/kernels_wgsl.js`) still held the raw kernels' names and parameter lists. Its entries are now keyed by a checked kernel's base name (the entry name without its `__gk<16 hex>` suffix; on a fixed kernel set a base name is one kernel), their `sig` is the checked parameter list — each buffer as `__gk_p<k>` and its length `__gk_n<k>`, then the scalars, then `__gk_end` — and a new `names` field gives each buffer's WGSL name, the binding the kernel's source reads it by. `const T* __restrict__` and `double` (a scalar's bits, rounded to f32) marshal; `resolve(name)` finds an entry. onnx's `tests/wgsl_census_test.nu` checks names, signatures and base-name uniqueness against the census, and tiny.onnx, tinyyolov2 (bit for bit) and yoloe-v8s-seg run on WebGPU against the native output.
- **Fixed: a view into a buffer was a bad buffer on WebGPU.** A WebGPU buffer's handle was its id, so a program's pointer-plus-offset view (onnx's zero-copy Split outputs) named another buffer, or none, and the kernels reading it failed: yoloe-v8s-seg did not run. A handle is now `id << 32` plus a byte offset; every host import (`wgpu_upload` / `_download` / `_dtod` / `_launch` / `_free`) decodes both, and a kernel reads and writes each buffer from its argument's offset (`p.off_<name>`, added to every access the generated WGSL makes). Distinct buffers no longer seem to overlap either: the handles a few apart used to span each other's bytes.
- **Fixed: two processes could cache each other's CPU kernel.** The CPU backend wrote a kernel's generated source to `/tmp/nurlcpu_<name>.cc`, a path every process shares, and compiled straight into the cache entry named by its own source's hash. Two processes compiling same-named kernels at once could build one's source into the other's cache entry, and every later run would dlopen a kernel whose arguments are not the ones its caller lays out. A process could also dlopen an entry another was still writing. Each compile now builds in its own directory (made with `fs_tempdir` inside the cache directory) and moves the object into the cache with an atomic rename. Four CPU-backend test processes building into one empty cache at once all pass. The build directory is removed afterwards.
- A host compile that fails prints the compiler's own message. It used to point at a shared `/tmp/nurlcpu_cc.log` and say "need a C++ compiler on PATH" for every failure, which a test harness took for a missing compiler and skipped. "No C++ compiler" is now said only when the shell finds none.
- Nothing in the package frees a string or a buffer by hand any more (48 `string_free` / `vec_free` calls in the cache-path, environment and compile code). Each was an owned temporary that is released at the end of its scope anyway; the cache paths, the compile path with and without the cache, and `gpu_best_device` behave as before.

## [0.17.5] — 2026-10-15

### Fixed

- **The driver layer was callable from safe code.** Twenty-three functions take a context, module, function, event, graph, stream or device address as a plain integer and pass it to the CUDA driver, or compile and load C code on the CPU backend. Any importer could call them from safe code: `( cpu_launch 4096 0 1 1 )` jumped to address 4096, and `( cuda_free p )` freed whatever `p` named. They are now `raw` (the caller vouches), so only `unsafe` code may call them: `cuda_ctx_bind`, `cuda_ctx_destroy`, `cuda_ctx_destroy_dev`, `cuda_dtod`, `cuda_dtoh`, `cuda_htod`, `cuda_htod_async`, `cuda_event_record` / `_sync` / `_elapsed_bits` / `_free`, `cuda_free`, `cuda_function`, `cuda_graph_launch` / `_free`, `cuda_launch`, `cuda_module_load` / `_unload`, `cuda_stream_sync`, `cpu_compile`, `cpu_launch`, `cpu_htod`, `cpu_dtoh`.
- The safe wrappers over them (`gpu_bind_thread`, `gpu_timer_mark`, `gpu_timer_ns`, `gpu_graph_launch`) take the unforgeable `Gpu` / `GpuTimer` / `GpuGraph` handles and vouch for what they pass. Every caller in the package tree already went through these wrappers or was `unsafe`.

## [0.17.4] — 2026-10-15

- CPU backend: a kernel is inlined into its launch loop (`__global__` is `always_inline inline` on the host).
  - The loop reads the arguments out of the parameter block once, not once per element.
  - It sets the block and grid coordinates that do not change once per host thread.
  - It walks (block, thread) as a collapsed loop instead of dividing per element.

  The kernel then reads the coordinates the loop just stored from registers, not thread-local storage, and the compiler vectorises what it can. Per-element arithmetic is unchanged, so results are bit-identical: gpukit's suite against numpy, anomaly's and arima's bit-identity gates, grad's parity tests and onnx's static backend all pass. A 4M-element f64 multiply runs 5× faster (1.45 s → 0.27 s for 50 calls), and 200 000 launches over 256 floats take 1.33 s instead of 1.55 s.

## [0.17.3] — 2026-10-15

- `__gpu_host_cell`, the bounds check every host-buffer cell access makes, is a plain function: it reads only the buffer's size and never needed `unsafe`. Found by stripping each remaining `unsafe` in gpu, gpukit and nwasm in turn and checking that the compiler still demands it. This was the only one it did not.

## [0.17.2] — 2026-10-15

- `gpu_buffer_sub b off bytes`: a bounds-checked sub-view of a buffer that shares its owner, so it stays valid however long it lives. `gpu_buffer_none` returns an empty buffer.
- `gpu_upload_views dsts srcs`: the batched upload (pinned staging, copy threads) from checked `Slice` views, each exactly its buffer's size. Safe, where `gpu_upload_batch` takes raw addresses.

## [0.17.1] — 2026-10-15

- The pinned staging pair is guarded by a lock. Staged uploads (`gpu_upload` of 64 MB and up, `gpu_upload_batch`) and `gpu_staging_free` take turns. Before, two threads uploading at once could fill the same staging buffer, and a free could land under a copy in flight. `gpu_staging_free` is therefore no longer `raw`: safe code may call it.
- `gpu_upload_bytes dst (Slice u)`: upload from a checked view of host bytes (a tensor in a mapped file). A view shorter than the buffer is refused.

## [0.17.0] — 2026-10-14

Requires NURL 0.73.0 (grammar v2.9 `raw`, `slice_window`).

### Fixed

- Safe code could reach memory it did not own through the package, six
  ways (each is now a probe in `tests/holes/`, run by
  `tests/holes_test.sh`): build a `GpuBuffer` from any number with a
  literal or `gpu_buffer_view`; copy device-to-device from any address
  (`gpu_dtod`); make an owner that frees an address it never allocated
  (`__gpu_res`); compile and launch arbitrary kernel source; and index a
  `GpuHost` past its end with `gpu_host_get_f32` / `gpu_host_set_f32` /
  `…_i32`, which were unchecked.

### Changed

- The handle structs (`Gpu`, `GpuKernel`, `GpuBuffer`, `GpuTimer`,
  `GpuGraph`, `GpuCopy` and the owner records behind them) are `raw`:
  only the package's own vouched code builds one.
- `raw` (the caller vouches, §3.3e): `gpu_compile`, `gpu_launch`,
  `gpu_buffer_view`, `gpu_dtod`, `gpu_upload_batch`, `gpu_staging_free`
  (it frees the pinned pair an upload on another thread may be using),
  `gpu_host_ptr`.
- `gpu_host_get_f32` / `gpu_host_set_f32` / `…_i32` panic on an index
  past the buffer, like `vec_at`. `gpu_host_alloc` zero-fills, so a read
  before the first write sees 0, never what the allocator last held; a
  negative size is an empty buffer, as it is for `gpu_alloc`.

### Added

- `gpu_host_f32` / `gpu_host_u8`: the buffer as a bounds-checked
  `Slice f32` / `Slice u` that lives no longer than the `GpuHost` (the
  borrow checker holds it). A loop over a window of it keeps its checks
  out of the loop and vectorises — the safe path is as fast as the
  pointer one or faster.
- `gpu_host_of_vec`: adopt a byte `Vec` as a host buffer, no copy.
- `gpu_upload_host` / `gpu_download_host`, `gpu_upload_vec` /
  `gpu_download_vec`: whole-buffer copies that refuse (-1) a host side of
  the wrong size or a failed allocation instead of reading or writing
  past it.

## [0.16.0] — 2026-10-12

Requires NURL 0.73.0, in which a field written through a raw pointer
drops what it held, a mutable module global may own a `String`, a `Vec`
or a handle, and a foreign function may take an `inout` parameter.
The published 0.15.0 does not compile under it.

### Changed

- The CUDA and NVRTC declarations take every result the driver writes
  through a pointer as an `inout` parameter: the wrappers pass a mutable
  binding, where each allocated a heap slot and released it by hand.
- `cuda_compile` and `cuda_compile_cubin` return the image as a
  `( Vec u )` (empty on failure), and `cuda_device_name` returns a
  `String`; each was raw memory its caller released. `cuda_compile_cubin`
  no longer takes a size out-slot: the `Vec` carries the length.
- The kernel launch's parameter block is an owned `Vec` module global,
  grown on demand, where it was a raw buffer kept as an address.
- Host allocations on the CPU backend are `Vec` buffers.

### Removed

- `cpu_malloc` and `cpu_free`.

## [0.15.0] — 2026-10-11

Requires NURL 0.73.0, which allows `mem_forget`, `mem_take` and the
`rcbox` primitives only in `unsafe` code and reads a null library-handle
literal as raw memory. The published 0.14.2 does not compile under it.

### Changed

- `GpuCtx` and `GpuRes` keep their state in an `Arc` (stdlib/std/arc.nu)
  instead of an `rcbox`. The share and drop hooks are ordinary safe
  functions — the Arc does the counting — and so are the constructors that
  build one from a whole value; every copy is still the same state, and
  its last owner releases it.
- 4 fewer functions are `unsafe` than in 0.14.2.
- The `own` field of `Gpu`, `GpuKernel`, `GpuBuffer`, `GpuTimer`,
  `GpuGraph` and `GpuHost` is `?GpuCtx` / `?GpuRes`: F for a view, a
  wrapped pointer or a failed allocation, where it held a null handle. The
  resource handle's own context is a `?GpuCtx` too.

## [0.14.2] — 2026-10-09

Requires NURL 0.72.0, which draws the raw-memory boundary at every call:
only an `unsafe` function may call one taking or handing back a raw
pointer (`*T`), build a library handle (a `Slice`, a `Vec`, …) field by
field, or call a C primitive that reads as far as its caller says. The
published 0.14.1 does not compile under 0.72.0. The functions that do
are declared `unsafe`. `/proc/meminfo` is scanned through a
bounds-checked `Slice` of its bytes (`slice_of_str`, `slice_byte`),
where `nurl_str_at` trusted the length its caller passed. No change in
behaviour.

Loops that walked a string with `nurl_str_get` — which measures the
string from its start on every call, so a scan is quadratic in the
string's length, and nurlc 0.72 warns about the shape — read through a
view measured once (`slice_of_str` + `slice_byte`). No change in
behaviour.

## [0.14.1] — 2026-10-07

Requires NURL 0.71.0, whose ownership rules are on by default: the
functions that work with raw pointers are declared `unsafe`, and values
are read before they move rather than after. The published 0.14.0 does
not compile under 0.71.0.

## [0.14.0] — 2026-10-03

**Nothing is released by hand.** Every handle is a small value struct
whose raw fields still read for free (`. b dptr`, `. b bytes`, `. k func`,
`. g dev`) and whose new `own` field holds the resource behind it:
`Gpu { ordinal dev ctx own }`, `GpuKernel { module func own }`,
`GpuBuffer { dptr bytes own }`. Every copy of one — a struct field, a Vec
element, a capture — is the same resource, and its LAST owner releases it
exactly as the explicit free did: device memory freed (CUDA, host RAM, or
the WebGPU buffer), the CUDA module unloaded, the event or graph destroyed,
and — with the context's last owner — the pinned staging pair given back
and the primary-context retain released. Every resource holds its context,
so a buffer may outlive the `Gpu` it came from and a context can no longer
be released under live memory. `gpu_close`, `gpu_free`, `gpu_kernel_free`,
`gpu_host_free`, `gpu_timer_free` and `gpu_graph_free` are optional early
releases of one owner.

API changes:

- `gpu_host_alloc i bytes → GpuHost` (was `*u`): `GpuHost { ptr bytes own }`,
  released with its last owner. `gpu_host_{set,get}_{f32,i32}` take the
  `GpuHost`; `gpu_host_ptr h` is the raw address for `gpu_upload` /
  `gpu_download`, `gpu_host_bytes h` its size; `gpu_host_none` is the
  not-allocated placeholder.
- `gpu_timer_new → GpuTimer` (was an `i` event); `gpu_timer_mark` /
  `gpu_timer_ns` take `GpuTimer`s; `gpu_timer_none`, `gpu_timer_ok`.
- `gpu_graph_end → GpuGraph` (was an `i` exec); `gpu_graph_launch` takes
  it; `gpu_graph_none`, `gpu_graph_ok`.
- `gpu_buffer_view dptr bytes` — an unowned `GpuBuffer` over memory
  something else keeps alive (what `@ GpuBuffer { dptr bytes }` was used
  for); `gpu_kernel_none` — the not-compiled kernel.
- `gpu_name` no longer leaks the device name on every call: it is read once
  at `gpu_open` and lives with the context (borrowed, as before).

**The WebGPU backend runs again — and its kernel set is held to the
executor.** `web/kernels_wgsl.js` was a hand-kept translation of onnx's
pre-0.7 kernels (`gemm`, `osigmoid`, `conv2d`, … with `int` parameter
cells); onnx moved onto gpukit's kernel library and now requests
`gk32_gemm_tiled`, `gk32_sigmoid`, … with `long long` cells, so every WebGPU
build (objdet's wasm module, yoloe-demo's WebGPU engine) failed at run time
with "no WGSL kernel named gk32_…" while every test stayed green.

- The set is now gpukit's kernels, one entry per kernel onnx's kernel
  census records (31). Each entry states the CUDA-C parameter list it
  implements (`sig`); the storage bindings, the uniform block, the
  bind-group layout and the decoding of the i64 argument cells are
  GENERATED from it by one rule (`CTYPES`: `const float*` → read-only
  `array<f32>`, `long long*` → `array<i32>` word pairs, `long long` → i32,
  …). Only the WGSL bodies are hand-written. onnx's
  `tests/wgsl_census_test.nu` fails, with no device, on a census kernel the
  set lacks, a `sig` that differs from the recorded parameter list, a type
  with no `CTYPES` row, or an entry the census no longer records.
- A null pointer argument (CUDA's `C!=0`) reaches the body as
  `p.nz_<name>`; a `long long` argument that does not fit the i32 WGSL
  computes in is refused (launch returns -3), never truncated. i64 index /
  token buffers compare all 64 bits (`gki_argmax`, `gk32_eosg`,
  `gk32_gather`).
- Pipelines use an explicit bind-group layout from the parameter list, not
  `layout: "auto"` (which drops a binding the body does not reference, and
  the launch's bind group then fails to match). WGSL compile / validation
  errors are logged with the kernel's name.
- `gpu_open`'s WebGPU probe compiles the set's sentinel entry
  `GPU_WGSL_SENTINEL` (`__nurl_wgsl_set`), not a kernel named `osigmoid`.
- `tests/wgsl_kernels_test.mjs` runs EVERY kernel (and fails on one without
  a case) through the real host imports — i64 cells in wasm memory, as a
  NURL module calls them — against JS references of the CUDA-C; the int64
  test is folded in. New `tests/webgpu_chrome.mjs` runs such a module in
  headless Chrome (puppeteer), so `tests/webgpu_test.sh` works without Deno:
  42/42 on Chrome's SwiftShader WebGPU, max relative error 2.7e-6.
- The host gains `readBuffer(id, bytes)` (a readback without Asyncify, for
  JS callers that can await).

**The static backend's probe no longer names a kernel.** `gpu_open` under
`NURL_GPU=static` checked for a kernel called `gemm` to tell a linked
`kernels_static.c` from runtime_core.c's weak stub — a name that belonged
to the onnx package's old kernel set, so a current set (gpukit's
`gk32_gemm_tiled`, …) read as "no static kernels linked". `cpu_static_registry`
now always emits a no-op row `CPU_STATIC_SENTINEL` (`__nurl_static_set`) and
that is what is probed. New `gpu_none` (a device that is not there, opening
nothing).

The CPU backend's C imports use the C ABI's `int`: `dlopen(…, i32 flags)`,
`dlclose → i32`, `system → i32`. An `i` (i64) in their place happens to work
on x86-64, but in a wasm32 module the call's operand type must match
wasi-libc's signature — every wasm build that linked this file (yoloe-demo's
in-browser engine) failed validation ("call[1] expected type i32").

## 0.13.1

Hand-written frees of the worker closures' environments removed; the environments are owned and dropped by NURL 0.67.0 (#1141).

## 0.13.0

- **`gpu_upload_batch`: many tensors, one streamed upload.** A model is a
  thousand tensors and most are a few megabytes — below the staged path's
  64 MB chunk, so each went up as its own synchronous copy out of pageable
  memory, the driver staging it through its own small pinned buffer on
  one thread. `gpu_upload_batch ( Vec GpuCopy )` takes the list as one
  byte stream: tensors are packed back to back into the pinned staging
  pair, four threads fill a chunk while the DMA of the previous one
  drains (each buffer waits on its own event, never on the stream), and
  one async copy per tensor goes out of the chunk. whisper large-v3's
  3.1 GB in 1,200 tensors: 0.65 s of one-copy-per-tensor became 0.53 s —
  which on the measuring machine (i7-5930K) is the page cache's own copy
  bandwidth, four threads or one. On the CPU and WebGPU backends the list
  is uploaded one entry at a time; on CUDA the plain path is the fallback
  when the pinned pair cannot be had.

- **`gpu_close` gives back the pinned staging pair.** The pair is
  allocated in the context being closed; a program that opens the device
  again — a server that unloads its model when idle — would otherwise
  hand the next upload two host buffers the driver no longer knows, and
  segfault inside the first `cuMemcpyHtoDAsync`. Found exactly that way
  (embed 0.4.0's first reload).

  Tried and rejected on the way: `gpu_host_register` over a file-backed
  `MAP_PRIVATE` mapping (the read-only flag exists for exactly this). The
  driver pinned pages at ~400 KB/s — two hours for a 3 GB model — with the
  process unstoppable (R state, ptrace could not attach) for the
  duration. The function stays for anonymous memory; do not hand it a
  file.

## 0.12.0

`gpu_free`, `gpu_kernel_free`, `gpu_host_free`, `gpu_timer_free` and
`gpu_graph_free` now take **`sink`** parameters, as do the backend frees
behind them — `cpu_free`, `cpu_module_free`, `cuda_free`,
`cuda_host_free`, `cuda_event_free` and `cuda_graph_free`.

The compiler-ownership hardening in the toolchain (#1107) reached these
signatures: a free function must consume the handle it releases, so the
checker can prove the caller cannot use it again. The change landed in the
monorepo at the time but this package was never republished, so the
registry has been serving 0.11.3 — the same version number, different
source — ever since. That is what this release closes.

For a caller the effect is the ownership rule, not the call: the value is
gone after the free, and using it again is now a compile error instead of a
use-after-free. Code that already treated it that way needs no edit.

## 0.11.3

- **The striped upload copy no longer leaks its closures.** `__gpu_par_memcpy`
  spawned its three stripe threads with the borrowing `thread_spawn` and
  never freed the closures' environments — three 16-byte blocks per large
  upload, found by LeakSanitizer while `packages/arima` was being sanitized.
  The stripes are now `thread_spawn_owned` (the runtime frees the env when
  the body returns), and a spawn that fails runs the stripe inline and frees
  the env by hand.

## 0.11.2

- **`cuInit` runs once per process.** The driver's contract calls it
  idempotent, and on a working CUDA install a second call is free. It is
  not free where the first one FAILS: in a sanitized build ASan's
  allocator makes the driver's setup return `CUDA_ERROR_OUT_OF_MEMORY`,
  and the second `cuInit` then blocks for exactly 180 seconds and leaves
  a 408-byte allocation behind. Any program that probes for a device and
  then opens one — `gk_open_best` is precisely that — paid it on every
  sanitized run. `cuda_init` now remembers its answer.
- **`gpu_bind_thread Gpu → b`** makes the device current on the CALLING
  thread. A CUDA context is thread-local state, so a program that opens
  the device on its main thread and launches from a worker got
  `CUDA_ERROR_INVALID_CONTEXT` out of every driver call with nothing to
  say why. The CPU/static/WebGPU backends have no such state and answer
  T, so a caller need not branch on the backend.

## 0.11.1

- `gpu_mem_free` / `gpu_mem_total`: device memory as the driver
  reports it (`cuMemGetInfo`); on the CPU backends host RAM from
  /proc/meminfo, and 0/0 where the question has no answer. Added for
  lingbot-map's out-of-memory preflight — a run that cannot fit should
  say so before its first allocation fails silently.

## 0.11.0

- **Event timers.** `gpu_timer_new/mark/ns/free` (and the `cuda_event_*`
  driver bindings under them) measure what the GPU did, not what the
  host asked it to do. A clock around an asynchronous launch times the
  launch; an event pair recorded on the launch stream times the work.
  Non-CUDA backends report 0 and every call is a no-op on a 0 handle, so
  a caller need not branch on the backend. This is what gpukit's
  per-kernel profiler is built on.

## 0.10.0

- **CUDA Graphs.** `gpu_graph_begin/end/launch/free`: capture a launch
  sequence once, replay it as ONE call — same kernels, argument values
  and order, bit-identical results, minus N launch round-trips. The
  capture stream is CU_STREAM_NON_BLOCKING (a blocking stream's implicit
  legacy-stream coupling fails captures with error 906) and capture mode
  is THREAD_LOCAL. Non-CUDA backends report unsupported and callers fall
  back to per-launch dispatch. `cuda_launch` now routes through a
  current-stream global so captured launches ride the capture stream.

## 0.9.1

- **The CPU backend honours the bit-exactness discipline.** The host shim
  now defines the CUDA round-to-nearest arithmetic intrinsics
  (`__dadd_rn/__dsub_rn/__dmul_rn/__ddiv_rn` and the `__f*_rn` float
  forms), so kernels written the aegpu way — explicit rounding, no fmad
  fusion — compile and run on this backend too; previously they only
  built under NVRTC. The backend also compiles kernels with
  `-ffp-contract=off`, so a plain `a*b+c` in kernel source cannot be
  fused into an FMA on hosts whose baseline has one (ARM64; x86-64 with
  -march) — one IEEE rounding per written operation, matching what the
  intrinsics promise.

## 0.9.0

- **Pinned-staged uploads.** `gpu_upload` copies of 64 MB or more go
  through two page-locked staging buffers with `cuMemcpyHtoDAsync`, so
  the host memcpy of chunk N+1 overlaps the DMA of chunk N, and the
  chunk memcpy itself runs as four parallel stripes (a single thread
  copying out of the page cache tops out around 5 GB/s, which — not
  PCIe — is the upload wall at model sizes). Serial fallback when
  thread spawn or pinned allocation fails; `gpu_staging_free` releases
  the buffers once a loader is done. New bindings: `cuda_host_alloc`,
  `cuda_host_free`, `cuda_htod_async`, `cuda_stream_sync`.
- **`gpu_host_register` / `gpu_host_unregister`** — page-lock an
  existing host range (e.g. a small mmap'd region) so uploads out of it
  are direct DMA; uploads whose source lies in the registered range
  skip the staging path. Note: registering a whole multi-GB model file
  measures ~1 GB/s on Linux, so for big files staging wins.

## 0.8.0

- **CUBIN kernel cache (CUDA).** `gpu_compile` now compiles straight to a
  device-specific CUBIN (`nvrtcGetCUBIN` with `-arch=sm_<cc>`) and caches
  that, so `cuModuleLoadData` needs no driver JIT — loading the previous
  PTX cache made the driver re-JIT every kernel on every process start,
  which was the exact latency the cache existed to remove. Falls back to
  the old PTX path (and its cache) on any failure, e.g. an NVRTC too old
  to emit CUBINs. New binding: `cuda_compile_cubin`.

## 0.3.0

- **Primary CUDA context.** `gpu_open` now retains the device's PRIMARY
  context (`cuDevicePrimaryCtxRetain` + `cuCtxSetCurrent`) instead of
  creating a private one — the same convention the CUDA runtime API uses.
  Every consumer in the process that opens the same device shares ONE
  context and therefore one device address space, so device pointers flow
  between packages (a gpukit buffer straight into an onnx graph, …).
  `gpu_close` releases the retain.
- **Modern driver ABI (`_v2` symbols).** All memory/copy/context entry
  points now bind the 64-bit `_v2` driver symbols (`cuMemAlloc_v2`,
  `cuMemFree_v2`, `cuMemcpyHtoD_v2`, `cuMemcpyDtoH_v2`, `cuCtxDestroy_v2`,
  `cuDevicePrimaryCtxRelease_v2`). The old unversioned names are the
  legacy pre-CUDA-3.2 ABI with 32-bit device addresses — they happened to
  work inside a legacy `cuCtxCreate` context (low addresses) and silently
  break with 64-bit addresses; this was a live 4 GB landmine.
- **`gpu_dtod`** — device→device copy from a raw device pointer into a
  `GpuBuffer` (`cuMemcpyDtoD_v2`; plain memcpy on the CPU backend). The
  primitive the tensor↔onnx zero-copy bridge builds on.

## 0.2.1

- Leak fixes (`__outslot`, `cpu_compile`) — ASan-clean.

## 0.2.0

- CPU backend: the same CUDA-C kernels run on the host via `c++`/OpenMP
  when no device is present (`NURL_GPU=cpu` forces it).

## 0.1.0

- Initial release: CUDA driver API + NVRTC from pure NURL — open device,
  JIT-compile kernels, allocate/upload/download, launch, sync.
