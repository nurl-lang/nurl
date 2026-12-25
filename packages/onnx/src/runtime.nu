// packages/onnx/src/runtime.nu — the graph executor.
//
// Walks the ONNX graph in node order (ONNX guarantees topological order),
// keeping every intermediate tensor resident on the GPU. Initializers and
// the input are uploaded once; each node dispatches to a gpukit dev-layer
// kernel (gkd_* — the SAME dtype-generic kernel library the tensor
// package's DTensor uses; onnx carries no kernel sources of its own); the
// named output is downloaded at the end. A value map (name → device
// tensor) threads activations between nodes. Kernels compile lazily and
// are cached by gpukit (in-process by name, on disk by source hash), and
// launches chain on the stream with ONE device sync at the end of the walk.
//
// Tensors are N-D (shape vector); the dense path reads dims 0,1 as M,K and
// the conv path reads NCHW from dims 1,2,3 (batch N is assumed 1).
//
// Memory: an Engine is a handle on its state in a `Locked` — every copy
// is the same engine, one run at a time, and its last owner releases the
// value map and the device. Every device tensor owns its block (a gpukit
// GkBuf, handed back to the kit's pool by its last owner): rt_reset lets
// a run's blocks go early, and a tensor a caller still holds keeps its own.
// Nothing is freed by hand (rt_close is an optional early release). The
// graph a run is given is BORROWED for the run; the caller keeps it.

$ `stdlib/core/vec.nu`
$ `stdlib/core/mem.nu`
$ `stdlib/core/string.nu`
$ `deps/gpu/src/gpu.nu`
$ `deps/gpukit/src/devops.nu`
$ `model.nu`
$ `stdlib/std/hashmap.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/floatbits.nu`

// A tensor of a run: name, device buffer, shape, element count. The
// buffer owns its block (or shares one with the tensor it aliases, for a
// Reshape or a Split), so an RTensor stays readable after the run that
// made it — rt_download of an old one reads what that run computed. A
// host-int tensor (`hosti`, see below) has no device buffer: its values
// are its `shape`.
: RTensor { String name GkBuf buf ( Vec i ) shape i nelem b hosti }

// The engine's state: the kit (its device), the value map of the current
// run, and copies of the three graph names it needs after the run. The
// graph itself stays the CALLER's: a run borrows it, and the engine
// holds no part of it — what lets a caller run the same graph again, on
// this engine or another.
: EngineImpl {
    GpuKit kit
    ( Vec RTensor ) vals
    ( HashMap String i ) named  // name → the first of `vals` with it (every node looks its inputs up)
    // The device copies of the initializers of graph `inits_gid` (0: none),
    // kept from run to run: a video's every frame runs the same graph, and
    // uploading its weights again was half of each run (46 MB a frame for
    // YOLOE-v8s-seg, agora #526). A run of another graph lets them go before
    // it uploads its own, so no two sets are on the device at once.
    ( Vec RTensor ) inits
    i inits_gid
    String input_name
    String output_name
    String output1_name
    b ok
}

// An Engine is a handle on its state in a Locked (stdlib/std/thread.nu):
// every copy is the same engine, a run takes the state for its length
// (another thread's run waits), and the last owner releases it. `kit` is
// another owner of the state's kit, for what reads it without a run.
: Engine { ( Locked EngineImpl ) l GpuKit kit }

// The device buffers of an RTensor, for the gkd_* kernels. Everything on
// the value map is f32 except the token input and ArgMax outputs, which
// are allocated as i64; an index read of anything else is no buffer (the
// kernel refuses it) rather than f32 memory read as i64.
// Each is another owner of the block, so it outlives the RTensor it came from.
@ __rt_fbuf RTensor t → GkBuf { ^ ( gk_buf_view . t buf 0 ( gk_buf_len . t buf ) ) }

@ __rt_ibuf RTensor t → GkBuf {
    ? == ( gk_buf_dtype . t buf ) GK_I64 { ^ ( gk_buf_view . t buf 0 ( gk_buf_len . t buf ) ) } {}
    ^ ( gk_buf_none GK_I64 )
}

@ _rt_none → RTensor { ^ @ RTensor { ( string_new ) ( gk_buf_none GK_F32 ) ( vec_new [i] ) 0 F } }

@ __rt_op_fail s op → v {
    ( nurl_eprint `[onnx] kernel failed: ` )
    ( nurl_eprint op )
    ( nurl_eprint `\n` )
}

@ streq2 s a s b → b { ^ != ( nurl_str_eq a b ) 0 }

@ ceil_div i a i b → i { ^ / + a - b 1 b }

// ── initializer metadata (int64 shape/size tensors stay host-side) ──
// Read out of the run's graph, which the caller lends for the run.

// The named initializer's k-th value, read in place out of its host
// bytes — never a copy of the tensor: these run once per element in the
// shape-arithmetic loops, and an initializer can be a weight block
// hundreds of megabytes long. 0 when the initializer, or the value, is
// not there.
@ __init_i64 OGraph g s name i k → i {  // k-th value of an INT64 init
    : i idx ( graph_find_init g name )
    ? < idx 0 { ^ 0 } {}
    ?? ( vec_get [OTensor] . g inits idx ) {
        T t → {
            : ( Slice u ) b ( slice_from_vec [u] . t host )
            ? | < k 0 > * + k 1 8 ( slice_len [u] b ) { ^ 0 } {}
            ^ ( slice_u64_le b * k 8 )
        }
        F _ → { ^ 0 }
    }
}

@ __init_i64_len OGraph g s name → i {
    : i idx ( graph_find_init g name )
    ? < idx 0 { ^ 0 } {}
    ?? ( vec_get [OTensor] . g inits idx ) { T t → { ^ . t nelem } F _ → { ^ 0 } }
}

@ __init_f32 OGraph g s name i k → f {  // k-th value of a FLOAT init
    : i idx ( graph_find_init g name )
    ? < idx 0 { ^ 0.0 } {}
    ?? ( vec_get [OTensor] . g inits idx ) {
        T t → {
            : ( Slice u ) b ( slice_from_vec [u] . t host )
            ? | < k 0 > * + k 1 4 ( slice_len [u] b ) { ^ 0.0 } {}
            ^ # f ( bits_to_f32 ( slice_u32_le b * k 4 ) )
        }
        F _ → { ^ 0.0 }
    }
}

@ __prod ( Vec i ) v → i {
    : ~ i p 1
    : ~ i k 0
    ~ < k ( vec_len [i] v ) { ?? ( vec_get [i] v k ) { T d → = p * p d F _ → {} } = k + k 1 }
    ^ p
}

@ __dim_at ( Vec i ) v i ax → i { ?? ( vec_get [i] v ax ) { T d → ^ d F _ → ^ 1 } }

@ rt_dim RTensor t i ax → i { ^ ( __dim_at . t shape ax ) }

// Open a device. Kernels compile lazily on first use (gpukit caches them
// in-process by name and on disk by source hash and architecture).
@ rt_open i ordinal → Engine {
    : GpuKit kit ( gk_open ordinal )
    : b ok ( gk_ok kit )
    : GpuKit k2 ( GpuKit_share kit )
    ^ @ Engine { ( locked_new [EngineImpl] @ EngineImpl { kit ( vec_new [RTensor] ) ( map_new [String i] ) ( vec_new [RTensor] ) 0
            ( string_new ) ( string_new ) ( string_new ) ok } ) k2 }
}

// The run's tensors go, and their names with them.
@ __rt_forget inout EngineImpl e → v {
    ( vec_clear [RTensor] . e vals )
    = . e named ( map_new [String i] )
}

// One more tensor in the value map, found by its name when it is the first of
// that name.
@ __rt_add inout EngineImpl e sink RTensor t → v {
    ? < ( rt_find e ( string_data . t name ) ) 0 {
        : ?i _old ( map_set [String i] . e named ( string_clone . t name ) ( vec_len [RTensor] . e vals )
        \ String x → i { ^ ( hash_string ( string_data x ) ) } \ String a String b → b { ^ ( string_eq a b ) } )
    } {}
    ( vec_push [RTensor] . e vals t )
}

// Start a run of the caller's graph: the last run's tensors go, and the
// graph's names are copied (see EngineImpl). The graph stays the caller's.
@ _rt_set_graph inout EngineImpl e OGraph g → v {
    ( __rt_forget e )
    = . e input_name ( string_from ( string_data . g input_name ) )
    = . e output_name ( string_from ( string_data . g output_name ) )
    = . e output1_name ( string_from ( string_data . g output1_name ) )
}

// Let the previous run's tensors go — their device blocks return to the
// kit's pool, unless a caller still holds one. Lets one Engine serve many
// forward passes (e.g. one text prompt per call) without holding the last
// pass's weights + activations.
@ rt_reset Engine h → v {
    : ~ EngineImpl e ( locked_take [EngineImpl] . h l )
    ( __rt_forget e )
    ( vec_clear [RTensor] . e inits )
    = . e inits_gid 0
    ( locked_restore [EngineImpl] . h l e )
}

@ rt_ok Engine h → b {
    : ~ EngineImpl e ( locked_take [EngineImpl] . h l )
    : b ok . e ok
    ( locked_restore [EngineImpl] . h l e )
    ^ ok
}

@ rt_name Engine h → s { ^ ( gk_device_name . h kit ) }

// Register a device tensor under `name` with an explicit shape vector.
// Its buffer is exactly the shape's elements: a view of the front of
// `buf` when that is longer (a Reshape to fewer elements), no buffer at
// all when it is shorter.
@ rt_put inout EngineImpl e s name GkBuf buf sink ( Vec i ) shape → v {
    : i n ( __prod shape )
    : GkBuf b ? == ( gk_buf_len buf ) n { buf } { ( gk_buf_view buf 0 n ) }
    ( __rt_add e @ RTensor { ( string_from name ) b shape n F } )
}

@ __shape2 i a i b → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v a ) ( vec_push [i] v b ) ^ v }

@ __shape4 i a i b i c i d → ( Vec i ) {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v a ) ( vec_push [i] v b ) ( vec_push [i] v c ) ( vec_push [i] v d ) ^ v
}

