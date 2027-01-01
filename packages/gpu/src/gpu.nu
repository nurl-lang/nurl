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
//
// The handle types are `raw` structs, so that a program holds only the ones
// made here, and each keeps this: its handle or address is alive for as long as
// the value (or a copy of it) is — `own` holds it — and belongs to the context
// `ctx`. A `// SAFETY:` below that says "the handle's own" rests on that. An
// operation of the device that goes on after its call holds what it uses: a
// transfer its memory and buffers (GpuXfer), a captured graph its buffers and
// kernels (GpuGraph), a read its memory (GpuReading).

$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/path.nu`
$ `stdlib/std/hash.nu`
$ `stdlib/ext/env.nu`
$ `stdlib/std/floatbits.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/arc.nu`
$ `stdlib/std/atomic.nu`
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

// The backend this process computes on: 0 CUDA, 1 the CPU (host C++), 2 static,
// 3 WebGPU. The first gpu_open that succeeds chooses it for good
// (__gpu_choose): an address of one backend means nothing to another, so a
// later open that would need another one is not ok. Kept as 1 + the number, 0
// until then; a `raw` struct, so that a program cannot set it.
raw : GpuChosen { i x }

: ~ GpuChosen g_gpu_chosen 0

// (0 before a device is open)
// SAFETY: an atomic read of a word that lives as long as the program.
unsafe @ gpu_backend → i {
    : i x ( nurl_atomic_i64_load # *u ( mem_addr g_gpu_chosen ) )
    ^ ? == x 0 0 - x 1
}

// The process computes on backend `be` from here on: T, or F when it computes
// on another already. (The CPU backend and the static one give way to each
// other: their memory is the host's and their kernels are called alike.)
// SAFETY: atomic; two threads that choose at once agree on the winner.
unsafe @ __gpu_choose i be → b {
    : *u w # *u ( mem_addr g_gpu_chosen )
    : i was ( nurl_atomic_i64_cas w 0 + be 1 )
    ? | == was 0 == was + be 1 { ^ T } {}
    ? & | == was 2 == was 3 | == be 1 == be 2 {
        ( nurl_atomic_i64_store w + be 1 )
        ^ T
    } {}
    ^ F
}

@ gpu_is_cpu → b { ^ != ( gpu_backend ) 0 }

// Force the CPU backend with NURL_GPU=cpu (so a model runs with no GPU, or to
// compare backends). NURL_GPU=cuda insists on CUDA: without it gpu_open gives
// no device. Any other value / unset → try CUDA first.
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
// driver and no CUDA toolkit) is the CPU backend. NURL_GPU=cuda insists: with
// no NVRTC every compile fails, with no device the open does.
@ gpu_pick_backend b device b nvrtc b insist_cuda → i {
    ? | insist_cuda & device nvrtc { ^ 0 } {}
    ^ 1
}

: ~ b __gpu_nvrtc_told F

: ~ b __gpu_cuda_told F

// No CUDA for device `ordinal`: the CPU backend, or no device at all, and why
// (told once), where NURL_GPU=cuda insists.
@ __gpu_no_cuda i ordinal → Gpu {
    ? ! ( __force_cuda ) { ^ ( __gpu_open_host ordinal 1 ) } {}
    ? ! __gpu_cuda_told {
        : i rc ( cuda_init )
        ( nurl_eprint `[gpu/cuda] NURL_GPU=cuda, and ` )
        ( nurl_eprint ? == rc CUDA_STUB_LIBRARY `this program is linked without CUDA (its driver calls are stubs)` ? != rc 0 `there is no CUDA driver or device here` `the driver has no such device, or gives no context on it` )
        ( nurl_eprintln `: no device is opened. Unset NURL_GPU to compute on the CPU then.` )
        = __gpu_cuda_told T
    } {}
    ^ ( __gpu_failed ordinal )
}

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

% Drop GpuCtxImpl {
    // SAFETY: the retain is this value's own (gpu_open), and its last owner is
    // going: everything made in the context held it, so nothing is left there.
    unsafe @ drop GpuCtxImpl x → v {
        ? == . x backend 0 {
            // (the pair is freed or, where it cannot be, let be)
            : b _b ( cuda_ctx_bind . x ctx )
            ( gpu_staging_free )
            : i _r ( cuda_ctx_destroy_dev . x dev . x ctx )
        } {}
    }
}

: GpuCtx { ( Arc GpuCtxImpl ) a }

@ GpuCtx_share GpuCtx h → GpuCtx { ^ @ GpuCtx { ( arc_clone [GpuCtxImpl] . h a ) } }

@ GpuCtx_drop sink GpuCtx h → v {}

// The driver context a resource was made in (0: a backend without one).
@ __gpu_ctx_of ? GpuCtx c → i { ^ ?? c { T x → . ( arc_get [GpuCtxImpl] . x a ) ctx F → 0 } }

// One device-side resource: `h` is the raw handle and `kind` says how to
// give it back, on the backend that made it. Holding the context keeps
// the context alive for as long as the resource is.
: i GPU_RES_MEM 1  // device memory (cuMemFree / host RAM / GPUBuffer)
: i GPU_RES_MODULE 2  // a loaded module (cuModuleUnload)
: i GPU_RES_EVENT 3  // a CUDA event (cuEventDestroy)
: i GPU_RES_HOST 5  // host staging memory (the resource's own Vec)
: i GPU_RES_PINNED 6  // page-locked host memory of the driver's (cuMemFreeHost)
: i GPU_RES_LOCKED 7  // … of the Vec `under` holds (cuMemHostUnregister)
: i GPU_RES_PART 8  // nothing of its own: another resource's memory, in a context of its choice

// `host` is a GPU_RES_HOST buffer's memory, and `under` what a
// GPU_RES_PART or a GPU_RES_LOCKED lies in.
raw : GpuResImpl { i kind i h i backend ? GpuCtx ctx ( Vec u ) host ( Vec GpuRes ) under }

% Drop GpuResImpl {
    // SAFETY: the resource is this value's own, and its last owner is going.
    // (Released in the context it was made in, which it holds: a resource of
    // device B let go while device A is bound would otherwise be handed to A.)
    // What the device may still use is never released, nor what it lies in.
    unsafe @ drop GpuResImpl x → v {
        ? ( __gpu_res_release . x kind . x h . x backend ( __gpu_ctx_of . x ctx ) ) { ^ } {}
        : ?GpuCtx c ( mem_dup . x ctx )
        : ( Vec GpuRes ) u ( mem_dup . x under )
        ( mem_forget c )
        ( mem_forget u )
    }
}

: GpuRes { ( Arc GpuResImpl ) a }

@ GpuRes_share GpuRes h → GpuRes { ^ @ GpuRes { ( arc_clone [GpuResImpl] . h a ) } }

@ GpuRes_drop sink GpuRes h → v {}

// Released: T. F: it is still there, for nobody can say that the device is done
// with it (its wait failed, or its context cannot be bound).
// SAFETY: requires a live resource `h` of that kind and backend, made in
// `ctx`, given up here.
raw @ __gpu_res_release i kind i h i backend i ctx → b {
    ? == backend 3 { ? == kind GPU_RES_MEM { ( wgpu_free h ) } {} ^ T } {}
    // (host memory is the resource's own Vec, or `under`'s)
    ? | | != backend 0 == kind GPU_RES_HOST == kind GPU_RES_PART { ^ T } {}
    ? ( cuda_ctx_bind ctx ) {} { ^ F }
    // (every transfer still running holds its memory and buffers: none is)
    ? == kind GPU_RES_MEM { ^ == ( cuda_free h ) 0 } {}
    ? == kind GPU_RES_MODULE { ^ == ( cuda_module_unload h ) 0 } {}
    ? == kind GPU_RES_PINNED { ^ == ( cuda_host_free # *u h ) 0 } {}
    ? == kind GPU_RES_LOCKED { ^ == ( cuda_host_unregister # *u h ) 0 } {}
    ( cuda_event_free h )
    ^ T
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
// SAFETY: requires `h` made in `g`'s context, on the backend chosen, and nobody
// else's to release.
raw @ __gpu_res Gpu g i kind i h → ?GpuRes {
    ? == h 0 { ^ @ ?GpuRes { F } } {}
    ^ @ ?GpuRes { T @ GpuRes { ( arc_new [GpuResImpl] @ GpuResImpl { kind h ( gpu_backend ) . g own ( vec_new [u] ) ( vec_new [GpuRes] ) } ) } }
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
// SAFETY: requires `ctx` 0 or 1: no context of the driver's.
raw @ __gpu_noctx i ordinal i dev i ctx → Gpu {
    ? == ctx 0 { ^ @ Gpu { ordinal dev ctx @ ?GpuCtx { F } } } {}
    ^ @ Gpu { ordinal dev ctx @ ?GpuCtx { T @ GpuCtx { ( arc_new [GpuCtxImpl] @ GpuCtxImpl { dev - 0 dev ( string_new ) 0 } ) } } }
}

// Device `ordinal` as host memory and host code: backend 1 (the CPU) or 2
// (static). Not ok when the process computes on a device already.
// SAFETY: no context.
unsafe @ __gpu_open_host i ordinal i be → Gpu { ^ ( __gpu_noctx ordinal - -1 be ? ( __gpu_choose be ) 1 0 ) }

// A device that could not be opened (gpu_ok F).
// SAFETY: no context.
unsafe @ __gpu_failed i ordinal → Gpu { ^ ( __gpu_noctx ordinal - 0 1 0 ) }

// Initialise the driver, bind device `ordinal`, and retain its primary
// context — or select another backend: WebGPU or static when forced, the
// CPU backend under NURL_GPU=cpu, without a CUDA device, or without NVRTC
// (unless NURL_GPU=cuda). The returned Gpu is "ok" (ctx != 0) on CUDA and
// on the CPU backend (dev = -2, ctx = 1 is its marker); a forced backend that
// is not here (static with no linked kernels, WebGPU with no host or adapter,
// CUDA with no device) returns one that is not ok. So does an open that would need
// another backend than the one this process computes on: a device that is not
// there, beside one that is open.
// SAFETY: the retain cuda_ctx_create took goes into the GpuCtxImpl that gives
// it back.
unsafe @ gpu_open i ordinal → Gpu {
    ? ( __force_webgpu ) {
        // probe: the WGSL set's sentinel entry compiles to a pipeline (>0)
        // when the JS host has WebGPU up. 0 → no adapter / host missing /
        // a kernels_wgsl.js without the sentinel.
        ? <= ( wgpu_pipeline GPU_WGSL_SENTINEL ) 0 {
            ( nurl_eprint `[gpu/webgpu] no WebGPU host / adapter (wgpu_pipeline failed)\n` )
            ^ ( __gpu_noctx ordinal -4 0 )
        } {}
        ^ ( __gpu_noctx ordinal -4 ? ( __gpu_choose 3 ) 1 0 )
    } {}
    ? ( __force_static ) {
        ? == # i ( nurl_static_kernel CPU_STATIC_SENTINEL ) 0 {
            ( nurl_eprint `[gpu/static] no static kernels linked into this binary (kernels_static.c missing)\n` )
            ^ ( __gpu_noctx ordinal -3 0 )
        } {}
        ^ ( __gpu_open_host ordinal 2 )
    } {}
    ? ( __force_cpu ) { ^ ( __gpu_open_host ordinal 1 ) } {}
    ( cuda_init )
    : i dev ( cuda_device ordinal )
    ? < dev 0 { ^ ( __gpu_no_cuda ordinal ) } {}
    ? == 1 ( gpu_pick_backend T ( cuda_nvrtc_ok ) ( __force_cuda ) ) {
        ? ! __gpu_nvrtc_told {
            ( nurl_eprint `[gpu] a CUDA device is here, but NVRTC is not (install the CUDA toolkit's libnvrtc, or set NURL_GPU=cpu to silence this): using the CPU backend\n` )
            = __gpu_nvrtc_told T
        } {}
        ^ ( __gpu_open_host ordinal 1 )
    } {}
    // (a process that computes on the CPU already goes on there)
    : i ctx ( cuda_ctx_create dev )
    ? == ctx 0 { ^ ( __gpu_no_cuda ordinal ) } {}
    ? ( __gpu_choose 0 ) {} {
        : i _r ( cuda_ctx_destroy_dev dev ctx )
        ^ ( __gpu_open_host ordinal 1 )
    }
    // the name is read once, here, and lives with the context
    : String nm ( cuda_device_name dev )
    ^ @ Gpu { ordinal dev ctx @ ?GpuCtx { T @ GpuCtx { ( arc_new [GpuCtxImpl] @ GpuCtxImpl { dev 0 nm ctx } ) } } }
}

