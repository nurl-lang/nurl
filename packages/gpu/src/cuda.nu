// packages/gpu/src/cuda.nu — the CUDA backend for packages/gpu.
//
// Binds the CUDA Driver API (libcuda, ships with the NVIDIA driver — no
// toolkit needed) and NVRTC (libnvrtc, runtime CUDA-C → PTX compilation)
// directly via NURL FFI. NO runtime.c bridge: the `& \`cuda\`` / `& \`nvrtc\``
// symbols auto-link through nurl.sh ONLY when a program references them, so
// a GPU-less target (e.g. MILK-V Duo) never grows a CUDA dependency.
//
// This file is the only place external GPU libraries are imported. The
// neutral surface in gpu.nu delegates here; a future backend (ROCm/HIP,
// OpenCL, a CPU fallback) would be a sibling file behind the same gpu.nu.
//
// Handle model: every opaque CUDA handle (CUcontext / CUmodule /
// CUfunction) and every device address (CUdeviceptr, a u64) is carried as
// a plain `i` (i64) in NURL and cast to `*u` at the FFI boundary. Result
// codes (CUresult / nvrtcResult) are returned as `i`; 0 == success.
//
// The driver believes what it is told: a handle or an address it is given
// must be alive, in the context that is current. A function that takes or
// makes one is therefore `raw`, and its comment names what the caller keeps;
// an `unsafe` one here takes none and is safe with any argument. gpu.nu keeps
// those contracts with its handle types, whose drops release what they hold.