@ rt_find EngineImpl e s name → i {
    ^ ?? ( map_get_with [String i s] . e named name \ s x → i { ^ ( hash_string x ) } \ String a s x → b { ^ ( eq_string ( string_data a ) x ) } ) {
        T k → k
        F _ → -1
    }
}

@ rt_at EngineImpl e i idx → RTensor {
    ?? ( vec_get [RTensor] . e vals idx ) { T t → ^ t F _ → ^ ( _rt_none ) }
}

// A tensor of its own: the same device block (a counted share), its own
// name and shape — what a caller keeps after the engine goes back into its
// Locked, where the next run replaces the value map (rt_at is a view of it).
@ rt_own RTensor t → RTensor {
    ^ @ RTensor { ( string_from ( string_data . t name ) ) ( gk_buf_view . t buf 0 ( gk_buf_len . t buf ) ) ( vec_clone [i] . t shape ) . t nelem . t hosti }
}
// Input name of a node (k-th), as an `s`.
@ __in inout EngineImpl e ONode n i k → RTensor {
    : ( Vec String ) ins . n inputs
    : i idx ( rt_find e ( __rt_str_at ins k ) )
    // Its own tensor: an op allocates its output into the value map after
    // reading its inputs, and a graph may name an output after an input,
    // which replaces (and releases) the tensor a view would still read.
    ^ ( rt_own ( rt_at e idx ) )
}

@ __out_name ONode n → s {
    ^ ( __rt_str_at . n outputs 0 )
}

// Name k of a node's input / output list, the empty name when missing (a
// view of a fresh String made for the purpose would outlive it — kept
// alive, it leaked once per call).
@ __rt_str_at ( Vec String ) v i k → s {
    ?? ( vec_get [String] v k ) { T x → ^ ( string_data x ) F _ → ^ `` }
}

@ __rt_in_name ONode n i k → s { ^ ( __rt_str_at . n inputs k ) }

// ── host-side INT64 tensors ───────────────────────────────────────
// The shape-arithmetic chains a torch export leaves behind —
// Shape → Gather/Unsqueeze/Concat/Cast/Slice → a Resize `sizes` input —
// run on the HOST: with a static input shape they are constants, and
// three-element i64 tensors have no business on the device. A host-int
// tensor lives in the SAME value map as an RTensor whose dptr is the
// RT_HOSTI sentinel and whose VALUES sit in the `shape` vector, so
// rt_reset frees it like any other entry and the ready gate's rt_find
// keeps working unchanged.
@ __hi_put inout EngineImpl e s name sink ( Vec i ) vals → v {
    : i n ( __prod vals )
    ( __rt_add e @ RTensor { ( string_from name ) ( gk_buf_none GK_F32 ) vals n T } )
}

// The named value as a host int vector: a host tensor's values, else an
// INT64 initializer's, else empty. The returned vec is FRESH (caller
// frees). Device tensors yield empty — float weights never alias an
// INT64 name — so "non-empty" doubles as "this is host data".
@ __hi_vals inout EngineImpl e OGraph g s name → ( Vec i ) {
    : ( Vec i ) out ( vec_new [i] )
    ? == ( nurl_str_len name ) 0 { ^ out } {}
    : i idx ( rt_find e name )
    ? >= idx 0 {
        : RTensor t ( rt_at e idx )
        ? . t hosti {
            : ~ i k 0
            ~ < k ( vec_len [i] . t shape ) {
                ( vec_push [i] out ?? ( vec_get [i] . t shape k ) { T v → v F _ → 0 } )
                = k + k 1
            }
        } {}
        ^ out
    } {}
    : i nl ( __init_i64_len g name )
    : ~ i k 0
    ~ < k nl { ( vec_push [i] out ( __init_i64 g name k ) ) = k + k 1 }
    ^ out
}

// Execute a node entirely on the host when its data is host-int. Returns
// T when the node was consumed (its output registered, or deliberately
// dropped), F when the device dispatch should have it.
@ __rt_host_step inout EngineImpl e OGraph g ONode n → b {
    : s op ( string_data . n op_type )
    ? ( streq2 op `Constant` ) {
        // The payload's INT64 values were folded into the `value`
        // attribute's ints at parse time; a float Constant (the empty
        // roi/scales of a Resize) registers as an empty host tensor.
        : ( Vec i ) vals ( vec_new [i] )
        : i nv ( node_attr_ints_len n `value` )
        : ~ i k 0
        ~ < k nv { ( vec_push [i] vals ( node_attr_int_at n `value` k 0 ) ) = k + k 1 }
        ( __hi_put e ( __out_name n ) vals )
        ^ T
    } {}
    ? ( streq2 op `Shape` ) {
        : i idx ( rt_find e ( __rt_in_name n 0 ) )
        ? < idx 0 { ^ T } {}
        : RTensor X ( rt_at e idx )
        : ( Vec i ) vals ( vec_new [i] )
        ? . X hosti { ( vec_push [i] vals ( vec_len [i] . X shape ) ) } {
            : ~ i k 0
            ~ < k ( vec_len [i] . X shape ) {
                ( vec_push [i] vals ?? ( vec_get [i] . X shape k ) { T v → v F _ → 0 } )
                = k + k 1
            }
        }
        ( __hi_put e ( __out_name n ) vals )
        ^ T
    } {}
    ? | | ( streq2 op `Cast` ) ( streq2 op `Unsqueeze` ) ( streq2 op `Squeeze` ) {
        // Value-preserving on a flat int list (Cast only ever targets
        // INT64 in these chains; a 1-D unsqueeze/squeeze is shape-talk).
        : ( Vec i ) vals ( __hi_vals e g ( __rt_in_name n 0 ) )
        ? == ( vec_len [i] vals ) 0 { ^ F } {}
        ( __hi_put e ( __out_name n ) vals )
        ^ T
    } {}
    ? ( streq2 op `Gather` ) {
        : ( Vec i ) data ( __hi_vals e g ( __rt_in_name n 0 ) )
        ? == ( vec_len [i] data ) 0 { ^ F } {}
        : ( Vec i ) idxs ( __hi_vals e g ( __rt_in_name n 1 ) )
        : i dn ( vec_len [i] data )
        : ( Vec i ) vals ( vec_new [i] )
        : ~ i k 0
        ~ < k ( vec_len [i] idxs ) {
            : ~ i ix ?? ( vec_get [i] idxs k ) { T v → v F _ → 0 }
            ? < ix 0 { = ix + ix dn } {}
            ( vec_push [i] vals ?? ( vec_get [i] data ix ) { T v → v F _ → 0 } )
            = k + k 1
        }
        ( __hi_put e ( __out_name n ) vals )
        ^ T
    } {}
    ? ( streq2 op `Concat` ) {
        : ( Vec i ) first ( __hi_vals e g ( __rt_in_name n 0 ) )
        ? == ( vec_len [i] first ) 0 { ^ F } {}
        : ( Vec i ) vals first
        : ~ i k 1
        ~ < k ( vec_len [String] . n inputs ) {
            : ( Vec i ) part ( __hi_vals e g ( __rt_in_name n k ) )
            : ~ i j 0
            ~ < j ( vec_len [i] part ) {
                ( vec_push [i] vals ?? ( vec_get [i] part j ) { T v → v F _ → 0 } )
                = j + j 1
            }
            = k + k 1
        }
        ( __hi_put e ( __out_name n ) vals )
        ^ T
    } {}
    ? ( streq2 op `Slice` ) {
        : ( Vec i ) data ( __hi_vals e g ( __rt_in_name n 0 ) )
        ? == ( vec_len [i] data ) 0 { ^ F } {}
        : ( Vec i ) starts ( __hi_vals e g ( __rt_in_name n 1 ) )
        : ( Vec i ) ends ( __hi_vals e g ( __rt_in_name n 2 ) )
        : i dn ( vec_len [i] data )
        : ~ i s0 ?? ( vec_get [i] starts 0 ) { T v → v F _ → 0 }
        : ~ i e0 ?? ( vec_get [i] ends 0 ) { T v → v F _ → dn }
        ? < s0 0 { = s0 + s0 dn } {}
        ? < e0 0 { = e0 + e0 dn } {}
        ? > e0 dn { = e0 dn } {}
        : ( Vec i ) vals ( vec_new [i] )
        : ~ i k s0
        ~ < k e0 {
            ( vec_push [i] vals ?? ( vec_get [i] data k ) { T v → v F _ → 0 } )
            = k + k 1
        }
        ( __hi_put e ( __out_name n ) vals )
        ^ T
    } {}
    ^ F
}

// Upload all graph initializers to the device as RTensors (full shape).
// Fresh copy of a shape vector — rt_put ADOPTS its shape argument (rt_reset
// frees it), so borrowed vectors (a graph init's dims) must be copied in.
@ __shape_copy_rt ( Vec i ) src → ( Vec i ) {
    : i n ( vec_len [i] src )
    : ( Vec i ) o ( vec_with_cap [i] ? > n 0 { n } { 1 } )
    : ~ i k 0
    ~ < k n {
        ?? ( vec_get [i] src k ) { T v → { ( vec_push [i] o v ) } F _ → {} }
        = k + k 1
    }
    ^ o
}

@ rt_load_inits inout EngineImpl e OGraph g → v {
    // The same graph as the last run: its weights are on the device.
    ? & != . g gid 0 == . g gid . e inits_gid {
        : ~ i j 0
        ~ < j ( vec_len [RTensor] . e inits ) {
            ?? ( vec_get [RTensor] . e inits j ) { T t → { : RTensor again ( mem_dup t ) ( __rt_add e again ) } F _ → {} }
            = j + j 1
        }
        ^
    } {}
    // Another graph: the last one's weights go first.
    ( vec_clear [RTensor] . e inits )
    = . e inits_gid 0
    : ( Vec OTensor ) inits . g inits
    : ~ i k 0
    ~ < k ( vec_len [OTensor] inits ) {
        ?? ( vec_get [OTensor] inits k ) {
            T t → {
                // INT64 tensors (shapes/sizes/anchor grids) stay host-side as
                // metadata — read via __init_i64; only FLOAT weights go to GPU.
                ? & != . t dtype 7 != ( vec_len [u] . t host ) 0 {
                    : GkBuf buf ( gk_dbuf_new . e kit . t nelem GK_F32 )
                    : b _up ( gk_dbuf_upload_bytes . e kit buf ( slice_from_vec [u] . t host ) )
                    ( rt_put e ( string_data . t name ) buf ( __shape_copy_rt . t dims ) )
                    ?? ( vec_get [RTensor] . e vals - ( vec_len [RTensor] . e vals ) 1 ) { T rt → { ( vec_push [RTensor] . e inits rt ) } F _ → {} }
                } {}
            } F _ → {}
        }
        = k + k 1
    }
    = . e inits_gid . g gid
}

