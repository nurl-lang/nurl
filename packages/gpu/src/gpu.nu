// packages/gpu/src/gpu.nu — backend-neutral GPU compute interface.
//
// This file is the surface a program codes against — Gpu / GpuKernel /
// GpuBuffer plus open / compile / alloc / upload / download / launch /
// sync — over four backends: CUDA (src/cuda.nu), CPU (src/cpu.nu), static
// (precompiled kernels linked into the binary) and WebGPU (WGSL kernels
// through a JS host). One backend serves the process; gpu_open picks it.
//
// Handles are small value structs: the opaque i64 device handles are
// plain fields (read them freely — `. b dptr` costs nothing), and each
// carries an `own` handle on the resource behind it. Nothing is released
// by hand: every copy of a Gpu / GpuKernel / GpuBuffer / GpuHost /
// GpuTimer / GpuGraph (a struct field, a Vec element, a capture) is the
// same resource, and its LAST owner releases it exactly as the explicit
// free did — device memory freed, the module unloaded, the event or graph
// destroyed, the context's retain released. Every resource also holds the
// context it lives in, so a context outlives its memory whichever order
// the owners go in. gpu_close / gpu_free / gpu_kernel_free / gpu_host_free
// / gpu_timer_free / gpu_graph_free remain as optional early releases of
// one owner. Kernel arguments are passed as a `Vec i` of i64-encoded
// values built with the gpu_arg_* encoders; gpu_launch lays them out as
// the void** array CUDA expects.

$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/path.nu`
$ `stdlib/std/hash.nu`
$ `stdlib/ext/env.nu`
$ `stdlib/std/floatbits.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/arc.nu`
$ `stdlib/std/sysinfo.nu`
$ `stdlib/std/sort.nu`
$ `stdlib/std/pfile.nu`
$ `cuda.nu`
$ `cpu.nu`
$ `stdlib/core/slice.nu`

// f32 → its 32-bit IEEE-754 bit pattern (for scalar kernel args).
// The C param is `float`, so it must be declared `f32` (not `f`/double)
// or the double NURL passes lands in the register wrong (alpha → 0).
& `c` @ nurl_f32_to_bits f32 x → i
// getenv is declared globally by the compiler — do NOT re-declare it here
// (a duplicate `declare @getenv` is an invalid redefinition).

// Selected backend for this process: 0 = CUDA (default), 1 = CPU (host C++).
// Set once by gpu_open; every op below dispatches on it. A single backend per
// process is the norm (a program opens one device), so a global is enough and
// keeps the Gpu / GpuKernel / GpuBuffer value structs unchanged.
: ~ i __gpu_backend 0

@ gpu_backend → i { ^ __gpu_backend }

@ gpu_is_cpu → b { ^ != __gpu_backend 0 }

// Force the CPU backend with NURL_GPU=cpu (so a model runs with no GPU, or to
// compare backends). NURL_GPU=cuda insists on CUDA. Any other value / unset →
// try CUDA first.
@ __force_cpu → b {
    : s v ( getenv `NURL_GPU` )
    ? == # i v 0 { ^ F } {}
    ^ != 0 ( nurl_str_eq v `cpu` )
}

@ __force_cuda → b {
    : s v ( getenv `NURL_GPU` )
    ? == # i v 0 { ^ F } {}
    ^ != 0 ( nurl_str_eq v `cuda` )
}

// Which backend gpu_open takes once it has looked: CUDA (0) when there is a
// device and kernels can be compiled for it, else the CPU backend (1). A
// device with no NVRTC (a driver-only host: WSL, a box with the NVIDIA
// driver and no CUDA toolkit) is the CPU backend, unless NURL_GPU=cuda
// insists, which keeps the old behaviour of every compile failing loudly.
@ gpu_pick_backend b device b nvrtc b insist_cuda → i {
    ? ! device { ^ 1 } {}
    ? | nvrtc insist_cuda { ^ 0 } {}
    ^ 1
}

: ~ b __gpu_nvrtc_told F

// Backend 2: STATIC — precompiled kernels linked into the binary (a
// generated kernels_static.c provides the strong nurl_static_kernel;
// runtime_core.c carries a weak NULL stub so every other link works).
// No dlopen, no compiler on PATH, no CUDA: the backend for wasm builds
// and for sealed native binaries. Select with NURL_GPU=static, or from
// code with ( gpu_force_static ) before gpu_open — the latter is what a
// wasm entry point uses (calling into libcuda probes from a browser
// module is not an option).
& `c` @ nurl_static_kernel in s name → *u

: ~ i __gpu_force 0

@ gpu_force_static → v { = __gpu_force 2 }

@ __force_static → b {
    ? == __gpu_force 2 { ^ T } {}
    : s v ( getenv `NURL_GPU` )
    ? == # i v 0 { ^ F } {}
    ^ != 0 ( nurl_str_eq v `static` )
}

// Backend 3: WEBGPU — the kernels run as WGSL compute shaders through
// the browser's (or Deno's) navigator.gpu, driven by host imports the
// JS embedder implements (see packages/gpu/web/webgpu.js). The onnx
// kernels are pre-translated to WGSL and looked up by entry name (like
// the static backend), so gpu_compile passes only the name. Device
// memory is a GPUBuffer, addressed by an integer id. gpu_download is
// asynchronous (mapAsync) — the wasm module must be built with asyncify
// covering the wgpu_download import. Select from a wasm entry with
// ( gpu_force_webgpu ) before gpu_open.
& `c` @ wgpu_pipeline in s name → i

& `c` @ wgpu_alloc i bytes → i

& `c` @ wgpu_free i id → v

& `c` @ wgpu_upload i id in *u host i bytes → i

& `c` @ wgpu_download *u host i id i bytes → i

& `c` @ wgpu_dtod i dst i src i bytes → i

& `c` @ wgpu_launch i pipeline i total *u args i nargs → i

// The entry gpu_open probes to tell a working WebGPU host from a missing
// one. Every WGSL kernel set (web/kernels_wgsl.js) carries it, a no-op
// with no parameters, so the probe names no real kernel — those belong to
// whatever executor the set serves and change with it (it named
// `osigmoid`, a kernel of onnx's pre-0.7 set: a current set without it
// would read as "no WebGPU").
: s GPU_WGSL_SENTINEL `__nurl_wgsl_set`

@ gpu_force_webgpu → v { = __gpu_force 3 }

@ __force_webgpu → b {
    ? == __gpu_force 3 { ^ T } {}
    : s v ( getenv `NURL_GPU` )
    ? == # i v 0 { ^ F } {}
    ^ != 0 ( nurl_str_eq v `webgpu` )
}

// ── ownership ─────────────────────────────────────────────────────
// A context retain taken by gpu_open, in an Arc (stdlib/std/arc.nu):
// its last owner — the Gpu and everything allocated, compiled or created
// through it — gives back the pinned staging pair (it lives in this
// context) and releases the retain, which is what gpu_close did by hand.
// `name` caches the device name gpu_name hands out.
// `ctx` is the driver context: CUDA's primary context of the device, 0 on
// the other backends.
raw : GpuCtxImpl { i dev i backend String name i ctx }

% Drop GpuCtxImpl { unsafe @ drop GpuCtxImpl x → v { ( __gpu_ctx_release . x dev . x backend . x ctx ) } }

: GpuCtx { ( Arc GpuCtxImpl ) a }

@ GpuCtx_share GpuCtx h → GpuCtx { ^ @ GpuCtx { ( arc_clone [GpuCtxImpl] . h a ) } }

@ GpuCtx_drop sink GpuCtx h → v {}

raw @ __gpu_ctx_release i dev i backend i ctx → v {
    ? == backend 0 {
        ( gpu_staging_free )
        : i _r ( cuda_ctx_destroy_dev dev ctx )
    } {}
}

// One device-side resource: `h` is the raw handle and `kind` says how to
// give it back, on the backend that made it. Holding the context keeps
// the context alive for as long as the resource is.
: i GPU_RES_MEM 1  // device memory (cuMemFree / host RAM / GPUBuffer)
: i GPU_RES_MODULE 2  // a loaded module (cuModuleUnload)
: i GPU_RES_EVENT 3  // a CUDA event (cuEventDestroy)
: i GPU_RES_GRAPH 4  // an executable graph (cuGraphExecDestroy)
: i GPU_RES_HOST 5  // host staging memory (the resource's own Vec)
: i GPU_RES_PINNED 6  // page-locked host memory of the driver's (cuMemFreeHost)
: i GPU_RES_LOCKED 7  // … of the resource's own Vec (cuMemHostUnregister)

raw : GpuResImpl { i kind i h i backend ? GpuCtx ctx ( Vec u ) host }  // host: a GPU_RES_HOST buffer's memory

% Drop GpuResImpl {
    unsafe @ drop GpuResImpl x → v {
        // (the context it was made in: a resource of device B let go
        // while device A is bound would otherwise be handed to A)
        : ~ i ctx 0
        ?? . x ctx { T c → { = ctx . ( arc_ptr [GpuCtxImpl] . c a ) ctx } F → {} }
        ( __gpu_res_release . x kind . x h . x backend ctx )
    }
}

: GpuRes { ( Arc GpuResImpl ) a }

@ GpuRes_share GpuRes h → GpuRes { ^ @ GpuRes { ( arc_clone [GpuResImpl] . h a ) } }

@ GpuRes_drop sink GpuRes h → v {}

raw @ __gpu_res_release i kind i h i backend i ctx → v {
    ? == kind GPU_RES_HOST { ^ } {}  // the memory is the resource's own Vec
    ? == kind GPU_RES_MEM {
        ? == backend 3 { ( wgpu_free h ) ^ } {}
        ? != backend 0 { ^ } {}  // the CPU backend's: the resource's own Vec
        : b _b ( cuda_ctx_bind ctx )
        : i _r ( cuda_free h )
        ^
    } {}
    ? != backend 0 { ^ } {}  // modules / events / graphs are CUDA's alone
    : b _b2 ( cuda_ctx_bind ctx )
    ? == kind GPU_RES_MODULE { : i _u ( cuda_module_unload h ) ^ } {}
    ? == kind GPU_RES_EVENT { ( cuda_event_free h ) ^ } {}
    ? == kind GPU_RES_GRAPH { ( cuda_graph_free h ) ^ } {}
    // (every transfer still running holds the memory: none is)
    ? == kind GPU_RES_PINNED { : i _p ( cuda_host_free # *u h ) } {}
    ? == kind GPU_RES_LOCKED { : i _l ( cuda_host_unregister # *u h ) } {}
}

// ── handle types ──────────────────────────────────────────────────
// Every handle that lives on a device carries the context it lives in
// (`ctx`, 0 on backends without one), and every driver call made through it
// binds that context first: nothing relies on whichever context the thread
// last had current. With two devices that is what keeps an allocation, a
// launch or a copy for one from landing on the other — a download through
// the wrong current context answers success with stale bytes.
raw : Gpu { i ordinal i dev i ctx ? GpuCtx own }  // an initialised device + context
raw : GpuKernel { i module i func i ctx ? GpuRes own }  // a compiled, loaded __global__ fn
raw : GpuBuffer { i dptr i bytes i ctx ? GpuRes own }  // device memory, in context `ctx`

// The owner of raw handle `h` made through `g` (none for a 0 handle: a
// failed allocation, compile or create owns nothing).
raw @ __gpu_res Gpu g i kind i h → ?GpuRes {
    ? == h 0 { ^ @ ?GpuRes { F } } {}
    ^ @ ?GpuRes { T @ GpuRes { ( arc_new [GpuResImpl] @ GpuResImpl { kind h __gpu_backend . g own ( vec_new [u] ) } ) } }
}

@ __gpu_nores → ?GpuRes { ^ @ ?GpuRes { F } }

// ── device lifecycle ──────────────────────────────────────────────

// Number of CUDA-capable devices visible to the process.
@ gpu_device_count → i {
    ( cuda_init )
    ^ ( cuda_device_count )
}

// Which device to open when the caller does not care: $NURL_GPU_DEVICE
// (an ordinal), else the best one — highest compute capability, ties
// broken by memory. A box with an old card beside a new one would
// otherwise silently run everything on whichever the driver enumerates
// first.
@ gpu_best_device → i {
    ?? ( env_get `NURL_GPU_DEVICE` ) {
        T v → {
            : ~ i ord 0
            ?? ( string_to_int v ) {
                T n → { = ord n }
                F _ → {}
            }
            ^ ord
        }
        F → {}
    }
    ( cuda_init )
    : i n ( cuda_device_count )
    ? <= n 1 { ^ 0 } {}
    : ~ i best 0
    : ~ i best_cc -1
    : ~ i best_mem -1
    : ~ i k 0
    ~ < k n {
        : i dev ( cuda_device k )
        ? >= dev 0 {
            : i cc ( cuda_device_cc dev )
            : i mem ( cuda_device_mem dev )
            ? | > cc best_cc & == cc best_cc > mem best_mem {
                = best k
                = best_cc cc
                = best_mem mem
            } {}
        } {}
        = k + k 1
    }
    ^ best
}

// A Gpu on a backend with no driver context (CPU / static / WebGPU, or a
// failed open): `dev` is the backend marker, `ctx` 1 when usable. A usable
// one still gets an owner block — the same bookkeeping on every backend,
// so the sanitized (CPU) builds exercise exactly what CUDA runs; its
// release has nothing to give back.
raw @ __gpu_noctx i ordinal i dev i ctx → Gpu {
    ? == ctx 0 { ^ @ Gpu { ordinal dev ctx @ ?GpuCtx { F } } } {}
    ^ @ Gpu { ordinal dev ctx @ ?GpuCtx { T @ GpuCtx { ( arc_new [GpuCtxImpl] @ GpuCtxImpl { dev - 0 dev ( string_new ) 0 } ) } } }
}

// Initialise the driver, bind device `ordinal`, and retain its primary
// context — or select another backend: WebGPU or static when forced, the
// CPU backend under NURL_GPU=cpu, without a CUDA device, or without NVRTC
// (unless NURL_GPU=cuda). The returned Gpu is "ok" (ctx != 0) on CUDA and
// on the CPU backend (dev = -2, ctx = 1 is its marker); a forced static
// backend with no linked kernels, or a forced WebGPU backend with no host
// or adapter, returns one that is not ok.
unsafe @ gpu_open i ordinal → Gpu {
    ? ( __force_webgpu ) {
        // probe: the WGSL set's sentinel entry compiles to a pipeline (>0)
        // when the JS host has WebGPU up. 0 → no adapter / host missing /
        // a kernels_wgsl.js without the sentinel.
        ? <= ( wgpu_pipeline GPU_WGSL_SENTINEL ) 0 {
            ( nurl_eprint `[gpu/webgpu] no WebGPU host / adapter (wgpu_pipeline failed)\n` )
            ^ ( __gpu_noctx ordinal - 0 4 0 )
        } {}
        = __gpu_backend 3
        ^ ( __gpu_noctx ordinal - 0 4 1 )
    } {}
    ? ( __force_static ) {
        ? == # i ( nurl_static_kernel CPU_STATIC_SENTINEL ) 0 {
            ( nurl_eprint `[gpu/static] no static kernels linked into this binary (kernels_static.c missing)\n` )
            ^ ( __gpu_noctx ordinal - 0 3 0 )
        } {}
        = __gpu_backend 2
        ^ ( __gpu_noctx ordinal - 0 3 1 )
    } {}
    ? ( __force_cpu ) { = __gpu_backend 1 ^ ( __gpu_noctx ordinal - 0 2 1 ) } {}
    ( cuda_init )
    : i dev ( cuda_device ordinal )
    ? < dev 0 { = __gpu_backend 1 ^ ( __gpu_noctx ordinal - 0 2 1 ) } {}
    ? == 1 ( gpu_pick_backend T ( cuda_nvrtc_ok ) ( __force_cuda ) ) {
        ? ! __gpu_nvrtc_told {
            ( nurl_eprint `[gpu] a CUDA device is here, but NVRTC is not (install the CUDA toolkit's libnvrtc, or set NURL_GPU=cpu to silence this): using the CPU backend\n` )
            = __gpu_nvrtc_told T
        } {}
        = __gpu_backend 1
        ^ ( __gpu_noctx ordinal - 0 2 1 )
    } {}
    : i ctx ( cuda_ctx_create dev )
    ? == ctx 0 { = __gpu_backend 1 ^ ( __gpu_noctx ordinal - 0 2 1 ) } {}
    = __gpu_backend 0
    // the name is read once, here, and lives with the context
    : String nm ( cuda_device_name dev )
    ^ @ Gpu { ordinal dev ctx @ ?GpuCtx { T @ GpuCtx { ( arc_new [GpuCtxImpl] @ GpuCtxImpl { dev 0 nm ctx } ) } } }
}