$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/floatbits.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/atomic.nu`

// Each context that is open, with the streams of its own (cuda_ctx_stream):
// parallel columns, `dev` its device, context 0 a free row. `run` is the number of the last
// graph started on it that nothing has waited for yet (0: none), `started`
// the last number given out. `raw`: the rows are handles the driver is given.
raw : CudaGs { ( Vec i ) dev ( Vec i ) ctx ( Vec i ) st ( Vec i ) up ( Vec i ) dn ( Vec i ) run i started }

// SAFETY: no row, so no handle.
unsafe @ __cuda_gs0 → ( Locked CudaGs ) { ^ ( locked_new [CudaGs] @ CudaGs { ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) 0 } ) }

: ( Locked CudaGs ) g_cuda_gs ( __cuda_gs0 )

// One word of the backend's state that every operation asks first, read and
// written atomically. A struct, and a `raw` one: a program cannot set it.
raw : CudaWord { i x }

// How many contexts have a graph started that nothing has waited for yet.
: ~ CudaWord g_cuda_running 0

// The stream launches ride: 0 (the legacy default stream) outside graph
// capture, the captured stream during one.
: ~ CudaWord g_cuda_capture 0

// Held across a begin's check, the driver's begin and the publish of its
// stream, across an end's close, and across a launch into the capture.
: Mutex g_cuda_cap ( mutex_new )

// SAFETY: an atomic read of a word that lives as long as the program.
unsafe @ __cuda_running → i { ^ ( nurl_atomic_i64_load # *u ( mem_addr g_cuda_running ) ) }

// SAFETY: as above.
unsafe @ _cuda_capture → i { ^ ( nurl_atomic_i64_load # *u ( mem_addr g_cuda_capture ) ) }

// ── CUDA Driver API ───────────────────────────────────────────────
& `cuda` @ cuInit i32 flags → i32

& `cuda` @ cuDeviceGetCount inout i32 count → i32

& `cuda` @ cuDeviceGet inout i32 device i32 ordinal → i32

& `cuda` @ cuDeviceGetName *u name i32 len i32 dev → i32

// cuDeviceGetAttribute: attribute 75 = COMPUTE_CAPABILITY_MAJOR,
// 76 = MINOR, 15 = TOTAL_CONSTANT_MEMORY … we need the first two to
// key compiled kernels by architecture and to rank devices.
& `cuda` @ cuDeviceGetAttribute inout i32 out i32 attrib i32 dev → i32

& `cuda` @ cuDeviceTotalMem_v2 inout i bytes i32 dev → i32

& `cuda` @ cuCtxCreate_v2 inout i pctx i32 flags i32 dev → i32

& `cuda` @ cuDevicePrimaryCtxRetain inout i pctx i32 dev → i32

& `cuda` @ cuDevicePrimaryCtxRelease_v2 i32 dev → i32

& `cuda` @ cuCtxSetCurrent i ctx → i32

& `cuda` @ cuCtxGetCurrent inout i pctx → i32

& `cuda` @ cuDevicePrimaryCtxGetState i32 dev inout u32 flags inout i32 active → i32

& `cuda` @ cuCtxDestroy_v2 i ctx → i32

& `cuda` @ cuModuleLoadData inout i module *u image → i32

& `cuda` @ cuModuleUnload i module → i32

& `cuda` @ cuModuleGetFunction inout i hfunc i hmod in s name → i32

& `cuda` @ cuMemAlloc_v2 inout i dptr i bytesize → i32

& `cuda` @ cuMemGetInfo_v2 inout i free inout i total → i32

& `cuda` @ cuMemFree_v2 i dptr → i32

& `cuda` @ cuMemcpyHtoD_v2 i dst in *u src i n → i32

& `cuda` @ cuMemcpyDtoH_v2 *u dst i src i n → i32

& `cuda` @ cuMemcpyDtoD_v2 i dst i src i n → i32

& `cuda` @ cuMemcpyPeer i dst i dctx i src i sctx i n → i32

& `cuda` @ cuMemHostAlloc inout i pp i bytes i32 flags → i32

& `cuda` @ cuMemFreeHost *u p → i32

& `cuda` @ cuMemHostRegister_v2 *u p i bytes i32 flags → i32

& `cuda` @ cuMemHostGetDevicePointer_v2 inout i dptr *u p i32 flags → i32

& `cuda` @ cuMemHostUnregister *u p → i32

& `cuda` @ cuMemcpyHtoDAsync_v2 i dst in *u src i n i stream → i32

& `cuda` @ cuMemcpyDtoHAsync_v2 *u dst i src i n i stream → i32

& `cuda` @ cuStreamSynchronize i stream → i32

& `cuda` @ cuStreamWaitEvent i stream i hev i32 flags → i32

& `cuda` @ cuStreamCreate inout i out i32 flags → i32

& `cuda` @ cuStreamBeginCapture_v2 i stream i32 mode → i32

& `cuda` @ cuStreamEndCapture i stream inout i graph_out → i32

& `cuda` @ cuGraphInstantiateWithFlags inout i exec_out i graph i flags → i32

& `cuda` @ cuGraphLaunch i exec i stream → i32

& `cuda` @ cuGraphUpload i exec i stream → i32

& `cuda` @ cuGraphExecDestroy i exec → i32

& `cuda` @ cuGraphDestroy i graph → i32

& `cuda` @ cuLaunchKernel i f i32 gx i32 gy i32 gz i32 bx i32 by i32 bz i32 sh i stream *u params i extra → i32

& `cuda` @ cuGetErrorName i32 err inout i pstr → i32

// Events — the only honest way to time a kernel. A host clock around a
// launch measures the launch, not the work; an event pair recorded on the
// launch stream measures the GPU. cuEventElapsedTime writes a **float**
// (4 bytes) into its out slot, not a double.
& `cuda` @ cuEventCreate inout i phe i32 flags → i32

& `cuda` @ cuEventRecord i hev i stream → i32

& `cuda` @ cuEventSynchronize i hev → i32

& `cuda` @ cuEventElapsedTime inout f32 pms i hstart i hend → i32

& `cuda` @ cuEventDestroy_v2 i hev → i32

// ── NVRTC (runtime CUDA-C → PTX) ──────────────────────────────────
// nvrtcCreateProgram / nvrtcDestroyProgram take nvrtcProgram* (a pointer to
// the handle slot) → *u out-slot offset. The rest take the nvrtcProgram
// handle BY VALUE → i (i64), portable across native/wasm (see the driver
// handles above); their remaining *u are genuine out/data offsets.
& `nvrtc` @ nvrtcCreateProgram inout i prog in s src in s name i32 nh *u headers *u incs → i32

& `nvrtc` @ nvrtcCompileProgram i prog i32 nopt inout i opts → i32

& `nvrtc` @ nvrtcGetPTXSize i prog inout i sz → i32

& `nvrtc` @ nvrtcGetPTX i prog *u ptx → i32

& `nvrtc` @ nvrtcGetCUBINSize i prog inout i sz → i32

& `nvrtc` @ nvrtcGetCUBIN i prog *u cubin → i32

& `nvrtc` @ nvrtcGetProgramLogSize i prog inout i sz → i32

& `nvrtc` @ nvrtcGetProgramLog i prog *u log → i32

& `nvrtc` @ nvrtcDestroyProgram inout i prog → i32

// ── typed 4-byte buffer accessors (runtime.c, always linked) ──────
// f32 / i32 arrays are the native GPU element layout; the stock 8-byte
// nurl_peek/poke can't address them at their natural stride.
& `c` @ nurl_peek_f32 in *u base i idx → f

& `c` @ nurl_poke_f32 *u base i idx f val → v
// nurl_peek_i32 returns a C `int` and nurl_poke_i32 takes a C `int` value —
// both 32-bit. Declaring them with i64 (`i`) worked on LP64 native (the ABI
// register ignores the high bits) but is a hard signature mismatch on wasm,
// where wasm-ld then replaces the caller with an `unreachable` stub.
& `c` @ nurl_peek_i32 in *u base i idx → i32

& `c` @ nurl_poke_i32 *u base i idx i32 val → v

// ── driver wrappers (return raw i64 handles / addresses) ──────────

// cuInit exactly ONCE per process, with the result remembered.
//
// The driver's own contract says cuInit is idempotent, and on a working
// CUDA install a second call is a no-op. It is not harmless everywhere:
// in a sanitized build, where the first cuInit fails (ASan's allocator
// makes the driver's pinned-memory setup return CUDA_ERROR_OUT_OF_MEMORY),
// the SECOND call blocks for exactly 180 seconds and leaves a 408-byte
// allocation behind — which is what a `gk_open_best` (device probe, then
// open) turned every sanitized run of a GPU program into. One call, one
// answer, handed to every later caller.
: ~ i __cuda_init_done 0
: ~ i __cuda_init_rc 0

: i CUDA_STUB_LIBRARY 34  // CUDA_ERROR_STUB_LIBRARY: stdlib/cuda_stubs.c is linked in the driver's place

// SAFETY: takes nothing, keeps nothing.
unsafe @ cuda_init → i {
    ? != __cuda_init_done 0 { ^ __cuda_init_rc } {}
    = __cuda_init_rc # i ( cuInit 0 )
    = __cuda_init_done 1
    ^ __cuda_init_rc
}

// SAFETY: the driver writes one i32, a local.
unsafe @ cuda_device_count → i {
    : ~ i32 n # i32 0
    ( cuDeviceGetCount n )
    ^ # i n
}

// Device ordinal → CUdevice (itself a small int handle). -1 on failure.
// SAFETY: the driver checks the ordinal and writes one i32, a local.
unsafe @ cuda_device i ordinal → i {
    : ~ i32 dev # i32 0
    ? != # i ( cuDeviceGet dev # i32 ordinal ) 0 { ^ - 0 1 } {}
    ^ # i dev
}

// CUdevice → its name.
// SAFETY: at most 255 bytes into 256 zeroed ones, so the text ends inside
// them; the driver checks the device.
unsafe @ cuda_device_name i dev → String {
    : ( Vec u ) buf ( vec_zeroed [u] 256 )
    ( cuDeviceGetName ( vec_data [u] buf ) 255 # i32 dev )
    ^ ( string_from # s ( vec_data [u] buf ) )
}

// Compute capability of a CUdevice as major*10 + minor (e.g. 89 for an
// RTX 4090's sm_89). 0 when the query fails.
// SAFETY: two locals written; the driver checks the device.
unsafe @ cuda_device_cc i dev → i {
    : ~ i32 major # i32 0
    : ~ i32 minor # i32 0
    ? != # i ( cuDeviceGetAttribute major # i32 75 # i32 dev ) 0 { = major # i32 0 } {}
    ? != # i ( cuDeviceGetAttribute minor # i32 76 # i32 dev ) 0 { = minor # i32 0 } {}
    ^ + * # i major 10 # i minor
}

// The device's streaming multiprocessors (attribute 16,
// MULTIPROCESSOR_COUNT). 0 when the query fails.
// SAFETY: one local written; the driver checks the device.
unsafe @ cuda_device_sms i dev → i {
    : ~ i32 n # i32 0
    ? != # i ( cuDeviceGetAttribute n # i32 16 # i32 dev ) 0 { ^ 0 } {}
    ^ # i n
}

// Total device memory in bytes (0 on failure).
// SAFETY: one local written; the driver checks the device.
unsafe @ cuda_device_mem i dev → i {
    : ~ i n 0
    ? != # i ( cuDeviceTotalMem_v2 n # i32 dev ) 0 { ^ 0 } {}
    ^ n
}

// Make an already-created context current on THIS thread. A CUDA
// context is thread-local state: a thread that has not been told about
// it fails every driver call with CUDA_ERROR_INVALID_CONTEXT, which is
// what a server that opens the device on its main thread and then runs
// the model from a worker sees. Cheap enough to do per call.
// SAFETY: requires `ctx` 0 or a context the caller holds a retain on (the
// driver looks into it).
raw @ cuda_ctx_bind i ctx → b {
    ? == ctx 0 { ^ F } {}
    ^ == # i ( cuCtxSetCurrent ctx ) 0
}

// Retain the device's PRIMARY context and make it current → CUcontext
// handle (0 on failure). Every consumer in the process that opens the same
// device shares ONE context (and thus one device address space) — the same
// convention the CUDA runtime API uses — so device pointers can flow
// between packages (gpukit buffers into an onnx graph, …). cuCtxCreate
// would give each opener a private context and pointers could not cross.
// SAFETY: requires that the caller gives the retain back, once, with
// cuda_ctx_destroy_dev.
raw @ cuda_ctx_create i dev → i {
    : ~ i ctx 0
    ? != # i ( cuDevicePrimaryCtxRetain ctx # i32 dev ) 0 { ^ 0 } {}
    ? != # i ( cuCtxSetCurrent ctx ) 0 { ( cuDevicePrimaryCtxRelease_v2 # i32 dev ) ^ 0 } {}
    // (known from here on: __cuda_quiet_all waits for it)
    ( locked_update [CudaGs] g_cuda_gs \ inout CudaGs t → v { ( vec_put [i] . t dev ( __cuda_row t ctx ) dev ) } )
    ^ ctx
}

// The row of context `ctx`, made when it has none.
// SAFETY: requires `ctx` a live context, which its row stands for.
raw @ __cuda_row inout CudaGs t i ctx → i {
    : ~ i free_at -1
    : ~ i k 0
    ~ < k ( vec_len [i] . t ctx ) {
        : i c ( vec_at [i] . t ctx k )
        ? == c ctx { ^ k } {}
        ? & == c 0 < free_at 0 { = free_at k } {}
        = k + k 1
    }
    ? < free_at 0 {
        = free_at ( vec_len [i] . t ctx )
        ( vec_push [i] . t dev -1 )
        ( vec_push [i] . t ctx 0 )
        ( vec_push [i] . t st 0 )
        ( vec_push [i] . t up 0 )
        ( vec_push [i] . t dn 0 )
        ( vec_push [i] . t run 0 )
    } {}
    ( vec_put [i] . t ctx free_at ctx )
    ^ free_at
}

// Release one retain on device `dev`'s primary context `ctx`. The last
// retain resets the context, and every stream made in it goes with it: its
// row is cleared then, so a context retained again (a server that
// unloads its model when idle and loads it later) gets new ones instead of
// handles the driver no longer knows.
// SAFETY: requires a retain of cuda_ctx_create's on `ctx`, `dev`'s own, that
// the caller gives up here.
raw @ cuda_ctx_destroy_dev i dev i ctx → i {
    // (one step for whoever looks at the rows: a context with a row is open)
    ^ ( locked_apply [CudaGs i] g_cuda_gs \ inout CudaGs t → i {
        : i r # i ( cuDevicePrimaryCtxRelease_v2 # i32 dev )
        : ~ u32 flags # u32 0
        : ~ i32 active # i32 1
        ? & == # i ( cuDevicePrimaryCtxGetState # i32 dev flags active ) 0 == # i active 0 {
            : ~ i k 0
            ~ < k ( vec_len [i] . t ctx ) {
                ? == ( vec_at [i] . t ctx k ) ctx {
                    ? != ( vec_at [i] . t run k ) 0 { ( __cuda_running_add -1 ) } {}
                    ( vec_put [i] . t run k 0 ) ( vec_put [i] . t ctx k 0 ) ( vec_put [i] . t st k 0 ) ( vec_put [i] . t up k 0 ) ( vec_put [i] . t dn k 0 )
                } {}
                = k + k 1
            }
        } {}
        ^ r
    } )
}

// SAFETY: requires g_cuda_gs held and a row whose `run` came or went.
raw @ __cuda_running_add i d → v { : i _p ( nurl_atomic_i64_fetch_add # *u ( mem_addr g_cuda_running ) d ) }

// The current context's kernels are over, and its copies on the streams beside.
// (Not cuCtxSynchronize: it is refused while a graph is captured, and the
// capture is lost with it.)
@ cuda_sync → i {
    : i rq ( __cuda_quiet )
    : i ru ( __cuda_beside_over 1 )
    : i rd ( __cuda_beside_over 2 )
    ^ ? != rq 0 rq ? != ru 0 ru rd
}

// The current context's copies to the device (1) or from it (2) on their own
// stream are over, where it has made that stream. 0 = ok.
// SAFETY: a row's own stream, waited for.
unsafe @ __cuda_beside_over i which → i {
    : i cur ( __cuda_ctx_now )
    ? == cur 0 { ^ 0 } {}
    : i st ( locked_apply [CudaGs i] g_cuda_gs \ inout CudaGs t → i {
        : i at ( __cuda_row t cur )
        ^ ? == which 1 ( vec_at [i] . t up at ) ( vec_at [i] . t dn at )
    } )
    ^ ? == st 0 0 # i ( cuStreamSynchronize st )
}

// ── NVRTC: compile CUDA-C source → PTX text ───────────────────────
// nvrtcVersion answers with the library's version; the fallback stubs
// (stdlib/nvrtc_stubs.c, linked where there is no libnvrtc) answer with an
// error. gpu_open asks it once, so a CUDA device with no compiler for its
// kernels does not become the backend every gpu_compile then fails on.
& `nvrtc` @ nvrtcVersion inout i32 major inout i32 minor → i32

: ~ i __nvrtc_probe 0  // 0 not asked, 1 usable, 2 not

// SAFETY: two locals written.
unsafe @ cuda_nvrtc_ok → b {
    ? == __nvrtc_probe 0 {
        : ~ i32 major # i32 0
        : ~ i32 minor # i32 0
        = __nvrtc_probe ? == 0 # i ( nvrtcVersion major minor ) 1 2
    } {}
    ^ == __nvrtc_probe 1
}

// The PTX, NUL-terminated (hand `vec_data` of it to cuda_module_load), or
// an empty Vec on a compile error after printing the NVRTC log to stderr.
// SAFETY: compiles only. The program is destroyed on every way out, and the
// log and the PTX each go into the size NVRTC names plus a zero, which ends
// the text.
unsafe @ cuda_compile s src s name → ( Vec u ) {
    : ~ i prog 0
    ? != # i ( nvrtcCreateProgram prog src name 0 # *u 0 # *u 0 ) 0 {
        ( nurl_eprint `[gpu/cuda] nvrtcCreateProgram failed\n` )
        ^ ( vec_new [u] )
    } {}
    : ~ i noopt 0
    : i cr # i ( nvrtcCompileProgram prog 0 noopt )
    ? != cr 0 {
        : ~ i lsz 0
        ( nvrtcGetProgramLogSize prog lsz )
        : ( Vec u ) log ( vec_zeroed [u] + lsz 1 )
        ( nvrtcGetProgramLog prog ( vec_data [u] log ) )
        ( nurl_eprint `[gpu/cuda] kernel compile failed:\n` )
        ( nurl_eprint # s ( vec_data [u] log ) )
        ( nurl_eprint `\n` )
        ( nvrtcDestroyProgram prog )
        ^ ( vec_new [u] )
    } {}
    : ~ i psz 0
    ( nvrtcGetPTXSize prog psz )
    : ( Vec u ) ptx ( vec_zeroed [u] + psz 1 )
    ( nvrtcGetPTX prog ( vec_data [u] ptx ) )
    ( nvrtcDestroyProgram prog )
    ^ ptx
}

// Compile straight to a device-specific CUBIN (`-arch=sm_<cc>`), so
// cuModuleLoadData needs no driver JIT — the JIT of a dozen PTX modules
// is seconds of pure start-up latency, every run. Returns 0 on ANY
// failure (old NVRTC without nvrtcGetCUBIN, unknown arch, compile
// error) and the caller falls back to the PTX path, which reports
// errors properly. The Vec's length is the cubin's — cubin is binary,
// there is no NUL to measure it by — and empty on failure.
// SAFETY: as cuda_compile; `arch` outlives the call that reads `opt`.
unsafe @ cuda_compile_cubin s src s name i cc → ( Vec u ) {
    : ~ i prog 0
    ? != # i ( nvrtcCreateProgram prog src name 0 # *u 0 # *u 0 ) 0 { ^ ( vec_new [u] ) } {}
    : String arch ( string_from `-arch=sm_` )
    ( string_push_int arch cc )
    : ~ i opt # i ( string_data arch )
    : i cr # i ( nvrtcCompileProgram prog 1 opt )
    ? != cr 0 {
        ( nvrtcDestroyProgram prog )
        ^ ( vec_new [u] )
    } {}
    : ~ i csz 0
    ? | != # i ( nvrtcGetCUBINSize prog csz ) 0 <= csz 0 {
        ( nvrtcDestroyProgram prog )
        ^ ( vec_new [u] )
    } {}
    : ( Vec u ) cb ( vec_zeroed [u] csz )
    ? != # i ( nvrtcGetCUBIN prog ( vec_data [u] cb ) ) 0 {
        ( nvrtcDestroyProgram prog )
        ^ ( vec_new [u] )
    } {}
    ( nvrtcDestroyProgram prog )
    ^ cb
}

// ── module / function ─────────────────────────────────────────────
// SAFETY: requires `ptx` a whole CUBIN, or PTX text with its zero, that is
// trusted as code; the caller unloads the module once, in this context.
raw @ cuda_module_load * u ptx → i {
    : ~ i module 0
    ? != # i ( cuModuleLoadData module ptx ) 0 { ^ 0 } {}
    ^ module
}

// Not 0, and the module still loaded, when nobody can say that its kernels are
// over: the driver's documentation does not say that an unload waits for them.
// SAFETY: requires a module of the current context, given up here.
raw @ cuda_module_unload i module → i {
    : i rq ( __cuda_quiet )
    ? != rq 0 { ^ rq } {}
    ^ # i ( cuModuleUnload module )
}

// SAFETY: requires a live module; the function lives as long as it does.
raw @ cuda_function i module s name → i {
    : ~ i fn 0
    ? != # i ( cuModuleGetFunction fn module name ) 0 { ^ 0 } {}
    ^ fn
}

// ── device memory ─────────────────────────────────────────────────
// SAFETY: requires that the caller frees it once, with cuda_free, in the
// context it was made in.
raw @ cuda_malloc i bytes → i {
    : ~ i dptr 0
    ? != # i ( cuMemAlloc_v2 dptr bytes ) 0 { ^ 0 } {}
    ^ dptr
}

// Not 0, and the memory still there, when nobody can say that the kernels given
// it are over: the driver's documentation does not say that a free waits.
// SAFETY: requires an address of cuda_malloc's, of the current context,
// given up here, that no copy on a stream beside (cuda_ctx_stream 1, 2) uses.
raw @ cuda_free sink i dptr → i {
    : i rq ( __cuda_quiet )
    ? != rq 0 { ^ rq } {}
    ^ # i ( cuMemFree_v2 dptr )
}

// SAFETY: requires `bytes` live bytes at both, `dptr` in the current context.
raw @ cuda_htod i dptr * u host i bytes → i {
    : i rs ( cuda_settle )
    ^ ? != rs 0 rs # i ( cuMemcpyHtoD_v2 dptr host bytes )
}

// SAFETY: as cuda_htod.
raw @ cuda_dtoh * u host i dptr i bytes → i {
    : i rs ( cuda_settle )
    ^ ? != rs 0 rs # i ( cuMemcpyDtoH_v2 host dptr bytes )
}

// `src` (in context sctx) → `dst` (in dctx). Within one context a plain
// device copy; across two, cuMemcpyPeer, which the driver serialises with
// all work pending and to come in both contexts (and stages through the
// host when the devices have no peer access).
// (The driver's documentation promises nothing where the two overlap: such a
// copy goes through memory of its own.)
// SAFETY: requires `bytes` live bytes at both, each in the context named
// for it, and `dctx` current.
raw @ cuda_dtod i dst i dctx i src i sctx i bytes → i {
    ? & < - src dst bytes < - dst src bytes {
        : i via ( cuda_malloc bytes )
        ? == via 0 { ^ 2 } {}  // CUDA_ERROR_OUT_OF_MEMORY
        : ~ i rc ( cuda_dtod via dctx src sctx bytes )
        ? == rc 0 { = rc ( cuda_dtod dst dctx via dctx bytes ) } {}
        : i rf ( cuda_free via )
        ^ ? != rc 0 rc rf
    } {}
    : i rs ? == dctx sctx ( cuda_settle ) ( __cuda_settle_all )
    ? != rs 0 { ^ rs } {}
    ? == dctx sctx { ^ # i ( cuMemcpyDtoD_v2 dst src bytes ) } {}
    ^ # i ( cuMemcpyPeer dst dctx src sctx bytes )
}

// Page-locked (pinned) host memory: DMA-able, so an HtoD from it is a
// straight PCIe transfer with no driver-internal staging copy, and an
// ASYNC HtoD from it actually overlaps with host work. 0 on failure.
// PORTABLE (flag 1): pinned for every context, not only the one it was
// allocated in — the staging pair serves every device's uploads.
// SAFETY: requires that the caller frees it once, with cuda_host_free.
raw @ cuda_host_alloc i bytes → *u {
    : ~ i p 0
    ? != # i ( cuMemHostAlloc p bytes # i32 1 ) 0 { ^ # *u 0 } {}
    ^ # *u p
}

// Not 0, and the memory still there, when nobody can say that the kernels given
// it (cuda_host_dptr), in any context, are over.
// SAFETY: requires memory of cuda_host_alloc's, given up here, that no copy on
// a stream beside uses.
raw @ cuda_host_free sink * u p → i {
    : i rq ( __cuda_quiet_all )
    ? != rq 0 { ^ rq } {}
    ^ # i ( cuMemFreeHost p )
}

// Page-lock an EXISTING host range (e.g. an mmap'd model file) so HtoD
// copies out of it are direct DMA instead of driver-staged. Flag 8 =
// CU_MEMHOSTREGISTER_READ_ONLY — required for PROT_READ mappings, which
// is exactly what a model file is — and 1 = PORTABLE, so it is direct DMA
// for every device's context.
// SAFETY: requires `p` page-aligned (mmap is) and `bytes` bytes there that
// stay mapped until cuda_host_unregister.
raw @ cuda_host_register * u p i bytes → i { ^ # i ( cuMemHostRegister_v2 p bytes 9 ) }

// Page-lock plain memory of the process, read and written by the device,
// its pages in place already (what is not is faulted
// in under the driver's lock, every other thread's calls waiting).
// SAFETY: as cuda_host_register.
raw @ cuda_host_lock * u p i bytes → i { ^ # i ( cuMemHostRegister_v2 p bytes # i32 1 ) }

// (Not 0: still locked, and it must stay where it is.)
// SAFETY: as cuda_host_free, of memory registered or locked here.
raw @ cuda_host_unregister * u p → i {
    : i rq ( __cuda_quiet_all )
    ? != rq 0 { ^ rq } {}
    ^ # i ( cuMemHostUnregister p )
}

// Where the device sees page-locked memory at `p` (0: it does not).
// SAFETY: requires `p` in page-locked memory; it is asked about, not read.
raw @ cuda_host_dptr * u p → i {
    : ~ i d 0
    ^ ? == # i ( cuMemHostGetDevicePointer_v2 d p # i32 0 ) 0 d 0
}

// SAFETY: requires `bytes` bytes at both that stay until the copy is over (an
// event recorded behind it, or cuda_stream_sync), `host` page-locked, and a
// stream of the current context.
raw @ cuda_htod_async i dptr * u host i bytes i stream → i {
    : i rs ? == stream 0 ( cuda_settle ) 0
    ^ ? != rs 0 rs # i ( cuMemcpyHtoDAsync_v2 dptr host bytes stream )
}

// SAFETY: as cuda_htod_async.
raw @ cuda_dtoh_async * u host i dptr i bytes i stream → i {
    : i rs ? == stream 0 ( cuda_settle ) 0
    ^ ? != rs 0 rs # i ( cuMemcpyDtoHAsync_v2 host dptr bytes stream )
}

// SAFETY: requires 0 or a live stream.
raw @ cuda_stream_sync i stream → i { ^ # i ( cuStreamSynchronize stream ) }

// ── launch ────────────────────────────────────────────────────────
// `params` is a void** array of pointers to the argument values (built
// by gpu.nu from a Vec of i64-encoded args). 1-D grid/block for now.

// SAFETY: requires a live function of the current context, one address in
// `params` for each of its parameters (the driver copies the values before it
// returns), and arguments sound for that code, whose memory stays until the
// kernel is over.
raw @ cuda_launch i func i grid i block * u params → i {
    : i rs ( cuda_settle )
    ^ ? != rs 0 rs # i ( cuLaunchKernel func # i32 grid 1 1 # i32 block 1 1 0 0 params 0 )
}

// The same into the graph being captured in the current context, if one still
// is: -1, and nothing launched, when none is. `keep` runs first, with the capture held open: what
// the kernel uses joins the graph's own there, before the graph can end.
// SAFETY: as cuda_launch, and the memory and the module stay for as long as
// the graph does.
raw @ cuda_launch_captured i func i grid i block * u params ( @ v ) keep → i {
    ( mutex_lock g_cuda_cap )
    : i st ( cuda_ctx_stream 0 )
    : ~ i rc -1
    ? & != st 0 == st ( _cuda_capture ) {
        ( keep )
        = rc # i ( cuLaunchKernel func # i32 grid 1 1 # i32 block 1 1 0 st params 0 )
    } {}
    ( mutex_unlock g_cuda_cap )
    ^ rc
}

// CUresult code → driver error-name string (e.g. "CUDA_ERROR_INVALID_VALUE").
// SAFETY: the string is the driver's own, static, or a literal.
unsafe @ cuda_error_name i code → s {
    : ~ i namep 0
    ? | != # i ( cuGetErrorName # i32 code namep ) 0 == namep 0 { ^ `CUDA_ERROR_UNKNOWN` } {}
    ^ # s namep
}

// ── events (timing) ───────────────────────────────────────────────
// Handles are plain i64 like every other CUDA handle; 0 means the create
// failed. cuda_event_record puts them on the stream launches ride, so a
// begin/end pair brackets exactly the work between them.

// SAFETY: requires that the caller frees it once, with cuda_event_free.
raw @ cuda_event_create → i {
    : ~ i ev 0
    ? != # i ( cuEventCreate ev 0 ) 0 { ^ 0 } {}
    ^ ev
}

// SAFETY: requires a live event of the current context.
raw @ cuda_event_record i ev → i {
    : i rs ( cuda_settle )
    ^ ? != rs 0 rs # i ( cuEventRecord ev 0 )
}

// SAFETY: requires a live event.
raw @ cuda_event_sync i ev → i { ^ # i ( cuEventSynchronize ev ) }

// Milliseconds between two recorded events, as the raw 32-bit float
// pattern the driver writes — the caller widens it (bits_to_f32).
// SAFETY: requires two live events; one local written.
raw @ cuda_event_elapsed_bits i start i end → i {
    : ~ f32 ms # f32 0.0
    ? != # i ( cuEventElapsedTime ms start end ) 0 { ^ 0 } {}
    ^ & ( f32_to_bits ms ) 4294967295
}

// SAFETY: requires 0 or a live event, given up here (the driver keeps what a
// stream still needs of it).
raw @ cuda_event_free sink i ev → v { ? != ev 0 { : i32 _r ( cuEventDestroy_v2 ev ) } {} }

// ── CUDA Graphs: capture a launch sequence once, replay it as ONE call ──
// The per-node replay engine's cost on small graphs is pure launch
// overhead; a captured graph turns N launches into one cuGraphLaunch with
// the SAME kernels, argument values and order — bit-identical results,
// driver-level dispatch. The capture stream is created once and kept for
// the context; the capture is relaxed, so that work beside it, of this
// thread's or another's, cannot invalidate it. A stream belongs to one
// context, so each context has its own (CudaGs), found by the context current
// when it is asked for (every caller has bound the one it means).

// The current context's own stream for graphs (which 0), for copies to the
// device (1) or for copies from it (2) — made on first use, 0 when there is
// no context or the driver refuses one. A stream a direction is what lets
// an upload, a download and a kernel run at the same time.
// SAFETY: streams are the context's, made and kept here under the lock; a
// context goes with its row (cuda_ctx_destroy_dev).
unsafe @ cuda_ctx_stream i which → i {
    : ~ i cur 0
    ? | != # i ( cuCtxGetCurrent cur ) 0 == cur 0 { ^ 0 } {}
    : ~ CudaGs t ( locked_take [CudaGs] g_cuda_gs )
    : i at ( __cuda_row t cur )
    : ~ i found ? == which 0 ( vec_at [i] . t st at ) ? == which 1 ( vec_at [i] . t up at ) ( vec_at [i] . t dn at )
    ? == found 0 {
        : ~ i st 0
        // CU_STREAM_NON_BLOCKING: a blocking stream forms implicit
        // dependencies with the legacy default stream, and ANY legacy-stream
        // touch during a blocking-stream capture fails with
        // CUDA_ERROR_STREAM_CAPTURE_IMPLICIT (906). Non-blocking has no such
        // coupling.
        ? == # i ( cuStreamCreate st # i32 1 ) 0 {
            = found st
            ? == which 0 { ( vec_set [i] . t st at st ) } ? == which 1 { ( vec_set [i] . t up at st ) } { ( vec_set [i] . t dn at st ) }
        } {}
    } {}
    ( locked_restore [CudaGs] g_cuda_gs t )
    ^ found
}

// `ev` recorded on `stream`; work submitted to `stream` from here on waits
// for `ev` on the device (the host does not).
// SAFETY: requires a live event and a stream (0: the legacy one) of its context.
raw @ cuda_event_record_on i ev i stream → i { ^ # i ( cuEventRecord ev stream ) }

// SAFETY: requires a live event and a live stream or 0.
raw @ cuda_stream_wait i stream i ev → i { ^ # i ( cuStreamWaitEvent stream ev # i32 0 ) }

// `ev` recorded behind the current context's graphs started so far, and `st`
// made to wait for it. (While one is being captured in this context there are
// none: a capture begins once they are over, and an event recorded on its stream, or a
// wait there, would become part of it. The lock keeps one from beginning.)
// SAFETY: requires a live event and a stream of the current context.
raw @ cuda_stream_after_graphs i st i ev → i {
    : i gs ( cuda_ctx_stream 0 )
    ( mutex_lock g_cuda_cap )
    : ~ i rc 0
    ? & != gs 0 != gs ( _cuda_capture ) {
        = rc ( cuda_event_record_on ev gs )
        ? == rc 0 { = rc ( cuda_stream_wait st ev ) } {}
    } {}
    ( mutex_unlock g_cuda_cap )
    ^ rc
}

// The current context's graphs started from here on wait for `ev` on the
// device: T when they will. (While one is being captured, the host waits here.)
// SAFETY: requires a live event.
raw @ cuda_graphs_after i ev → b {
    : i gs ( cuda_ctx_stream 0 )
    ? == gs 0 { ^ F } {}
    ( mutex_lock g_cuda_cap )
    : i rc ? != gs ( _cuda_capture ) ( cuda_stream_wait gs ev ) ( cuda_event_sync ev )
    ( mutex_unlock g_cuda_cap )
    ^ == rc 0
}

// `ev` recorded behind the current context's work so far: the graphs
// started, or — none under way — the legacy stream's.
// SAFETY: requires a live event of the current context.
raw @ cuda_event_mark i ev → i {
    : ~ i cur 0
    ? | != # i ( cuCtxGetCurrent cur ) 0 == cur 0 { ^ 1 } {}
    : ~ i st 0
    ? > ( __cuda_running ) 0 {
        ( locked_update [CudaGs] g_cuda_gs \ inout CudaGs t → v {
            : ~ i k 0
            ~ < k ( vec_len [i] . t ctx ) {
                ? & == ( vec_at [i] . t ctx k ) cur != ( vec_at [i] . t run k ) 0 { = st ( vec_at [i] . t st k ) } {}
                = k + k 1
            }
        } )
    } {}
    ^ # i ( cuEventRecord ev st )
}

: i CUDA_CAPTURE_RELAXED 2  // CU_STREAM_CAPTURE_MODE_RELAXED

// Begin capturing: launches go into the graph instead of running
// (cuda_launch_captured) until cuda_graph_end. 0 = ok. One capture at a time per
// process: g_cuda_capture names the one stream launches ride, so a second
// begin while a capture is open (another device, or a nested begin) is refused
// rather than overwriting it and stranding the first capture. The check, the
// driver's begin and the publish happen under one lock, so two threads on
// two devices cannot both pass the check and both open a capture; a begin
// the driver refuses publishes nothing.
// Relaxed: whoever captures goes on making, releasing and waiting for what is no
// part of the graph (an upload, a buffer that ends). In the two stricter modes
// the driver refuses each of those calls, and the capture is lost with the first.
// (Two are refused in any mode: cuCtxSynchronize, which this layer never calls,
// and a wait for the captured stream, which has no graph under way then.)
// SAFETY: requires a cuda_graph_end from whoever got 0.
raw @ cuda_graph_begin → i {
    ( mutex_lock g_cuda_cap )
    : ~ i rc 1
    // (no graph starts in here: cuda_graph_start takes the same lock)
    ? & == ( _cuda_capture ) 0 == ( cuda_settle ) 0 {
        : i st ( cuda_ctx_stream 0 )
        ? != st 0 { = rc # i ( cuStreamBeginCapture_v2 st # i32 CUDA_CAPTURE_RELAXED ) } {}
        ? == rc 0 { ( nurl_atomic_i64_store # *u ( mem_addr g_cuda_capture ) st ) } {}
    } {}
    ( mutex_unlock g_cuda_cap )
    ^ rc
}

// End the current context's capture and instantiate an executable graph. Returns the exec
// handle (0 on failure). The interior CUgraph is destroyed after
// instantiation — the exec carries everything needed to launch.
// `took` runs first, with the capture still open (cuda_launch_captured).
// SAFETY: requires that the caller frees the handle once, with
// cuda_graph_free. An end closes the current context's own capture: without
// one, or with another context's open, nothing.
raw @ cuda_graph_end ( @ v ) took → i {
    : i st ( cuda_ctx_stream 0 )
    ( mutex_lock g_cuda_cap )
    : b open & != st 0 == st ( _cuda_capture )
    : ~ i graph 0
    : ~ i rc 1
    // (closed, failed or not, before the slot is free again)
    ? open {
        ( took )
        = rc # i ( cuStreamEndCapture st graph )
        ( nurl_atomic_i64_store # *u ( mem_addr g_cuda_capture ) 0 )
    } {}
    ( mutex_unlock g_cuda_cap )
    ? & == rc 0 != graph 0 {} { ^ 0 }
    : ~ i exec 0
    : i rc2 # i ( cuGraphInstantiateWithFlags exec graph 0 )
    : i _d # i ( cuGraphDestroy graph )
    // (uploaded to the device once, now: a large graph's every launch
    // otherwise pays for it — 0.44 ms of host time a launch for a 1000-node
    // decode step)
    ? & == rc2 0 != exec 0 {
        // (work of the graph's stream like a run of it: waited for as one)
        ? == # i ( cuGraphUpload exec st ) 0 { ( __cuda_mark_running st ) } {}
        ^ exec
    } {}
    ^ 0
}

// Launch the captured sequence and return: it runs behind the graphs
// started before it, while the host goes on. 0 = ok. Whatever this layer does
// next on the legacy stream — a copy, a launch, a free — waits for it first
// (cuda_settle); copies on the streams beside (cuda_ctx_stream 1, 2) do not.
// (The graph's stream is non-blocking: nothing orders it after work on
// the legacy stream — an upload the graph reads, whose pageable copy may
// return before its DMA lands. So that stream is drained first; with the
// device idle between replays this costs microseconds.)
// SAFETY: requires a live graph of the current context, whose memory and
// modules stay until it is over.
raw @ cuda_graph_start i exec → i {
    : i st ( cuda_ctx_stream 0 )
    : i rc0 # i ( cuStreamSynchronize 0 )
    ? == rc0 0 {} { ^ rc0 }
    // (a stream that is being captured runs nothing)
    ( mutex_lock g_cuda_cap )
    : i rc ? | == st 0 == st ( _cuda_capture ) 1 # i ( cuGraphLaunch exec st )
    ? == rc 0 { ( __cuda_mark_running st ) } {}
    ( mutex_unlock g_cuda_cap )
    ^ rc
}

// Is a graph being captured in context `ctx`? A stream is one context's: the
// one captured is its own, or another's.
@ cuda_captures i ctx → b {
    : i st ( _cuda_capture )
    ? | == st 0 == ctx 0 { ^ F } {}
    ^ ( locked_apply [CudaGs b] g_cuda_gs \ inout CudaGs t → b {
        : ~ b yes F
        : ~ i k 0
        ~ < k ( vec_len [i] . t ctx ) {
            = yes | yes & == ( vec_at [i] . t ctx k ) ctx == ( vec_at [i] . t st k ) st
            = k + k 1
        }
        ^ yes
    } )
}

// A graph was started on the graph stream `st`.
// SAFETY: requires that one was: a stream marked for nothing is waited for
// once, for nothing.
raw @ __cuda_mark_running i st → v {
    ( locked_update [CudaGs] g_cuda_gs \ inout CudaGs t → v {
        = . t started + . t started 1
        : ~ i k 0
        ~ < k ( vec_len [i] . t st ) {
            ? == ( vec_at [i] . t st k ) st {
                ? == ( vec_at [i] . t run k ) 0 { ( __cuda_running_add 1 ) } {}
                ( vec_put [i] . t run k . t started )
            } {}
            = k + k 1
        }
    } )
}

// The current context, 0 when there is none.
// SAFETY: asks the driver, which writes to a local.
unsafe @ __cuda_ctx_now → i { : ~ i cur 0 ^ ? == # i ( cuCtxGetCurrent cur ) 0 cur 0 }

// The current context's graphs started so far are over. 0 = ok.
@ cuda_settle → i {
    ? == ( __cuda_running ) 0 { ^ 0 } {}
    : i cur ( __cuda_ctx_now )
    ^ ? == cur 0 0 ( __cuda_settle_ctx cur )
}

// (The mark goes once the stream has been waited for, not before: another
// thread that settles meanwhile finds it and waits as well. One that a graph
// started since has moved on stays, and so does one whose wait failed: nobody
// can say that its graphs are over, now or when asked again.)
// SAFETY: a context is looked for among the rows, and only a row's own
// stream is waited for.
unsafe @ __cuda_settle_ctx i ctx → i {
    : ~ i st 0
    : ~ i was 0
    ( locked_update [CudaGs] g_cuda_gs \ inout CudaGs t → v {
        : ~ i k 0
        ~ < k ( vec_len [i] . t ctx ) {
            ? & == ( vec_at [i] . t ctx k ) ctx != ( vec_at [i] . t run k ) 0 {
                = st ( vec_at [i] . t st k )
                = was ( vec_at [i] . t run k )
            } {}
            = k + k 1
        }
    } )
    ? == st 0 { ^ 0 } {}
    : i rc # i ( cuStreamSynchronize st )
    ? != rc 0 { ^ rc } {}
    ( locked_update [CudaGs] g_cuda_gs \ inout CudaGs t → v {
        : ~ i k 0
        ~ < k ( vec_len [i] . t ctx ) {
            ? & == ( vec_at [i] . t ctx k ) ctx == ( vec_at [i] . t run k ) was {
                ( vec_put [i] . t run k 0 )
                ( __cuda_running_add -1 )
            } {}
            = k + k 1
        }
    } )
    ^ rc
}

// The current context's kernels are over, those of graphs and those launched
// one by one. (Not cuCtxSynchronize: a context with a capture open refuses
// it.) 0 = ok.
// SAFETY: waits, for the current context if there is one.
unsafe @ __cuda_quiet → i {
    : i rs ( cuda_settle )
    : i rc # i ( cuStreamSynchronize 0 )
    ^ ? != rs 0 rs rc
}

// Every context's (page-locked memory is every context's).
@ __cuda_quiet_all → i { ^ ( __cuda_each T ) }

// Every context's graphs (a copy from one device to another touches two).
@ __cuda_settle_all → i {
    ? == ( __cuda_running ) 0 { ^ 0 } {}
    ^ ( __cuda_each F )
}

// Each open context's graphs are over, and (`all`) its other kernels: 0. The
// context current before is so again.
// SAFETY: a context with a row is open (cuda_ctx_destroy_dev), and one that is
// not the caller's own is held open by a retain while it is waited for.
unsafe @ __cuda_each b all → i {
    : ~ i cur 0
    ? != # i ( cuCtxGetCurrent cur ) 0 { ^ 1 } {}
    : ~ i rc 0
    : ~ i k 0
    : ~ b more T
    ~ more {
        : ~ i ctx 0
        : ~ i dev -1
        ( locked_update [CudaGs] g_cuda_gs \ inout CudaGs t → v {
            ? >= k ( vec_len [i] . t ctx ) { = more F } {
                = ctx ( vec_at [i] . t ctx k )
                ? & != ctx 0 != ctx cur {
                    = dev ( vec_at [i] . t dev k )
                    : ~ i same 0
                    ? != # i ( cuDevicePrimaryCtxRetain same # i32 dev ) 0 { = rc 1 = ctx 0 = dev -1 } {}
                } {}
            }
        } )
        ? != ctx 0 {
            : i r ? != # i ( cuCtxSetCurrent ctx ) 0 1 ? all ( __cuda_quiet ) ( __cuda_settle_ctx ctx )
            ? != r 0 { = rc r } {}
            ? >= dev 0 { : i _r ( cuda_ctx_destroy_dev dev ctx ) } {}
        } {}
        = k + k 1
    }
    ? & != cur 0 != # i ( cuCtxSetCurrent cur ) 0 { = rc 1 } {}
    ^ rc
}

// Not 0, and the graph still there with all it holds needed, when nobody can say
// that its last run is over.
// SAFETY: requires 0 or a live graph of the current context, given up here.
raw @ cuda_graph_free sink i exec → i {
    ? == exec 0 { ^ 0 } {}
    : i rs ( cuda_settle )
    ? != rs 0 { ^ rs } {}
    ^ # i ( cuGraphExecDestroy exec )
}