// Allocate a fresh f32 device tensor with `shape`, register it under
// `name`, and hand back its buffer (another owner of the block).
@ rt_alloc_out inout EngineImpl e s name sink ( Vec i ) shape → GkBuf {
    : GkBuf buf ( gk_dbuf_new . e kit ( __prod shape ) GK_F32 )
    ( rt_put e name buf shape )
    ^ buf
}

// ── op handlers ───────────────────────────────────────────────────
@ rt_gemm inout EngineImpl e ONode n → v {
    : RTensor A ( __in e n 0 )
    : RTensor B ( __in e n 1 )
    : i transB ( node_attr_i n `transB` 0 )
    : f alpha ( node_attr_f n `alpha` 1.0 )
    : f beta ( node_attr_f n `beta` 1.0 )
    : i M ( rt_dim A 0 )
    : i K ( rt_dim A 1 )
    : i N ? != transB 0 ( rt_dim B 0 ) ( rt_dim B 1 )
    : ~ i hasb 0
    : ~ GkBuf cb ( __rt_fbuf A )
    ? > ( vec_len [String] . n inputs ) 2 { : RTensor C ( __in e n 2 ) = cb ( __rt_fbuf C ) = hasb 1 } {}
    : GkBuf yb ( rt_alloc_out e ( __out_name n ) ( __shape2 M N ) )
    ? ( gkd_gemm . e kit yb ( __rt_fbuf A ) ( __rt_fbuf B ) cb hasb M N K alpha beta transB ) {} { ( __rt_op_fail `Gemm` ) }
}

@ rt_relu inout EngineImpl e ONode n → v {
    : RTensor X ( __in e n 0 )
    : GkBuf yb ( rt_alloc_out e ( __out_name n ) ( __shape_copy_rt . X shape ) )
    ? ( gkd_relu . e kit yb ( __rt_fbuf X ) ) {} { ( __rt_op_fail `Relu` ) }
}

@ rt_conv inout EngineImpl e ONode n → v {
    : RTensor X ( __in e n 0 )
    : RTensor W ( __in e n 1 )
    : i Cin ( rt_dim X 1 )
    : i H ( rt_dim X 2 )
    : i Wd ( rt_dim X 3 )
    : i Cout ( rt_dim W 0 )
    : i kh ( rt_dim W 2 )
    : i kw ( rt_dim W 3 )
    : i sh ( node_attr_int_at n `strides` 0 1 )
    : i sw ( node_attr_int_at n `strides` 1 1 )
    // dilation stretches the EFFECTIVE kernel: ek = (k−1)·d + 1. U²-Net's
    // RSU4F runs 3×3 at d = 2/4/8; ignoring the attribute silently grows
    // every such map (pad 2, effective kernel still read as 3).
    : i dh ( node_attr_int_at n `dilations` 0 1 )
    : i dw ( node_attr_int_at n `dilations` 1 1 )
    : i ekh + * - kh 1 dh 1
    : i ekw + * - kw 1 dw 1
    : s ap ( node_attr_s n `auto_pad` `NOTSET` )
    : ~ i OH ( ceil_div H sh )
    : ~ i OW ( ceil_div Wd sw )
    : ~ i ph 0
    : ~ i pw 0
    ? | ( streq2 ap `SAME_UPPER` ) ( streq2 ap `SAME_LOWER` ) {
        : i pht - + * - OH 1 sh ekh H
        : i pwt - + * - OW 1 sw ekw Wd
        = ph ? > pht 0 / pht 2 0
        = pw ? > pwt 0 / pwt 2 0
    } {
        = OH + / - + H * 2 ( node_attr_int_at n `pads` 0 0 ) ekh sh 1
        = OW + / - + Wd * 2 ( node_attr_int_at n `pads` 1 0 ) ekw sw 1
        = ph ( node_attr_int_at n `pads` 0 0 )
        = pw ( node_attr_int_at n `pads` 1 0 )
    }
    : ~ i hasB 0
    : ~ GkBuf bb ( __rt_fbuf X )
    ? > ( vec_len [String] . n inputs ) 2 { : RTensor B ( __in e n 2 ) = bb ( __rt_fbuf B ) = hasB 1 } {}
    : GkBuf yb ( rt_alloc_out e ( __out_name n ) ( __shape4 1 Cout OH OW ) )
    ? ( gkd_conv2d_dil . e kit yb ( __rt_fbuf X ) ( __rt_fbuf W ) bb hasB Cin H Wd Cout kh kw OH OW ph pw sh sw dh dw ) {} { ( __rt_op_fail `Conv` ) }
}

// Transposed convolution (ConvTranspose). Weight is [Cin, Cout, kh, kw].
// Output size per ONNX: O = stride·(I−1) + output_padding + (k−1)·dil+1
//   − pad_begin − pad_end. The seg Proto upsample is k2/s2/p0 → O = 2·I.
@ rt_convtranspose inout EngineImpl e ONode n → v {
    : RTensor X ( __in e n 0 )
    : RTensor W ( __in e n 1 )
    : i Cin ( rt_dim X 1 )
    : i H ( rt_dim X 2 )
    : i Wd ( rt_dim X 3 )
    : i Cout ( rt_dim W 1 )
    : i kh ( rt_dim W 2 )
    : i kw ( rt_dim W 3 )
    : i sh ( node_attr_int_at n `strides` 0 1 )
    : i sw ( node_attr_int_at n `strides` 1 1 )
    : i phb ( node_attr_int_at n `pads` 0 0 )
    : i pwb ( node_attr_int_at n `pads` 1 0 )
    : i phe ( node_attr_int_at n `pads` 2 0 )
    : i pwe ( node_attr_int_at n `pads` 3 0 )
    : i oph ( node_attr_int_at n `output_padding` 0 0 )
    : i opw ( node_attr_int_at n `output_padding` 1 0 )
    : i OH - - + + * sh - H 1 oph kh phb phe
    : i OW - - + + * sw - Wd 1 opw kw pwb pwe
    : ~ i hasB 0
    : ~ GkBuf bb ( __rt_fbuf X )
    ? > ( vec_len [String] . n inputs ) 2 { : RTensor B ( __in e n 2 ) = bb ( __rt_fbuf B ) = hasB 1 } {}
    : GkBuf yb ( rt_alloc_out e ( __out_name n ) ( __shape4 1 Cout OH OW ) )
    ? ( gkd_convtranspose2d . e kit yb ( __rt_fbuf X ) ( __rt_fbuf W ) bb hasB Cin H Wd Cout kh kw OH OW phb pwb sh sw ) {} { ( __rt_op_fail `ConvTranspose` ) }
}

@ rt_maxpool inout EngineImpl e ONode n → v {
    : RTensor X ( __in e n 0 )
    : i C ( rt_dim X 1 )
    : i H ( rt_dim X 2 )
    : i Wd ( rt_dim X 3 )
    : i kh ( node_attr_int_at n `kernel_shape` 0 2 )
    : i kw ( node_attr_int_at n `kernel_shape` 1 2 )
    : i sh ( node_attr_int_at n `strides` 0 1 )
    : i sw ( node_attr_int_at n `strides` 1 1 )
    : s ap ( node_attr_s n `auto_pad` `NOTSET` )
    // ceil_mode rounds the output size UP, so a window that hangs off the
    // edge still yields an output row (U²-Net's odd feature sizes: 5→3).
    : i cm ( node_attr_i n `ceil_mode` 0 )
    : ~ i OH 0
    : ~ i OW 0
    : ~ i ph 0
    : ~ i pw 0
    ? | ( streq2 ap `SAME_UPPER` ) ( streq2 ap `SAME_LOWER` ) {
        = OH ( ceil_div H sh ) = OW ( ceil_div Wd sw )
        : i pht - + * - OH 1 sh kh H
        : i pwt - + * - OW 1 sw kw Wd
        = ph ? > pht 0 / pht 2 0
        = pw ? > pwt 0 / pwt 2 0
    } {
        // NOTSET: explicit pads [top,left,bottom,right] (begin = top/left)
        = ph ( node_attr_int_at n `pads` 0 0 )
        = pw ( node_attr_int_at n `pads` 1 0 )
        : i ex ? != cm 0 - sh 1 0
        : i ex2 ? != cm 0 - sw 1 0
        = OH + / + - + H * 2 ph kh ex sh 1
        = OW + / + - + Wd * 2 pw kw ex2 sw 1
    }
    : GkBuf yb ( rt_alloc_out e ( __out_name n ) ( __shape4 1 C OH OW ) )
    ? ( gkd_maxpool2d . e kit yb ( __rt_fbuf X ) C H Wd kh kw OH OW sh sw ph pw ) {} { ( __rt_op_fail `MaxPool` ) }
}

@ rt_batchnorm inout EngineImpl e ONode n → v {
    : RTensor X ( __in e n 0 )
    : RTensor sc ( __in e n 1 )
    : RTensor B ( __in e n 2 )
    : RTensor mn ( __in e n 3 )
    : RTensor vr ( __in e n 4 )
    : i C ( rt_dim X 1 )
    : i HW / . X nelem C
    : f eps ( node_attr_f n `epsilon` 0.00001 )
    : GkBuf yb ( rt_alloc_out e ( __out_name n ) ( __shape_copy_rt . X shape ) )
    ? ( gkd_batchnorm . e kit yb ( __rt_fbuf X ) ( __rt_fbuf sc ) ( __rt_fbuf B ) ( __rt_fbuf mn ) ( __rt_fbuf vr ) C HW eps ) {} { ( __rt_op_fail `BatchNormalization` ) }
}

