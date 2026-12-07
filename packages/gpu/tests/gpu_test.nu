// packages/gpu/tests/gpu_test.nu — tests for packages/gpu.
//
// Pure-CPU assertions always run (arg encoding, grid math). The on-device
// section runs a real vector-add and verifies it — but SKIPS cleanly
// (still exit 0) when no CUDA device is present, so the suite passes on a
// GPU-less CI box. Run from the package root:
//   NURL_STDLIB=<repo> ../../nurl.sh tests/gpu_test.nu /tmp/gt && /tmp/gt

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/float.nu`
$ `stdlib/std/floatbits.nu`
$ `src/gpu.nu`

& `c` @ nurl_bits_to_f32 i b → f32

: ~ i g_fail 0
// test_detmath's checksums, the same on every host.
: i DETMATH_SUM 37490245958358
: i DETMATH_DSUM 34244255515935

@ check b cond s name → v {
    ? cond { ( nurl_print `  ok  ` ) } { ( nurl_print `  FAIL ` ) = g_fail + g_fail 1 }
    ( nurl_print name ) ( nurl_print `\n` )
}

// ── pure-CPU: argument encoding round-trips ──────────────────────
unsafe @ test_args → v {
    ( nurl_print `[args]\n` )
    // f32 encoder must reproduce the IEEE-754 bit pattern of 2.5f.
    : i bits ( gpu_arg_f32 2.5 )
    : f back # f ( nurl_bits_to_f32 bits )
    ( check & > back 2.49 < back 2.51 `f32 arg round-trips 2.5` )
    // int encoders are identity.
    ( check == ( gpu_arg_i32 42 ) 42 `i32 arg is identity` )
    // grid: ceil-div.
    ( check == ( gpu_grid 1000 256 ) 4 `grid(1000,256)=4` )
    ( check == ( gpu_grid 1024 256 ) 4 `grid(1024,256)=4` )
    ( check == ( gpu_grid 1025 256 ) 5 `grid(1025,256)=5` )
    // gpu_open's choice: a device with NVRTC is CUDA; a device without it
    // (a driver-only host) is the CPU backend unless NURL_GPU=cuda insists;
    // no device is the CPU backend whatever is asked.
    ( check == ( gpu_pick_backend T T F ) 0 `device + NVRTC: CUDA` )
    ( check == ( gpu_pick_backend T F F ) 1 `device, no NVRTC: CPU backend` )
    ( check == ( gpu_pick_backend T F T ) 0 `device, no NVRTC, NURL_GPU=cuda: CUDA` )
    ( check == ( gpu_pick_backend F T T ) 1 `no device: CPU backend` )
}

// ── on-device: real vector add ───────────────────────────────────
unsafe @ test_device → v {
    ( nurl_print `[device]\n` )
    : i count ( gpu_device_count )
    ? <= count 0 {
        ( nurl_print `  skip (no CUDA device)\n` )
        ^ {}
    } {}

    : Gpu g ( gpu_open 0 )
    ? ! ( gpu_ok g ) { ( check F `open device 0` ) ^ {} } {}

    : i n 4096
    : GpuKernel k ( gpu_compile g `extern "C" __global__ void vadd(const float* a, const float* b, float* c, int n){ int i=blockIdx.x*blockDim.x+threadIdx.x; if(i<n) c[i]=a[i]+b[i]; }` `vadd` )
    ? ! ( gpu_kernel_ok k ) { ( check F `compile vadd` ) ^ {} } {}

    : i bytes * n 4
    : GpuHost ha ( gpu_host_alloc bytes )
    : GpuHost hb ( gpu_host_alloc bytes )
    : GpuHost hc ( gpu_host_alloc bytes )
    : ~ i i 0
    ~ < i n { ( gpu_host_set_f32 ha i # f i ) ( gpu_host_set_f32 hb i # f * 10 i ) = i + i 1 }

    : GpuBuffer da ( gpu_alloc g bytes )
    : GpuBuffer db ( gpu_alloc g bytes )
    : GpuBuffer dc ( gpu_alloc g bytes )
    ( gpu_upload da ( gpu_host_ptr ha ) )
    ( gpu_upload db ( gpu_host_ptr hb ) )

    : ( Vec i ) args ( vec_new [i] )
    ( vec_push [i] args ( gpu_arg_buffer da ) )
    ( vec_push [i] args ( gpu_arg_buffer db ) )
    ( vec_push [i] args ( gpu_arg_buffer dc ) )
    ( vec_push [i] args ( gpu_arg_i32 n ) )
    ( gpu_launch k ( gpu_grid n 256 ) 256 args )
    ( gpu_sync g )
    ( gpu_download ( gpu_host_ptr hc ) dc )

    : ~ i bad 0
    : ~ i j 0
    ~ < j n {
        : ~ f d - ( gpu_host_get_f32 hc j ) # f * 11 j
        ? < d 0.0 { = d - 0.0 d } {}
        ? > d 0.001 { = bad + bad 1 } {}
        = j + j 1
    }
    ( check == bad 0 `vadd 4096 elems == 11*i` )
}

// ── two devices in one process ───────────────────────────────────
//
// Every call made through a handle binds that handle's context: an upload,
// a download, an allocation, a compile and a launch for device B are B's
// whichever device the thread touched last. Without that, a download of a
// device-B buffer while device A is current answers success with stale
// bytes (measured: rc 0, wrong data). And a device-to-device copy across
// the two goes peer to peer, ordered after both devices' earlier work.
// CUDA with two or more devices only. `unsafe`: it hands gpu_upload and
// gpu_download host memory as the raw pointer gpu_host_ptr gives, as the
// other tests of this raw layer do. There is no safe form of the layer to
// test it through; gpukit is the safe one, and its tests/multidev.nu checks
// the same through it.
unsafe @ test_two_devices → v {
    ( nurl_print `[two devices]\n` )
    ? < ( gpu_device_count ) 2 { ( nurl_print `  skip (fewer than two CUDA devices)\n` ) ^ {} } {}
    : Gpu g0 ( gpu_open 0 )
    : Gpu g1 ( gpu_open 1 )
    ? & ( gpu_ok g0 ) ( gpu_ok g1 ) {} { ( check F `open devices 0 and 1` ) ^ {} }
    ? ( gpu_is_cpu ) { ( nurl_print `  skip (CPU backend)\n` ) ^ {} } {}
    : s src `extern "C" __global__ void axpb(float* x, float a, float b, int n){ int i=blockIdx.x*blockDim.x+threadIdx.x; if(i<n) x[i]=a*x[i]+b; }`
    // compiled on each, alternately touching the other
    : GpuKernel k1 ( gpu_compile g1 src `axpb` )
    : GpuKernel k0 ( gpu_compile g0 src `axpb` )
    ( check & ( gpu_kernel_ok k0 ) ( gpu_kernel_ok k1 ) `compile one kernel on each device` )
    : i n 65536
    : i bytes * n 4
    : GpuHost h ( gpu_host_alloc bytes )
    : ~ i j 0
    ~ < j n { ( gpu_host_set_f32 h j # f % j 1000 ) = j + j 1 }
    // device 1's buffer allocated and filled while device 0 was bound last
    : GpuBuffer d0 ( gpu_alloc g0 bytes )
    : GpuBuffer d1 ( gpu_alloc g1 bytes )
    : i _s0 ( gpu_sync g0 )
    ( check == ( gpu_upload d1 ( gpu_host_ptr h ) ) 0 `upload to device 1 with device 0 bound last` )
    : i _s1 ( gpu_sync g0 )
    : GpuHost back ( gpu_host_alloc bytes )
    ( check == ( gpu_download ( gpu_host_ptr back ) d1 ) 0 `download from device 1 with device 0 bound last` )
    : ~ i bad 0
    = j 0
    ~ < j n { ? != ( gpu_host_get_f32 back j ) # f % j 1000 { = bad + bad 1 } {} = j + j 1 }
    ( check == bad 0 `device 1 holds exactly what was uploaded` )
    // a launch on each: x ← 2x + 1 on device 1, then the copy to device 0,
    // then x ← 3x on device 0 — each step ordered after the one before
    : ( Vec i ) a1 ( vec_new [i] )
    ( vec_push [i] a1 ( gpu_arg_buffer d1 ) ) ( vec_push [i] a1 ( gpu_arg_f32 2.0 ) ) ( vec_push [i] a1 ( gpu_arg_f32 1.0 ) ) ( vec_push [i] a1 ( gpu_arg_i32 n ) )
    : i _s2 ( gpu_sync g0 )
    ( check == ( gpu_launch k1 ( gpu_grid n 256 ) 256 a1 ) 0 `launch on device 1 with device 0 bound last` )
    ( check == ( gpu_dtod d0 d1 ) 0 `peer copy device 1 → device 0` )
    : ( Vec i ) a0 ( vec_new [i] )
    ( vec_push [i] a0 ( gpu_arg_buffer d0 ) ) ( vec_push [i] a0 ( gpu_arg_f32 3.0 ) ) ( vec_push [i] a0 ( gpu_arg_f32 0.0 ) ) ( vec_push [i] a0 ( gpu_arg_i32 n ) )
    ( check == ( gpu_launch k0 ( gpu_grid n 256 ) 256 a0 ) 0 `launch on device 0` )
    ( check == ( gpu_download ( gpu_host_ptr back ) d0 ) 0 `download from device 0` )
    = bad 0
    = j 0
    ~ < j n { ? != ( gpu_host_get_f32 back j ) * 3.0 + * 2.0 # f % j 1000 1.0 { = bad + bad 1 } {} = j + j 1 }
    ( check == bad 0 `x = 3(2x + 1): device 1's launch, the peer copy and device 0's launch ran in order` )
    // a graph captured on each device's own stream
    ( check ( gpu_graph_begin g1 ) `begin a capture on device 1` )
    : i _l ( gpu_launch k1 ( gpu_grid n 256 ) 256 a1 )
    : GpuGraph gr ( gpu_graph_end g1 )
    ( check ( gpu_graph_ok gr ) `capture a graph on device 1` )
    ( check == ( gpu_graph_launch g1 gr ) 0 `replay it` )
    ( check == ( gpu_download ( gpu_host_ptr back ) d1 ) 0 `download device 1` )
    = bad 0
    = j 0
    ~ < j n { : f x # f % j 1000 ? != ( gpu_host_get_f32 back j ) + * 2.0 + * 2.0 x 1.0 1.0 { = bad + bad 1 } {} = j + j 1 }
    ( check == bad 0 `the graph ran on device 1 (x = 2(2x + 1) + 1)` )
}

// ── cooperative kernels: __shared__ + __syncthreads() ────────────
//
// A block reduction. It is not a kernel that merely HAPPENS to use shared
// memory — it cannot produce the right answer without the barrier: thread 0
// reads what thread 128 wrote.
//
// On the CPU backend this did not compile at all until the launcher learned to
// run a block's threads as fibers: `__shared__` and `__syncthreads()` were
// simply not defined, so the host compile failed and the kernel came back
// unusable. The package's promise is that the SAME CUDA-C runs on both
// backends, and for any cooperative kernel — which is most real CUDA — it was
// not true. This test is what holds it true.
//
// Runs on whichever backend gpu_open picks, so the suite is run twice.
unsafe @ test_coop → v {
    ( nurl_print `[cooperative]\n` )
    : Gpu g ( gpu_open ( gpu_best_device ) )
    ? ! ( gpu_ok g ) { ( check F `open a device (any backend)` ) ^ {} } {}

    : GpuKernel k ( gpu_compile g `extern "C" __global__ void blocksum(const float* x, float* out, int n){
        __shared__ float s[256];
        int t = threadIdx.x;
        int i = blockIdx.x*blockDim.x + t;
        s[t] = (i < n) ? x[i] : 0.f;
        __syncthreads();
        for (int off = blockDim.x >> 1; off > 0; off >>= 1) {
            if (t < off) s[t] += s[t + off];
            __syncthreads();
        }
        if (t == 0) out[blockIdx.x] = s[0];
    }` `blocksum` )
    ? ! ( gpu_kernel_ok k ) { ( check F `compile a kernel with __shared__ and __syncthreads()` ) ^ {} } {}

    : i n 4096
    : i nb / n 256
    : GpuHost hx ( gpu_host_alloc * n 4 )
    : GpuHost ho ( gpu_host_alloc * nb 4 )
    : ~ i i 0
    ~ < i n { ( gpu_host_set_f32 hx i # f i ) = i + i 1 }
    : GpuBuffer dx ( gpu_alloc g * n 4 )
    : GpuBuffer dout ( gpu_alloc g * nb 4 )
    ( gpu_upload dx ( gpu_host_ptr hx ) )

    : ( Vec i ) args ( vec_new [i] )
    ( vec_push [i] args ( gpu_arg_buffer dx ) )
    ( vec_push [i] args ( gpu_arg_buffer dout ) )
    ( vec_push [i] args ( gpu_arg_i32 n ) )
    ( gpu_launch k nb 256 args )
    ( gpu_sync g )
    ( gpu_download ( gpu_host_ptr ho ) dout )

    // block b sums i = 256b … 256b+255 → 256*(256b) + (0+…+255)
    : ~ i bad 0
    : ~ i b 0
    ~ < b nb {
        : f want + * 256.0 # f * 256 b 32640.0
        : ~ f d - ( gpu_host_get_f32 ho b ) want
        ? < d 0.0 { = d - 0.0 d } {}
        ? > d 0.5 { = bad + bad 1 } {}
        = b + b 1
    }
    ( check == bad 0 `a shared-memory block reduction sums every block correctly (16 blocks x 256 threads)` )

    // A second cooperative kernel, then the first again, on the same host
    // threads. On the CPU backend each kernel is a shared object of its
    // own with its own fiber state, so a thread the first one made a fiber
    // (Windows: ConvertThreadToFiber) is already one when the second runs.
    : GpuKernel k2 ( gpu_compile g `extern "C" __global__ void blockmax(const float* x, float* out, int n){
        __shared__ float s[256];
        int t = threadIdx.x;
        int i = blockIdx.x*blockDim.x + t;
        s[t] = (i < n) ? x[i] : -1.f;
        __syncthreads();
        for (int off = blockDim.x >> 1; off > 0; off >>= 1) {
            if (t < off && s[t + off] > s[t]) s[t] = s[t + off];
            __syncthreads();
        }
        if (t == 0) out[blockIdx.x] = s[0];
    }` `blockmax` )
    ? ! ( gpu_kernel_ok k2 ) { ( check F `compile a second cooperative kernel` ) ^ {} } {}
    : GpuBuffer dmax ( gpu_alloc g * nb 4 )
    : ( Vec i ) args2 ( vec_new [i] )
    ( vec_push [i] args2 ( gpu_arg_buffer dx ) )
    ( vec_push [i] args2 ( gpu_arg_buffer dmax ) )
    ( vec_push [i] args2 ( gpu_arg_i32 n ) )
    ( gpu_launch k2 nb 256 args2 )
    ( gpu_launch k nb 256 args )
    ( gpu_sync g )
    : GpuHost hm ( gpu_host_alloc * nb 4 )
    ( gpu_download ( gpu_host_ptr hm ) dmax )
    ( gpu_download ( gpu_host_ptr ho ) dout )
    : ~ i bad2 0
    = b 0
    ~ < b nb {
        : f want_max # f + * 256 b 255
        : f want_sum + * 256.0 # f * 256 b 32640.0
        : ~ f d - ( gpu_host_get_f32 ho b ) want_sum
        ? < d 0.0 { = d - 0.0 d } {}
        ? | > d 0.5 != ( gpu_host_get_f32 hm b ) want_max { = bad2 + bad2 1 } {}
        = b + b 1
    }
    ( check == bad2 0 `two cooperative kernels take turns on the same host threads (max, then sum again)` )
}

// ── gpu_upload_batch: many tensors, one streamed pass ────────────
//
// The packing has three boundaries to get right: a tensor that starts
// mid-chunk and ends in the next (the 70 MB one crosses the 64 MB chunk),
// a run of small tensors sharing one chunk, and the partial chunk at the
// end. Each buffer gets its own pattern (value = index*7 + tensor id) so a
// byte landing in the wrong buffer or at the wrong offset is caught by the
// spot checks at both ends and the middle of every tensor.
unsafe @ test_batch → v {
    ( nurl_print `[upload_batch]\n` )
    : Gpu g ( gpu_open ( gpu_best_device ) )
    ? ! ( gpu_ok g ) { ( check F `open a device (any backend)` ) ^ {} } {}
    : ( Vec i ) sizes ( vec_new [i] )
    ( vec_push [i] sizes 73400320 )  // 70 MB: crosses a chunk boundary
    ( vec_push [i] sizes 4 )  // one float
    ( vec_push [i] sizes 5120 )
    ( vec_push [i] sizes 3276800 )  // a 1280x640 f32 matrix
    ( vec_push [i] sizes 3276800 )
    ( vec_push [i] sizes 13107200 )  // fc1-sized
    ( vec_push [i] sizes 1024 )
    : i nt ( vec_len [i] sizes )
    : ( Vec GpuCopy ) items ( vec_new [GpuCopy] )
    // the host spans and device buffers the copies point into: kept here,
    // released with these Vecs
    : ( Vec GpuHost ) hosts ( vec_new [GpuHost] )
    : ( Vec GpuBuffer ) devs ( vec_new [GpuBuffer] )
    : ~ i t 0
    : ~ b alloc_ok T
    ~ < t nt {
        : ~ i bytes 0
        ?? ( vec_get [i] sizes t ) { T x → { = bytes x } F → {} }
        : GpuHost h ( gpu_host_alloc bytes )
        : i nf / bytes 4
        : ~ i j 0
        // (index masked to 20 bits: the pattern must stay exact in an f32)
        ~ < j nf { ( gpu_host_set_f32 h j # f + * & j 1048575 7 t ) = j + j 1 }
        : GpuBuffer d ( gpu_alloc g bytes )
        ? == . d dptr 0 { = alloc_ok F } {}
        ( vec_push [GpuCopy] items @ GpuCopy { . d dptr # i ( gpu_host_ptr h ) bytes } )
        ( vec_push [GpuHost] hosts h )
        ( vec_push [GpuBuffer] devs d )
        = t + t 1
    }
    ( check alloc_ok `allocate 7 device buffers (94 MB)` )
    : i rc ( gpu_upload_batch g items )
    ( check == rc 0 `gpu_upload_batch returns 0` )
    : ~ i bad 0
    = t 0
    ~ < t nt {
        ?? ( vec_get [GpuCopy] items t ) {
            T c → {
                : GpuHost back ( gpu_host_alloc . c bytes )
                ( gpu_download ( gpu_host_ptr back ) ( gpu_buffer_view g . c dptr . c bytes ) )
                : i nf / . c bytes 4
                // first, middle, last — and every 1013th element in between
                : ~ i j 0
                ~ < j nf {
                    : f want # f + * & j 1048575 7 t
                    : ~ f d - ( gpu_host_get_f32 back j ) want
                    ? < d 0.0 { = d - 0.0 d } {}
                    ? > d 0.001 { = bad + bad 1 } {}
                    = j ? == j - nf 1 nf ? >= + j 1013 - nf 1 - nf 1 + j 1013
                }
            }
            F → {}
        }
        = t + t 1
    }
    ( check == bad 0 `every tensor lands whole, in its own buffer, at offset 0 (7 tensors, chunk-crossing 70 MB one included)` )
}

// ── nothing is released by hand ───────────────────────────────────
//
// Device memory, kernels, timers, graphs and host buffers go with their
// last owner, wherever that owner is: a local, a struct field, a Vec
// element. A device that gets back every byte a scope allocated proves
// the drops ran; a context outliving its Gpu (the buffer still holds it)
// proves the order does not matter. CUDA only — the CPU backend's
// "device memory" is host RAM, which nothing here can see exactly.
: Held { GpuBuffer buf GpuKernel k GpuTimer t }

// unsafe: compiles one fixed no-op kernel.
unsafe @ __rel_round Gpu g i mb → i {
    : GpuBuffer a ( gpu_alloc g * mb 1048576 )
    : ( Vec GpuBuffer ) keep ( vec_new [GpuBuffer] )
    ( vec_push [GpuBuffer] keep ( gpu_alloc g * mb 1048576 ) )
    ( vec_push [GpuBuffer] keep ( mem_dup a ) )  // a second owner of `a`
    : Held h @ Held { ( gpu_alloc g * mb 1048576 ) ( gpu_compile g `extern "C" __global__ void nop(int n){}` `nop` ) ( gpu_timer_new g ) }
    : GpuHost hb ( gpu_host_alloc 4096 )
    ( gpu_host_set_i32 hb 0 7 )
    ^ + ( gpu_host_get_i32 hb 0 ) ? & & != . a dptr 0 != . . h buf dptr 0 ( gpu_kernel_ok . h k ) 0 1
}

// A buffer that outlives the Gpu it came from: the context stays for it.
@ __rel_orphan i mb → GpuBuffer {
    : Gpu g ( gpu_open ( gpu_best_device ) )
    ^ ( gpu_alloc g * mb 1048576 )
}

unsafe @ test_release → v {
    ( nurl_print `[release]\n` )
    : Gpu g ( gpu_open ( gpu_best_device ) )
    ? ! ( gpu_ok g ) { ( check F `open a device (any backend)` ) ^ {} } {}
    ? ( gpu_is_cpu ) { ( nurl_print `  skip (not CUDA)\n` ) ^ {} } {}
    : i mb 256
    : i free0 ( gpu_mem_free g )
    : ~ i r 0
    : ~ i bad 0
    ~ < r 20 {
        ? != ( __rel_round g mb ) 7 { = bad + bad 1 } {}
        = r + r 1
    }
    : i free1 ( gpu_mem_free g )
    ( check == bad 0 `20 rounds of 768 MB in locals, a Vec and a struct ran` )
    // 20 rounds x 768 MB never freed by hand would be 15 GB gone
    ( check < - free0 free1 * 64 1048576 `device memory came back without a free (within 64 MB)` )
    : GpuBuffer o ( __rel_orphan mb )
    ( check != . o dptr 0 `a buffer outlives its Gpu` )
    : GpuHost ho ( gpu_host_alloc * mb 1048576 )
    ( check == ( gpu_upload o ( gpu_host_ptr ho ) ) 0 `…and its context is still there to upload into` )
}

// ── the CPU backend's float transcendentals: the same bits everywhere ──
//
// A kernel's expf / logf / powf / sinf / cosf / tanhf / erff / log1pf are
// cpu_detmath's (agora #548), computed with IEEE + - * / alone. The host's
// libm gave other bits on Linux, Windows and macOS. A checksum of each one's
// bits over 4096 inputs, sin and cos of large arguments too, is pinned: the
// same number on every host the suite runs on.
unsafe @ test_detmath → v {
    ( nurl_print `[detmath]\n` )
    : Gpu g ( gpu_open ( gpu_best_device ) )
    ? ! ( gpu_ok g ) { ( check F `open a device (any backend)` ) ^ {} } {}
    ? ! ( gpu_is_cpu ) { ( nurl_print `  skip (CUDA: NVRTC's own functions)\n` ) ^ {} } {}
    : i n 4096
    : GpuKernel k ( gpu_compile g `extern "C" __global__ void detmath(unsigned int* o, int n){
    int i = blockIdx.x*blockDim.x + threadIdx.x;
    if (i >= n) return;
    float x = (float)(i - n/2) * 0.01373f;
    float big = (float)i * 977.13f;
    float v[10] = { expf(x*0.08f), logf(fabsf(x) + 0.5f), log1pf(fabsf(x)), tanhf(x*0.3f), erff(x*0.1f),
                    sinf(x), cosf(x), sinf(big*1000.0f), powf(fabsf(x) + 0.01f, x*0.05f), cosf(big) };
    for (int k = 0; k < 10; k++) { unsigned int u; memcpy(&u, &v[k], 4); o[i*10 + k] = u; }
}` `detmath` )
    ? ! ( gpu_kernel_ok k ) { ( check F `compile detmath` ) ^ {} } {}
    : i words * n 10
    : GpuBuffer d ( gpu_alloc g * words 4 )
    : GpuHost h ( gpu_host_alloc * words 4 )
    : ( Vec i ) args ( vec_new [i] )
    ( vec_push [i] args ( gpu_arg_buffer d ) )
    ( vec_push [i] args ( gpu_arg_i32 n ) )
    ( gpu_launch k ( gpu_grid n 256 ) 256 args )
    ( gpu_sync g )
    ( gpu_download ( gpu_host_ptr h ) d )
    : ~ i sum 0
    : ~ i j 0
    ~ < j words {
        = sum & + * sum 31 & ( gpu_host_get_i32 h j ) 4294967295 140737488355327
        = j + j 1
    }
    ( nurl_print `  checksum ` ) ( nurl_print ( nurl_str_int sum ) ) ( nurl_print `\n` )
    ( check == sum DETMATH_SUM `the float transcendentals' bits are the pinned ones` )

    // The double ones (AGORA-568): stdlib/nurl_detmath.h, the same code
    // the runtime's float_exp / float_log run. Each result's two words go
    // into a second pinned checksum, and exp and log must equal
    // float_exp / float_log bit for bit: the kernel's copy of the header
    // and the runtime's are one function.
    : GpuKernel kd ( gpu_compile g `extern "C" __global__ void detmathd(unsigned int* o, int n){
    int i = blockIdx.x*blockDim.x + threadIdx.x;
    if (i >= n) return;
    double x = (double)(i - n/2) * 0.01373;
    double big = (double)i * 977.13;
    double v[12] = { exp(x*0.4), log(fabs(x) + 0.001), log1p(fabs(x)), expm1(x*0.1), tanh(x*0.3), erf(x*0.1),
                     erfc(x*0.1), sin(x), cos(x), sin(big*1.0e9), cos(big), pow(fabs(x) + 0.01, x*0.2) };
    for (int k = 0; k < 12; k++) { unsigned int u[2]; memcpy(u, &v[k], 8); o[(i*12 + k)*2] = u[0]; o[(i*12 + k)*2 + 1] = u[1]; }
}` `detmathd` )
    ? ! ( gpu_kernel_ok kd ) { ( check F `compile detmathd` ) ^ {} } {}
    : i dwords * n 24
    : GpuBuffer dd ( gpu_alloc g * dwords 4 )
    : GpuHost hd ( gpu_host_alloc * dwords 4 )
    : ( Vec i ) dargs ( vec_new [i] )
    ( vec_push [i] dargs ( gpu_arg_buffer dd ) )
    ( vec_push [i] dargs ( gpu_arg_i32 n ) )
    ( gpu_launch kd ( gpu_grid n 256 ) 256 dargs )
    ( gpu_sync g )
    ( gpu_download ( gpu_host_ptr hd ) dd )
    : ~ i dsum 0
    = j 0
    ~ < j dwords {
        = dsum & + * dsum 31 & ( gpu_host_get_i32 hd j ) 4294967295 140737488355327
        = j + j 1
    }
    ( nurl_print `  double checksum ` ) ( nurl_print ( nurl_str_int dsum ) ) ( nurl_print `\n` )
    ( check == dsum DETMATH_DSUM `the double transcendentals' bits are the pinned ones` )
    : ~ i same 0
    : ~ i q 0
    ~ < q n {
        : f x * # f - q / n 2 0.01373
        : i eb ( f64_to_bits ( float_exp * x 0.4 ) )
        : i lb ( f64_to_bits ( float_log + ( float_abs x ) 0.001 ) )
        : i base * q 24
        : b e_ok & == & eb 4294967295 & ( gpu_host_get_i32 hd base ) 4294967295 == & >> eb 32 4294967295 & ( gpu_host_get_i32 hd + base 1 ) 4294967295
        : b l_ok & == & lb 4294967295 & ( gpu_host_get_i32 hd + base 2 ) 4294967295 == & >> lb 32 4294967295 & ( gpu_host_get_i32 hd + base 3 ) 4294967295
        ? & e_ok l_ok { = same + same 1 } {}
        = q + q 1
    }
    ( check == same n `a kernel's double exp and log equal float_exp / float_log bit for bit` )
}

@ main → i {
    ( test_args )
    ( test_device )
    ( test_two_devices )
    ( test_coop )
    ( test_detmath )
    ( test_batch )
    ( test_release )
    ? == g_fail 0 { ( nurl_print `\nALL PASS\n` ) ^ 0 }
    { ( nurl_print `\n` ) ( nurl_print ( nurl_str_int g_fail ) ) ( nurl_print ` FAILED\n` ) ^ 1 }
}