@ gpu_ok Gpu g → b { ^ != . g ctx 0 }

// A device that is not there (gpu_ok F) — opens nothing, probes no driver.
// For a holder that must carry a Gpu but never launches on it.
unsafe @ gpu_none → Gpu { ^ ( __gpu_noctx 0 - 0 1 0 ) }

// Human-readable device name (e.g. "NVIDIA GeForce RTX 4090", or "CPU").
// Borrowed: valid while `g` (or anything made through it) is alive.
unsafe @ gpu_name Gpu g → s {
    ? == __gpu_backend 3 { ^ `WebGPU (WGSL compute)` } {}
    ? == __gpu_backend 2 { ^ `CPU (static kernels)` } {}
    ? == __gpu_backend 1 { ^ `CPU (host C++)` } {}
    ?? . g own {
        T c → { ^ ( string_data . ( arc_ptr [GpuCtxImpl] . c a ) name ) }
        F → { ^ `CUDA device` }
    }
}

// Device memory: free and total bytes as the driver reports them. On the
// CPU backends "device memory" is host RAM: what the host can hand out
// without swapping, and its physical total (stdlib/std/sysinfo.nu —
// MemAvailable on Linux, GlobalMemoryStatusEx on Windows, the VM page
// counts on macOS and FreeBSD), 0/0 (= unknown) where the platform cannot
// say (wasm). 0/0 is the honest answer everywhere the question has none:
// callers treat unknown as "do not second-guess the allocator".
unsafe @ gpu_mem_free Gpu g → i {
    ? == __gpu_backend 0 {
        : b _b ( cuda_ctx_bind . g ctx )
        : ~ i avail 0
        : ~ i total 0
        ? != # i ( cuMemGetInfo_v2 avail total ) 0 { ^ 0 } {}
        ^ avail
    } {}
    ?? ( sys_mem_available ) { T n → { ^ n } F → { ^ 0 } }
}

// How many streaming multiprocessors run kernels — what a persistent
// kernel sizes its grid by (one block per SM it can keep resident). 0 when
// the backend has no such count (the CPU and WebGPU backends).
@ gpu_sm_count Gpu g → i {
    ? == __gpu_backend 0 { ^ ( cuda_device_sms . g dev ) } {}
    ^ 0
}

// The device's compute capability, major·10 + minor (89 for an RTX 4090's
// sm_89, 52 for a GTX 970's): what a kernel family keys on — the tensor
// cores' m16n8k16 needs 80, dp4a 61. 0 on a backend without one (the CPU
// and WebGPU backends) or when the query fails.
@ gpu_compute_cap Gpu g → i {
    ? == __gpu_backend 0 { ^ ( cuda_device_cc . g dev ) } {}
    ^ 0
}

unsafe @ gpu_mem_total Gpu g → i {
    ? == __gpu_backend 0 {
        : b _b ( cuda_ctx_bind . g ctx )
        : ~ i avail 0
        : ~ i total 0
        ? != # i ( cuMemGetInfo_v2 avail total ) 0 { ^ 0 } {}
        ^ total
    } {}
    ?? ( sys_mem_total ) { T n → { ^ n } F → { ^ 0 } }
}

// Let go of `g` now rather than at the end of its owner's scope. The
// context goes when its last owner does — this Gpu, its copies, and every
// buffer, kernel, timer and graph made through it — and with it the
// pinned staging pair: that was allocated in this context, and a program
// that opens the device again (a server that unloads its model when idle)
// would otherwise hand the next upload two host buffers the driver no
// longer knows — a segfault inside the first cuMemcpyHtoDAsync, found
// exactly that way.
@ gpu_close sink Gpu g → v {}

// Block until all submitted work on the context completes. 0 == success.
// The CPU backend runs kernels synchronously, so there is nothing to await.
@ gpu_sync Gpu g → i {
    ? != __gpu_backend 0 { ^ 0 } {}
    : b _b ( gpu_bind_thread g )
    ^ ( cuda_sync )
}

// Make this device usable from the CALLING thread. On CUDA the context
// is thread-local, so a program that opens the device on one thread and
// launches from another has to say so; the CPU/static/WebGPU backends
// have no such state and answer T. Idempotent and cheap — call it at the
// top of any work item that may run on a thread the device was not
// opened on.
unsafe @ gpu_bind_thread Gpu g → b {
    ? != __gpu_backend 0 { ^ T } {}
    ^ ( cuda_ctx_bind . g ctx )
}

// ── Timers (CUDA backend only; every other backend reports 0) ─────────
// A timer is one event recorded on the launch stream; a begin/end pair
// of them brackets the work between. Timing a launch from the host
// measures the launch; these measure the GPU. `ev` is 0 when the backend
// has no events, and every call below is a no-op on a 0 timer, so a
// caller need not branch on the backend. The event is destroyed with the
// timer's last owner.
raw : GpuTimer { i ev ? GpuRes own }

unsafe @ gpu_timer_new Gpu g → GpuTimer {
    ? != __gpu_backend 0 { ^ ( gpu_timer_none ) } {}
    : b _b ( cuda_ctx_bind . g ctx )
    : i ev ( cuda_event_create )
    ^ @ GpuTimer { ev ( __gpu_res g GPU_RES_EVENT ev ) }
}

// A timer that is not there — the placeholder for "not made yet".
unsafe @ gpu_timer_none → GpuTimer { ^ @ GpuTimer { 0 ( __gpu_nores ) } }

@ gpu_timer_ok GpuTimer t → b { ^ != . t ev 0 }

unsafe @ gpu_timer_mark Gpu g GpuTimer t → v {
    ? | != __gpu_backend 0 == . t ev 0 { ^ } {}
    : b _b ( cuda_ctx_bind . g ctx )
    : i _r ( cuda_event_record . t ev )
}

// Nanoseconds between two marks. Blocks until the end event has
// completed on the device, so it is a measurement point, not free.
unsafe @ gpu_timer_ns Gpu g GpuTimer start GpuTimer end → i {
    ? | | != __gpu_backend 0 == . start ev 0 == . end ev 0 { ^ 0 } {}
    : b _b ( cuda_ctx_bind . g ctx )
    : i _s ( cuda_event_sync . end ev )
    : i bits ( cuda_event_elapsed_bits . start ev . end ev )
    : f ms # f ( bits_to_f32 bits )
    ^ # i * ms 1000000.0
}

// Let go of `t` now rather than at the end of its owner's scope.
@ gpu_timer_free sink GpuTimer t → v {}