@ rt_leakyrelu inout EngineImpl e ONode n → v {
    : RTensor X ( __in e n 0 )
    : f alpha ( node_attr_f n `alpha` 0.01 )
    : GkBuf yb ( rt_alloc_out e ( __out_name n ) ( __shape_copy_rt . X shape ) )
    ? ( gkd_leakyrelu . e kit yb ( __rt_fbuf X ) alpha ) {} { ( __rt_op_fail `LeakyRelu` ) }
}

@ rt_ndim RTensor t → i { ^ ( vec_len [i] . t shape ) }

@ rt_last RTensor t → i { ^ ( rt_dim t - ( rt_ndim t ) 1 ) }

// Binary op: 0=Mul 1=Add 2=Sub 3=Div. For commutative ops (Mul/Add) the
// larger input is the data and the smaller broadcasts (ONNX allows either
// order); Sub/Div keep `in0 op in1`. Broadcast mode is inferred from the
// operand element count: scalar, full, per-inner (a per-anchor stride
// vector), or per-channel.
@ rt_binop inout EngineImpl e ONode n i op → v {
    : RTensor a ( __in e n 0 )
    : RTensor b ( __in e n 1 )
    : b comm | == op 0 == op 1
    // which input is the data: the larger one when the op commutes
    : i xk ? & comm < . a nelem . b nelem 1 0
    : RTensor X ( __in e n xk )
    : RTensor B ( __in e n - 1 xk )
    : i C ( rt_dim X 1 )
    : i inner ( rt_last X )
    : ~ i bmode 2
    : ~ i per 0
    ? == . B nelem 1 { = bmode 0
    } ? == . B nelem . X nelem { = bmode 2
    } ? == . B nelem inner { = bmode 3 = per inner
    } ? == . B nelem C { = bmode 1 = per / . X nelem C
        // B is a trailing sub-block tiled over the leading dims (e.g. a [.,1,S,S]
        // attention mask added to [.,H,S,S] scores): out[i] = X[i] op B[i % |B|].
    } ? & > . B nelem 0 == 0 % . X nelem . B nelem { = bmode 3 = per . B nelem
    } { = bmode 2 }
    // bmode → a stride table for the broadcast-elementwise kernel:
    //   0 scalar       view [n]        X stride 1      B stride 0
    //   2 full         view [n]        X stride 1      B stride 1
    //   1 per-channel  view [C, per]   X (per, 1)      B (1, 0)
    //   3 per-inner    view [n/p, p]   X (p, 1)        B (0, 1)
    : i nx . X nelem
    : s opname ( rt_ew_name op )
    : s opc ( rt_ew_sym op )
    : ( Vec i ) od ( vec_new [i] )
    : ( Vec i ) ast ( vec_new [i] )
    : ( Vec i ) bst ( vec_new [i] )
    ? == bmode 0 {
        ( vec_push [i] od nx ) ( vec_push [i] ast 1 ) ( vec_push [i] bst 0 )
    } {
        ? == bmode 2 {
            ( vec_push [i] od nx ) ( vec_push [i] ast 1 ) ( vec_push [i] bst 1 )
        } {
            ? == bmode 1 {
                ( vec_push [i] od C ) ( vec_push [i] od per )
                ( vec_push [i] ast per ) ( vec_push [i] ast 1 )
                ( vec_push [i] bst 1 ) ( vec_push [i] bst 0 )
            } {
                ( vec_push [i] od / nx per ) ( vec_push [i] od per )
                ( vec_push [i] ast per ) ( vec_push [i] ast 1 )
                ( vec_push [i] bst 0 ) ( vec_push [i] bst 1 )
            }
        }
    }
    : GkBuf yb ( rt_alloc_out e ( __out_name n ) ( __shape_copy_rt . X shape ) )
    ? ( gkd_ew_bc . e kit opname opc yb ( __rt_fbuf X ) ( __rt_fbuf B ) od ast bst ) {} { ( __rt_op_fail `Mul/Add/Sub/Div` ) }
}

// The broadcast-elementwise family, op 0..RT_EW_OPS-1 (Mul Add Sub Div):
// the kernel-name suffix and the C operator. Shared with rt_kernel_census.
: i RT_EW_OPS 4

@ rt_ew_name i op → s { ? == op 0 { ^ `mul` } {} ? == op 1 { ^ `add` } {} ? == op 2 { ^ `sub` } {} ^ `div` }

@ rt_ew_sym i op → s { ? == op 0 { ^ `*` } {} ? == op 1 { ^ `+` } {} ? == op 2 { ^ `-` } {} ^ `/` }

@ rt_sigmoid inout EngineImpl e ONode n → v {
    : RTensor X ( __in e n 0 )
    : GkBuf yb ( rt_alloc_out e ( __out_name n ) ( __shape_copy_rt . X shape ) )
    ? ( gkd_sigmoid . e kit yb ( __rt_fbuf X ) ) {} { ( __rt_op_fail `Sigmoid` ) }
}

// Reshape: pure reinterpret (data is contiguous) → alias the input buffer
// under the output name with the new shape. Shape comes from the INT64
// initializer input[1]; a -1 entry is inferred, 0 copies the input dim.
@ rt_reshape inout EngineImpl e OGraph g ONode n → v {
    : RTensor X ( __in e n 0 )
    : s shp_name ( __rt_str_at . n inputs 1 )
    : i nd ( __init_i64_len g shp_name )
    : ( Vec i ) ns ( vec_new [i] )
    : ~ i prod 1
    : ~ i negat - 0 1
    : ~ i k 0
    ~ < k nd {
        : ~ i d ( __init_i64 g shp_name k )
        ? == d 0 { = d ( rt_dim X k ) } {}
        ? == d - 0 1 { = negat k ( vec_push [i] ns - 0 1 ) } { = prod * prod d ( vec_push [i] ns d ) }
        = k + k 1
    }
    ? >= negat 0 { ( vec_set [i] ns negat / . X nelem prod ) } {}
    ( rt_put e ( __out_name n ) . X buf ns )
}

// Resize (nearest, integer upscale). Scales come from the FLOAT init
// input[2] = [1,1,sh,sw].
// Slice along ONE axis, unit step, bounds from int64 initializers
// (inputs: data, starts, ends, axes[, steps]) — the shape torch 2.12 /
// onnxsim emit for channel splits (older exports used Split, which has
// its own handler). Negative axes normalise; ends clamp to the dim.
@ rt_slice inout EngineImpl e OGraph g ONode n → v {
    : RTensor X ( __in e n 0 )
    : i nd0 ( rt_ndim X )
    : s st_name ( __rt_str_at . n inputs 1 )
    : s en_name ( __rt_str_at . n inputs 2 )
    : ~ i axis 1
    ? > ( vec_len [String] . n inputs ) 3 {
        : s ax_name ( __rt_str_at . n inputs 3 )
        = axis ( __init_i64 g ax_name 0 )
    } {}
    ? < axis 0 { = axis + axis nd0 } {}
    : ~ i step 1
    ? > ( vec_len [String] . n inputs ) 4 {
        : s sp_name ( __rt_str_at . n inputs 4 )
        = step ( __init_i64 g sp_name 0 )
    } {}
    ? | != step 1 > ( __init_i64_len g st_name ) 1 {
        ( nurl_eprint `[onnx] Slice: only single-axis unit-step supported\n` )
    } {
        : i dim_ax ( rt_dim X axis )
        : ~ i sbeg ( __init_i64 g st_name 0 )
        : ~ i send ( __init_i64 g en_name 0 )
        ? < sbeg 0 { = sbeg + sbeg dim_ax } {}
        ? < send 0 { = send + send dim_ax } {}
        ? > send dim_ax { = send dim_ax } {}
        : i sz - send sbeg
        : ~ i outer 1
        : ~ i j 0
        ~ < j axis { = outer * outer ( rt_dim X j ) = j + j 1 }
        : ~ i inner 1
        : ~ i m + axis 1
        ~ < m nd0 { = inner * inner ( rt_dim X m ) = m + m 1 }
        : ( Vec i ) os ( vec_new [i] )
        : ~ i d 0
        ~ < d nd0 { ( vec_push [i] os ? == d axis sz ( rt_dim X d ) ) = d + d 1 }
        : i prodos ( __prod os )
        : GkBuf yb ( rt_alloc_out e ( __out_name n ) os )
        ? ( gkd_slice_ax . e kit yb ( __rt_fbuf X ) outer sz inner dim_ax sbeg ) {} { ( __rt_op_fail `Slice` ) }
    }
}

@ rt_resize inout EngineImpl e OGraph g ONode n → v {
    : RTensor X ( __in e n 0 )
    : i C ( rt_dim X 1 )
    : i H ( rt_dim X 2 )
    : i W ( rt_dim X 3 )
    // The output size: an explicit `sizes` input (opset ≥ 11 — computed
    // by the host-int chains, [N, C, OH, OW]) wins over float `scales`.
    : ~ i OH 0
    : ~ i OW 0
    : ( Vec i ) sz ( __hi_vals e g ( __rt_in_name n 3 ) )
    ? >= ( vec_len [i] sz ) 4 {
        = OH ?? ( vec_get [i] sz 2 ) { T v → v F _ → 0 }
        = OW ?? ( vec_get [i] sz 3 ) { T v → v F _ → 0 }
    } {
        : s sc_name ( __rt_in_name n 2 )
        = OH * H # i ( __init_f32 g sc_name 2 )
        = OW * W # i ( __init_f32 g sc_name 3 )
    }
    ? | <= OH 0 <= OW 0 { ( __rt_op_fail `Resize` ) ^ v } {}
    : GkBuf yb ( rt_alloc_out e ( __out_name n ) ( __shape4 1 C OH OW ) )
    : s mode ( node_attr_s n `mode` `nearest` )
    ? ( streq2 mode `linear` ) {
        // half-pixel bilinear (align 0) — ONNX pytorch_half_pixel and
        // half_pixel agree for every output size above 1
        ? ( gkd_resize_bilinear . e kit yb ( __rt_fbuf X ) C H W OH OW 0 ) {} { ( __rt_op_fail `Resize` ) }
    } {
        ? ( gkd_resize_nn . e kit yb ( __rt_fbuf X ) C H W OH OW / OH H / OW W ) {} { ( __rt_op_fail `Resize` ) }
    }
}