@ gpu_ok Gpu g → b { ^ != . g ctx 0 }

// A device that is not there (gpu_ok F) — opens nothing, probes no driver.
// For a holder that must carry a Gpu but never launches on it.
@ gpu_none → Gpu { ^ ( __gpu_failed 0 ) }

// Human-readable device name (e.g. "NVIDIA GeForce RTX 4090", or "CPU").
// Borrowed: valid while `g` is alive.
// SAFETY: a literal, or the text in the context `g` holds; the compiler takes
// what is handed back for a view of `g`.
unsafe @ gpu_name Gpu g → s {
    ? == ( gpu_backend ) 3 { ^ `WebGPU (WGSL compute)` } {}
    ? == ( gpu_backend ) 2 { ^ `CPU (static kernels)` } {}
    ? == ( gpu_backend ) 1 { ^ `CPU (host C++)` } {}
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
// SAFETY: `g`'s own context; two locals written.
unsafe @ gpu_mem_free Gpu g → i {
    ? == ( gpu_backend ) 0 {
        ? ( cuda_ctx_bind . g ctx ) {} { ^ 0 }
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
    ? == ( gpu_backend ) 0 { ^ ( cuda_device_sms . g dev ) } {}
    ^ 0
}

// The device's compute capability, major·10 + minor (89 for an RTX 4090's
// sm_89, 52 for a GTX 970's): what a kernel family keys on — the tensor
// cores' m16n8k16 needs 80, dp4a 61. 0 on a backend without one (the CPU
// and WebGPU backends) or when the query fails.
@ gpu_compute_cap Gpu g → i {
    ? == ( gpu_backend ) 0 { ^ ( cuda_device_cc . g dev ) } {}
    ^ 0
}

// SAFETY: as gpu_mem_free.
unsafe @ gpu_mem_total Gpu g → i {
    ? == ( gpu_backend ) 0 {
        ? ( cuda_ctx_bind . g ctx ) {} { ^ 0 }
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
    ? != ( gpu_backend ) 0 { ^ 0 } {}
    ? ( gpu_bind_thread g ) {} { ^ -1 }
    ^ ( cuda_sync )
}

// Make this device usable from the CALLING thread. On CUDA the context
// is thread-local, so a program that opens the device on one thread and
// launches from another has to say so; the CPU/static/WebGPU backends
// have no such state and answer T. Idempotent and cheap — call it at the
// top of any work item that may run on a thread the device was not
// opened on.
// SAFETY: the handle's own context, or 0.
unsafe @ gpu_bind_thread Gpu g → b {
    ? != ( gpu_backend ) 0 { ^ T } {}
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

// SAFETY: the event goes into the resource that releases it.
unsafe @ gpu_timer_new Gpu g → GpuTimer {
    ? != ( gpu_backend ) 0 { ^ ( gpu_timer_none ) } {}
    ? ( cuda_ctx_bind . g ctx ) {} { ^ ( gpu_timer_none ) }
    : i ev ( cuda_event_create )
    ^ @ GpuTimer { ev ( __gpu_res g GPU_RES_EVENT ev ) }
}

// A timer that is not there — the placeholder for "not made yet".
// SAFETY: no event.
unsafe @ gpu_timer_none → GpuTimer { ^ @ GpuTimer { 0 ( __gpu_nores ) } }

@ gpu_timer_ok GpuTimer t → b { ^ != . t ev 0 }

// (Nothing while a graph is being captured: a mark is no part of a graph.)
// SAFETY: the handle's own event; one of another context the driver refuses.
unsafe @ gpu_timer_mark Gpu g GpuTimer t → v {
    ? | | ( gpu_recording g ) != ( gpu_backend ) 0 == . t ev 0 { ^ } {}
    ? ( cuda_ctx_bind . g ctx ) { : i _r ( cuda_event_record . t ev ) } {}
}

// Nanoseconds between two marks. Blocks until the end event has
// completed on the device, so it is a measurement point, not free.
// SAFETY: the handles' own events; one that nothing recorded gives 0.
unsafe @ gpu_timer_ns Gpu g GpuTimer start GpuTimer end → i {
    ? | | != ( gpu_backend ) 0 == . start ev 0 == . end ev 0 { ^ 0 } {}
    ? & ( cuda_ctx_bind . g ctx ) == ( cuda_event_sync . end ev ) 0 {} { ^ 0 }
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
//
// A graph holds the kernels it launches, and the buffers gpukit's launches
// recorded into it (gpu_launch_held), so none of them is freed while it can
// still run. (The device memory: a gpukit buffer let go of goes back to its
// pool, and what the next one to get it writes there the graph reads. Keep a
// graph's buffers for as long as their contents matter.)
raw : GpuGraphImpl { i exec ? GpuCtx ctx ( Vec GpuRes ) kept }

% Drop GpuGraphImpl {
    // SAFETY: the graph is this value's own; `kept` is dropped after this.
    unsafe @ drop GpuGraphImpl x → v {
        ? & ( cuda_ctx_bind ( __gpu_ctx_of . x ctx ) ) == ( cuda_graph_free . x exec ) 0 { ^ } {}
        // (it may be running still, on what it holds: that stays)
        : ?GpuCtx c ( mem_dup . x ctx )
        : ( Vec GpuRes ) u ( mem_dup . x kept )
        ( mem_forget c )
        ( mem_forget u )
    }
}

: GpuGraphRef { ( Arc GpuGraphImpl ) a }

raw : GpuGraph { i exec i ctx ? GpuGraphRef own }

// What the graph being captured is to hold. (`raw`: only gpu_launch_held and
// gpu_graph_end reach into it.)
raw : GpuKept { ( Vec GpuRes ) r }

// SAFETY: empty.
unsafe @ __gpu_kept0 → ( Locked GpuKept ) { ^ ( locked_new [GpuKept] @ GpuKept { ( vec_new [GpuRes] ) } ) }

: ( Locked GpuKept ) g_gpu_kept ( __gpu_kept0 )

// Is a graph being captured on `g`'s device? (By any thread of the process:
// every launch on that device goes into it, and none on another.)
@ gpu_recording Gpu g → b { ^ ( cuda_captures . g ctx ) }

// SAFETY: `g`'s own context; a capture nobody ends leaves the launches after
// it recorded and not run, and what they use held.
unsafe @ gpu_graph_begin Gpu g → b {
    ? != ( gpu_backend ) 0 { ^ F } {}
    ? ( gpu_bind_thread g ) {} { ^ F }
    ^ == ( cuda_graph_begin ) 0
}

// The executable graph; not ok (gpu_graph_ok F) when capture or
// instantiation failed, or on a backend without graphs.
// SAFETY: the handle and what was kept for it (taken while the capture is
// still this one) go into the GpuGraphImpl that releases them.
unsafe @ gpu_graph_end Gpu g → GpuGraph {
    ? != ( gpu_backend ) 0 { ^ ( gpu_graph_none ) } {}
    ? ( cuda_ctx_bind . g ctx ) {} { ^ ( gpu_graph_none ) }
    : ~ ( Vec GpuRes ) kept ( vec_new [GpuRes] )
    : i exec ( cuda_graph_end \ → v { ( locked_update [GpuKept] g_gpu_kept \ inout GpuKept k → v { = kept ( mem_replace [( Vec GpuRes )] . k r ( vec_new [GpuRes] ) ) } ) } )
    ? == exec 0 { ^ ( gpu_graph_none ) } {}
    ^ @ GpuGraph { exec . g ctx @ ?GpuGraphRef { T @ GpuGraphRef { ( arc_new [GpuGraphImpl] @ GpuGraphImpl { exec . g own kept } ) } } }
}

// A graph that is not there — the placeholder for "not captured yet".
// SAFETY: no graph.
unsafe @ gpu_graph_none → GpuGraph { ^ @ GpuGraph { 0 0 @ ?GpuGraphRef { F } } }

@ gpu_graph_ok GpuGraph x → b { ^ != . x exec 0 }

// Run it, and wait for it. 0 = ok.
@ gpu_graph_launch Gpu g GpuGraph x → i {
    : i rc ( gpu_graph_start g x )
    ^ ? != rc 0 rc ( cuda_settle )
}

// The same without waiting: the graph runs behind those started before it
// while the host goes on. Every other operation on the device waits for it
// first — an upload, a download, a launch, a capture, gpu_sync — but a
// transfer that runs beside the kernels (gpu_xfer_after); gpu_graph_wait
// waits and nothing else. 0 = started.
// SAFETY: the handle's own graph, on its own device; it holds what its
// launches use, and its release waits for its last run (cuda_graph_free).
unsafe @ gpu_graph_start Gpu g GpuGraph x → i {
    ? | | != ( gpu_backend ) 0 == . x exec 0 != . x ctx . g ctx { ^ 1 } {}
    ? ( cuda_ctx_bind . g ctx ) {} { ^ 1 }
    ^ ( cuda_graph_start . x exec )
}

// Every graph started on `g` is over: T, or F when one failed.
@ gpu_graph_wait Gpu g → b {
    ? != ( gpu_backend ) 0 { ^ T } {}
    ^ & ( gpu_bind_thread g ) == ( cuda_settle ) 0
}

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

// A cached PTX, stored with the zero that ends it: one without is no text.
// SAFETY: requires what cuda_module_load does of it.
raw @ __gpu_load_ptx ( Vec u ) ptx → i {
    : i n ( vec_len [u] ptx )
    ? & > n 0 == # i ( vec_at [u] ptx - n 1 ) 0 {} { ^ 0 }
    ^ ( cuda_module_load ( vec_data [u] ptx ) )
}

// Compile CUDA-C `src` at runtime (NVRTC on CUDA, the host C++ compiler on
// the CPU backend; a lookup by name on the static and WebGPU backends) and
// load entry point `name`. The kernel must be declared
// `extern "C" __global__`. Returns a GpuKernel with func == 0 on a
// compile/load error (log on stderr).
// SAFETY: requires `src` trusted as code: the CPU backend loads what it
// compiles to into this process, and gpu_launch runs it. (So are the files of
// the kernel cache, which hold nothing else.)
raw @ gpu_compile Gpu g s src s name → GpuKernel {
    ? == ( gpu_backend ) 3 {
        : i pid ( wgpu_pipeline name )
        ? <= pid 0 {
            ( nurl_eprint `[gpu/webgpu] no WGSL kernel named: ` ) ( nurl_eprint name ) ( nurl_eprint `\n` )
            ^ ( gpu_kernel_none )
        } {}
        ^ @ GpuKernel { 0 pid 0 ( __gpu_nores ) }
    } {}
    ? == ( gpu_backend ) 2 {
        : *u f ( nurl_static_kernel name )
        ? == # i f 0 {
            ( nurl_eprint `[gpu/static] kernel not in the linked set: ` ) ( nurl_eprint name ) ( nurl_eprint `\n` )
            ^ ( gpu_kernel_none )
        } {}
        ^ @ GpuKernel { 0 # i f 0 ( __gpu_nores ) }
    } {}
    ? == ( gpu_backend ) 1 {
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
                = mod ( __gpu_load_ptx ptxb )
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
// SAFETY: no kernel.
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
// valid while the GpuHost is. Copies of a GpuHost are one memory: threads that
// hold one each take turns at it themselves (every value of its cells is a
// number, so a race spoils numbers and nothing else).
: GpuHost { * u ptr i bytes ? GpuRes own }

// The GpuHost over `buf`'s bytes, which it owns from here.
// SAFETY: the address is the Vec's own data, and the Vec stays where it is
// inside the resource, never resized, for as long as a copy of the GpuHost is.
unsafe @ __gpu_host_over sink ( Vec u ) buf → GpuHost {
    : i nb ( vec_len [u] buf )
    : *u p ( vec_data [u] buf )
    ^ @ GpuHost { p nb @ ?GpuRes { T @ GpuRes { ( arc_new [GpuResImpl] @ GpuResImpl { GPU_RES_HOST # i p 1 @ ?GpuCtx { F } buf ( vec_new [GpuRes] ) } ) } } }
}

// Zero-filled, so a read before the first write sees 0, never what the
// allocator last held. A negative size is an empty buffer.
@ gpu_host_alloc i bytes → GpuHost { ^ ( __gpu_host_over ( vec_zeroed [u] ? < bytes 0 0 bytes ) ) }

// Adopt a byte Vec as a host buffer — no copy; the GpuHost owns it from
// here (a file read, an embedding table loaded as bytes).
@ gpu_host_of_vec sink ( Vec u ) v → GpuHost { ^ ( __gpu_host_over v ) }

// `n` zeroed f32 cells, filled by `fill` BEFORE the buffer becomes a
// GpuHost. A GpuHost's memory is the payload of the Arc its copies share,
// so a write through gpu_host_f32's view of one is a change to a frozen
// payload, which the borrow checker refuses (another copy may be reading
// it on another thread). Here the view is of a Vec nothing else holds
// yet: fill writes it, and the buffer is wrapped whole afterwards —
// building the value before arc_new. A negative `n` is an empty buffer.
// SAFETY: n floats are the 4n bytes of `buf` (vec_zeroed refuses a size that
// cannot be), whose data is aligned to 16; the view ends with the call.
unsafe @ gpu_host_fill_f32 i n ( @ v ( Slice f32 ) ) fill → GpuHost {
    : i cells ? < n 0 0 n
    ? > cells 2305843009213693951 { ( nurl_panic `gpu_host_fill_f32: more than can be counted` ) } {}
    : ( Vec u ) buf ( vec_zeroed [u] * cells 4 )
    ( fill ( slice_from_raw [f32] # *f32 ( vec_data [u] buf ) cells ) )
    ^ ( __gpu_host_over buf )
}

// No buffer — the placeholder for "not allocated yet".
// SAFETY: no bytes.
unsafe @ gpu_host_none → GpuHost { ^ @ GpuHost { # *u 0 0 ( __gpu_nores ) } }

// SAFETY: requires that the caller stays inside `h`'s bytes, and uses the
// address no longer than `h` lives.
raw @ gpu_host_ptr GpuHost h → *u { ^ . h ptr }

@ gpu_host_bytes GpuHost h → i { ^ . h bytes }

// Let go of `h` now rather than at the end of its owner's scope.
@ gpu_host_free sink GpuHost h → v {}

// Element `idx` of the buffer read as 4-byte cells; an index past the
// end panics like vec_at (one compare, and the optimiser hoists it out of
// a counted loop).
@ __gpu_host_cell GpuHost h i idx → v {
    ? | < idx 0 >= idx / . h bytes 4 { ( nurl_panic `gpu host buffer: index out of bounds` ) } {}
}

// SAFETY: a cell inside the handle's own bytes (__gpu_host_cell), of zeroed
// memory.
unsafe @ gpu_host_set_f32 GpuHost h i idx f v → v { ( __gpu_host_cell h idx ) ( nurl_poke_f32 . h ptr idx v ) }

// SAFETY: as gpu_host_set_f32.
unsafe @ gpu_host_set_i32 GpuHost h i idx i v → v { ( __gpu_host_cell h idx ) ( nurl_poke_i32 . h ptr idx v ) }

@ gpu_host_get_f32 GpuHost h i idx → f { ( __gpu_host_cell h idx ) ^ # f ( slice_at [f32] ( gpu_host_f32 h ) idx ) }

@ gpu_host_get_i32 GpuHost h i idx → i { ( __gpu_host_cell h idx ) ^ # i # i32 ( slice_u32_le ( gpu_host_u8 h ) * idx 4 ) }

// The buffer as f32 cells / as bytes: a view, bounds-checked like any
// Slice, that lives no longer than `h` (a loop over a window of it keeps
// its checks out of the loop and vectorises).
// SAFETY: whole floats of the handle's own bytes, aligned to 16; the compiler
// takes what is handed back for a view of `h`.
unsafe @ gpu_host_f32 GpuHost h → ( Slice f32 ) { ^ ( slice_from_raw [f32] # *f32 . h ptr / . h bytes 4 ) }

// SAFETY: as gpu_host_f32.
unsafe @ gpu_host_u8 GpuHost h → ( Slice u ) { ^ ( slice_from_raw [u] . h ptr . h bytes ) }

// The whole buffer up / down: the safe forms of gpu_upload / gpu_download.
// A buffer of a different size than the device allocation is refused
// (-1) rather than read or written past its end. 0 == success.
@ gpu_upload_host GpuBuffer dst GpuHost h → i {
    ? != . h bytes . dst bytes { ^ -1 } {}
    ^ ( gpu_upload_bytes dst ( gpu_host_u8 h ) )
}

@ gpu_download_host GpuHost h GpuBuffer src → i {
    ? != . h bytes . src bytes { ^ -1 } {}
    ^ ( gpu_download_bytes ( gpu_host_u8 h ) src )
}

// The same for a byte Vec: uploads its first dst.bytes bytes (a shorter
// Vec is refused); downloads into a Vec it sizes to the buffer.
@ gpu_upload_vec GpuBuffer dst ( Vec u ) src → i { ^ ( gpu_upload_bytes dst ( slice_from_vec [u] src ) ) }

@ gpu_download_vec GpuBuffer src → ( Vec u ) {
    : ( Vec u ) out ( vec_zeroed [u] . src bytes )
    ? != . src dptr 0 { : i _r ( gpu_download_bytes ( slice_from_vec [u] out ) src ) } {}
    ^ out
}

// The same from and into a checked view of host bytes (a tensor in a mapped
// file): dst.bytes from the front of `src`, all of `src` into the front of
// `dst`; a shorter view is refused.
// SAFETY: the view holds the bytes the buffer does (checked), the buffer's are
// its own, and the copy is over when this returns.
unsafe @ gpu_upload_bytes GpuBuffer dst ( Slice u ) src → i {
    ? | < ( slice_len [u] src ) . dst bytes == . dst dptr 0 { ^ -1 } {}
    ^ ( gpu_upload dst ( slice_data [u] src ) )
}

// SAFETY: as gpu_upload_bytes.
unsafe @ gpu_download_bytes ( Slice u ) dst GpuBuffer src → i {
    ? | < ( slice_len [u] dst ) . src bytes == . src dptr 0 { ^ -1 } {}
    ^ ( gpu_download ( slice_data [u] dst ) src )
}

// Numbers as the bytes they are, to hand to the two above.
// SAFETY: 8n bytes are what n numbers take, any bytes are numbers, and the
// compiler takes what is handed back for a view of what `v` views.
unsafe @ gpu_bytes_f ( Slice f ) v → ( Slice u ) { ^ ( slice_from_raw [u] # *u ( slice_data [f] v ) * ( slice_len [f] v ) 8 ) }

// SAFETY: as gpu_bytes_f.
unsafe @ gpu_bytes_i ( Slice i ) v → ( Slice u ) { ^ ( slice_from_raw [u] # *u ( slice_data [i] v ) * ( slice_len [i] v ) 8 ) }

// SAFETY: as gpu_bytes_f, with 4 bytes a number.
unsafe @ gpu_bytes_f32 ( Slice f32 ) v → ( Slice u ) { ^ ( slice_from_raw [u] # *u ( slice_data [f32] v ) * ( slice_len [f32] v ) 4 ) }

// Many uploads as ONE batch (gpu_upload_batch: pinned staging, copy
// threads, DMA overlapping the fill): srcs[k] into dsts[k], each a checked
// view of exactly its buffer's bytes, every buffer one of `g`'s. -1, with
// nothing sent, when the lengths differ, a pair does not match or a buffer
// lives on another device.
// SAFETY: every pair is checked before any is sent, and both sides are held by
// the two lists until the copies are over, which they are when this returns.
unsafe @ gpu_upload_views Gpu g ( Vec GpuBuffer ) dsts ( Vec ( Slice u ) ) srcs → i {
    : i n ( vec_len [GpuBuffer] dsts )
    ? == n ( vec_len [( Slice u )] srcs ) {} { ^ -1 }
    : ~ ( Vec GpuCopy ) q ( vec_new [GpuCopy] )
    : ~ i k 0
    ~ < k n {
        : GpuBuffer d ( vec_at [GpuBuffer] dsts k )
        : ( Slice u ) sv ( vec_at [( Slice u )] srcs k )
        ? & & != . d dptr 0 == ( slice_len [u] sv ) . d bytes == . d ctx . g ctx {} { ^ -1 }
        ( vec_push [GpuCopy] q @ GpuCopy { . d dptr # i ( slice_data [u] sv ) . d bytes } )
        = k + k 1
    }
    ^ ( gpu_upload_batch g q )
}

// ── device memory ─────────────────────────────────────────────────

// Device memory, freed with the buffer's last owner. dptr 0 = the
// allocation failed (an empty buffer owns nothing, and has no bytes).
// SAFETY: the address goes into the resource that frees it, or is the data of
// the Vec the resource holds, which nobody resizes; `bytes` is what was asked
// for and given.
unsafe @ gpu_alloc Gpu g i bytes → GpuBuffer {
    ? | < bytes 0 == . g ctx 0 { ^ ( gpu_buffer_none ) } {}
    // The CPU backend's device memory is host memory: a Vec the resource
    // owns, released with it. (Zeroed: a large one's pages come so from the
    // system, at no cost.)
    ? & != ( gpu_backend ) 3 != ( gpu_backend ) 0 {
        : ( Vec u ) buf ( vec_zeroed [u] bytes )
        : i hp # i ( vec_data [u] buf )
        ^ @ GpuBuffer { hp bytes . g ctx @ ?GpuRes { T @ GpuRes { ( arc_new [GpuResImpl] @ GpuResImpl { GPU_RES_MEM hp ( gpu_backend ) . g own buf ( vec_new [GpuRes] ) } ) } } }
    } {}
    ? ( gpu_bind_thread g ) {} { ^ ( gpu_buffer_none ) }
    : i at ? == ( gpu_backend ) 3 ( wgpu_alloc bytes ) ( cuda_malloc bytes )
    ? == at 0 { ^ ( gpu_buffer_none ) } {}
    ^ @ GpuBuffer { at bytes . g ctx ( __gpu_res g GPU_RES_MEM at ) }
}

// A view of `bytes` of device memory at `dptr`, on `g`'s device, that owns
// nothing — a sub-range of a live buffer, or memory something else
// allocated.
// SAFETY: requires that the memory is `g`'s, holds `bytes`, and stays alive
// for as long as the view or a copy of it is used.
raw @ gpu_buffer_view Gpu g i dptr i bytes → GpuBuffer { ^ @ GpuBuffer { dptr bytes . g ctx ( __gpu_nores ) } }

// A buffer that is not there (dptr 0): what a failed lookup returns.
// SAFETY: no bytes.
unsafe @ gpu_buffer_none → GpuBuffer { ^ @ GpuBuffer { 0 0 0 ( __gpu_nores ) } }

// `bytes` bytes of `b` from byte `off`: a view that holds b's memory (its
// owner is shared), so it stays valid however long it lives. An empty
// buffer when the range is not inside b.
// SAFETY: the range is checked against `b`'s own.
unsafe @ gpu_buffer_sub GpuBuffer b i off i bytes → GpuBuffer {
    ? | | | == . b dptr 0 < off 0 < bytes 0 > bytes - . b bytes off { ^ ( gpu_buffer_none ) } {}
    ^ @ GpuBuffer { + . b dptr off bytes . b ctx ( __gpu_own_share . b own ) }
}

// Another owner of the same resource, if there is one.
@ __gpu_own_share ? GpuRes r → ?GpuRes { ^ ?? r { T x → @ ?GpuRes { T ( GpuRes_share x ) } F → @ ?GpuRes { F } } }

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
// are memcpys.
// SAFETY: `a` is the first multiple of GPU_PIN_ALIGN in a Vec that is so much
// longer than `bytes`, so [a, a + bytes) is inside it, and the resource holds
// the Vec; it is unlocked before it is freed.
unsafe @ gpu_pinned Gpu g i bytes → GpuPinned {
    ? | | | < bytes 1 > bytes - 9223372036854775807 GPU_PIN_ALIGN == ( gpu_backend ) 3 == . g ctx 0 { ^ ( gpu_pinned_none ) } {}
    : b cuda == ( gpu_backend ) 0
    ? | ! cuda ( cuda_ctx_bind . g ctx ) {} { ^ ( gpu_pinned_none ) }
    // Memory of our own, its pages put in place by this thread and only then
    // locked. The driver's allocator does both under its one lock: every
    // other thread's CUDA calls wait, 0.35 s a GiB, where locking alone is
    // 0.1 s. (In 4 KiB pages: huge ones take four times as long to lock.)
    : ( Vec u ) buf ( vec_zeroed [u] + bytes GPU_PIN_ALIGN )
    : i a & + # i ( vec_data [u] buf ) - GPU_PIN_ALIGN 1 - 0 GPU_PIN_ALIGN
    ? ! cuda { ^ @ GpuPinned { a bytes @ ?GpuRes { T @ GpuRes { ( arc_new [GpuResImpl] @ GpuResImpl { GPU_RES_HOST a 1 @ ?GpuCtx { F } buf ( vec_new [GpuRes] ) } ) } } } } {}
    : i32 _h ( madvise # *u a bytes # i32 15 )
    // (a byte a page)
    : ~ i at 0
    ~ < at ( vec_len [u] buf ) {
        ( vec_put [u] buf at # u 0 )
        = at + at 4096
    }
    // (the Vec has an owner of its own: should the memory never be unlocked, that
    // one stays)
    : ~ ( Vec GpuRes ) under ( vec_new [GpuRes] )
    ( vec_push [GpuRes] under @ GpuRes { ( arc_new [GpuResImpl] @ GpuResImpl { GPU_RES_HOST a 0 @ ?GpuCtx { F } buf ( vec_new [GpuRes] ) } ) } )
    ? == ( cuda_host_lock # *u a bytes ) 0 {
        ^ @ GpuPinned { a bytes @ ?GpuRes { T @ GpuRes { ( arc_new [GpuResImpl] @ GpuResImpl { GPU_RES_LOCKED a 0 . g own ( vec_new [u] ) under } ) } } }
    } {}
    // (a system that will not lock it: the driver's own, cleared: a program
    // may read it before anything is copied there)
    : *u p ( cuda_host_alloc bytes )
    ? == # i p 0 { ^ ( gpu_pinned_none ) } {}
    ( nurl_memset p 0 bytes )
    ^ @ GpuPinned { # i p bytes ( __gpu_res g GPU_RES_PINNED # i p ) }
}

// SAFETY: no memory.
unsafe @ gpu_pinned_none → GpuPinned { ^ @ GpuPinned { 0 0 ( __gpu_nores ) } }

@ gpu_pinned_ok GpuPinned h → b { ^ != . h base 0 }

@ gpu_pinned_bytes GpuPinned h → i { ^ . h bytes }

// The i64 at byte `off` of it (8-aligned, inside it: a panic otherwise) —
// what a transfer from the device brought, once gpu_xfer_wait has it — and
// one written there for a transfer to the device to take. (Atomic: threads
// that share the memory may read and write one word.)
// SAFETY: a whole, aligned word of the handle's own memory: checked here.
unsafe @ gpu_pinned_i64 GpuPinned h i off → i {
    ? | | < off 0 != % off 8 0 > off - . h bytes 8 { ( nurl_panic `gpu_pinned_i64: outside the memory` ) } {}
    ^ ( nurl_atomic_i64_load # *u + . h base off )
}

// SAFETY: as gpu_pinned_i64.
unsafe @ gpu_pinned_put_i64 GpuPinned h i off i x → v {
    ? | | < off 0 != % off 8 0 > off - . h bytes 8 { ( nurl_panic `gpu_pinned_put_i64: outside the memory` ) } {}
    ( nurl_atomic_i64_store # *u + . h base off x )
}

// Its bytes [off, off + n) as the host reads and writes them, or as f32 (n
// floats): empty when they are not all inside it. The view is the memory's as
// long as somebody holds `h`. Who else writes there meanwhile — a transfer, a
// kernel, a read of a file, another thread with a view of its own — is the
// program's to know: what is read then is any mixture of the old bytes and the
// new.
// SAFETY: the range is checked, and the compiler takes what is handed back for
// a view of `h`. Bytes and floats have no value that is not one, so a write
// beside a read spoils a number and nothing else; nothing in the types keeps
// two threads from it.
unsafe @ gpu_pinned_bytes_at GpuPinned h i off i n → ( Slice u ) {
    ? | | < off 0 < n 1 > n - . h bytes off { ^ ( slice_empty [u] ) } {}
    ^ ( slice_from_raw [u] # *u + . h base off n )
}

// SAFETY: as gpu_pinned_bytes_at; the memory starts on GPU_PIN_ALIGN, so a
// multiple of 4 into it is aligned.
unsafe @ gpu_pinned_f32_at GpuPinned h i off i n → ( Slice f32 ) {
    ? | | | < off 0 != % off 4 0 < n 1 > n / - . h bytes off 4 { ^ ( slice_empty [f32] ) } {}
    ^ ( slice_from_raw [f32] # *f32 + . h base off n )
}

// The same memory, held once more.
@ gpu_pinned_share GpuPinned h → GpuPinned { ^ ( mem_dup h ) }

// Where kernels of `g` find the memory: they read and write it over the
// bus, at the rate of a copy when they go through it in order. 0: they
// cannot. (An address; gpukit's gk_pinned_buf hands out the buffer.)
// SAFETY: the handle's own memory, asked about.
unsafe @ gpu_pinned_addr Gpu g GpuPinned h → i {
    ? == . h base 0 { ^ 0 } {}
    ? == ( gpu_backend ) 3 { ^ 0 } {}
    ? != ( gpu_backend ) 0 { ^ . h base } {}
    ? ( cuda_ctx_bind . g ctx ) {} { ^ 0 }
    ^ ( cuda_host_dptr # *u . h base )
}

// Bytes [off, off + bytes) of it as a buffer of `g`'s, which holds the memory and
// `g`'s context: for kernels, and for copies like any buffer's. An empty one
// when they are not all inside it, or the device does not see it.
// SAFETY: the range is checked against the handle's own memory, and the resource
// made here holds that memory's.
unsafe @ gpu_pinned_buffer Gpu g GpuPinned h i off i bytes → GpuBuffer {
    ? | | < off 0 < bytes 1 > bytes - . h bytes off { ^ ( gpu_buffer_none ) } {}
    : i at ( gpu_pinned_addr g h )
    ? == at 0 { ^ ( gpu_buffer_none ) } {}
    : ~ ( Vec GpuRes ) under ( vec_new [GpuRes] )
    ?? . h own { T r → { ( vec_push [GpuRes] under ( GpuRes_share r ) ) } F → {} }
    ^ @ GpuBuffer { + at off bytes . g ctx @ ?GpuRes { T @ GpuRes { ( arc_new [GpuResImpl] @ GpuResImpl { GPU_RES_PART at ( gpu_backend ) . g own ( vec_new [u] ) under } ) } } }
}

// ── marks ───────────────────────────────────────────────────────────
//
// A point behind the work submitted to a device so far — graphs that were
// only started included. The host can wait for it while the device goes on
// with what was submitted after it, and a transfer can begin there.
raw : GpuMark { i ev i ctx b ok ? GpuRes own }

// SAFETY: the event goes into the resource that releases it.
unsafe @ gpu_mark Gpu g → GpuMark {
    ? != ( gpu_backend ) 0 { ^ @ GpuMark { 0 0 T ( __gpu_nores ) } } {}
    ? ( cuda_ctx_bind . g ctx ) {} { ^ @ GpuMark { 0 . g ctx F ( __gpu_nores ) } }
    : i ev ( cuda_event_create )
    : b ok & != ev 0 == ( cuda_event_mark ev ) 0
    ^ @ GpuMark { ev . g ctx ok ( __gpu_res g GPU_RES_EVENT ev ) }
}

// The same mark, held once more.
@ gpu_mark_share GpuMark m → GpuMark { ^ ( mem_dup m ) }

// Everything before the mark is over: T (F: it could not be told).
// SAFETY: the handle's own event, in its own context.
unsafe @ gpu_mark_wait GpuMark m → b {
    ? | ! . m ok == . m ev 0 { ^ . m ok } {}
    ^ & ( cuda_ctx_bind . m ctx ) == ( cuda_event_sync . m ev ) 0
}

// One copy of a transfer: all of `dev` against the bytes of `host` from
// `off` on.
: GpuPinCopy { GpuBuffer dev GpuPinned host i off }

// `known`: `up` and `dn` tell when the copies are over. F: some of them may run
// for ever, for all that can be said, and what they use is never released.
raw : GpuXferImpl { i up i dn i ctx b ok b known ( Vec GpuPinCopy ) ups ( Vec GpuPinCopy ) dns }

% Drop GpuXferImpl {
    // SAFETY: the events are this value's own. The copies are over before the
    // memory and the buffers go with its fields, which are dropped after this;
    // where the device has failed and nobody can say so, what they use is
    // never released.
    unsafe @ drop GpuXferImpl x → v {
        // (events are CUDA's: without one, `ctx` need not be a context of
        // the driver's)
        ? & == . x up 0 == . x dn 0 { ^ } {}
        ? & . x known ( __gpu_xfer_ended . x up . x dn . x ctx ) {} {
            : ( Vec GpuPinCopy ) u ( mem_dup . x ups )
            : ( Vec GpuPinCopy ) d ( mem_dup . x dns )
            ( mem_forget u )
            ( mem_forget d )
        }
        ? ( cuda_ctx_bind . x ctx ) {} { ^ }
        ( cuda_event_free . x up )
        ( cuda_event_free . x dn )
    }
}

: GpuXfer { ( Arc GpuXferImpl ) a }

// SAFETY: requires `up` and `dn` 0 or live events of `ctx`.
raw @ __gpu_xfer_ended i up i dn i ctx → b {
    ? & == up 0 == dn 0 { ^ T } {}
    : b bound ( cuda_ctx_bind ctx )
    : i ru ? == up 0 0 ( cuda_event_sync up )
    : i rd ? == dn 0 0 ( cuda_event_sync dn )
    ^ & & bound == ru 0 == rd 0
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
@ gpu_pinned_read_start GpuPinned h ( Vec GpuPinRead ) rs i nt → GpuReading {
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
@ __gpu_read_lane GpuPinned h ( Vec GpuPinRead ) rs i first i step ( Locked GpuReadState ) res → v {
    : ~ i j 0
    ~ < j ( vec_len [GpuPinRead] rs ) {
        : GpuPinRead r ( vec_at [GpuPinRead] rs j )
        : i got ?? ( pfile_read_at . r f ( gpu_pinned_bytes_at h . r at . r n ) . r off ) { T g → g F _ → -1 }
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
@ gpu_xfer Gpu g sink ( Vec GpuPinCopy ) ups sink ( Vec GpuPinCopy ) dns → GpuXfer {
    ^ ( __gpu_xfer_start g @ ?GpuMark { F } ups dns )
}

// The same behind the mark `m` alone, not behind what was submitted since:
// the copies run beside kernels already under way. Those must neither read
// nor write what is copied — nothing orders them.
@ gpu_xfer_after Gpu g GpuMark m sink ( Vec GpuPinCopy ) ups sink ( Vec GpuPinCopy ) dns → GpuXfer {
    ^ ( __gpu_xfer_start g @ ?GpuMark { T ( gpu_mark_share m ) } ups dns )
}

// The same behind the uploads of `first`: a download over what one of them
// was read from, say. (It has none: behind the work submitted so far.)
// SAFETY: the mark made of `first`'s event is used within this call, which
// `first` outlives.
unsafe @ gpu_xfer_behind Gpu g GpuXfer first sink ( Vec GpuPinCopy ) ups sink ( Vec GpuPinCopy ) dns → GpuXfer {
    : GpuXferImpl p ( arc_get [GpuXferImpl] . first a )
    ? & . p ok & == . p up 0 == . p ctx . g ctx { ^ ( __gpu_xfer_start g @ ?GpuMark { F } ups dns ) } {}
    ^ ( __gpu_xfer_start g @ ?GpuMark { T @ GpuMark { . p up . p ctx . p ok ( __gpu_nores ) } } ups dns )
}

// Every graph started on `g` from here on (gpu_graph_start) begins, on the
// device, once the uploads of `x` are over, and the host waits for neither.
// F when they will not: the transfer did not start, or is another device's.
// Graphs only: gpu_xfer_wait before a launch, a copy or a capture that reads
// what the transfer brings.
// SAFETY: `x`'s own event, on its own device; the driver keeps of an event what
// a stream still waits for.
unsafe @ gpu_graph_behind Gpu g GpuXfer x → b {
    : GpuXferImpl p ( arc_get [GpuXferImpl] . x a )
    ? . p ok {} { ^ F }
    ? == ( gpu_backend ) 0 {} { ^ T }
    ? == . p ctx . g ctx {} { ^ F }
    ? == . p up 0 { ^ T } {}
    ^ & ( cuda_ctx_bind . g ctx ) ( cuda_graphs_after . p up )
}

// The same for everything launched on `g` from here on — kernels one by one
// as well as graphs —, so that a program whose launches read what transfers
// bring can hand the device all of it at once. (Where only graphs follow,
// gpu_graph_behind: to start one the host waits for what was launched before
// it, and here that is this wait.) F as above.
// SAFETY: as gpu_graph_behind, which checks the device and binds it.
unsafe @ gpu_launch_behind Gpu g GpuXfer x → b {
    : GpuXferImpl p ( arc_get [GpuXferImpl] . x a )
    ? ( gpu_graph_behind g x ) {} { ^ F }
    ? | != ( gpu_backend ) 0 == . p up 0 { ^ T } {}
    ^ == ( cuda_stream_wait 0 . p up ) 0
}

// The copies, begun behind the mark `m`, or (none) behind the launch streams'
// work so far. Nothing starts when the mark is not ok or another device's.
// SAFETY: every copy is checked against both its sides before any starts, and
// the GpuXfer holds both sides and the events until they are over.
unsafe @ __gpu_xfer_start Gpu g ? GpuMark m sink ( Vec GpuPinCopy ) ups sink ( Vec GpuPinCopy ) dns → GpuXfer {
    : ~ b ok T
    : ~ i after 0
    ?? m {
        T k → {
            = after . k ev
            = ok & . k ok | != ( gpu_backend ) 0 & != after 0 == . k ctx . g ctx
        }
        F → {}
    }
    ? ok { = ok & ( __gpu_xfer_fits g ups ) ( __gpu_xfer_fits g dns ) } {}
    ? ok { = ok & ( __gpu_xfer_apart ups dns F ) ( __gpu_xfer_apart ups dns T ) } {}
    : ~ i eu 0
    : ~ i ed 0
    : ~ b known T
    ? ok {
        ? == ( gpu_backend ) 0 {
            = ok ( cuda_ctx_bind . g ctx )
            ? & ok > ( vec_len [GpuPinCopy] ups ) 0 {
                = eu ( cuda_event_create )
                : i r ? == eu 0 1 ( __gpu_xfer_go ups 1 eu after )
                = ok == r 0
                = known != r GPU_XFER_LOST
            } {}
            ? & ok > ( vec_len [GpuPinCopy] dns ) 0 {
                = ed ( cuda_event_create )
                : i r ? == ed 0 1 ( __gpu_xfer_go dns 2 ed after )
                = ok == r 0
                = known & known != r GPU_XFER_LOST
            } {}
        } {
            ( __gpu_xfer_host ups T )
            ( __gpu_xfer_host dns F )
        }
    } {}
    ^ @ GpuXfer { ( arc_new [GpuXferImpl] @ GpuXferImpl { eu ed . g ctx ok known ups dns } ) }
}

// The CPU backend's transfer: done when it returns.
// SAFETY: requires copies that fit (__gpu_xfer_fits), on that backend.
raw @ __gpu_xfer_host ( Vec GpuPinCopy ) cs b up → v {
    : ~ i k 0
    ~ < k ( vec_len [GpuPinCopy] cs ) {
        : GpuPinCopy c ( vec_at [GpuPinCopy] cs k )
        : i h + . . c host base . c off
        : i d . . c dev dptr
        : i _r ( cpu_copy ? up d h ? up h d . . c dev bytes )
        = k + k 1
    }
}

: i GPU_XFER_LOST -2

// The copies of one direction (which: cuda_ctx_stream's) issued on its
// stream — behind the event `after`, or (0) the launch streams' work so
// far — `ev` recorded after them. Not 0: one could not be issued, and those
// that were are over — or, GPU_XFER_LOST, nobody can say so.
// SAFETY: requires copies that fit, of the current context, that somebody
// holds until `ev` is over, and live events of it.
raw @ __gpu_xfer_go ( Vec GpuPinCopy ) cs i which i ev i after → i {
    : b free != after 0
    : i st ( cuda_ctx_stream which )
    ? == st 0 { ^ -1 } {}
    : ~ i rc ? free ( cuda_stream_wait st after ) ( cuda_event_record_on ev 0 )
    ? & ! free == rc 0 { = rc ( cuda_stream_wait st ev ) } {}
    ? & ! free == rc 0 { = rc ( cuda_stream_after_graphs st ev ) } {}
    : ~ i k 0
    ~ & == rc 0 < k ( vec_len [GpuPinCopy] cs ) {
        : GpuPinCopy c ( vec_at [GpuPinCopy] cs k )
        : i h + . . c host base . c off
        = rc ? == which 1 ( cuda_htod_async . . c dev dptr # *u h . . c dev bytes st ) ( cuda_dtoh_async # *u h . . c dev dptr . . c dev bytes st )
        = k + k 1
    }
    ? == rc 0 { = rc ( cuda_event_record_on ev st ) } {}
    // (`ev` stands before the copies then: they are waited for themselves)
    ? & != rc 0 != ( cuda_stream_sync st ) 0 { ^ GPU_XFER_LOST } {}
    ^ rc
}

// Every copy of `x` has finished: T, or F when one could not run.
@ gpu_xfer_wait GpuXfer x → b { ^ & ( gpu_xfer_over x ) . ( arc_get [GpuXferImpl] . x a ) ok }

// No copy of `x` is under way any more, whether each could run or not. F: nobody
// can say so (the device has failed), and what they use must stay.
// SAFETY: the handle's own events and context.
unsafe @ gpu_xfer_over GpuXfer x → b {
    : GpuXferImpl p ( arc_get [GpuXferImpl] . x a )
    ^ & ( __gpu_xfer_ended . p up . p dn . p ctx ) . p known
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
//
// Whoever stages an upload, or frees the pair, holds its lock: two threads
// uploading at once take turns at the buffers instead of filling the same one,
// and a free never lands under a copy in flight. `reg` and `size` are the host
// range a caller page-locked itself (gpu_host_register): copies
// whose source lies inside it are direct DMA already, so the staged
// path (an extra pass through DRAM) must NOT intercept them.
raw : GpuStage { i a i b i reg i size }

// SAFETY: no buffers, no range.
unsafe @ __gpu_stage0 → ( Locked GpuStage ) { ^ ( locked_new [GpuStage] @ GpuStage { 0 0 0 0 } ) }

: ( Locked GpuStage ) g_gpu_stage ( __gpu_stage0 )

@ __GPU_STAGE_CHUNK → i { ^ 67108864 }

// Give the pinned staging pair back (a loader calls this once its weights
// are up). Waits for any staged upload still running.
@ gpu_staging_free → v { ( locked_update [GpuStage] g_gpu_stage \ inout GpuStage p → v { ( __gpu_stage_drop p ) } ) }

// SAFETY: the buffers are the pair's own, 0 once given up; an upload that used
// them has waited for its copies (__gpu_stream_up) before it let go of the lock.
// One that cannot be freed (cuda_host_free) is let be.
unsafe @ __gpu_stage_drop inout GpuStage p → v {
    ? != . p a 0 { : i _f1 ( cuda_host_free # *u . p a ) = . p a 0 } {}
    ? != . p b 0 { : i _f2 ( cuda_host_free # *u . p b ) = . p b 0 } {}
}

// Are both there, made now if need be? (Neither, otherwise.)
// SAFETY: what is made is the pair's to free.
unsafe @ __gpu_stage_made inout GpuStage p → b {
    ? == . p a 0 { = . p a # i ( cuda_host_alloc ( __GPU_STAGE_CHUNK ) ) } {}
    ? == . p b 0 { = . p b # i ( cuda_host_alloc ( __GPU_STAGE_CHUNK ) ) } {}
    ? & != . p a 0 != . p b 0 { ^ T } {}
    ( __gpu_stage_drop p )
    ^ F
}

// ── one streamed upload for many tensors ───────────────────────────
//
// A model is a thousand tensors and most of them are a few megabytes:
// below the 64 MB chunk, so each would go up as its own
// synchronous copy out of pageable memory — the driver staging it through
// its own small pinned buffer, one thread, ~4 GB/s, nothing overlapping
// anything. `gpu_upload_batch` takes the whole list as ONE byte stream: it
// packs tensors back to back into the pinned staging pair, four threads
// filling a chunk while the DMA of the previous one drains (each buffer
// waits on its OWN event, so a fill never waits for the other buffer's
// copy), and issues one async copy per tensor out of the chunk. large-v3's
// 3.1 GB, 1,200 tensors: 0.65 s becomes ~0.3 s, bounded by PCIe rather
// than the driver. A single upload of a chunk or more is a list of one.
//
// `host` is an address (`# i` of the pointer) so an entry is a plain value.
raw : GpuCopy { i dptr i host i bytes }

// Copy the parts of every segment that fall inside [lo, hi) of the chunk.
// Segments are three parallel arrays (buffer offset, host address, length)
// so a stripe worker takes plain addresses, not a Vec.
// SAFETY: requires `cnt` words at `pb`, `ph` and `pn`, their segments inside
// the chunk at `buf` and alive at their host addresses, and [lo, hi) nobody
// else's to write.
raw @ __gpu_seg_copy i pb i ph i pn i cnt i buf i lo i hi → v {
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

// Fill one chunk (`fill` bytes of segments: offset, host address, length and
// device address of each) into `buf` on four stripes and
// issue its DMAs. `ev` is recorded after the last copy; the caller syncs
// it before the buffer is filled again. 0 == success.
//
// (A single thread copying out of the page cache tops out around 5 GB/s, and
// at model sizes that — not PCIe — is the upload wall; stripes scale it. A
// stripe whose thread cannot be had is copied here.)
// SAFETY: requires what __gpu_seg_copy does, live device memory of the current
// context at `sd`, and `buf` page-locked, held until `ev` is over. The four
// lists and the stripes' threads end in this call.
raw @ __gpu_batch_flush ( Vec i ) sb ( Vec i ) sh ( Vec i ) sn ( Vec i ) sd i buf i fill i ev → i {
    : i cnt ( vec_len [i] sb )
    : i pb # i ( vec_data [i] sb )
    : i ph # i ( vec_data [i] sh )
    : i pn # i ( vec_data [i] sn )
    : i q ? < fill 8388608 fill / fill 4
    : ~ ( Vec Thread ) ts ( vec_new [Thread] )
    : ~ i lo q
    ~ < lo fill {
        // (the last of the four takes what the division left)
        : i from lo
        : i to ? > + from * 2 q fill fill + from q
        ?? ( thread_spawn_owned \ → v { ( __gpu_seg_copy pb ph pn cnt buf from to ) } ) {
            T th → { ( vec_push [Thread] ts th ) }
            F _ → { ( __gpu_seg_copy pb ph pn cnt buf from to ) }
        }
        = lo to
    }
    ( __gpu_seg_copy pb ph pn cnt buf 0 q )
    ~ > ( vec_len [Thread] ts ) 0 { ?? ( vec_pop [Thread] ts ) { T th → { : i _j ( thread_join th ) } F → {} } }
    : ~ i rc 0
    : ~ i k 0
    ~ & == rc 0 < k cnt {
        = rc ( cuda_htod_async ( vec_at [i] sd k ) # *u + buf ( vec_at [i] sb k ) ( vec_at [i] sn k ) 0 )
        = k + k 1
    }
    ? == rc 0 { = rc ( cuda_event_record_on ev 0 ) } {}
    ^ rc
}

// 0 == success; on the CPU/WebGPU backends, and where the staging pair or the
// events cannot be had, the list is uploaded one entry at a time.
// SAFETY: requires of every entry `bytes` live bytes at `host` and at `dptr`,
// device memory of `g`'s, until this returns: the copies are over then.
raw @ gpu_upload_batch Gpu g ( Vec GpuCopy ) items → i {
    ? & == ( gpu_backend ) 0 ! ( cuda_ctx_bind . g ctx ) { ^ -1 } {}
    ^ ( __gpu_put_all items )
}

// SAFETY: as gpu_upload_batch; on CUDA the context is bound.
raw @ __gpu_put_all ( Vec GpuCopy ) items → i {
    ? == ( gpu_backend ) 0 {
        : i sent ( locked_apply [GpuStage i] g_gpu_stage \ inout GpuStage p → i {
            ? ( __gpu_stage_made p ) {} { ^ -1 }
            : ~ b over T
            : i rc ( __gpu_stream_up . p a . p b items over )
            // (copies out of them may be under way for ever: nobody else's then)
            ? over {} { = . p a 0 = . p b 0 }
            ^ rc
        } )
        ? >= sent 0 { ^ sent } {}
    } {}
    : ~ i rc 0
    : ~ i k 0
    ~ & == rc 0 < k ( vec_len [GpuCopy] items ) {
        : GpuCopy c ( vec_at [GpuCopy] items k )
        = rc ( __gpu_put . c dptr . c host . c bytes )
        = k + k 1
    }
    ^ rc
}

// The list as one stream through the page-locked chunks `ba` and `bb`: 0, or the
// driver's error. -1, and nothing sent, when there are no events. `over` F: the
// device has failed, and nobody can say that the copies out of the chunks are
// over; else they are when this returns, also when one was refused.
// SAFETY: as gpu_upload_batch, with the pair's lock held.
raw @ __gpu_stream_up i ba i bb ( Vec GpuCopy ) items inout b over → i {
    : i eva ( cuda_event_create )
    : i evb ( cuda_event_create )
    ? | == eva 0 == evb 0 {
        ( cuda_event_free eva )
        ( cuda_event_free evb )
        ^ -1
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
    : ~ i it 0
    : ~ i rc 0
    : i n_items ( vec_len [GpuCopy] items )
    // the partial chunk at the end flushes on the same path as a full one:
    // the loop runs once more past the last item with nothing to add
    ~ & == rc 0 <= it n_items {
        : ~ i bytes 0
        : ~ i host 0
        : ~ i dptr 0
        ? < it n_items {
            : GpuCopy c ( vec_at [GpuCopy] items it )
            = bytes . c bytes
            = host . c host
            = dptr . c dptr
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
                : i buf ? == side 0 ba bb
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
    : i rs ( cuda_stream_sync 0 )
    = over == rs 0
    ? == rc 0 { = rc rs } {}
    ( cuda_event_free eva )
    ( cuda_event_free evb )
    ^ rc
}

// Page-lock an existing host range (an mmap'd model file) so uploads
// from it become direct DMA at PCIe rate — no host memcpy at all. At
// most ONE range is tracked; returns F when registration fails (not a
// CUDA backend, a range registered already, read-only registration
// unsupported, out of lockable memory) and uploads simply keep their staged
// path.
// SAFETY: requires `p` page-aligned and `bytes` bytes there that stay mapped
// until gpu_host_unregister.
raw @ gpu_host_register * u p i bytes → b {
    ? != ( gpu_backend ) 0 { ^ F } {}
    ^ ( locked_apply [GpuStage b] g_gpu_stage \ inout GpuStage r → b {
        ? | != . r reg 0 != ( cuda_host_register p bytes ) 0 { ^ F } {}
        = . r reg # i p
        = . r size bytes
        ^ T
    } )
}

// SAFETY: only the range registered is let go of; another address is not
// looked at.
unsafe @ gpu_host_unregister * u p → v {
    ( locked_update [GpuStage] g_gpu_stage \ inout GpuStage r → v {
        ? & != . r reg 0 == # i p . r reg {
            : i _u ( cuda_host_unregister p )
            = . r reg 0
            = . r size 0
        } {}
    } )
}

@ __gpu_in_reg i addr i bytes → b {
    : GpuStage r ( locked_get [GpuStage] g_gpu_stage )
    ^ & & != . r reg 0 >= addr . r reg <= bytes - . r size - addr . r reg
}

// One copy to the device, over when this returns. 0 == success.
// SAFETY: requires `bytes` live bytes at both; on CUDA the context is bound.
raw @ __gpu_put i dptr i host i bytes → i {
    ? == ( gpu_backend ) 3 { ^ ( wgpu_upload dptr # *u host bytes ) } {}
    ? != ( gpu_backend ) 0 { ^ ( cpu_copy dptr host bytes ) } {}
    ^ ( cuda_htod dptr # *u host bytes )
}

// Copy the buffer's worth of bytes host → device. 0 == success.
// SAFETY: requires dst.bytes bytes at `host` (gpu_upload_bytes takes a checked
// view). The copy is over when this returns.
raw @ gpu_upload GpuBuffer dst * u host → i {
    ? == ( gpu_backend ) 0 {
        ? ( cuda_ctx_bind . dst ctx ) {} { ^ -1 }
        ? & >= . dst bytes ( __GPU_STAGE_CHUNK ) ! ( __gpu_in_reg # i host . dst bytes ) {
            : ~ ( Vec GpuCopy ) one ( vec_new [GpuCopy] )
            ( vec_push [GpuCopy] one @ GpuCopy { . dst dptr # i host . dst bytes } )
            ^ ( __gpu_put_all one )
        } {}
    } {}
    ^ ( __gpu_put . dst dptr # i host . dst bytes )
}

// Device → device copy of dst's worth of bytes from `src` (-1, nothing
// copied, when src holds fewer). 0 == success. The two may live on two
// devices: the copy then goes peer to peer (through the host where the
// devices cannot reach each other), ordered after all work already
// submitted on either device and before any submitted after it — so a
// model split across devices needs no host sync at a boundary.
// SAFETY: requires that neither is a gpu_buffer_view of memory that is gone.
raw @ gpu_dtod GpuBuffer dst GpuBuffer src → i {
    ? | | == . dst dptr 0 == . src dptr 0 < . src bytes . dst bytes { ^ -1 } {}
    ? == ( gpu_backend ) 3 { ^ ( wgpu_dtod . dst dptr . src dptr . dst bytes ) } {}
    ? != ( gpu_backend ) 0 { ^ ( cpu_copy . dst dptr . src dptr . dst bytes ) } {}
    ? & != . src ctx 0 ( cuda_ctx_bind . dst ctx ) {} { ^ -1 }
    ^ ( cuda_dtod . dst dptr . dst ctx . src dptr . src ctx . dst bytes )
}

// Copy the buffer's worth of bytes device → host. 0 == success.
// SAFETY: requires room for src.bytes bytes at `host` (gpu_download_bytes takes
// a checked view). The copy is over when this returns.
raw @ gpu_download * u host GpuBuffer src → i {
    ? == ( gpu_backend ) 3 { ^ ( wgpu_download host . src dptr . src bytes ) } {}
    ? != ( gpu_backend ) 0 { ^ ( cpu_copy # i host . src dptr . src bytes ) } {}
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
// SAFETY: a number in, its bits out.
unsafe @ gpu_arg_f32 f v → i { ^ ( nurl_f32_to_bits # f32 v ) }  // 32-bit float scalar

// ── launch ────────────────────────────────────────────────────────
// 1-D launch: `grid` blocks of `block` threads. `args` is the Vec built
// from gpu_arg_*; its contiguous i64 backing IS the argument-value array,
// so we only build the pointer (void**) layer over it. 0 == success.
// SAFETY: requires one word in `args` for each of `k`'s parameters, sound for
// its code, and that the memory they name stays until the kernel is over
// (gpu_sync) — for as long as the graph, when one is being captured.
raw @ gpu_launch GpuKernel k i grid i block ( Vec i ) args → i {
    : ~ ( Vec i ) cells ( vec_with_cap [i] ( vec_len [i] args ) )
    ^ ( gpu_launch_held k grid block args ? ( cuda_captures . k ctx ) @ ?( Vec GpuRes ) { T ( vec_new [GpuRes] ) } @ ?( Vec GpuRes ) { F } cells )
}

// The same, `held` naming what the arguments point into: into the graph being
// captured, which then holds that and the kernel for as long as it lives, or —
// none is, or `held` is none — at once. (A program asks gpu_recording first and
// lists them only then: most launches run.) `cells` is where the void** layer
// is laid out, whatever it held: a caller that launches often keeps one, and
// two threads never share it.
// SAFETY: as gpu_launch, but for the memory in `held`.
raw @ gpu_launch_held GpuKernel k i grid i block ( Vec i ) args ? ( Vec GpuRes ) held inout ( Vec i ) cells → i {
    : i be ( gpu_backend )
    : i n ( vec_len [i] args )
    : i vbase # i ( vec_data [i] args )
    ? == be 3 { ^ ( wgpu_launch . k func * grid block # *u vbase n ) } {}
    // (both backends are done with it when the call returns: cuLaunchKernel
    // copies the values, cpu_launch has run the kernel)
    ~ < ( vec_len [i] cells ) n { ( vec_push [i] cells 0 ) }
    : *i cell ( vec_data [i] cells )
    : ~ i idx 0
    ~ < idx n {
        = . cell idx + vbase * idx 8
        = idx + idx 1
    }
    : *u params # *u cell
    ? != be 0 { ^ ( cpu_launch . k func # i params grid block ) } {}
    // (into the kernel's own context: its module was loaded there)
    ? ( cuda_ctx_bind . k ctx ) {} { ^ 201 }
    ?? held {
        T hs → {
            : i rc ( cuda_launch_captured . k func grid block params \ → v {
                ( locked_update [GpuKept] g_gpu_kept \ inout GpuKept g → v {
                    ?? . k own { T r → { ( vec_push [GpuRes] . g r ( GpuRes_share r ) ) } F → {} }
                    : ~ i j 0
                    ~ < j ( vec_len [GpuRes] hs ) { ( vec_push [GpuRes] . g r ( GpuRes_share ( vec_at [GpuRes] hs j ) ) ) = j + j 1 }
                } )
            } )
            ? >= rc 0 { ^ rc } {}
        }
        F → {}
    }
    ^ ( cuda_launch . k func grid block params )
}

// Convenience: ceil-divide for picking a grid size from N and block size.
@ gpu_grid i n i block → i { ^ / + n - block 1 block }