// ── CUDA Graphs (CUDA backend only; every other backend reports F/0) ──
// Capture the launches between begin and end, then replay them all with
// ONE gpu_graph_launch — same kernels, same argument values, same order,
// bit-identical results. Callers must not sync between begin and end.
// The executable graph is destroyed with its last owner.
raw : GpuGraph { i exec ? GpuRes own }

@ gpu_graph_begin Gpu g → b {
    ? != __gpu_backend 0 { ^ F } {}
    ? ( gpu_bind_thread g ) {} { ^ F }
    ^ == ( cuda_graph_begin ) 0
}

// The executable graph; not ok (gpu_graph_ok F) when capture or
// instantiation failed, or on a backend without graphs.
unsafe @ gpu_graph_end Gpu g → GpuGraph {
    ? != __gpu_backend 0 { ^ ( gpu_graph_none ) } {}
    : b _b ( cuda_ctx_bind . g ctx )
    : i exec ( cuda_graph_end )
    ^ @ GpuGraph { exec ( __gpu_res g GPU_RES_GRAPH exec ) }
}

// A graph that is not there — the placeholder for "not captured yet".
unsafe @ gpu_graph_none → GpuGraph { ^ @ GpuGraph { 0 ( __gpu_nores ) } }

@ gpu_graph_ok GpuGraph x → b { ^ != . x exec 0 }

unsafe @ gpu_graph_launch Gpu g GpuGraph x → i {
    ? | != __gpu_backend 0 == . x exec 0 { ^ 1 } {}
    ? ( cuda_ctx_bind . g ctx ) {} { ^ 1 }
    ^ ( cuda_graph_launch . x exec )
}

// The same without waiting: the graph runs behind those started before it
// while the host goes on. Every other operation on the device waits for it
// first — an upload, a download, a launch, a capture, gpu_sync — but a
// transfer that runs beside the kernels (gpu_xfer_after); gpu_graph_wait
// waits and nothing else. 0 = started.
unsafe @ gpu_graph_start Gpu g GpuGraph x → i {
    ? | != __gpu_backend 0 == . x exec 0 { ^ 1 } {}
    ? ( cuda_ctx_bind . g ctx ) {} { ^ 1 }
    ^ ( cuda_graph_start . x exec )
}

// Every graph started on `g` is over: T, or F when one failed.
@ gpu_graph_wait Gpu g → b {
    ? != __gpu_backend 0 { ^ T } {}
    ^ ( __gpu_settle . g ctx )
}

// (`ctx` is the Gpu's own.)
unsafe @ __gpu_settle i ctx → b { ^ & ( cuda_ctx_bind ctx ) == ( cuda_settle ) 0 }

// Let go of `x` now rather than at the end of its owner's scope.
@ gpu_graph_free sink GpuGraph x → v {}

// ── kernels ───────────────────────────────────────────────────────

// ── Persistent kernel cache ─────────────────────────────────────────
//
// NVRTC (and the CPU backend's C++ compiler) turn a kernel source into
// machine code on every process start — for a package with a dozen
// kernels that is a second or two of pure latency before any real work
// begins, paid again on every run. The compiled artefact depends only
// on the source text and the target backend, so it is cached on disk,
// keyed by the source's BLAKE3 hash:
//
//   $NURL_GPU_CACHE, else $XDG_CACHE_HOME/nurl-gpu, else ~/.cache/nurl-gpu
//     cuda-sm<cc>-<hash>.cubin   NVRTC output for compute capability cc
//     cuda-sm<cc>-<hash>.ptx     the PTX, when the CUBIN compile failed
//     cpu-<hash>.so              host shared object (src/cpu.nu)
//
// The key is the hash of the SOURCE **and the target**, so an edited
// kernel simply misses and recompiles, and a PTX built for one GPU is
// never handed to another — a cross-architecture hit still "works"
// (PTX is portable) but makes the driver JIT it on every process start,
// which is exactly the latency the cache exists to remove.
// Set NURL_GPU_CACHE=off to disable (e.g. to time a cold compile).

@ __gpu_cache_dir → String {
    ?? ( env_get `NURL_GPU_CACHE` ) {
        T v → { ^ v }
        F → {}
    }
    ?? ( env_get `XDG_CACHE_HOME` ) {
        T v → {
            : String p ( path_join ( string_data v ) `nurl-gpu` )
            ^ p
        }
        F → {}
    }
    : String home ( env_var_or `HOME` `.` )
    : String c ( path_join ( string_data home ) `.cache` )
    : String p ( path_join ( string_data c ) `nurl-gpu` )
    ^ p
}

@ __gpu_cache_off → b {
    ?? ( env_get `NURL_GPU_CACHE` ) {
        T v → {
            : b off ? ( nurl_str_eq ( string_data v ) `off` ) T F
            ^ off
        }
        F → { ^ F }
    }
}

// <dir>/<prefix>-<blake3(src)>.<ext>
// "cuda-sm<cc>" — the PTX is only valid (without a JIT) for the
// architecture it was produced for.
@ __gpu_cuda_tag Gpu g → String {
    : String t ( string_from `cuda-sm` )
    ( string_push_int t ( cuda_device_cc . g dev ) )
    ^ t
}

@ __gpu_cache_path s src s prefix s ext → String {
    : String dir ( __gpu_cache_dir )
    // hash the source together with the target tag, so the key changes
    // when either does
    : String keyed ( string_from prefix )
    ( string_push_str keyed src )
    : ( Vec u ) sb ( bytes_from_str ( string_data keyed ) )
    : String hex ( blake3_hex sb )
    : String nm ( string_from prefix )
    ( string_push_char nm 45 )
    ( string_push_str nm ( string_data hex ) )
    ( string_push_str nm ext )
    : String p ( path_join ( string_data dir ) ( string_data nm ) )
    ^ p
}

// Atomic publish: write to <path>.<pid>.tmp, then rename. Concurrent
// builders of the same kernel converge on identical bytes, so whoever
// wins the rename is right.
@ __gpu_cache_store s path ( Vec u ) data → v {
    : String dir ( __gpu_cache_dir )
    : !v IoErr _mk ( dir_create_all ( string_data dir ) )
    : String tmp ( string_from path )
    ( string_push_char tmp 46 )
    ( string_push_int tmp ( getpid ) )
    ( string_push_str tmp `.tmp` )
    : !v IoErr wr ( write_file_bytes ( string_data tmp ) data )
    ?? wr {
        T _ → {
            : !v IoErr _mv ( fs_rename ( string_data tmp ) path )
        }
        F _ → { ( file_delete ( string_data tmp ) ) }
    }
}