// General transpose (≤6-D): input dims + perm straight to gkd_perm (which
// pads to its 6-D kernel with trailing 1s / identity).
@ rt_transpose inout EngineImpl e ONode n → v {
    : RTensor X ( __in e n 0 )
    : i nd ( rt_ndim X )
    : ( Vec i ) dims ( vec_new [i] )
    : ( Vec i ) perm ( vec_new [i] )
    : ( Vec i ) os ( vec_new [i] )
    : ~ i k 0
    ~ < k nd {
        ( vec_push [i] dims ( rt_dim X k ) )
        ( vec_push [i] perm ( node_attr_int_at n `perm` k k ) )
        ( vec_push [i] os ( rt_dim X ( node_attr_int_at n `perm` k k ) ) )
        = k + k 1
    }
    : GkBuf yb ( rt_alloc_out e ( __out_name n ) os )
    ? ( gkd_perm . e kit yb ( __rt_fbuf X ) dims perm ) {} { ( __rt_op_fail `Transpose` ) }
}

// Softmax over `axis`, viewing the tensor as (outer, axis, inner).
@ rt_softmax inout EngineImpl e ONode n → v {
    : RTensor X ( __in e n 0 )
    // ONNX permits a negative `axis` (counts from the end). Normalise it to
    // a non-negative index before deriving outer/axis-length/inner, or the
    // softmax runs over a phantom size-1 axis (axn=1) and silently produces a
    // degenerate distribution — which poisons attention with NaN downstream.
    : ~ i ax ( node_attr_i n `axis` - ( rt_ndim X ) 1 )
    ? < ax 0 { = ax + ax ( rt_ndim X ) } {}
    : ~ i outer 1
    : ~ i j 0
    ~ < j ax { = outer * outer ( rt_dim X j ) = j + j 1 }
    : i axn ( rt_dim X ax )
    : ~ i inner 1
    : ~ i m + ax 1
    ~ < m ( rt_ndim X ) { = inner * inner ( rt_dim X m ) = m + m 1 }
    : GkBuf yb ( rt_alloc_out e ( __out_name n ) ( __shape_copy_rt . X shape ) )
    ? ( gkd_softmax_ax . e kit yb ( __rt_fbuf X ) outer axn inner ) {} { ( __rt_op_fail `Softmax` ) }
}

// Concat along `axis`, viewing each input as (outer, axis_i, inner).
@ rt_concat inout EngineImpl e ONode n → v {
    : RTensor first ( __in e n 0 )
    // negative axis counts from the end (same normalisation softmax
    // needed — torch 2.12 emits Concat axis=-1 for the level merge)
    : ~ i axis ( node_attr_i n `axis` 1 )
    ? < axis 0 { = axis + axis ( rt_ndim first ) } {}
    : ~ i outer 1
    : ~ i j 0
    ~ < j axis { = outer * outer ( rt_dim first j ) = j + j 1 }
    : ~ i inner 1
    : ~ i m + axis 1
    ~ < m ( rt_ndim first ) { = inner * inner ( rt_dim first m ) = m + m 1 }
    : i nin ( vec_len [String] . n inputs )
    : ~ i sumax 0
    : ~ i a 0
    ~ < a nin { = sumax + sumax ( rt_dim ( __in e n a ) axis ) = a + a 1 }
    // output shape = first's shape with the concat axis replaced by sumax
    : ( Vec i ) os ( vec_new [i] )
    : ~ i d 0
    ~ < d ( rt_ndim first ) { ( vec_push [i] os ? == d axis sumax ( rt_dim first d ) ) = d + d 1 }
    : i prodos ( __prod os )
    : GkBuf yb ( rt_alloc_out e ( __out_name n ) os )
    : ~ i off 0
    : ~ i ai 0
    ~ < ai nin {
        : RTensor src ( __in e n ai )
        : i sa ( rt_dim src axis )
        ? ( gkd_copy_ax . e kit yb ( __rt_fbuf src ) outer sa inner sumax off ) {} {
            ( __rt_op_fail `Concat` )
            ( nurl_eprint `  out=` ) ( nurl_eprint ( __out_name n ) )
            ( nurl_eprint ` in=` ) ( nurl_eprint ( __rt_in_name n ai ) )
            ( nurl_eprint ` nelem=` ) ( nurl_eprint ( nurl_str_int . src nelem ) )
            ( nurl_eprint ` want outer*sa*inner=` )
            ( nurl_eprint ( nurl_str_int * * outer sa inner ) )
            ( nurl_eprint `\n` )
        }
        = off + off sa
        = ai + ai 1
    }
}

// Split along `axis` into contiguous slices — alias each output onto the
// input buffer at its byte offset (no copy). Sizes from the INT64 init
// input[1] when present, else `num_outputs` equal parts.
@ rt_split inout EngineImpl e OGraph g ONode n → v {
    : RTensor X ( __in e n 0 )
    : i axis ( node_attr_i n `axis` 1 )
    : ~ i outer 1
    : ~ i j 0
    ~ < j axis { = outer * outer ( rt_dim X j ) = j + j 1 }
    : ~ i inner 1
    : ~ i m + axis 1
    ~ < m ( rt_ndim X ) { = inner * inner ( rt_dim X m ) = m + m 1 }
    : i nout ( vec_len [String] . n outputs )
    : ~ b have_sizes F
    : ~ s sz_name ``
    ? > ( vec_len [String] . n inputs ) 1 {
        = sz_name ( __rt_str_at . n inputs 1 )
        ? > ( __init_i64_len g sz_name ) 0 { = have_sizes T } {}
    } {}
    : i src_ax ( rt_dim X axis )
    : i eq / src_ax nout
    : ~ i off 0
    : ~ i k 0
    ~ < k nout {
        : i sz ? have_sizes ( __init_i64 g sz_name k ) eq
        : ( Vec i ) os ( vec_new [i] )
        : ~ i d 0
        ~ < d ( rt_ndim X ) { ( vec_push [i] os ? == d axis sz ( rt_dim X d ) ) = d + d 1 }
        : s onm ( __rt_str_at . n outputs k )
        ? == outer 1 {
            // contiguous slice — a view of the input buffer (no copy)
            : i nos ( __prod os )
            ( rt_put e onm ( gk_buf_view . X buf * off inner nos ) os )
        } {
            // interleaved slice (outer>1) — must copy into a fresh buffer
            : i prodos ( __prod os )
            : GkBuf ob ( rt_alloc_out e onm os )
            ? ( gkd_slice_ax . e kit ob ( __rt_fbuf X ) outer sz inner src_ax off ) {} { ( __rt_op_fail `Split` ) }
        }
        = off + off sz
        = k + k 1
    }
}

// MatMul. Two cases: A[...,M,K] @ B[K,N] (2-D B) collapses leading dims
// into M and uses Gemm; A[...,M,K] @ B[...,K,N] (matching batch dims, the
// attention case) uses a batched matmul.
@ rt_matmul inout EngineImpl e ONode n → v {
    : RTensor A ( __in e n 0 )
    : RTensor B ( __in e n 1 )
    : i Kd ( rt_last A )
    : i N ( rt_last B )
    ? > ( rt_ndim B ) 2 {
        // batched: A[batch,M,K] @ B[batch,K,N] -> [batch,M,N]
        : i M ( rt_dim A - ( rt_ndim A ) 2 )
        : i batch / . A nelem * M Kd
        : ( Vec i ) os ( vec_new [i] )
        : ~ i d 0
        ~ < d - ( rt_ndim A ) 1 { ( vec_push [i] os ( rt_dim A d ) ) = d + d 1 }
        ( vec_push [i] os N )
        : GkBuf yb ( rt_alloc_out e ( __out_name n ) os )
        ? ( gkd_bmm . e kit yb ( __rt_fbuf A ) ( __rt_fbuf B ) batch M Kd N 1 1 ) {} { ( __rt_op_fail `MatMul` ) }
    } {
        : i M / . A nelem Kd
        : ( Vec i ) os ( vec_new [i] )
        : ~ i d 0
        ~ < d - ( rt_ndim A ) 1 { ( vec_push [i] os ( rt_dim A d ) ) = d + d 1 }
        ( vec_push [i] os N )
        : GkBuf yb ( rt_alloc_out e ( __out_name n ) os )
        ? ( gkd_gemm . e kit yb ( __rt_fbuf A ) ( __rt_fbuf B ) ( __rt_fbuf A ) 0 M N Kd 1.0 0.0 0 ) {} { ( __rt_op_fail `MatMul` ) }
    }
}

// LayerNormalization over the last axis (scale = in1, bias = in2).
@ rt_layernorm inout EngineImpl e ONode n → v {
    : RTensor X ( __in e n 0 )
    : RTensor sc ( __in e n 1 )
    : RTensor bi ( __in e n 2 )
    : i ax ( rt_last X )
    : i outer / . X nelem ax
    : f eps ( node_attr_f n `epsilon` 0.00001 )
    : GkBuf yb ( rt_alloc_out e ( __out_name n ) ( __shape_copy_rt . X shape ) )
    ? ( gkd_layernorm . e kit yb ( __rt_fbuf X ) ( __rt_fbuf sc ) ( __rt_fbuf bi ) outer ax eps ) {} { ( __rt_op_fail `LayerNormalization` ) }
}

@ rt_erf inout EngineImpl e ONode n → v {
    : RTensor X ( __in e n 0 )
    : GkBuf yb ( rt_alloc_out e ( __out_name n ) ( __shape_copy_rt . X shape ) )
    ? ( gkd_erf . e kit yb ( __rt_fbuf X ) ) {} { ( __rt_op_fail `Erf` ) }
}

// GatherND — specialised for the CLIP EOS read-out: data [B,L,D] and an
// index built from (arange, argmax(tokens)) selecting each row's EOS token.
// Rather than materialise the int64 index chain, gather directly from the
// graph's token input: out[b,:] = data[b, argmax(tokens[b]), :].
@ rt_gathernd inout EngineImpl e ONode n → v {
    : RTensor data ( __in e n 0 )
    : i B ( rt_dim data 0 )
    : i L ( rt_dim data 1 )
    : i D ( rt_dim data 2 )
    : RTensor tok ( rt_at e ( rt_find e ( string_data . e input_name ) ) )
    // (The operands' blocks are taken before the output joins the value
    // map, which may move the tensors they are read from.)
    : GkBuf db ( __rt_fbuf data )
    : GkBuf tb ( __rt_ibuf tok )
    : GkBuf yb ( rt_alloc_out e ( __out_name n ) ( __shape2 B D ) )
    ? ( gkd_eos_gather . e kit yb db tb B L D ) {} { ( __rt_op_fail `GatherND` ) }
}

// Gather along `axis`. Two index sources: a device tensor (e.g. the token
// matrix → embedding lookup) gathers nidx rows; a host scalar initializer
// (e.g. the QKV split index) selects one slice and drops the axis.
// ArgMax along the last axis. The output is int64 (allocated at 8
// bytes/elem — rt_alloc_out's 4-byte default would let the kernel write
// past the buffer). Dispatches to the int64 kernel when the input is the
// graph's raw token input (the only 8-byte tensor in play; everything
// else on the value map is f32). Used by the CLIP text encoder's EOT
// read-out (ArgMax over token ids → Gather), which onnxsim leaves as a
// plain ArgMax+Gather pair — the eos_gather fast path only matches the
// old GatherND formulation.
@ rt_argmax inout EngineImpl e ONode n → v {
    : RTensor x ( __in e n 0 )
    : i nd0 ( rt_ndim x )
    : ~ i axis ( node_attr_i n `axis` 0 )
    ? < axis 0 { = axis + axis nd0 } {}
    ? != axis - nd0 1 { ( nurl_eprint `[onnx] ArgMax: only last-axis supported\n` ) } {
        : i ax ( rt_dim x axis )
        : ~ i outer 1
        : ~ i j 0
        ~ < j axis { = outer * outer ( rt_dim x j ) = j + j 1 }
        : i keep ( node_attr_i n `keepdims` 1 )
        : ( Vec i ) os ( vec_new [i] )
        : ~ i d 0
        ~ < d axis { ( vec_push [i] os ( rt_dim x d ) ) = d + d 1 }
        ? != keep 0 { ( vec_push [i] os 1 ) } {}
        : i prodos ( __prod os )
        : GkBuf ob ( gk_dbuf_new . e kit prodos GK_I64 )
        ( rt_put e ( __out_name n ) ob os )
        : s in0 ( __rt_str_at . n inputs 0 )
        // gkd_argmax picks its kernel by the INPUT buffer's element type;
        // the raw token input is the only int64 tensor in play.
        : GkBuf xb ? ( streq2 in0 ( string_data . e input_name ) ) { ( __rt_ibuf x ) } { ( __rt_fbuf x ) }
        ? ( gkd_argmax . e kit ob xb outer ax ) {} { ( __rt_op_fail `ArgMax` ) }
    }
}

@ rt_gather inout EngineImpl e OGraph g ONode n → v {
    : RTensor data ( __in e n 0 )
    : ~ i axis ( node_attr_i n `axis` 0 )
    ? < axis 0 { = axis + axis ( rt_ndim data ) } {}
    : i axis_in ( rt_dim data axis )
    : ~ i outer 1
    : ~ i j 0
    ~ < j axis { = outer * outer ( rt_dim data j ) = j + j 1 }
    : ~ i inner 1
    : ~ i m + axis 1
    ~ < m ( rt_ndim data ) { = inner * inner ( rt_dim data m ) = m + m 1 }
    : s idx_name ( __rt_str_at . n inputs 1 )
    : i idx_in_map ( rt_find e idx_name )
    ? >= idx_in_map 0 {
        // device int64 indices → out shape = data[:axis] ++ idx.shape ++ data[axis+1:]
        : RTensor idxt ( rt_at e idx_in_map )
        : i nidx . idxt nelem
        : ( Vec i ) os ( vec_new [i] )
        : ~ i d 0
        ~ < d axis { ( vec_push [i] os ( rt_dim data d ) ) = d + d 1 }
        : ~ i q 0
        ~ < q ( rt_ndim idxt ) { ( vec_push [i] os ( rt_dim idxt q ) ) = q + q 1 }
        : ~ i r + axis 1
        ~ < r ( rt_ndim data ) { ( vec_push [i] os ( rt_dim data r ) ) = r + r 1 }
        : i prodos ( __prod os )
        : GkBuf db ( __rt_fbuf data )
        : GkBuf ixb ( __rt_ibuf idxt )
        : GkBuf yb ( rt_alloc_out e ( __out_name n ) os )
        ? ( gkd_gather . e kit yb db ixb outer axis_in inner nidx ) {} { ( __rt_op_fail `Gather` ) }
    } {
        // host scalar index → slice one element along axis (axis removed);
        // a negative index wraps once (ONNX)
        : ~ i s ( __init_i64 g idx_name 0 )
        ? < s 0 { = s + s axis_in } {}
        : ( Vec i ) os ( vec_new [i] )
        : ~ i d 0
        ~ < d ( rt_ndim data ) { ? != d axis { ( vec_push [i] os ( rt_dim data d ) ) } {} = d + d 1 }
        : i prodos ( __prod os )
        : GkBuf yb ( rt_alloc_out e ( __out_name n ) os )
        ? ( gkd_slice_ax . e kit yb ( __rt_fbuf data ) outer 1 inner axis_in s ) {} { ( __rt_op_fail `Gather` ) }
    }
}

// Einsum "bchw,bkc->bkhw": region[1,C,H,W] · text[1,K,C] -> [1,K,H,W].
// = Gemm(text[K,C], region[C,HW]) -> [K,HW].
@ rt_einsum inout EngineImpl e ONode n → v {
    : s eq ( node_attr_s n `equation` `` )
    : RTensor region ( __in e n 0 )
    : RTensor text ( __in e n 1 )
    : i C ( rt_dim region 1 )
    : i H ( rt_dim region 2 )
    : i Wd ( rt_dim region 3 )
    : i HW * H Wd
    : i Kk ( rt_dim text 1 )
    : GkBuf yb ( rt_alloc_out e ( __out_name n ) ( __shape4 1 Kk H Wd ) )
    ? ( gkd_gemm . e kit yb ( __rt_fbuf text ) ( __rt_fbuf region ) ( __rt_fbuf text ) 0 Kk HW C 1.0 0.0 0 ) {} { ( __rt_op_fail `Einsum` ) }
}

@ rt_reducel2 inout EngineImpl e ONode n → v {
    : RTensor X ( __in e n 0 )
    : i ax ( rt_last X )
    : i outer / . X nelem ax
    : ( Vec i ) os ( vec_new [i] )
    : ~ i d 0
    ~ < d - ( rt_ndim X ) 1 { ( vec_push [i] os ( rt_dim X d ) ) = d + d 1 }
    ( vec_push [i] os 1 )
    : GkBuf yb ( rt_alloc_out e ( __out_name n ) os )
    ? ( gkd_reducel2 . e kit yb ( __rt_fbuf X ) outer ax ) {} { ( __rt_op_fail `ReduceL2` ) }
}

@ rt_clip inout EngineImpl e OGraph g ONode n → v {
    : RTensor X ( __in e n 0 )
    : ~ f lo - 0.0 1000000000.0
    : ~ f hi 1000000000.0
    // min/max are OPTIONAL inputs — an omitted one arrives as an empty
    // name ("" placeholder input), which must keep the default, not
    // read a nonexistent initializer as 0.0 (that clamped everything).
    ? > ( vec_len [String] . n inputs ) 1 {
        : s lon ( __rt_str_at . n inputs 1 )
        ? > ( nurl_str_len lon ) 0 { = lo ( __init_f32 g lon 0 ) } {}
    } {}
    ? > ( vec_len [String] . n inputs ) 2 {
        : s hin ( __rt_str_at . n inputs 2 )
        ? > ( nurl_str_len hin ) 0 { = hi ( __init_f32 g hin 0 ) } {}
    } {}
    : GkBuf yb ( rt_alloc_out e ( __out_name n ) ( __shape_copy_rt . X shape ) )
    ? ( gkd_clip . e kit yb ( __rt_fbuf X ) lo hi ) {} { ( __rt_op_fail `Clip` ) }
}

// Expand the last axis (broadcast a (...,1) tensor to the target shape).
@ rt_expand inout EngineImpl e OGraph g ONode n → v {
    : RTensor X ( __in e n 0 )
    : s shp_name ( __rt_str_at . n inputs 1 )
    : i nd ( __init_i64_len g shp_name )
    : i rep ( __init_i64 g shp_name - nd 1 )
    : i outer . X nelem
    : ( Vec i ) os ( vec_new [i] )
    : ~ i d 0
    ~ < d nd { ( vec_push [i] os ( __init_i64 g shp_name d ) ) = d + d 1 }
    : i prodos ( __prod os )
    : GkBuf yb ( rt_alloc_out e ( __out_name n ) os )
    ? ( gkd_expandlast . e kit yb ( __rt_fbuf X ) outer rep ) {} { ( __rt_op_fail `Expand` ) }
}

// Unsqueeze: insert size-1 axes — pure reshape (alias). New shape from the
// input's shape with 1s inserted at the `axes` positions.
@ rt_unsqueeze inout EngineImpl e OGraph g ONode n → v {
    : RTensor X ( __in e n 0 )
    : s ax_name ( __rt_str_at . n inputs 1 )
    : i a0 ( __init_i64 g ax_name 0 )
    : ( Vec i ) os ( vec_new [i] )
    : i nd ( rt_ndim X )
    : ~ i d 0
    ~ <= d nd {
        ? == d a0 { ( vec_push [i] os 1 ) } {}
        ? < d nd { ( vec_push [i] os ( rt_dim X d ) ) } {}
        = d + d 1
    }
    ( rt_put e ( __out_name n ) . X buf os )
}