// Compile CUDA-C `src` at runtime (NVRTC on CUDA, the host C++ compiler on
// the CPU backend; a lookup by name on the static and WebGPU backends) and
// load entry point `name`. The kernel must be declared
// `extern "C" __global__`. Returns a GpuKernel with func == 0 on a
// compile/load error (log on stderr).
raw @ gpu_compile Gpu g s src s name → GpuKernel {
    ? == __gpu_backend 3 {
        : i pid ( wgpu_pipeline name )
        ? <= pid 0 {
            ( nurl_eprint `[gpu/webgpu] no WGSL kernel named: ` ) ( nurl_eprint name ) ( nurl_eprint `\n` )
            ^ ( gpu_kernel_none )
        } {}
        ^ @ GpuKernel { 0 pid 0 ( __gpu_nores ) }
    } {}
    ? == __gpu_backend 2 {
        : *u f ( nurl_static_kernel name )
        ? == # i f 0 {
            ( nurl_eprint `[gpu/static] kernel not in the linked set: ` ) ( nurl_eprint name ) ( nurl_eprint `\n` )
            ^ ( gpu_kernel_none )
        } {}
        ^ @ GpuKernel { 0 # i f 0 ( __gpu_nores ) }
    } {}
    ? == __gpu_backend 1 {
        : *u h ( cpu_compile src name )
        ? == # i h 0 { ^ ( gpu_kernel_none ) } {}
        : i fn ( cpu_function h )
        ? == fn 0 { ( cpu_module_free h ) ^ ( gpu_kernel_none ) } {}
        ^ @ GpuKernel { # i h fn 0 ( __gpu_nores ) }
    } {}
    // CUDA: serve the compiled module from the on-disk cache when the
    // source hash matches, so a process start costs a file read instead
    // of an NVRTC compile (a dozen kernels is a second or two of pure
    // latency). CUBIN is preferred over PTX: loading PTX makes the
    // DRIVER JIT-compile it on every start, which is the same latency
    // the cache was built to remove.
    : ~ b cached F
    : ~ i mod 0
    // (every module below loads into g's context)
    ? ( cuda_ctx_bind . g ctx ) {} { ^ ( gpu_kernel_none ) }
    // NURL_GPU_DUMP=<dir>: keep every kernel's CUDA source as
    // <dir>/<name>.<source hash>.cu (to read what a generator wrote, or to
    // compile it with nvcc and see its registers; two sources of one entry
    // name both stay). A dump that cannot be written is reported, and the
    // compile goes on.
    ?? ( env_get `NURL_GPU_DUMP` ) {
        T dd → {
            : String dp ( path_join ( string_data dd ) name )
            ( string_push_str dp `.` )
            : String sh ( blake3_hex ( bytes_from_str src ) )
            ( string_push_str dp ( string_data ( string_substr sh 0 16 ) ) )
            ( string_push_str dp `.cu` )
            ?? ( write_file ( string_data dp ) src ) {
                T _ok → {}
                F e → {
                    ( nurl_eprint `gpu: NURL_GPU_DUMP: cannot write ` ) ( nurl_eprint ( string_data dp ) )
                    ( nurl_eprint `: ` ) ( nurl_eprintln ( io_err_msg e ) )
                }
            }
        }
        F → {}
    }
    ? ( __gpu_cache_off ) {} {
        : String ctag ( __gpu_cuda_tag g )
        : String ccp ( __gpu_cache_path src ( string_data ctag ) `.cubin` )
        ?? ( read_file_bytes ( string_data ccp ) ) {
            T cbb → {
                = mod ( cuda_module_load ( vec_data [u] cbb ) )
                ? != mod 0 { = cached T } {}
            }
            F _ → {}
        }
    }
    ? cached {} {
        // compile straight to a device-specific cubin (no JIT at load);
        // any failure falls through to the PTX path below, which is the
        // one that reports compile errors
        : ( Vec u ) cb ( cuda_compile_cubin src name ( cuda_device_cc . g dev ) )
        ? > ( vec_len [u] cb ) 0 {
            ? ( __gpu_cache_off ) {} {
                : String ctag2 ( __gpu_cuda_tag g )
                : String ccp2 ( __gpu_cache_path src ( string_data ctag2 ) `.cubin` )
                ( __gpu_cache_store ( string_data ccp2 ) cb )
            }
            = mod ( cuda_module_load ( vec_data [u] cb ) )
            ? != mod 0 { = cached T } {}
        } {}
    }
    ? | cached ( __gpu_cache_off ) {} {
        : String tag ( __gpu_cuda_tag g )
        : String cp ( __gpu_cache_path src ( string_data tag ) `.ptx` )
        ?? ( read_file_bytes ( string_data cp ) ) {
            T ptxb → {
                // read_file_bytes gives exactly the stored bytes; the
                // NUL terminator was stored with them
                = mod ( cuda_module_load ( vec_data [u] ptxb ) )
                ? != mod 0 { = cached T } {}
            }
            F _ → {}
        }
    }
    ? cached {} {
        : ( Vec u ) ptx ( cuda_compile src name )
        ? == ( vec_len [u] ptx ) 0 { ^ ( gpu_kernel_none ) } {}
        ? ( __gpu_cache_off ) {} {
            // store the PTX text INCLUDING its NUL, so a cache hit can
            // hand the bytes straight to cuModuleLoadData
            : String tag2 ( __gpu_cuda_tag g )
            : String cp2 ( __gpu_cache_path src ( string_data tag2 ) `.ptx` )
            ( __gpu_cache_store ( string_data cp2 ) ptx )
        }
        = mod ( cuda_module_load ( vec_data [u] ptx ) )  // the module keeps its own copy of the PTX
    }
    ? == mod 0 { ^ ( gpu_kernel_none ) } {}
    : i fn ( cuda_function mod name )
    ^ @ GpuKernel { mod fn . g ctx ( __gpu_res g GPU_RES_MODULE mod ) }
}

@ gpu_kernel_ok GpuKernel k → b { ^ != . k func 0 }

// A kernel that is not there (gpu_kernel_ok F): what a failed compile
// returns, and a placeholder for "not compiled yet".
unsafe @ gpu_kernel_none → GpuKernel { ^ @ GpuKernel { 0 0 0 ( __gpu_nores ) } }

// Let go of `k` now rather than at the end of its owner's scope. A CPU
// backend module is never dlclose'd (see cpu_module_free); a CUDA one is
// unloaded with the kernel's last owner.
@ gpu_kernel_free sink GpuKernel k → v {}

// ── host (pinned-free) staging buffers ────────────────────────────
// Plain host memory to stage data for upload / receive on download,
// released with its last owner. f32 is the GPU-native element type;
// these address it at 4-byte stride. `ptr` is the memory itself, for
// gpu_upload / gpu_download and anything that wants the raw address —
// valid while the GpuHost is.
: GpuHost { * u ptr i bytes ? GpuRes own }

// Zero-filled, so a read before the first write sees 0, never what the
// allocator last held. A negative size is an empty buffer.
unsafe @ gpu_host_alloc i bytes → GpuHost {
    : i nb ? < bytes 0 0 bytes
    : ( Vec u ) buf ( vec_zeroed [u] nb )
    : *u p ( vec_data [u] buf )
    ^ @ GpuHost { p nb @ ?GpuRes { T @ GpuRes { ( arc_new [GpuResImpl] @ GpuResImpl { GPU_RES_HOST # i p __gpu_backend @ ?GpuCtx { F } buf } ) } } }
}

// Adopt a byte Vec as a host buffer — no copy; the GpuHost owns it from
// here (a file read, an embedding table loaded as bytes).
unsafe @ gpu_host_of_vec sink ( Vec u ) v → GpuHost {
    : i nb ( vec_len [u] v )
    : *u p ( vec_data [u] v )
    ^ @ GpuHost { p nb @ ?GpuRes { T @ GpuRes { ( arc_new [GpuResImpl] @ GpuResImpl { GPU_RES_HOST # i p __gpu_backend @ ?GpuCtx { F } v } ) } } }
}

// `n` zeroed f32 cells, filled by `fill` BEFORE the buffer becomes a
// GpuHost. A GpuHost's memory is the payload of the Arc its copies share,
// so a write through gpu_host_f32's view of one is a change to a frozen
// payload, which the borrow checker refuses (another copy may be reading
// it on another thread). Here the view is of a Vec nothing else holds
// yet: fill writes it, and the buffer is wrapped whole afterwards —
// building the value before arc_new. A negative `n` is an empty buffer.
unsafe @ gpu_host_fill_f32 i n ( @ v ( Slice f32 ) ) fill → GpuHost {
    : i nb ? < n 0 0 * n 4
    : ( Vec u ) buf ( vec_zeroed [u] nb )
    : *u p ( vec_data [u] buf )
    ( fill ( slice_from_raw [f32] # *f32 p / nb 4 ) )
    ^ @ GpuHost { p nb @ ?GpuRes { T @ GpuRes { ( arc_new [GpuResImpl] @ GpuResImpl { GPU_RES_HOST # i p __gpu_backend @ ?GpuCtx { F } buf } ) } } }
}

// No buffer — the placeholder for "not allocated yet".
unsafe @ gpu_host_none → GpuHost { ^ @ GpuHost { # *u 0 0 ( __gpu_nores ) } }

raw @ gpu_host_ptr GpuHost h → *u { ^ . h ptr }

@ gpu_host_bytes GpuHost h → i { ^ . h bytes }

// Let go of `h` now rather than at the end of its owner's scope.
@ gpu_host_free sink GpuHost h → v {}

// Element `idx` of the buffer read as 4-byte cells; an index past the
// end panics like vec_at (one compare, and the optimiser hoists it out of
// a counted loop).
@ __gpu_host_cell GpuHost h i idx → v {
    ? | < idx 0 > + * idx 4 4 . h bytes { ( nurl_panic `gpu host buffer: index out of bounds` ) } {}
}

unsafe @ gpu_host_set_f32 GpuHost h i idx f v → v { ( __gpu_host_cell h idx ) ( nurl_poke_f32 . h ptr idx v ) }

unsafe @ gpu_host_get_f32 GpuHost h i idx → f { ( __gpu_host_cell h idx ) ^ ( nurl_peek_f32 . h ptr idx ) }

unsafe @ gpu_host_set_i32 GpuHost h i idx i v → v { ( __gpu_host_cell h idx ) ( nurl_poke_i32 . h ptr idx v ) }

unsafe @ gpu_host_get_i32 GpuHost h i idx → i { ( __gpu_host_cell h idx ) ^ # i ( nurl_peek_i32 . h ptr idx ) }

// The buffer as f32 cells / as bytes: a view, bounds-checked like any
// Slice, that lives no longer than `h` (a loop over a window of it keeps
// its checks out of the loop and vectorises).
unsafe @ gpu_host_f32 GpuHost h → ( Slice f32 ) { ^ ( slice_from_raw [f32] # *f32 . h ptr / . h bytes 4 ) }

unsafe @ gpu_host_u8 GpuHost h → ( Slice u ) { ^ ( slice_from_raw [u] . h ptr . h bytes ) }

// The whole buffer up / down: the safe forms of gpu_upload / gpu_download.
// A buffer of a different size than the device allocation is refused
// (-1) rather than read or written past its end. 0 == success.
unsafe @ gpu_upload_host GpuBuffer dst GpuHost h → i {
    ? | != . h bytes . dst bytes == . dst dptr 0 { ^ -1 } {}
    ^ ( gpu_upload dst . h ptr )
}

unsafe @ gpu_download_host GpuHost h GpuBuffer src → i {
    ? | != . h bytes . src bytes == . src dptr 0 { ^ -1 } {}
    ^ ( gpu_download . h ptr src )
}

// The same for a byte Vec: uploads its first dst.bytes bytes (a shorter
// Vec is refused); downloads into a Vec it sizes to the buffer.
unsafe @ gpu_upload_vec GpuBuffer dst ( Vec u ) src → i {
    ? | < ( vec_len [u] src ) . dst bytes == . dst dptr 0 { ^ -1 } {}
    ^ ( gpu_upload dst ( vec_data [u] src ) )
}

// Many uploads as ONE batch (gpu_upload_batch: pinned staging, copy
// threads, DMA overlapping the fill): srcs[k] into dsts[k], each a checked
// view of exactly its buffer's bytes, every buffer one of `g`'s. -1, with
// nothing sent, when the lengths differ, a pair does not match or a buffer
// lives on another device.
unsafe @ gpu_upload_views Gpu g ( Vec GpuBuffer ) dsts ( Vec ( Slice u ) ) srcs → i {
    : i n ( vec_len [GpuBuffer] dsts )
    ? == n ( vec_len [( Slice u )] srcs ) {} { ^ -1 }
    : ~ ( Vec GpuCopy ) q ( vec_new [GpuCopy] )
    : ~ i k 0
    ~ < k n {
        : ~ b fit F
        ?? ( vec_get [GpuBuffer] dsts k ) {
            T d → {
                ?? ( vec_get [( Slice u )] srcs k ) {
                    T sv → {
                        ? & & != . d dptr 0 == ( slice_len [u] sv ) . d bytes == . d ctx . g ctx {
                            ( vec_push [GpuCopy] q @ GpuCopy { . d dptr # i ( slice_data [u] sv ) . d bytes } )
                            = fit T
                        } {}
                    }
                    F → {}
                }
            }
            F → {}
        }
        ? fit {} { ^ -1 }
        = k + k 1
    }
    ^ ( gpu_upload_batch g q )
}

// The same from a checked view of host bytes (a tensor in a mapped file):
// uploads its first dst.bytes bytes; a shorter view is refused.
unsafe @ gpu_upload_bytes GpuBuffer dst ( Slice u ) src → i {
    ? | < ( slice_len [u] src ) . dst bytes == . dst dptr 0 { ^ -1 } {}
    ^ ( gpu_upload dst ( slice_data [u] src ) )
}

unsafe @ gpu_download_vec GpuBuffer src → ( Vec u ) {
    : ( Vec u ) out ( vec_zeroed [u] . src bytes )
    ? != . src dptr 0 { : i _r ( gpu_download ( vec_data [u] out ) src ) } {}
    ^ out
}

// ── device memory ─────────────────────────────────────────────────

// Device memory, freed with the buffer's last owner. dptr 0 = the
// allocation failed (an empty buffer owns nothing).
unsafe @ gpu_alloc Gpu g i bytes → GpuBuffer {
    ? < bytes 0 { ^ @ GpuBuffer { 0 0 0 ( __gpu_nores ) } } {}
    // The CPU backend's device memory is host memory: a Vec the resource
    // owns, released with it.
    ? & != __gpu_backend 3 != __gpu_backend 0 {
        : ( Vec u ) buf ( vec_with_cap [u] bytes )
        : b _n ( vec_set_len [u] buf bytes )
        : i hp # i ( vec_data [u] buf )
        ^ @ GpuBuffer { hp bytes . g ctx @ ?GpuRes { T @ GpuRes { ( arc_new [GpuResImpl] @ GpuResImpl { GPU_RES_MEM hp __gpu_backend . g own buf } ) } } }
    } {}
    ? == __gpu_backend 3 {
        : i wp ( wgpu_alloc bytes )
        ^ @ GpuBuffer { wp bytes . g ctx ( __gpu_res g GPU_RES_MEM wp ) }
    } {}
    ? ( cuda_ctx_bind . g ctx ) {} { ^ ( gpu_buffer_none ) }
    : i dptr ( cuda_malloc bytes )
    ^ @ GpuBuffer { dptr bytes . g ctx ( __gpu_res g GPU_RES_MEM dptr ) }
}

// A view of `bytes` of device memory at `dptr`, on `g`'s device, that owns
// nothing — a sub-range of a live buffer, or memory something else
// allocated. The caller vouches that the memory is `g`'s and stays alive
// for as long as the view is used.
raw @ gpu_buffer_view Gpu g i dptr i bytes → GpuBuffer { ^ @ GpuBuffer { dptr bytes . g ctx ( __gpu_nores ) } }

// A buffer that is not there (dptr 0): what a failed lookup returns.
unsafe @ gpu_buffer_none → GpuBuffer { ^ @ GpuBuffer { 0 0 0 ( __gpu_nores ) } }

// `bytes` bytes of `b` from byte `off`: a view that holds b's memory (its
// owner is shared), so it stays valid however long it lives. An empty
// buffer when the range is not inside b.
unsafe @ gpu_buffer_sub GpuBuffer b i off i bytes → GpuBuffer {
    ? | | | == . b dptr 0 < off 0 < bytes 0 > bytes - . b bytes off { ^ ( gpu_buffer_none ) } {}
    : ?GpuRes own ?? . b own { T r → @ ?GpuRes { T ( GpuRes_share r ) } F → @ ?GpuRes { F } }
    ^ @ GpuBuffer { + . b dptr off bytes . b ctx own }
}

// Let go of `b` now rather than at the end of its owner's scope.
@ gpu_free sink GpuBuffer b → v {}

// ── page-locked host memory and transfers that run beside kernels ────
//
// Memory the driver has page-locked is what the device's copy engines read
// and write directly: a copy goes at the bus's rate with no pass through
// the host's caches, and it can run while kernels do — one engine a
// direction. A `GpuPinned` is such memory, freed with its last owner; a
// `GpuXfer` is a set of copies between it and device buffers, started
// together and finished by gpu_xfer_wait (or when it is dropped). A
// transfer holds both sides of each of its copies, so nothing it reads or
// writes is freed while it runs, whatever its starter lets go of.
//
// Page-locked memory is the host's: the system can neither swap it out nor
// reclaim it. Take what sys_mem_available says there is room for, less a
// margin, and give it back when that runs short.
raw : GpuPinned { i base i bytes ? GpuRes own }

// What a GpuPinned's memory starts on a multiple of, whatever the system's
// page size: the unit of a direct read (stdlib/std/pfile.nu).
: i GPU_PIN_ALIGN 4096  // PFILE_DIRECT_ALIGN

// `bytes` of it (gpu_pinned_ok F: the driver refused, or the backend has
// none — WebGPU). On the CPU backend it is plain memory, and the copies
// are memcpys. Its contents start undefined on CUDA; nothing reads them
// but copies to the device.
unsafe @ gpu_pinned Gpu g i bytes → GpuPinned {
    ? | | < bytes 1 > bytes - 9223372036854775807 GPU_PIN_ALIGN == __gpu_backend 3 { ^ ( gpu_pinned_none ) } {}
    ? != __gpu_backend 0 {
        : ( Vec u ) buf ( vec_zeroed [u] + bytes GPU_PIN_ALIGN )
        : i p & + # i ( vec_data [u] buf ) - GPU_PIN_ALIGN 1 - 0 GPU_PIN_ALIGN
        ^ @ GpuPinned { p bytes @ ?GpuRes { T @ GpuRes { ( arc_new [GpuResImpl] @ GpuResImpl { GPU_RES_HOST p __gpu_backend @ ?GpuCtx { F } buf } ) } } }
    } {}
    ? ( cuda_ctx_bind . g ctx ) {} { ^ ( gpu_pinned_none ) }
    // Memory of our own, its pages put in place by this thread and only then
    // locked. The driver's allocator does both under its one lock: every
    // other thread's CUDA calls wait, 0.35 s a GiB, where locking alone is
    // 0.1 s. (In 4 KiB pages: huge ones take four times as long to lock.)
    : ( Vec u ) own ( vec_zeroed [u] + bytes GPU_PIN_ALIGN )
    : i a & + # i ( vec_data [u] own ) - GPU_PIN_ALIGN 1 - 0 GPU_PIN_ALIGN
    : i32 _h ( madvise # *u a bytes # i32 15 )
    // (a byte a page: `a` + bytes is within `own`, a page longer)
    : *u page # *u a
    : ~ i at 0
    ~ < at bytes {
        = . page at # u 0
        = at + at 4096
    }
    ? == ( cuda_host_lock # *u a bytes ) 0 {
        ^ @ GpuPinned { a bytes @ ?GpuRes { T @ GpuRes { ( arc_new [GpuResImpl] @ GpuResImpl { GPU_RES_LOCKED a 0 . g own own } ) } } }
    } {}
    // (a system that will not lock it: the driver's own)
    : i p # i ( cuda_host_alloc bytes )
    ? == p 0 { ^ ( gpu_pinned_none ) } {}
    ^ @ GpuPinned { p bytes ( __gpu_res g GPU_RES_PINNED p ) }
}

unsafe @ gpu_pinned_none → GpuPinned { ^ @ GpuPinned { 0 0 ( __gpu_nores ) } }

@ gpu_pinned_ok GpuPinned h → b { ^ != . h base 0 }

@ gpu_pinned_bytes GpuPinned h → i { ^ . h bytes }

// The i64 at byte `off` of it (8-aligned, inside it: a panic otherwise) —
// what a transfer from the device brought, once gpu_xfer_wait has it — and
// one written there for a transfer to the device to take.
@ gpu_pinned_i64 GpuPinned h i off → i {
    ? | | < off 0 != % off 8 0 > off - . h bytes 8 { ( nurl_panic `gpu_pinned_i64: outside the memory` ) } {}
    ^ ( __gpu_pinned_word h off )
}

// Its bytes [off, off + n) as the host reads and writes them, or as f32 (n
// floats): empty when they are not all inside it. The view is the memory's as
// long as somebody holds `h`; what a transfer moves meanwhile is the caller's
// to know.
unsafe @ gpu_pinned_bytes_at GpuPinned h i off i n → ( Slice u ) {
    ? | | < off 0 < n 1 > n - . h bytes off { ^ ( slice_from_raw [u] # *u 0 0 ) } {}
    ^ ( slice_from_raw [u] # *u + . h base off n )
}

unsafe @ gpu_pinned_f32_at GpuPinned h i off i n → ( Slice f32 ) {
    ? | | | < off 0 != % off 4 0 < n 1 > n / - . h bytes off 4 { ^ ( slice_from_raw [f32] # *f32 0 0 ) } {}
    ^ ( slice_from_raw [f32] # *f32 + . h base off n )
}

// (`off` is checked by the caller above.)
unsafe @ __gpu_pinned_word GpuPinned h i off → i { ^ . # *i + . h base off 0 }

@ gpu_pinned_put_i64 GpuPinned h i off i x → v {
    ? | | < off 0 != % off 8 0 > off - . h bytes 8 { ( nurl_panic `gpu_pinned_put_i64: outside the memory` ) } {}
    ( __gpu_pinned_word_put h off x )
}

unsafe @ __gpu_pinned_word_put GpuPinned h i off i x → v { = . # *i + . h base off 0 x }

// The same memory, held once more.
unsafe @ gpu_pinned_share GpuPinned h → GpuPinned {
    ^ @ GpuPinned { . h base . h bytes ?? . h own { T r → @ ?GpuRes { T ( GpuRes_share r ) } F → @ ?GpuRes { F } } }
}

// Where kernels of `g` find the memory: they read and write it over the
// bus, at the rate of a copy when they go through it in order. 0: they
// cannot. (An address; gpukit's gk_pinned_buf hands out the buffer.)
unsafe @ gpu_pinned_addr Gpu g GpuPinned h → i {
    ? == . h base 0 { ^ 0 } {}
    ? == __gpu_backend 3 { ^ 0 } {}
    ? != __gpu_backend 0 { ^ . h base } {}
    ? ( cuda_ctx_bind . g ctx ) {} { ^ 0 }
    ^ ( cuda_host_dptr # *u . h base )
}

// ── marks ───────────────────────────────────────────────────────────
//
// A point behind the work submitted to a device so far — graphs that were
// only started included. The host can wait for it while the device goes on
// with what was submitted after it, and a transfer can begin there.
raw : GpuMark { i ev i ctx b ok ? GpuRes own }

unsafe @ gpu_mark Gpu g → GpuMark {
    ? != __gpu_backend 0 { ^ @ GpuMark { 0 0 T ( __gpu_nores ) } } {}
    ? ( cuda_ctx_bind . g ctx ) {} { ^ @ GpuMark { 0 . g ctx F ( __gpu_nores ) } }
    : i ev ( cuda_event_create )
    : b ok & != ev 0 == ( cuda_event_mark ev ) 0
    ^ @ GpuMark { ev . g ctx ok ( __gpu_res g GPU_RES_EVENT ev ) }
}

// The same mark, held once more.
unsafe @ gpu_mark_share GpuMark m → GpuMark {
    ^ @ GpuMark { . m ev . m ctx . m ok ?? . m own { T r → @ ?GpuRes { T ( GpuRes_share r ) } F → @ ?GpuRes { F } } }
}

// Everything before the mark is over: T (F: it could not be told).
@ gpu_mark_wait GpuMark m → b {
    ? | ! . m ok == . m ev 0 { ^ . m ok } {}
    ^ ( __gpu_mark_sync . m ctx . m ev )
}

// (both are the mark's own.)
unsafe @ __gpu_mark_sync i ctx i ev → b { ^ & ( cuda_ctx_bind ctx ) == ( cuda_event_sync ev ) 0 }

// One copy of a transfer: all of `dev` against the bytes of `host` from
// `off` on.
: GpuPinCopy { GpuBuffer dev GpuPinned host i off }

raw : GpuXferImpl { i up i dn i ctx b ok ( Vec GpuPinCopy ) ups ( Vec GpuPinCopy ) dns }

% Drop GpuXferImpl {
    unsafe @ drop GpuXferImpl x → v {
        // (waited for before the memory it holds goes: its fields are
        // dropped after this)
        : b _w ( __gpu_xfer_join . x up . x dn . x ctx . x ok )
        // (events are CUDA's: without one, `ctx` need not be a context of
        // the driver's)
        ? & == . x up 0 == . x dn 0 { ^ } {}
        : b _b ( cuda_ctx_bind . x ctx )
        ( cuda_event_free . x up )
        ( cuda_event_free . x dn )
    }
}

: GpuXfer { ( Arc GpuXferImpl ) a }

raw @ __gpu_xfer_join i up i dn i ctx b ok → b {
    ? & == up 0 == dn 0 { ^ ok } {}
    : b bound ( cuda_ctx_bind ctx )
    : i ru ? == up 0 0 ( cuda_event_sync up )
    : i rd ? == dn 0 0 ( cuda_event_sync dn )
    ^ & & & ok bound == ru 0 == rd 0
}

// Every copy inside its two sides, on `g`'s device?
@ __gpu_xfer_fits Gpu g ( Vec GpuPinCopy ) cs → b {
    : ~ i k 0
    ~ < k ( vec_len [GpuPinCopy] cs ) {
        ?? ( vec_get [GpuPinCopy] cs k ) {
            T c → {
                ? | == . . c dev dptr 0 == . . c host base 0 { ^ F } {}
                ? != . . c dev ctx . g ctx { ^ F } {}
                ? | < . c off 0 > . . c dev bytes - . . c host bytes . c off { ^ F } {}
            }
            F → {}
        }
        = k + k 1
    }
    ^ T
}

// A read of a file into page-locked memory: `n` bytes of `f` from offset
// `off`, to the memory's byte `at`.
: GpuPinRead { i at PFile f i off i n }

// Reads under way (gpu_pinned_read_start): what each has got, and how many
// threads are at them still.
: GpuReadState { ( Vec i ) got i busy }

: GpuReadingImpl { ( Locked GpuReadState ) box }

% Drop GpuReadingImpl {
    // (the memory is the owner's to use again only once nothing writes it)
    @ drop GpuReadingImpl r → v { : ( Vec i ) _g ( __gpu_reading_join . r box ) }
}

: GpuReading { ( Arc GpuReadingImpl ) a }

@ __gpu_reading_join ( Locked GpuReadState ) box → ( Vec i ) {
    ^ ( locked_await [GpuReadState ( Vec i )] box \ inout GpuReadState r → ?( Vec i ) { ^ ? == . r busy 0 @ ?( Vec i ) { T ( mem_dup . r got ) } @ ?( Vec i ) { F } } )
}

// Start every read of `rs`, up to `nt` of them under way at once, and
// return: several such sets side by side keep a disk's queue filled. The
// reads are in the order of their places in the memory and share none of it
// — otherwise, or when one does not fit, nothing is read and all have
// failed — so that the threads write apart; two sets under way must not
// share any either. A direct handle's rules (PFILE_READ_DIRECT) are the
// caller's; the memory starts on a GPU_PIN_ALIGN. What a transfer under way
// copies from here is not to be read over (gpu_xfer_wait first).
unsafe @ gpu_pinned_read_start GpuPinned h ( Vec GpuPinRead ) rs i nt → GpuReading {
    : i n ( vec_len [GpuPinRead] rs )
    : ~ b fits != . h base 0
    : ~ i end 0
    : ( Vec i ) none ( vec_new [i] )
    : ~ i k 0
    ~ < k n {
        : GpuPinRead r ( vec_at [GpuPinRead] rs k )
        ? | | < . r at end < . r n 0 > . r n - . h bytes . r at { = fits F } { = end + . r at . r n }
        ( vec_push [i] none -1 )
        = k + k 1
    }
    : i lanes ? & fits > n 0 ? < nt n ? < nt 1 1 nt n 0
    : ( Locked GpuReadState ) box ( locked_new [GpuReadState] @ GpuReadState { none lanes } )
    : i base . h base
    // every lanes-th read a thread's, its own list of them
    : ~ i l 0
    ~ < l lanes {
        : ( Vec GpuPinRead ) mine ( __gpu_read_part rs l lanes )
        : i first l
        : ( Locked GpuReadState ) out ( Locked_share [GpuReadState] box )
        : GpuPinned keep ( gpu_pinned_share h )
        : ( @ v ) body \ → v { ( __gpu_read_lane keep mine first lanes out ) }
        ?? ( thread_spawn_owned body ) {
            T t → { ( thread_detach t ) }
            // (no thread to be had: read here)
            F _ → { ( __gpu_read_lane h ( __gpu_read_part rs l lanes ) l lanes box ) }
        }
        = l + l 1
    }
    ^ @ GpuReading { ( arc_new [GpuReadingImpl] @ GpuReadingImpl { box } ) }
}

// The reads of `r` have ended: for each, how many bytes the file had (fewer
// than asked only at its end), -1 when it could not be read.
@ gpu_pinned_read_wait GpuReading r → ( Vec i ) { ^ ( __gpu_reading_join . ( arc_get [GpuReadingImpl] . r a ) box ) }

// Have they, already? (gpu_pinned_read_wait would not wait.)
@ gpu_pinned_read_over GpuReading r → b {
    ^ ( locked_apply [GpuReadState b] . ( arc_get [GpuReadingImpl] . r a ) box \ inout GpuReadState s → b { ^ == . s busy 0 } )
}

// The two in one.
@ gpu_pinned_read GpuPinned h ( Vec GpuPinRead ) rs i nt → ( Vec i ) { ^ ( gpu_pinned_read_wait ( gpu_pinned_read_start h rs nt ) ) }

// Reads first, first + step, … of `rs`, a list of its own.
@ __gpu_read_part ( Vec GpuPinRead ) rs i first i step → ( Vec GpuPinRead ) {
    : ( Vec GpuPinRead ) out ( vec_new [GpuPinRead] )
    : ~ i k first
    ~ < k ( vec_len [GpuPinRead] rs ) {
        : GpuPinRead r ( vec_at [GpuPinRead] rs k )
        ( vec_push [GpuPinRead] out @ GpuPinRead { . r at ( PFile_share . r f ) . r off . r n } )
        = k + k step
    }
    ^ out
}

// One thread's reads, into memory it keeps alive: their counts to got[first],
// got[first + step], …
unsafe @ __gpu_read_lane GpuPinned h ( Vec GpuPinRead ) rs i first i step ( Locked GpuReadState ) res → v {
    : i base . h base
    : ~ i j 0
    ~ < j ( vec_len [GpuPinRead] rs ) {
        : GpuPinRead r ( vec_at [GpuPinRead] rs j )
        : i got ?? ( pfile_read_at . r f ( slice_from_raw [u] # *u + base . r at . r n ) . r off ) { T g → g F _ → -1 }
        : i to + first * j step
        ( locked_update [GpuReadState] res \ inout GpuReadState v → v { : b _s ( vec_set [i] . v got to got ) } )
        = j + j 1
    }
    ( locked_update [GpuReadState] res \ inout GpuReadState v → v { = . v busy - . v busy 1 } )
}

: GpuXferSpan { i at i end b up }

// What the copies of one direction touch, on the device (host F) or in the
// memory (T).
@ __gpu_xfer_spans inout ( Vec GpuXferSpan ) sp ( Vec GpuPinCopy ) cs b up b host → v {
    : ~ i k 0
    ~ < k ( vec_len [GpuPinCopy] cs ) {
        ?? ( vec_get [GpuPinCopy] cs k ) {
            T c → {
                : i at ? host + . . c host base . c off . . c dev dptr
                ( vec_push [GpuXferSpan] sp @ GpuXferSpan { at + at . . c dev bytes up } )
            }
            F → {}
        }
        = k + k 1
    }
}

// No byte there is both an upload's and a download's?
@ __gpu_xfer_apart ( Vec GpuPinCopy ) ups ( Vec GpuPinCopy ) dns b host → b {
    ? | == ( vec_len [GpuPinCopy] ups ) 0 == ( vec_len [GpuPinCopy] dns ) 0 { ^ T } {}
    : ~ ( Vec GpuXferSpan ) sp ( vec_new [GpuXferSpan] )
    ( __gpu_xfer_spans sp ups T host )
    ( __gpu_xfer_spans sp dns F host )
    ( sort_by [GpuXferSpan] sp \ GpuXferSpan a GpuXferSpan b → i { ^ ? < . a at . b at -1 ? > . a at . b at 1 0 } )
    // how far each direction's spans so far reach: one that starts before
    // the other's end shares bytes with it
    : ~ i eu -1
    : ~ i ed -1
    : ~ i k 0
    ~ < k ( vec_len [GpuXferSpan] sp ) {
        : GpuXferSpan x ( vec_at [GpuXferSpan] sp k )
        ? > . x end . x at {
            ? < . x at ? . x up ed eu { ^ F } {}
            ? . x up { ? > . x end eu { = eu . x end } {} } { ? > . x end ed { = ed . x end } {} }
        } {}
        = k + k 1
    }
    ^ T
}

// Start the copies: `ups` to the device, `dns` from it, the two directions
// at the same time and beside whatever kernels run. They begin after the
// work already submitted to the device — so a download reads what that work
// wrote — but nothing submitted later waits for them: gpu_xfer_wait before
// launching a kernel that reads what an upload brings (or gpu_graph_behind,
// for graphs), before starting an
// upload over what a download takes, and before a kernel writes it. F from
// gpu_xfer_wait (and nothing started) when a copy does not fit its sides or
// lives on another device than `g`, or when an upload and a download touch
// the same bytes on either side: nothing orders the two directions.
unsafe @ gpu_xfer Gpu g sink ( Vec GpuPinCopy ) ups sink ( Vec GpuPinCopy ) dns → GpuXfer {
    ^ ( __gpu_xfer_start g 0 ups dns )
}

// The same behind the mark `m` alone, not behind what was submitted since:
// the copies run beside kernels already under way. Those must neither read
// nor write what is copied — nothing orders them.
unsafe @ gpu_xfer_after Gpu g GpuMark m sink ( Vec GpuPinCopy ) ups sink ( Vec GpuPinCopy ) dns → GpuXfer {
    ? & . m ok | != __gpu_backend 0 & != . m ev 0 == . m ctx . g ctx {} { ^ @ GpuXfer { ( arc_new [GpuXferImpl] @ GpuXferImpl { 0 0 . g ctx F ups dns } ) } }
    ^ ( __gpu_xfer_start g . m ev ups dns )
}

// The same behind the uploads of `first`: a download over what one of them
// was read from, say. (It has none: behind the work submitted so far.)
unsafe @ gpu_xfer_behind Gpu g GpuXfer first sink ( Vec GpuPinCopy ) ups sink ( Vec GpuPinCopy ) dns → GpuXfer {
    : *GpuXferImpl p ( arc_ptr [GpuXferImpl] . first a )
    ? & . p ok | != __gpu_backend 0 == . p ctx . g ctx {} { ^ @ GpuXfer { ( arc_new [GpuXferImpl] @ GpuXferImpl { 0 0 . g ctx F ups dns } ) } }
    ^ ( __gpu_xfer_start g . p up ups dns )
}

// Every graph started on `g` from here on (gpu_graph_start) begins, on the
// device, once the uploads of `x` are over, and the host waits for neither.
// F when they will not: the transfer did not start, or is another device's.
// Graphs only: gpu_xfer_wait before a launch, a copy or a capture that reads
// what the transfer brings.
unsafe @ gpu_graph_behind Gpu g GpuXfer x → b {
    : *GpuXferImpl p ( arc_ptr [GpuXferImpl] . x a )
    ? . p ok {} { ^ F }
    ? == __gpu_backend 0 {} { ^ T }
    ? == . p ctx . g ctx {} { ^ F }
    ? == . p up 0 { ^ T } {}
    ^ & ( cuda_ctx_bind . g ctx ) ( cuda_graphs_after . p up )
}

// The same for everything launched on `g` from here on — kernels one by one
// as well as graphs —, so that a program whose launches read what transfers
// bring can hand the device all of it at once. (Where only graphs follow,
// gpu_graph_behind: to start one the host waits for what was launched before
// it, and here that is this wait.) F as above.
unsafe @ gpu_launch_behind Gpu g GpuXfer x → b {
    : *GpuXferImpl p ( arc_ptr [GpuXferImpl] . x a )
    ? ( gpu_graph_behind g x ) {} { ^ F }
    ? | != __gpu_backend 0 == . p up 0 { ^ T } {}
    ^ == ( cuda_stream_wait 0 . p up ) 0
}

// (after: the event they begin behind; 0: the launch streams' work so far)
unsafe @ __gpu_xfer_start Gpu g i after sink ( Vec GpuPinCopy ) ups sink ( Vec GpuPinCopy ) dns → GpuXfer {
    : ~ b ok & ( __gpu_xfer_fits g ups ) ( __gpu_xfer_fits g dns )
    ? ok { = ok & ( __gpu_xfer_apart ups dns F ) ( __gpu_xfer_apart ups dns T ) } {}
    : ~ i eu 0
    : ~ i ed 0
    ? ok {
        ? == __gpu_backend 0 {
            = ok ( cuda_ctx_bind . g ctx )
            ? & ok > ( vec_len [GpuPinCopy] ups ) 0 {
                = eu ( cuda_event_create )
                = ok & != eu 0 == ( __gpu_xfer_go ups 1 eu after ) 0
            } {}
            ? & ok > ( vec_len [GpuPinCopy] dns ) 0 {
                = ed ( cuda_event_create )
                = ok & != ed 0 == ( __gpu_xfer_go dns 2 ed after ) 0
            } {}
            // (one that failed part way: what did start has ended before
            // the memory can go)
            ? ok {} { : i _s ( cuda_sync ) }
        } {
            ( __gpu_xfer_host ups T )
            ( __gpu_xfer_host dns F )
        }
    } {}
    ^ @ GpuXfer { ( arc_new [GpuXferImpl] @ GpuXferImpl { eu ed . g ctx ok ups dns } ) }
}

// The CPU backend's transfer: done when it returns.
raw @ __gpu_xfer_host ( Vec GpuPinCopy ) cs b up → v {
    : ~ i k 0
    ~ < k ( vec_len [GpuPinCopy] cs ) {
        ?? ( vec_get [GpuPinCopy] cs k ) {
            T c → {
                : i h + . . c host base . c off
                ? up { ( nurl_memcpy # *u . . c dev dptr # *u h . . c dev bytes ) } { ( nurl_memcpy # *u h # *u . . c dev dptr . . c dev bytes ) }
            }
            F → {}
        }
        = k + k 1
    }
}

// The copies of one direction (which: cuda_ctx_stream's) issued on its
// stream — behind the event `after`, or (0) the launch streams' work so
// far — `ev` recorded after them.
raw @ __gpu_xfer_go ( Vec GpuPinCopy ) cs i which i ev i after → i {
    : b free != after 0
    : i st ( cuda_ctx_stream which )
    ? == st 0 { ^ -1 } {}
    : i gs ( cuda_ctx_stream 0 )
    : ~ i rc ? free ( cuda_stream_wait st after ) ( cuda_event_record_on ev 0 )
    ? & ! free == rc 0 { = rc ( cuda_stream_wait st ev ) } {}
    ? & & ! free == rc 0 != gs 0 { = rc ( cuda_event_record_on ev gs ) } {}
    ? & & ! free == rc 0 != gs 0 { = rc ( cuda_stream_wait st ev ) } {}
    : ~ i k 0
    ~ & == rc 0 < k ( vec_len [GpuPinCopy] cs ) {
        ?? ( vec_get [GpuPinCopy] cs k ) {
            T c → {
                : i h + . . c host base . c off
                = rc ? == which 1 ( cuda_htod_async . . c dev dptr # *u h . . c dev bytes st ) ( cuda_dtoh_async # *u h . . c dev dptr . . c dev bytes st )
            }
            F → {}
        }
        = k + k 1
    }
    ? == rc 0 { = rc ( cuda_event_record_on ev st ) } {}
    ^ rc
}

// Every copy of `x` has finished: T, or F when one could not run.
unsafe @ gpu_xfer_wait GpuXfer x → b {
    : *GpuXferImpl p ( arc_ptr [GpuXferImpl] . x a )
    ^ ( __gpu_xfer_join . p up . p dn . p ctx . p ok )
}

// ── pinned staging for large uploads (CUDA) ─────────────────────────
//
// cuMemcpyHtoD from PAGEABLE memory makes the driver stage every chunk
// through its own small pinned buffer on one thread — ~5 GB/s, so a
// 17 GB model spends ~3.5 s of pure CPU in the driver. Staging through
// two of our own pinned buffers instead lets the host memcpy of chunk
// N+1 overlap the DMA of chunk N (async copies from pinned memory are
// truly asynchronous), which approaches max(memcpy, PCIe) rather than
// their sum. The buffers are lazy-allocated on the first large upload
// and reused; gpu_staging_free releases them (a loader should call it
// once the weights are up — 128 MB of page-locked memory is not free).
: ~ i __gpu_stage_a 0

: ~ i __gpu_stage_b 0

// Whoever stages an upload, or frees the pair, holds this first: two
// threads uploading at once take turns at the buffers instead of filling
// the same one, and a free never lands under a copy in flight.
@ __gpu_stage_lk0 → ( Locked i ) { ^ ( locked_new [i] 0 ) }

: ( Locked i ) g_gpu_stage_lk ( __gpu_stage_lk0 )

@ __GPU_STAGE_CHUNK → i { ^ 67108864 }

// memcpy a chunk in four parallel stripes (three pthreads + the caller).
// A single thread copying out of the page cache tops out around 5 GB/s,
// and at model sizes that — not PCIe — is the upload wall; stripes
// scale it. Any failed spawn falls back to copying that stripe inline,
// so the copy is correct with no threads at all (WASI).
unsafe @ __gpu_par_memcpy i dst i src i n → v {
    ? < n 8388608 {
        ( nurl_memcpy # *u dst # *u src n )
        ^ {}
    } {}
    : i q / n 4
    : i o2 * q 2
    : i o3 * q 3
    : ( @ v ) w1 \ → v { ( nurl_memcpy # *u + dst q # *u + src q q ) }
    : ( @ v ) w2 \ → v { ( nurl_memcpy # *u + dst o2 # *u + src o2 q ) }
    : ( @ v ) w3 \ → v { ( nurl_memcpy # *u + dst o3 # *u + src o3 - n o3 ) }
    // Owned spawns: the runtime frees each closure's env when its body
    // returns (a borrowing spawn left one env per stripe behind — three
    // 16-byte blocks per large upload, found by LeakSanitizer). A spawn
    // that fails runs the stripe here and frees the env by hand.
    ?? ( thread_spawn_owned w1 ) {
        T t1 → {
            ?? ( thread_spawn_owned w2 ) {
                T t2 → {
                    ?? ( thread_spawn_owned w3 ) {
                        T t3 → {
                            ( nurl_memcpy # *u dst # *u src q )
                            : i _j3 ( thread_join t3 )
                        }
                        F _ → {
                            ( nurl_memcpy # *u dst # *u src q )
                            ( w3 )
                        }
                    }
                    : i _j2 ( thread_join t2 )
                }
                F _ → {
                    ( nurl_memcpy # *u dst # *u src q )
                    ( w2 )
                    ( w3 )
                }
            }
            : i _j1 ( thread_join t1 )
        }
        F _ → {
            ( nurl_memcpy # *u dst # *u src q )
            ( w1 )
            ( w2 )
            ( w3 )
        }
    }
}

// Give the pinned staging pair back (a loader calls this once its weights
// are up). Waits for any staged upload still running.
@ gpu_staging_free → v {
    : i t ( locked_take [i] g_gpu_stage_lk )
    ( __gpu_staging_free_in )
    ( locked_restore [i] g_gpu_stage_lk t )
}

unsafe @ __gpu_staging_free_in → v {
    ? != __gpu_stage_a 0 { : i _f1 ( cuda_host_free # *u __gpu_stage_a ) = __gpu_stage_a 0 } {}
    ? != __gpu_stage_b 0 { : i _f2 ( cuda_host_free # *u __gpu_stage_b ) = __gpu_stage_b 0 } {}
}

raw @ __gpu_upload_staged i dptr * u host i bytes → i {
    : i t ( locked_take [i] g_gpu_stage_lk )
    : i r ( __gpu_upload_staged_in dptr host bytes )
    ( locked_restore [i] g_gpu_stage_lk t )
    ^ r
}

raw @ __gpu_upload_staged_in i dptr * u host i bytes → i {
    ? == __gpu_stage_a 0 { = __gpu_stage_a # i ( cuda_host_alloc ( __GPU_STAGE_CHUNK ) ) } {}
    ? == __gpu_stage_b 0 { = __gpu_stage_b # i ( cuda_host_alloc ( __GPU_STAGE_CHUNK ) ) } {}
    ? | == __gpu_stage_a 0 == __gpu_stage_b 0 {
        // pinned allocation failed — the plain path still works
        ( __gpu_staging_free_in )
        ^ ( cuda_htod dptr host bytes )
    } {}
    : ~ i off 0
    : ~ i k 0
    : ~ b pend_a F
    : ~ b pend_b F
    : ~ i rc 0
    ~ & == rc 0 < off bytes {
        : ~ i n - bytes off
        ? > n ( __GPU_STAGE_CHUNK ) { = n ( __GPU_STAGE_CHUNK ) } {}
        : i buf ? == k 0 __gpu_stage_a __gpu_stage_b
        // the DMA that last read this buffer must be done before the
        // memcpy below overwrites it
        : b pend ? == k 0 pend_a pend_b
        ? pend {
            = rc ( cuda_stream_sync 0 )
            = pend_a F
            = pend_b F
        } {}
        ? == rc 0 {
            ( __gpu_par_memcpy buf + # i host off n )
            = rc ( cuda_htod_async + dptr off # *u buf n 0 )
            ? == k 0 { = pend_a T } { = pend_b T }
        } {}
        = k - 1 k
        = off + off n
    }
    ? == rc 0 { = rc ( cuda_stream_sync 0 ) } {}
    ^ rc
}

// ── one streamed upload for many tensors ───────────────────────────
//
// A model is a thousand tensors and most of them are a few megabytes:
// below the staged path's 64 MB chunk, so each went up as its own
// synchronous copy out of pageable memory — the driver staging it through
// its own small pinned buffer, one thread, ~4 GB/s, nothing overlapping
// anything. `gpu_upload_batch` takes the whole list as ONE byte stream: it
// packs tensors back to back into the pinned staging pair, four threads
// filling a chunk while the DMA of the previous one drains (each buffer
// waits on its OWN event, so a fill never waits for the other buffer's
// copy), and issues one async copy per tensor out of the chunk. large-v3's
// 3.1 GB, 1,200 tensors: 0.65 s becomes ~0.3 s, bounded by PCIe rather
// than the driver.
//
// `host` is an address (`# i` of the pointer) so an entry is a plain value.
// Every dptr must be a live allocation of `g`'s of at least `bytes`.
// 0 == success; on the CPU/WebGPU backends the list is uploaded one entry
// at a time.
raw : GpuCopy { i dptr i host i bytes }

// Copy the parts of every segment that fall inside [lo, hi) of the chunk.
// Segments are four parallel arrays (buffer offset, host address, length,
// device address) so a stripe worker takes plain addresses, not a Vec.
unsafe @ __gpu_seg_copy i pb i ph i pn i cnt i buf i lo i hi → v {
    : *i vb # *i pb
    : *i vh # *i ph
    : *i vn # *i pn
    : ~ i k 0
    ~ < k cnt {
        : i boff . vb k
        : i a ? > boff lo boff lo
        : i e0 + boff . vn k
        : i e ? < e0 hi e0 hi
        ? > e a {
            ( nurl_memcpy # *u + buf a # *u + . vh k - a boff - e a )
        } {}
        = k + k 1
    }
}

// Fill one chunk (`fill` bytes of segments) into `buf` on four stripes and
// issue its DMAs. `ev` is recorded after the last copy; the caller syncs
// it before the buffer is filled again. 0 == success.
unsafe @ __gpu_batch_flush ( Vec i ) sb ( Vec i ) sh ( Vec i ) sn ( Vec i ) sd i buf i fill i ev → i {
    : i cnt ( vec_len [i] sb )
    : i pb # i ( vec_data [i] sb )
    : i ph # i ( vec_data [i] sh )
    : i pn # i ( vec_data [i] sn )
    ? < fill 8388608 {
        ( __gpu_seg_copy pb ph pn cnt buf 0 fill )
    } {
        : i q / fill 4
        : i o2 * q 2
        : i o3 * q 3
        : ( @ v ) w1 \ → v { ( __gpu_seg_copy pb ph pn cnt buf q o2 ) }
        : ( @ v ) w2 \ → v { ( __gpu_seg_copy pb ph pn cnt buf o2 o3 ) }
        : ( @ v ) w3 \ → v { ( __gpu_seg_copy pb ph pn cnt buf o3 fill ) }
        // owned spawns, inline fallback — the same shape as __gpu_par_memcpy
        ?? ( thread_spawn_owned w1 ) {
            T t1 → {
                ?? ( thread_spawn_owned w2 ) {
                    T t2 → {
                        ?? ( thread_spawn_owned w3 ) {
                            T t3 → {
                                ( __gpu_seg_copy pb ph pn cnt buf 0 q )
                                : i _j3 ( thread_join t3 )
                            }
                            F _ → {
                                ( __gpu_seg_copy pb ph pn cnt buf 0 q )
                                ( w3 )
                            }
                        }
                        : i _j2 ( thread_join t2 )
                    }
                    F _ → {
                        ( __gpu_seg_copy pb ph pn cnt buf 0 q )
                        ( w2 )
                        ( w3 )
                    }
                }
                : i _j1 ( thread_join t1 )
            }
            F _ → {
                ( __gpu_seg_copy pb ph pn cnt buf 0 q )
                ( w1 )
                ( w2 )
                ( w3 )
            }
        }
    }
    : ~ i rc 0
    : ~ i k 0
    ~ & == rc 0 < k cnt {
        : ~ i boff 0
        : ~ i n 0
        : ~ i dptr 0
        ?? ( vec_get [i] sb k ) { T x → { = boff x } F → {} }
        ?? ( vec_get [i] sn k ) { T x → { = n x } F → {} }
        ?? ( vec_get [i] sd k ) { T x → { = dptr x } F → {} }
        = rc ( cuda_htod_async dptr # *u + buf boff n 0 )
        = k + k 1
    }
    ? == rc 0 { = rc ( cuda_event_record ev ) } {}
    ^ rc
}

// The one-at-a-time shape every other backend takes, and CUDA's fallback
// when the pinned staging pair or the events cannot be had.
raw @ __gpu_upload_each Gpu g ( Vec GpuCopy ) items → i {
    : ~ i rc 0
    : ~ i k 0
    ~ & == rc 0 < k ( vec_len [GpuCopy] items ) {
        ?? ( vec_get [GpuCopy] items k ) {
            T c → { = rc ( gpu_upload ( gpu_buffer_view g . c dptr . c bytes ) # *u . c host ) }
            F → {}
        }
        = k + k 1
    }
    ^ rc
}

raw @ gpu_upload_batch Gpu g ( Vec GpuCopy ) items → i {
    ? != __gpu_backend 0 { ^ ( __gpu_upload_each g items ) } {}
    ? ( cuda_ctx_bind . g ctx ) {} { ^ -1 }
    : i t ( locked_take [i] g_gpu_stage_lk )
    : i r ( __gpu_upload_batch_in g items )
    ( locked_restore [i] g_gpu_stage_lk t )
    ^ r
}

raw @ __gpu_upload_batch_in Gpu g ( Vec GpuCopy ) items → i {
    ? == __gpu_stage_a 0 { = __gpu_stage_a # i ( cuda_host_alloc ( __GPU_STAGE_CHUNK ) ) } {}
    ? == __gpu_stage_b 0 { = __gpu_stage_b # i ( cuda_host_alloc ( __GPU_STAGE_CHUNK ) ) } {}
    ? | == __gpu_stage_a 0 == __gpu_stage_b 0 {
        ( __gpu_staging_free_in )
        ^ ( __gpu_upload_each g items )
    } {}
    : i eva ( cuda_event_create )
    : i evb ( cuda_event_create )
    ? | == eva 0 == evb 0 {
        ( cuda_event_free eva )
        ( cuda_event_free evb )
        ^ ( __gpu_upload_each g items )
    } {}
    : i chunk ( __GPU_STAGE_CHUNK )
    : ( Vec i ) sb ( vec_new [i] )
    : ( Vec i ) sh ( vec_new [i] )
    : ( Vec i ) sn ( vec_new [i] )
    : ( Vec i ) sd ( vec_new [i] )
    : ~ i side 0  // which staging buffer is being filled
    : ~ b pend_a F
    : ~ b pend_b F
    : ~ i fill 0
    : ~ i rc 0
    : ~ i it 0
    : i n_items ( vec_len [GpuCopy] items )
    // the partial chunk at the end flushes on the same path as a full one:
    // the loop runs once more past the last item with nothing to add
    ~ & == rc 0 <= it n_items {
        : ~ i bytes 0
        : ~ i host 0
        : ~ i dptr 0
        ? < it n_items {
            ?? ( vec_get [GpuCopy] items it ) {
                T c → { = bytes . c bytes = host . c host = dptr . c dptr }
                F → {}
            }
        } {}
        : ~ i off 0
        : ~ b more T
        ~ & == rc 0 more {
            : i room - chunk fill
            : i left - bytes off
            : i n ? < left room left room
            ? > n 0 {
                ( vec_push [i] sb fill )
                ( vec_push [i] sh + host off )
                ( vec_push [i] sn n )
                ( vec_push [i] sd + dptr off )
                = fill + fill n
                = off + off n
            } {}
            : b last & == it n_items > fill 0
            ? | == fill chunk last {
                : i buf ? == side 0 __gpu_stage_a __gpu_stage_b
                : i ev ? == side 0 eva evb
                : b pend ? == side 0 pend_a pend_b
                // the DMA that last read this buffer must be done before the
                // fill below overwrites it — wait on ITS event, not the stream
                ? pend { = rc ( cuda_event_sync ev ) } {}
                ? == rc 0 { = rc ( __gpu_batch_flush sb sh sn sd buf fill ev ) } {}
                ? == side 0 { = pend_a T } { = pend_b T }
                = side - 1 side
                = fill 0
                ( vec_clear [i] sb )
                ( vec_clear [i] sh )
                ( vec_clear [i] sn )
                ( vec_clear [i] sd )
            } {}
            ? >= off bytes { = more F } {}
        }
        = it + it 1
    }
    ? == rc 0 { = rc ( cuda_stream_sync 0 ) } {}
    ( cuda_event_free eva )
    ( cuda_event_free evb )
    ^ rc
}

// A host range the caller page-locked with gpu_host_register: copies
// whose source lies inside it are direct DMA already, so the staged
// path (an extra pass through DRAM) must NOT intercept them.
: ~ i __gpu_reg_base 0

: ~ i __gpu_reg_size 0

// Page-lock an existing host range (an mmap'd model file) so uploads
// from it become direct DMA at PCIe rate — no host memcpy at all. At
// most ONE range is tracked; returns F when registration fails (not a
// CUDA backend, read-only registration unsupported, out of lockable
// memory) and uploads simply keep their staged path.
unsafe @ gpu_host_register * u p i bytes → b {
    ? != __gpu_backend 0 { ^ F } {}
    ? != ( cuda_host_register p bytes ) 0 { ^ F } {}
    = __gpu_reg_base # i p
    = __gpu_reg_size bytes
    ^ T
}

unsafe @ gpu_host_unregister * u p → v {
    ? != __gpu_backend 0 { ^ {} } {}
    ? == # i p __gpu_reg_base {
        : i _u ( cuda_host_unregister p )
        = __gpu_reg_base 0
        = __gpu_reg_size 0
    } {}
}

@ __gpu_in_reg i addr i bytes → b {
    ? == __gpu_reg_base 0 { ^ F } {}
    ^ & >= addr __gpu_reg_base <= + addr bytes + __gpu_reg_base __gpu_reg_size
}

// Copy the buffer's worth of bytes host → device. 0 == success.
unsafe @ gpu_upload GpuBuffer dst * u host → i {
    ? == __gpu_backend 3 { ^ ( wgpu_upload . dst dptr host . dst bytes ) } {}
    ? != __gpu_backend 0 { ^ ( cpu_htod . dst dptr host . dst bytes ) } {}
    ? ( cuda_ctx_bind . dst ctx ) {} { ^ -1 }
    ? ( __gpu_in_reg # i host . dst bytes ) { ^ ( cuda_htod . dst dptr host . dst bytes ) } {}
    ? >= . dst bytes ( __GPU_STAGE_CHUNK ) { ^ ( __gpu_upload_staged . dst dptr host . dst bytes ) } {}
    ^ ( cuda_htod . dst dptr host . dst bytes )
}

// Device → device copy of dst's worth of bytes from `src` (-1, nothing
// copied, when src holds fewer). 0 == success. The two may live on two
// devices: the copy then goes peer to peer (through the host where the
// devices cannot reach each other), ordered after all work already
// submitted on either device and before any submitted after it — so a
// model split across devices needs no host sync at a boundary.
raw @ gpu_dtod GpuBuffer dst GpuBuffer src → i {
    ? < . src bytes . dst bytes { ^ -1 } {}
    ? == __gpu_backend 3 { ^ ( wgpu_dtod . dst dptr . src dptr . dst bytes ) } {}
    ? != __gpu_backend 0 { ^ ( cpu_htod . dst dptr # *u . src dptr . dst bytes ) } {}
    ? ( cuda_ctx_bind . dst ctx ) {} { ^ -1 }
    ^ ( cuda_dtod . dst dptr . dst ctx . src dptr . src ctx . dst bytes )
}

// Copy the buffer's worth of bytes device → host. 0 == success.
unsafe @ gpu_download * u host GpuBuffer src → i {
    ? == __gpu_backend 3 { ^ ( wgpu_download host . src dptr . src bytes ) } {}
    ? != __gpu_backend 0 { ^ ( cpu_dtoh host . src dptr . src bytes ) } {}
    ? ( cuda_ctx_bind . src ctx ) {} { ^ -1 }
    ^ ( cuda_dtoh host . src dptr . src bytes )
}

// ── kernel arguments ──────────────────────────────────────────────
// Each gpu_arg_* encodes one argument as an i64 cell. gpu_launch points
// a void** entry at each cell; CUDA reads sizeof(param) bytes from it, so
// a 4-byte int/float occupying the low bytes of an 8-byte cell is correct
// on little-endian.

@ gpu_arg_buffer GpuBuffer b → i { ^ . b dptr }  // device pointer
@ gpu_arg_i32 i v → i { ^ v }  // 32-bit int scalar
@ gpu_arg_i64 i v → i { ^ v }  // 64-bit int scalar
unsafe @ gpu_arg_f32 f v → i { ^ ( nurl_f32_to_bits # f32 v ) }  // 32-bit float scalar

// ── launch ────────────────────────────────────────────────────────
// 1-D launch: `grid` blocks of `block` threads. `args` is the Vec built
// from gpu_arg_*; its contiguous i64 backing IS the argument-value array,
// so we only build the pointer (void**) layer over it. 0 == success.
// The void** argument layer is rebuilt on EVERY launch — a decode step in
// a language model issues a few hundred of them, so a malloc/free pair per
// launch is pure overhead on the hot path. Keep one buffer and grow it
// on demand; a launch is synchronous with respect to reading the argument
// values (cuLaunchKernel copies them, cpu_launch reads them inline), so a
// single buffer per process is safe.
: ~ ( Vec i ) g_params 0
: ~ b g_params_made F

unsafe @ __gpu_params i n → *u {
    ? ! g_params_made {
        = g_params ( vec_with_cap [i] 16 )
        = g_params_made T
    } {}
    ~ < ( vec_len [i] g_params ) n { ( vec_push [i] g_params 0 ) }
    ^ # *u ( vec_data [i] g_params )
}

raw @ gpu_launch GpuKernel k i grid i block ( Vec i ) args → i {
    : i n ( vec_len [i] args )
    : i vbase # i ( vec_data [i] args )
    : *u params ( __gpu_params n )
    : ~ i idx 0
    ~ < idx n {
        ( nurl_poke params idx + vbase * idx 8 )
        = idx + idx 1
    }
    // cuLaunchKernel copies the argument values during the call, so the
    // void** layer is safe to reclaim as soon as it returns. The CPU backend
    // reads them synchronously inside cpu_launch, so it too is done on return.
    : ~ i r 0
    ? == __gpu_backend 3 { = r ( wgpu_launch . k func * grid block # *u vbase n ) } {
        ? != __gpu_backend 0 { = r ( cpu_launch . k func # i params grid block ) } {
            // (into the kernel's own context: its module was loaded there)
            = r ? ( cuda_ctx_bind . k ctx ) ( cuda_launch . k func grid block params ) 201
        }
    }
    ^ r
}

// Convenience: ceil-divide for picking a grid size from N and block size.
@ gpu_grid i n i block → i { ^ / + n - block 1 block }