// Upload `bytes` as the run's input `name`, with `shape`: a fresh device
// buffer of `dtype` the shape's size, F (nothing registered) when the
// shape is negative or overflows or `bytes` is shorter than the tensor.
@ __rt_input inout EngineImpl e s name ( Slice u ) bytes sink ( Vec i ) shape i dtype → b {
    : i width ? == dtype GK_I64 8 4
    : i n ( __rt_fits shape width ( slice_len [u] bytes ) )
    ? <= n 0 { ^ F } {}
    : GkBuf buf ( gk_dbuf_new . e kit n dtype )
    ? ( gk_dbuf_upload_bytes . e kit buf bytes ) {} { ^ F }
    ( rt_put e name buf shape )
    ^ T
}

// Elements in `shape` when every dim is >= 0 and the count fits in
// `bytes` at `width` bytes each; -1 otherwise (checked as it multiplies,
// so no product can wrap).
@ __rt_fits ( Vec i ) shape i width i bytes → i {
    : i cap / bytes width
    : ~ i p 1
    : ~ i k 0
    ~ < k ( vec_len [i] shape ) {
        : i d ( __dim_at shape k )
        ? < d 0 { ^ -1 } {}
        ? & > d 0 > p / cap d { ^ -1 } {}
        = p * p d
        = k + k 1
    }
    ^ p
}

// Run the graph on host input bytes (f32, little-endian) shaped `shape`
// (e.g. [1,3,416,416]; consumed — the value map keeps it). Returns the
// output tensor; an empty one (nelem 0) when `input` is shorter than the
// shape says, or a dim is negative, and nothing ran.
@ rt_run_shaped Engine h OGraph g ( Slice u ) input sink ( Vec i ) shape → RTensor {
    : ~ EngineImpl e ( locked_take [EngineImpl] . h l )
    ( _rt_set_graph e g )
    ( rt_load_inits e g )
    : ~ RTensor out ( _rt_none )
    ? ( __rt_input e ( string_data . g input_name ) input shape GK_F32 ) { = out ( _rt_run_nodes e g ) } {}
    ( locked_restore [EngineImpl] . h l e )
    ^ out
}

// The same from a GpuHost (gpu_host_alloc, filled with gpu_host_set_f32).
@ rt_run_host Engine h OGraph g GpuHost input sink ( Vec i ) shape → RTensor {
    ^ ( rt_run_shaped h g ( gpu_host_u8 input ) shape )
}

// Token run: the single input is an INT64 token matrix [nrow, ncol]
// (8-byte LE), uploaded as-is for the embedding Gather; one too small runs
// nothing (an empty tensor).
@ rt_run_tokens Engine h OGraph g ( Slice u ) tok i nrow i ncol → RTensor {
    : ~ EngineImpl e ( locked_take [EngineImpl] . h l )
    ( _rt_set_graph e g )
    ( rt_load_inits e g )
    : ~ RTensor out ( _rt_none )
    ? ( __rt_input e ( string_data . g input_name ) tok ( __shape2 nrow ncol ) GK_I64 ) { = out ( _rt_run_nodes e g ) } {}
    ( locked_restore [EngineImpl] . h l e )
    ^ out
}

@ rt_run_tokens_host Engine h OGraph g GpuHost tok i nrow i ncol → RTensor {
    ^ ( rt_run_tokens h g ( gpu_host_u8 tok ) nrow ncol )
}

// Two-input run (e.g. image + text embeddings for a promptable model),
// each f32 bytes holding its shape's worth; either one too small runs
// nothing (an empty tensor).
@ rt_run_two Engine h OGraph g s n1 ( Slice u ) h1 sink ( Vec i ) s1 s n2 ( Slice u ) h2 sink ( Vec i ) s2 → RTensor {
    : ~ EngineImpl e ( locked_take [EngineImpl] . h l )
    ( _rt_set_graph e g )
    ( rt_load_inits e g )
    : ~ RTensor out ( _rt_none )
    ? ( __rt_input e n1 h1 s1 GK_F32 ) {
        ? ( __rt_input e n2 h2 s2 GK_F32 ) { = out ( _rt_run_nodes e g ) } {}
    } {}
    ( locked_restore [EngineImpl] . h l e )
    ^ out
}

@ rt_run_two_host Engine h OGraph g s n1 GpuHost h1 sink ( Vec i ) s1 s n2 GpuHost h2 sink ( Vec i ) s2 → RTensor {
    ^ ( rt_run_two h g n1 ( gpu_host_u8 h1 ) s1 n2 ( gpu_host_u8 h2 ) s2 )
}

@ _rt_run_nodes inout EngineImpl e OGraph g → RTensor {
    // Chain every launch on the stream; one device sync at the end (the
    // CUDA stream serialises kernels, the CPU backend is synchronous).
    ( gk_autosync F )
    : ( Vec ONode ) nodes . g nodes
    : ~ i k 0
    ~ < k ( vec_len [ONode] nodes ) {
        ?? ( vec_get [ONode] nodes k ) {
            T nd → {
                : s op ( string_data . nd op_type )
                // Skip a node whose first input was never produced (e.g. the
                // segmentation branch hanging off the unsupported ConvTranspose):
                // running an op on an empty (dptr 0) tensor would do an illegal
                // device read and corrupt the whole CUDA context. Detection
                // (output0) doesn't depend on that branch.
                : s in0 ( __rt_str_at . nd inputs 0 )
                : b ready | == ( vec_len [String] . nd inputs ) 0 >= ( rt_find e in0 ) 0
                // Shape arithmetic first: Constant / Shape and any int
                // chain op whose data is host-side never touch the device.
                ? ( __rt_host_step e g nd ) {} {
                    ? ! ready {} {
                        ? ( streq2 op `Gemm` ) { ( rt_gemm e nd )
                        } ? ( streq2 op `Relu` ) { ( rt_relu e nd )
                        } ? ( streq2 op `Conv` ) { ( rt_conv e nd )
                        } ? ( streq2 op `ConvTranspose` ) { ( rt_convtranspose e nd )
                        } ? ( streq2 op `MaxPool` ) { ( rt_maxpool e nd )
                        } ? ( streq2 op `BatchNormalization` ) { ( rt_batchnorm e nd )
                        } ? ( streq2 op `LeakyRelu` ) { ( rt_leakyrelu e nd )
                        } ? ( streq2 op `Mul` ) { ( rt_binop e nd 0 )
                        } ? ( streq2 op `Add` ) { ( rt_binop e nd 1 )
                        } ? ( streq2 op `Sub` ) { ( rt_binop e nd 2 )
                        } ? ( streq2 op `Div` ) { ( rt_binop e nd 3 )
                        } ? ( streq2 op `Sigmoid` ) { ( rt_sigmoid e nd )
                        } ? ( streq2 op `Concat` ) { ( rt_concat e nd )
                        } ? ( streq2 op `Split` ) { ( rt_split e g nd )
                        } ? ( streq2 op `Slice` ) { ( rt_slice e g nd )
                        } ? ( streq2 op `Reshape` ) { ( rt_reshape e g nd )
                        } ? ( streq2 op `Resize` ) { ( rt_resize e g nd )
                        } ? ( streq2 op `Transpose` ) { ( rt_transpose e nd )
                        } ? ( streq2 op `Softmax` ) { ( rt_softmax e nd )
                        } ? ( streq2 op `MatMul` ) { ( rt_matmul e nd )
                        } ? ( streq2 op `Einsum` ) { ( rt_einsum e nd )
                        } ? ( streq2 op `ReduceL2` ) { ( rt_reducel2 e nd )
                        } ? ( streq2 op `Clip` ) { ( rt_clip e g nd )
                        } ? ( streq2 op `Expand` ) { ( rt_expand e g nd )
                        } ? ( streq2 op `Unsqueeze` ) { ( rt_unsqueeze e g nd )
                        } ? ( streq2 op `LayerNormalization` ) { ( rt_layernorm e nd )
                        } ? ( streq2 op `Erf` ) { ( rt_erf e nd )
                        } ? ( streq2 op `Gather` ) { ( rt_gather e g nd )
                        } ? ( streq2 op `GatherND` ) { ( rt_gathernd e nd )
                        } ? ( streq2 op `ArgMax` ) { ( rt_argmax e nd )
                        } ? ( streq2 op `Shape` ) {
                        } ? ( streq2 op `Range` ) {
                        } ? ( streq2 op `Squeeze` ) {
                        } { ( nurl_eprint `[onnx] unsupported op: ` ) ( nurl_eprint op ) ( nurl_eprint `\n` )
                        }
                    }
                }
            } F _ → {}
        }
        = k + k 1
    }
    ( gk_autosync T )
    : b _sync ( gk_sync . e kit )
    : i oi ( rt_find e ( string_data . g output_name ) )
    ^ ( rt_own ( rt_at e oi ) )
}

// Convenience for a 2-D (dense) input.
@ rt_run Engine h OGraph g ( Slice u ) input i in_rows i in_cols → RTensor {
    ^ ( rt_run_shaped h g input ( __shape2 in_rows in_cols ) )
}

// Download a tensor into a fresh host buffer — a GpuHost, released with
// its last owner (`gpu_host_get_f32` / `gpu_host_f32` read it). The tensor
// owns its device block, so one from an earlier run reads what that run
// computed; one with no buffer comes back empty. The bytes go straight
// into the pinned block (gk_dbuf_download_host): a GpuHost's memory is
// owned through an Arc, so writing it through a `( Slice u )` view of the
// payload is a change to frozen memory, which the borrow checker refuses.
@ rt_download Engine h RTensor t → GpuHost {
    : i n ? ( gk_buf_ok . t buf ) * ( gk_buf_len . t buf ) ( gk_buf_esz . t buf ) 0
    : GpuHost host ( gpu_host_alloc n )
    ? > n 0 { : b _ok ( gk_dbuf_download_host . h kit . t buf host ) } {}
    ^ host
}

// The model's SECOND output (segmentation proto) after a run — empty
// (nelem 0) if the model has no second output.
@ rt_output1 Engine h → RTensor {
    : ~ EngineImpl e ( locked_take [EngineImpl] . h l )
    : ~ RTensor out ( _rt_none )
    : s nm ( string_data . e output1_name )
    ? > ( nurl_str_len nm ) 0 {
        : i oi ( rt_find e nm )
        ? >= oi 0 { = out ( rt_own ( rt_at e oi ) ) } {}
    } {}
    ( locked_restore [EngineImpl] . h l e )
    ^ out
}

// Let go of `e` now rather than at the end of its owner's scope. The
// engine's last owner releases its device blocks, its value map and the
// device (the kit).
@ rt_close sink Engine e → v {}

// ── Kernel census ─────────────────────────────────────────────────────
//
// Every kernel this executor can launch, by issuing each gkd_* call the
// op handlers above make — once per variant the handler can select (Gemm
// with and without transB, dilated and plain Conv, both ArgMax input
// types, each elementwise op, …) — on `kit`. Run on a census kit
// (gk_open_census) nothing launches: the kit records each kernel's entry
// name and exact source from gpukit's own builders, taking the branches
// the static backend takes. tools/gen_static_kernels.nu turns that record
// into kernels_static.c, so the static / wasm kernel set is DERIVED from
// the executor and the kernel library, not mirrored from them; and
// tests/wgsl_census_test.nu holds the gpu package's WebGPU set (hand-written
// WGSL bodies) to the same record, name for name and parameter list for
// parameter list.
//
// Keep it in step with the handlers: a new gkd_* call above belongs here
// too. tests/census_test.nu fails when a wrapper the executor calls is
// missing from this function, and the static backend fails loudly ("kernel
// not in the linked set") on any kernel a static build lacks.
//
// The shapes are the smallest each wrapper accepts; buffers come from the
// census kit's own gk_dbuf_new (owned host memory no kernel reads). Returns the
// number of calls the kit REJECTED — 0 on success; a rejection means a
// wrapper's validation changed under this census and it must follow.
@ __cz_f GpuKit kit i n → GkBuf { ^ ( gk_dbuf_new kit n GK_F32 ) }

@ __cz_i GpuKit kit i n → GkBuf { ^ ( gk_dbuf_new kit n GK_I64 ) }

@ __cz_ok b ok s what → i {
    ? ok { ^ 0 } {}
    ( nurl_eprint `[onnx census] gpukit rejected: ` ) ( nurl_eprint what ) ( nurl_eprint `\n` )
    ^ 1
}

@ rt_kernel_census GpuKit kit → i {
    : ~ i bad 0
    // Gemm (alpha/beta/bias, both transB), MatMul / Einsum (transB 0)
    = bad + bad ( __cz_ok ( gkd_gemm kit ( __cz_f kit 6 ) ( __cz_f kit 8 ) ( __cz_f kit 12 ) ( __cz_f kit 3 ) 1 2 3 4 1.0 1.0 0 ) `gemm` )
    = bad + bad ( __cz_ok ( gkd_gemm kit ( __cz_f kit 6 ) ( __cz_f kit 8 ) ( __cz_f kit 12 ) ( __cz_f kit 3 ) 1 2 3 4 1.0 1.0 1 ) `gemm transB` )
    // batched MatMul
    = bad + bad ( __cz_ok ( gkd_bmm kit ( __cz_f kit 12 ) ( __cz_f kit 16 ) ( __cz_f kit 24 ) 2 2 4 3 1 1 ) `bmm` )
    // Conv: dilation 1 (the specialised body) and dilated
    = bad + bad ( __cz_ok ( gkd_conv2d_dil kit ( __cz_f kit 32 ) ( __cz_f kit 32 ) ( __cz_f kit 36 ) ( __cz_f kit 2 ) 1 2 4 4 2 3 3 4 4 1 1 1 1 1 1 ) `conv2d` )
    = bad + bad ( __cz_ok ( gkd_conv2d_dil kit ( __cz_f kit 8 ) ( __cz_f kit 32 ) ( __cz_f kit 36 ) ( __cz_f kit 2 ) 1 2 4 4 2 3 3 2 2 1 1 1 1 2 2 ) `conv2d dilated` )
    // ConvTranspose: stride = kernel, no pad (the exact-upsample body) and
    // the general one
    = bad + bad ( __cz_ok ( gkd_convtranspose2d kit ( __cz_f kit 32 ) ( __cz_f kit 4 ) ( __cz_f kit 8 ) ( __cz_f kit 2 ) 1 1 2 2 2 2 2 4 4 0 0 2 2 ) `convtranspose2d upsample` )
    = bad + bad ( __cz_ok ( gkd_convtranspose2d kit ( __cz_f kit 18 ) ( __cz_f kit 4 ) ( __cz_f kit 18 ) ( __cz_f kit 2 ) 1 1 2 2 2 3 3 3 3 1 1 2 2 ) `convtranspose2d` )
    = bad + bad ( __cz_ok ( gkd_maxpool2d kit ( __cz_f kit 8 ) ( __cz_f kit 32 ) 2 4 4 2 2 2 2 2 2 0 0 ) `maxpool2d` )
    = bad + bad ( __cz_ok ( gkd_batchnorm kit ( __cz_f kit 8 ) ( __cz_f kit 8 ) ( __cz_f kit 2 ) ( __cz_f kit 2 ) ( __cz_f kit 2 ) ( __cz_f kit 2 ) 2 4 0.00001 ) `batchnorm` )
    // activations / maps
    = bad + bad ( __cz_ok ( gkd_relu kit ( __cz_f kit 4 ) ( __cz_f kit 4 ) ) `relu` )
    = bad + bad ( __cz_ok ( gkd_sigmoid kit ( __cz_f kit 4 ) ( __cz_f kit 4 ) ) `sigmoid` )
    = bad + bad ( __cz_ok ( gkd_leakyrelu kit ( __cz_f kit 4 ) ( __cz_f kit 4 ) 0.1 ) `leakyrelu` )
    = bad + bad ( __cz_ok ( gkd_clip kit ( __cz_f kit 4 ) ( __cz_f kit 4 ) 0.0 6.0 ) `clip` )
    = bad + bad ( __cz_ok ( gkd_erf kit ( __cz_f kit 4 ) ( __cz_f kit 4 ) ) `erf` )
    = bad + bad ( __cz_ok ( gkd_layernorm kit ( __cz_f kit 8 ) ( __cz_f kit 8 ) ( __cz_f kit 4 ) ( __cz_f kit 4 ) 2 4 0.00001 ) `layernorm` )
    = bad + bad ( __cz_ok ( gkd_softmax_ax kit ( __cz_f kit 8 ) ( __cz_f kit 8 ) 1 4 2 ) `softmax_ax` )
    // broadcast elementwise, every op the handler maps
    : ~ i op 0
    ~ < op RT_EW_OPS {
        : ( Vec i ) od ( vec_new [i] ) ( vec_push [i] od 2 ) ( vec_push [i] od 3 )
        : ( Vec i ) ast ( vec_new [i] ) ( vec_push [i] ast 3 ) ( vec_push [i] ast 1 )
        : ( Vec i ) bst ( vec_new [i] ) ( vec_push [i] bst 1 ) ( vec_push [i] bst 0 )
        = bad + bad ( __cz_ok ( gkd_ew_bc kit ( rt_ew_name op ) ( rt_ew_sym op ) ( __cz_f kit 6 ) ( __cz_f kit 6 ) ( __cz_f kit 2 ) od ast bst ) ( rt_ew_name op ) )
        = op + op 1
    }
    // data movement
    = bad + bad ( __cz_ok ( gkd_slice_ax kit ( __cz_f kit 4 ) ( __cz_f kit 8 ) 2 2 1 4 1 ) `slice_ax` )
    = bad + bad ( __cz_ok ( gkd_copy_ax kit ( __cz_f kit 8 ) ( __cz_f kit 4 ) 2 2 1 4 1 ) `copy_ax` )
    : ( Vec i ) pd ( vec_new [i] ) ( vec_push [i] pd 2 ) ( vec_push [i] pd 3 )
    : ( Vec i ) pp ( vec_new [i] ) ( vec_push [i] pp 1 ) ( vec_push [i] pp 0 )
    = bad + bad ( __cz_ok ( gkd_perm kit ( __cz_f kit 6 ) ( __cz_f kit 6 ) pd pp ) `perm` )
    = bad + bad ( __cz_ok ( gkd_resize_bilinear kit ( __cz_f kit 16 ) ( __cz_f kit 4 ) 1 2 2 4 4 0 ) `resize_bilinear` )
    = bad + bad ( __cz_ok ( gkd_resize_nn kit ( __cz_f kit 16 ) ( __cz_f kit 4 ) 1 2 2 4 4 2 2 ) `resize_nn` )
    = bad + bad ( __cz_ok ( gkd_expandlast kit ( __cz_f kit 6 ) ( __cz_f kit 2 ) 2 3 ) `expandlast` )
    // reductions / index selection
    = bad + bad ( __cz_ok ( gkd_reducel2 kit ( __cz_f kit 2 ) ( __cz_f kit 8 ) 2 4 ) `reducel2` )
    = bad + bad ( __cz_ok ( gkd_argmax kit ( __cz_i kit 2 ) ( __cz_f kit 8 ) 2 4 ) `argmax f32` )
    = bad + bad ( __cz_ok ( gkd_argmax kit ( __cz_i kit 2 ) ( __cz_i kit 8 ) 2 4 ) `argmax i64` )
    = bad + bad ( __cz_ok ( gkd_gather kit ( __cz_f kit 4 ) ( __cz_f kit 8 ) ( __cz_i kit 2 ) 1 4 2 2 ) `gather` )
    = bad + bad ( __cz_ok ( gkd_eos_gather kit ( __cz_f kit 6 ) ( __cz_f kit 12 ) ( __cz_i kit 4 ) 2 2 3 ) `eos_gather` )
    ^ bad
}
