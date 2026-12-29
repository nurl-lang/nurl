// packages/nurllama/src/model.nu — the llama-architecture forward pass.
//
// Loads a GGUF model onto the device (CUDA, or the CPU/OpenMP backend
// via NURL_GPU=cpu — same kernels either way) and runs autoregressive
// decode with a device-resident KV cache:
//
//   ( llm_open path n_ctx )   → !Llm String
//   ( llm_eval m token pos )  → v        one decode step; logits land in
//                                        the reused host buffer
//   ( llm_logit m i )         → f        read logit i of the last eval
//   ( llm_n_vocab m ) ( llm_tok m )      the model's tokenizer rides along
//   Llm is a handle: its last owner releases the weights, the KV cache
//   and the device context; ( llm_close m ) is an optional early release.
//
// Weights stay QUANTISED on the device: a matvec whose weight type has
// a device kernel (F32/F16/Q4_0/Q5_0/Q5_1/Q8_0/Q3_K/Q4_K/Q5_K/Q6_K/IQ4_NL/
// IQ4_XS) uploads the GGUF bytes
// verbatim and decodes each block inside the matmul, so a Q4_K model
// needs ~7× less device memory than its f32 expansion (and the
// memory-bound matvec reads ~7× fewer bytes). Any other type falls
// back to host dequantisation through gguf_dequant — correctness
// first, always. Activations, KV cache and logits are f32.
//
// The token embedding is dequantised host-side once (its rows upload
// one at a time), which costs host RAM but no device memory.
// The prompt is processed in CHUNKS: the matmuls run over up to
// LM_CHUNK positions at once, so a 300-token prompt costs a few hundred
// kernel launches instead of a few tens of thousands, and each weight is
// read once per chunk instead of once per token. Attention still runs
// per position (it is not the bottleneck, and the causal window differs
// per position anyway) — over a cache the same chunk already filled.
//
// Architectures: the llama shape — RMSNorm → GQA attention with
// NORM-style RoPE → SwiGLU FFN, residuals around both — which `llama`
// and `qwen2` both are. Hyperparameters are read under the model's own
// key prefix (`llama.*` / `qwen2.*`), and qwen2's per-layer Q/K/V
// biases are applied when present (llama models simply have none).
// `qwen3` is that same shape with two differences, both already
// tensor-driven: it drops the Q/K/V biases, and it RMSNorms every head's
// Q and K vector before the rotation (`attn_q_norm`/`attn_k_norm`, the
// per-head norm gemma3 introduced). Nothing about it is special-cased
// beyond the NEOX rotary style — a weight that is absent is simply not
// applied.
// `qwen35` (Qwen3.5, Qwen3.8) is a hybrid: Gated DeltaNet layers with a
// recurrent state and a causal conv, and every fourth layer gated full
// attention with a partial rotary (__lm_q35_mix, kernels.nu's lk_ssm_conv
// / lk_deltanet / lk_gnorm). `qwen35moe` (Qwen3.5/3.6-35B-A3B and the
// larger MoE ones) is that hybrid with a MoE block in place of the dense
// FFN: softmax-routed experts beside a sigmoid-gated shared expert
// (__lm_q35_moe), its MTP block likewise.
// `glm-dsa` (GLM-5.x) is MLA attention, run absorbed (__lm_mla_mix: every
// head attends one shared [latent | rope] cache row), DeepSeek sparse
// attention (the lightning indexer's top-k selection) and the llada2 MoE.
// `nemochonk` (Mistral's NemoChonk) carries three residual streams with
// constant weights; of its layers most have a recurrent mixer, a Gated
// DeltaProduct (nckern.nu), the others attention of many query heads over
// one KV head, without a rotary, to the keys a lightning indexer picks; an
// FFN is ReLU², and a MoE layer's routed experts work in a narrower latent
// space and read the streams as they were before the mixer (__lm_nc_block).
// Tied-embedding models (no output.weight) reuse token_embd as the
// output projection.
//
// Device memory is gpukit's: every weight, cache and scratch buffer is a
// GkBuf (a weight also as its GGUF bytes, GkBBuf) and every kernel a checked
// one (kernels.nu). Nothing here handles a device address.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/floatbits.nu`
$ `stdlib/std/float.nu`
$ `deps/gguf/src/gguf.nu`
$ `deps/gguf/src/dequant.nu`
$ `deps/safetensor/src/safetensor.nu`
$ `hfmodel.nu`
$ `split.nu`
$ `exl3.nu`
$ `stdlib/ext/env.nu`
$ `stdlib/std/time.nu`
$ `stdlib/std/panic.nu`
$ `deps/gpu/src/gpu.nu`
$ `deps/gpukit/src/gpukit.nu`
$ `deps/gpukit/src/dev.nu`
$ `kernels.nu`
$ `gemm8.nu`
$ `nckern.nu`
$ `dorykern.nu`
$ `fattn_tc.nu`
$ `experts.nu`
$ `lahead.nu`
$ `wstream.nu`
$ `pbf.nu`
$ `dflash.nu`
$ `ple.nu`
$ `tokenizer.nu`
$ `stdlib/std/arc.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/sysinfo.nu`
$ `stdlib/std/pfile.nu`
$ `stdlib/core/slice.nu`

// A weight and the byte offset where it starts inside its tensor — a row
// RANGE of a fused tensor (phi3's attn_qkv, ffn_up) or one MoE expert.
: LmW { LkW w i off }

// One recorded evaluation: its launches, the call shape they were recorded
// for (count positions, causal or not, logits mode), and the launches
// whose scalars move with the position — every RoPE (pos0), every cache
// append (its offset: pos0 times that cache's row width, `copyw`), every
// attention (npos0, two launches) and every other launch that reads npos0
// (the DSA indexer's, one each).
: LmPlan {
    ( Vec GkLaunch ) l
    i count
    b causal
    i mode
    ( Vec i ) rope
    ( Vec i ) copy
    ( Vec i ) copyw
    ( Vec i ) attn
    ( Vec i ) npos
    ( Vec i ) sin
    b prm  // recorded with PRM: its replays upload PRM and patch nothing
    b gtry  // (prm) CUDA graph captures are still worth trying
    // Across a layer split (LmDev): where the launches change device —
    // launch index `cut[k]`, after which `cdst[k]` (on device `cdev[k]`) takes
    // a copy of `csrc[k]` — and, replayed as graphs, one graph a segment,
    // once captured (grs[0] runs from the plan's first launch, on device
    // dev0; one device: one segment, one graph).
    ( Vec i ) cut
    ( Vec i ) cdev
    ( Vec GkBuf ) cdst
    ( Vec GkBuf ) csrc
    i dev0
    ( Vec GpuGraph ) grs
    b sp  // (qwen4exp) recorded past QSA's budget: it selects keys
    i tk  // (mode 4) the top-k its launches were recorded with
}

// Qwen4's activation scratch on one device (LmDev's, like the rest):
// the hyper-connection mixer's and PLE's rows, and QSA's selection.
: LmQ4S {
    GkBuf embin  // LM_CHUNK × n_embd: the token rows, before they become the streams
    GkBuf hcn  // LM_CHUNK × hc × n_embd: the normed streams
    GkBuf hcg  // …the mixing gate
    GkBuf hcli  // LM_CHUNK × (hc_lr + hc): [lo | inj] before lk_hc_act
    GkBuf hclo  // LM_CHUNK × hc_lr
    GkBuf hcinj  // LM_CHUNK × hc
    GkBuf sgd  // LM_CHUNK: the shared expert's gate logit
    GkBuf pkd  // LM_CHUNK × hc × n_embd: PLE's key, its norm, the gated value, its norm
    GkBuf pkn
    GkBuf pqn
    GkBuf pgv
    GkBuf pgn
    GkBuf pvd  // LM_CHUNK × n_embd: PLE's value
    GkBuf qisc  // LM_CHUNK × maxblk: QSA's block scores
    GkBuf qscr  // …quickselect's scratch
    GkBuf qidx  // LM_CHUNK × (lmax + 1): the key lists
    GkBuf iqn  // LM_CHUNK × idx_nh × idx_hd: the indexer's normed queries
    GkBuf xperm  // i64, LM_CHUNK × n_expert_used: a chunk's assignments by expert (lk_moe_sort)
    GkBuf xseg  // i64, n_expert + 1: each expert's segment
    GkBuf xtoff  // i64, n_expert + 1: the GEMM tiles before each expert's
}

@ __lm_q4s_none → LmQ4S {
    ^ @ LmQ4S { ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 )
        ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 )
        ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 )
        ( gk_buf_none GK_I64 ) ( gk_buf_none GK_I64 ) ( gk_buf_none GK_I64 ) }
}

// What NemoChonk has beside the fields it shares (LlmImpl): constants, and a
// weight a layer (none where the layer has no such part).
: LmNc {
    b on
    f lim  // ReLU²'s tanh clamp (lk_relu2)
    i r  // the delta rules of a position (lk_gdp)
    f dmin  // the least exponent of a decay (0: none)
    // a layer's stream weights: reading for the mixer, its output's, the
    // mixing matrix after it; the same for the FFN; reading for the experts
    // (hc, hc, hc², hc, hc, hc², hc floats)
    ( Vec GkBuf ) hcw
    GkBuf hco  // … and the output's reading
    ( Vec GkBuf ) iqn_w  // the indexer's query norm, over the layer's input
    ( Vec GkBuf ) iqn_b
    ( Vec LmW ) lat_d  // into the experts' latent space …
    ( Vec LmW ) lat_u  // … and out of it
    ( Vec GkBuf ) lat_n  // the experts' sum's norm in it
    ( Vec i ) ff  // a dense layer's FFN width (LlmImpl.n_ff: the widest of any)
}

@ __lm_nc_none → LmNc {
    ^ @ LmNc { F 0.0 1 0.0 ( vec_new [GkBuf] ) ( gk_buf_none GK_F32 ) ( vec_new [GkBuf] ) ( vec_new [GkBuf] ) ( vec_new [LmW] ) ( vec_new [LmW] ) ( vec_new [GkBuf] ) ( vec_new [i] ) }
}

// What a looped model (dory2) has beside the fields it shares: `n_in` layers,
// `n_rec` that a position passes `loops` times, and the rest. The engine's
// layers are the passes — n_in + loops · n_rec + the rest of them, states and
// KV rows each its own — and a pass reads the weights of the layer it is of
// (`phys`). The layers that loop and those behind them are conditioned on the
// loop: a scale, a shift and a gate a pass, and a low-rank adapter's gate, all
// found at load.
: LmDo {
    b on
    i loops  // the most the engine keeps states for …
    i run  // … and what this sequence runs (llm_set_loops)
    i def  // … unless told otherwise
    i max_loops  // the most the model was trained for
    i n_in
    i n_rec
    i n_phys
    i cond  // the width of the conditioning vector
    i rank  // … and of the adapters (0: none)
    b mix  // is the input layers' output mixed in where a loop starts?
    b last  // KV rows are the last loop's alone
    ( Vec i ) at  // of a layer: where its conditioning's rows begin in cs, ct, cg, ca (__lm_do_row)
    // The model drafts for itself: `nd` more passes behind the first `main`,
    // one through every layer, are the model at one loop. They keep recurrent
    // states and KV rows of their own, but for the input layers' rows, which
    // are the same. This chain reads a sequence only when asked to
    // (llm_self_fill), and goes back to where a draft was refused by a copy of
    // its states from before each draft.
    i main
    i nd
    GkBuf ds  // its states, a layer after another: conv, then S
    GkBuf dk  // LM_DO_KEPT copies of them
    ( Vec i ) dtag  // the position each copy is of (−1: none)
    i dnext  // the copy to write over next
    i dpos  // the position it goes on from (−1: its states are nobody's)
    ( Vec i ) dtok  // the tokens it has read …
    ( Vec i ) toks  // … and the sequence's
    ( Vec i ) kind  // of a pass: 42 `*` attention, 77 `M` the recurrent mixer, 45 `-` an FFN
    ( Vec i ) phys
    // a row a loop of every number of loops there can be (__lm_do_nth), or
    // one a number for a layer behind them
    ( Vec GkBuf ) cs  // its norm's gain · the scale (an input layer's one row: the gain)
    ( Vec GkBuf ) ct  // … the shift
    ( Vec GkBuf ) cg  // … the gate on its output
    ( Vec GkBuf ) ca  // … the adapter's gate
    ( Vec LmW ) adn  // the adapter: down to `rank` …
    ( Vec LmW ) aup  // … and up again
    ( Vec GkBuf ) es  // … likewise a loop: its entry norm's gain · scale, …
    ( Vec GkBuf ) et  // … shift, …
    ( Vec GkBuf ) eu  // … the input layers' share, …
    ( Vec GkBuf ) ex  // … and how far its exit goes
    LmW su  // the exit's own gate, over what the loop was given
    GkBuf su_b
    GkBuf first  // LM_CHUNK × n_embd: the input layers' output …
    GkBuf state  // … what the loops have made of it …
    GkBuf inp  // … and what this one was given
    GkBuf ad  // LM_CHUNK × rank
}

// The copies a draft chain keeps of its states: before each draft of a step,
// and (the last) at the main model's snapshot.
: i LM_DO_KEPT 6

@ __lm_do_none → LmDo {
    ^ @ LmDo { F 0 0 0 0 0 0 0 0 0 F F ( vec_new [i] ) 0 0 ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 ) ( vec_new [i] ) 0 -1 ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [GkBuf] ) ( vec_new [GkBuf] ) ( vec_new [GkBuf] ) ( vec_new [GkBuf] )
        ( vec_new [LmW] ) ( vec_new [LmW] ) ( vec_new [GkBuf] ) ( vec_new [GkBuf] ) ( vec_new [GkBuf] ) ( vec_new [GkBuf] ) ( __lm_w_none ) ( gk_buf_none GK_F32 )
        ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 ) }
}

// One device's share of a model split across several (llm_open with more
// than one device): the kit, and everything an evaluation allocates per
// device — its weights' arena and small-block chunk, the per-replay scalars,
// the activation scratch, the batched MoE's tables, the EXL3 codebooks and
// the RoPE frequency factors. LlmImpl's fields of the same names are the
// CURRENT device's (cur_dev): a layer's launches are recorded with them, and
// moving to a layer on another device swaps the set in (__lm_dev_use). On one
// device there is no LmDev at all and nothing is ever swapped.
: LmDev {
    GpuKit kit
    i nsm
    GkBuf prm
    GkBuf arena
    i arena_off
    i arena_len
    GkBuf chunk
    i chunk_off
    i chunk_len
    GkBuf xd
    GkBuf xnd
    GkBuf qd
    GkBuf kd
    GkBuf vd
    GkBuf aod
    GkBuf tmpd
    GkBuf qn2d
    GkBuf kn2d
    GkBuf tn2d
    GkBuf gd
    GkBuf ud
    GkBuf scored
    GkBuf fpart
    GkBuf ones
    GkBuf qkvd
    GkBuf convd
    GkBuf zd
    GkBuf betad
    GkBuf alphad
    GkBuf dnd
    GkBuf dnn
    GkBuf qgd
    GkBuf gated
    GkBuf dnsc
    GkBuf qad
    GkBuf qrd
    GkBuf iqd
    GkBuf ikd
    GkBuf ikn
    GkBuf iwd
    GkBuf iscd
    GkBuf seld
    GkBuf headid
    GkBuf x8q
    GkBuf x8d
    GkBuf g8q
    GkBuf g8d
    GkBuf g8s
    GkBuf g8q2
    GkBuf g8d2
    GkBuf g8s2
    GkBuf g8p
    GkBuf rlogitsd
    GpuHost router_host
    GkBuf moe_outd
    GkBuf moe_expid
    GkBuf moe_wts
    GkBuf moe_gate
    GkBuf moe_up
    GkBuf moe_downb
    GkBuf bias_all
    GkBuf escale_all
    GkBuf moe_y
    GkBuf nco
    b exl3_on
    Exl3Luts exl3
    GkBuf exl3_aux
    GkBuf rff
    LmQ4S q4s
    GkBuf rtab
}

: i LM_EMB_SLOTS 1024

// The plans kept: a prompt's chunk and remainder, decode, and a
// speculative step's shapes — the verification, and the MTP block at 1 …
// LM_MTP_MAX + 1 rows (with four, the step evicted and re-recorded a plan
// every time).
: i LM_PLANS 16

@ __lm_w_none → LmW { ^ @ LmW { ( lk_w_none ) 0 } }

@ __lm_w_ok LmW w → b { ^ ( lk_w_ok . w w ) }

// A decode step's PLE rows: the kernels read them in the host's memory. A
// thread reads them from the moment the token is known; the step starts without
// them, and waits for them where the layer that reads them is launched
// (__lm_ple_late).
: PleStep {
    GpuPinned mem  // LM_MTP_MAX + 1 positions' rows, as the file has them
    GkBuf buf  // … as the kernels read them (none: they go up before the step)
    i waited  // how long the last prompt stood still for its rows, ns
}

: LlmImpl {
    GpuKit kit
    b warp  // the CUDA kernel shapes (warp shuffles): F on the CPU backend
    Tok tok
    i n_embd
    i n_layer
    i n_head
    i n_kv
    i head_dim
    i n_ff
    i n_vocab
    i n_ctx
    i rope_dim
    i rope_style
    f eps
    f rope_base
    // gemma: the attention projections do NOT have to land back on n_embd —
    // gemma3-270m has n_embd 640, 4 heads and head_dim 256, so q is 1024 wide
    // and `wo` maps 1024 → 640. q_dim is nh*head_dim, never assumed = n_embd.
    i q_dim
    f embd_scale
    f attn_scale
    b ffn_gelu
    i swa_window
    i swa_period
    f rope_base_swa
    // ── llada2 (diffusion MoE) ──────────────────────────────────────
    // bidir: attention is NOT causal — the diffusion decode evaluates a
    // whole block window at once and every query sees the full window.
    b bidir
    i mask_id
    i first_dense
    i n_expert
    i n_expert_used
    i n_group
    i n_group_used
    i moe_ff
    i shexp_ff
    f route_scale
    b weights_norm
    ( Vec LmW ) gate_inp
    ( Vec f ) exp_bias
    ( Vec LmW ) gate_exps
    ( Vec LmW ) up_exps
    ( Vec LmW ) down_exps
    ( Vec LmW ) gate_shexp
    ( Vec LmW ) up_shexp
    ( Vec LmW ) down_shexp
    GkBuf rlogitsd
    GpuHost router_host
    GkBuf moe_outd
    // batched-MoE scratch: the assignment table (expert id — i64 — and
    // weight per (position, selected-expert) pair) and the expert
    // hidden/down buffers
    GkBuf moe_expid
    GkBuf moe_wts
    GkBuf moe_gate
    GkBuf moe_up
    GkBuf moe_downb
    // all layers' expert bias as f32 on the device (n_layer · n_expert),
    // read at offset L · n_expert by the on-device router
    GkBuf bias_all
    Gguf gg
    // A SECOND weight source: the same model, in the container Hugging Face
    // ships it in. The GGUF still supplies the hyperparameters and the
    // tokenizer; the tensors come from here when there is one (T): the
    // --weights file, or a checkpoint directory's shards (hfmodel.nu —
    // its GGUF then holds only metadata).
    // This is how the safetensor reader is proven: run the same model from
    // both containers and require the logits to agree.
    ? StSet st
    b st_norm_add1
    i st_embd  // the embedding's handle in `st` (stset_find), -1 = none
    i embd_idx
    ( Vec u ) embd_host
    i dev_bytes  // device memory the model holds (NURLLAMA_VERBOSE)
    b alloc_failed  // a device allocation came back empty while loading
    ( Vec GkBuf ) attn_norm
    ( Vec GkBuf ) q_norm  // none where the model has none
    ( Vec GkBuf ) k_norm
    ( Vec GkBuf ) post_attn_norm
    ( Vec GkBuf ) post_ffn_norm
    ( Vec GkBuf ) bq  // qwen2's Q/K/V biases (none elsewhere)
    ( Vec GkBuf ) bk
    ( Vec GkBuf ) bv
    ( Vec LmW ) wq
    ( Vec LmW ) wk
    ( Vec LmW ) wv
    ( Vec LmW ) wo
    ( Vec GkBuf ) ffn_norm
    ( Vec LmW ) w_gate
    ( Vec LmW ) w_down
    ( Vec LmW ) w_up
    GkBuf out_norm
    LmW w_output
    ( Vec GkBuf ) kcache
    ( Vec GkBuf ) vcache
    GkBuf xd
    GkBuf xnd
    GkBuf qd
    GkBuf kd
    GkBuf vd
    GkBuf aod
    GkBuf tmpd
    // rmsnorm reads the whole row to form its sum of squares, so it can never
    // write back into its own input: another block would already have
    // overwritten the row under it. gemma's Q/K and post-block norms
    // therefore need somewhere to land.
    GkBuf qn2d
    GkBuf kn2d
    GkBuf tn2d
    GkBuf gd
    GkBuf ud
    GkBuf scored
    GkBuf logitsd
    GpuHost logits_host
    // greedy argmax + confidence per window position (device + host)
    GkBuf amid_d  // i64 ids
    GkBuf amprob_d
    ( Vec i ) amid_v
    GpuHost amprob_h
    // The recorded evaluations (__lm_eval_core), the oldest first: one per
    // call shape — a prompt alternates a full chunk and its
    // remainder, then decode is one position — and, while __lm_emit
    // records one, where in it the position-dependent scalars sit.
    ( Vec LmPlan ) plans
    ( Vec i ) pl_rope
    ( Vec i ) pl_copy
    ( Vec i ) pl_attn
    // coarse phase profiler (NURLLAMA_PROF): sync+timer per phase
    b prof_on
    i prof_attn_ns
    i prof_moe_ns
    i prof_shexp_ns
    i prof_dense_ns
    i prof_out_ns
    // ── qwen35 (Qwen3.5, Qwen3.8): Gated DeltaNet + gated attention ─────
    // Three layers of every `full_every` are linear attention with a
    // recurrent state; the last of each group is full attention whose query
    // projection carries an output gate. The recurrent and conv states
    // summarise every position seen so far and cannot be rewound: a call
    // must start at 0 (they reset) or continue where the last one stopped.
    b hybrid
    i full_every
    i ssm_kconv
    i ssm_dk
    i ssm_nk
    i ssm_nv
    i ssm_dv
    i ssm_pos  // positions the states hold
    ( Vec LmW ) ssm_qkv
    ( Vec LmW ) ssm_z
    ( Vec LmW ) ssm_beta
    ( Vec LmW ) ssm_alpha
    ( Vec LmW ) ssm_out
    ( Vec GkBuf ) ssm_conv
    ( Vec GkBuf ) ssm_dt
    ( Vec GkBuf ) ssm_a
    ( Vec GkBuf ) ssm_norm
    ( Vec GkBuf ) conv_state
    ( Vec GkBuf ) rec_state
    GkBuf qkvd  // the qkv projection, per position [q | k | v]
    GkBuf convd  // …after the conv
    GkBuf zd  // the output gate's projection
    GkBuf betad
    GkBuf alphad
    GkBuf dnd  // the delta rule's output
    GkBuf dnn  // …normed and gated
    GkBuf qgd  // a gated attention layer's [q | gate] projection
    GkBuf gated  // …its gate
    // ── glm-dsa (GLM-5.x): MLA attention + the DSA lightning indexer ────
    // Attention runs in the ABSORBED form: each head's query nope part goes
    // through that head's k_b into the latent space, so every head attends
    // ONE shared cache row per position, [kv_lora latent | rope k] —
    // multi-query attention with head_dim = kv_lora + rope — and the
    // attention output (a latent per head) comes back through that head's
    // v_b. head_dim / n_kv are those of the absorbed form (the GGUF's
    // key_length and head_count_kv = 1); qk_nope and v_mla those of a head
    // before absorption.
    b mla
    i q_lora
    i kv_lora
    i qk_nope
    i v_mla
    i idx_nh
    i idx_hd
    i idx_topk
    f idx_eps
    ( Vec LmW ) wq_a
    ( Vec GkBuf ) q_a_norm
    ( Vec LmW ) wkv_a
    ( Vec GkBuf ) kv_a_norm
    ( Vec LmW ) wk_b
    ( Vec LmW ) wv_b
    // the indexer, on a "full" layer only (none on a "shared" one, which
    // attends the selection its last full layer made)
    ( Vec LmW ) idx_qb
    ( Vec LmW ) idx_k
    ( Vec GkBuf ) idx_kn_w
    ( Vec GkBuf ) idx_kn_b
    ( Vec LmW ) idx_proj
    ( Vec GkBuf ) idx_kcache  // n_ctx × idx_hd: the indexer's rotated keys
    GkBuf qad  // count × q_lora: the q_a projection
    GkBuf qrd  // …normed: q_b's input and the indexer's query input
    GkBuf iqd  // count × idx_nh × idx_hd: indexer queries
    GkBuf ikd  // count × idx_hd: indexer keys…
    GkBuf ikn  // …normed
    GkBuf iwd  // count × idx_nh: the indexer's per-head weights
    GkBuf iscd  // count × n_ctx: index scores
    // count × n_ctx: the keys each position attends (lk_dsa_select); one
    // float, never read, where there is no indexer
    GkBuf seld
    GkBuf headid  // i64, LM_CHUNK × n_head: the head of each (position, head)
    ( Vec i ) pl_copyw
    ( Vec i ) pl_npos
    // The ids that end a generation: end-of-sequence, end-of-turn and
    // end-of-message (tokenizer.ggml.eos / eot / eom_token_id), and every
    // token spelled as one of the dialects' turn ends (__lm_eog_texts), as
    // llama.cpp's llama_vocab_is_eog reads them. GLM ends its turn with
    // `<|user|>` (its eot), not its eos.
    ( Vec i ) eog
    // EXL3 linears (exl3.nu), whatever the architecture: the codebook
    // tables and the scratch every EXL3 matvec rotates through, made with
    // the first such weight
    b exl3_on
    Exl3Luts exl3
    GkBuf exl3_aux
    // the routed experts' device cache when they are streamed (experts.nu)
    LmExp xc
    // CUDA, a plain (not MLA) KV cache: rows as f16 pairs in byte buffers,
    // attended by lk_fattn — half the cache, and no score matrix (that is
    // chunk · heads · n_ctx floats, 1.6 GB at a 27B model's 262k context)
    b kv16
    i kvt  // the cache rows (kv16): 16 f16, 8 q8, 4 q4 (lk_kv_row_bytes)
    GkBuf fpart  // lk_fattn's partials
    // a copy of the DeltaNet layers' states at position snap_pos (-1: none)
    // — what a server resumes a conversation from (llm_snap_save / _restore)
    ( Vec GkBuf ) snap_conv
    ( Vec GkBuf ) snap_rec
    i snap_pos
    // qwen35's multi-token-prediction block (the file's nextn layer), loaded
    // as layer mtp_L (-1: none) behind the main ones, with its own KV cache:
    // a draft model riding on the main one (llm_mtp_draft)
    i mtp_L
    LmW mtp_eh  // eh_proj: [enorm(embedding) | hnorm(h)] → n_embd
    GkBuf mtp_enorm
    GkBuf mtp_hnorm
    GkBuf mtp_shn  // shared_head_norm
    GkBuf hn  // LM_CHUNK rows of h: the main model's rows of its last evaluation (qwen35: output-normed; qwen4exp: its hc streams, xw wide)
    GkBuf mtp_hin  // LM_CHUNK rows of h: the MTP block's h input rows (copied in per call)
    GkBuf mtp_hout  // one row of h: the MTP block's last output row (a chained draft's h)
    GkBuf mtp_hcat  // LM_CHUNK × 2·n_embd (qwen4exp: a stream's each)
    // a verification step's DeltaNet states after each of its positions but
    // the last (LM_MTP_MAX slots a layer), so it can stop at any of them
    ( Vec GkBuf ) conv_slots
    ( Vec GkBuf ) rec_slots
    b spec_keep  // the evaluation being recorded fills the slots
    i last_count  // positions of the last main-model evaluation (its h rows)
    b mtp_fill  // prefill also runs the MTP block (its KV) — llm_mtp_fill
    // the integer batched matvecs' x (lk_matvec_x8): int8 and group scales,
    // and which x they hold — device address, offset, cols, batch — valid
    // while only matvecs have run since (x8_plen: the plan's length then)
    GkBuf x8q
    GkBuf x8d
    i x8_ptr
    i x8_off
    i x8_cols
    i x8_batch
    i x8_plen
    // recently embedded tokens' f32 rows (direct-mapped, LM_EMB_SLOTS of
    // them in embd_host; embd_tag the token in each slot, -1 none): a
    // speculative step embeds a token as a draft, again to verify it and
    // again for the MTP block's catch-up, and a row costs a host dequant
    ( Vec i ) embd_tag
    // A rollback not yet applied: the slot the DeltaNet states start from
    // at the next main evaluation (-1 none) — its conv / deltanet launches
    // (pl_sin, LmPlan.sin) take it as `sfrom`, and nothing is copied
    i spec_sin
    ( Vec i ) pl_sin
    // A residual add not launched yet (pend_on): xd ← xd + pend_res, done
    // by the RMSNorm that reads xd next (lk_add_rmsnorm) — a launch a layer
    // less, twice
    GkBuf pend_res
    b pend_on
    b mv_acc  // __lm_mv adds into y (__lm_mv_res)
    // the int8 prefill GEMM's x (lk_gemm8): int8, group scales, scale·Σ —
    // and which x they hold, valid as x8's tag is (g8_plen)
    GkBuf g8q
    GkBuf g8d
    GkBuf g8s
    GkBuf g8p  // the int8 GEMM's split tail tiles' parts (nsm tiles)
    GkBuf dnsc  // the DeltaNet's per-position scalars (lk_deltanet_prep, lk_gdp's `ws`)
    GkBuf embq  // a chunk's raw token-table rows, for lk_embd_dequant
    i embq_gt  // their GGUF type (-1: dequantised on the host)
    i embq_rb  // bytes a raw row
    // the weights' one device allocation (CUDA): each weight a view into it
    // — a cuMemAlloc of its own rounds every tensor up to 2 MB pages, ~600
    // MB over a 27B model's 850 tensors
    GkBuf arena
    i arena_off  // bytes handed out
    i arena_len  // bytes it holds (0: no arena)
    GkBuf prm  // the per-replay scalars of graph-replayed plans (lk_prm_on)
    GkBuf chunk  // the 32 MB chunk small blocks come from after the weights
    i chunk_off
    i chunk_len
    i nsm  // the device's SMs (the stream-K grid; 0: plain GEMM)
    i g8_ptr
    i g8_off
    i g8_cols
    i g8_batch
    i g8_plen
    // a second set of them: the up projection's fused SwiGLU (lk_gemm8_glu)
    // writes the down projection's x there while it reads its own from the
    // first; `g8_alt`: the tagged x is in this set
    GkBuf g8q2
    GkBuf g8d2
    GkBuf g8s2
    b g8_alt
    // ── the attention's shape, layer by layer ───────────────────────────
    // gemma4 mixes two: sliding layers of 256-wide heads, 8 KV heads and a
    // 10k RoPE base, global ones of 512-wide heads, 2 KV heads whose value
    // is the key, and a proportional RoPE (frequency factors). Every
    // architecture fills these — most with one shape for every layer — and
    // a layer's attention reads its own; head_dim / n_kv / rope_dim above
    // stay the global layers' (q_dim the widest query).
    ( Vec i ) l_hd
    ( Vec i ) l_nkv
    ( Vec i ) l_rd
    ( Vec f ) l_rbase
    ( Vec i ) l_window  // 0: the layer attends every earlier position
    ( Vec GkBuf ) l_rff  // RoPE frequency factors (none: all one)
    ( Vec f ) l_oscale  // the layer's output scale (gemma4; 1.0 elsewhere)
    GkBuf ones  // the widest head of ones: an RMSNorm without a weight
    f logit_cap  // final logits soft-capped at ± this (0: not capped)
    // ── gemma4's MoE block ──────────────────────────────────────────────
    // The routed experts run BESIDE a dense GeGLU MLP rather than a shared
    // expert, each branch normed on its way out; the router reads its own
    // norm of the residual and softmax-gates; an expert's output has its
    // own scale; and the experts' gate and up are one stack.
    i gating  // 0: sigmoid (llada2, glm-dsa); 1: softmax (gemma4, qwen4exp)
    b xp_fused  // each expert's gate and up rows are one [gate | up] stack
    i xp_rstride  // rows from one expert's gate (or up) to the next's
    ( Vec f ) exp_scale  // n_layer × n_expert: an expert's output scale
    GkBuf escale_all  // …on the device, for the router
    ( Vec GkBuf ) moe_pre_norm  // the experts' input norm
    ( Vec GkBuf ) moe_post_norm  // …and output norm
    ( Vec GkBuf ) mlp_post_norm  // the dense MLP's output norm
    ( Vec GkBuf ) router_norm  // the router's input norm (its scale / √n_embd)
    GkBuf moe_y  // LM_CHUNK × n_embd: the experts' weighted sum
    GkBuf nco  // LM_CHUNK × n_embd: nemochonk's routed experts' output, until its shared expert's is there
    // ── several devices (a layer split) ─────────────────────────────────
    // devs: one LmDev a device, in order — none on one device. l_dev: each
    // layer's device (the MTP block's, mtp_L, included). Device 0 holds the
    // first layers and the token embeddings (the HOME device: between
    // evaluations the fields hold its set), the last holds the last layers,
    // the output and the MTP block (out_dev).
    ( Vec LmDev ) devs
    i cur_dev
    ( Vec i ) l_dev
    i out_dev
    // while __lm_emit records: the plan's device changes so far (LmPlan.cut …)
    ( Vec i ) pl_cut
    ( Vec i ) pl_cdev
    ( Vec GkBuf ) pl_cdst
    ( Vec GkBuf ) pl_csrc
    i pl_dev0
    GkBuf rff  // RoPE frequency factors on the current device (none: all one)
    // ── qwen4exp (Qwen4-35B-A3B) ────────────────────────────────────────
    // Hyper-connections: `hc` residual streams a position in place of one
    // (xd is LM_CHUNK × xw, xw = hc · n_embd), every block reading a mix of
    // them and writing back into all of them, each with its own two mixers
    // (stream gains, [down | inject] and up — lk_hc_*); the output mixer is
    // the output norm. Gated DeltaNet layers (sigmoid output gate) and every
    // full_every-th one Qwen Sparse Attention: [q | gate] heads with Q/K
    // norms and a partial rotary, plus the QSA indexer — raw keys a position
    // (qraw), pooled a block of qkp (qpool), and past qtopk tokens a position
    // attends only its best qtopk / qkp blocks and its incomplete tail. A
    // softmax-routed MoE with a sigmoid-gated shared expert on every layer.
    // PLE on layer ple_L: an n-gram hash (ple.nu: the token and its ng − 1
    // predecessors, hpg heads a gram) picks rows of a table kept on the
    // host (ple_tab), projected to a key a stream and a value, gating the
    // value into the streams, through a causal conv dilated by ng.
    b q4
    i xw
    i hc
    i hc_lr
    ( Vec GkBuf ) hca_norm
    ( Vec LmW ) hca_di
    ( Vec LmW ) hca_up
    ( Vec GkBuf ) hcf_norm
    ( Vec LmW ) hcf_di
    ( Vec LmW ) hcf_up
    GkBuf hco_norm
    LmW hco_down
    LmW hco_up
    ( Vec LmW ) shexp_gi
    i qkp
    ( Vec LmW ) qidx_q
    ( Vec LmW ) qidx_k
    ( Vec GkBuf ) qidx_qn
    ( Vec GkBuf ) qidx_kn
    ( Vec GkBuf ) qraw
    ( Vec GkBuf ) qsnap  // QSA's qraw (the last raw keys: lk_qsa_ring) as it was at snap_pos
    ( Vec GkBuf ) qpool
    i ple_L
    i ple_hd
    i ple_ck
    PleHash ple
    i ple_tab
    LmW ple_key
    LmW ple_val
    GkBuf ple_nk
    GkBuf ple_nq
    GkBuf ple_nc
    GkBuf ple_cw
    GkBuf ple_st  // (ple_ck − 1) · ng rows of hc · n_embd: the conv's history
    GkBuf ple_snap
    GkBuf ple_slots
    GkBuf ple_emb  // LM_CHUNK × ple_nh · ple_hd: the gathered rows (on the PLE layer's device)
    GkBuf ple_raw  // … as the file has them, for lk_embd_dequant (none: the host dequantises)
    PleReader ple_rd  // a layer-major prefill's, read ahead
    ( Vec i ) seq_tok  // the sequence's tokens so far (the hash reads a token's predecessors)
    ( Vec i ) snap_tok  // seq_tok as it was at snap_pos (llm_snap_save)
    LmQ4S q4s
    b q4sp  // this evaluation has a position past QSA's budget (its plan selects keys)
    // ── images (llm_set_media) ──────────────────────────────────────────
    // A Qwen-VL language model rotates each position by three positions —
    // time, row, column — interleaved over its rotary pairs (M-RoPE,
    // `rope.dimension_sections` [t, h, w]: pair j turns with h when j % 3 is
    // 1 and j < 3h, with w when j % 3 is 2 and j < 3w, else with t). Text
    // has all three the same, the cache row plus the images' shift; an image
    // token has t at its image's start and h, w that start plus its row and
    // column. rtab holds the three of every cache row (f32, n_ctx × 3), on
    // every device: each evaluation writes its rows, the rotations read
    // them (lk_rope_mt), and so does QSA's pooled key — at its block's first
    // row. msp: the sequence's images, four numbers each (first cache row,
    // tokens, tokens across, tokens down); mrows their rows (f32, n_embd
    // each), read in place of the image tokens' embeddings.
    GkBuf rtab
    ( Vec i ) msec
    ( Vec i ) msp
    ( Vec u ) mrows
    // qwen4exp's MTP block (a file of its own, llm_set_mtp_file): its output
    // mixer
    GkBuf mtp_hcn
    LmW mtp_hcd
    LmW mtp_hcu
    // a layer-major prefill (__lm_prefill_lm): the layers an evaluation
    // runs, [lm_L0, lm_L1) — the embedding before the first, the output
    // after the last; lm_L1 < 0: all of them, the whole forward
    i lm_L0
    i lm_L1
    // the store of a layer-major prefill's residuals: slots the expert cache
    // lends at its end for the pass, a chunk after another in its
    // blocks — or, from a cache too small for that, a buffer
    GkBuf lm_store
    // a context that grows (__lm_ctx_ensure): n_ctx positions the window,
    // ctx_cap of them the buffers hold now; each buffer's owner (ctxkind:
    // 0 kcache, 1 vcache, 2 qraw, 3 qpool; ctxidx its layer slot) and its
    // bytes a position (ctxpb), or a pooled block's (ctxdiv positions)
    b ctx_grow
    i ctx_cap
    // … the device failed while rows moved up in them: what they hold is
    // no sequence's, until one starts from 0
    b ctx_lost
    ( Vec i ) ctxkind
    ( Vec i ) ctxidx
    ( Vec i ) ctxpb
    ( Vec i ) ctxdiv
    // a sampled step's candidates (logits_mode 4): the device reduces each
    // row to its k best (id, logit) pairs — count·k of them, not
    // count·n_vocab floats — and the host draws over just those
    GkBuf topk_id_d  // i64 ids, (LM_MTP_MAX+1) × LM_TOPK_MAX
    GkBuf topk_val_d  // f32 logits, the same shape
    ( Vec i ) topk_id_v  // the downloaded ids
    GpuHost topk_val_h  // the downloaded logits
    i topk_k  // the k of the last mode-4 eval (the host rows' stride)
    i topk_req  // the k a mode-4 eval asks for (llm_eval_topk sets it)
    // ── what kind each layer is (filled with the hyperparameters) ───────
    ( Vec i ) l_lin  // 1: a recurrent mixer; 0: the layer attends
    ( Vec i ) l_moe  // 1: a MoE layer
    i n_moe  // how many of these
    // the routed experts' input and output width (n_embd, or a latent
    // space's), and their projections: 3, or 2 for experts without a gate
    i moe_d
    i xp_np
    LmNc nc
    LmDo lo
    // ── muse-glimmer (Muse Glimmer): llama's frame, and
    b muse  // the token rows RMS-normed, with no weight, before the first layer
    GkBuf emb_ones  // … by this weight of ones
    ( Vec LmW ) w_agate  // a layer's output gate: aod ⊙ σ(W · the attention's input)
    f post_eps  // the eps of the norms after the attention and the FFN (eps elsewhere)
    f logit_scale  // the logits times this, before the soft cap (1: not scaled)
    // the FFN matrices of a dense model that do not fit the device (wstream.nu)
    LoadAhead la  // a load's: what it takes next, made ready (lahead.nu)
    WStream ws
    PleStep ple_step  // a decode step's PLE rows, …
    PleAsker ple_ak  // … and who reads them
    // A layer that attends a window of W positions keeps its last rows only
    // (__lm_slide): `kwin` of them, __lm_kwin_of (0: every layer has a row
    // a position), from position kbase[L] on.
    i kwin
    ( Vec i ) kbase
    i kpos  // where the last evaluation ended
    // A DFlash draft model (dflash.nu) beside this one: its file ("" none), the
    // device that has room for it, or else the bytes it takes of this one's.
    String df_path
    GpuKit df_kit
    i df_bytes
    i spec_rows  // the positions a speculative step verifies, at most
    // The layers whose inputs it reads, and where they go, position tap_lo's
    // in row 0: those of the positions from tap_from on. (tap_hold: a prompt's
    // pass has set them.)
    ( Vec i ) tap_at
    ( Vec GkBuf ) tap_to
    i tap_from
    i tap_lo
    b tap_hold
    i cur_pos  // the running evaluation's positions
    i cur_n
    ( Vec GpuPinned ) ksnap  // the rows a sequence goes on from at ksnap_pos (-1: none)
    i ksnap_pos
}

// What a loaded model is and never changes: read without waiting for an
// evaluation.
: LlmInfo {
    Tok tok
    i n_vocab
    i n_ctx
    i mask_id
    b bidir
    ( Vec i ) eog
    i serial  // this opening's number in the process: what it loaded is its own
    ( Locked ? Dfl ) df  // its draft model
}

@ __lm_serial0 → ( Locked i ) { ^ ( locked_new [i] 0 ) }

: ( Locked i ) g_lm_serial ( __lm_serial0 )

// A number no other opened model in this process has (a cache of anything
// derived from a model — its tokenizer's decoded bytes — keys on it).
@ llm_serial Llm h → i { ^ . ( arc_get [LlmInfo] . h info ) serial }

// A Llm is a handle: the engine in a Locked — an evaluation takes it for
// the call and gives it back, so two threads using one model take turns
// instead of racing on its caches and scratch — beside its dimensions in
// an Arc. Every copy is the same model; the last owner releases it.
: Llm {
    ( Locked LlmImpl ) l
    ( Arc LlmInfo ) info
}

@ Llm_share Llm h → Llm { ^ @ Llm { ( Locked_share [LlmImpl] . h l ) ( arc_clone [LlmInfo] . h info ) } }

@ Llm_drop sink Llm h → v {}

// The engine of a model that is opening: every field at its empty value —
// no device, no kernels, an empty tokenizer and container, empty Vecs.
// llm_open_st fills every field before anything reads it, and an early
// return drops the half-built engine whole.
// One model works on the device at a time in the process: a model is
// worked on (__lm_with) under a process-wide lock first, then its own. A
// plan's PRM bindings (lk_prm_on) and a graph capture (gpu_graph_begin)
// act on process-wide state that a second model's launches on another
// thread must not see half way. (A server holds one model: no cost.)
@ __lm_gpu0 → ( Locked i ) { ^ ( locked_new [i] 0 ) }

: ( Locked i ) g_lm_gpu ( __lm_gpu0 )

@ __lm_fail0 → ( Locked String ) { ^ ( locked_new [String] ( string_new ) ) }

// Why the evaluation under way failed ("": it did not) — held under
// g_lm_gpu, raised by __lm_with.
: ( Locked String ) g_lm_fail ( __lm_fail0 )

@ __lm_fail s why → v {
    : String cur ( locked_take [String] g_lm_fail )
    ( locked_restore [String] g_lm_fail ? > ( string_len cur ) 0 cur ( string_from why ) )
}

// Has the evaluation under way failed (__lm_fail)?
@ __lm_failing → b {
    : String cur ( locked_take [String] g_lm_fail )
    : b f > ( string_len cur ) 0
    ( locked_restore [String] g_lm_fail cur )
    ^ f
}

// g_lm_gpu, held while this lives (a model's load: llm_open_st). Its drop
// gives it back — at its holder's end, and on a panic a `recover` catches,
// whose journal drops it — and a failure no one raised goes with it.
: LmGpuHold { i _n }

@ LmGpuHold_drop sink LmGpuHold g → v {
    ( locked_set [String] g_lm_fail ( string_new ) )
    ( locked_restore [i] g_lm_gpu 0 )
}

@ __lm_gpu_hold → LmGpuHold {
    : i _g ( locked_take [i] g_lm_gpu )
    ^ @ LmGpuHold { 0 }
}

// Run `f` on the model's engine: every call into a model goes through
// here. `f` works on it where it is (locked_update: the record is too large
// to be handed out and back), the process-wide lock first, then the model's
// own. A device failure is recorded (__lm_fail) and raised once both locks
// are back; any other panic in `f` gives them back too — the engine as `f`
// left it, every store into it whole — before it goes on to the `recover`
// that catches it (the HTTP server's: api.nu __api_gen_locked), so the next
// request finds the model, and the device, free. A panic part way leaves no PRM
// binding in force (a later plan's kernels must not read this one's
// PRM) and a hybrid model's recurrent states at no position (they may
// have gone on part way: its sequence, and any snapshot saved from it,
// starts again at 0), as a recorded device failure does.
@ __lm_with Llm h ( @ v inout LlmImpl ) f → v {
    : i _g ( locked_take [i] g_lm_gpu )
    : !v PanicInfo pr ( recover \ → v { ( locked_update [LlmImpl] . h l f ) } )
    ?? pr { T _ → {} F _ → {
            ( lk_prm_off )
            // (and no turn of the host's is under way any more: the next load
            // is waited for)
            ( locked_update [LlmImpl] . h l \ inout LlmImpl m → v {
                = . m ssm_pos -1
                = . . m xc gated F
                = . . m xc beside F
                = . . . m xc late half F
                : b _a ( __lm_xc_arrived m )
            } )
        } }
    : String why ( locked_take [String] g_lm_fail )
    ( locked_restore [String] g_lm_fail ( string_new ) )
    ( locked_restore [i] g_lm_gpu 0 )
    ? > ( string_len why ) 0 { ( nurl_panic ( string_data why ) ) } {}
    ?? pr { T _ → {} F pi → { ( nurl_panic ( string_data . pi msg ) ) } }
}

@ _lm_blank → ( Locked LlmImpl ) {
    ^ ( locked_new [LlmImpl] @ LlmImpl { ( gk_none ) F ( tok_empty ) 0 0 0 0 0 0 0 0 0 0 0.0 0.0 0 0.0 0.0 F 0 0 0.0
        F 0 0 0 0 0 0 0 0 0.0 F
        ( vec_new [LmW] ) ( vec_new [f] ) ( vec_new [LmW] ) ( vec_new [LmW] ) ( vec_new [LmW] ) ( vec_new [LmW] ) ( vec_new [LmW] ) ( vec_new [LmW] )
        ( gk_buf_none GK_F32 ) ( gpu_host_none ) ( gk_buf_none GK_F32 ) ( gk_buf_none GK_I64 ) ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 )
        ( gguf_empty ) @ ?StSet { F } F 0 0 ( vec_new [u] ) 0 F
        ( vec_new [GkBuf] ) ( vec_new [GkBuf] ) ( vec_new [GkBuf] ) ( vec_new [GkBuf] ) ( vec_new [GkBuf] ) ( vec_new [GkBuf] ) ( vec_new [GkBuf] ) ( vec_new [GkBuf] )
        ( vec_new [LmW] ) ( vec_new [LmW] ) ( vec_new [LmW] ) ( vec_new [LmW] ) ( vec_new [GkBuf] ) ( vec_new [LmW] ) ( vec_new [LmW] ) ( vec_new [LmW] )
        ( gk_buf_none GK_F32 ) ( __lm_w_none ) ( vec_new [GkBuf] ) ( vec_new [GkBuf] )
        ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 )
        ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 ) ( gpu_host_none )
        ( gk_buf_none GK_I64 ) ( gk_buf_none GK_F32 ) ( vec_new [i] ) ( gpu_host_none )
        ( vec_new [LmPlan] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] )
        F 0 0 0 0 0
        F 0 0 0 0 0 0 0
        ( vec_new [LmW] ) ( vec_new [LmW] ) ( vec_new [LmW] ) ( vec_new [LmW] ) ( vec_new [LmW] )
        ( vec_new [GkBuf] ) ( vec_new [GkBuf] ) ( vec_new [GkBuf] ) ( vec_new [GkBuf] ) ( vec_new [GkBuf] ) ( vec_new [GkBuf] )
        ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 )
        ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 )
        F 0 0 0 0 0 0 0 0.0
        ( vec_new [LmW] ) ( vec_new [GkBuf] ) ( vec_new [LmW] ) ( vec_new [GkBuf] ) ( vec_new [LmW] ) ( vec_new [LmW] )
        ( vec_new [LmW] ) ( vec_new [LmW] ) ( vec_new [GkBuf] ) ( vec_new [GkBuf] ) ( vec_new [LmW] ) ( vec_new [GkBuf] )
        ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 )
        ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 ) ( gk_buf_none GK_I64 )
        ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] )
        F @ Exl3Luts { ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 ) } ( gk_buf_none GK_F32 ) ( xc_none ) F 16 ( gk_buf_none GK_F32 ) ( vec_new [GkBuf] ) ( vec_new [GkBuf] ) -1
        -1 ( __lm_w_none ) ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 )
        ( vec_new [GkBuf] ) ( vec_new [GkBuf] ) F 0 F ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 ) 0 0 0 0 -1 ( vec_new [i] ) -1 ( vec_new [i] ) ( gk_buf_none GK_F32 ) F F
        ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 ) -1 0 ( gk_buf_none GK_F32 ) 0 0 ( gk_buf_none GK_I64 ) ( gk_buf_none GK_F32 ) 0 0 0 0 0 0 0 0 ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 ) F
        ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [f] ) ( vec_new [i] ) ( vec_new [GkBuf] ) ( vec_new [f] ) ( gk_buf_none GK_F32 ) 0.0
        0 F 0 ( vec_new [f] ) ( gk_buf_none GK_F32 ) ( vec_new [GkBuf] ) ( vec_new [GkBuf] ) ( vec_new [GkBuf] ) ( vec_new [GkBuf] ) ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 )
        ( vec_new [LmDev] ) 0 ( vec_new [i] ) 0 ( vec_new [i] ) ( vec_new [i] ) ( vec_new [GkBuf] ) ( vec_new [GkBuf] ) 0 ( gk_buf_none GK_F32 )
        F 0 0 0 ( vec_new [GkBuf] ) ( vec_new [LmW] ) ( vec_new [LmW] ) ( vec_new [GkBuf] ) ( vec_new [LmW] ) ( vec_new [LmW] )
        ( gk_buf_none GK_F32 ) ( __lm_w_none ) ( __lm_w_none ) ( vec_new [LmW] ) 0 ( vec_new [LmW] ) ( vec_new [LmW] ) ( vec_new [GkBuf] ) ( vec_new [GkBuf] )
        ( vec_new [GkBuf] ) ( vec_new [GkBuf] ) ( vec_new [GkBuf] ) -1 0 0 ( ple_hash0 ) -1 ( __lm_w_none ) ( __lm_w_none )
        ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 )
        ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 ) ( ple_reader0 ) ( vec_new [i] ) ( vec_new [i] ) ( __lm_q4s_none ) F
        ( gk_buf_none GK_F32 ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [u] )
        ( gk_buf_none GK_F32 ) ( __lm_w_none ) ( __lm_w_none ) 0 -1 ( gk_buf_none GK_F32 ) F 0 F ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( gk_buf_none GK_I64 ) ( gk_buf_none GK_F32 ) ( vec_new [i] ) ( gpu_host_none ) 0 0 ( vec_new [i] ) ( vec_new [i] ) 0 0 3 ( __lm_nc_none ) ( __lm_do_none )
        F ( gk_buf_none GK_F32 ) ( vec_new [LmW] ) 0.0 1.0 ( la_none ) ( ws_none ) ( __lm_ple_step_none ) ( ple_asker0 ) 0 ( vec_new [i] ) 0
        ( string_new ) ( gk_none ) 0 + LM_MTP_MAX 1 ( vec_new [i] ) ( vec_new [GkBuf] ) 0 0 F 0 0 ( vec_new [GpuPinned] ) -1 } )
}

// A handle on the engine in `lk`, which has loaded.
@ __lm_handle ( Locked LlmImpl ) lk → Llm {
    : i sn + ( locked_take [i] g_lm_serial ) 1
    ( locked_restore [i] g_lm_serial sn )
    : LlmInfo inf ( locked_apply [LlmImpl LlmInfo] lk \ inout LlmImpl m → LlmInfo { ^ @ LlmInfo { ( Tok_share . m tok ) . m n_vocab . m n_ctx . m mask_id . m bidir ( vec_clone [i] . m eog ) sn ( locked_new [? Dfl] @ ?Dfl { F } ) } } )
    ^ @ Llm { ( Locked_share [LlmImpl] lk ) ( arc_new [LlmInfo] inf ) }
}

@ __lm_err s msg → !v String {
    ^ @ !v String { F ( string_from msg ) }
}

// ── What the engine is doing, for whoever watches (the web UI) ──────
//
// Its phase — LM_IDLE, LM_LOADING a model (`what` names it), LM_READING a
// prompt (`done` of `total` positions; a layer-major pass also its
// `layer` of `layers`), LM_WRITING a reply (`done` tokens) — and when it
// began (ms, monotonic). The server sets the phase (api.nu); the prefill
// loops move it on.
: i LM_IDLE 0
: i LM_LOADING 1
: i LM_READING 2
: i LM_WRITING 3

: LmStage {
    i phase
    i done
    i total
    i t0
    i layer
    i layers
    String what
}

@ __lm_stage0 → ( Locked LmStage ) { ^ ( locked_new [LmStage] @ LmStage { LM_IDLE 0 0 0 0 0 ( string_new ) } ) }

: ( Locked LmStage ) g_lm_stage ( __lm_stage0 )

@ llm_stage_set i phase i total s what → v {
    ( locked_set [LmStage] g_lm_stage @ LmStage { phase 0 total / ( monotonic_ns ) 1000000 0 0 ( string_from what ) } )
}

// `done` positions or tokens of the phase (a layer-major pass: within its
// batch, at `layer` of `layers`; 0 0 for none).
@ llm_stage_at i done i layer i layers → v {
    ( locked_update [LmStage] g_lm_stage \ inout LmStage x → v {
        = . x done done
        = . x layer layer
        = . x layers layers
    } )
}

@ llm_stage_done → i {
    : LmStage x ( locked_get [LmStage] g_lm_stage )
    ^ . x done
}

@ llm_stage → LmStage { ^ ( locked_get [LmStage] g_lm_stage ) }

@ __lm_abort0 → ( Locked b ) { ^ ( locked_new [b] F ) }

// The work asked to stop (the server: a remote session's Stop): a prefill
// ends at its next chunk or layer, its positions after that unread.
: ( Locked b ) g_lm_abort ( __lm_abort0 )

@ llm_abort_set b on → v { ( locked_set [b] g_lm_abort on ) }

@ llm_aborted → b { ^ ( locked_get [b] g_lm_abort ) }

// Profiler clock: drain the GPU queue, then read the monotonic clock, so a
// phase's accumulated ns reflect real device work rather than launch return.
@ __lm_prof_now inout LlmImpl m → i {
    : b _s ( gk_sync . m kit )
    ^ ( monotonic_ns )
}

@ _lm_geti ( Vec i ) v i k → i {
    ?? ( vec_get [i] v k ) { T x → { ^ x } F → { ^ 0 } }
}

// GGUF hyperparameters live under the architecture's own prefix
// (`llama.embedding_length`, `qwen2.embedding_length`, …).
@ __lm_key s arch s suffix → String {
    : String k ( string_from arch )
    ( string_push_char k 46 )
    ( string_push_str k suffix )
    ^ k
}

@ __lm_kv_i Gguf g s arch s suffix i def → i {
    : String k ( __lm_key arch suffix )
    : i v ( gguf_kv_int_or g ( string_data k ) def )
    ^ v
}

@ __lm_kv_f Gguf g s arch s suffix f def → f {
    : String k ( __lm_key arch suffix )
    : f v ( gguf_kv_f_or g ( string_data k ) def )
    ^ v
}

// An integer hyperparameter a model may state layer by layer (gemma4's
// head_count_kv and sliding_window_pattern are arrays, an entry a layer):
// layer L's entry of an array, the value of a scalar, else `def`.
// The turn and message ends the chat dialects spell as a token of their
// own — llama.cpp's list (llama_vocab::impl::load): a vocabulary piece of
// exactly this text ends a generation, whatever the metadata's eos /
// eot ids say (gemma4's `<turn|>`, phi-3's `<|end|>`, a Qwen finetune
// whose eos was left at `<|endoftext|>`). Appended to `eog` once each.
@ __lm_eog_texts Tok t inout ( Vec i ) eog → v {
    : ( Vec String ) texts ( string_split ( string_from `<|eot_id|> <|eot|> <|im_end|> <|end|> <|return|> <|call|> <|flush|> <|calls|> <end_of_turn> <|endoftext|> </s> <|eom_id|> <EOT> _<EOT> [EOT] [EOS] <|end_of_text|> <end_of_utterance> <eos> <turn|> <|tool_response> <｜end▁of▁sentence｜> [e~[ <|ifm|im_end|>` ) ` ` )
    : ~ i k 0
    ~ < k ( vec_len [String] texts ) {
        : i id ( tok_id_of t ( string_data ( vec_at [String] texts k ) ) )
        ? >= id 0 {
            : ~ b seen F
            : ~ i j 0
            ~ < j ( vec_len [i] eog ) { ? == ( vec_at [i] eog j ) id { = seen T } {} = j + j 1 }
            ? seen {} { ( vec_push [i] eog id ) }
        } {}
        = k + k 1
    }
}

@ __lm_kv_at Gguf g s arch s suffix i L i def → i {
    : String k ( __lm_key arch suffix )
    ^ ( gguf_kv_int_at g ( string_data k ) L def )
}

// Layer L's entry of a per-layer column, `def` past its end (the MTP block,
// whose shape is the global one).
@ __lm_l_i ( Vec i ) v i L i def → i { ?? ( vec_get [i] v L ) { T x → { ^ x } F → { ^ def } } }

// Has layer L a recurrent mixer — states in place of a KV cache?
@ __lm_lin LlmImpl m i L → b { ^ == 1 ( __lm_l_i . m l_lin L 0 ) }

// Does the model draft — with a block of its own, or by itself?
@ __lm_drafts LlmImpl m → b { ^ | >= . m mtp_L 0 > . . m lo nd 0 }

// Has a position several residual streams (xd: xw a position, the token rows
// apart in q4s.embin until they become the streams)?
@ __lm_strm LlmImpl m → b { ^ | . m q4 . . m nc on }

// Do its attention layers pick keys by an indexer that keeps a key a
// position (qraw): QSA's over blocks of qkp, or a lightning indexer's, a
// block of one?
@ __lm_picks LlmImpl m → b { ^ & ( __lm_strm m ) > . m qkp 0 }

// The bytes a position of such a layer's index keys takes: its own key, or
// (QSA) its part of its block's pooled one.
@ __lm_pick_bytes LlmImpl m → i { ^ ? . m q4 / * 4 . m idx_hd . m qkp * 4 . m idx_hd }

// The values a position a recurrent mixer's conv takes: [q | k | v], a key
// and a value for each of its delta rules.
@ __lm_ssm_cdim LlmImpl m → i {
    : i r . . m nc r
    ^ + * * + 1 r . m ssm_nk . m ssm_dk * * r . m ssm_nv . m ssm_dv
}

// Can the recurrent mixer start from a slot a verification kept
// (lk_deltanet's and lk_gdp's `sfrom`)?
@ __lm_sin_ok LlmImpl m → b { ^ & . m warp ( lk_deltanet_sin_ok . m kit . m ssm_dk ) }

@ __lm_l_f ( Vec f ) v i L f def → f { ?? ( vec_get [f] v L ) { T x → { ^ x } F → { ^ def } } }

// Layer L's KV row: its KV heads × its head width.
@ __lm_l_kvd LlmImpl m i L → i { ^ * ( __lm_l_i . m l_nkv L . m n_kv ) ( __lm_l_i . m l_hd L . m head_dim ) }

// Upload tensor `name` (none when it is absent or a step failed).
// Weight types with a device matvec kernel: their GGUF bytes upload
// verbatim and the kernel decodes blocks inside the matmul; any other
// type is dequantised to f32 on the host first.
// NURLLAMA_DEQUANT=host forces every weight through the host
// dequantiser instead — the f32 reference path, and the switch the
// kernel-vs-oracle equivalence test flips. `cols`: the weight's row length —
// an mxfp4 row is native when it is whole words (17 bytes a block of 32: 128
// columns are 68), so that rows, experts and stacks of them all begin at one.
@ _lm_native i gt i cols → b {
    ?? ( env_get `NURLLAMA_DEQUANT` ) {
        T v → {
            : b host ( string_eq_raw v `host` )
            ? host { ^ F } {}
        }
        F → {}
    }
    ? == gt 39 { ^ == 0 % cols 128 } {}
    ^ | | | | | | | | | | | | | == gt 0 == gt 1 == gt 2 == gt 6 == gt 7 == gt 8 == gt 10 == gt 11 == gt 12 == gt 13 == gt 14 == gt 20 == gt 23 == gt 30
}

@ string_eq_raw String a s raw → b {
    ^ ? ( nurl_str_eq ( string_data a ) raw ) T F
}

: ~ i __lm_up_ns 0

: ~ i __lm_rp_ns 0

// Positions per prefill chunk. Bounds the batched activation scratch
// (chunk × n_ff floats) while keeping the launches amortised.
: i LM_CHUNK 512
// the most drafts a speculative step verifies (llm_eval_argmax rows - 1)
: i LM_MTP_MAX 3
// the most candidates a sampled step asks the device for (llm_eval_topk)
: i LM_TOPK_MAX 256

// The projections the device staging block holds at once (16 experts'):
// what a batch of expert loads sends before their repacks run.
: i LM_XC_STAGE 48

// A growing context's buffers hold this many positions at first — little,
// so the expert cache keeps nearly what a short context leaves it; past
// them __lm_ctx_ensure doubles them, the expert cache making room. A
// prompt grows them before its prefill (when the cache is read anew
// anyway) for itself and LM_CTX_HEAD positions of reply, so a decode step
// rarely has to.
: i LM_CTX_GROW0 4096

: i LM_CTX_HEAD 2048
// "As large as the device holds" (--ctx max) for a MoE whose routed experts
// do not all stay up beside LM_CTX_MIN positions: the context is sized
// first, up to LM_XC_CTX positions (or the model's own), and the expert
// cache takes what is left — at least a token's experts in every MoE layer
// (n_expert_used of each), else the context gives down to LM_CTX_MIN.
: i LM_XC_CTX 32768
: i LM_CTX_MIN 4096

// A fresh device block of `bytes` (whole f32 words), counted; none — and
// `alloc_failed` set — when the device is out of memory. (A failure here
// once surfaced as an all-zero forward pass: the model "ran" and produced
// token 0 forever, instead of an error naming the cause.)
@ __lm_block inout LlmImpl m i bytes → GkBuf {
    // (from the weights' arena while it has room: 256-byte aligned views)
    : i rb ( __lm_block_bytes bytes )
    ? & > . m arena_len 0 <= + . m arena_off rb . m arena_len {
        : GkBuf av ( gk_buf_view . m arena / . m arena_off 4 / + bytes 3 4 )
        = . m arena_off + . m arena_off rb
        ? ( gk_buf_ok av ) { = . m dev_bytes + . m dev_bytes * 4 ( gk_buf_len av ) } { = . m alloc_failed T }
        ^ av
    } {}
    // (after the weights: blocks under 8 MB share 32 MB chunks — DeltaNet's
    // 240 states of 3.1 MB were 4 MB each from the driver)
    ? & & & . m warp == . m arena_len 0 < rb 8388608 >= . m chunk_len 0 {
        ? > + . m chunk_off rb . m chunk_len {
            = . m chunk ( gk_dbuf_new . m kit 8388608 GK_F32 )
            ? ( gk_buf_ok . m chunk ) { = . m chunk_len 33554432 = . m chunk_off 0 } { = . m chunk_len 0 }
        } {}
        ? <= + . m chunk_off rb . m chunk_len {
            : GkBuf cv ( gk_buf_view . m chunk / . m chunk_off 4 / + bytes 3 4 )
            = . m chunk_off + . m chunk_off rb
            ? ( gk_buf_ok cv ) { = . m dev_bytes + . m dev_bytes * 4 ( gk_buf_len cv ) } { = . m alloc_failed T }
            ^ cv
        } {}
    } {}
    ^ ( __lm_block_own m bytes )
}

// The bytes __lm_block takes for `bytes`: whole 256-byte views.
@ __lm_block_bytes i bytes → i { ^ * / + bytes 255 256 256 }

// A block of its own (not the arena's): a temporary given back soon.
@ __lm_has_st LlmImpl m → b {
    ?? . m st { T _s → { ^ T } F → { ^ F } }
}

@ __lm_block_own inout LlmImpl m i bytes → GkBuf {
    : GkBuf b ( gk_dbuf_new . m kit / + bytes 3 4 GK_F32 )
    ? ( gk_buf_ok b ) { = . m dev_bytes + . m dev_bytes * 4 ( gk_buf_len b ) } { = . m alloc_failed T }
    ^ b
}

// The weight in `blk` (its first `nb` bytes): as bytes, and for f32 / f16
// as floats / halves too.
@ __lm_w_of GkBuf blk i gt i nb → LkW { ^ ( lk_w_at blk 0 gt nb ) }

// `raw` (host f32 bytes) onto the device, as an f32 weight.
@ __lm_up_f32 inout LlmImpl m ( Vec u ) raw → LkW {
    : i n ( vec_len [u] raw )
    : GkBuf b ( __lm_block m n )
    ? ( gk_buf_ok b ) {} { ^ ( lk_w_none ) }
    ? ( gk_dbuf_upload_bytes . m kit b ( slice_from_vec [u] raw ) ) {} { = . m alloc_failed T ^ ( lk_w_none ) }
    ^ ( __lm_w_of b 0 n )
}

@ __lm_upload inout LlmImpl m Gguf gg s name → LkW {
    // A second container, when one was given: same tensor, different file.
    ?? . m st {
        T sf → {
            : LkW d ( __lm_upload_st m name )
            ? ( lk_w_ok d ) { ^ d } {}
            // fall through: a tensor the safetensors file does not carry (a tied
            // `output.weight`) is still resolved from the GGUF, so the two paths
            // agree on what "absent" means.
        }
        F → {}
    }
    : i ti ( gguf_find_tensor gg name )
    ? < ti 0 { ^ ( lk_w_none ) } {}
    ( la_at . m la gg ti )
    : ~ i gt -1
    : ~ i nb -1
    : ~ i ne0 0
    ?? ( gguf_tensor_at gg ti ) {
        T t → {
            = gt . t gtype
            = nb . t nbytes
            = ne0 . t d0
        }
        F → {}
    }
    ? & ( _lm_native gt ne0 ) > nb 0 {
        // (a repacked type — q8_0, mxfp4 — goes up as stored into a
        // temporary, not the arena's)
        : b rpk & ( lk_repacked gt ) & > ne0 0 == % ne0 32 0
        : GkBuf bq ? rpk ( __lm_block_own m nb ) ( __lm_block m nb )
        ? ( gk_buf_ok bq ) {} { ^ ( lk_w_none ) }
        : i _t0 ( monotonic_ns )
        // every native weight is a whole number of 16-bit words: up as halves
        : b up ?? ( gguf_tensor_at gg ti ) { T t → ( gk_hbuf_upload_bytes . m kit ( gk_hbuf_of bq 0 / nb 2 F ) ( gguf_tensor_bytes gg t ) ) F → F }
        = __lm_up_ns + __lm_up_ns - ( monotonic_ns ) _t0
        ? up {} { ^ ( lk_w_none ) }
        // (on the device: its pages leave the resident set — not the token
        // tables the host still reads rows of each evaluation)
        ? | ( nurl_str_eq name `token_embd.weight` ) ( nurl_str_eq name `per_layer_token_embd.weight` ) {} {
            ?? ( gguf_tensor_at gg ti ) { T td → { ( gguf_tensor_dontneed gg td 0 nb ) } F → {} }
        }
        // q8_0 and mxfp4 are on the device in the SPLIT per-row layout the
        // matvec kernels read (scales together, 4-aligned quants) — a
        // one-time on-device repack, then the interleaved copy goes back.
        // Every kernel of theirs expects this layout.
        ? rpk {
            : GkBuf br ( __lm_block m nb )
            ? ( gk_buf_ok br ) {} { ^ ( lk_w_none ) }
            : i _t1 ( monotonic_ns )
            : ~ ( Vec GkLaunch ) rp ( vec_new [GkLaunch] )
            : b ok & ( lk_repack . m kit gt ( gk_bbuf_of bq 0 nb ) ( gk_bbuf_of br 0 nb ) / ne0 32 / nb ( gguf_type_size gt ) rp ) ( lk_run rp )
            : b _s ( gk_sync . m kit )
            = __lm_rp_ns + __lm_rp_ns - ( monotonic_ns ) _t1
            ? ok {} { ^ ( lk_w_none ) }
            // the interleaved copy goes when this returns
            = . m dev_bytes - . m dev_bytes * 4 ( gk_buf_len bq )
            ^ ( __lm_w_of br gt nb )
        } {}
        ^ ( __lm_w_of bq gt nb )
    } {}
    ?? ( gguf_dequant gg ti ) {
        T raw → {
            : LkW wd ( __lm_up_f32 m raw )
            // (read whole and dequantised: its pages leave the resident set,
            // the host tables apart — as the native path's)
            : b host_tab | != 0 ( nurl_str_eq name `token_embd.weight` ) != 0 ( nurl_str_eq name `per_layer_token_embd.weight` )
            ? & ( lk_w_ok wd ) ! host_tab {
                ?? ( gguf_tensor_at gg ti ) { T td → { ( gguf_tensor_dontneed gg td 0 nb ) } F → {} }
            } {}
            ^ wd
        }
        F e → { ^ ( lk_w_none ) }
    }
}

// Bytes one weight ROW occupies on the device: a quantised row is
// cols/block_size blocks, an f32 row (a tensor we had to dequantise) is
// 4*cols. Needed to point at a row RANGE inside a fused tensor.
@ __lm_row_bytes i gt i cols → i {
    ? == gt 0 { ^ * cols 4 } {}
    : i b ( gguf_type_blck gt )
    : i sz ( gguf_type_size gt )
    ? | == b 0 == sz 0 { ^ 0 } {}
    ^ * / cols b sz
}

// Tensor `name`'s three first dimensions (none: it is not there).
@ __lm_tensor_dims Gguf gg s name → ( Vec i ) {
    : ( Vec i ) out ( vec_new [i] )
    : i ti ( gguf_find_tensor gg name )
    ? < ti 0 { ^ out } {}
    ?? ( gguf_tensor_at gg ti ) { T t → { ( vec_push [i] out . t d0 ) ( vec_push [i] out . t d1 ) ( vec_push [i] out . t d2 ) } F → {} }
    ^ out
}

// The row count (ne1) of a tensor, or -1 when it is absent.
@ __lm_tensor_rows Gguf gg s name → i {
    : i ti ( gguf_find_tensor gg name )
    ? < ti 0 { ^ -1 } {}
    ?? ( gguf_tensor_at gg ti ) { T t → { ^ . t d1 } F → { ^ -1 } }
}

// Allocate an f32 scratch/cache device buffer of n floats (tracked).
// An f32 scratch/cache device buffer of n floats.
@ __lm_scratch inout LlmImpl m i nfloats → GkBuf {
    : GkBuf b ( __lm_block m * nfloats 4 )
    ? ( gk_buf_ok b ) { ^ ( gk_buf_view b 0 nfloats ) } {}
    ^ b
}
// The floats a context buffer needs for its first p positions: pb bytes a
// position (div 0), or pb bytes a pooled block of div positions (+1).
@ __lm_ctx_floats i pb i div i p → i {
    ? > div 0 { ^ / + * + / p div 1 pb 3 4 } {}
    ^ / + * p pb 3 4
}

// A buffer of the context (the KV cache, QSA's keys) for `nmax` floats —
// n_ctx positions — owned by kind `kind`'s layer slot `idx`: under a
// growing context one for its first ctx_cap positions (__lm_ctx_ensure
// makes it larger), else scratch for all of them.
@ __lm_ctx_buf inout LlmImpl m i nmax i pb i div i kind i idx → GkBuf {
    ? . m ctx_grow {
        : i nf ( __lm_ctx_floats pb div . m ctx_cap )
        : GkBuf b ( gk_dbuf_new . m kit ? < nf nmax nf nmax GK_F32 )
        ? ( gk_buf_ok b ) {
            = . m dev_bytes + . m dev_bytes * 4 ( gk_buf_len b )
            ( vec_push [i] . m ctxkind kind )
            ( vec_push [i] . m ctxidx idx )
            ( vec_push [i] . m ctxpb pb )
            ( vec_push [i] . m ctxdiv div )
            ^ b
        } {}
        = . m alloc_failed T
        ^ ( gk_buf_none GK_F32 )
    } {}
    ^ ( __lm_scratch m nmax )
}

// Context buffer k (as __lm_ctx_buf recorded it), and putting a new one in
// its place.
@ __lm_ctx_get inout LlmImpl m i k → GkBuf {
    : i kd ( vec_at [i] . m ctxkind k )
    : i ix ( vec_at [i] . m ctxidx k )
    ? == kd 0 { ^ ( mem_dup ( vec_at [GkBuf] . m kcache ix ) ) } {}
    ? == kd 1 { ^ ( mem_dup ( vec_at [GkBuf] . m vcache ix ) ) } {}
    ? == kd 2 { ^ ( mem_dup ( vec_at [GkBuf] . m qraw ix ) ) } {}
    ^ ( mem_dup ( vec_at [GkBuf] . m qpool ix ) )
}

@ __lm_ctx_put inout LlmImpl m i k GkBuf b → v {
    : i kd ( vec_at [i] . m ctxkind k )
    : i ix ( vec_at [i] . m ctxidx k )
    ? == kd 0 { : b _a ( vec_set [GkBuf] . m kcache ix b ) ^ } {}
    ? == kd 1 { : b _b ( vec_set [GkBuf] . m vcache ix b ) ^ } {}
    ? == kd 2 { : b _c ( vec_set [GkBuf] . m qraw ix b ) ^ } {}
    : b _d ( vec_set [GkBuf] . m qpool ix b )
}

// QSA's pooled blocks a position may score: the context's (a growing
// one's present) positions over the block size — a row of scores, in whole
// groups of four (lk_qsa_select reads them so).
@ __lm_qsa_blocks inout LlmImpl m → i { ^ ( __lm_qsa_blocks_at m ? . m ctx_grow . m ctx_cap . m n_ctx ) }

// … of a context of `cap` positions: what a growing one makes its buffers for.
@ __lm_qsa_blocks_at LlmImpl m i cap → i { ^ * 4 / + / cap . m qkp 4 4 }

// The floats of a lightning indexer's score buffer, at most: a chunk's
// scores against every position of a long context are gigabytes, so its
// positions are scored and their keys picked a part at a time.
: i LM_SCORE_MAX 33554432

// The positions of a chunk to score at once, `blocks` keys each (a step's
// few, always). NURLLAMA_SCORE_ROWS: no more than that.
@ __lm_score_rows LlmImpl m i blocks → i {
    : i most ( __lm_env_int `NURLLAMA_SCORE_ROWS` LM_CHUNK )
    : i r ? . m q4 LM_CHUNK / LM_SCORE_MAX ? < blocks 1 1 blocks
    ^ ( __lm_rows16 ? < most r most r )
}

// … in whole sixteens (a tile of the scores), a chunk at most.
@ __lm_rows16 i r → i { ^ ? > r LM_CHUNK LM_CHUNK ? < r 16 16 * / r 16 16 }

// … and those the score buffers there are have room for: fewer, where the
// device had no more memory when the context grew (__lm_qsa_fit).
@ __lm_score_rows_now LlmImpl m i blocks → i {
    : i want ( __lm_score_rows m blocks )
    : i have / ( gk_buf_len . . m q4s qisc ) ? < blocks 1 1 blocks
    ^ ? >= have want want ( __lm_rows16 have )
}

// A score buffer (a row of blocks floats for each position scored at once):
// scratch, or — under a growing context, which makes it anew as it grows — a
// buffer of its own.
@ __lm_qsa_buf inout LlmImpl m i blocks → GkBuf {
    : i rows ( __lm_score_rows m blocks )
    ? . m ctx_grow {
        : GkBuf b ( gk_dbuf_new . m kit * rows blocks GK_F32 )
        ? ( gk_buf_ok b ) { = . m dev_bytes + . m dev_bytes * 4 ( gk_buf_len b ) } { = . m alloc_failed T }
        ^ b
    } {}
    ^ ( __lm_scratch m * rows blocks )
}

// One projection's slots, `bytes` of them, as a buffer of its own (not the
// arena's).
@ __lm_xc_vpool inout LlmImpl m i bytes → GkBuf {
    : GkBuf b ( gk_dbuf_new . m kit / + bytes 3 4 GK_F32 )
    ? ( gk_buf_ok b ) { = . m dev_bytes + . m dev_bytes * 4 ( gk_buf_len b ) } {}
    ^ b
}

// The expert cache's slots a … b − 1 emptied for somebody else: the experts
// in them move into colder slots, on the device (xc_moves), and those that
// lose theirs are copied out to RAM first, as for a load. F when the device
// failed: the slots stay the cache's.
@ __lm_xc_lend inout LlmImpl m i a i b → b {
    ( __lm_ram_join m )
    ( xc_next_pass . m xc )
    // (slots of one layout only: else the experts are loaded again)
    : ( Vec i ) mv ? . . m xc batched ( xc_moves . m xc a b ) ( vec_new [i] )
    : ( Vec i ) gone ( xc_gone . m xc a b mv )
    : GkXfer out ( __lm_ram_start m gone ( vec_new [GkPinCopy] ) F )
    ? ( __lm_ram_done m out ) {} { ^ F }
    : ~ i j 0
    ~ < j ( vec_len [i] mv ) {
        : i s ( vec_at [i] mv j )
        : i t ( vec_at [i] mv + j 1 )
        : ~ b ok T
        : ~ i p 0
        ~ < p . m xp_np {
            : i sb ( vec_at [i] . . m xc stride p )
            : GkBuf pool ( vec_at [GkBuf] . . m xc pool p )
            = ok & ok ( gk_dbuf_copy . m kit ( gk_buf_view pool / * t sb 4 / sb 4 ) ( gk_buf_view pool / * s sb 4 / sb 4 ) )
            : b _w ( vec_set [LkW] . . m xc slotw + * t 3 p ( lk_w_at pool * t sb ( vec_at [i] . . m xc pgt p ) sb ) )
            = p + p 1
        }
        ? ok {} {
            // (part of one expert over another)
            : ( Vec i ) tv ( vec_new [i] )
            ( vec_push [i] tv t )
            ( __lm_xc_drop m tv )
            ^ F
        }
        ( xc_moved . m xc s t )
        = j + j 2
    }
    ( xc_lend . m xc a b )
    ( __lm_xc_sync_at m )
    ^ T
}

// Where the context's buffers lie in the slots lent to them, for `cap`
// positions: buffer k at float off[k] of block pool[k], `slots` slots in
// all. Which block a buffer is in, and their order in it, are the same for
// every `cap`, so a buffer only ever moves up as the context grows.
: LmCtxLay { ( Vec i ) pool ( Vec i ) off ( Vec i ) n i slots }

// (each from a 256-byte line on: what a kernel may read in groups)
@ __lm_line i nf → i { ^ * / + nf 63 64 64 }

@ __lm_ctx_lay LlmImpl m i cap → LmCtxLay {
    : ( Vec i ) pool ( vec_new [i] )
    : ( Vec i ) off ( vec_new [i] )
    : ( Vec i ) n ( vec_new [i] )
    : ( Vec i ) used ( vec_zeroed [i] 3 )  // floats, for `cap`
    : ( Vec i ) load ( vec_zeroed [i] 3 )  // bytes for 1024 positions
    : ~ i k 0
    ~ < k ( vec_len [i] . m ctxkind ) {
        // (the block with the most slots left)
        : ~ i p 0
        : ~ i q 1
        ~ < q . m xp_np {
            ? < * ( vec_at [i] load q ) ( vec_at [i] . . m xc stride p ) * ( vec_at [i] load p ) ( vec_at [i] . . m xc stride q ) { = p q } {}
            = q + q 1
        }
        : i dv ( vec_at [i] . m ctxdiv k )
        : i nf ( __lm_ctx_floats ( vec_at [i] . m ctxpb k ) dv cap )
        ( vec_push [i] pool p )
        ( vec_push [i] off ( vec_at [i] used p ) )
        ( vec_push [i] n nf )
        : b _u ( vec_set [i] used p + ( vec_at [i] used p ) ( __lm_line nf ) )
        : b _l ( vec_set [i] load p + ( vec_at [i] load p ) / * 1024 ( vec_at [i] . m ctxpb k ) ? > dv 0 dv 1 )
        = k + k 1
    }
    : ~ i slots 0
    : ~ i p 0
    ~ < p . m xp_np {
        : i sb ( vec_at [i] . . m xc stride p )
        : i ns / + * 4 ( vec_at [i] used p ) - sb 1 sb
        ? > ns slots { = slots ns } {}
        = p + p 1
    }
    ^ @ LmCtxLay { pool off n slots }
}

// `n` floats of `buf` from o1 on moved to o2 ≥ o1 — by way of `by`, last
// piece first, where the two overlap.
@ __lm_move_up LlmImpl m GkBuf buf i o1 i o2 i n GkBuf by → b {
    ? == o1 o2 { ^ T } {}
    ? >= o2 + o1 n { ^ ( gk_dbuf_copy . m kit ( gk_buf_view buf o2 n ) ( gk_buf_view buf o1 n ) ) } {}
    : i bn ( gk_buf_len by )
    : ~ b ok T
    : ~ i e n
    ~ & ok > e 0 {
        : i q ? < e bn e bn
        = e - e q
        = ok ( gk_dbuf_copy . m kit by ( gk_buf_view buf + o1 e q ) )
        = ok & ok ( gk_dbuf_copy . m kit ( gk_buf_view buf + o2 e q ) ( gk_buf_view by 0 q ) )
    }
    ^ ok
}

// The context's buffers for `cap` positions in the expert cache's first
// slots, their rows with them; F, everything as it was, when that leaves the
// experts fewer slots than a step needs — or, not `tight`, than two layers
// have experts — or the device fails; but for rows that were moving over one
// another then: those are lost (ctx_lost).
@ __lm_ctx_lend inout LlmImpl m i cap b tight → b {
    : i h0 . . m xc head
    : LmCtxLay to ( __lm_ctx_lay m cap )
    // (two layers': a prompt's chunk replaces one's while it reads the
    // next's; with fewer it goes in rounds)
    : ~ i least * + LM_MTP_MAX 1 . m n_expert_used
    ? & ! tight < least * 2 . m n_expert { = least * 2 . m n_expert } {}
    ? < - - . . m xc slots . . m xc tail . to slots least { ^ F } {}
    ? | == 0 ( vec_len [GkBuf] . . m xc pool ) == 0 ( vec_len [i] . m ctxkind ) { ^ F } {}
    // (had before any row moves)
    : GkBuf by ? > h0 0 ( gk_dbuf_new . m kit 4194304 GK_F32 ) ( gk_buf_none GK_F32 )
    ? & > h0 0 ! ( gk_buf_ok by ) { ^ F } {}
    : i h1 ? > . to slots h0 . to slots h0
    ? > h1 h0 {
        // (room in RAM for the experts these slots hold)
        ( __lm_ram_size m * . m n_moe . m n_expert - h1 h0 )
        ? ( __lm_xc_lend m h0 h1 ) {} { ^ F }
    } {}
    : LmCtxLay was ( __lm_ctx_lay m . m ctx_cap )
    : ~ b ok T
    : ~ i k - ( vec_len [i] . to n ) 1
    ~ & ok >= k 0 {
        : GkBuf pool ( vec_at [GkBuf] . . m xc pool ( vec_at [i] . to pool k ) )
        : GkBuf old ( __lm_ctx_get m k )
        : i o2 ( vec_at [i] . to off k )
        = ok ? > h0 0 ( __lm_move_up m pool ( vec_at [i] . was off k ) o2 ( gk_buf_len old ) by ) ( gk_dbuf_copy . m kit ( gk_buf_view pool o2 ( gk_buf_len old ) ) old )
        = k - k 1
    }
    ? ok {} {
        ( xc_return . m xc h0 h1 )
        // (a snapshot's rows with them)
        ? > h0 0 {
            = . m ctx_lost T
            = . m snap_pos -1
        } {}
        ^ F
    }
    = . . m xc head h1
    = k 0
    ~ < k ( vec_len [i] . to n ) {
        // (buffers of their own go: the first time)
        ? > h0 0 {} { = . m dev_bytes - . m dev_bytes * 4 ( gk_buf_len ( __lm_ctx_get m k ) ) }
        ( __lm_ctx_put m k ( gk_buf_view ( vec_at [GkBuf] . . m xc pool ( vec_at [i] . to pool k ) ) ( vec_at [i] . to off k ) ( vec_at [i] . to n k ) ) )
        = k + k 1
    }
    = . m ctx_cap cap
    ^ T
}

// … or in buffers of their own, where the device has room for new and old
// at once beside what is kept for everything else (a cache with few slots,
// whose experts would not miss it).
@ __lm_ctx_own inout LlmImpl m i cap → b {
    : i free ( __lm_mem_free m )
    : ~ i want 0
    : ~ i k 0
    ~ < k ( vec_len [i] . m ctxkind ) {
        = want + want * 4 ( __lm_ctx_floats ( vec_at [i] . m ctxpb k ) ( vec_at [i] . m ctxdiv k ) cap )
        = k + k 1
    }
    ? > want - free ( __lm_xc_margin free ) { ^ F } {}
    : ( Vec GkBuf ) nbs ( __lm_ctx_try m cap )
    ? == ( vec_len [GkBuf] nbs ) ( vec_len [i] . m ctxkind ) {} { ^ F }
    : b lent > . . m xc head 0
    = k 0
    ~ < k ( vec_len [GkBuf] nbs ) {
        ? lent {} { = . m dev_bytes - . m dev_bytes * 4 ( gk_buf_len ( __lm_ctx_get m k ) ) }
        ( __lm_ctx_put m k ( mem_dup ( vec_at [GkBuf] nbs k ) ) )
        = k + k 1
    }
    ( xc_return . m xc 0 . . m xc head )
    = . . m xc head 0
    = . m ctx_cap cap
    ^ T
}

// The indexer's score buffers for `cap` positions. They are scratch, with
// nothing to copy, and may be a quarter of a gigabyte that the experts' slots
// do not lend: so the old ones go first, and where the device has no room for
// a chunk's scores, the new ones are for fewer positions at a time. F when not
// even a tile of them fits: then buffers for the context there is, or, if
// something else took that memory meanwhile, none until the next call that
// needs them (__lm_qsa_there).
@ __lm_qsa_fit inout LlmImpl m i cap → b {
    ? ( __lm_picks m ) {} { ^ T }
    : i nblk ( __lm_qsa_blocks_at m cap )
    : i old ( gk_buf_len . . m q4s qisc )
    ? & > old 0 <= * ( __lm_score_rows m nblk ) nblk old { ^ T } {}
    = . . m q4s qisc ( gk_buf_none GK_F32 )
    = . . m q4s qscr ( gk_buf_none GK_F32 )
    = . m dev_bytes - . m dev_bytes * 8 old
    ? ( __lm_qsa_make m nblk ) { ^ T } {}
    : b _o ( __lm_qsa_make m ( __lm_qsa_blocks_at m . m ctx_cap ) )
    ^ F
}

// Has a model that picks its keys by score the buffers for it?
@ __lm_qsa_there LlmImpl m → b { ^ | ! ( __lm_picks m ) ( gk_buf_ok . . m q4s qisc ) }

// Score buffers for rows of `nblk`, as many rows as the device has room for.
@ __lm_qsa_make inout LlmImpl m i nblk → b {
    : ~ i rows ( __lm_score_rows m nblk )
    ~ T {
        ? ( __lm_qsa_pair m * rows nblk ) { ^ T } {}
        ? <= rows 16 { ^ F } {}
        = rows ( __lm_rows16 / rows 2 )
    }
    ^ F
}

// Two score buffers of `n` floats, or none.
@ __lm_qsa_pair inout LlmImpl m i n → b {
    : GkBuf qa ( gk_dbuf_new . m kit n GK_F32 )
    : GkBuf qb ( gk_dbuf_new . m kit n GK_F32 )
    ? & ( gk_buf_ok qa ) ( gk_buf_ok qb ) {} { ^ F }
    = . . m q4s qisc qa
    = . . m q4s qscr qb
    = . m dev_bytes + . m dev_bytes * 8 n
    ^ T
}

// The context's buffers for `cap` positions, each made anew with the rows
// its present one holds copied in — all of them, or none (the device would
// not hold one, or a copy failed: what was made is let go).
@ __lm_ctx_try inout LlmImpl m i cap → ( Vec GkBuf ) {
    : ~ ( Vec GkBuf ) nbs ( vec_new [GkBuf] )
    : ~ i k 0
    ~ < k ( vec_len [i] . m ctxkind ) {
        : GkBuf old ( __lm_ctx_get m k )
        : GkBuf nb ( gk_dbuf_new . m kit ( __lm_ctx_floats ( vec_at [i] . m ctxpb k ) ( vec_at [i] . m ctxdiv k ) cap ) GK_F32 )
        ? & ( gk_buf_ok nb ) ( gk_dbuf_copy . m kit ( gk_buf_view nb 0 ( gk_buf_len old ) ) old ) {
            // (counted while it is held: a budgeted device's free memory)
            = . m dev_bytes + . m dev_bytes * 4 ( gk_buf_len nb )
            ( vec_push [GkBuf] nbs nb )
        } {
            ( __lm_ctx_drop m nbs )
            ^ nbs
        }
        = k + k 1
    }
    ^ nbs
}

// Buffers __lm_ctx_try made, let go (and uncounted).
@ __lm_ctx_drop inout LlmImpl m inout ( Vec GkBuf ) nbs → v {
    : ~ i k 0
    ~ < k ( vec_len [GkBuf] nbs ) {
        = . m dev_bytes - . m dev_bytes * 4 ( gk_buf_len ( vec_at [GkBuf] nbs k ) )
        = k + k 1
    }
    ( vec_clear [GkBuf] nbs )
}

// What a growing context leaves of `free` bytes of the device for
// everything else: a tenth, at least 512 MiB.
@ __lm_xc_margin i free → i { ^ ? > / free 10 536870912 / free 10 536870912 }

// The context's buffers holding positions through `need` − 1: under a
// growing context, ctx_cap doubled (up to n_ctx) when it is short, or — when
// that does not fit, or leaves the experts little — just `need`. The buffers
// grow into slots the expert cache lends, whose experts move into colder
// ones: no expert that is used is loaded again for it. The kept plans go
// (they hold the old addresses). F, the context as it was, when even `need`
// positions do not fit.
@ __lm_ctx_ensure inout LlmImpl m i need → b {
    ? | ! . m ctx_grow & <= need . m ctx_cap ( __lm_qsa_there m ) { ^ T } {}
    ? > need . m n_ctx { ^ F } {}
    : b _s ( gk_sync . m kit )
    ( vec_clear [LmPlan] . m plans )
    ? <= need . m ctx_cap { ^ ( __lm_qsa_fit m . m ctx_cap ) } {}
    : ~ i cap ? > * . m ctx_cap 2 need * . m ctx_cap 2 need
    ? > cap . m n_ctx { = cap . m n_ctx } {}
    : ~ b grown F
    : ~ b more T
    ~ & more ! grown {
        = grown & ( __lm_qsa_fit m cap ) | ( __lm_ctx_own m cap ) ( __lm_ctx_lend m cap <= cap need )
        ? & ! grown > cap need { = cap need } { = more F }
    }
    ? & grown ( _lm_verbose ) {
        : String gm ( string_from `[nurllama] context grown to ` )
        ( string_push_int gm . m ctx_cap )
        ( string_push_str gm ` positions, ` )
        ( string_push_int gm ( xc_room . m xc ) )
        ( string_push_str gm ` routed experts on the device` )
        ( nurl_eprintln ( string_data gm ) )
    } {}
    ^ grown
}

// The same, filled from host bytes (`bytes` holds at least nfloats*4).
@ __lm_scratch_from inout LlmImpl m i nfloats ( Vec u ) bytes → GkBuf {
    : GkBuf b ( __lm_scratch m nfloats )
    ? ( gk_buf_ok b ) {} { ^ b }
    ? ( gk_dbuf_upload_bytes . m kit b ( slice_prefix [u] ( slice_from_vec [u] bytes ) * nfloats 4 ) ) {} { = . m alloc_failed T }
    ^ b
}
// Per-layer tensor name: blk.<L>.<suffix>
@ __lm_tname i layer s suffix → String {
    : String nm ( string_from `blk.` )
    ( string_push_int nm layer )
    ( string_push_char nm 46 )
    ( string_push_str nm suffix )
    ^ nm
}

// ── the safetensors weight source ───────────────────────────────────
//
// Hugging Face names a tensor `model.layers.3.self_attn.q_proj.weight` where
// the GGUF calls it `blk.3.attn_q.weight`. Rather than teach every call site
// two vocabularies, the mapping happens HERE, inside the loader: the rest of
// the model code keeps asking for GGUF names and does not know which container
// answered.
//
// `` = this tensor has no safetensors counterpart (`output.weight` on a
// tied-embedding model, for one), which sends the caller down its normal
// absent-tensor path.
@ __lm_hf_name s name b gemma → String {
    ? ( nurl_str_eq name `token_embd.weight` ) { ^ ( string_from `model.embed_tokens.weight` ) } {}
    ? ( nurl_str_eq name `output_norm.weight` ) { ^ ( string_from `model.norm.weight` ) } {}
    // (absent from a tied-embedding checkpoint: the caller falls back)
    ? ( nurl_str_eq name `output.weight` ) { ^ ( string_from `lm_head.weight` ) } {}
    // blk.<L>.<suffix> → model.layers.<L>.<hf suffix>
    ? != 0 ( nurl_str_starts name `blk.` ) {} { ^ ( string_new ) }
    : i dot ( __lm_find_from name 4 46 )
    ? < dot 0 { ^ ( string_new ) } {}
    : s num ( nurl_str_slice name 4 - dot 4 )
    : s suf ( nurl_str_slice name + dot 1 - ( nurl_str_len name ) + dot 1 )
    : ~ s hf ``
    ? ( nurl_str_eq suf `attn_norm.weight` ) { = hf `input_layernorm.weight` } {}
    ? ( nurl_str_eq suf `attn_q.weight` ) { = hf `self_attn.q_proj.weight` } {}
    ? ( nurl_str_eq suf `attn_k.weight` ) { = hf `self_attn.k_proj.weight` } {}
    ? ( nurl_str_eq suf `attn_v.weight` ) { = hf `self_attn.v_proj.weight` } {}
    ? ( nurl_str_eq suf `attn_output.weight` ) { = hf `self_attn.o_proj.weight` } {}
    ? ( nurl_str_eq suf `attn_q_norm.weight` ) { = hf `self_attn.q_norm.weight` } {}
    ? ( nurl_str_eq suf `attn_k_norm.weight` ) { = hf `self_attn.k_norm.weight` } {}
    ? ( nurl_str_eq suf `attn_q.bias` ) { = hf `self_attn.q_proj.bias` } {}
    ? ( nurl_str_eq suf `attn_k.bias` ) { = hf `self_attn.k_proj.bias` } {}
    ? ( nurl_str_eq suf `attn_v.bias` ) { = hf `self_attn.v_proj.bias` } {}
    // The post-attention/pre-FFN norm NAMES collide across architectures:
    // HF llama/qwen2/phi3 call the PRE-FFN norm (GGUF ffn_norm)
    // `post_attention_layernorm`, while HF gemma3 uses that name for its
    // EXTRA norm on the attention output (GGUF post_attention_norm) and
    // calls the pre-FFN norm `pre_feedforward_layernorm`. Mapping them
    // gemma-style unconditionally made a llama checkpoint's pre-FFN norm
    // load as gemma's post-attention norm — silently ENABLING an extra
    // normalization and shredding the forward pass.
    ? & gemma != 0 ( nurl_str_eq suf `post_attention_norm.weight` ) { = hf `post_attention_layernorm.weight` } {}
    ? ( nurl_str_eq suf `ffn_norm.weight` ) {
        = hf ? gemma `pre_feedforward_layernorm.weight` `post_attention_layernorm.weight`
    } {}
    ? & gemma != 0 ( nurl_str_eq suf `post_ffw_norm.weight` ) { = hf `post_feedforward_layernorm.weight` } {}
    ? ( nurl_str_eq suf `ffn_gate.weight` ) { = hf `mlp.gate_proj.weight` } {}
    ? ( nurl_str_eq suf `ffn_up.weight` ) { = hf `mlp.up_proj.weight` } {}
    ? ( nurl_str_eq suf `ffn_down.weight` ) { = hf `mlp.down_proj.weight` } {}
    // MLA (DeepSeek-style low-rank attention) and its DSA indexer
    ? ( nurl_str_eq suf `attn_q_a.weight` ) { = hf `self_attn.q_a_proj.weight` } {}
    ? ( nurl_str_eq suf `attn_q_a_norm.weight` ) { = hf `self_attn.q_a_layernorm.weight` } {}
    ? ( nurl_str_eq suf `attn_q_b.weight` ) { = hf `self_attn.q_b_proj.weight` } {}
    ? ( nurl_str_eq suf `attn_kv_a_mqa.weight` ) { = hf `self_attn.kv_a_proj_with_mqa.weight` } {}
    ? ( nurl_str_eq suf `attn_kv_a_norm.weight` ) { = hf `self_attn.kv_a_layernorm.weight` } {}
    ? ( nurl_str_eq suf `indexer.attn_q_b.weight` ) { = hf `self_attn.indexer.wq_b.weight` } {}
    ? ( nurl_str_eq suf `indexer.attn_k.weight` ) { = hf `self_attn.indexer.wk.weight` } {}
    ? ( nurl_str_eq suf `indexer.k_norm.weight` ) { = hf `self_attn.indexer.k_norm.weight` } {}
    ? ( nurl_str_eq suf `indexer.k_norm.bias` ) { = hf `self_attn.indexer.k_norm.bias` } {}
    ? ( nurl_str_eq suf `indexer.proj.weight` ) { = hf `self_attn.indexer.weights_proj.weight` } {}
    // a Mixture of Experts' router and shared expert (the routed experts'
    // stacks are composed: __lm_st_f32)
    ? ( nurl_str_eq suf `ffn_gate_inp.weight` ) { = hf `mlp.gate.weight` } {}
    ? ( nurl_str_eq suf `exp_probs_b.bias` ) { = hf `mlp.gate.e_score_correction_bias` } {}
    ? ( nurl_str_eq suf `ffn_gate_shexp.weight` ) { = hf `mlp.shared_experts.gate_proj.weight` } {}
    ? ( nurl_str_eq suf `ffn_up_shexp.weight` ) { = hf `mlp.shared_experts.up_proj.weight` } {}
    ? ( nurl_str_eq suf `ffn_down_shexp.weight` ) { = hf `mlp.shared_experts.down_proj.weight` } {}
    ? == 0 ( nurl_str_len hf ) { ^ ( string_new ) } {}
    : String out ( string_from `model.layers.` )
    ( string_push_str out num )
    ( string_push_char out 46 )
    ( string_push_str out hf )
    ^ out
}

// Tensor `name`'s name in the checkpoint of the model loaded.
@ __lm_hf_of LlmImpl m s name → String { ^ ? . . m lo on ( __lm_hf_name_do name ) ( __lm_hf_name name . m st_norm_add1 ) }

// … in a dory2 checkpoint, whose layers call every mixer and FFN `mixer`.
@ __lm_hf_name_do s name → String {
    : ( Vec String ) of ( string_split ( string_from `token_embd.weight=embed_tokens.weight output_norm.weight=norm_f.weight loop_cond_up=loop_conditioner.mlp.0 loop_cond_down=loop_conditioner.mlp.2 loop_entry_norm=loop_seam.entry_norm loop_entry_gamma=loop_seam.entry_gamma loop_entry_beta=loop_seam.entry_beta loop_exit_gate=loop_seam.exit_gate loop_input_mix=loop_seam.input_mix state_update=state_update.proj state_alpha.weight=state_update.base_alpha_raw attn_norm=norm attn_q=mixer.q_proj attn_k=mixer.k_proj attn_v=mixer.v_proj attn_gate=mixer.z_proj ffn_up=mixer.up_proj ffn_down=mixer.down_proj ssm_out=mixer.out_proj attn_output=mixer.o_proj ssm_alpha=mixer.a_proj ssm_beta=mixer.b_proj ssm_conv1d=mixer.conv1d ssm_norm=mixer.norm ssm_dt.bias=mixer.dt_bias ssm_a=mixer.A_log loop_gamma=loop_conditioning.gamma_head loop_beta=loop_conditioning.beta_head loop_gate=loop_conditioning.gate_head loop_adapter_gate=loop_conditioning.adapter_gate loop_adapter_up=loop_conditioning.up_proj loop_adapter_down=loop_conditioning.down_proj` ) ` ` )
    ? ( nurl_str_eq name `output.weight` ) { ^ ( string_from `lm_head.weight` ) } {}
    : String out ( string_from `model.` )
    : ~ s suf name
    ? != 0 ( nurl_str_starts name `blk.` ) {
        : i dot ( __lm_find_from name 4 46 )
        ? < dot 0 { ^ ( string_new ) } {}
        ( string_push_str out `layers.` )
        ( string_push_str out ( nurl_str_slice name 4 - dot 3 ) )
        = suf ( nurl_str_slice name + dot 1 - ( nurl_str_len name ) + dot 1 )
    } {}
    // (a whole name, or one that `.weight` or `.bias` follows)
    : i end ? != 0 ( nurl_str_ends suf `.weight` ) - ( nurl_str_len suf ) 7 ? != 0 ( nurl_str_ends suf `.bias` ) - ( nurl_str_len suf ) 5 ( nurl_str_len suf )
    : ~ i k 0
    ~ < k ( vec_len [String] of ) {
        : s e ( string_data ( vec_at [String] of k ) )
        : i eq ( __lm_find_from e 0 61 )
        : s from ( nurl_str_slice e 0 eq )
        : s to ( nurl_str_slice e + eq 1 - ( nurl_str_len e ) + eq 1 )
        ? ( nurl_str_eq from suf ) { ( string_push_str out to ) ^ out } {}
        ? ( nurl_str_eq from ( nurl_str_slice suf 0 end ) ) {
            ( string_push_str out to )
            ( string_push_str out ( nurl_str_slice suf end - ( nurl_str_len suf ) end ) )
            ^ out
        } {}
        = k + k 1
    }
    ^ ( string_new )
}

// Index of byte `ch` at or after `from`, or -1.
@ __lm_find_from s str i from i ch → i {
    : ( Slice u ) str_v ( slice_of_str str )
    : i n ( nurl_str_len str )
    : ~ i k from
    ~ < k n {
        ? == ( slice_byte str_v k ) ch { ^ k } {}
        = k + k 1
    }
    ^ -1
}

// HF → llama.cpp rope-lane permutation for a NORM-rope (llama-family)
// model's q/k tensors loaded from a safetensors checkpoint. HF stores the
// rotary lanes HALF-SPLIT (the pair is (j, j+rd/2)); the NORM rope kernel
// rotates ADJACENT lanes (2j, 2j+1) — llama.cpp's GGUF converter permutes
// at conversion time, so the GGUF carries interleaved lanes and the kernel
// matches. A checkpoint loaded via --weights got NO such permutation: every
// genuine HF llama-family checkpoint ran with misrotated q/k and produced
// fluent-looking garbage (the qwen2/gemma3/phi3 verifications never caught
// it — those are NEOX, which needs no permute). Interleave here, on the
// dequanted f32 bytes, before upload: out-lane (h·hd + 2j) ← (h·hd + j),
// (h·hd + 2j+1) ← (h·hd + rd/2 + j) for j < rd/2; lanes ≥ rd untouched.
// A weight permutes ROW blocks of the [out, in] tensor; a bias, elements.
@ __lm_st_rope_permute inout LlmImpl m s name ( Vec u ) raw → v {
    ? == . m rope_style 0 {} { ^ v }
    : b isq | != 0 ( nurl_str_ends name `attn_q.weight` ) != 0 ( nurl_str_ends name `attn_q.bias` )
    : b isk | != 0 ( nurl_str_ends name `attn_k.weight` ) != 0 ( nurl_str_ends name `attn_k.bias` )
    ? | isq isk {} { ^ v }
    : i heads ? isq . m n_head . m n_kv
    : i hd . m head_dim
    : i rd . m rope_dim
    : i out * heads hd
    : i total ( vec_len [u] raw )
    ? & > out 0 == % total * out 4 0 {} { ^ v }
    : i rowb / total out
    : i half / rd 2
    : ( Vec u ) tmp ( vec_with_cap [u] * hd rowb )
    : ~ i k 0
    ~ < k * hd rowb { ( vec_push [u] tmp # u 0 ) = k + k 1 }
    : ~ i h 0
    ~ < h heads {
        : i base * * h hd rowb
        // stage the head's permuted lanes
        : ~ i j 0
        ~ < j half {
            : ~ i c 0
            ~ < c rowb {
                : u ve ?? ( vec_get [u] raw + base + * j rowb c ) { T x → x F → # u 0 }
                ( vec_set [u] tmp + * * 2 j rowb c ve )
                : u vo ?? ( vec_get [u] raw + base + * + half j rowb c ) { T x → x F → # u 0 }
                ( vec_set [u] tmp + * + * 2 j 1 rowb c vo )
                = c + c 1
            }
            = j + j 1
        }
        // lanes past the rotary span pass through
        = j rd
        ~ < j hd {
            : ~ i c2 0
            ~ < c2 rowb {
                : u vv ?? ( vec_get [u] raw + base + * j rowb c2 ) { T x → x F → # u 0 }
                ( vec_set [u] tmp + * j rowb c2 vv )
                = c2 + c2 1
            }
            = j + j 1
        }
        // write back
        = k 0
        ~ < k * hd rowb {
            : u wv ?? ( vec_get [u] tmp k ) { T x → x F → # u 0 }
            ( vec_set [u] raw + base k wv )
            = k + k 1
        }
        = h + h 1
    }
}

// Upload one tensor from the safetensors file, as f32. Returns -1 when the
// file has no such tensor.
//
// gemma's `1 + w` norm weights are a property of the CONTAINER, not of the
// architecture: the GGUF converter folds the +1 into the stored tensor, and
// the safetensors file — the original checkpoint — does not. So the fold has
// to happen here, on this path only. (Getting this wrong is not subtle: the
// model produces confident nonsense, which is exactly how it was found the
// first time.)
@ __lm_upload_st inout LlmImpl m s name → LkW {
    : StSet ss ?? . m st { T s0 → s0 F → { ^ ( lk_w_none ) } }
    // an EXL3 linear: the HF name's tensor group (trellis, suh, svh), for
    // any architecture's linear
    : String hf ( __lm_hf_of m name )
    ? & > ( string_len hf ) 7 != 0 ( nurl_str_ends ( string_data hf ) `.weight` ) {
        : String base ( string_substr hf 0 - ( string_len hf ) 7 )
        : String tn ( string_clone base )
        ( string_push_str tn `.trellis` )
        : i th ( stset_find ss ( string_data tn ) )
        ? >= th 0 {
            ? . m exl3_on {} {
                = . m exl3 ( exl3_luts . m kit )
                : i span * LM_CHUNK ( stset_exl3_span ss )
                = . m exl3_aux ( __lm_scratch m span )
                = . m dev_bytes + . m dev_bytes * 3 * 65536 4
                = . m exl3_on T
            }
            ?? ( exl3_upload . m kit ( stset_file ss th ) ( string_data base ) . m exl3 . m exl3_aux ) {
                T w → { ^ w }
                F e → { ( nurl_eprintln ( string_data e ) ) ^ ( lk_w_none ) }
            }
        } {}
    } {}
    // (a looped model's matrices are read as often as it loops: bf16 as stored)
    ? . . m lo on {
        : i h ( stset_find ss ( string_data hf ) )
        ? < h 0 { ^ ( lk_w_none ) } {}
        : StTensor t ( stset_tensor ss h )
        ? & & == . t dtype ( st_dtype_of `BF16` ) == . t nd 2 ( _lm_native 30 . t d1 ) {
            : ( Vec ( Slice u ) ) one ( vec_new [( Slice u )] )
            ( vec_push [( Slice u )] one ( st_tensor_bytes ( stset_file ss h ) t ) )
            ^ ( __lm_up_bf16 m one . t d1 name )
        } {}
    } {}
    ?? ( __lm_st_f32 m name ) {
        T raw → { ^ ( __lm_up_f32 m raw ) }
        F → { ^ ( lk_w_none ) }
    }
}

// Does the safetensors source `ss` supply tensor `name` (a GGUF name)?
// The lookups __lm_upload_st and __lm_st_f32 make, without reading: an
// EXL3 group, the routed experts' stack (per expert, fused, or EXL3 groups
// the expert cache reads), MLA's kv_b_proj, or the one HF tensor. A tensor
// it does not supply is the GGUF's (__lm_upload, __lm_upload_f).
@ _lm_st_supplies inout LlmImpl m StSet ss s name → b {
    : String hf ( __lm_hf_of m name )
    ? & > ( string_len hf ) 7 != 0 ( nurl_str_ends ( string_data hf ) `.weight` ) {
        : String tn ( string_substr hf 0 - ( string_len hf ) 7 )
        ( string_push_str tn `.trellis` )
        ? >= ( stset_find ss ( string_data tn ) ) 0 { ^ T } {}
    } {}
    ? != 0 ( nurl_str_starts name `blk.` ) {
        : i dot ( __lm_find_from name 4 46 )
        : s num ( nurl_str_slice name 4 - dot 4 )
        : s suf ( nurl_str_slice name + dot 1 - ( nurl_str_len name ) + dot 1 )
        : String pre ( string_from `model.layers.` )
        ( string_push_str pre num )
        ( string_push_char pre 46 )
        ? | | ( nurl_str_eq suf `ffn_gate_exps.weight` ) ( nurl_str_eq suf `ffn_up_exps.weight` ) ( nurl_str_eq suf `ffn_down_exps.weight` ) {
            : s proj ? ( nurl_str_eq suf `ffn_gate_exps.weight` ) `gate_proj` ? ( nurl_str_eq suf `ffn_up_exps.weight` ) `up_proj` `down_proj`
            : String e0 ( string_clone pre )
            ( string_push_str e0 `mlp.experts.0.` )
            ( string_push_str e0 proj )
            ? | >= ( _exl3_part ss ( string_data e0 ) -1 `trellis` ) 0 >= ( _exl3_part ss ( string_data e0 ) 0 `trellis` ) 0 { ^ T } {}
            ( string_push_str e0 `.weight` )
            // as __lm_st_experts reads the stack: every expert's own tensor,
            // or, with no expert 0, the fused one. An expert 0 with a later
            // expert missing is not the source's stack: the load takes the
            // GGUF's (__lm_upload), and the planner counts it.
            ? >= ( stset_find ss ( string_data e0 ) ) 0 {
                : ~ i e 1
                ~ < e . m n_expert {
                    : String en ( string_clone pre )
                    ( string_push_str en `mlp.experts.` )
                    ( string_push_int en e )
                    ( string_push_char en 46 )
                    ( string_push_str en proj )
                    ( string_push_str en `.weight` )
                    ? < ( stset_find ss ( string_data en ) ) 0 { ^ F } {}
                    = e + e 1
                }
                ^ T
            } {}
            : String fz ( string_clone pre )
            ( string_push_str fz ? ( nurl_str_eq proj `down_proj` ) `mlp.experts.down_proj` `mlp.experts.gate_up_proj` )
            ^ >= ( stset_find ss ( string_data fz ) ) 0
        } {}
        ? | ( nurl_str_eq suf `attn_k_b.weight` ) ( nurl_str_eq suf `attn_v_b.weight` ) {
            : String kvn ( string_clone pre )
            ( string_push_str kvn `self_attn.kv_b_proj.weight` )
            ^ >= ( stset_find ss ( string_data kvn ) ) 0
        } {}
    } {}
    ? == 0 ( string_len hf ) { ^ F } {}
    ^ >= ( stset_find ss ( string_data hf ) ) 0
}

// Tensor `name` (a GGUF name) from the safetensors source as f32 bytes in
// the GGUF's layout, or F when the source has none. Most are one HF tensor
// (permuted for a NORM rotary, +1 for gemma's norms); two are composed:
//   blk.L.ffn_{gate,up,down}_exps   the routed experts' stack, expert-major,
//                                   from mlp.experts.E.<proj> (or
//                                   transformers 5's fused gate_up_proj /
//                                   down_proj)
//   blk.L.attn_k_b / attn_v_b       MLA's per-head k_b ([kv_lora × nope],
//                                   transposed) and v_b ([v × kv_lora]) out
//                                   of kv_b_proj — llama.cpp's split
@ __lm_st_f32 inout LlmImpl m s name → ?( Vec u ) {
    : StSet ss ?? . m st { T s0 → s0 F → { ^ @ ?( Vec u ) { F } } }
    ? != 0 ( nurl_str_starts name `blk.` ) {
        : i dot ( __lm_find_from name 4 46 )
        : s num ( nurl_str_slice name 4 - dot 4 )
        : s suf ( nurl_str_slice name + dot 1 - ( nurl_str_len name ) + dot 1 )
        : String pre ( string_from `model.layers.` )
        ( string_push_str pre num )
        ( string_push_char pre 46 )
        ? | | ( nurl_str_eq suf `ffn_gate_exps.weight` ) ( nurl_str_eq suf `ffn_up_exps.weight` ) ( nurl_str_eq suf `ffn_down_exps.weight` ) {
            : s proj ? ( nurl_str_eq suf `ffn_gate_exps.weight` ) `gate_proj` ? ( nurl_str_eq suf `ffn_up_exps.weight` ) `up_proj` `down_proj`
            ^ ( __lm_st_experts m ss ( string_data pre ) proj )
        } {}
        ? | ( nurl_str_eq suf `attn_k_b.weight` ) ( nurl_str_eq suf `attn_v_b.weight` ) {
            : String kvn ( string_clone pre )
            ( string_push_str kvn `self_attn.kv_b_proj.weight` )
            : i h ( stset_find ss ( string_data kvn ) )
            ? < h 0 { ^ @ ?( Vec u ) { F } } {}
            ?? ( stset_dequant ss h ) {
                T kv → { ^ @ ?( Vec u ) { T ( __lm_kvb_split m kv != 0 ( nurl_str_eq suf `attn_k_b.weight` ) ) } }
                F _ → { ^ @ ?( Vec u ) { F } }
            }
        } {}
    } {}
    : String hf ( __lm_hf_of m name )
    ? == 0 ( string_len hf ) { ^ @ ?( Vec u ) { F } } {}
    : i h ( stset_find ss ( string_data hf ) )
    ? < h 0 { ^ @ ?( Vec u ) { F } } {}
    : b is_norm != 0 ( nurl_str_ends ( string_data hf ) `norm.weight` )
    ?? ( stset_dequant ss h ) {
        T raw → {
            // (dory2: no rotary; the decay's rate is stored as log −A)
            ? . . m lo on {
                ? != 0 ( nurl_str_ends name `.ssm_a` ) { ^ @ ?( Vec u ) { T ( __lm_neg_exp raw ) } } {}
                ^ @ ?( Vec u ) { T raw }
            } {}
            ( __lm_st_rope_permute m name raw )
            ? & . m st_norm_add1 is_norm { ( __lm_add1 raw ) } {}
            ^ @ ?( Vec u ) { T raw }
        }
        F _ → { ^ @ ?( Vec u ) { F } }
    }
}

// −exp of every f32 in `raw`.
@ __lm_neg_exp ( Vec u ) raw → ( Vec u ) {
    : ( Vec u ) out ( vec_with_cap [u] ( vec_len [u] raw ) )
    : ( Slice u ) rv ( slice_from_vec [u] raw )
    : ~ i k 0
    ~ < k / ( vec_len [u] raw ) 4 {
        ( bytes_push_u32_le out # u32 ( f32_to_bits # f32 - 0.0 ( exp # f ( bits_to_f32 ( slice_u32_le rv * 4 k ) ) ) ) )
        = k + k 1
    }
    ^ out
}

// The routed experts' stack for projection `proj` of layer prefix `pre`
// (`model.layers.L.`), expert-major f32: each expert's [rows × cols]
// matrix after the previous one's.
@ __lm_st_experts inout LlmImpl m StSet ss s pre s proj → ?( Vec u ) {
    : ( Vec u ) out ( vec_new [u] )
    : ~ i e 0
    ~ < e . m n_expert {
        : String nm ( string_from pre )
        ( string_push_str nm `mlp.experts.` )
        ( string_push_int nm e )
        ( string_push_char nm 46 )
        ( string_push_str nm proj )
        ( string_push_str nm `.weight` )
        : i h ( stset_find ss ( string_data nm ) )
        ? < h 0 {
            ? > e 0 { ^ @ ?( Vec u ) { F } } {}
            ^ ( __lm_st_experts_fused m ss pre proj )
        } {}
        ?? ( stset_dequant ss h ) {
            T raw → { ( vec_extend [u] out raw ) }
            F _ → { ^ @ ?( Vec u ) { F } }
        }
        = e + e 1
    }
    ^ @ ?( Vec u ) { T out }
}

// transformers 5's fused experts: mlp.experts.gate_up_proj [E, 2·ff, n_embd]
// (each expert's gate rows, then its up rows) and mlp.experts.down_proj
// [E, n_embd, ff] — already expert-major.
@ __lm_st_experts_fused inout LlmImpl m StSet ss s pre s proj → ?( Vec u ) {
    : b down != 0 ( nurl_str_eq proj `down_proj` )
    : String nm ( string_from pre )
    ( string_push_str nm ? down `mlp.experts.down_proj` `mlp.experts.gate_up_proj` )
    : i h ( stset_find ss ( string_data nm ) )
    ? < h 0 { ^ @ ?( Vec u ) { F } } {}
    : ( Vec u ) raw ?? ( stset_dequant ss h ) { T r → r F _ → { ^ @ ?( Vec u ) { F } } }
    ? down { ^ @ ?( Vec u ) { T raw } } {}
    // one projection's half of every expert's gate_up block
    : i half * * . m moe_ff . m n_embd 4
    : i first ? ( nurl_str_eq proj `gate_proj` ) 0 half
    : ( Vec u ) out ( vec_with_cap [u] * half . m n_expert )
    : ( Slice u ) rv ( slice_from_vec [u] raw )
    : ~ i e 0
    ~ < e . m n_expert {
        : ( Slice u ) part ( slice_window [u] rv + * e * 2 half first half )
        : ~ i j 0
        ~ < j half { ( vec_push [u] out ( slice_at [u] part j ) ) = j + j 1 }
        = e + e 1
    }
    ^ @ ?( Vec u ) { T out }
}

// MLA's kv_b_proj [n_head·(nope + v), kv_lora] (f32 bytes) split as
// llama.cpp splits it: k_b, per head the [kv_lora × nope] transpose of the
// head's first nope rows; v_b, per head its last v rows [v × kv_lora].
@ __lm_kvb_split inout LlmImpl m ( Vec u ) kv b want_k → ( Vec u ) {
    : i nh . m n_head
    : i nope . m qk_nope
    : i vm . m v_mla
    : i kvl . m kv_lora
    : i per + nope vm
    : ( Slice u ) src ( slice_from_vec [u] kv )
    : ( Vec u ) out ( vec_with_cap [u] * * * nh ? want_k nope vm kvl 4 )
    : ~ i h 0
    ~ < h nh {
        : i r0 * h per
        ? want_k {
            : ~ i r 0
            ~ < r kvl {
                : ~ i c 0
                ~ < c nope {
                    ( bytes_push_u32_le out # u32 ( slice_u32_le src * 4 + * + r0 c kvl r ) )
                    = c + c 1
                }
                = r + r 1
            }
        } {
            : ~ i r 0
            ~ < r vm {
                : ~ i c 0
                ~ < c kvl {
                    ( bytes_push_u32_le out # u32 ( slice_u32_le src * 4 + * + + r0 nope r kvl c ) )
                    = c + c 1
                }
                = r + r 1
            }
        }
        = h + h 1
    }
    ^ out
}

// Tensor `name` as f32 bytes from either source — the safetensors one
// first, as __lm_upload looks — or F.
@ __lm_f32_of inout LlmImpl m Gguf gg s name → ?( Vec u ) {
    ?? ( __lm_st_f32 m name ) { T raw → { ^ @ ?( Vec u ) { T raw } } F → {} }
    : i ti ( gguf_find_tensor gg name )
    ? < ti 0 { ^ @ ?( Vec u ) { F } } {}
    ?? ( gguf_dequant gg ti ) {
        T raw → { ^ @ ?( Vec u ) { T raw } }
        F _ → { ^ @ ?( Vec u ) { F } }
    }
}

// Whether the model has tensor `name` (a GGUF name), in either source.
@ __lm_has inout LlmImpl m Gguf gg s name → b {
    ?? . m st {
        T ss → {
            : String hf ( __lm_hf_of m name )
            ? > ( string_len hf ) 0 {
                ? >= ( stset_find ss ( string_data hf ) ) 0 { ^ T } {}
                : String tn ( string_substr hf 0 - ( string_len hf ) 7 )
                ( string_push_str tn `.trellis` )
                ? >= ( stset_find ss ( string_data tn ) ) 0 { ^ T } {}
            } {}
        }
        F → {}
    }
    ^ >= ( gguf_find_tensor gg name ) 0
}
// x ← x + 1 over a buffer of f32 bytes, in place (see __lm_upload_st).
@ __lm_add1 ( Vec u ) raw → v {
    : ( Slice u ) p ( slice_from_vec [u] raw )
    : i n / ( slice_len [u] p ) 4
    : ~ i k 0
    ~ < k n {
        : f v # f ( bits_to_f32 ( slice_u32_le p * k 4 ) )
        ( slice_put_u32_le p * k 4 # i ( f32_to_bits # f32 + v 1.0 ) )
        = k + k 1
    }
}

// Optional per-layer tensor: device pointer, or -1 when the model has
// none (biases are architecture-dependent). Always uploaded as f32 —
// a bias is a single row, so the dequant cost is nil.
@ __lm_upload_opt inout LlmImpl m Gguf gg i layer s suffix → GkBuf {
    : String nm ( __lm_tname layer suffix )
    ^ ( __lm_upload_f m gg ( string_data nm ) )
}
// Tensor `name` for a reader of f32 (a norm, a bias, rope factors): f32 on
// the device, none when absent or failed. __lm_upload keeps f16 / bf16 in
// their own type for the matmuls, with no f32 view; so here every type is
// widened on the host — these are single rows, the cost is nil.
@ __lm_upload_f inout LlmImpl m Gguf gg s name → GkBuf {
    ?? . m st {
        T ss → {
            : LkW d ( __lm_upload_st m name )
            ? ( lk_w_ok d ) { ^ . d f } {}
        }
        F → {}
    }
    : i ti ( gguf_find_tensor gg name )
    ? < ti 0 { ^ ( gk_buf_none GK_F32 ) } {}
    ?? ( gguf_dequant gg ti ) {
        T raw → {
            : LkW d ( __lm_up_f32 m raw )
            ^ . d f
        }
        F e → {
            ^ ( gk_buf_none GK_F32 )
        }
    }
}
// One layer's tensor `suffix`, uploaded (none when it is missing or failed).
@ __lm_upload_layer inout LlmImpl m Gguf gg i layer s suffix → LmW {
    : String nm ( __lm_tname layer suffix )
    : i w ( __lm_ws_idx nm )
    ? ( __lm_ws_wants m w ) { ^ ( __lm_ws_take m gg w ( string_data nm ) ) } {}
    ^ @ LmW { ( __lm_upload_pk m gg ( string_data nm ) ) 0 }
}

// ── f16 and bf16 matrices packed without loss (pbf.nu) ───────────────────────────

// A tensor that was planned packed did not pack; and a load that failed then,
// of memory or because that tensor was to stream, is made again with none
// packed (llm_open_st).
: ~ b g_lm_pack_fell F

: ~ b g_lm_pack_off F

// Does this tensor go up packed? A dense model's f16 and bf16 matrices that
// only matvecs read (NURLLAMA_PACK=0: none).
@ __lm_packs LlmImpl m Gguf gg GgufTensor t → b {
    ? & & & & & . m warp | == . t gtype 1 == . t gtype 30 == . m n_expert 0 >= . t d1 128 == . t d2 1 ( lk_pbf_ok . t d0 ) {} { ^ F }
    ? | ! ( _lm_native . t gtype . t d0 ) ( __lm_has_st m ) { ^ F } {}
    // (a looped model's all are, but for the tokens' table)
    : ~ b role | ( string_eq_raw . t name `output.weight` ) & . . m lo on ! ( string_eq_raw . t name `token_embd.weight` )
    ? role {} {
        ? < ( __lm_tensor_layer . t name ) 0 { ^ F } {}
        = role | | ( string_ends_with . t name `.attn_q.weight` ) ( string_ends_with . t name `.attn_k.weight` ) ( string_ends_with . t name `.attn_v.weight` )
        = role | | role ( string_ends_with . t name `.attn_output.weight` ) ( string_ends_with . t name `.attn_gate.weight` )
        = role | | role ( string_ends_with . t name `.ffn_gate.weight` ) ( string_ends_with . t name `.ffn_down.weight` )
        // (phi3's gate and up are one tensor, read by rows)
        = role | role & ( string_ends_with . t name `.ffn_up.weight` ) == . t d1 . m n_ff
    }
    ? & role ( __lm_pack_on ) {} { ^ F }
    // (what the load is planned by: a tensor made otherwise would come out a
    // third larger than planned)
    ^ | == . t gtype 30 ( lk_pbf_likely ( gguf_tensor_bytes gg t ) )
}

@ __lm_pack_on → b { ?? ( env_get `NURLLAMA_PACK` ) { T v → { ^ & ! g_lm_pack_off ! ( string_eq_raw v `0` ) } F → { ^ ! g_lm_pack_off } } }

// The bytes a tensor takes on the device.
@ __lm_tt_bytes LlmImpl m Gguf gg GgufTensor t → i { ^ ? ( __lm_packs m gg t ) ( lk_pbf_bytes . t nbytes ) . t nbytes }

// `rows` rows of f16 (bf: bf16) in `src` packed into `dst` as its rows from
// `at` on, a few at a time, the values it has a list for in `list`: F when the
// device failed. `fits` F: it does not pack, the list too long for the weight's
// `all` rows.
@ __lm_pack_into inout LlmImpl m ( Slice u ) src b bf i cols i rows i all GkBuf dst i at inout ( Vec u ) list inout b fits → b {
    : i rb * 2 cols
    : ~ i step / 67108864 rb
    ? < step 1 { = step 1 } {}
    ? > step rows { = step rows } {}
    : GkBuf raw ( gk_dbuf_new . m kit / * step rb 4 GK_F32 )
    : GkBuf cnt ( gk_dbuf_new . m kit / * step cols 32 GK_F32 )
    ? & ( gk_buf_ok raw ) ( gk_buf_ok cnt ) {} { ^ F }
    : i packed ( lk_pbf_bytes * + at rows rb )
    : GpuHost host ( gpu_host_alloc * 4 ( gk_buf_len cnt ) )
    : ~ i r0 0
    ~ < r0 rows {
        : i n ? < - rows r0 step - rows r0 step
        : i ng / * n cols 32
        ? ( gk_hbuf_upload_bytes . m kit ( gk_hbuf_of raw 0 * n cols F ) ( slice_window [u] src * r0 rb * n rb ) ) {} { ^ F }
        : ~ ( Vec GkLaunch ) p ( vec_new [GkLaunch] )
        ? & ( lk_pbf_pack . m kit bf ( gk_bbuf_of raw 0 * n rb ) ( gk_bbuf_of dst 0 packed ) * + at r0 ( lk_pbf_bytes rb ) ( gk_buf_view cnt 0 ng ) cols n p ) ( lk_run p ) {} { ^ F }
        ? ( gk_dbuf_download_host . m kit ( gk_buf_view cnt 0 ng ) host ) {} { ^ F }
        : ~ i g 0
        ~ < g ng {
            : f lost ( gpu_host_get_f32 host g )
            ? > lost 0.0 { ( lk_pbf_misses bf ( slice_window [u] src * r0 rb * n rb ) g cols + at r0 list ) } {}
            ? > ( vec_len [u] list ) * 12 ( lk_pbf_most * all cols ) { = fits F = g ng } { = g + g 1 }
        }
        = r0 ? fits + r0 n rows
    }
    ^ T
}

// A packed weight in `b`, with its list.
@ __lm_w_pbf inout LlmImpl m GkBuf b i nb i rows ( Vec u ) list → LkW {
    : ~ LkW w ( __lm_w_of b LK_PBF nb )
    ? > ( vec_len [u] list ) 0 {
        : ( Vec u ) starts ( lk_pbf_rows list rows )
        : GkBuf l ( gk_dbuf_new . m kit / ( vec_len [u] list ) 4 GK_F32 )
        : GkBuf at ( gk_dbuf_new . m kit / ( vec_len [u] starts ) 4 GK_F32 )
        : b up & & & ( gk_buf_ok l ) ( gk_buf_ok at ) ( gk_dbuf_upload_bytes . m kit l ( slice_from_vec [u] list ) ) ( gk_dbuf_upload_bytes . m kit at ( slice_from_vec [u] starts ) )
        ? up {} { = . m alloc_failed T ^ ( lk_w_none ) }
        = . m dev_bytes + . m dev_bytes + ( vec_len [u] list ) ( vec_len [u] starts )
        = . w f at
        = . w aux l
    } {}
    ^ w
}

// __lm_upload, packed where the tensor is one that is.
@ __lm_upload_pk inout LlmImpl m Gguf gg s name → LkW {
    : i ti ( gguf_find_tensor gg name )
    ? < ti 0 { ^ ( __lm_upload m gg name ) } {}
    : GgufTensor t ( __lm_tensor gg ti )
    ? ( __lm_packs m gg t ) {} { ^ ( __lm_upload m gg name ) }
    ( la_at . m la gg ti )
    : i nb ( lk_pbf_bytes . t nbytes )
    : LmRoom was ( __lm_room m )
    ?? ( __lm_pack_try m gg t nb ) {
        T w → {
            ( gguf_tensor_dontneed gg t 0 . t nbytes )
            ^ w
        }
        F → {}
    }
    // (as it is, in place of the attempt — also of one the device failed: a
    // tensor that is there is never taken for one that is not)
    ( __lm_pack_no m name was )
    ^ ( __lm_upload m gg name )
}

// Tensor t in `nb` packed bytes, or F: its values do not pack, or the device
// had no room for it or failed.
@ __lm_pack_try inout LlmImpl m Gguf gg GgufTensor t i nb → ?LkW {
    : GkBuf b ( __lm_block m nb )
    : ~ ( Vec u ) list ( vec_new [u] )
    : ~ b fits T
    ? & & ( gk_buf_ok b ) ( __lm_pack_into m ( gguf_tensor_bytes gg t ) == . t gtype 30 . t d0 . t d1 . t d1 b 0 list fits ) fits {} { ^ @ ?LkW { F } }
    : LkW w ( __lm_w_pbf m b nb . t d1 list )
    ^ ? ( lk_w_ok w ) @ ?LkW { T w } @ ?LkW { F }
}

// Where the next block of weights goes, to give back what an attempt took.
: LmRoom { i arena_off i dev_bytes GkBuf chunk i chunk_off i chunk_len b failed }

@ __lm_room LlmImpl m → LmRoom { ^ @ LmRoom { . m arena_off . m dev_bytes ( mem_dup . m chunk ) . m chunk_off . m chunk_len . m alloc_failed } }

// Matrix `name` does not pack: what the attempt took since `was` goes back.
@ __lm_pack_no inout LlmImpl m s name LmRoom was → v {
    = g_lm_pack_fell T
    ? ( _lm_verbose ) {
        : String vm ( string_from `[nurllama] ` )
        ( string_push_str vm name )
        ( string_push_str vm ` goes up as it is: its values do not pack` )
        ( nurl_eprintln ( string_data vm ) )
    } {}
    ? > . m arena_len 0 { = . m arena_off . was arena_off } {}
    = . m chunk ( mem_dup . was chunk )
    = . m chunk_off . was chunk_off
    = . m chunk_len . was chunk_len
    = . m dev_bytes . was dev_bytes
    = . m alloc_failed . was failed
}

// The bf16 matrices `parts`, `cols` wide, one after another as one weight,
// packed where they do; `name` says which it is in the log.
@ __lm_up_bf16 inout LlmImpl m ( Vec ( Slice u ) ) parts i cols s name → LkW {
    : ~ i nb 0
    : ~ i k 0
    ~ < k ( vec_len [( Slice u )] parts ) { = nb + nb ( slice_len [u] ( vec_at [( Slice u )] parts k ) ) = k + k 1 }
    : i rows / nb * 2 cols
    ? & & & . m warp ( __lm_pack_on ) >= rows 128 ( lk_pbf_ok cols ) {
        : LmRoom was ( __lm_room m )
        : GkBuf b ( __lm_block m ( lk_pbf_bytes nb ) )
        : ~ ( Vec u ) list ( vec_new [u] )
        : ~ b fits ( gk_buf_ok b )
        : ~ i at 0
        = k 0
        ~ & fits < k ( vec_len [( Slice u )] parts ) {
            : ( Slice u ) src ( vec_at [( Slice u )] parts k )
            : i n / ( slice_len [u] src ) * 2 cols
            ? ( __lm_pack_into m src T cols n rows b at list fits ) {} { = fits F }
            = at + at n
            = k + k 1
        }
        ? fits {
            : LkW w ( __lm_w_pbf m b ( lk_pbf_bytes nb ) rows list )
            ? ( lk_w_ok w ) { ^ w } {}
        } {}
        ( __lm_pack_no m name was )
    } {}
    : GkBuf b ( __lm_block m nb )
    ? ( gk_buf_ok b ) {} { ^ ( lk_w_none ) }
    : ~ i off 0
    = k 0
    ~ < k ( vec_len [( Slice u )] parts ) {
        : ( Slice u ) src ( vec_at [( Slice u )] parts k )
        : i n ( slice_len [u] src )
        ? ( gk_hbuf_upload_bytes . m kit ( gk_hbuf_of b off / n 2 F ) src ) {} { = . m alloc_failed T ^ ( lk_w_none ) }
        = off + off n
        = k + k 1
    }
    ^ ( __lm_w_of b 30 nb )
}

// A norm or bias, as f32 (none when missing).
@ __lm_upload_layer_f inout LlmImpl m Gguf gg i layer s suffix → GkBuf {
    ^ ( __lm_upload_opt m gg layer suffix )
}

// gemma4's router reads its own norm of the residual: an RMSNorm without a
// weight, · 1/√n_embd, · ffn_gate_inp.scale — one RMSNorm whose weight is
// that scale over √n_embd. None where the layer states no such scale.
@ __lm_router_norm inout LlmImpl m Gguf gg i L → GkBuf {
    : String nm ( __lm_tname L `ffn_gate_inp.scale` )
    ?? ( __lm_f32_of m gg ( string_data nm ) ) {
        T raw → {
            : f k / 1.0 ( sqrt # f . m n_embd )
            : ~ ( Vec u ) w ( vec_with_cap [u] ( vec_len [u] raw ) )
            : ~ i j 0
            ~ < j / ( vec_len [u] raw ) 4 {
                : ~ f x 0.0
                ?? ( bytes_read_u32_le raw * j 4 ) { T bits → { = x # f ( bits_to_f32 # i bits ) } F → {} }
                ( bytes_push_u32_le w # u32 ( f32_to_bits # f32 * x k ) )
                = j + j 1
            }
            : LkW d ( __lm_up_f32 m w )
            ^ . d f
        }
        F → { ^ ( gk_buf_none GK_F32 ) }
    }
}

// Layer L's one-value tensor `suffix` (gemma4's layer_output_scale), `def`
// where it has none.
@ __lm_scalar_of inout LlmImpl m Gguf gg i L s suffix f def → f {
    : String nm ( __lm_tname L suffix )
    ?? ( __lm_f32_of m gg ( string_data nm ) ) {
        T raw → { ?? ( bytes_read_u32_le raw 0 ) { T bits → { ^ # f ( bits_to_f32 # i bits ) } F → { ^ def } } }
        F → { ^ def }
    }
}

// Layer L's per-expert output scales (gemma4's ffn_down_exps.scale) onto
// exp_scale — n_expert ones where it states none.
@ __lm_exp_scales inout LlmImpl m Gguf gg i L → v {
    : String nm ( __lm_tname L `ffn_down_exps.scale` )
    : ~ ( Vec u ) raw ( vec_new [u] )
    ?? ( __lm_f32_of m gg ( string_data nm ) ) { T r → { = raw r } F → {} }
    : ~ i e 0
    ~ < e . m n_expert {
        : ~ f x 1.0
        ?? ( bytes_read_u32_le raw * e 4 ) { T bits → { = x # f ( bits_to_f32 # i bits ) } F → {} }
        ( vec_push [f] . m exp_scale x )
        = e + e 1
    }
}

// Append an uploaded weight to the model's per-layer column `dst`; F when
// it is missing. (Two steps, not one call that takes the model and one of
// its own columns: a callee holding the whole model could replace the
// column it was also handed.)
// NemoChonk's hyperparameters into m (its layer count, widths and expert
// counts are read already); why it cannot run, "" when it can.
@ __lm_nc_params inout LlmImpl m Gguf gg → String {
    : s arch `nemochonk`
    = . m n_layer - . m n_layer ( __lm_kv_i gg arch `nextn_predict_layers` 0 )
    = . . m nc on T
    // (llama.cpp's converter refuses any other clamp; the file does not
    // state it)
    = . . m nc lim 16.0
    = . . m nc dmin ( __lm_kv_f gg arch `ssm.decay_min` 0.0 )
    = . m n_kv 1
    // the recurrent mixer: the attention layers are those with a KV head
    = . m ssm_kconv ( __lm_kv_i gg arch `ssm.conv_kernel` 0 )
    = . m ssm_dk ( __lm_kv_i gg arch `ssm.state_size` 0 )
    = . m ssm_nk ( __lm_kv_i gg arch `ssm.group_count` 0 )
    = . m ssm_nv ( __lm_kv_i gg arch `ssm.time_step_rank` 0 )
    : i inner ( __lm_kv_i gg arch `ssm.inner_size` 0 )
    ? | | | | | < . m ssm_kconv 2 < . m ssm_dk 1 < . m ssm_nk 1 != . m ssm_nv . m ssm_nk < inner 1 != 0 % inner . m ssm_nk {
        ^ ( string_from `nurllama: nemochonk model is missing its ssm.* hyperparameters (or they disagree)` )
    } {}
    = . m ssm_dv / inner . m ssm_nv
    // the delta rules a position has: a key projection's rows are each
    // rule's heads
    : ~ i L 0
    : ~ i r 0
    ~ <= L . m n_layer {
        : i kv ( __lm_kv_at gg arch `attention.head_count_kv` L ? == L . m n_layer 1 -1 )
        ? | < kv 0 > kv 1 { ^ ( string_from `nurllama: nemochonk model has a layer of more than one KV head, or does not list them` ) } {}
        ( vec_push [i] . m l_lin ? == kv 0 1 0 )
        ? == kv 0 {
            : i rows ( __lm_tensor_rows gg ( string_data ( __lm_tname L `attn_k.weight` ) ) )
            : i r1 / rows * . m ssm_nk . m ssm_dk
            ? | | < r1 1 != * * r1 . m ssm_nk . m ssm_dk rows & > r 0 != r r1 { ^ ( string_from `nurllama: nemochonk model's recurrent layers have key projections of different shapes` ) } {}
            = r r1
        } {}
        // (the layer past the last is the MTP block's)
        : b moe ? == L . m n_layer T > ( __lm_kv_at gg arch `expert_feed_forward_length` L 0 ) 0
        ( vec_push [i] . m l_moe ? moe 1 0 )
        ( vec_push [i] . . m nc ff ( __lm_kv_at gg arch `feed_forward_length` L 0 ) )
        ? & moe < L . m n_layer {
            ? == . m n_moe 0 { = . m first_dense L } {}
            = . m n_moe + . m n_moe 1
        } {}
        = L + L 1
    }
    ? | < r 1 > r LK_GDP_MAX { ^ ( string_from `nurllama: nemochonk model has no recurrent layer, or more delta rules a position than nurllama runs` ) } {}
    = . . m nc r r
    // the residual streams
    = . m hc ( __lm_kv_i gg arch `hyper_connection.count` 0 )
    ? | < . m hc 1 > . m hc LK_HC_MAX { ^ ( string_from `nurllama: nemochonk model states no residual stream count, or more than nurllama runs` ) } {}
    = . m xw * . m hc . m n_embd
    // the lightning indexer: keys are picked a position, not a block
    = . m idx_nh ( __lm_kv_i gg arch `attention.indexer.head_count` 0 )
    = . m idx_hd ( __lm_kv_i gg arch `attention.indexer.key_length` 0 )
    = . m idx_topk ( __lm_kv_i gg arch `attention.indexer.top_k` 0 )
    = . m idx_eps ( __lm_kv_f gg arch `attention.layer_norm_epsilon` 0.000001 )
    ? | | < . m idx_nh 1 < . m idx_hd 1 < . m idx_topk 1 { ^ ( string_from `nurllama: nemochonk model is missing its indexer hyperparameters` ) } {}
    = . m qkp 1
    // the experts: no gate, in a latent space
    = . m moe_d ( __lm_kv_i gg arch `moe_latent_size` 0 )
    = . m xp_np 2
    ? & > . m n_moe 0 < . m moe_d 1 { ^ ( string_from `nurllama: nemochonk model does not state its experts' latent width` ) } {}
    ? != 2 ( __lm_kv_i gg arch `expert_gating_func` 2 ) { ^ ( string_from `nurllama: nemochonk model gates its experts by something else than a sigmoid` ) } {}
    : String bk ( __lm_key arch `router_bias_space` )
    ? ( nurl_str_eq ( gguf_kv_str_or gg ( string_data bk ) `score` ) `score` ) {} {
        ^ ( string_from `nurllama: nemochonk model adds its router's bias to the logits — nurllama runs those that add it to the scores` )
    }
    ^ ( string_new )
}

// dory2's: the passes its layers make, and the shape of its mixers. `ask`:
// the loops asked for (0: what the file states).
@ __lm_do_params inout LlmImpl m Gguf gg i ask → String {
    : s arch `dory2`
    : i np . m n_layer
    = . . m lo n_phys np
    = . . m lo n_in ( __lm_kv_i gg arch `input_layer_count` 0 )
    = . . m lo n_rec ( __lm_kv_i gg arch `recurrent_layer_count` 0 )
    = . . m lo max_loops ( __lm_kv_i gg arch `loop_conditioning.max_loops` 0 )
    = . . m lo cond ( __lm_kv_i gg arch `loop_conditioning.hidden_size` 0 )
    = . . m lo rank ( __lm_kv_i gg arch `loop_adapter_rank` 0 )
    = . . m lo mix != 0 ( __lm_kv_i gg arch `loop_input_mixing` 0 )
    : String mk ( __lm_key arch `recurrent_kv_cache_mode` )
    : s mode ( gguf_kv_str_or gg ( string_data mk ) `per_loop` )
    = . . m lo last != 0 ( nurl_str_eq mode `last_loop` )
    ? & ! . . m lo last == 0 ( nurl_str_eq mode `per_loop` ) { ^ ( string_from `nurllama: dory2 model keeps its loops' KV rows in a way nurllama does not know` ) } {}
    = . . m lo loops ? > ask 0 ask ( __lm_kv_i gg arch `num_loops` 0 )
    : i top . . m lo max_loops
    ? | < . . m lo loops 1 > . . m lo loops top {
        : String e ( string_from `nurllama: this model runs 1 to ` )
        ( string_push_int e top ) ( string_push_str e ` loops, not ` ) ( string_push_int e . . m lo loops )
        ^ e
    } {}
    : String pk ( __lm_key arch `layer_pattern` )
    : s pat ( gguf_kv_str_or gg ( string_data pk ) `` )
    : i back + . . m lo n_in . . m lo n_rec
    ? | | | | | != ( nurl_str_len pat ) np < . . m lo n_in 1 < . . m lo n_rec 1 >= back np < . . m lo cond 2 != 0 % . . m lo cond 2 {
        ^ ( string_from `nurllama: dory2 model is missing its layer pattern or its loops' hyperparameters (or they disagree)` )
    } {}
    = . m ssm_kconv ( __lm_kv_i gg arch `ssm.conv_kernel` 0 )
    = . m ssm_dk ( __lm_kv_i gg arch `ssm.state_size` 0 )
    = . m ssm_nk ( __lm_kv_i gg arch `ssm.group_count` 0 )
    = . m ssm_nv ( __lm_kv_i gg arch `ssm.time_step_rank` 0 )
    = . . m nc r ( __lm_kv_i gg arch `ssm.householder_count` 0 )
    : i inner ( __lm_kv_i gg arch `ssm.inner_size` 0 )
    ? | | | | | | | < . m ssm_kconv 2 < . m ssm_dk 1 < . m ssm_nk 1 < . m ssm_nv 1 < inner 1 != 0 % inner . m ssm_nv < . . m nc r 1 > . . m nc r LK_GDP_MAX {
        ^ ( string_from `nurllama: dory2 model is missing its ssm.* hyperparameters, or has more delta rules a position than nurllama runs` )
    } {}
    ? != 0 % . m ssm_nv . m ssm_nk { ^ ( string_from `nurllama: dory2 model has a value head count that is not a multiple of its key head count` ) } {}
    = . m ssm_dv / inner . m ssm_nv
    : ( Slice u ) pv ( slice_of_str pat )
    : i nv + np * . . m lo n_rec - . . m lo loops 1
    = . . m lo main nv
    // (with the last loop's rows alone, what a loop reads of its own positions
    // hangs on how many are read at once: a verification is not the steps)
    = . . m lo nd ? & & > . . m lo loops 1 ! . . m lo last ! ( __lm_mtp_off ) np 0
    : ~ i L 0
    ~ < L + nv . . m lo nd {
        : i in L
        : i ph ? >= in nv - in nv ? < in back in ? < in + . . m lo n_in * . . m lo loops . . m lo n_rec + . . m lo n_in % - in . . m lo n_in . . m lo n_rec - in - nv np
        : i kd ( slice_byte pv ph )
        ? & & != kd 42 != kd 77 != kd 45 { ^ ( string_from `nurllama: dory2 model has a layer of a kind nurllama does not know` ) } {}
        ( vec_push [i] . . m lo kind kd )
        ( vec_push [i] . . m lo phys ph )
        // (2: no state of its own — an FFN, or attention over the rows
        // another pass keeps)
        ( vec_push [i] . m l_lin ? == kd 77 1 ? & == kd 42 == L ( __lm_do_kv m L ph ) 0 2 )
        ( vec_push [i] . m l_moe 0 )
        = L + L 1
    }
    = . m n_layer + nv . . m lo nd
    = . . m lo run . . m lo loops
    = . . m lo def . . m lo loops
    = . . m lo on T
    ^ ( string_new )
}

// The pass whose KV cache pass L, of layer ph, reads and writes.
@ __lm_do_kv LlmImpl m i L i ph → i {
    // (a draft chain's input layers have the main ones' rows)
    ? >= L . . m lo main { ^ ? < ph . . m lo n_in ph L } {}
    ^ ? & & . . m lo last >= ph . . m lo n_in < ph + . . m lo n_in . . m lo n_rec ph L
}

// The loops of the chain pass L is in.
@ __lm_do_run LlmImpl m i L → i { ^ ? >= L . . m lo main 1 . . m lo run }

// The place of loop k of n among those of 1, 2, … loops.
@ __lm_do_nth i n i k → i { ^ + / * n - n 1 2 k }

// The row of its layer's conditioning that pass L goes by.
@ __lm_do_row LlmImpl m i L → i {
    : i ph ( vec_at [i] . . m lo phys L )
    : i run ( __lm_do_run m L )
    ^ + ( vec_at [i] . . m lo at ph ) ? < ph . . m lo n_in 0 ? < ph + . . m lo n_in . . m lo n_rec ( __lm_do_nth run ( __lm_do_loop m L ) ) - run 1
}

// The loop pass L is in (−1: in none).
@ __lm_do_loop LlmImpl m i L → i {
    : b own >= L . . m lo main
    : i k - - L ? own . . m lo main 0 . . m lo n_in
    ^ ? | < k 0 >= k * ? own 1 . . m lo loops . . m lo n_rec -1 / k . . m lo n_rec
}

// y = W · x + b on the host, W and b the tensors `name`.weight and .bias, for
// each of the `n` vectors in x: their y one after another.
@ __lm_do_head inout LlmImpl m Gguf gg s name ( Vec f ) x i n i rows → ?( Vec f ) {
    : i cols / ( vec_len [f] x ) n
    : String wn ( string_from name )
    ( string_push_str wn `.weight` )
    : String bn ( string_from name )
    ( string_push_str bn `.bias` )
    : ( Vec u ) w ?? ( __lm_f32_of m gg ( string_data wn ) ) { T v → v F → { ^ @ ?( Vec f ) { F } } }
    : ( Vec u ) bi ?? ( __lm_f32_of m gg ( string_data bn ) ) { T v → v F → { ^ @ ?( Vec f ) { F } } }
    ? | != ( vec_len [u] w ) * * 4 rows cols != ( vec_len [u] bi ) * 4 rows { ^ @ ?( Vec f ) { F } } {}
    : ( Slice u ) wv ( slice_from_vec [u] w )
    : ( Slice u ) bv ( slice_from_vec [u] bi )
    : ( Vec f ) out ( vec_zeroed [f] * n rows )
    : ( Vec f ) acc ( vec_zeroed [f] n )
    : ~ i j 0
    ~ < j rows {
        : f b0 # f ( bits_to_f32 ( slice_u32_le bv * 4 j ) )
        : ~ i k 0
        ~ < k n { ( vec_set [f] acc k b0 ) = k + k 1 }
        : ~ i c 0
        ~ < c cols {
            : f v # f ( bits_to_f32 ( slice_u32_le wv * 4 + * j cols c ) )
            = k 0
            ~ < k n { ( vec_set [f] acc k + ( vec_at [f] acc k ) * v ( vec_at [f] x + * k cols c ) ) = k + k 1 }
            = c + c 1
        }
        = k 0
        ~ < k n { ( vec_set [f] out + * k rows j ( vec_at [f] acc k ) ) = k + k 1 }
        = j + j 1
    }
    ^ @ ?( Vec f ) { T out }
}

// The conditioning vectors of every loop of 1, 2, … `loops` loops, one after
// another (__lm_do_nth): how far the loop is and how many there are, as
// cosines and sines, through an MLP.
@ __lm_do_conds inout LlmImpl m Gguf gg → ?( Vec f ) {
    : i n ( __lm_do_nth + . . m lo loops 1 0 )
    : i top . . m lo max_loops
    : i d . . m lo cond
    : i half / d 2
    : ( Vec f ) e ( vec_new [f] )
    : ~ i of 1
    : ~ i k 0
    ~ <= of . . m lo loops {
        : ~ i part 0
        ~ < part 4 {
            : f at ? < part 2 / # f + k 1 # f of / # f ? < of top of top # f top
            : ~ i j 0
            ~ < j half {
                : f a * * 100.0 at ( exp / * - 0.0 ( log 100.0 ) # f j # f half )
                ( vec_push [f] e ? == % part 2 0 ( cos a ) ( sin a ) )
                = j + j 1
            }
            = part + part 1
        }
        = k + k 1
        ? == k of { = k 0 = of + of 1 } {}
    }
    : ( Vec f ) h ?? ( __lm_do_head m gg `loop_cond_up` e n d ) { T v → v F → { ^ @ ?( Vec f ) { F } } }
    = k 0
    ~ < k ( vec_len [f] h ) {
        : f v ( vec_at [f] h k )
        ( vec_set [f] h k / v + 1.0 ( exp - 0.0 v ) )
        = k + k 1
    }
    ^ ( __lm_do_head m gg `loop_cond_down` h n d )
}

// n vectors of `width`, `add` added to each value and `gain`'s (none: ones)
// multiplied in, on the device: a buffer each (none at all: it failed).
@ __lm_do_rows inout LlmImpl m ( Vec f ) v i n i width f add ( Vec u ) gain → ( Vec GkBuf ) {
    : ( Vec GkBuf ) out ( vec_new [GkBuf] )
    : b gn > ( vec_len [u] gain ) 0
    ? & gn != ( vec_len [u] gain ) * 4 width { ^ out } {}
    : ( Slice u ) gv ( slice_from_vec [u] gain )
    : ( Vec u ) raw ( vec_with_cap [u] * * 4 n width )
    : ~ i k 0
    ~ < k * n width {
        : f g ? gn # f ( bits_to_f32 ( slice_u32_le gv * 4 % k width ) ) 1.0
        ( bytes_push_u32_le raw # u32 ( f32_to_bits # f32 * g + add ( vec_at [f] v k ) ) )
        = k + k 1
    }
    : GkBuf all ( __lm_scratch_from m * n width raw )
    ? ( gk_buf_ok all ) {} { ^ out }
    = k 0
    ~ < k n { ( vec_push [GkBuf] out ( gk_buf_view all * k width width ) ) = k + k 1 }
    ^ out
}

// What an FFN's activation is scaled by before it is squared (a power of two:
// nothing is lost).
: f DO_SQ 0.0625

// n values v, as f32 bytes.
@ __lm_do_all i n f v → ( Vec u ) {
    : ( Vec u ) out ( vec_with_cap [u] * 4 n )
    : ~ i k 0
    ~ < k n { ( bytes_push_u32_le out # u32 ( f32_to_bits # f32 v ) ) = k + k 1 }
    ^ out
}

// The buffers `got` onto dst; F when there are none.
@ __lm_do_more ( Vec GkBuf ) got inout ( Vec GkBuf ) dst → b {
    ( vec_extend [GkBuf] dst got )
    ^ > ( vec_len [GkBuf] got ) 0
}

// What the loops have in common: their entries and exits.
@ __lm_do_seam inout LlmImpl m Gguf gg ( Vec f ) c → b {
    : i n ( __lm_do_nth + . . m lo loops 1 0 )
    : i ne . m n_embd
    : ( Vec u ) ones ( vec_new [u] )
    : ( Vec u ) en ?? ( __lm_f32_of m gg `loop_entry_norm.weight` ) { T v → v F → { ^ F } }
    ?? ( __lm_do_head m gg `loop_entry_gamma` c n ne ) { T v → { = . . m lo es ( __lm_do_rows m v n ne 1.0 en ) ? == ( vec_len [GkBuf] . . m lo es ) n {} { ^ F } } F → { ^ F } }
    ?? ( __lm_do_head m gg `loop_entry_beta` c n ne ) { T v → { = . . m lo et ( __lm_do_rows m v n ne 0.0 ones ) ? == ( vec_len [GkBuf] . . m lo et ) n {} { ^ F } } F → { ^ F } }
    ? . . m lo mix {
        ?? ( __lm_do_head m gg `loop_input_mix` c n ne ) { T v → { = . . m lo eu ( __lm_do_rows m v n ne 0.0 ones ) ? == ( vec_len [GkBuf] . . m lo eu ) n {} { ^ F } } F → { ^ F } }
    } { : ~ i k 0 ~ < k n { ( vec_push [GkBuf] . . m lo eu ( gk_buf_none GK_F32 ) ) = k + k 1 } }
    // (the exit: softplus of a weight a channel, by the loop's gate — one
    // more than the head says in the first)
    : ( Vec u ) al ?? ( __lm_f32_of m gg `state_alpha.weight` ) { T v → v F → { ^ F } }
    ? != ( vec_len [u] al ) * 4 ne { ^ F } {}
    : ( Vec u ) sp ( vec_new [u] )
    : ~ i j 0
    ~ < j ne {
        : f a # f ( bits_to_f32 ( slice_u32_le ( slice_from_vec [u] al ) * 4 j ) )
        ( bytes_push_u32_le sp # u32 ( f32_to_bits # f32 ? > a 30.0 a ( log + 1.0 ( exp a ) ) ) )
        = j + j 1
    }
    ?? ( __lm_do_head m gg `loop_exit_gate` c n ne ) {
        T v → {
            : ~ i of 1
            ~ <= of . . m lo loops {
                : i row * ne ( __lm_do_nth of 0 )
                = j 0
                ~ < j ne { ( vec_set [f] v + row j + 1.0 ( vec_at [f] v + row j ) ) = j + j 1 }
                = of + of 1
            }
            = . . m lo ex ( __lm_do_rows m v n ne 0.0 sp ) ? == ( vec_len [GkBuf] . . m lo ex ) n {} { ^ F }
        }
        F → { ^ F }
    }
    = . . m lo su @ LmW { ( __lm_upload_pk m gg `state_update.weight` ) 0 }
    = . . m lo su_b ( __lm_upload_f m gg `state_update.bias` )
    ^ & ( __lm_w_ok . . m lo su ) ( gk_buf_ok . . m lo su_b )
}

// The conv's weights with their channels as lk_gdp reads them, [q | k | v]:
// the file has [v | k | q].
@ __lm_do_conv inout LlmImpl m Gguf gg i ph → GkBuf {
    : ( Vec u ) raw ?? ( __lm_f32_of m gg ( string_data ( __lm_tname ph `ssm_conv1d.weight` ) ) ) { T v → v F → { ^ ( gk_buf_none GK_F32 ) } }
    : i row * 4 . m ssm_kconv
    : i r . . m nc r
    : i kd * . m ssm_nk . m ssm_dk
    : i vb * * * r . m ssm_nv . m ssm_dv row
    : i kb * * r kd row
    : i qb * kd row
    ? != ( vec_len [u] raw ) + + vb kb qb { ^ ( gk_buf_none GK_F32 ) } {}
    : ( Vec u ) out ( vec_with_cap [u] ( vec_len [u] raw ) )
    ( vec_extend_range [u] out raw + vb kb qb )
    ( vec_extend_range [u] out raw vb kb )
    ( vec_extend_range [u] out raw 0 vb )
    ^ ( __lm_scratch_from m / ( vec_len [u] raw ) 4 out )
}

// Every pass's weights: a layer's go up once, and all its passes hold them.
// Its conditioning goes up for all of them at once.
@ __lm_do_load inout LlmImpl m Gguf gg → b {
    : i ne . m n_embd
    : i nl . . m lo loops
    : i n_in . . m lo n_in
    : i back + n_in . . m lo n_rec
    : ( Vec u ) ones ( vec_new [u] )
    : ( Vec f ) c ?? ( __lm_do_conds m gg ) { T v → v F → { ^ F } }
    ? ( __lm_do_seam m gg c ) {} { ^ F }
    // (the layers behind the loops: as in the last one)
    : ( Vec f ) c1 ( vec_new [f] )
    : ~ i j 0
    : ~ i of 1
    ~ <= of nl {
        : i row * . . m lo cond ( __lm_do_nth of - of 1 )
        = j 0
        ~ < j . . m lo cond { ( vec_push [f] c1 ( vec_at [f] c + row j ) ) = j + j 1 }
        = of + of 1
    }
    : ~ ( Vec GkBuf ) ps ( vec_new [GkBuf] )
    : ~ ( Vec GkBuf ) pt ( vec_new [GkBuf] )
    : ~ ( Vec GkBuf ) pg ( vec_new [GkBuf] )
    : ~ ( Vec GkBuf ) pa ( vec_new [GkBuf] )
    : ~ i ph 0
    ~ < ph . . m lo n_phys {
        ( vec_push [i] . . m lo at ( vec_len [GkBuf] ps ) )
        : ( Vec u ) gain ?? ( __lm_f32_of m gg ( string_data ( __lm_tname ph `attn_norm.weight` ) ) ) { T v → v F → { ^ F } }
        // (an FFN's activation is DO_SQ² of itself, for its rows to be f16:
        // the gate gives it back)
        : i pass ? < ph back ph + ph * - nl 1 . . m lo n_rec
        : b ffn == ( vec_at [i] . . m lo kind pass ) 45
        : f back2 / 1.0 * DO_SQ DO_SQ
        ? < ph n_in {
            ? ( __lm_do_more ( __lm_do_rows m ( vec_zeroed [f] ne ) 1 ne 1.0 gain ) ps ) {} { ^ F }
            ( vec_push [GkBuf] pt ( gk_buf_none GK_F32 ) )
            ? ffn { ? ( __lm_do_more ( __lm_do_rows m ( vec_zeroed [f] ne ) 1 ne back2 ones ) pg ) {} { ^ F } } { ( vec_push [GkBuf] pg ( gk_buf_none GK_F32 ) ) }
            ( vec_push [GkBuf] pa ( gk_buf_none GK_F32 ) )
        } {
            : b loops < ph back
            : i n ? loops ( __lm_do_nth + nl 1 0 ) nl
            : ( Vec f ) cv ? loops c c1
            ?? ( __lm_do_head m gg ( string_data ( __lm_tname ph `loop_gamma` ) ) cv n ne ) { T v → { ? ( __lm_do_more ( __lm_do_rows m v n ne 1.0 gain ) ps ) {} { ^ F } } F → { ^ F } }
            ?? ( __lm_do_head m gg ( string_data ( __lm_tname ph `loop_beta` ) ) cv n ne ) { T v → { ? ( __lm_do_more ( __lm_do_rows m v n ne 0.0 ones ) pt ) {} { ^ F } } F → { ^ F } }
            ?? ( __lm_do_head m gg ( string_data ( __lm_tname ph `loop_gate` ) ) cv n ne ) { T v → { ? ( __lm_do_more ( __lm_do_rows m v n ne 1.0 ? ffn ( __lm_do_all ne back2 ) ones ) pg ) {} { ^ F } } F → { ^ F } }
            : i rk . . m lo rank
            ? > rk 0 {
                ?? ( __lm_do_head m gg ( string_data ( __lm_tname ph `loop_adapter_gate` ) ) cv n rk ) { T v → { ? ( __lm_do_more ( __lm_do_rows m v n rk 0.0 ones ) pa ) {} { ^ F } } F → { ^ F } }
            } { = j 0 ~ < j n { ( vec_push [GkBuf] pa ( gk_buf_none GK_F32 ) ) = j + j 1 } }
        }
        = ph + ph 1
    }
    = . . m lo cs ps
    = . . m lo ct pt
    = . . m lo cg pg
    = . . m lo ca pa
    : ~ b ok T
    : ~ i L 0
    ~ & ok < L . m n_layer {
        = ph ( vec_at [i] . . m lo phys L )
        : i k ( __lm_do_loop m L )
        ? >= L . . m lo main { ( __lm_do_again m ? < ph back ph + ph * - nl 1 . . m lo n_rec ) } ? > k 0 { ( __lm_do_again m - L . . m lo n_rec ) } { = ok ( __lm_do_layer m gg L ph ) }
        = L + L 1
    }
    ^ ok
}

// A pass that holds the weights of pass L0, of the same layer.
@ __lm_do_again inout LlmImpl m i L0 → v {
    ( vec_push [LmW] . . m lo adn ( mem_dup ( vec_at [LmW] . . m lo adn L0 ) ) )
    ( vec_push [LmW] . . m lo aup ( mem_dup ( vec_at [LmW] . . m lo aup L0 ) ) )
    ( vec_push [LmW] . m w_up ( mem_dup ( vec_at [LmW] . m w_up L0 ) ) )
    ( vec_push [LmW] . m w_down ( mem_dup ( vec_at [LmW] . m w_down L0 ) ) )
    ( vec_push [LmW] . m wq ( mem_dup ( vec_at [LmW] . m wq L0 ) ) )
    ( vec_push [LmW] . m wk ( mem_dup ( vec_at [LmW] . m wk L0 ) ) )
    ( vec_push [LmW] . m wv ( mem_dup ( vec_at [LmW] . m wv L0 ) ) )
    ( vec_push [LmW] . m wo ( mem_dup ( vec_at [LmW] . m wo L0 ) ) )
    ( vec_push [LmW] . m ssm_qkv ( mem_dup ( vec_at [LmW] . m ssm_qkv L0 ) ) )
    ( vec_push [LmW] . m ssm_z ( mem_dup ( vec_at [LmW] . m ssm_z L0 ) ) )
    ( vec_push [LmW] . m ssm_beta ( mem_dup ( vec_at [LmW] . m ssm_beta L0 ) ) )
    ( vec_push [LmW] . m ssm_alpha ( mem_dup ( vec_at [LmW] . m ssm_alpha L0 ) ) )
    ( vec_push [LmW] . m ssm_out ( mem_dup ( vec_at [LmW] . m ssm_out L0 ) ) )
    ( vec_push [GkBuf] . m ssm_conv ( mem_dup ( vec_at [GkBuf] . m ssm_conv L0 ) ) )
    ( vec_push [GkBuf] . m ssm_dt ( mem_dup ( vec_at [GkBuf] . m ssm_dt L0 ) ) )
    ( vec_push [GkBuf] . m ssm_a ( mem_dup ( vec_at [GkBuf] . m ssm_a L0 ) ) )
    ( vec_push [GkBuf] . m ssm_norm ( mem_dup ( vec_at [GkBuf] . m ssm_norm L0 ) ) )
}

// Pass L's weights, layer ph's, from the file; none of the kinds it is not.
@ __lm_do_layer inout LlmImpl m Gguf gg i L i ph → b {
    : i kd ( vec_at [i] . . m lo kind L )
    : b lin == kd 77
    : b att == kd 42
    : b ffn == kd 45
    : b adp & > . . m lo rank 0 >= ph . . m lo n_in
    : ~ b ok T
    ( vec_push [LmW] . . m lo adn ? adp ( __lm_upload_layer m gg ph `loop_adapter_down.weight` ) ( __lm_w_none ) )
    ( vec_push [LmW] . . m lo aup ? adp ( __lm_upload_layer m gg ph `loop_adapter_up.weight` ) ( __lm_w_none ) )
    ? adp { = ok & ( __lm_w_ok ( vec_at [LmW] . . m lo adn L ) ) ( __lm_w_ok ( vec_at [LmW] . . m lo aup L ) ) } {}
    ( vec_push [LmW] . m w_up ? ffn ( __lm_upload_layer m gg ph `ffn_up.weight` ) ( __lm_w_none ) )
    ( vec_push [LmW] . m w_down ? ffn ( __lm_upload_layer m gg ph `ffn_down.weight` ) ( __lm_w_none ) )
    ? ffn { = ok & & ok ( __lm_w_ok ( vec_at [LmW] . m w_up L ) ) ( __lm_w_ok ( vec_at [LmW] . m w_down L ) ) } {}
    ( vec_push [LmW] . m wq ? att ( __lm_upload_layer m gg ph `attn_q.weight` ) ( __lm_w_none ) )
    ( vec_push [LmW] . m wk ? att ( __lm_upload_layer m gg ph `attn_k.weight` ) ( __lm_w_none ) )
    ( vec_push [LmW] . m wv ? att ( __lm_upload_layer m gg ph `attn_v.weight` ) ( __lm_w_none ) )
    ( vec_push [LmW] . m wo ? att ( __lm_upload_layer m gg ph `attn_output.weight` ) ( __lm_w_none ) )
    ? att {
        = ok & & ok ( __lm_w_ok ( vec_at [LmW] . m wq L ) ) ( __lm_w_ok ( vec_at [LmW] . m wk L ) )
        = ok & & ok ( __lm_w_ok ( vec_at [LmW] . m wv L ) ) ( __lm_w_ok ( vec_at [LmW] . m wo L ) )
    } {}
    : ( Vec s ) ba ( vec_new [s] )
    ( vec_push [s] ba `ssm_beta.weight` ) ( vec_push [s] ba `ssm_alpha.weight` )
    : ( Vec s ) qkv ( vec_new [s] )
    ( vec_push [s] qkv `attn_q.weight` ) ( vec_push [s] qkv `attn_k.weight` ) ( vec_push [s] qkv `attn_v.weight` )
    ( vec_push [LmW] . m ssm_qkv ? lin ( __lm_upload_rows m gg ph qkv ) ( __lm_w_none ) )
    ( vec_push [LmW] . m ssm_z ? lin ( __lm_upload_layer m gg ph `attn_gate.weight` ) ( __lm_w_none ) )
    // (the gates' and the decay's rows are one weight: __lm_nc_gdp)
    ( vec_push [LmW] . m ssm_beta ? lin ( __lm_upload_rows m gg ph ba ) ( __lm_w_none ) )
    ( vec_push [LmW] . m ssm_alpha ( __lm_w_none ) )
    ( vec_push [LmW] . m ssm_out ? lin ( __lm_upload_layer m gg ph `ssm_out.weight` ) ( __lm_w_none ) )
    ( vec_push [GkBuf] . m ssm_conv ? lin ( __lm_do_conv m gg ph ) ( gk_buf_none GK_F32 ) )
    ( vec_push [GkBuf] . m ssm_dt ? lin ( __lm_upload_layer_f m gg ph `ssm_dt.bias` ) ( gk_buf_none GK_F32 ) )
    ( vec_push [GkBuf] . m ssm_a ? lin ( __lm_upload_layer_f m gg ph `ssm_a` ) ( gk_buf_none GK_F32 ) )
    ( vec_push [GkBuf] . m ssm_norm ? lin ( __lm_upload_layer_f m gg ph `ssm_norm.weight` ) ( gk_buf_none GK_F32 ) )
    ? lin {
        = ok & & & ok ( __lm_w_ok ( vec_at [LmW] . m ssm_qkv L ) ) ( __lm_w_ok ( vec_at [LmW] . m ssm_z L ) ) ( __lm_w_ok ( vec_at [LmW] . m ssm_beta L ) )
        = ok & & ok ( __lm_w_ok ( vec_at [LmW] . m ssm_out L ) ) ( gk_buf_ok ( vec_at [GkBuf] . m ssm_conv L ) )
        = ok & & & ok ( gk_buf_ok ( vec_at [GkBuf] . m ssm_dt L ) ) ( gk_buf_ok ( vec_at [GkBuf] . m ssm_a L ) ) ( gk_buf_ok ( vec_at [GkBuf] . m ssm_norm L ) )
    } {}
    ^ ok
}

@ __lm_put LmW u inout ( Vec LmW ) dst → b {
    ? ( __lm_w_ok u ) {} { ^ F }
    ( vec_push [LmW] dst u )
    ^ T
}

// The same onto a list inside a part of the model (`. . m nc …`).
@ __lm_pushw LmW u ( Vec LmW ) dst → b {
    ? ( __lm_w_ok u ) {} { ^ F }
    ( vec_push [LmW] dst u )
    ^ T
}

@ __lm_pushf GkBuf u ( Vec GkBuf ) dst → b {
    ? ( gk_buf_ok u ) {} { ^ F }
    ( vec_push [GkBuf] dst u )
    ^ T
}

@ __lm_putf GkBuf u inout ( Vec GkBuf ) dst → b {
    ? ( gk_buf_ok u ) {} { ^ F }
    ( vec_push [GkBuf] dst u )
    ^ T
}

// One qwen35 layer's tensors. Every per-layer column gets an entry — the
// kind of layer this is not gets none — so the columns stay index-aligned.
//   full attention  attn_q ([q | gate] per head), attn_k, attn_v,
//                   attn_output, attn_q_norm, attn_k_norm
//   Gated DeltaNet  attn_qkv ([q | k | v]), attn_gate (z), ssm_beta,
//                   ssm_alpha, ssm_out, ssm_conv1d, ssm_dt.bias, ssm_a,
//                   ssm_norm
// and in both, post_attention_norm — here the FFN's input norm, not
// gemma3's norm of the attention OUTPUT that shares its name — and a dense
// SwiGLU FFN, or qwen35moe's MoE block: ffn_gate_inp (the router),
// ffn_gate_inp_shexp (the shared expert's gate) and ffn_{gate,up,down}_shexp
// (the routed experts' stacks load later: __lm_experts).
// A layer block loaded past layer L - 1 taken back (an optional MTP block
// that did not load whole): every per-layer vector back to L entries, so
// what it allocated is released.
@ __lm_drop_layers_from inout LlmImpl m i L → v {
    : b _g0 ( vec_truncate [GkBuf] . m bk L )
    : b _g1 ( vec_truncate [GkBuf] . m bq L )
    : b _g2 ( vec_truncate [GkBuf] . m bv L )
    : b _g3 ( vec_truncate [GkBuf] . m k_norm L )
    : b _g4 ( vec_truncate [GkBuf] . m post_attn_norm L )
    : b _g5 ( vec_truncate [GkBuf] . m post_ffn_norm L )
    : b _g6 ( vec_truncate [GkBuf] . m q_norm L )
    : b _g7 ( vec_truncate [GkBuf] . m ssm_a L )
    : b _g8 ( vec_truncate [GkBuf] . m ssm_conv L )
    : b _g9 ( vec_truncate [GkBuf] . m ssm_dt L )
    : b _g10 ( vec_truncate [GkBuf] . m ssm_norm L )
    : b _g11 ( vec_truncate [GkBuf] . m ffn_norm L )
    : b _g12 ( vec_truncate [GkBuf] . m attn_norm L )
    : b _w0 ( vec_truncate [LmW] . m down_exps L )
    : b _w1 ( vec_truncate [LmW] . m down_shexp L )
    : b _w2 ( vec_truncate [LmW] . m gate_exps L )
    : b _w3 ( vec_truncate [LmW] . m gate_inp L )
    : b _w4 ( vec_truncate [LmW] . m gate_shexp L )
    : b _w5 ( vec_truncate [LmW] . m ssm_alpha L )
    : b _w6 ( vec_truncate [LmW] . m ssm_beta L )
    : b _w7 ( vec_truncate [LmW] . m ssm_out L )
    : b _w8 ( vec_truncate [LmW] . m ssm_qkv L )
    : b _w9 ( vec_truncate [LmW] . m ssm_z L )
    : b _w10 ( vec_truncate [LmW] . m up_exps L )
    : b _w11 ( vec_truncate [LmW] . m up_shexp L )
    : b _w12 ( vec_truncate [LmW] . m w_down L )
    : b _w13 ( vec_truncate [LmW] . m w_gate L )
    : b _w14 ( vec_truncate [LmW] . m wk L )
    : b _w15 ( vec_truncate [LmW] . m wo L )
    : b _w16 ( vec_truncate [LmW] . m wq L )
    : b _w17 ( vec_truncate [LmW] . m w_up L )
    : b _w18 ( vec_truncate [LmW] . m wv L )
    // (qwen35moe's MoE block)
    : b _w19 ( vec_truncate [LmW] . m shexp_gi L )
    : b _x0 ( vec_truncate [f] . m exp_bias * L . m n_expert )
    : b _x1 ( vec_truncate [f] . m exp_scale * L . m n_expert )
}

@ __lm_q35_layer inout LlmImpl m Gguf gg i L → b {
    : ~ b ok T
    ? ! ( __lm_lin m L ) {
        ? ( __lm_put ( __lm_upload_layer m gg L `attn_q.weight` ) . m wq ) {} { = ok F }
        ? ( __lm_put ( __lm_upload_layer m gg L `attn_k.weight` ) . m wk ) {} { = ok F }
        ? ( __lm_put ( __lm_upload_layer m gg L `attn_v.weight` ) . m wv ) {} { = ok F }
        ? ( __lm_put ( __lm_upload_layer m gg L `attn_output.weight` ) . m wo ) {} { = ok F }
        ? ( __lm_putf ( __lm_upload_layer_f m gg L `attn_q_norm.weight` ) . m q_norm ) {} { = ok F }
        ? ( __lm_putf ( __lm_upload_layer_f m gg L `attn_k_norm.weight` ) . m k_norm ) {} { = ok F }
        ( vec_push [LmW] . m ssm_qkv ( __lm_w_none ) )
        ( vec_push [LmW] . m ssm_z ( __lm_w_none ) )
        ( vec_push [LmW] . m ssm_beta ( __lm_w_none ) )
        ( vec_push [LmW] . m ssm_alpha ( __lm_w_none ) )
        ( vec_push [LmW] . m ssm_out ( __lm_w_none ) )
        ( vec_push [GkBuf] . m ssm_conv ( gk_buf_none GK_F32 ) )
        ( vec_push [GkBuf] . m ssm_dt ( gk_buf_none GK_F32 ) )
        ( vec_push [GkBuf] . m ssm_a ( gk_buf_none GK_F32 ) )
        ( vec_push [GkBuf] . m ssm_norm ( gk_buf_none GK_F32 ) )
    } {
        ( vec_push [LmW] . m wq ( __lm_w_none ) )
        ( vec_push [LmW] . m wk ( __lm_w_none ) )
        ( vec_push [LmW] . m wv ( __lm_w_none ) )
        ( vec_push [LmW] . m wo ( __lm_w_none ) )
        ( vec_push [GkBuf] . m q_norm ( gk_buf_none GK_F32 ) )
        ( vec_push [GkBuf] . m k_norm ( gk_buf_none GK_F32 ) )
        = ok & ok ( __lm_gdn_load m gg L )
    }
    ( vec_push [GkBuf] . m bq ( gk_buf_none GK_F32 ) )
    ( vec_push [GkBuf] . m bk ( gk_buf_none GK_F32 ) )
    ( vec_push [GkBuf] . m bv ( gk_buf_none GK_F32 ) )
    ( vec_push [GkBuf] . m post_attn_norm ( gk_buf_none GK_F32 ) )
    ( vec_push [GkBuf] . m post_ffn_norm ( gk_buf_none GK_F32 ) )
    ? ( __lm_putf ( __lm_upload_layer_f m gg L `post_attention_norm.weight` ) . m ffn_norm ) {} { = ok F }
    ? > . m n_expert 0 {
        // qwen35moe: the MoE block — the router, a shared expert behind
        // its own sigmoid gate; the routed experts go up with the others'
        // (__lm_experts; the MTP block's whole, __lm_xp_whole)
        ( vec_push [LmW] . m w_down ( __lm_w_none ) )
        ( vec_push [LmW] . m w_gate ( __lm_w_none ) )
        ( vec_push [LmW] . m w_up ( __lm_w_none ) )
        ? ( __lm_put ( __lm_upload_layer m gg L `ffn_gate_inp.weight` ) . m gate_inp ) {} { = ok F }
        ? ( __lm_put ( __lm_upload_layer m gg L `ffn_gate_inp_shexp.weight` ) . m shexp_gi ) {} { = ok F }
        ? ( __lm_put ( __lm_upload_layer m gg L `ffn_gate_shexp.weight` ) . m gate_shexp ) {} { = ok F }
        ? ( __lm_put ( __lm_upload_layer m gg L `ffn_up_shexp.weight` ) . m up_shexp ) {} { = ok F }
        ? ( __lm_put ( __lm_upload_layer m gg L `ffn_down_shexp.weight` ) . m down_shexp ) {} { = ok F }
        ( vec_push [LmW] . m gate_exps ( __lm_w_none ) )
        ( vec_push [LmW] . m up_exps ( __lm_w_none ) )
        ( vec_push [LmW] . m down_exps ( __lm_w_none ) )
        // (its row of the all-layers router bias and expert scales: none)
        : ~ i e 0
        ~ < e . m n_expert {
            ( vec_push [f] . m exp_bias 0.0 )
            ( vec_push [f] . m exp_scale 1.0 )
            = e + e 1
        }
        ^ ok
    } {}
    ? ( __lm_put ( __lm_upload_layer m gg L `ffn_down.weight` ) . m w_down ) {} { = ok F }
    ? ( __lm_put ( __lm_upload_layer m gg L `ffn_gate.weight` ) . m w_gate ) {} { = ok F }
    ? ( __lm_put ( __lm_upload_layer m gg L `ffn_up.weight` ) . m w_up ) {} { = ok F }
    ( vec_push [LmW] . m gate_inp ( __lm_w_none ) )
    ( vec_push [LmW] . m gate_exps ( __lm_w_none ) )
    ( vec_push [LmW] . m up_exps ( __lm_w_none ) )
    ( vec_push [LmW] . m down_exps ( __lm_w_none ) )
    ( vec_push [LmW] . m gate_shexp ( __lm_w_none ) )
    ( vec_push [LmW] . m up_shexp ( __lm_w_none ) )
    ( vec_push [LmW] . m down_shexp ( __lm_w_none ) )
    ^ ok
}

// The rows of layer L's tensors `names` (one column count) one after another
// as one weight: as the GGUF stores them where all are of one type that the
// device holds repacked (lk_repacked), or are bf16 (a checkpoint's too); else
// as f32. None when one is missing.
@ __lm_upload_rows inout LlmImpl m Gguf gg i L ( Vec s ) names → LmW {
    ?? ( __lm_upload_halves m gg L names ) { T w → { ^ w } F → {} }
    : ~ ( Vec GgufTensor ) ts ( vec_new [GgufTensor] )
    : ~ i gt -1
    : ~ b same T
    : ~ i total 0
    : ~ i k 0
    ~ < k ( vec_len [s] names ) {
        : String nm ( __lm_tname L ( vec_at [s] names k ) )
        : i ti ( gguf_find_tensor gg ( string_data nm ) )
        ? < ti 0 {
            // (a checkpoint's own: as f32, below)
            ? ( __lm_has_st m ) {} { ^ ( __lm_w_none ) }
            = same F
            = k + k 1
            continue
        } {}
        : GgufTensor t ( __lm_tensor gg ti )
        ? | != . t gtype ? == k 0 . t gtype gt != . t d0 . m n_embd { = same F } {}
        = gt . t gtype
        = total + total . t nbytes
        ( vec_push [GgufTensor] ts t )
        = k + k 1
    }
    ? & & & same ( lk_repacked gt ) ( _lm_native gt . m n_embd ) & == 0 % . m n_embd 32 ! ( __lm_has_st m ) {
        : GkBuf dst ( __lm_block m total )
        ? ( gk_buf_ok dst ) {} { ^ ( __lm_w_none ) }
        : ~ i off 0
        = k 0
        ~ < k ( vec_len [GgufTensor] ts ) {
            : GgufTensor t ( vec_at [GgufTensor] ts k )
            ? ( __lm_up_repacked m gg t dst off ) {} { ^ ( __lm_w_none ) }
            = off + off . t nbytes
            = k + k 1
        }
        ^ @ LmW { ( __lm_w_of dst gt total ) 0 }
    } {}
    : ~ ( Vec u ) all ( vec_new [u] )
    = k 0
    ~ < k ( vec_len [s] names ) {
        ?? ( __lm_f32_of m gg ( string_data ( __lm_tname L ( vec_at [s] names k ) ) ) ) {
            T raw → { ( vec_extend [u] all raw ) }
            F → { ^ ( __lm_w_none ) }
        }
        = k + k 1
    }
    ^ @ LmW { ( __lm_up_f32 m all ) 0 }
}

// … the bf16 ones: F when the tensors are not all that.
@ __lm_upload_halves inout LlmImpl m Gguf gg i L ( Vec s ) names → ?LmW {
    : ( Vec ( Slice u ) ) parts ( vec_new [( Slice u )] )
    : ~ i cols 0
    : ~ i k 0
    ~ < k ( vec_len [s] names ) {
        : String nm ( __lm_tname L ( vec_at [s] names k ) )
        ?? . m st {
            T ss → {
                : i h ( stset_find ss ( string_data ( __lm_hf_of m ( string_data nm ) ) ) )
                ? | < h 0 ! . . m lo on { ^ @ ?LmW { F } } {}
                : StTensor t ( stset_tensor ss h )
                ? | | != . t dtype ( st_dtype_of `BF16` ) != . t nd 2 ! ( _lm_native 30 . t d1 ) { ^ @ ?LmW { F } } {}
                = cols . t d1
                ( vec_push [( Slice u )] parts ( st_tensor_bytes ( stset_file ss h ) t ) )
            }
            F → {
                : i ti ( gguf_find_tensor gg ( string_data nm ) )
                ? < ti 0 { ^ @ ?LmW { F } } {}
                : GgufTensor t ( __lm_tensor gg ti )
                ? | != . t gtype 30 ! ( _lm_native 30 . t d0 ) { ^ @ ?LmW { F } } {}
                = cols . t d0
                ( vec_push [( Slice u )] parts ( gguf_tensor_bytes gg t ) )
            }
        }
        = k + k 1
    }
    : LkW w ( __lm_up_bf16 m parts cols ( string_data ( __lm_tname L ( vec_at [s] names 0 ) ) ) )
    ^ @ ?LmW { T @ LmW { w 0 } }
}

// Tensor `t`, of a type the device holds repacked, into `dst` from byte
// `off` on: its blocks go up as stored, and are repacked there.
@ __lm_up_repacked inout LlmImpl m Gguf gg GgufTensor t GkBuf dst i off → b {
    : i nb . t nbytes
    : GkBuf bq ( gk_dbuf_new . m kit / + nb 3 4 GK_F32 )
    ? ( gk_buf_ok bq ) {} { = . m alloc_failed T ^ F }
    : ~ b ok ( gk_hbuf_upload_bytes . m kit ( gk_hbuf_of bq 0 / nb 2 F ) ( gguf_tensor_bytes gg t ) )
    ? ok {} { ^ F }
    ( gguf_tensor_dontneed gg t 0 nb )
    : ~ ( Vec GkLaunch ) rp ( vec_new [GkLaunch] )
    = ok & ( lk_repack . m kit . t gtype ( gk_bbuf_of bq 0 nb ) ( gk_bbuf_of dst off nb ) / . t d0 ( gguf_type_blck . t gtype ) / nb ( gguf_type_size . t gtype ) rp ) ( lk_run rp )
    : b _s ( gk_sync . m kit )
    ^ ok
}

// Layer L's small f32 tensors `names` (`lens` values each; one that is
// absent: zeros) one after another in one buffer.
@ __lm_upload_small inout LlmImpl m Gguf gg i L ( Vec s ) names ( Vec i ) lens → GkBuf {
    : ~ ( Vec u ) all ( vec_new [u] )
    : ~ i k 0
    ~ < k ( vec_len [s] names ) {
        : i nb * 4 ( vec_at [i] lens k )
        : i at ( vec_len [u] all )
        ?? ( __lm_f32_of m gg ( string_data ( __lm_tname L ( vec_at [s] names k ) ) ) ) {
            T raw → {
                ? != ( vec_len [u] raw ) nb { ^ ( gk_buf_none GK_F32 ) } {}
                ( vec_extend [u] all raw )
            }
            F → { : b _z ( vec_resize_zeroed [u] all + at nb ) }
        }
        = k + k 1
    }
    ^ . ( __lm_up_f32 m all ) f
}

// A nemochonk layer's weights. Every per-layer column the other
// architectures fill gets this layer's entry (none where it has none), so
// they stay index-aligned.
//   recurrent   attn_q, attn_k, attn_v (one weight here, [q | k | v]),
//               attn_gate, ssm_beta, ssm_alpha, attn_output, ssm_conv1d,
//               ssm_dt.bias, ssm_a, ssm_norm
//   attention   attn_q, attn_k, attn_v, attn_output, and the indexer's
//   FFN         none; ffn_up, ffn_down; or a MoE block's: a shared expert,
//               the router and its bias, the way into the latent space and
//               out of it (the routed experts: __lm_experts)
@ __lm_nc_layer inout LlmImpl m Gguf gg i L → b {
    : ~ b ok T
    : i hc . m hc
    : b moe ( __lm_is_moe m L )
    // (the MTP block, a layer of one stream, has no stream weights)
    : ( Vec s ) hn ( vec_new [s] )
    ( vec_push [s] hn `hc_attn_read.weight` ) ( vec_push [s] hn `hc_attn_write.weight` ) ( vec_push [s] hn `hc_attn_mix.weight` )
    ( vec_push [s] hn `hc_ffn_read.weight` ) ( vec_push [s] hn `hc_ffn_write.weight` ) ( vec_push [s] hn `hc_ffn_mix.weight` ) ( vec_push [s] hn `hc_moe_read.weight` )
    : ( Vec i ) hl ( vec_new [i] )
    ( vec_push [i] hl hc ) ( vec_push [i] hl hc ) ( vec_push [i] hl * hc hc )
    ( vec_push [i] hl hc ) ( vec_push [i] hl hc ) ( vec_push [i] hl * hc hc ) ( vec_push [i] hl hc )
    ? == L . m mtp_L { ( vec_push [GkBuf] . . m nc hcw ( gk_buf_none GK_F32 ) ) } {
        ? & ( __lm_has m gg ( string_data ( __lm_tname L `hc_attn_read.weight` ) ) ) ( __lm_pushf ( __lm_upload_small m gg L hn hl ) . . m nc hcw ) {} { = ok F }
    }
    ? ( __lm_putf ( __lm_upload_layer_f m gg L `attn_norm.weight` ) . m attn_norm ) {} { = ok F }
    : ( Vec s ) none ( vec_new [s] )
    ? ( __lm_lin m L ) {
        : ( Vec s ) qkv ( vec_new [s] )
        ( vec_push [s] qkv `attn_q.weight` ) ( vec_push [s] qkv `attn_k.weight` ) ( vec_push [s] qkv `attn_v.weight` )
        ? ( __lm_put ( __lm_upload_rows m gg L qkv ) . m ssm_qkv ) {} { = ok F }
        ? ( __lm_put ( __lm_upload_layer m gg L `attn_gate.weight` ) . m ssm_z ) {} { = ok F }
        ? ( __lm_put ( __lm_upload_layer m gg L `ssm_beta.weight` ) . m ssm_beta ) {} { = ok F }
        ? ( __lm_put ( __lm_upload_layer m gg L `ssm_alpha.weight` ) . m ssm_alpha ) {} { = ok F }
        ? ( __lm_put ( __lm_upload_layer m gg L `attn_output.weight` ) . m ssm_out ) {} { = ok F }
        ? ( __lm_putf ( __lm_upload_layer_f m gg L `ssm_conv1d.weight` ) . m ssm_conv ) {} { = ok F }
        ? ( __lm_putf ( __lm_upload_layer_f m gg L `ssm_dt.bias` ) . m ssm_dt ) {} { = ok F }
        ? ( __lm_putf ( __lm_upload_layer_f m gg L `ssm_a.weight` ) . m ssm_a ) {} { = ok F }
        ? ( __lm_putf ( __lm_upload_layer_f m gg L `ssm_norm.weight` ) . m ssm_norm ) {} { = ok F }
        ( vec_push [LmW] . m wq ( __lm_w_none ) )
        ( vec_push [LmW] . m wk ( __lm_w_none ) )
        ( vec_push [LmW] . m wv ( __lm_w_none ) )
        ( vec_push [LmW] . m wo ( __lm_w_none ) )
        ( vec_push [LmW] . m idx_qb ( __lm_w_none ) )
        ( vec_push [LmW] . m idx_k ( __lm_w_none ) )
        ( vec_push [LmW] . m idx_proj ( __lm_w_none ) )
        ( vec_push [GkBuf] . m idx_kn_w ( gk_buf_none GK_F32 ) )
        ( vec_push [GkBuf] . m idx_kn_b ( gk_buf_none GK_F32 ) )
        ( vec_push [GkBuf] . . m nc iqn_w ( gk_buf_none GK_F32 ) )
        ( vec_push [GkBuf] . . m nc iqn_b ( gk_buf_none GK_F32 ) )
    } {
        ? ( __lm_put ( __lm_upload_layer m gg L `attn_q.weight` ) . m wq ) {} { = ok F }
        ? ( __lm_put ( __lm_upload_layer m gg L `attn_k.weight` ) . m wk ) {} { = ok F }
        ? ( __lm_put ( __lm_upload_layer m gg L `attn_v.weight` ) . m wv ) {} { = ok F }
        ? ( __lm_put ( __lm_upload_layer m gg L `attn_output.weight` ) . m wo ) {} { = ok F }
        ? ( __lm_put ( __lm_upload_layer m gg L `indexer.attn_q_b.weight` ) . m idx_qb ) {} { = ok F }
        ? ( __lm_put ( __lm_upload_layer m gg L `indexer.attn_k.weight` ) . m idx_k ) {} { = ok F }
        ? ( __lm_put ( __lm_upload_layer m gg L `indexer.proj.weight` ) . m idx_proj ) {} { = ok F }
        ? ( __lm_putf ( __lm_upload_layer_f m gg L `indexer.k_norm.weight` ) . m idx_kn_w ) {} { = ok F }
        ? ( __lm_putf ( __lm_upload_layer_f m gg L `indexer.k_norm.bias` ) . m idx_kn_b ) {} { = ok F }
        ? ( __lm_pushf ( __lm_upload_layer_f m gg L `indexer.q_norm.weight` ) . . m nc iqn_w ) {} { = ok F }
        ? ( __lm_pushf ( __lm_upload_layer_f m gg L `indexer.q_norm.bias` ) . . m nc iqn_b ) {} { = ok F }
        ( vec_push [LmW] . m ssm_qkv ( __lm_w_none ) )
        ( vec_push [LmW] . m ssm_z ( __lm_w_none ) )
        ( vec_push [LmW] . m ssm_beta ( __lm_w_none ) )
        ( vec_push [LmW] . m ssm_alpha ( __lm_w_none ) )
        ( vec_push [LmW] . m ssm_out ( __lm_w_none ) )
        ( vec_push [GkBuf] . m ssm_conv ( gk_buf_none GK_F32 ) )
        ( vec_push [GkBuf] . m ssm_dt ( gk_buf_none GK_F32 ) )
        ( vec_push [GkBuf] . m ssm_a ( gk_buf_none GK_F32 ) )
        ( vec_push [GkBuf] . m ssm_norm ( gk_buf_none GK_F32 ) )
    }
    // (a layer without an FFN has no norm for one)
    ( vec_push [GkBuf] . m ffn_norm ( __lm_upload_opt m gg L `ffn_norm.weight` ) )
    : b dense & ! moe ( gk_buf_ok ( vec_at [GkBuf] . m ffn_norm L ) )
    ? dense {
        ? ( __lm_put ( __lm_upload_layer m gg L `ffn_up.weight` ) . m w_up ) {} { = ok F }
        ? ( __lm_put ( __lm_upload_layer m gg L `ffn_down.weight` ) . m w_down ) {} { = ok F }
    } {
        ( vec_push [LmW] . m w_up ( __lm_w_none ) )
        ( vec_push [LmW] . m w_down ( __lm_w_none ) )
    }
    // (an MTP block may route its experts by the FFN's norm)
    ( vec_push [GkBuf] . m moe_pre_norm ? moe ( __lm_upload_opt m gg L `ffn_pre_exp_norm.weight` ) ( gk_buf_none GK_F32 ) )
    ? moe {
        ? ( __lm_put ( __lm_upload_layer m gg L `ffn_up_shexp.weight` ) . m up_shexp ) {} { = ok F }
        ? ( __lm_put ( __lm_upload_layer m gg L `ffn_down_shexp.weight` ) . m down_shexp ) {} { = ok F }
        ? ( __lm_put ( __lm_upload_layer m gg L `ffn_gate_inp.weight` ) . m gate_inp ) {} { = ok F }
        ? ( __lm_pushw ( __lm_upload_layer m gg L `ffn_latent_down.weight` ) . . m nc lat_d ) {} { = ok F }
        ? ( __lm_pushw ( __lm_upload_layer m gg L `ffn_latent_up.weight` ) . . m nc lat_u ) {} { = ok F }
        ? ( __lm_pushf ( __lm_upload_layer_f m gg L `ffn_routed_norm.weight` ) . . m nc lat_n ) {} { = ok F }
        ? & ( gk_buf_ok ( vec_at [GkBuf] . m ffn_norm L ) ) | == L . m mtp_L ( gk_buf_ok ( vec_at [GkBuf] . m moe_pre_norm L ) ) {} { = ok F }
    } {
        ( vec_push [LmW] . m up_shexp ( __lm_w_none ) )
        ( vec_push [LmW] . m down_shexp ( __lm_w_none ) )
        ( vec_push [LmW] . m gate_inp ( __lm_w_none ) )
        ( vec_push [LmW] . . m nc lat_d ( __lm_w_none ) )
        ( vec_push [LmW] . . m nc lat_u ( __lm_w_none ) )
        ( vec_push [GkBuf] . . m nc lat_n ( gk_buf_none GK_F32 ) )
    }
    // the router's bias, for its scores
    : ~ ( Vec u ) rb ( vec_new [u] )
    ? moe { ?? ( __lm_f32_of m gg ( string_data ( __lm_tname L `exp_probs_b.bias` ) ) ) { T raw → { = rb raw } F → { = ok F } } } {}
    : ~ i e 0
    ~ < e . m n_expert {
        ( vec_push [f] . m exp_bias ?? ( bytes_read_u32_le rb * e 4 ) { T bits → # f ( bits_to_f32 # i bits ) F → 0.0 } )
        ( vec_push [f] . m exp_scale 1.0 )
        = e + e 1
    }
    ( vec_push [GkBuf] . m l_rff ( gk_buf_none GK_F32 ) )
    ( vec_push [f] . m l_oscale 1.0 )
    ( vec_push [GkBuf] . m moe_post_norm ( gk_buf_none GK_F32 ) )
    ( vec_push [GkBuf] . m mlp_post_norm ( gk_buf_none GK_F32 ) )
    ( vec_push [GkBuf] . m router_norm ( gk_buf_none GK_F32 ) )
    ( vec_push [GkBuf] . m bq ( gk_buf_none GK_F32 ) )
    ( vec_push [GkBuf] . m bk ( gk_buf_none GK_F32 ) )
    ( vec_push [GkBuf] . m bv ( gk_buf_none GK_F32 ) )
    ( vec_push [GkBuf] . m q_norm ( gk_buf_none GK_F32 ) )
    ( vec_push [GkBuf] . m k_norm ( gk_buf_none GK_F32 ) )
    ( vec_push [GkBuf] . m post_attn_norm ( gk_buf_none GK_F32 ) )
    ( vec_push [GkBuf] . m post_ffn_norm ( gk_buf_none GK_F32 ) )
    ( vec_push [LmW] . m w_gate ( __lm_w_none ) )
    ( vec_push [LmW] . m gate_shexp ( __lm_w_none ) )
    ( vec_push [LmW] . m gate_exps ( __lm_w_none ) )
    ( vec_push [LmW] . m up_exps ( __lm_w_none ) )
    ( vec_push [LmW] . m down_exps ( __lm_w_none ) )
    ^ ok
}

// A Gated DeltaNet layer's weights (qwen35, qwen4exp).
@ __lm_gdn_load inout LlmImpl m Gguf gg i L → b {
    : ~ b ok T
    // Newer converters fuse them: attn_qkv_gate rows [qkv | z],
    // ssm_beta_alpha rows [beta | alpha] — row ranges of one upload, as
    // phi3's attn_qkv is.
    : i nv_ . m ssm_nv
    : i cdim_ ( __lm_ssm_cdim m )
    : String qgn ( __lm_tname L `attn_qkv_gate.weight` )
    ? >= ( __lm_tensor_rows gg ( string_data qgn ) ) 0 {
        : LkW qb ( __lm_upload m gg ( string_data qgn ) )
        ? ( lk_w_ok qb ) {
            : i rb ( __lm_row_bytes . qb gt . m n_embd )
            ( vec_push [LmW] . m ssm_qkv @ LmW { ( mem_dup qb ) 0 } )
            ( vec_push [LmW] . m ssm_z @ LmW { qb * cdim_ rb } )
        } { = ok F }
    } {
        ? ( __lm_put ( __lm_upload_layer m gg L `attn_qkv.weight` ) . m ssm_qkv ) {} { = ok F }
        ? ( __lm_put ( __lm_upload_layer m gg L `attn_gate.weight` ) . m ssm_z ) {} { = ok F }
    }
    : String ban ( __lm_tname L `ssm_beta_alpha.weight` )
    ? >= ( __lm_tensor_rows gg ( string_data ban ) ) 0 {
        : LkW bb ( __lm_upload m gg ( string_data ban ) )
        ? ( lk_w_ok bb ) {
            : i rb2 ( __lm_row_bytes . bb gt . m n_embd )
            ( vec_push [LmW] . m ssm_beta @ LmW { ( mem_dup bb ) 0 } )
            ( vec_push [LmW] . m ssm_alpha @ LmW { bb * nv_ rb2 } )
        } { = ok F }
    } {
        ? ( __lm_put ( __lm_upload_layer m gg L `ssm_beta.weight` ) . m ssm_beta ) {} { = ok F }
        ? ( __lm_put ( __lm_upload_layer m gg L `ssm_alpha.weight` ) . m ssm_alpha ) {} { = ok F }
    }
    ? ( __lm_put ( __lm_upload_layer m gg L `ssm_out.weight` ) . m ssm_out ) {} { = ok F }
    ? ( __lm_putf ( __lm_upload_layer_f m gg L `ssm_conv1d.weight` ) . m ssm_conv ) {} { = ok F }
    ? ( __lm_putf ( __lm_upload_layer_f m gg L `ssm_dt.bias` ) . m ssm_dt ) {} { = ok F }
    ? ( __lm_putf ( __lm_upload_layer_f m gg L `ssm_a` ) . m ssm_a ) {} { = ok F }
    ? ( __lm_putf ( __lm_upload_layer_f m gg L `ssm_norm.weight` ) . m ssm_norm ) {} { = ok F }
    ^ ok
}

// A qwen4exp layer's weights (see LlmImpl): its two hyper-connection
// mixers, the token mixer (QSA attention with its indexer, or a Gated
// DeltaNet), the MoE block, and on ple_L the PLE block. Every per-layer
// column the other architectures fill gets this layer's entry (none where
// it has none), so they stay index-aligned.
@ __lm_q4_layer inout LlmImpl m Gguf gg i L → b {
    : ~ b ok T
    ( vec_push [GkBuf] . m attn_norm ( gk_buf_none GK_F32 ) )
    ( vec_push [GkBuf] . m l_rff ( gk_buf_none GK_F32 ) )
    ( vec_push [f] . m l_oscale 1.0 )
    ( vec_push [GkBuf] . m moe_pre_norm ( gk_buf_none GK_F32 ) )
    ( vec_push [GkBuf] . m moe_post_norm ( gk_buf_none GK_F32 ) )
    ( vec_push [GkBuf] . m mlp_post_norm ( gk_buf_none GK_F32 ) )
    ( vec_push [GkBuf] . m router_norm ( gk_buf_none GK_F32 ) )
    // the mixers (the converter writes [down | inject] as one weight)
    ? ( __lm_putf ( __lm_upload_opt m gg L `hc_attn_norm.weight` ) . m hca_norm ) {} { = ok F }
    ? ( __lm_put ( __lm_upload_layer m gg L `hc_attn_down_inject.weight` ) . m hca_di ) {} { = ok F }
    ? ( __lm_put ( __lm_upload_layer m gg L `hc_attn_up.weight` ) . m hca_up ) {} { = ok F }
    ? ( __lm_putf ( __lm_upload_opt m gg L `hc_ffn_norm.weight` ) . m hcf_norm ) {} { = ok F }
    ? ( __lm_put ( __lm_upload_layer m gg L `hc_ffn_down_inject.weight` ) . m hcf_di ) {} { = ok F }
    ? ( __lm_put ( __lm_upload_layer m gg L `hc_ffn_up.weight` ) . m hcf_up ) {} { = ok F }
    // (the MTP block, mtp_L, attends as a QSA layer does)
    ? ! ( __lm_lin m L ) {
        ? ( __lm_put ( __lm_upload_layer m gg L `attn_q.weight` ) . m wq ) {} { = ok F }
        ? ( __lm_put ( __lm_upload_layer m gg L `attn_k.weight` ) . m wk ) {} { = ok F }
        ? ( __lm_put ( __lm_upload_layer m gg L `attn_v.weight` ) . m wv ) {} { = ok F }
        ? ( __lm_put ( __lm_upload_layer m gg L `attn_output.weight` ) . m wo ) {} { = ok F }
        ? ( __lm_putf ( __lm_upload_opt m gg L `attn_q_norm.weight` ) . m q_norm ) {} { = ok F }
        ? ( __lm_putf ( __lm_upload_opt m gg L `attn_k_norm.weight` ) . m k_norm ) {} { = ok F }
        // (a layer with no compress ratio attends densely: no indexer)
        ? > ( __lm_kv_at gg `qwen4exp` `attention.compress_ratios` L 0 ) 0 {
            ? ( __lm_put ( __lm_upload_layer m gg L `indexer.q_proj.weight` ) . m qidx_q ) {} { = ok F }
            ? ( __lm_put ( __lm_upload_layer m gg L `indexer.k_proj.weight` ) . m qidx_k ) {} { = ok F }
            ? ( __lm_putf ( __lm_upload_opt m gg L `indexer.q_norm.weight` ) . m qidx_qn ) {} { = ok F }
            ? ( __lm_putf ( __lm_upload_opt m gg L `indexer.k_norm.weight` ) . m qidx_kn ) {} { = ok F }
        } {
            ( vec_push [LmW] . m qidx_q ( __lm_w_none ) )
            ( vec_push [LmW] . m qidx_k ( __lm_w_none ) )
            ( vec_push [GkBuf] . m qidx_qn ( gk_buf_none GK_F32 ) )
            ( vec_push [GkBuf] . m qidx_kn ( gk_buf_none GK_F32 ) )
        }
        ( vec_push [LmW] . m ssm_qkv ( __lm_w_none ) )
        ( vec_push [LmW] . m ssm_z ( __lm_w_none ) )
        ( vec_push [LmW] . m ssm_beta ( __lm_w_none ) )
        ( vec_push [LmW] . m ssm_alpha ( __lm_w_none ) )
        ( vec_push [LmW] . m ssm_out ( __lm_w_none ) )
        ( vec_push [GkBuf] . m ssm_conv ( gk_buf_none GK_F32 ) )
        ( vec_push [GkBuf] . m ssm_dt ( gk_buf_none GK_F32 ) )
        ( vec_push [GkBuf] . m ssm_a ( gk_buf_none GK_F32 ) )
        ( vec_push [GkBuf] . m ssm_norm ( gk_buf_none GK_F32 ) )
    } {
        ( vec_push [LmW] . m wq ( __lm_w_none ) )
        ( vec_push [LmW] . m wk ( __lm_w_none ) )
        ( vec_push [LmW] . m wv ( __lm_w_none ) )
        ( vec_push [LmW] . m wo ( __lm_w_none ) )
        ( vec_push [GkBuf] . m q_norm ( gk_buf_none GK_F32 ) )
        ( vec_push [GkBuf] . m k_norm ( gk_buf_none GK_F32 ) )
        ( vec_push [LmW] . m qidx_q ( __lm_w_none ) )
        ( vec_push [LmW] . m qidx_k ( __lm_w_none ) )
        ( vec_push [GkBuf] . m qidx_qn ( gk_buf_none GK_F32 ) )
        ( vec_push [GkBuf] . m qidx_kn ( gk_buf_none GK_F32 ) )
        = ok & ok ( __lm_gdn_load m gg L )
    }
    ( vec_push [GkBuf] . m bq ( gk_buf_none GK_F32 ) )
    ( vec_push [GkBuf] . m bk ( gk_buf_none GK_F32 ) )
    ( vec_push [GkBuf] . m bv ( gk_buf_none GK_F32 ) )
    ( vec_push [GkBuf] . m post_attn_norm ( gk_buf_none GK_F32 ) )
    ( vec_push [GkBuf] . m post_ffn_norm ( gk_buf_none GK_F32 ) )
    ( vec_push [GkBuf] . m ffn_norm ( gk_buf_none GK_F32 ) )
    ( vec_push [LmW] . m w_down ( __lm_w_none ) )
    ( vec_push [LmW] . m w_gate ( __lm_w_none ) )
    ( vec_push [LmW] . m w_up ( __lm_w_none ) )
    // the MoE block: the router, a shared expert behind its own sigmoid
    // gate; the routed experts go up with the others' (__lm_experts)
    ? ( __lm_put ( __lm_upload_layer m gg L `ffn_gate_inp.weight` ) . m gate_inp ) {} { = ok F }
    ? ( __lm_put ( __lm_upload_layer m gg L `ffn_gate_inp_shexp.weight` ) . m shexp_gi ) {} { = ok F }
    ? ( __lm_put ( __lm_upload_layer m gg L `ffn_gate_shexp.weight` ) . m gate_shexp ) {} { = ok F }
    ? ( __lm_put ( __lm_upload_layer m gg L `ffn_up_shexp.weight` ) . m up_shexp ) {} { = ok F }
    ? ( __lm_put ( __lm_upload_layer m gg L `ffn_down_shexp.weight` ) . m down_shexp ) {} { = ok F }
    ( vec_push [LmW] . m gate_exps ( __lm_w_none ) )
    ( vec_push [LmW] . m up_exps ( __lm_w_none ) )
    ( vec_push [LmW] . m down_exps ( __lm_w_none ) )
    : ~ i e 0
    ~ < e . m n_expert {
        ( vec_push [f] . m exp_bias 0.0 )
        ( vec_push [f] . m exp_scale 1.0 )
        = e + e 1
    }
    // PLE
    ? == L . m ple_L {
        = . m ple_key ( __lm_upload_layer m gg L `ple_key.weight` )
        = . m ple_val ( __lm_upload_layer m gg L `ple_value.weight` )
        = . m ple_nk ( __lm_upload_opt m gg L `ple_norm_key.weight` )
        = . m ple_nq ( __lm_upload_opt m gg L `ple_norm_query.weight` )
        = . m ple_nc ( __lm_upload_opt m gg L `ple_norm_conv.weight` )
        = . m ple_cw ( __lm_upload_opt m gg L `ple_conv1d.weight` )
        = ok & & & & & & ok ( __lm_w_ok . m ple_key ) ( __lm_w_ok . m ple_val ) ( gk_buf_ok . m ple_nk ) ( gk_buf_ok . m ple_nq ) ( gk_buf_ok . m ple_nc ) ( gk_buf_ok . m ple_cw )
    } {}
    ^ ok
}

// Is `arch` one whose converter writes the MTP block to a file of its own
// (mtp-<name>-<quant>.gguf), beside a main file without it?
@ llm_mtp_apart s arch → b { ^ | != 0 ( nurl_str_eq arch `qwen4exp` ) != 0 ( nurl_str_eq arch `nemochonk` ) }

// Does such a model's own file carry its MTP block after all (the converter
// without --no-mtp)?
@ llm_mtp_inside Gguf gg → b {
    : s arch ( gguf_kv_str_or gg `general.architecture` `` )
    ^ & ( llm_mtp_apart arch ) == ( __lm_kv_i gg arch `nextn_predict_layers` 0 ) 1
}

// Did the load under way put such an MTP block on the device
// (__lm_mtp_from)? Read and written under the device lock.
: ~ b g_lm_mtp_up F

// The MTP block of a model that has it apart (llm_mtp_apart) — out of the
// file at `path` (the converter's mtp-*.gguf, beside a main file converted
// --no-mtp), or with no path out of the model's own: its blk.<n_layer> — an
// attention layer with its indexer and its MoE, qwen4exp's with stream
// mixers — and nextn's eh_proj, enorm, hnorm and output norm or
// mixer, as layer mtp_L. Its token table and output head are the main
// model's: the same weights (an MTP file carries its own copies to be a
// draft model by itself), so they take no second gigabyte. The block's
// routed experts go up whole whatever the main ones do. A file that does
// not match the model, or a block that does not load whole, leaves it off —
// said on stderr — with nothing of it kept.
@ __lm_mtp_load inout LlmImpl m Gguf gg s path → v {
    ? == 0 ( nurl_str_len path ) {
        : String why ( llm_mtp_misfit gg gg T )
        ? > ( string_len why ) 0 { ( __lm_mtp_note `the model's own` ( string_data why ) ) ^ } {}
        ( __lm_mtp_from m gg `the model's own` )
        ^
    } {}
    ?? ( gguf_open path ) {
        T g2 → {
            : String why ( llm_mtp_misfit gg g2 ! ( __lm_has_st m ) )
            ? > ( string_len why ) 0 { ( __lm_mtp_note path ( string_data why ) ) ^ } {}
            ( __lm_mtp_from m g2 path )
        }
        F e → { ( __lm_mtp_note path ( string_data e ) ) }
    }
}

// … out of `g2`, which is open and fits.
@ __lm_mtp_from inout LlmImpl m Gguf g2 s path → v {
    = . m mtp_L . m n_layer
    : i ML . m mtp_L
    : b af0 . m alloc_failed
    : i db0 . m dev_bytes
    : ~ b mok ? . m q4 ( __lm_q4_layer m g2 ML ) ( __lm_nc_layer m g2 ML )
    = mok & mok ( __lm_xp_whole m g2 ML F )
    = . m mtp_eh ( __lm_upload_layer m g2 ML `nextn.eh_proj.weight` )
    = . m mtp_enorm ( __lm_upload_layer_f m g2 ML `nextn.enorm.weight` )
    = . m mtp_hnorm ( __lm_upload_layer_f m g2 ML `nextn.hnorm.weight` )
    = mok & & & mok ( __lm_w_ok . m mtp_eh ) ( gk_buf_ok . m mtp_enorm ) ( gk_buf_ok . m mtp_hnorm )
    ? . m q4 {
        = . m mtp_hcn ( __lm_upload_layer_f m g2 ML `nextn.hc_head_norm.weight` )
        = . m mtp_hcd ( __lm_upload_layer m g2 ML `nextn.hc_head_down.weight` )
        = . m mtp_hcu ( __lm_upload_layer m g2 ML `nextn.hc_head_up.weight` )
        = mok & & & mok ( gk_buf_ok . m mtp_hcn ) ( __lm_w_ok . m mtp_hcd ) ( __lm_w_ok . m mtp_hcu )
    } {
        = . m mtp_shn ( __lm_upload_layer_f m g2 ML `nextn.shared_head_norm.weight` )
        = mok & mok ( gk_buf_ok . m mtp_shn )
    }
    // (its tensors are on the device now: the file's mapping goes
    // when this returns, its pages with it)
    ? mok {
        = g_lm_mtp_up T
        ? ( _lm_verbose ) { ( __lm_mtp_note path `the MTP block drafts for this model` ) } {}
        ^
    } {}
    // (what did load goes, and the main model's allocation status
    // is as it was)
    = . m mtp_L -1
    ( __lm_drop_strm_from m ML )
    = . m mtp_eh ( __lm_w_none )
    = . m mtp_enorm ( gk_buf_none GK_F32 )
    = . m mtp_hnorm ( gk_buf_none GK_F32 )
    = . m mtp_shn ( gk_buf_none GK_F32 )
    = . m mtp_hcn ( gk_buf_none GK_F32 )
    = . m mtp_hcd ( __lm_w_none )
    = . m mtp_hcu ( __lm_w_none )
    : b nroom & . m alloc_failed ! af0
    = . m alloc_failed af0
    = . m dev_bytes db0
    ( __lm_mtp_note path ? nroom `no room for its block on the device — left off` `a tensor of its block is missing — left off` )
}

// Why the MTP file g2 does not fit the model file gg ("" when it does):
// another architecture, not one block past the main ones, or a shape that
// is not the main layers'; or, when `stacked` (the experts read from gg
// itself, not --weights), main experts stored [gate | up] (the block's are
// apart, and a layer's row stride is the model's). The loader and the
// sidecar search (sidecar.nu, which picks among several files) ask the same
// question.
@ llm_mtp_misfit Gguf gg Gguf g2 b stacked → String {
    : s arch ( gguf_kv_str_or gg `general.architecture` `` )
    ? != 0 ( nurl_str_eq ( gguf_kv_str_or g2 `general.architecture` `` ) `dflash` ) { ^ ( df_misfit gg g2 LM_TOPK_MAX ) } {}
    ? ( llm_mtp_apart arch ) {} { ^ ( string_from `the model has no MTP file of its own` ) }
    ? != 0 ( nurl_str_eq ( gguf_kv_str_or g2 `general.architecture` `` ) arch ) {} { ^ ( string_from `another architecture than the model's` ) }
    // (the model's own layers: a file with its MTP block inside counts it)
    : i nl - ( __lm_kv_i gg arch `block_count` 0 ) ( __lm_kv_i gg arch `nextn_predict_layers` 0 )
    ? == ( __lm_kv_i g2 arch `embedding_length` 0 ) ( __lm_kv_i gg arch `embedding_length` -1 ) {} { ^ ( string_from `another embedding width than the model's` ) }
    ? == ( __lm_kv_i g2 arch `block_count` 0 ) + nl 1 {} { ^ ( string_from `its block is not the one after the model's last` ) }
    ? == ( __lm_kv_i g2 arch `nextn_predict_layers` 0 ) 1 {} { ^ ( string_from `not one MTP block` ) }
    ? == ( __lm_kv_i g2 arch `hyper_connection.count` 0 ) ( __lm_kv_i gg arch `hyper_connection.count` -1 ) {} { ^ ( string_from `another number of residual streams than the model's` ) }
    // (what the block's layer is run with is the main layers')
    : ( Vec s ) same ( vec_new [s] )
    ( vec_push [s] same `attention.head_count` ) ( vec_push [s] same `attention.key_length` )
    ( vec_push [s] same `attention.indexer.head_count` ) ( vec_push [s] same `attention.indexer.key_length` ) ( vec_push [s] same `attention.indexer.top_k` )
    ( vec_push [s] same `expert_count` ) ( vec_push [s] same `expert_used_count` ) ( vec_push [s] same `moe_latent_size` )
    : ~ i k 0
    ~ < k ( vec_len [s] same ) {
        : s key ( vec_at [s] same k )
        ? == ( __lm_kv_i g2 arch key 0 ) ( __lm_kv_i gg arch key 0 ) {} {
            : String why ( string_from `another ` )
            ( string_push_str why key )
            ( string_push_str why ` than the model's` )
            ^ why
        }
        = k + k 1
    }
    // (its FFN's tensors have the shapes of a main MoE layer's — as far as
    // the model's own file holds one)
    : ~ i Lm 0
    ~ & < Lm nl < ( gguf_find_tensor gg ( string_data ( __lm_tname Lm `ffn_down_exps.weight` ) ) ) 0 { = Lm + Lm 1 }
    : ( Vec s ) ffn ( vec_new [s] )
    ( vec_push [s] ffn `ffn_gate_exps.weight` ) ( vec_push [s] ffn `ffn_up_exps.weight` ) ( vec_push [s] ffn `ffn_down_exps.weight` )
    ( vec_push [s] ffn `ffn_gate_shexp.weight` ) ( vec_push [s] ffn `ffn_up_shexp.weight` ) ( vec_push [s] ffn `ffn_down_shexp.weight` )
    = k 0
    ~ & < Lm nl < k ( vec_len [s] ffn ) {
        : s nm ( vec_at [s] ffn k )
        : ( Vec i ) mine ( __lm_tensor_dims gg ( string_data ( __lm_tname Lm nm ) ) )
        : ( Vec i ) its ( __lm_tensor_dims g2 ( string_data ( __lm_tname nl nm ) ) )
        : ~ i q 0
        ~ & < q ( vec_len [i] mine ) < q ( vec_len [i] its ) {
            ? != ( vec_at [i] mine q ) ( vec_at [i] its q ) {
                : String why ( string_from `its ` )
                ( string_push_str why nm )
                ( string_push_str why ` has another shape than the model's` )
                ^ why
            } {}
            = q + q 1
        }
        = k + k 1
    }
    ? stacked {
        : ~ i L 0
        ~ < L nl {
            ? >= ( gguf_find_tensor gg ( string_data ( __lm_tname L `ffn_gate_up_exps.weight` ) ) ) 0 { ^ ( string_from `the model's experts are stored [gate | up]` ) } {}
            = L + L 1
        }
    } {}
    ^ ( string_new )
}

@ __lm_mtp_note s path s what → v {
    : String msg ( string_from `[nurllama] MTP file ` )
    ( string_push_str msg ( string_data ( path_basename path ) ) )
    ( string_push_str msg `: ` )
    ( string_push_str msg what )
    ( nurl_eprintln ( string_data msg ) )
}

// Every per-layer column a layer of a model of residual streams pushed
// (__lm_q4_layer, __lm_nc_layer), from layer L on — and its experts' gate
// biases and scales. (A column the architecture has not is empty.)
@ __lm_drop_strm_from inout LlmImpl m i L → v {
    ( __lm_drop_layers_from m L )
    : b _a0 ( vec_truncate [GkBuf] . m l_rff L )
    : b _a1 ( vec_truncate [f] . m l_oscale L )
    : b _a2 ( vec_truncate [GkBuf] . m moe_pre_norm L )
    : b _a3 ( vec_truncate [GkBuf] . m moe_post_norm L )
    : b _a4 ( vec_truncate [GkBuf] . m mlp_post_norm L )
    : b _a5 ( vec_truncate [GkBuf] . m router_norm L )
    : b _a6 ( vec_truncate [GkBuf] . m hca_norm L )
    : b _a7 ( vec_truncate [LmW] . m hca_di L )
    : b _a8 ( vec_truncate [LmW] . m hca_up L )
    : b _a9 ( vec_truncate [GkBuf] . m hcf_norm L )
    : b _a10 ( vec_truncate [LmW] . m hcf_di L )
    : b _a11 ( vec_truncate [LmW] . m hcf_up L )
    : b _a12 ( vec_truncate [LmW] . m shexp_gi L )
    : b _a13 ( vec_truncate [LmW] . m qidx_q L )
    : b _a14 ( vec_truncate [LmW] . m qidx_k L )
    : b _a15 ( vec_truncate [GkBuf] . m qidx_qn L )
    : b _a16 ( vec_truncate [GkBuf] . m qidx_kn L )
    : b _n0 ( vec_truncate [LmW] . m idx_qb L )
    : b _n1 ( vec_truncate [LmW] . m idx_k L )
    : b _n2 ( vec_truncate [LmW] . m idx_proj L )
    : b _n3 ( vec_truncate [GkBuf] . m idx_kn_w L )
    : b _n4 ( vec_truncate [GkBuf] . m idx_kn_b L )
    : b _n5 ( vec_truncate [GkBuf] . . m nc hcw L )
    : b _n6 ( vec_truncate [GkBuf] . . m nc iqn_w L )
    : b _n7 ( vec_truncate [GkBuf] . . m nc iqn_b L )
    : b _n8 ( vec_truncate [LmW] . . m nc lat_d L )
    : b _n9 ( vec_truncate [LmW] . . m nc lat_u L )
    : b _n10 ( vec_truncate [GkBuf] . . m nc lat_n L )
    : b _a17 ( vec_truncate [f] . m exp_bias * L . m n_expert )
    : b _a18 ( vec_truncate [f] . m exp_scale * L . m n_expert )
}

// A stack of per-head (or per-expert) matrices for lk_matvec_experts, which
// reads f32 and q8_0: those types go up as they are, any other is
// dequantised to f32 on the host (MLA's k_b / v_b are small — a few MB a
// layer — and a GGUF may carry them as f16 or bf16).
@ __lm_upload_stack inout LlmImpl m Gguf gg i layer s suffix → LmW {
    : String nm ( __lm_tname layer suffix )
    // from the safetensors source: f32, composed (__lm_st_f32)
    ?? ( __lm_st_f32 m ( string_data nm ) ) { T raw → { ^ @ LmW { ( __lm_up_f32 m raw ) 0 } } F → {} }
    : i ti ( gguf_find_tensor gg ( string_data nm ) )
    ? < ti 0 { ^ ( __lm_w_none ) } {}
    : ~ i cols 0
    : i gt ?? ( gguf_tensor_at gg ti ) { T t → { = cols . t d0 . t gtype } F → -1 }
    ? & ( lk_experts_supported . m kit gt ) ( _lm_native gt cols ) { ^ @ LmW { ( __lm_upload m gg ( string_data nm ) ) 0 } } {}
    ?? ( gguf_dequant gg ti ) {
        T raw → { ^ @ LmW { ( __lm_up_f32 m raw ) 0 } }
        F e → { ^ ( __lm_w_none ) }
    }
}

// One glm-dsa layer's attention tensors (the FFN is the shared dense / MoE
// code). Every per-layer column a llama layer fills gets an entry too — none
// — so the columns stay index-aligned; attn_q_b goes in `wq`.
//   MLA      attn_q_a, attn_q_a_norm, attn_q_b, attn_kv_a_mqa,
//            attn_kv_a_norm, attn_k_b, attn_v_b, attn_output
//   indexer  indexer.attn_q_b, indexer.attn_k, indexer.k_norm (weight and
//            bias), indexer.proj — all of them on a "full" layer, none on a
//            "shared" one
@ __lm_mla_layer inout LlmImpl m Gguf gg i L → b {
    : ~ b ok T
    ? ( __lm_put ( __lm_upload_layer m gg L `attn_q_a.weight` ) . m wq_a ) {} { = ok F }
    ? ( __lm_putf ( __lm_upload_layer_f m gg L `attn_q_a_norm.weight` ) . m q_a_norm ) {} { = ok F }
    ? ( __lm_put ( __lm_upload_layer m gg L `attn_q_b.weight` ) . m wq ) {} { = ok F }
    ? ( __lm_put ( __lm_upload_layer m gg L `attn_kv_a_mqa.weight` ) . m wkv_a ) {} { = ok F }
    ? ( __lm_putf ( __lm_upload_layer_f m gg L `attn_kv_a_norm.weight` ) . m kv_a_norm ) {} { = ok F }
    ? ( __lm_put ( __lm_upload_stack m gg L `attn_k_b.weight` ) . m wk_b ) {} { = ok F }
    ? ( __lm_put ( __lm_upload_stack m gg L `attn_v_b.weight` ) . m wv_b ) {} { = ok F }
    ? ( __lm_put ( __lm_upload_layer m gg L `attn_output.weight` ) . m wo ) {} { = ok F }
    : String ikn ( __lm_tname L `indexer.attn_k.weight` )
    ? ( __lm_has m gg ( string_data ikn ) ) {
        ? ( __lm_put ( __lm_upload_layer m gg L `indexer.attn_q_b.weight` ) . m idx_qb ) {} { = ok F }
        ? ( __lm_put ( __lm_upload_layer m gg L `indexer.attn_k.weight` ) . m idx_k ) {} { = ok F }
        ? ( __lm_putf ( __lm_upload_layer_f m gg L `indexer.k_norm.weight` ) . m idx_kn_w ) {} { = ok F }
        ? ( __lm_putf ( __lm_upload_layer_f m gg L `indexer.k_norm.bias` ) . m idx_kn_b ) {} { = ok F }
        ? ( __lm_put ( __lm_upload_layer m gg L `indexer.proj.weight` ) . m idx_proj ) {} { = ok F }
    } {
        // a shared layer attends its last full layer's selection — there
        // has to be one
        ? == L 0 { = ok F } {}
        ( vec_push [LmW] . m idx_qb ( __lm_w_none ) )
        ( vec_push [LmW] . m idx_k ( __lm_w_none ) )
        ( vec_push [GkBuf] . m idx_kn_w ( gk_buf_none GK_F32 ) )
        ( vec_push [GkBuf] . m idx_kn_b ( gk_buf_none GK_F32 ) )
        ( vec_push [LmW] . m idx_proj ( __lm_w_none ) )
    }
    ( vec_push [LmW] . m wk ( __lm_w_none ) )
    ( vec_push [LmW] . m wv ( __lm_w_none ) )
    ( vec_push [GkBuf] . m bq ( gk_buf_none GK_F32 ) )
    ( vec_push [GkBuf] . m bk ( gk_buf_none GK_F32 ) )
    ( vec_push [GkBuf] . m bv ( gk_buf_none GK_F32 ) )
    ( vec_push [GkBuf] . m q_norm ( gk_buf_none GK_F32 ) )
    ( vec_push [GkBuf] . m k_norm ( gk_buf_none GK_F32 ) )
    ( vec_push [GkBuf] . m post_attn_norm ( gk_buf_none GK_F32 ) )
    ( vec_push [GkBuf] . m post_ffn_norm ( gk_buf_none GK_F32 ) )
    ^ ok
}

// The KV cache type the next model opened takes: 16 (f16, the default),
// 8 (q8) or 4 (q4 — a quarter of f16's memory: the longest contexts).
: ~ i g_lm_kvt 16

// Device bytes the next llm_open leaves free on its first device beyond
// what it measures for itself — a vision tower's (vision.nu: vis_need),
// loaded after the model, when the context is sized to the device. `lent`:
// they are wanted for a moment at a time, and an expert cache that shares its
// memory keeps none free for them (llm_lend).
: ~ i g_lm_reserve 0

: ~ b g_lm_reserve_lent F

@ llm_set_reserve i bytes b lent → v {
    = g_lm_reserve ? > bytes 0 bytes 0
    = g_lm_reserve_lent lent
}

// ── weights streamed from RAM (wstream.nu) ──────────────────────────────

// Which FFN matrix a tensor is — its layer · 3 + WS_*; -1: none.
@ __lm_ws_idx String name → i {
    : i L ( __lm_tensor_layer name )
    ? < L 0 { ^ -1 } {}
    ? ( string_ends_with name `.ffn_gate.weight` ) { ^ + * L 3 WS_GATE } {}
    ? ( string_ends_with name `.ffn_up.weight` ) { ^ + * L 3 WS_UP } {}
    ^ ? ( string_ends_with name `.ffn_down.weight` ) + * L 3 WS_DOWN -1
}

// The pieces of memory of `cap` bytes the matrices that stream take: one
// each, or none where they are of several sizes.
@ __lm_ws_mems LlmImpl m → i { ^ ? . . m ws on . . m ws mems 0 }

@ __lm_ws_wants LlmImpl m i w → b { ^ & >= w 0 == 1 ( __lm_l_i . . m ws want w 0 ) }

// A model of `total` bytes (weights, caches at `pctx` positions, scratch) on
// a device with less: which of its FFN matrices stream, and their slots. With
// `ctx_max` the context gets 32 768 positions' room, if the model has them:
// what it takes more is streamed at every step.
@ __lm_ws_plan inout LlmImpl m Gguf gg i total i pctx b ctx_max i ask → !v String {
    // (experts have a cache of their own, a checkpoint's tensors go up as f32)
    // (and a pass's weights are other passes' too)
    ? | | > . m n_expert 0 ( __lm_has_st m ) . . m lo on { ^ @ !v String { T 0 } } {}
    : i nl . m n_layer
    : ~ i need - total ( gk_mem_free . m kit )
    = need + need * * * WS_CHUNKS LM_CHUNK . m xw 4
    ? ctx_max {
        : i mctx ( __lm_kv_i gg ( gguf_kv_str_or gg `general.architecture` `` ) `context_length` 2048 )
        : i most ? < mctx 32768 mctx 32768
        : ~ i L 0
        ~ & > most pctx < L nl {
            ? ( __lm_lin m L ) {} { = need + need * * 4 - ( __lm_kv_rows m L most ) ( __lm_kv_rows m L pctx ) ( __lm_l_kvd m L ) }
            = L + L 1
        }
    } {}
    ? > ask 0 { = . . m ws asked T = need ? > ask need ask need } {}
    : ( Vec i ) sizes ( vec_zeroed [i] * 3 nl )
    : ( Vec GgufTensor ) tts ( gguf_tensors gg )
    : ~ i ti 0
    ~ < ti ( vec_len [GgufTensor] tts ) {
        : GgufTensor tt ( vec_at [GgufTensor] tts ti )
        : i w ( __lm_ws_idx . tt name )
        // (gate and up apart: phi3's one tensor of both is read by rows)
        : i cols ? == % w 3 WS_DOWN . m n_ff . m n_embd
        : i rows ? == % w 3 WS_DOWN . m n_embd . m n_ff
        ? & & & & >= w 0 < w * 3 nl == . tt d0 cols == . tt d1 rows ( _lm_native . tt gtype cols ) { ( vec_set [i] sizes w ( __lm_tt_bytes m gg tt ) ) } {}
        = ti + ti 1
    }
    : ~ ( Vec i ) pick ( ws_pick sizes need WS_SLOTS )
    : i slots ( ws_slots pick )
    ? > slots WS_SLOTS {
        = pick ( ws_pick sizes need slots )
        // (three of a layer need a slot more; two of each may do without it)
        ? == ( vec_len [i] pick ) 0 { = pick ( ws_pick ( ws_two sizes ) need WS_SLOTS ) } {}
    } {}
    ? == ( vec_len [i] pick ) 0 {
        ? > ask 0 { ( nurl_eprintln `[nurllama] NURLLAMA_STREAM: the model has not as many FFN matrices of one size to stream: none are` ) } {}
        ^ @ !v String { T 0 }
    } {}
    : ~ i cap 0
    : ~ i ram 0
    : ~ i k 0
    = . . m ws want ( vec_zeroed [i] * 3 nl )
    ~ < k ( vec_len [i] pick ) {
        : i w ( vec_at [i] pick k )
        : i z ( vec_at [i] sizes w )
        ? > z cap { = cap z } {}
        = ram + ram z
        ( vec_set [i] . . m ws want w 1 )
        = k + k 1
    }
    : i have ?? ( sys_mem_available ) { T a → a F → ram }
    ? > ram - have / ( __lm_ram_reserve ) 2 {
        : String em ( string_from `nurllama: the model does not fit the device, and what it lacks (` )
        ( string_push_int em / ram 1048576 )
        ( string_push_str em ` MiB) does not fit into free memory either (` )
        ( string_push_int em / have 1048576 )
        ( string_push_str em ` MiB) — free some, use a smaller quantisation or a smaller --ctx` )
        ^ @ !v String { F em }
    } {}
    = . . m ws cap cap
    = . . m ws mems ? == ram * cap ( vec_len [i] pick ) ( vec_len [i] pick ) 0
    = k 0
    ~ < k ( ws_slots pick ) {
        : GkBuf b ( gk_dbuf_new . m kit / + cap 3 4 GK_F32 )
        ? ( gk_buf_ok b ) {} { ^ ( __lm_err `nurllama: out of device memory for the slots of streamed weights` ) }
        ( vec_push [GkBuf] . . m ws slot b )
        = . m dev_bytes + . m dev_bytes cap
        = k + k 1
    }
    = . . m ws on T
    ^ @ !v String { T 0 }
}

// Matrix `w` of the plan: to the device once, into its kernels' layout, and
// from there to RAM. Its place among the units it gets at the end of the load
// (__lm_ws_open).
@ __lm_ws_take inout LlmImpl m Gguf gg i w s name → LmW {
    : LkW none ( lk_w_none )
    : i ti ( gguf_find_tensor gg name )
    ( la_at . m la gg ti )
    : GgufTensor t ( __lm_tensor gg ti )
    : i nb ( __lm_tt_bytes m gg t )
    : i gt ? ( __lm_packs m gg t ) LK_PBF . t gtype
    : i nw ( ws_words nb )
    : GkBuf s0 ( gk_buf_view ( vec_at [GkBuf] . . m ws slot 0 ) 0 nw )
    ? == gt LK_PBF {
        : ~ ( Vec u ) list ( vec_new [u] )
        : ~ b fits T
        ? & ( __lm_pack_into m ( gguf_tensor_bytes gg t ) == . t gtype 30 . t d0 . t d1 . t d1 s0 0 list fits ) fits {
            // (its list stays on the device)
            : LkW kw ( __lm_w_pbf m s0 nb . t d1 list )
            ? ( lk_w_ok kw ) {} { = g_lm_pack_fell T ^ @ LmW { none 0 } }
            ^ ( __lm_ws_keep m gg t w s0 gt nb kw )
        } {}
        // (it does not pack, and a slot has no room for it as it is: the load
        // is planned anew with none packed — llm_open_st)
        = g_lm_pack_fell T
        ^ @ LmW { none 0 }
    } {}
    : b rpk & ( lk_repacked gt ) == % . t d0 32 0
    : GkBuf raw ? rpk ( gk_dbuf_new . m kit nw GK_F32 ) ( mem_dup s0 )
    : b ok & ( gk_buf_ok raw ) ( gk_hbuf_upload_bytes . m kit ( gk_hbuf_of raw 0 / nb 2 F ) ( gguf_tensor_bytes gg t ) )
    ? & ok rpk {
        : ~ ( Vec GkLaunch ) rp ( vec_new [GkLaunch] )
        ? & ( lk_repack . m kit gt ( gk_bbuf_of raw 0 nb ) ( gk_bbuf_of s0 0 nb ) / . t d0 32 / nb ( gguf_type_size gt ) rp ) ( lk_run rp ) {} { = . m alloc_failed T ^ @ LmW { none 0 } }
    } {}
    ? ok {} { = . m alloc_failed T ^ @ LmW { none 0 } }
    ^ ( __lm_ws_keep m gg t w s0 gt nb none )
}

// What the slot `s0` holds is matrix `w`, as the kernels read it (`nb` bytes
// of type `gt`, `lists` its own if it is packed): its copy in RAM.
@ __lm_ws_keep inout LlmImpl m Gguf gg GgufTensor t i w GkBuf s0 i gt i nb LkW lists → LmW {
    : LkW none ( lk_w_none )
    : i nw ( ws_words nb )
    : GpuPinned mem ( la_mem . m la . m kit * 4 nw )
    : ~ b ok ( gpu_pinned_ok mem )
    ? ok {
        : ~ ( Vec GkPinCopy ) dn ( vec_new [GkPinCopy] )
        ( vec_push [GkPinCopy] dn @ GkPinCopy { ( gk_buf_view s0 0 nw ) ( gpu_pinned_share mem ) 0 } )
        = ok ( gk_xfer_wait ( gk_xfer . m kit ( vec_new [GkPinCopy] ) dn ) )
    } {}
    ? ok {} { = . m alloc_failed T ^ @ LmW { none 0 } }
    ( gguf_tensor_dontneed gg t 0 . t nbytes )
    ( vec_push [WsUnit] . . m ws units @ WsUnit { / w 3 % w 3 nb gt . t d1 mem ( mem_dup . lists aux ) ( mem_dup . lists f ) } )
    : ~ LkW kw ( __lm_w_of s0 gt nb )
    ? == gt LK_PBF { = . kw aux ( mem_dup . lists aux ) = . kw f ( mem_dup . lists f ) } {}
    ^ @ LmW { kw 0 }
}

@ __lm_ws_put inout LlmImpl m WsUnit x LkW w0 → v {
    // (a packed one's list is with it, wherever its rows are)
    : ~ LkW w ( mem_dup w0 )
    ? == . x gt LK_PBF { = . w aux ( mem_dup . x aux ) = . w f ( mem_dup . x starts ) } {}
    ? == . x k WS_GATE { ( vec_set [LmW] . m w_gate . x L @ LmW { w 0 } ) }
    ? == . x k WS_UP { ( vec_set [LmW] . m w_up . x L @ LmW { w 0 } ) } { ( vec_set [LmW] . m w_down . x L @ LmW { w 0 } ) }
}

// The end of a load: the plan allowed for what nobody could know before —
// with the memory that is left, matrices come back to the device for good,
// evenly — and the rest are numbered in the order they are read.
@ __lm_ws_open inout LlmImpl m → v {
    ? . . m ws on {} { ^ }
    ( sort_by [WsUnit] . . m ws units \ WsUnit a WsUnit b → i { ^ - + * . a L 3 . a k + * . b L 3 . b k } )
    : i cap . . m ws cap
    : i nu ( vec_len [WsUnit] . . m ws units )
    : ~ ( Vec WsUnit ) stay ( vec_new [WsUnit] )
    // (left free: a prompt's store, what the caller asked for, and slack for
    // the pool)
    : i spare - - - ( __lm_mem_free m ) * * * WS_CHUNKS LM_CHUNK . m xw 4 + g_lm_reserve . m df_bytes 134217728
    : ~ i nb ? | . . m ws asked < spare cap 0 / spare cap
    ? ( _lm_verbose ) {
        : String fm ( string_from `[nurllama] behind the load: ` )
        ( string_push_int fm / ( __lm_mem_free m ) 1048576 ) ( string_push_str fm ` MiB free, matrices back on the device: ` ) ( string_push_int fm nb )
        ( nurl_eprintln ( string_data fm ) )
    } {}
    ? > nb nu { = nb nu } {}
    : ( Vec i ) back ( vec_zeroed [i] nu )
    : ~ i j 0
    ~ < j nb { ( vec_set [i] back ( ws_even j nb nu ) 1 ) = j + j 1 }
    = . . m ws at ( vec_new [i] )
    = j 0
    ~ < j * 3 . m n_layer { ( vec_push [i] . . m ws at -1 ) = j + j 1 }
    : ~ i total 0
    = j 0
    ~ < j nu {
        : WsUnit x ( vec_at [WsUnit] . . m ws units j )
        : ~ b home F
        ? == ( vec_at [i] back j ) 1 {
            : GkBuf b ( gk_dbuf_new . m kit ( ws_words . x nb ) GK_F32 )
            ? ( gk_buf_ok b ) {
                : ~ ( Vec GkPinCopy ) up ( vec_new [GkPinCopy] )
                ( vec_push [GkPinCopy] up @ GkPinCopy { ( gk_buf_view b 0 ( ws_words . x nb ) ) ( gpu_pinned_share . x mem ) 0 } )
                = home ( gk_xfer_wait ( gk_xfer . m kit up ( vec_new [GkPinCopy] ) ) )
                ? home { ( __lm_ws_put m x ( __lm_w_of b . x gt . x nb ) ) = . m dev_bytes + . m dev_bytes . x nb } {}
            } {}
        } {}
        ? home {} {
            : i u ( vec_len [WsUnit] stay )
            ( vec_set [i] . . m ws at + * . x L 3 . x k u )
            ( __lm_ws_put m x ( __lm_w_of ( gk_buf_view ( vec_at [GkBuf] . . m ws slot % u ( vec_len [GkBuf] . . m ws slot ) ) 0 ( ws_words . x nb ) ) . x gt . x nb ) )
            = total + total . x nb
            ( vec_push [WsUnit] stay @ WsUnit { . x L . x k . x nb . x gt . x rows ( gpu_pinned_share . x mem ) ( mem_dup . x aux ) ( mem_dup . x starts ) } )
        }
        = j + j 1
    }
    = . . m ws want ( vec_new [i] )
    = . . m ws units stay
    ? == ( vec_len [WsUnit] . . m ws units ) 0 {
        = . m dev_bytes - . m dev_bytes * cap ( vec_len [GkBuf] . . m ws slot )
        = . m ws ( ws_none )
        ^
    } {}
    = j 0
    ~ < j ( vec_len [GkBuf] . . m ws slot ) {
        ( vec_push [i] . . m ws held -1 )
        ( vec_push [i] . . m ws whole 0 )
        ( vec_push [GkXfer] . . m ws way ( gk_xfer . m kit ( vec_new [GkPinCopy] ) ( vec_new [GkPinCopy] ) ) )
        = j + j 1
    }
    : String sm ( string_from `[nurllama] the model does not fit the device: ` )
    ( string_push_int sm ( vec_len [WsUnit] . . m ws units ) )
    ( string_push_str sm ` of its FFN matrices (` )
    ( string_push_int sm / total 1048576 )
    ( string_push_str sm ` MiB) stay in RAM and pass through it at every step` )
    // (NURLLAMA_STREAM_CPU=N: the CPU's sixteenths, 0 none)
    ( ws_trial . m kit . m ws ( __lm_env_int0 `NURLLAMA_STREAM_CPU` ) )
    ? > . . m ws cpu 0 {
        ( string_push_str sm `, but the ` )
        ( string_push_int sm . . m ws cpu )
        ( string_push_str sm ` sixteenths of their rows that the CPU multiplies there` )
    } {}
    ( nurl_eprintln ( string_data sm ) )
}

// Host's turns of a recorded plan: before the launches that read layer L's
// matrix k, if it streams, and behind them.
: i LM_WS_CUT 1099511627776

: i WS_USE 0
: i WS_DONE 1
: i WS_PART 2  // … of the device's rows only
: i WS_ASK 4
: i WS_GET 5

@ __lm_ws_mark inout LlmImpl m ( Vec GkLaunch ) p i L i k b over → v {
    : i u ( __lm_ws_unit m L k )
    ? < u 0 { ^ } {}
    ( __lm_ws_turn m p u ? over WS_DONE WS_USE )
}

// Layer L's matrix k as a unit of the stream (-1: it stays on the device).
@ __lm_ws_unit LlmImpl m i L i k → i { ^ ? . . m ws on ( __lm_l_i . . m ws at + * L 3 k -1 ) -1 }

@ __lm_ws_turn inout LlmImpl m ( Vec GkLaunch ) p i u i what → v {
    ( vec_push [i] . m pl_cut ( vec_len [GkLaunch] p ) )
    ( vec_push [i] . m pl_cdev - 0 + LM_WS_CUT + * 8 u what )
    ( vec_push [GkBuf] . m pl_csrc ( gk_buf_none GK_F32 ) )
    ( vec_push [GkBuf] . m pl_cdst ( gk_buf_none GK_F32 ) )
}

// The MTP file the next llm_open of a qwen4exp model drafts with ("" none):
// the converter's mtp-<name>-<quant>.gguf, which the main file (converted
// --no-mtp) does not hold. The caller finds it (a flag, the config, the
// file beside the model) — the loader only takes what it is given.
@ __lm_mtpf0 → ( Locked String ) { ^ ( locked_new [String] ( string_new ) ) }

: ( Locked String ) g_lm_mtp_file ( __lm_mtpf0 )

: ~ b g_lm_mtp_asked F

// The MTP block a qwen4exp model drafts with: the file it is in, "" for the
// one in the model's own file (none when it has none), `off` for none.
// `asked`: somebody named it, or wants drafts whatever they cost — a block
// only found is left off where it would slow the model down
// (__lm_drafts_pay).
@ llm_set_mtp_file s path b asked → v {
    ( locked_set [String] g_lm_mtp_file ( string_from path ) )
    = g_lm_mtp_asked asked
}

// Is no MTP block to be loaded, whatever a model carries (NURLLAMA_MTP=0,
// --mtp off)?
@ __lm_mtp_off → b {
    ?? ( env_get `NURLLAMA_MTP` ) { T mv → { ? ( string_eq_raw mv `0` ) { ^ T } {} } F → {} }
    ^ ( string_eq_raw ( locked_get [String] g_lm_mtp_file ) `off` )
}

@ llm_set_kv_type i kvt → v { = g_lm_kvt ? | | == kvt 16 == kvt 8 == kvt 4 kvt 16 }

// ── several devices ─────────────────────────────────────────────────────
// Which CUDA devices a model may use (llm_set_gpus, else $NURLLAMA_GPUS):
//   ``, `auto`   every device, the best first — and the model split across
//                them only when it does not fit on the best one alone
//   `1`          that device alone
//   `0,1`        those devices, in that order, the model split across them
//                (a device named twice is split on: the same arithmetic as
//                unsplit, boundaries and all — how the split is tested)
// How the layers divide (llm_set_split, else $NURLLAMA_SPLIT): proportions,
// one per device (`3,1`: three quarters of the layers on the first); by
// default each device takes as many layers as its free memory holds, in
// order. The first device keeps the token embeddings, the output and the
// MTP block: the residual comes back to it for the output projection, so
// the largest matvec of a step runs on the best device.
// (F: never set — an empty value set, `--split=`, is a choice: the
// default, over the config's and the environment's)
@ __lm_str0 → ( Locked ? String ) { ^ ( locked_new [? String] @ ?String { F } ) }

: ( Locked ? String ) g_lm_gpus ( __lm_str0 )

: ( Locked ? String ) g_lm_split ( __lm_str0 )

@ llm_set_gpus s v → v { ( locked_set [? String] g_lm_gpus @ ?String { T ( string_from v ) } ) }

// A CUDA device the next llm_open does not put the model on first, with
// `bytes` free — where a vision tower goes rather than taking the model's
// context (opened, current on this thread). gk_none when there is none:
// one device, or every device named in --gpus / NURLLAMA_GPUS.
@ llm_spare_kit i bytes → GpuKit {
    : i ndev ( gpu_device_count )
    ? < ndev 2 { ^ ( gk_none ) } {}
    : String gs ( __lm_setting g_lm_gpus `NURLLAMA_GPUS` )
    : ~ ( Vec i ) used ( vec_new [i] )
    ? | == 0 ( string_len gs ) ( string_eq_raw gs `auto` ) { ( vec_push [i] used ( gpu_best_device ) ) } {
        ?? ( __lm_ord_list gs ) { T l → { = used l } F → { ^ ( gk_none ) } }
    }
    : ~ i o 0
    ~ < o ndev {
        : ~ b taken F
        : ~ i k 0
        ~ < k ( vec_len [i] used ) { ? == ( vec_at [i] used k ) o { = taken T } {} = k + k 1 }
        ? taken {} {
            : GpuKit kit ( gk_open o )
            ? & & ( gk_ok kit ) != 0 ( nurl_str_eq ( gk_backend kit ) `cuda` ) >= ( gk_mem_free kit ) bytes { ^ kit } {}
        }
        = o + o 1
    }
    ^ ( gk_none )
}

@ llm_set_split s v → v { ( locked_set [? String] g_lm_split @ ?String { T ( string_from v ) } ) }

// The same as a default: each only when it was not set already (a server's
// config, under the command line's --gpus / --split) and says something
// (the config's "" leaves the environment variable its say).
@ llm_gpus_default s gpus s split → v {
    ( __lm_set_default g_lm_gpus gpus )
    ( __lm_set_default g_lm_split split )
}

@ __lm_set_default ( Locked ? String ) g s v → v {
    : ?String cur ( locked_take [? String] g )
    : ~ b set F
    ?? cur { T _c → { = set T } F → {} }
    ( locked_restore [? String] g ? | set == 0 ( nurl_str_len v ) cur @ ?String { T ( string_from v ) } )
}

// The setting: what was set (if only ``), else the environment variable,
// else ``.
@ __lm_setting ( Locked ? String ) g s env → String {
    : ?String cur ( locked_take [? String] g )
    : ~ b set F
    : ~ String v ( string_new )
    ?? cur { T c → { = set T = v ( string_clone c ) } F → {} }
    ( locked_restore [? String] g cur )
    ? set { ^ v } {}
    ?? ( env_get env ) { T e → { ^ ( string_trim e ) } F → {} }
    ^ ( string_new )
}

// A comma-separated list of non-negative integers; F when any item is not one.
@ __lm_ord_list String v → ?( Vec i ) {
    : ~ ( Vec i ) r ( vec_new [i] )
    : ( Vec String ) parts ( string_split v `,` )
    : ~ i k 0
    ~ < k ( vec_len [String] parts ) {
        ?? ( string_to_int ( string_trim ( vec_at [String] parts k ) ) ) {
            T n → { ? < n 0 { ^ @ ?( Vec i ) { F } } {} ( vec_push [i] r n ) }
            F _ → { ^ @ ?( Vec i ) { F } }
        }
        = k + k 1
    }
    ^ @ ?( Vec i ) { T r }
}

// The devices --gpus / NURLLAMA_GPUS names, each one there: empty for the
// default (auto), and when NURL_GPU asks for a host backend (cpu, static,
// webgpu — the list is not read then, as the default's CPU fallback does
// not read it). F, with why, for a list it cannot honour.
@ __lm_gpu_list → !( Vec i ) String {
    : String gs ( __lm_setting g_lm_gpus `NURLLAMA_GPUS` )
    ? | == 0 ( string_len gs ) ( string_eq_raw gs `auto` ) { ^ @ !( Vec i ) String { T ( vec_new [i] ) } } {}
    ?? ( env_get `NURL_GPU` ) {
        T gv → { ? | | ( string_eq_raw gv `cpu` ) ( string_eq_raw gv `static` ) ( string_eq_raw gv `webgpu` ) { ^ @ !( Vec i ) String { T ( vec_new [i] ) } } {} }
        F → {}
    }
    : ~ ( Vec i ) ords ( vec_new [i] )
    ?? ( __lm_ord_list gs ) {
        T l → { = ords l }
        F → { ^ @ !( Vec i ) String { F ( string_from `nurllama: --gpus / NURLLAMA_GPUS takes auto or a comma-separated list of device numbers` ) } }
    }
    : i ndev ( gpu_device_count )
    : ~ i o 0
    ~ < o ( vec_len [i] ords ) {
        : i oo ( vec_at [i] ords o )
        ? >= oo ndev {
            : String ue ( string_from `nurllama: there is no CUDA device ` )
            ( string_push_int ue oo ) ( string_push_str ue ` (this machine has ` ) ( string_push_int ue ndev ) ( string_push_str ue `)` )
            ^ @ !( Vec i ) String { F ue }
        } {}
        = o + o 1
    }
    ? == ( vec_len [i] ords ) 0 { ^ @ !( Vec i ) String { F ( string_from `nurllama: --gpus / NURLLAMA_GPUS names no device` ) } } {}
    ^ @ !( Vec i ) String { T ords }
}

// The same for positive proportions.
@ __lm_share_list String v → ?( Vec f ) {
    : ~ ( Vec f ) r ( vec_new [f] )
    : ( Vec String ) parts ( string_split v `,` )
    : ~ i k 0
    ~ < k ( vec_len [String] parts ) {
        ?? ( string_to_float ( string_trim ( vec_at [String] parts k ) ) ) {
            T x → { ? <= x 0.0 { ^ @ ?( Vec f ) { F } } {} ( vec_push [f] r x ) }
            F → { ^ @ ?( Vec f ) { F } }
        }
        = k + k 1
    }
    ^ @ ?( Vec f ) { T r }
}

// Tensor ti's record (gguf_tensor_at; an index the caller found: an empty
// record past the end).
@ __lm_tensor Gguf gg i ti → GgufTensor {
    ?? ( gguf_tensor_at gg ti ) {
        T t → { ^ t }
        F → { ^ @ GgufTensor { ( string_new ) -1 0 0 0 0 0 0 0 -1 0 } }
    }
}

// The layer a GGUF tensor belongs to (`blk.N.…`), -1 for any other.
// Each layer's routed-expert stacks' bytes (blk.L.ffn_*_exps).
@ __lm_xp_layer_bytes Gguf gg i nl → ( Vec i ) {
    : ~ ( Vec i ) v ( vec_zeroed [i] nl )
    : ( Vec GgufTensor ) tts ( gguf_tensors gg )
    : ~ i ti 0
    ~ < ti ( vec_len [GgufTensor] tts ) {
        : GgufTensor tt ( vec_at [GgufTensor] tts ti )
        : i tl ( __lm_tensor_layer . tt name )
        ? & & & >= tl 0 < tl nl ( string_ends_with . tt name `_exps.weight` ) > . tt nbytes 0 { ( vec_set [i] v tl + ( vec_at [i] v tl ) . tt nbytes ) } {}
        = ti + ti 1
    }
    ^ v
}

@ __lm_tensor_layer String name → i {
    ? ( string_starts_with name `blk.` ) {} { ^ -1 }
    ^ ( __lm_layer_at name 4 )
}

// The same for a safetensors tensor (`model.layers.N.…`).
@ __lm_st_layer String name → i {
    ? ( string_starts_with name `model.layers.` ) {} { ^ -1 }
    ^ ( __lm_layer_at name 13 )
}

// The number `name` has at byte k, ended by a dot; -1 when there is none.
@ __lm_layer_at String name i k0 → i {
    : ~ i v 0
    : ~ i k k0
    : ~ b any F
    ~ < k ( string_len name ) {
        : i c ( string_get name k )
        ? & >= c 48 <= c 57 { = v + * v 10 - c 48 = any T = k + k 1 } {
            ? & any == c 46 { ^ v } {}
            ^ -1
        }
    }
    ^ -1
}

@ llm_open s path i want_ctx → !Llm String {
    ^ ( llm_open_st path `` want_ctx )
}

// Same model, weights from a safetensors file instead of the GGUF's own
// tensors. The GGUF still supplies the hyperparameters and the tokenizer —
// safetensors carries neither (they live in config.json and tokenizer.json
// next to it) — so this is a weight SOURCE, not a second model format.
//
// It exists to be checked: run one model through both containers and the
// logits must agree. If the safetensors reader got a dtype, an offset or a
// row order wrong, that check fails here rather than silently in whatever
// depends on it next.
// Load-phase stopwatch (NURLLAMA_PROF): prints `[load] <what>=<ms>ms`.
: ~ b __lm_lprof F

: ~ i __lm_lt 0

@ __lm_lp_start → v {
    = __lm_lprof F
    ?? ( env_get `NURLLAMA_PROF` ) { T v → { = __lm_lprof T } F → {} }
    = __lm_lt ( monotonic_ns )
}

@ __lm_lp s what → v {
    ? __lm_lprof {} { ^ {} }
    : i now ( monotonic_ns )
    : String msg ( string_from `[load] ` )
    ( string_push_str msg what )
    ( string_push_str msg `=` )
    ( string_push_int msg / - now __lm_lt 1000000 )
    ( string_push_str msg `ms` )
    ( nurl_eprintln ( string_data msg ) )
    = __lm_lt now
}

@ llm_open_st s path s weights i want_ctx → !Llm String {
    // (a load launches kernels too — the q8_0 repack, the token table: it
    // holds the process-wide device lock, as a model's taking does; a
    // panic in it gives the lock back too: LmGpuHold)
    : LmGpuHold _g ( __lm_gpu_hold )
    = g_lm_mtp_up F
    = g_lm_pack_fell F
    = g_lm_pack_off F
    : ~ String why ( string_new )
    ?? ( __llm_open_st1 path weights want_ctx F ) {
        T h → { ^ @ !Llm String { T h } }
        F e → { = why e }
    }
    // (planned as packed, and then not all of it was)
    ? g_lm_pack_fell {
        = g_lm_pack_off T
        = g_lm_mtp_up F
        ( nurl_eprintln `[nurllama] some matrices did not pack as planned: the model is loaded again with none packed` )
        ?? ( __llm_open_st1 path weights want_ctx F ) {
            T h → { ^ @ !Llm String { T h } }
            F e → { = why e }
        }
    } {}
    ? g_lm_mtp_up {} { ^ @ !Llm String { F why } }
    // (drafts are an extra: a model whose context or experts did not fit
    // beside the block loads without it)
    ( nurl_eprintln `[nurllama] the model does not fit beside its MTP block: loaded again without it` )
    ^ ( __llm_open_st1 path weights want_ctx T )
}

@ __llm_open_st1 s path s weights i want_ctx b plain → !Llm String {
    // (its fields start at their empty values, so a load that stops half way
    // drops a half-built model cleanly)
    : ( Locked LlmImpl ) lk ( _lm_blank )
    : String why ( locked_apply [LlmImpl String] lk \ inout LlmImpl m → String {
        ^ ?? ( __llm_load m path weights want_ctx plain ) { T _ → ( string_new ) F e → e }
    } )
    ? > ( string_len why ) 0 { ^ @ !Llm String { F why } } {}
    : Llm h ( __lm_handle lk )
    ( __lm_df_attach h )
    ^ @ !Llm String { T h }
}

// ── a draft model beside it (dflash.nu) ─────────────────────────────────

// Is the file given for drafts (llm_set_mtp_file) a DFlash model for this
// one? Where it goes is settled here, before the devices are planned.
@ __lm_df_find inout LlmImpl m Gguf gg b off → v {
    : String f ( locked_get [String] g_lm_mtp_file )
    ? | | | off == 0 ( string_len f ) != 0 ( nurl_str_eq ( string_data f ) `off` ) ! . m warp { ^ } {}
    ? | | . m hybrid . m bidir ( __lm_has_st m ) { ^ } {}
    ?? ( gguf_open ( string_data f ) ) {
        T g2 → {
            ? != 0 ( nurl_str_eq ( gguf_kv_str_or g2 `general.architecture` `` ) `dflash` ) {} { ^ }
            : String why ( df_misfit gg g2 LM_TOPK_MAX )
            ? > ( string_len why ) 0 { ( __lm_draft_note ( string_data f ) ( string_data why ) ) ^ } {}
            = . m df_path ( string_clone f )
            = . m spec_rows ( gguf_kv_int_or g2 `dflash.block_size` 1 )
            : i need ( df_need ( string_data f ) )
            = . m df_kit ( llm_spare_kit need )
            = . m df_bytes ? ( gk_ok . m df_kit ) 0 need
        }
        F _ → {}
    }
}

@ __lm_draft_note s path s what → v {
    : String n ( string_from `[nurllama] draft model ` )
    ( string_push_str n ( string_data ( path_basename path ) ) )
    ( string_push_str n `: ` )
    ( string_push_str n what )
    ( nurl_eprintln ( string_data n ) )
}

// The draft model loaded and wired to `h`, which has loaded with it in mind.
// One that does not load is left off: drafts are an extra.
@ __lm_df_attach Llm h → v {
    : String path ( locked_apply [LlmImpl String] . h l \ inout LlmImpl m → String { ^ ( string_clone . m df_path ) } )
    : GpuKit kit ( locked_apply [LlmImpl GpuKit] . h l \ inout LlmImpl m → GpuKit { ^ ? ( gk_ok . m df_kit ) ( GpuKit_share . m df_kit ) ( GpuKit_share . m kit ) } )
    ? == ( string_len path ) 0 { ^ } {}
    ( __lm_prof_kit kit )
    ?? ( df_open kit ( string_data path ) ) {
        T d → {
            : ( Vec i ) taps ( df_taps . d gg )
            : ( Vec GkBuf ) to ( vec_new [GkBuf] )
            : ~ i k 0
            ~ < k ( vec_len [GkBuf] . d in ) {
                : GkBuf b ( vec_at [GkBuf] . d in k )
                ( vec_push [GkBuf] to ( gk_buf_view b 0 ( gk_buf_len b ) ) )
                = k + k 1
            }
            ( gk_async kit T )
            : ~ String note ( string_from `on ` )
            ( string_push_str note ( gpu_name ( gk_gpu kit ) ) )
            ( __lm_draft_note ( string_data path ) ( string_data note ) )
            ( locked_set [? Dfl] . ( arc_get [LlmInfo] . h info ) df @ ?Dfl { T d } )
            ( locked_update [LlmImpl] . h l \ inout LlmImpl m → v {
                = . m tap_at ( vec_clone [i] taps )
                = . m tap_to ( vec_new [GkBuf] )
                : ~ i j 0
                ~ < j ( vec_len [GkBuf] to ) {
                    : GkBuf b ( vec_at [GkBuf] to j )
                    ( vec_push [GkBuf] . m tap_to ( gk_buf_view b 0 ( gk_buf_len b ) ) )
                    = j + j 1
                }
            } )
        }
        F e → { ( __lm_draft_note ( string_data path ) ( string_data e ) ) }
    }
}

// The block a drafter proposes: the token it goes on from and the drafts (0:
// there is no drafter).
@ llm_df_block Llm h → i {
    ^ ( locked_apply [? Dfl i] . ( arc_get [LlmInfo] . h info ) df \ inout ? Dfl o → i { ^ ?? o { T d → . d block F → 0 } } )
}

// Its context goes on: `rows` positions from `pos`, whose hidden states the
// last evaluation left.
@ llm_df_feed Llm h i rows i pos → v {
    ? < rows 1 { ^ } {}
    : LmGpuHold _g ( __lm_gpu_hold )
    : b _ok ( locked_apply [? Dfl b] . ( arc_get [LlmInfo] . h info ) df \ inout ? Dfl o → b {
        ^ ?? o { T d → ( df_feed d rows pos ) F → T }
    } )
}

// The drafts behind `tok`, the token of position `pos`, which nobody has
// evaluated yet. Fewer than a block's, or none, where the device failed.
@ llm_df_draft Llm h i tok i pos → ( Vec i ) {
    : ( Locked ? Dfl ) dl . ( arc_get [LlmInfo] . h info ) df
    : ~ i n 0
    : ~ i mask 0
    : ~ i k 0
    ( locked_update [? Dfl] dl \ inout ? Dfl o → v { ?? o { T d → { = n . d block = mask . d mask = k . d topk } F → {} } } )
    : ~ ( Vec i ) out ( vec_new [i] )
    ? == n 0 { ^ out } {}
    : ~ ( Vec u ) emb ( vec_new [u] )
    ( __lm_with h \ inout LlmImpl m → v { ( __lm_df_rows m tok mask n emb ) } )
    : GkBuf rows ( __lm_df_run dl emb pos )
    ? ( gk_buf_ok rows ) {} { ^ out }
    : ( Vec i ) ids ( vec_zeroed [i] * n k )
    : ~ ( Vec f ) vals ( vec_zeroed [f] * n k )
    ( __lm_with h \ inout LlmImpl m → v { ? ( __lm_df_head m rows n k ids vals ) {} { ( vec_clear [f] vals ) } } )
    ? == ( vec_len [f] vals ) * n k {} { ^ out }
    ( locked_update [? Dfl] dl \ inout ? Dfl o → v { ?? o { T d → { = out ( df_walk d tok ids vals k ) } F → {} } } )
    ^ out
}

// The block run on its device: its output rows (none: it failed).
@ __lm_df_run ( Locked ? Dfl ) dl ( Vec u ) emb i pos → GkBuf {
    : LmGpuHold _g ( __lm_gpu_hold )
    ^ ( locked_apply [? Dfl GkBuf] dl \ inout ? Dfl o → GkBuf {
        ?? o {
            T d → { ? ( df_block d ( slice_from_vec [u] emb ) pos ) { ^ ( gk_buf_view . d xn 0 * . d block . d ne ) } {} }
            F → {}
        }
        ^ ( gk_buf_none GK_F32 )
    } )
}

// The embeddings of a block: `tok`'s and n − 1 mask tokens'.
@ __lm_df_rows inout LlmImpl m i tok i mask i n inout ( Vec u ) out → v {
    : i ne . m n_embd
    : ~ ( Vec u ) mr ( vec_new [u] )
    ?? ( gguf_dequant_range . m gg . m embd_idx * tok ne ne ) { T r → { ( vec_extend [u] out r ) } F _ → {} }
    ?? ( gguf_dequant_range . m gg . m embd_idx * mask ne ne ) { T r → { = mr r } F _ → {} }
    : ~ i k 1
    ~ < k n { ( vec_extend [u] out mr ) = k + k 1 }
    : b _z ( vec_resize_zeroed [u] out * * n ne 4 )
}

// The head over a drafter's n output rows: the k best tokens of each.
@ __lm_df_head inout LlmImpl m GkBuf rows i n i k ( Vec i ) ids inout ( Vec f ) vals → b {
    : i ne . m n_embd
    ? ( gk_dbuf_copy . m kit ( gk_buf_view . m xnd 0 * n ne ) rows ) {} { ^ F }
    = . m x8_ptr 0
    = . m g8_ptr 0
    : ~ ( Vec GkLaunch ) p ( vec_new [GkLaunch] )
    ? & & ( __lm_mv m . m w_output 0 . m xnd 0 . m logitsd . m n_vocab ne n p ) ( lk_topk . m kit . m warp . m logitsd . m topk_id_d . m topk_val_d . m n_vocab n k p ) ( lk_run p ) {} { ^ F }
    ^ & ( gk_dbuf_download_i . m kit ( gk_buf_view . m topk_id_d 0 * n k ) ids ) ( gk_dbuf_download . m kit ( gk_buf_view . m topk_val_d 0 * n k ) vals )
}

// Does the CPU take rows of layer L's matrix k in an evaluation of `count`
// positions? In a reply's step, and in a verification. Not in a prompt's
// chunk, however short: the layer's other chunks read all the rows, and those
// left out would have to follow.
@ __lm_ws_shares LlmImpl m i L i k i count → b {
    ? & & > . . m ws cpu 0 <= count WC_POS < . m lm_L1 0 {} { ^ F }
    : i u ( __lm_ws_unit m L k )
    ^ & >= u 0 == 8 . ( vec_at [WsUnit] . . m ws units u ) gt
}

// y ← W · x for it: the CPU's rows and the device's at the same time, then
// both in y.
@ __lm_ws_mv inout LlmImpl m inout ( Vec GkLaunch ) p i L i k LmW w GkBuf x GkBuf y i rows i cols i count → b {
    : GpuKit kit . m kit
    : i u ( __lm_ws_unit m L k )
    : i g ( ws_gpu_rows . m ws u )
    : GkBuf xt ( mem_dup ( vec_at [GkBuf] . . m ws dev 0 ) )
    : GkBuf y1 ( mem_dup ( vec_at [GkBuf] . . m ws dev 1 ) )
    : GkBuf y2 ( mem_dup ( vec_at [GkBuf] . . m ws dev 2 ) )
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `x` x ) ( gk_call_dev c `xt` xt ) ( gk_call_i64 c `cols` cols ) ( gk_call_i64 c `count` count )
    : ~ b ok ( _lk_rec kit c `nl_ws_columns` `if (gid < cols * 16) { long long q = gid % 16; ST(xt, gid, q < count ? LD(x, q * cols + gid / 16) : 0.0f); }` ( gk_grid * cols WC_POS 256 ) 256 p )
    ( __lm_ws_turn m p u WS_ASK )
    ( __lm_ws_turn m p u + WS_PART WS_USE )
    = ok & ok ( __lm_mv m w 0 x 0 y1 g cols count p )
    ( __lm_ws_turn m p u + WS_PART WS_DONE )
    ( __lm_ws_turn m p u WS_GET )
    : ~ GkCall j ( gk_call_new )
    ( gk_call_dev_in j `a` y1 ) ( gk_call_dev_in j `b` y2 ) ( gk_call_dev j `y` y )
    ( gk_call_i64 j `g` g ) ( gk_call_i64 j `rows` rows ) ( gk_call_i64 j `count` count )
    ^ & ok ( _lk_rec kit j `nl_ws_join` `if (gid < rows * count) { long long r = gid % rows; long long q = gid / rows; ST(y, gid, r < g ? LD(a, q * g + r) : LD(b, (r - g) * 16 + q)); }` ( gk_grid * rows count 256 ) 256 p )
}

// y ← W · x, W layer L's matrix k: from the stream, shared with the CPU or
// not, or from the device.
@ __lm_ws_mul inout LlmImpl m inout ( Vec GkLaunch ) p i L i k LmW w GkBuf x GkBuf y i rows i cols i count → b {
    ? ( __lm_ws_shares m L k count ) { ^ ( __lm_ws_mv m p L k w x y rows cols count ) } {}
    ( __lm_ws_mark m p L k F )
    : b ok ( __lm_mv m w 0 x 0 y rows cols count p )
    ( __lm_ws_mark m p L k T )
    ^ ok
}

// Host's turns of a recorded plan: the layer input `k` a drafter reads goes to
// it.
: i LM_TAP_CUT 2199023255552

@ __lm_tap_mark inout LlmImpl m ( Vec GkLaunch ) p i L i count → v {
    : ~ i k 0
    ~ < k ( vec_len [i] . m tap_at ) {
        ? == ( vec_at [i] . m tap_at k ) L {
            ( vec_push [i] . m pl_cut ( vec_len [GkLaunch] p ) )
            ( vec_push [i] . m pl_cdev - 0 + LM_TAP_CUT k )
            ( vec_push [GkBuf] . m pl_csrc ( gk_buf_view . m xd 0 * count . m n_embd ) )
            ( vec_push [GkBuf] . m pl_cdst ( gk_buf_none GK_F32 ) )
        } {}
        = k + k 1
    }
}

// (positions before tap_from, or past the room there is, are nobody's)
@ __lm_tap_take LlmImpl m i k GkBuf src → b {
    : i ne . m n_embd
    : i a ? > . m tap_from . m cur_pos - . m tap_from . m cur_pos 0
    : i at - + . m cur_pos a . m tap_lo
    : GkBuf to ( vec_at [GkBuf] . m tap_to k )
    ? | | >= a . m cur_n < at 0 > * + at - . m cur_n a ne ( gk_buf_len to ) { ^ T } {}
    ^ ( gk_dbuf_copy . m kit ( gk_buf_view to * at ne * - . m cur_n a ne ) ( gk_buf_view src * a ne * - . m cur_n a ne ) )
}

// A prompt's pass over `count` positions from pos0: of their hidden states a
// drafter wants the last `win`. The first of them (-1: no drafter).
@ __lm_tap_range Llm h i count i pos0 → i {
    : ~ i from -1
    ( locked_update [LlmImpl] . h l \ inout LlmImpl m → v {
        ? > ( vec_len [GkBuf] . m tap_to ) 0 {
            : i win / ( gk_buf_len ( vec_at [GkBuf] . m tap_to 0 ) ) . m n_embd
            = from ? > count win - + pos0 count win pos0
            = . m tap_from from
            = . m tap_lo from
            = . m tap_hold T
        } {}
    } )
    ^ from
}

// The model at `path` into the engine `m`.
@ __llm_load inout LlmImpl m s path s weights i want_ctx b plain → !v String {
    ( __lm_lp_start )
    // a Hugging Face checkpoint directory: its metadata as a GGUF, its
    // shards as the tensor source (hfmodel.nu)
    : b hfdir ( hf_is_checkpoint path )
    : ~ Gguf gg ( gguf_empty )
    : ~ ? StSet hfst @ ?StSet { F }
    ? hfdir {
        ?? ( hf_open path ) {
            T hm → {
                = gg . hm meta
                = hfst @ ?StSet { T . hm st }
            }
            F e → { ^ @ !v String { F e } }
        }
    } {
        ?? ( nl_gguf_open path ) {
            T g0 → { = gg g0 }
            F e → { ^ @ !v String { F e } }
        }
    }
    ( __lm_lp `gguf_open` )
    : s arch ( gguf_kv_str_or gg `general.architecture` `` )
    : b is_gemma3 != 0 ( nurl_str_eq arch `gemma3` )
    : b is_phi3 != 0 ( nurl_str_eq arch `phi3` )
    : b is_llada2 != 0 ( nurl_str_eq arch `llada2` )
    : b is_qwen3 != 0 ( nurl_str_eq arch `qwen3` )
    // (qwen35moe is the qwen35 hybrid with a MoE block for its FFN: every
    // qwen35 path takes it, and the MoE one besides)
    : b is_q35m != 0 ( nurl_str_eq arch `qwen35moe` )
    : b is_q35 | != 0 ( nurl_str_eq arch `qwen35` ) is_q35m
    : b is_glm != 0 ( nurl_str_eq arch `glm-dsa` )
    : b is_gemma4 != 0 ( nurl_str_eq arch `gemma4` )
    : b is_q4 != 0 ( nurl_str_eq arch `qwen4exp` )
    : b is_nc != 0 ( nurl_str_eq arch `nemochonk` )
    : b is_muse != 0 ( nurl_str_eq arch `muse-glimmer` )
    : b is_dory != 0 ( nurl_str_eq arch `dory2` )
    ? | is_dory | is_muse | | | | | | | | | | is_nc != 0 ( nurl_str_eq arch `llama` ) != 0 ( nurl_str_eq arch `qwen2` )
    is_qwen3 is_gemma3 is_phi3 is_llada2 is_q35 is_glm is_gemma4 is_q4 {} {
        // `arch` BORROWS the Gguf's kv string, so the message has to be
        // built while the file is still open — closing first left this
        // printing freed bytes.
        : String msg ( string_from `nurllama: unsupported architecture '` )
        ( string_push_str msg arch )
        ( string_push_str msg `' (supported: llama, qwen2, qwen3, qwen35, qwen35moe, qwen4exp, gemma3, gemma4, phi3, llada2, glm-dsa, nemochonk, muse-glimmer, dory2)` )
        ^ @ !v String { F msg }
    }

    = . m alloc_failed F
    = . m prof_on F
    = . m prof_attn_ns 0
    = . m prof_moe_ns 0
    = . m prof_shexp_ns 0
    = . m prof_dense_ns 0
    = . m prof_out_ns 0
    ?? ( env_get `NURLLAMA_PROF` ) { T v → { = . m prof_on T } F → {} }
    = . m st @ ?StSet { F }
    = . m st_embd -1
    = . m st_norm_add1 F
    = . m n_embd ( __lm_kv_i gg arch `embedding_length` 0 )
    = . m n_layer ( __lm_kv_i gg arch `block_count` 0 )
    = . m n_head ( __lm_kv_i gg arch `attention.head_count` 0 )
    = . m n_kv ( __lm_kv_i gg arch `attention.head_count_kv` ( __lm_kv_i gg arch `attention.head_count` 0 ) )
    = . m n_ff ( __lm_kv_i gg arch `feed_forward_length` 0 )
    = . m eps ( __lm_kv_f gg arch `attention.layer_norm_rms_epsilon` 0.00001 )
    = . m rope_base ( __lm_kv_f gg arch `rope.freq_base` 10000.0 )
    // (muse-glimmer's post-norms have an eps of their own, which the file
    // does not state)
    = . m muse is_muse
    = . m post_eps ? is_muse 0.00000001 . m eps
    = . m logit_scale ( __lm_kv_f gg arch `logit_scale` 1.0 )
    // (nemochonk's widths are listed a layer: 0 where it has no dense FFN)
    ? is_nc {
        : ~ i Lf 0
        ~ < Lf . m n_layer {
            : i w0 ( __lm_kv_at gg arch `feed_forward_length` Lf 0 )
            : i w1 ( __lm_kv_at gg arch `expert_feed_forward_length` Lf 0 )
            ? > w0 . m n_ff { = . m n_ff w0 } {}
            ? > w1 . m n_ff { = . m n_ff w1 } {}
            = Lf + Lf 1
        }
    } {}
    // (qwen4exp and qwen35moe have no dense FFN: the scratch their shared
    // expert runs in is that wide)
    ? | is_q4 is_q35m {
        : i shf0 ( __lm_kv_i gg arch `expert_shared_feed_forward_length` 0 )
        ? < . m n_ff shf0 { = . m n_ff shf0 } {}
    } {}
    ? | | | < . m n_embd 1 < . m n_layer 1 < . m n_head 1 < . m n_ff 1 {
        ^ ( __lm_err `nurllama: model is missing llama.* hyperparameters` )
    } {}
    // head_dim is NOT n_embd/n_head in general: gemma3 states it explicitly
    // (key_length), and for gemma3-270m it is 256 against an n_embd/n_head of
    // 160. Everything downstream therefore sizes attention off q_dim = nh*hd,
    // and `wo` maps q_dim → n_embd.
    = . m head_dim ( __lm_kv_i gg arch `attention.key_length` / . m n_embd . m n_head )
    = . m q_dim * . m n_head . m head_dim
    = . m rope_dim ( __lm_kv_i gg arch `rope.dimension_count` . m head_dim )
    // Rotary layout is architecture-defined: llama rotates adjacent pairs
    // (NORM), qwen2, qwen3, gemma and llada2 rotate the two halves of the
    // span (NEOX). llada2's rotation is PARTIAL on top: rope.dimension_count
    // (64) covers only half of head_dim (128), the rest passes through —
    // the rope kernel already takes rope_dim separately.
    = . m rope_style ? | | | | | | | != 0 ( nurl_str_eq arch `qwen2` ) is_qwen3 is_gemma3 is_phi3 is_llada2 is_q35 is_gemma4 is_q4 1 0
    // (qwen35, qwen4exp: M-RoPE's sections — the same rotation as NEOX for
    // text, but an image's tokens turn by their row and column)
    ? | is_q35 is_q4 {
        : String sk ( __lm_key arch `rope.dimension_sections` )
        : i ski ( gguf_find_kv gg ( string_data sk ) )
        ? >= ski 0 {
            ?? ( gguf_kv_at gg ski ) {
                T a → {
                    ? >= ( vec_len [i] . a ai ) 3 {
                        ( vec_push [i] . m msec ( vec_at [i] . a ai 0 ) ) ( vec_push [i] . m msec ( vec_at [i] . a ai 1 ) ) ( vec_push [i] . m msec ( vec_at [i] . a ai 2 ) )
                    } {}
                }
                F → {}
            }
        } {}
    } {}

    // ── the qwen35 shape ────────────────────────────────────────────────
    // A hybrid: of every `full_attention_interval` layers, the last is full
    // attention and the others are Gated DeltaNet. The full layers rotate the
    // first rope.dimension_count dims of a 256-wide head (NEOX, a quarter of
    // it) and gate their output; the norms carry the `1 + w` already folded
    // in, as gemma's do. The file's last nextn_predict_layers blocks are the
    // multi-token-prediction head: plain decoding does not run them.
    = . m hybrid | | | is_q35 is_q4 is_nc is_dory
    ? | is_q35 is_q4 {
        = . m n_layer - . m n_layer ( __lm_kv_i gg arch `nextn_predict_layers` 0 )
        = . m full_every ( __lm_kv_i gg arch `full_attention_interval` 0 )
        = . m ssm_kconv ( __lm_kv_i gg arch `ssm.conv_kernel` 0 )
        = . m ssm_dk ( __lm_kv_i gg arch `ssm.state_size` 0 )
        = . m ssm_nk ( __lm_kv_i gg arch `ssm.group_count` 0 )
        = . m ssm_nv ( __lm_kv_i gg arch `ssm.time_step_rank` 0 )
        : i inner ( __lm_kv_i gg arch `ssm.inner_size` 0 )
        ? | | | | | < . m full_every 1 < . m ssm_kconv 2 < . m ssm_dk 1 < . m ssm_nk 1 < . m ssm_nv 1 < inner 1 {
            ^ ( __lm_err `nurllama: qwen35 model is missing its ssm.* hyperparameters` )
        } {}
        = . m ssm_dv / inner . m ssm_nv
        ? != 0 % . m ssm_nv . m ssm_nk {
            ^ ( __lm_err `nurllama: qwen35 model has a value head count that is not a multiple of its key head count` )
        } {}
        // (a file may list which layers are recurrent, as newer converters
        // write it: the layers run here are the full_every pattern's, so a
        // list that says otherwise is a model this does not run)
        : ~ i Lr 0
        ~ < Lr . m n_layer {
            : i rec ( __lm_kv_at gg arch `attention.recurrent_layers` Lr -1 )
            ? & >= rec 0 != == rec 0 == 0 % + Lr 1 . m full_every {
                ^ ( __lm_err `nurllama: qwen35 model's recurrent layers are not every layer but each full_attention_interval-th` )
            } {}
            = Lr + Lr 1
        }
    } {}

    // ── the llada2 shape ────────────────────────────────────────────────
    // A block-diffusion MoE: bidirectional attention (no causal mask —
    // the decode loop controls visibility by evaluating block windows),
    // per-head Q/K RMSNorm (the gemma3 machinery), fused QKV (the phi3
    // machinery), layer 0 dense, layers 1+ Mixture-of-Experts: a sigmoid
    // router with a selection-only bias and group-limited top-k picks 8
    // of 256 small SwiGLU experts, their weighted sum (normalised, then
    // scaled by expert_weights_scale) joins an always-on shared expert.
    = . m bidir is_llada2
    = . m mask_id ( gguf_kv_int_or gg `tokenizer.ggml.mask_token_id` -1 )
    = . m n_expert ( __lm_kv_i gg arch `expert_count` 0 )
    = . m n_expert_used ( __lm_kv_i gg arch `expert_used_count` 0 )
    = . m n_group ( __lm_kv_i gg arch `expert_group_count` 0 )
    = . m n_group_used ( __lm_kv_i gg arch `expert_group_used_count` 0 )
    = . m moe_ff ( __lm_kv_i gg arch `expert_feed_forward_length` 0 )
    // (nemochonk: listed a layer, one width for all that have experts)
    ? is_nc {
        : ~ i Le 0
        ~ < Le . m n_layer {
            : i w ( __lm_kv_at gg arch `expert_feed_forward_length` Le 0 )
            ? & & > w 0 > . m moe_ff 0 != w . m moe_ff { ^ ( __lm_err `nurllama: nemochonk model states two expert widths` ) } {}
            ? > w 0 { = . m moe_ff w } {}
            = Le + Le 1
        }
    } {}
    // The shared expert's width: stated outright (llada2), or the count of
    // shared experts side by side (llama.cpp's deepseek2 family: glm-dsa).
    = . m shexp_ff ( __lm_kv_i gg arch `expert_shared_feed_forward_length`
    * . m moe_ff ( __lm_kv_i gg arch `expert_shared_count` 1 ) )
    = . m route_scale ( __lm_kv_f gg arch `expert_weights_scale` 1.0 )
    = . m weights_norm ? != 0 ( __lm_kv_i gg arch `expert_weights_norm` 1 ) T F
    = . m first_dense ( __lm_kv_i gg arch `leading_dense_block_count` ? is_llada2 1 0 )
    ? & | | | is_llada2 is_glm is_q35m is_nc | | < . m n_expert 1 < . m n_expert_used 1 < . m moe_ff 1 {
        ^ ( __lm_err `nurllama: MoE model is missing its expert hyperparameters` )
    } {}
    // (the router's bounds — any number of experts, kernels.nu's
    // lk_moe_route: at most 32 a token, 64 groups)
    ? & > . m n_expert 0 | > . m n_expert_used 32 > . m n_group 64 {
        ^ ( __lm_err `nurllama: MoE model routes more than 32 experts a token, or has more than 64 expert groups` )
    } {}
    // qwen35moe's router, as llama.cpp's build_moe_ffn runs it for this
    // architecture whatever the file states: the softmax over every
    // expert's logit, the top n_expert_used, their weights renormalised
    // to sum to one, unscaled (gating, below)
    ? is_q35m {
        = . m route_scale 1.0
        = . m weights_norm T
        ? | < . m shexp_ff 1 > . m shexp_ff . m n_ff {
            ^ ( __lm_err `nurllama: qwen35moe model is missing its shared expert's width` )
        } {}
    } {}

    = . m moe_d . m n_embd
    = . m xp_np 3
    ? is_nc {
        : String why ( __lm_nc_params m gg )
        ? > ( string_len why ) 0 { ^ ( __lm_err ( string_data why ) ) } {}
    } {}
    ? is_dory {
        : String why ( __lm_do_params m gg ( __lm_env_int `NURLLAMA_LOOPS` 0 ) )
        ? > ( string_len why ) 0 { ^ ( __lm_err ( string_data why ) ) } {}
    } {}
    // (the file's last nextn_predict_layers blocks are GLM's
    // multi-token-prediction head, which plain decoding does not run)
    ? is_glm { = . m n_layer - . m n_layer ( __lm_kv_i gg arch `nextn_predict_layers` 0 ) } {}
    // which layers are recurrent (the hybrids' pattern), and which MoE ones
    // (the MTP block, a layer behind the last, attends, and is MoE where
    // the last one is)
    ? | is_nc is_dory {} {
        : ~ i Lk 0
        ~ <= Lk . m n_layer {
            : b past == Lk . m n_layer
            ( vec_push [i] . m l_lin ? & & . m hybrid ! past != 0 % + Lk 1 . m full_every 1 0 )
            : b mo & > . m n_expert 0 >= Lk . m first_dense
            ( vec_push [i] . m l_moe ? mo 1 0 )
            ? & mo ! past { = . m n_moe + . m n_moe 1 } {}
            = Lk + Lk 1
        }
    }

    // ── the glm-dsa shape (GLM-5.x) ─────────────────────────────────────
    // MLA attention in its absorbed form (see LlmImpl), the DSA lightning
    // indexer, the deepseek2 MoE above. The GGUF states the ABSORBED head:
    // key_length = kv_lora + rope (the cache row), head_count_kv = 1; the
    // per-head query/key width before absorption is key_length_mla, and its
    // rope part rope.dimension_count — rotated NORM-style (adjacent pairs:
    // GLM's interleaved rotary), with the scale of that width.
    = . m mla is_glm
    ? is_glm {
        = . m q_lora ( __lm_kv_i gg arch `attention.q_lora_rank` 0 )
        = . m kv_lora ( __lm_kv_i gg arch `attention.kv_lora_rank` 0 )
        : i kmla ( __lm_kv_i gg arch `attention.key_length_mla` 0 )
        = . m qk_nope - kmla . m rope_dim
        = . m v_mla ( __lm_kv_i gg arch `attention.value_length_mla` 0 )
        = . m idx_nh ( __lm_kv_i gg arch `attention.indexer.head_count` 0 )
        = . m idx_hd ( __lm_kv_i gg arch `attention.indexer.key_length` 0 )
        = . m idx_topk ( __lm_kv_i gg arch `attention.indexer.top_k` 0 )
        // The indexer's key LayerNorm is HF's nn.LayerNorm(eps=1e-6); the
        // GGUF does not state it.
        = . m idx_eps 0.000001
        ? | | | | | | | < . m q_lora 1 < . m kv_lora 1 < . m qk_nope 1 < . m v_mla 1 < . m idx_nh 1 < . m idx_hd . m rope_dim < . m idx_topk 1
        != . m head_dim + . m kv_lora . m rope_dim {
            ^ ( __lm_err `nurllama: glm-dsa model is missing its MLA / indexer hyperparameters (or they disagree)` )
        } {}
        ? != . m n_kv 1 {
            ^ ( __lm_err `nurllama: glm-dsa model states more than one KV head — MLA attends one shared latent` )
        } {}
    } {}

    // ── the qwen4exp shape (Qwen4) ──────────────────────────────────────
    // The qwen35 hybrid above (its DeltaNet hyperparameters, read there),
    // with hyper-connections, the QSA indexer on the full layers, the MoE
    // block on every layer and PLE on one (see LlmImpl). The rotary is the
    // interleaved M-RoPE, which for text (every section at the same
    // position) is the NEOX rotation of the first rope_dim dims.
    = . m q4 is_q4
    ? is_nc {} { = . m xw . m n_embd }
    ? is_q4 {
        = . m hc ( __lm_kv_i gg arch `hyper_connection.count` 0 )
        = . m hc_lr ( __lm_kv_i gg arch `hyper_connection.low_rank` 0 )
        = . m xw * . m hc . m n_embd
        = . m idx_nh ( __lm_kv_i gg arch `attention.indexer.head_count` 0 )
        = . m idx_hd ( __lm_kv_i gg arch `attention.indexer.key_length` 0 )
        = . m idx_topk ( __lm_kv_i gg arch `attention.indexer.top_k` 0 )
        // (one block size for the whole model: every nonzero ratio)
        = . m qkp 0
        : ~ i Lq 0
        ~ < Lq . m n_layer {
            : i r ( __lm_kv_at gg arch `attention.compress_ratios` Lq 0 )
            ? > r 0 {
                ? & > . m qkp 0 != r . m qkp { ^ ( __lm_err `nurllama: qwen4exp model states two QSA block sizes` ) } {}
                = . m qkp r
            } {}
            = Lq + Lq 1
        }
        ? | | | < . m hc 2 < . m hc_lr 1 < . m n_expert 1 < . m n_expert_used 1 {
            ^ ( __lm_err `nurllama: qwen4exp model is missing its hyper-connection or expert hyperparameters` )
        } {}
        ? & > . m qkp 0 | | | < . m idx_nh 1 < . m idx_hd . m rope_dim < . m idx_topk . m qkp != 0 % . m idx_topk . m qkp {
            ^ ( __lm_err `nurllama: qwen4exp model is missing its QSA indexer hyperparameters (or they disagree)` )
        } {}
        // PLE (one layer at most, as llama.cpp reads it)
        = . m ple_L ( __lm_kv_at gg arch `ple.layers` 0 -1 )
        ? >= . m ple_L 0 {
            : ~ PleHash hh ( ple_hash0 )
            = . hh ng ( __lm_kv_i gg arch `ple.ngram_size` 0 )
            = . hh hpg ( __lm_kv_i gg arch `ple.heads_per_ngram` 0 )
            = . m ple_ck ( __lm_kv_i gg arch `ple.conv_kernel` 0 )
            = . hh eos ( __lm_kv_i gg arch `ple.eos_token_id` -1 )
            = . m ple_hd ( __lm_kv_i gg arch `embedding_length_per_layer_input` 0 )
            = . m ple_tab ( gguf_find_tensor gg `per_layer_token_embd.weight` )
            : i nph ( ple_heads hh )
            : ~ i j 0
            ~ < j . hh ng { ( vec_push [i] . hh mul ( __lm_kv_at gg arch `ple.layer_multipliers` j 0 ) ) = j + j 1 }
            = j 0
            ~ < j nph {
                ( vec_push [i] . hh off ( __lm_kv_at gg arch `ple.head_offsets` j -1 ) )
                ( vec_push [i] . hh vs ( __lm_kv_at gg arch `ple.head_vocab_sizes` j 0 ) )
                = j + j 1
            }
            : ~ b pok & & & & & & < . hh ng 8 >= . hh ng 2 > . hh hpg 0 > . m ple_ck 1 > . m ple_hd 0 >= . m ple_tab 0 >= . hh eos 0
            = j 0
            ~ < j nph { ? | < ( vec_at [i] . hh off j ) 0 < ( vec_at [i] . hh vs j ) 1 { = pok F } {} = j + j 1 }
            // (the table holds every row a hash head can pick)
            ?? ( gguf_tensor_at gg . m ple_tab ) {
                T pt → {
                    ? != . pt d0 . m ple_hd { = pok F } {}
                    = j 0
                    ~ < j nph { ? > + ( vec_at [i] . hh off j ) ( vec_at [i] . hh vs j ) . pt d1 { = pok F } {} = j + j 1 }
                }
                F → { = pok F }
            }
            ? | ! pok >= . m ple_L . m n_layer { ^ ( __lm_err `nurllama: qwen4exp model's PLE hyperparameters are missing or out of range` ) } {}
            // (a row of zeros of the table's type decodes to a row: the type
            // has a size, a decoder, and a row is whole blocks of it)
            : i pgt . ( __lm_tensor gg . m ple_tab ) gtype
            : ( Vec u ) row0 ( vec_zeroed [u] ( __lm_row_bytes pgt . m ple_hd ) )
            : b dec ?? ( gguf_dequant_bytes pgt ( slice_from_vec [u] row0 ) ) { T fl → == ( vec_len [u] fl ) * . m ple_hd 4 F _ → F }
            ? dec {} { ^ ( __lm_err `nurllama: qwen4exp model's PLE table is of a type nurllama cannot decode` ) }
            = . m ple hh
        } {}
    } {}

    // ── the gemma shape ──────────────────────────────────────────────────
    // The embedding row is scaled by sqrt(n_embd) before the first block; the
    // FFN gate is GeGLU, not SwiGLU; Q and K are RMSNormed per head before the
    // rotation; each block norms its own output before the residual add; and
    // five of every six layers attend only within a sliding window, with their
    // own (smaller) RoPE base. Defaults below are the llama shape, so nothing
    // changes for llama/qwen2.
    //
    // NOT here: gemma's `1 + w` norm weights. The GGUF converter already folds
    // the +1 into the stored tensors (checked against the HF checkpoint: every
    // gemma norm weight in the GGUF is exactly the HF weight plus one), so
    // adding it in the kernel would count it twice.
    = . m ffn_gelu | is_gemma3 is_gemma4
    = . m embd_scale ? | is_gemma3 is_gemma4 ( sqrt # f . m n_embd ) 1.0
    // gemma states the query scale separately (query_pre_attn_scalar); for
    // gemma3 it equals head_dim, but reading it keeps the kernel honest.
    : i qpre ( __lm_kv_i gg arch `attention.query_pre_attn_scalar` . m head_dim )
    = . m attn_scale ? is_gemma3 / 1.0 ( sqrt # f qpre ) / 1.0 ( sqrt # f . m head_dim )
    // MLA scores with the scale of a head BEFORE absorption (key_length_mla),
    // not of the absorbed cache row
    ? is_glm { = . m attn_scale / 1.0 ( sqrt # f + . m qk_nope . m rope_dim ) } {}
    // gemma4 norms Q and K per head and scores them unscaled
    ? is_gemma4 { = . m attn_scale 1.0 } {}
    // The window is whatever the model states (phi3-mini-4k: 2047; gemma3: 512).
    = . m swa_window ( __lm_kv_i gg arch `attention.sliding_window` 0 )
    // How often a FULL-attention layer comes around. gemma3: every sixth.
    // phi3: never — every layer slides — which is period 0.
    = . m swa_period ? is_gemma3 6 0
    // gemma3's windowed layers rotate on a smaller base (10000 against a
    // global 1e6) and the key is absent from the file; every other
    // architecture uses one base for every layer.
    // (gemma4 states it: rope.freq_base_swa)
    = . m rope_base_swa ( __lm_kv_f gg arch `rope.freq_base_swa` ( __lm_kv_f gg arch `rope.local.freq_base`
    ? is_gemma3 10000.0 . m rope_base ) )
    // gemma2 / gemma4 soft-cap the final logits (cap · tanh(x / cap))
    = . m logit_cap ( __lm_kv_f gg arch `final_logit_softcapping` 0.0 )

    // ── the attention's shape, layer by layer (LlmImpl's l_* columns) ───
    // Which layers slide: gemma4 and muse-glimmer say so per layer
    // (sliding_window_pattern);
    // gemma3 / phi3 by the period above. gemma4's sliding layers also have
    // their own head width and rotary span (key_length_swa,
    // rope.dimension_count_swa) and KV head count (head_count_kv is an
    // array); key_length / rope.dimension_count are the global layers'.
    // Every other model: one shape for every layer.
    : i hd_swa ? is_gemma4 ( __lm_kv_i gg arch `attention.key_length_swa` . m head_dim ) . m head_dim
    : i rd_swa ? is_gemma4 ( __lm_kv_i gg arch `rope.dimension_count_swa` hd_swa ) . m rope_dim
    : ~ i kvmax 0
    : ~ i qmax 0
    : ~ i nkv_full -1
    : ~ i Ls 0
    ~ < Ls . m n_layer {
        : b full ? | is_gemma4 is_muse == 0 ( __lm_kv_at gg arch `attention.sliding_window_pattern` Ls 0 )
        ? == . m swa_window 0 T & > . m swa_period 0 == 0 % + Ls 1 . m swa_period
        : i hdl ? full . m head_dim hd_swa
        // (nemochonk lists 0 KV heads for a recurrent layer, which keeps none)
        // (dory2: none where a pass keeps no rows of its own)
        : i nkvl ? is_dory ? == ( vec_at [i] . m l_lin Ls ) 0 . m n_kv 0 ? is_nc . m n_kv ( __lm_kv_at gg arch `attention.head_count_kv` Ls . m n_kv )
        ( vec_push [i] . m l_hd hdl )
        ( vec_push [i] . m l_nkv nkvl )
        // (muse-glimmer's full layers do not rotate: 0)
        ( vec_push [i] . m l_rd ? full ? is_muse 0 . m rope_dim rd_swa )
        ( vec_push [f] . m l_rbase ? full . m rope_base . m rope_base_swa )
        ( vec_push [i] . m l_window ? full 0 . m swa_window )
        ? > * nkvl hdl kvmax { = kvmax * nkvl hdl } {}
        ? > * . m n_head hdl qmax { = qmax * . m n_head hdl } {}
        ? & full < nkv_full 0 { = nkv_full nkvl } {}
        = Ls + Ls 1
    }
    // (an array head_count_kv reads as no scalar at all: the global value
    // is the global layers')
    ? & is_gemma4 >= nkv_full 0 { = . m n_kv nkv_full } {}
    ? > qmax . m q_dim { = . m q_dim qmax } {}
    ? < kvmax * . m n_kv . m head_dim { = kvmax * . m n_kv . m head_dim } {}
    ? & is_gemma4 | < . m n_kv 1 | < hd_swa 1 < . m head_dim 1 {
        ^ ( __lm_err `nurllama: gemma4 model is missing its attention hyperparameters` )
    } {}
    ? & is_gemma4 | > ( __lm_kv_i gg arch `embedding_length_per_layer_input` 0 ) 0 > ( __lm_kv_i gg arch `attention.shared_kv_layers` 0 ) 0 {
        ^ ( __lm_err `nurllama: this gemma4 model has per-layer embeddings or shared KV layers (the E2B / E4B shape), which nurllama does not run yet` )
    } {}
    // Context: the KV cache is preallocated, and a modern model advertises
    // a training context far larger than a session needs — Qwen2.5's 32 768
    // would claim 800 MB of device memory for a 0.5 B model whose weights
    // are 400 MB. Default to 4096 (or the model's own, whichever is
    // smaller); --ctx raises it up to the model's limit.
    : i model_ctx ( __lm_kv_i gg arch `context_length` 2048 )
    : i default_ctx ? < model_ctx 4096 model_ctx 4096
    : ~ i ctx want_ctx
    // want_ctx < 0: as large as the device holds — sized after the weights
    // are up, from the memory left (see the KV cache below)
    : b ctx_max < want_ctx 0
    ? ctx_max { = ctx model_ctx } {}
    ? < ctx 1 { = ctx default_ctx } {}
    ? > ctx model_ctx { = ctx model_ctx } {}
    = . m n_ctx ctx

    // tokenizer first (it copies out of gg)
    ( __lm_lp `kv+cfg` )
    : !Tok String tr ( tok_new gg )
    ?? tr {
        T t → { = . m tok t }
        F e → {
            ^ @ !v String { F e }
        }
    }
    = . m n_vocab ( tok_n_vocab . m tok )
    // what ends a generation: eos, and the model's end-of-turn and
    // end-of-message ids where it states them
    = . m eog ( vec_new [i] )
    ? >= ( tok_eos . m tok ) 0 { ( vec_push [i] . m eog ( tok_eos . m tok ) ) } {}
    : i eot ( gguf_kv_int_or gg `tokenizer.ggml.eot_token_id` -1 )
    : i eom ( gguf_kv_int_or gg `tokenizer.ggml.eom_token_id` -1 )
    ? & >= eot 0 != eot ( tok_eos . m tok ) { ( vec_push [i] . m eog eot ) } {}
    ? & & >= eom 0 != eom ( tok_eos . m tok ) != eom eot { ( vec_push [i] . m eog eom ) } {}
    ( __lm_eog_texts . m tok . m eog )

    // the device — the best GPU on the box, not merely the first one the
    // driver enumerates ($NURL_GPU_DEVICE overrides) — or the first of an
    // explicit --gpus list, resolved before anything opens: the default's
    // CPU fallback (a NURL_GPU_DEVICE naming no device) must not stand in
    // for the CUDA devices the list asks for
    ( __lm_lp `tok` )
    : ~ ( Vec i ) gords ( vec_new [i] )
    ?? ( __lm_gpu_list ) {
        T gl → { = gords gl }
        F e → { ^ @ !v String { F e } }
    }
    = . m kit ? == ( vec_len [i] gords ) 0 ( gk_open_best ) ( gk_open ( vec_at [i] gords 0 ) )
    // NURLLAMA_PROF=2: every kernel timed on the device, ranked at the end
    ( __lm_prof_kit . m kit )
    ( __lm_lp `gpu_open` )
    ? ( gk_ok . m kit ) {} {
        ^ ( __lm_err `nurllama: no compute device (set NURL_GPU=cpu for the host backend)` )
    }
    // launches queue behind each other; a download is what waits
    ( gk_async . m kit T )
    // The warp-per-row matvecs use warp shuffles — CUDA only. On the CPU
    // backend the portable kernels stay in charge.
    = . m warp != 0 ( nurl_str_eq ( gk_backend . m kit ) `cuda` )
    // (gk_open falls back to the CPU backend when a CUDA context will not
    // open: a device the list names is CUDA's or the load fails)
    ? & > ( vec_len [i] gords ) 0 ! . m warp {
        : String ge ( string_from `nurllama: CUDA device ` )
        ( string_push_int ge ( vec_at [i] gords 0 ) ) ( string_push_str ge ` of --gpus / NURLLAMA_GPUS does not open` )
        ^ @ !v String { F ge }
    } {}

    // The second weight source, when one was named. Opened AFTER the
    // architecture is known: whether the norm weights need the +1 fold depends
    // on it (gemma's GGUF has the fold baked in, the checkpoint does not).
    // A file or a directory of shards: the tensors of a GGUF model, or —
    // beside a checkpoint directory — more of its shards (an expert bank
    // kept in a directory of its own, as fiore-lab ships GLM-5.3's).
    ? > ( nurl_str_len weights ) 0 {
        ?? ( stset_open weights ) {
            T ws → {
                ?? hfst {
                    T hs → { = . m st @ ?StSet { T ( stset_join hs ws ) } }
                    F → { = . m st @ ?StSet { T ws } }
                }
            }
            F e → {
                ^ @ !v String { F e }
            }
        }
    } {
        = . m st hfst
    }
    ?? . m st {
        T ss → {
            = . m st_norm_add1 is_gemma3
            = . m st_embd ( stset_find ss `model.embed_tokens.weight` )
            ? < . m st_embd 0 {
                ^ ( __lm_err `nurllama: the safetensors source has no model.embed_tokens.weight` )
            } {}
        }
        F → {}
    }

    // Embeddings are NOT expanded: the model keeps its GGUF mapping
    // open and dequantises exactly the token's row (n_embd values) per
    // decode step. For a 32k-vocab Q4_K table that is ~150 MB of host
    // RAM and a second of startup saved, for a few microseconds a step.
    : ~ b ok T
    = . m embd_host ( vec_new [u] )
    = . m embd_idx ( gguf_find_tensor gg `token_embd.weight` )
    ? & < . m embd_idx 0 < . m st_embd 0 { = ok F } {}

    // the arena: every GGUF tensor the device takes, 256-byte aligned —
    // the token table stays on the host (unless the output projection is
    // tied to it), the MTP block's layer off when NURLLAMA_MTP=0
    : ~ i arena_mode 3
    ?? ( env_get `NURLLAMA_ARENA` ) { T av → { ?? ( string_to_int av ) { T an → { = arena_mode an } F _ → {} } } F → {} }
    = . m chunk_len ? == 0 & arena_mode 2 -1 0
    : b mtp_off | plain ( __lm_mtp_off )
    // tied: the output projection is the token table — neither source
    // carries one of its own (a checkpoint directory's GGUF holds metadata
    // alone: its lm_head, plain or an EXL3 trellis, is the safetensors')
    : ~ b tied < ( gguf_find_tensor gg `output.weight` ) 0
    ?? . m st {
        T ss → { ? | >= ( stset_find ss `lm_head.weight` ) 0 >= ( stset_find ss `lm_head.trellis` ) 0 { = tied F } {} }
        F → {}
    }
    ( __lm_df_find m gg mtp_off )
    // the devices, and across several each layer's (after the chunk mode:
    // every device's set starts with it)
    // (an MTP file's block is left off where the context takes the whole
    // device, below: nothing to plan for)
    ?? ( __lm_devplan m gg | mtp_off & | is_q4 is_nc ctx_max tied ? ctx_max ? < model_ctx 4096 model_ctx 4096 . m n_ctx & ctx_max > model_ctx 4096 gords ) {
        T _ → {}
        F e → { ^ @ !v String { F e } }
    }
    ? & . m warp ! ( __lm_has_st m ) { = . m la ( la_start . m kit gg ( __lm_ws_mems m ) * 4 ( ws_words . . m ws cap ) ) } {}
    ? & & & . m warp ! ( __lm_has_st m ) == . m n_expert 0 != 0 & arena_mode 1 {
        : String mpre ( __lm_tname . m n_layer `` )
        // (an arena a device: each takes its layers' tensors, the first
        // everything else, every other one its own RoPE factors)
        : i nd ? ( __lm_split m ) ( vec_len [LmDev] . m devs ) 1
        : ~ ( Vec i ) est ( vec_zeroed [i] nd )
        : ( Vec GgufTensor ) tts ( gguf_tensors gg )
        : ~ i ti2 0
        ~ < ti2 ( vec_len [GgufTensor] tts ) {
            : GgufTensor tt ( vec_at [GgufTensor] tts ti2 )
            : b skip | | & ! tied ( string_eq_raw . tt name `token_embd.weight` ) & mtp_off ( string_starts_with . tt name ( string_data mpre ) ) ( string_eq_raw . tt name `per_layer_token_embd.weight` )
            ? | | skip < . tt nbytes 0 ( __lm_ws_wants m ( __lm_ws_idx . tt name ) ) {} {
                : i rb ( __lm_block_bytes ( __lm_tt_bytes m gg tt ) )
                : i tl ( __lm_tensor_layer . tt name )
                : i td ? & >= tl 0 < tl . m n_layer ( __lm_ldev m tl ) 0
                ( vec_set [i] est td + ( vec_at [i] est td ) rb )
                ? & > nd 1 ( string_eq_raw . tt name `rope_freqs.weight` ) {
                    : ~ i od 1
                    ~ < od nd { ( vec_set [i] est od + ( vec_at [i] est od ) rb ) = od + od 1 }
                } {}
            }
            = ti2 + ti2 1
        }
        : ~ i ad 0
        ~ < ad nd {
            ( __lm_dev_use m ad )
            : i e ( vec_at [i] est ad )
            = . m arena ( gk_dbuf_new . m kit / e 4 GK_F32 )
            ? ( gk_buf_ok . m arena ) { = . m arena_len e = . m arena_off 0 } {}
            = ad + ad 1
        }
        ( __lm_dev_use m 0 )
    } {}

    // weights
    // (qwen4exp has no output norm: its output mixer is)
    ? . m q4 {
        = . m hco_norm ( __lm_upload_f m gg `output_hc_norm.weight` )
        = . m hco_down @ LmW { ( __lm_upload m gg `output_hc_down.weight` ) 0 }
        = . m hco_up @ LmW { ( __lm_upload m gg `output_hc_up.weight` ) 0 }
        = ok & & & ok ( gk_buf_ok . m hco_norm ) ( __lm_w_ok . m hco_down ) ( __lm_w_ok . m hco_up )
    } {
        = . m out_norm ( __lm_upload_f m gg `output_norm.weight` )
        ? ( gk_buf_ok . m out_norm ) {} { = ok F }
        ? . . m nc on {
            = . . m nc hco ( __lm_upload_f m gg `hc_head_read.weight` )
            ? ( gk_buf_ok . . m nc hco ) {} { = ok F }
        } {}
    }
    = . m w_output @ LmW { ( __lm_upload_pk m gg `output.weight` ) 0 }
    ? ( __lm_w_ok . m w_output ) {} {
        // tied embeddings: reuse token_embd as the output projection — of a
        // model that has none of its own, not of one whose own did not load
        : b own | >= ( gguf_find_tensor gg `output.weight` ) 0 ?? . m st { T ss → ( _lm_st_supplies m ss `output.weight` ) F → F }
        ? own {} { = . m w_output @ LmW { ( __lm_upload m gg `token_embd.weight` ) 0 } }
        ? ( __lm_w_ok . m w_output ) {} { = ok F }
    }
    // RoPE frequency factors (rope_freqs.weight, rope.dimension_count / 2
    // of them): llama3's long-context scaling on every layer, gemma4's
    // proportional RoPE on its global layers only
    // (across a split every device has its own copy)
    = . m rff ( __lm_upload_f m gg `rope_freqs.weight` )
    : b has_rff ( gk_buf_ok . m rff )
    ? . . m lo on { = ok & ok ( __lm_do_load m gg ) } {}
    // (dory2's layers are all up)
    : ~ i L ? . . m lo on . m n_layer 0
    ~ & ok < L . m n_layer {
        // (a layer's weights on its own device)
        ( __lm_dev_use m ( __lm_ldev m L ) )
        ? & has_rff ! ( gk_buf_ok . m rff ) { = . m rff ( __lm_upload_f m gg `rope_freqs.weight` ) } {}
        ? | . m q4 . . m nc on {
            ? ? . m q4 ( __lm_q4_layer m gg L ) ( __lm_nc_layer m gg L ) {} { = ok F }
            = L + L 1
            continue
        } {}
        ? ( __lm_putf ( __lm_upload_layer_f m gg L `attn_norm.weight` ) . m attn_norm ) {} { = ok F }
        ( vec_push [GkBuf] . m l_rff ? & is_gemma4 > ( __lm_l_i . m l_window L 0 ) 0 ( gk_buf_none GK_F32 ) . m rff )
        // gemma4: the layer's output scale, and its MoE block's norms —
        // the experts' input and output norms, the dense MLP's output norm
        // and the router's (none / 1.0 where a model has none)
        ( vec_push [f] . m l_oscale ( __lm_scalar_of m gg L `layer_output_scale.weight` 1.0 ) )
        ( vec_push [GkBuf] . m moe_pre_norm ( __lm_upload_opt m gg L `pre_ffw_norm_2.weight` ) )
        ( vec_push [GkBuf] . m moe_post_norm ( __lm_upload_opt m gg L `post_ffw_norm_2.weight` ) )
        ( vec_push [GkBuf] . m mlp_post_norm ( __lm_upload_opt m gg L `post_ffw_norm_1.weight` ) )
        ( vec_push [GkBuf] . m router_norm ( __lm_router_norm m gg L ) )
        ? . m hybrid {
            ? ( __lm_q35_layer m gg L ) {} { = ok F }
            = L + L 1
            continue
        } {}
        ? . m mla {
            ? ( __lm_mla_layer m gg L ) {} { = ok F }
        } {
            // phi3 ships Q, K and V as ONE tensor (`attn_qkv`, rows q|k|v) and the
            // FFN gate and up as one (`ffn_up`, rows gate|up). Nothing needs to be
            // split: a weight is a buffer plus where it starts, so the parts are
            // row RANGES inside the uploaded tensor. The row stride comes from the
            // quantisation type, and every split lands on a block boundary because
            // a row is a whole number of blocks.
            : String qkvn ( __lm_tname L `attn_qkv.weight` )
            : i qkv_rows ( __lm_tensor_rows gg ( string_data qkvn ) )
            ? >= qkv_rows 0 {
                : LkW base ( __lm_upload m gg ( string_data qkvn ) )
                ? ( lk_w_ok base ) {
                    : i rb ( __lm_row_bytes . base gt . m n_embd )
                    : i kvd * . m n_kv . m head_dim
                    ( vec_push [LmW] . m wq @ LmW { ( mem_dup base ) 0 } )
                    ( vec_push [LmW] . m wk @ LmW { ( mem_dup base ) * . m q_dim rb } )
                    ( vec_push [LmW] . m wv @ LmW { base * + . m q_dim kvd rb } )
                } { = ok F }
            } {
                ? ( __lm_put ( __lm_upload_layer m gg L `attn_q.weight` ) . m wq ) {} { = ok F }
                ? ( __lm_put ( __lm_upload_layer m gg L `attn_k.weight` ) . m wk ) {} { = ok F }
                // (gemma4's global layers have none: the value is the key)
                ? ( __lm_put ( __lm_upload_layer m gg L `attn_v.weight` ) . m wv ) {} {
                    ? is_gemma4 { ( vec_push [LmW] . m wv ( __lm_w_none ) ) } { = ok F }
                }
            }
            ? ( __lm_put ( __lm_upload_layer m gg L `attn_output.weight` ) . m wo ) {} { = ok F }
            ? is_muse { ? ( __lm_put ( __lm_upload_layer m gg L `attn_gate.weight` ) . m w_agate ) {} { = ok F } } {}
            // qwen2 carries Q/K/V biases; llama does not. Absent = none = skip.
            ( vec_push [GkBuf] . m bq ( __lm_upload_opt m gg L `attn_q.bias` ) )
            ( vec_push [GkBuf] . m bk ( __lm_upload_opt m gg L `attn_k.bias` ) )
            ( vec_push [GkBuf] . m bv ( __lm_upload_opt m gg L `attn_v.bias` ) )
            // gemma3: per-head Q/K norms (applied before RoPE) and the post-block
            // norms it puts on the attention and FFN outputs before each residual
            // add. Absent on llama/qwen2 → none → skipped in the forward pass.
            ( vec_push [GkBuf] . m q_norm ( __lm_upload_opt m gg L `attn_q_norm.weight` ) )
            ( vec_push [GkBuf] . m k_norm ( __lm_upload_opt m gg L `attn_k_norm.weight` ) )
            ( vec_push [GkBuf] . m post_attn_norm ( __lm_upload_opt m gg L `post_attention_norm.weight` ) )
            ( vec_push [GkBuf] . m post_ffn_norm ( __lm_upload_opt m gg L `post_ffw_norm.weight` ) )
        }
        ? ( __lm_putf ( __lm_upload_layer_f m gg L `ffn_norm.weight` ) . m ffn_norm ) {} { = ok F }
        // Mixture-of-Experts layers: every layer from leading_dense_block_count
        // on, in a model that has experts at all (llada2, glm-dsa)
        : b moe_layer ( __lm_is_moe m L )
        ? moe_layer {
            // MoE layer: no dense FFN tensors — placeholders keep the
            // per-layer vectors index-aligned. gemma4's has one: a dense
            // GeGLU MLP beside the experts, in place of a shared expert.
            ? is_gemma4 {
                ? ( __lm_put ( __lm_upload_layer m gg L `ffn_down.weight` ) . m w_down ) {} { = ok F }
                ? ( __lm_put ( __lm_upload_layer m gg L `ffn_gate.weight` ) . m w_gate ) {} { = ok F }
                ? ( __lm_put ( __lm_upload_layer m gg L `ffn_up.weight` ) . m w_up ) {} { = ok F }
                ? & & & ( gk_buf_ok ( vec_at [GkBuf] . m router_norm L ) ) ( gk_buf_ok ( vec_at [GkBuf] . m moe_pre_norm L ) )
                ( gk_buf_ok ( vec_at [GkBuf] . m moe_post_norm L ) ) ( gk_buf_ok ( vec_at [GkBuf] . m mlp_post_norm L ) ) {} { = ok F }
            } {
                ( vec_push [LmW] . m w_down ( __lm_w_none ) )
                ( vec_push [LmW] . m w_gate ( __lm_w_none ) )
                ( vec_push [LmW] . m w_up ( __lm_w_none ) )
            }
            ? ( __lm_put ( __lm_upload_layer m gg L `ffn_gate_inp.weight` ) . m gate_inp ) {} { = ok F }
            // the routed experts go up last (__lm_experts): whole when they
            // fit beside everything else, else through the expert cache
            ( vec_push [LmW] . m gate_exps ( __lm_w_none ) )
            ( vec_push [LmW] . m up_exps ( __lm_w_none ) )
            ( vec_push [LmW] . m down_exps ( __lm_w_none ) )
            ? is_gemma4 {
                ( vec_push [LmW] . m gate_shexp ( __lm_w_none ) )
                ( vec_push [LmW] . m up_shexp ( __lm_w_none ) )
                ( vec_push [LmW] . m down_shexp ( __lm_w_none ) )
            } {
                ? ( __lm_put ( __lm_upload_layer m gg L `ffn_gate_shexp.weight` ) . m gate_shexp ) {} { = ok F }
                ? ( __lm_put ( __lm_upload_layer m gg L `ffn_up_shexp.weight` ) . m up_shexp ) {} { = ok F }
                ? ( __lm_put ( __lm_upload_layer m gg L `ffn_down_shexp.weight` ) . m down_shexp ) {} { = ok F }
            }
            ( __lm_exp_scales m gg L )
            // the router bias is HOST data here; it goes up whole below for
            // the on-device router, and the host router reads it from here
            // (gemma4's softmax router has none: zeros)
            : String bn ( __lm_tname L `exp_probs_b.bias` )
            : b has_bias ( __lm_has m gg ( string_data bn ) )
            ? is_gemma4 {
                : ~ i e0 0
                ~ < e0 . m n_expert {
                    ( vec_push [f] . m exp_bias 0.0 )
                    = e0 + e0 1
                }
            } ? has_bias {
                ?? ( __lm_f32_of m gg ( string_data bn ) ) {
                    T raw → {
                        : ~ i e 0
                        ~ < e . m n_expert {
                            ?? ( bytes_read_u32_le raw * e 4 ) {
                                T bits → { ( vec_push [f] . m exp_bias # f ( bits_to_f32 # i bits ) ) }
                                F → { = ok F }
                            }
                            = e + e 1
                        }
                    }
                    F → {
                        = ok F
                    }
                }
            } { = ok F }
        } {
            ? ( __lm_put ( __lm_upload_layer m gg L `ffn_down.weight` ) . m w_down ) {} { = ok F }
            // Fused FFN gate+up (phi3): one tensor of 2*n_ff rows, gate first.
            : String upn ( __lm_tname L `ffn_up.weight` )
            : i up_rows ( __lm_tensor_rows gg ( string_data upn ) )
            ? & > . m n_ff 0 == up_rows * 2 . m n_ff {
                : LkW ubase ( __lm_upload m gg ( string_data upn ) )
                ? ( lk_w_ok ubase ) {
                    : i urb ( __lm_row_bytes . ubase gt . m n_embd )
                    ( vec_push [LmW] . m w_gate @ LmW { ( mem_dup ubase ) 0 } )
                    ( vec_push [LmW] . m w_up @ LmW { ubase * . m n_ff urb } )
                } { = ok F }
            } {
                ? ( __lm_put ( __lm_upload_layer m gg L `ffn_gate.weight` ) . m w_gate ) {} { = ok F }
                ? ( __lm_put ( __lm_upload_layer m gg L `ffn_up.weight` ) . m w_up ) {} { = ok F }
            }
            // placeholders on the MoE side too
            ( vec_push [LmW] . m gate_inp ( __lm_w_none ) )
            ( vec_push [LmW] . m gate_exps ( __lm_w_none ) )
            ( vec_push [LmW] . m up_exps ( __lm_w_none ) )
            ( vec_push [LmW] . m down_exps ( __lm_w_none ) )
            ( vec_push [LmW] . m gate_shexp ( __lm_w_none ) )
            ( vec_push [LmW] . m up_shexp ( __lm_w_none ) )
            ( vec_push [LmW] . m down_shexp ( __lm_w_none ) )
            // a dense layer's row of the all-layers expert bias (bias_all)
            // and scales (escale_all)
            ? > . m n_expert 0 {
                : ~ i e 0
                ~ < e . m n_expert {
                    ( vec_push [f] . m exp_bias 0.0 )
                    ( vec_push [f] . m exp_scale 1.0 )
                    = e + e 1
                }
            } {}
        }
        = L + L 1
    }
    // (the output's device from here on — the MTP block's too)
    ( __lm_dev_use m 0 )
    // qwen35's multi-token-prediction block — the file's last layer, which
    // the main stack stops short of — as layer mtp_L, a draft model riding
    // on this one (CUDA; NURLLAMA_MTP=0 leaves it on disk). Missing tensors
    // just leave it off.
    // (its verification keeps per-position DeltaNet states: the CUDA
    // deltanet's, dk 128)
    ? & & & ok . m hybrid ! is_nc ( __lm_sin_ok m ) {
        : b want & ! mtp_off > ( __lm_kv_i gg arch `nextn_predict_layers` 0 ) 0
        ? want {
            = . m mtp_L . m n_layer
            : i ML . m mtp_L
            : b af0 . m alloc_failed
            : i db0 . m dev_bytes
            : ~ b mok ( __lm_putf ( __lm_upload_layer_f m gg ML `attn_norm.weight` ) . m attn_norm )
            = mok & mok ( __lm_q35_layer m gg ML )
            // (qwen35moe: its routed experts up whole, whatever the main
            // layers' do — the expert cache holds those alone — laid out
            // as theirs are: experts xp_rstride rows apart)
            ? & mok > . m n_expert 0 {
                : b mfz >= ( gguf_find_tensor gg ( string_data ( __lm_tname ML `ffn_gate_up_exps.weight` ) ) ) 0
                : b fz0 >= ( gguf_find_tensor gg ( string_data ( __lm_tname 0 `ffn_gate_up_exps.weight` ) ) ) 0
                = mok & == mfz fz0 ( __lm_xp_whole m gg ML mfz )
            } {}
            = . m mtp_eh ( __lm_upload_layer m gg ML `nextn.eh_proj.weight` )
            = . m mtp_enorm ( __lm_upload_layer_f m gg ML `nextn.enorm.weight` )
            = . m mtp_hnorm ( __lm_upload_layer_f m gg ML `nextn.hnorm.weight` )
            = . m mtp_shn ( __lm_upload_layer_f m gg ML `nextn.shared_head_norm.weight` )
            = mok & & & & mok ( __lm_w_ok . m mtp_eh ) ( gk_buf_ok . m mtp_enorm ) ( gk_buf_ok . m mtp_hnorm ) ( gk_buf_ok . m mtp_shn )
            // a block that did not load whole (missing tensors, or no room
            // on the device) is left off entirely: its allocations released,
            // the main model's allocation status as it was
            ? mok {} {
                = . m mtp_L -1
                ( __lm_drop_layers_from m ML )
                = . m mtp_eh @ LmW { ( lk_w_none ) 0 }
                = . m mtp_enorm ( gk_buf_none GK_F32 )
                = . m mtp_hnorm ( gk_buf_none GK_F32 )
                = . m mtp_shn ( gk_buf_none GK_F32 )
                = . m alloc_failed af0
                = . m dev_bytes db0
            }
        } {}
    } {}
    // The mapping stays open for the model's lifetime — the embedding
    // rows are dequantised straight out of it per step (see llm_eval), and
    // what its experts look like is asked of it from here on. The model's
    // last owner unmaps it.
    = . m gg ( Gguf_share gg )
    // qwen4exp's or nemochonk's MTP block, from the file given for it
    // (llm_set_mtp_file) or the model's own: on CUDA, where a verification can keep every
    // position's states. It goes in the room the model leaves at the context
    // asked for. In a context sized to the device (--ctx max) it would take
    // ~80k positions' room, the whole context, or push layers to a slower
    // device of a split, and either costs more than its drafts gain — but
    // for a model whose experts are streamed: the expert cache takes what
    // the context leaves, and gives the block a tenth of its slots.
    ? & & ok ( __lm_strm m ) ( __lm_sin_ok m ) {
        : String mtpf ( locked_get [String] g_lm_mtp_file )
        : ~ b mwant & ! mtp_off | > ( string_len mtpf ) 0 & ( llm_mtp_inside gg ) ! ( __lm_has_st m )
        ? & & mwant ctx_max ! ( __lm_xp_streamed m ) {
            = mwant F
            ? ( _lm_verbose ) { ( __lm_mtp_note ( string_data mtpf ) `left off: --ctx max gives the context its room (an explicit --ctx loads it)` ) } {}
        } {}
        // (what makes the context of streamed experts one that grows, below)
        : b grows & & & ctx_max . m warp ! ( __lm_kv32 m ) != 0 ( nurl_str_eq ( gk_backend . m kit ) `cuda` )
        ? & mwant ! ( __lm_drafts_pay m ( __lm_drafts_later m gg ( string_data mtpf ) ctx_max grows ) grows ) {
            = mwant F
            ( __lm_mtp_note ? > ( string_len mtpf ) 0 ( string_data mtpf ) `the model's own` `left off: less than half of the experts fit the device, and a draft's would cost more than it gains (--mtp FILE or --draft loads it all the same)` )
        } {}
        ? mwant { ( __lm_mtp_load m gg ( string_data mtpf ) ) } {}
    } {}
    // gemma4, qwen4exp and qwen35moe gate their experts by a softmax over
    // the router's logits (HF Qwen4ExpTextTopKRouter: softmax, top-k,
    // renormalised)
    = . m gating ? | | is_gemma4 is_q4 is_q35m 1 0
    ? ok {} {
        ? . m alloc_failed {
            ^ ( __lm_err `nurllama: out of device memory while loading the model — free GPU memory (close other GPU programs) or use a smaller quantisation` )
        } {}
        ^ ( __lm_err `nurllama: model is missing required llama tensors (or dequant failed)` )
    }

    ( __lm_lp `weights_upload` )
    = . m la ( la_none )
    // (what the arena did not hand out stays unused; later blocks are
    // their own)
    ? & > . m arena_len 0 ( _lm_verbose ) {
        : String am ( string_from `[nurllama] weights arena: ` )
        ( string_push_int am / . m arena_off 1048576 ) ( string_push_str am ` of ` ) ( string_push_int am / . m arena_len 1048576 ) ( string_push_str am ` MiB used` )
        ( nurl_eprintln ( string_data am ) )
    } {}
    = . m arena_len 0
    ? __lm_lprof {
        : String um ( string_from `[load]   copy=` )
        ( string_push_int um / __lm_up_ns 1000000 )
        ( string_push_str um `ms repack+free=` )
        ( string_push_int um / __lm_rp_ns 1000000 )
        ( string_push_str um `ms` )
        ( nurl_eprintln ( string_data um ) )
    } {}
    // KV cache + activation scratch (kvdim: the widest layer's KV row —
    // gemma4's differ layer to layer)
    : i kvdim kvmax
    = . m kv16 & . m warp ! ( __lm_kv32 m )
    // the rows' type: NURLLAMA_KV (f32, f16, q8, q4) or the caller's
    // (llm_set_kv_type), f16 by default; q8 and q4 need head dims of 128+
    = . m kvt g_lm_kvt
    ?? ( env_get `NURLLAMA_KV` ) {
        T kvv → {
            ? ( string_eq_raw kvv `f16` ) { = . m kvt 16 } {}
            ? ( string_eq_raw kvv `q8` ) { = . m kvt 8 } {}
            ? ( string_eq_raw kvv `q4` ) { = . m kvt 4 } {}
        }
        F → {}
    }
    // (and only for the head shapes lk_fattn reads compact: hd/32 dims a
    // lane, an even count of at least 4 dividing a 32-element group —
    // 128- and 256-wide heads; anything else keeps f16)
    ? & != . m kvt 16 ! ( __lm_kvq_shapes m ) { = . m kvt 16 } {}
    // the largest context the device holds: what is free once the weights
    // are up, less a reserve for the activations (a prefill chunk's, the
    // logits, the attention partials), over the cache's bytes a position
    // (the pool's idle blocks — the upload's repack temporaries — go back
    // to the driver first, or the free memory measured here is short by
    // them and the context by gigabytes' worth of positions)
    ? & ctx_max . m warp {
        ( gpu_staging_free )
        : ( Vec i ) xpl ( __lm_xp_layer_bytes . m gg . m n_layer )
        // (each device holds its own layers' rows: the context is what the
        // tightest one holds)
        : i ndc ? ( __lm_split m ) ( vec_len [LmDev] . m devs ) 1
        : ~ i fit 4611686018427387904
        : ~ i free0 0
        : ~ i per0 0
        : ~ i res0 0
        // (one device's MoE whose experts may go through the cache: the
        // cache's bytes for a token's experts in every MoE layer, and for
        // the fewest a token needs, n_expert_used)
        : ~ b xel F
        : ~ i xws 0
        : ~ i xhard 0
        // (each device's bytes a position, what it keeps besides, its free
        // memory, and its GPU)
        : ~ ( Vec i ) dpp ( vec_new [i] )
        : ~ ( Vec i ) dres ( vec_new [i] )
        : ~ ( Vec i ) dfree ( vec_new [i] )
        : ~ ( Vec i ) dphys ( vec_new [i] )
        : ~ i cd 0
        ~ < cd ndc {
            ( __lm_dev_use m cd )
            ( gk_pool_release . m kit )
            : ~ i nfull ? & == cd 0 >= . m mtp_L 0 1 0
            // (each attending layer's rows at its own width)
            : ~ i per_pos ? & == cd 0 >= . m mtp_L 0 * 2 ? . m kv16 ( lk_kv_row_bytes . m kvt kvdim ) * 4 kvdim 0
            // (qwen4exp's MTP block is a QSA layer: its indexer's rows too)
            ? & & == cd 0 >= . m mtp_L 0 ( __lm_picks m ) { = per_pos + per_pos ( __lm_pick_bytes m ) } {}
            : ~ i nlin 0
            : ~ i wins 0  // the sliding layers' rows, whatever the context
            : ~ i L2 0
            ~ < L2 . m n_layer {
                ? == ( __lm_ldev m L2 ) cd {
                    ? ! ( __lm_lin m L2 ) {
                        = nfull + nfull 1
                        : i kvd2 ( __lm_l_kvd m L2 )
                        : i rb2 * ? . m mla 1 2 ? . m kv16 ( lk_kv_row_bytes . m kvt kvd2 ) * 4 kvd2
                        : i rows2 ? . m kv16 ( __lm_kv_rows m L2 model_ctx ) model_ctx
                        ? < rows2 model_ctx { = wins + wins * rows2 rb2 } { = per_pos + per_pos rb2 }
                        // (qwen4exp's QSA layers: the indexer's raw key a
                        // position and pooled key a block of qkp)
                        ? ( __lm_picks m ) { = per_pos + per_pos ( __lm_pick_bytes m ) } {}
                    } { = nlin + nlin 1 }
                } {}
                = L2 + L2 1
            }
            // (what else grows with the context: f32 attention's score rows,
            // LM_CHUNK × n_head of them; MLA's index scores and selection,
            // LM_CHUNK each, and its indexer keys)
            ? . m kv16 {} { = per_pos + per_pos * * LM_CHUNK . m n_head 4 } {}
            // (M-RoPE's rotary positions, three floats a row)
            ? > ( vec_len [i] . m msec ) 0 { = per_pos + per_pos 12 } {}
            ? . m mla { = per_pos + per_pos + * * 2 LM_CHUNK 4 * * nfull . m idx_hd 4 } {}
            // (QSA's block scores and their selection scratch, LM_CHUNK
            // rows of a block's, and the f32 cache's selection mask, LM_CHUNK
            // rows of a position's — on every device, as __lm_dev_scratch
            // allocates them)
            // (a lightning indexer's scores are of one size whatever the
            // context: __lm_score_rows)
            ? ( __lm_picks m ) {
                ? . m q4 { = per_pos + per_pos / * * 2 LM_CHUNK 4 . m qkp } {}
                ? . m kv16 {} { = per_pos + per_pos * LM_CHUNK 4 }
            } {}
            // (+ the DeltaNet states and their snapshot, allocated below)
            : i ssm_cd ( __lm_ssm_cdim m )
            : i st_bytes ? . m hybrid * * + 8 ? ( __lm_drafts m ) * 4 LM_MTP_MAX 0 nlin + * - . m ssm_kconv 1 ssm_cd * * . m ssm_nv . m ssm_dk . m ssm_dv 0
            : i reserve + + + * 576 1048576 st_bytes wins ? == cd 0 + g_lm_reserve . m df_bytes 0
            // (a MoE's routed experts load after this — __lm_experts — and
            // whole they are this device's layers' expert stacks: what the
            // context may not take; a tenth of them more for __lm_experts'
            // own margin. Sized from the shape __lm_experts allocates from:
            // a checkpoint's experts go up as f32, EXL3's through the cache)
            : ~ i xpb 0
            ? > . m n_expert 0 {
                : i xslots ( __lm_env_int `NURLLAMA_EXPERT_SLOTS` 0 )
                : i xmib ( __lm_env_int `NURLLAMA_EXPERT_CACHE` 0 )
                : i xall * . m n_moe . m n_expert
                : ~ i xsrc XC_GGUF
                : ~ i xper 0
                : ~ b xcache F
                ?? ( __lm_xc_shape m ) {
                    T x → {
                        = xsrc . x src
                        = xper ( __lm_xc_per x )
                        ? & ! ( __lm_split m ) | | > xslots 0 > xmib 0 == xsrc XC_EXL3 {
                            // streamed through one device's cache (the one
                            // asked for; EXL3's, every expert where they
                            // fit): what __lm_experts allocates for it — its
                            // slots, no more than there are experts, and
                            // their staging buffer — not the bank
                            : i xn ? | > xslots 0 > xmib 0 ( __lm_xc_slots x xall * xmib 1048576 xslots ) xall
                            = xpb ( __lm_xc_bytes m x xn )
                            = xcache T
                        } {}
                        // (no cache size asked for, one device: what
                        // __lm_experts streams them through when they do
                        // not fit whole)
                        ? & & ! ( __lm_split m ) == xslots 0 == xmib 0 {
                            : i ws * . m n_expert_used . m n_moe
                            = xel T
                            = xws ( __lm_xc_bytes m x ? > ws xall xall ws )
                            = xhard ( __lm_xc_bytes m x . m n_expert_used )
                        } {}
                    }
                    F _ → {}
                }
                ? xcache {} {
                    : ~ i L3 0
                    ~ < L3 . m n_layer {
                        ? & == ( __lm_ldev m L3 ) cd ( __lm_is_moe m L3 ) {
                            = xpb + xpb ? == xsrc XC_GGUF ( vec_at [i] xpl L3 ) * . m n_expert xper
                        } {}
                        = L3 + L3 1
                    }
                    = xpb + xpb / xpb 10
                }
            } {}
            ( vec_push [i] dpp per_pos )
            ( vec_push [i] dres + reserve xpb )
            ( vec_push [i] dfree ( __lm_mem_free m ) )
            ( vec_push [i] dphys . ( gk_gpu . m kit ) dev )
            ? == cd 0 { = free0 ( __lm_mem_free m ) = per0 per_pos = res0 reserve } {}
            = cd + cd 1
        }
        // the context each GPU holds: devices on one GPU (--gpus 0,0) draw
        // on one free pool, so their rows and reserves add up against it
        = cd 0
        ~ < cd ndc {
            : i ph ( vec_at [i] dphys cd )
            : ~ b first T
            : ~ i pp 0
            : ~ i rs 0
            : ~ i fr 0
            : ~ i c2 0
            ~ < c2 ndc {
                ? == ( vec_at [i] dphys c2 ) ph {
                    ? < c2 cd { = first F } {}
                    = pp + pp ( vec_at [i] dpp c2 )
                    = rs + rs ( vec_at [i] dres c2 )
                    // (the latest reading: each device's pool release only adds)
                    = fr ( vec_at [i] dfree c2 )
                } {}
                = c2 + c2 1
            }
            ? first {
                : i fd ? > pp 0 / - fr rs pp . m n_ctx
                ? < fd fit { = fit fd } {}
            } {}
            = cd + cd 1
        }
        ( __lm_dev_use m 0 )
        // a MoE whose routed experts, whole, leave less than LM_CTX_MIN
        // positions: they go through the expert cache (__lm_experts), and
        // the cache is what gives — the context first, up to LM_XC_CTX, then
        // the cache what is left (not the other way round: the experts took
        // the memory and left the context its 256-position floor, too short
        // for a chat's system prompt)
        : i cmin ? < . m n_ctx LM_CTX_MIN . m n_ctx LM_CTX_MIN
        ? & & xel == ndc 1 < fit cmin {
            // (not the memory a cache lends: with experts in one, the tower
            // finds it there, or reads its images smaller)
            : i base - free0 - res0 ? g_lm_reserve_lent g_lm_reserve 0
            : i cws ( __lm_xc_ctx base per0 xws )
            : ~ i c ? < cws LM_XC_CTX cws LM_XC_CTX
            ? > c . m n_ctx { = c . m n_ctx } {}
            // (not room for a token's experts in every layer beside
            // LM_CTX_MIN: the fewest a token needs)
            ? < c cmin {
                : i chd ( __lm_xc_ctx base per0 xhard )
                = c ? < chd cmin chd cmin
            } {}
            ? < c cmin {
                : String em ( string_from `nurllama: the device does not hold this model's weights, a context of ` )
                ( string_push_int em cmin )
                ( string_push_str em ` positions and the fewest routed experts a token needs (` )
                ( string_push_int em / xhard 1048576 )
                ( string_push_str em ` MiB) — free device memory, use a smaller quantisation, or split it across devices (--gpus)` )
                ^ ( __lm_err ( string_data em ) )
            } {}
            ? ( _lm_verbose ) {
                : String xm ( string_from `[nurllama] the routed experts, whole, leave the context ` )
                ( string_push_int xm ? < fit 0 0 fit )
                ( string_push_str xm ` positions: the expert cache takes what is left beside ` )
                ( string_push_int xm c )
                ( nurl_eprintln ( string_data xm ) )
            } {}
            = fit c
            // a growing context (CUDA, f16 or quantised rows): the model's
            // whole window, its buffers holding the first LM_CTX_GROW0
            // positions (no more than `c`) now; past them the cache makes
            // room (__lm_ctx_ensure). The experts take the rest of the device.
            ? & != 0 ( nurl_str_eq ( gk_backend . m kit ) `cuda` ) . m kv16 {
                = . m ctx_grow T
                = . m ctx_cap ? < c LM_CTX_GROW0 c LM_CTX_GROW0
            } {}
        } {}
        = fit * / fit 256 256
        ? < fit 256 { = fit 256 } {}
        ? & ! . m ctx_grow < fit . m n_ctx { = . m n_ctx fit } {}
        : i per_pos per0
        : i reserve res0
        ? ( _lm_verbose ) {
            : String fm ( string_from `[nurllama] free ` )
            ( string_push_int fm / ( __lm_mem_free m ) 1048576 ) ( string_push_str fm ` MiB, reserve ` ) ( string_push_int fm / reserve 1048576 )
            ( string_push_str fm ` MiB, ` ) ( string_push_int fm per_pos ) ( string_push_str fm ` B a position` )
            ( nurl_eprintln ( string_data fm ) )
            : String cm ( string_from `[nurllama] context: ` )
            ( string_push_int cm . m n_ctx ) ( string_push_str cm ` positions (as large as the device holds)` )
            ( nurl_eprintln ( string_data cm ) )
        } {}
    } {}
    : i kvel ? . m kv16 / + * . m n_ctx ( lk_kv_row_bytes . m kvt kvdim ) 3 4 * . m n_ctx kvdim
    // (rows are moved as words: a row of a compact type that is none keeps
    // its layer whole)
    ? & & . m kv16 > . m swa_window 0 < ( __lm_kwin_of . m swa_window ) . m n_ctx {
        = . m kwin ( __lm_kwin_of . m swa_window )
        = L 0
        ~ < L . m n_layer {
            ( vec_push [i] . m kbase 0 )
            ? != 0 % ( lk_kv_row_bytes . m kvt ( __lm_l_kvd m L ) ) 4 { = . m kwin 0 } {}
            = L + L 1
        }
    } {}
    // qwen35: a KV cache only for the full-attention layers; a DeltaNet layer
    // keeps its conv inputs and its recurrent state instead (a few hundred
    // KB, whatever the context).
    : i ssm_cdim ( __lm_ssm_cdim m )
    = L 0
    ~ < L . m n_layer {
        ( __lm_dev_use m ( __lm_ldev m L ) )
        : b lin ( __lm_lin m L )
        // (a draft chain's are in one buffer: __lm_do_chain)
        ? | == ( __lm_l_i . m l_lin L 0 ) 2 & & lin . . m lo on >= L . . m lo main {
            ( vec_push [GkBuf] . m kcache ( gk_buf_none GK_F32 ) )
            ( vec_push [GkBuf] . m vcache ( gk_buf_none GK_F32 ) )
            ( vec_push [GkBuf] . m conv_state ( gk_buf_none GK_F32 ) )
            ( vec_push [GkBuf] . m rec_state ( gk_buf_none GK_F32 ) )
            ( vec_push [GkBuf] . m snap_conv ( gk_buf_none GK_F32 ) )
            ( vec_push [GkBuf] . m snap_rec ( gk_buf_none GK_F32 ) )
            ( vec_push [GkBuf] . m conv_slots ( gk_buf_none GK_F32 ) )
            ( vec_push [GkBuf] . m rec_slots ( gk_buf_none GK_F32 ) )
        } ? lin {
            ( vec_push [GkBuf] . m kcache ( gk_buf_none GK_F32 ) )
            ( vec_push [GkBuf] . m vcache ( gk_buf_none GK_F32 ) )
            ( vec_push [GkBuf] . m conv_state ( __lm_scratch m * - . m ssm_kconv 1 ssm_cdim ) )
            ( vec_push [GkBuf] . m rec_state ( __lm_scratch m * * . m ssm_nv . m ssm_dk . m ssm_dv ) )
            ( vec_push [GkBuf] . m snap_conv ( __lm_scratch m * - . m ssm_kconv 1 ssm_cdim ) )
            ( vec_push [GkBuf] . m snap_rec ( __lm_scratch m * * . m ssm_nv . m ssm_dk . m ssm_dv ) )
            ( vec_push [GkBuf] . m conv_slots ? ( __lm_drafts m ) ( __lm_scratch m * * LM_MTP_MAX - . m ssm_kconv 1 ssm_cdim ) ( gk_buf_none GK_F32 ) )
            ( vec_push [GkBuf] . m rec_slots ? ( __lm_drafts m ) ( __lm_scratch m * * * LM_MTP_MAX . m ssm_nv . m ssm_dk . m ssm_dv ) ( gk_buf_none GK_F32 ) )
        } {
            : i kvd ( __lm_l_kvd m L )
            : b slides ( __lm_slides m L )
            : i rowsL ? slides . m kwin . m n_ctx
            : i kvelL ? . m kv16 / + * rowsL ( lk_kv_row_bytes . m kvt kvd ) 3 4 * rowsL kvd
            : i kvpbL ? . m kv16 ( lk_kv_row_bytes . m kvt kvd ) * kvd 4
            ( vec_push [GkBuf] . m kcache ? | slides . m mla ( __lm_scratch m kvelL ) ( __lm_ctx_buf m kvelL kvpbL 0 0 ( vec_len [GkBuf] . m kcache ) ) )
            // MLA: the latent row is the key AND the value — one cache
            ? . m mla {
                ( vec_push [GkBuf] . m vcache ( gk_buf_none GK_F32 ) )
                : b full ( lk_w_ok . ( vec_at [LmW] . m idx_k L ) w )
                ( vec_push [GkBuf] . m idx_kcache ? full ( __lm_scratch m * . m n_ctx . m idx_hd ) ( gk_buf_none GK_F32 ) )
            } {
                ( vec_push [GkBuf] . m vcache ? slides ( __lm_scratch m kvelL ) ( __lm_ctx_buf m kvelL kvpbL 0 1 ( vec_len [GkBuf] . m vcache ) ) )
            }
            ? . m hybrid {
                ( vec_push [GkBuf] . m conv_state ( gk_buf_none GK_F32 ) )
                ( vec_push [GkBuf] . m rec_state ( gk_buf_none GK_F32 ) )
                ( vec_push [GkBuf] . m snap_conv ( gk_buf_none GK_F32 ) )
                ( vec_push [GkBuf] . m snap_rec ( gk_buf_none GK_F32 ) )
                ( vec_push [GkBuf] . m conv_slots ( gk_buf_none GK_F32 ) )
                ( vec_push [GkBuf] . m rec_slots ( gk_buf_none GK_F32 ) )
            } {}
        }
        // qwen4exp: a QSA layer's indexer keys — raw a position, pooled a
        // block — and the PLE layer's conv history and gathered rows
        // (nemochonk: the indexer's keys, one a position)
        ? . . m nc on {
            ( vec_push [GkBuf] . m qraw ? lin ( gk_buf_none GK_F32 ) ( __lm_ctx_buf m * . m n_ctx . m idx_hd * . m idx_hd 4 0 2 ( vec_len [GkBuf] . m qraw ) ) )
            ( vec_push [GkBuf] . m qpool ( gk_buf_none GK_F32 ) )
        } {}
        ? . m q4 {
            : b qsa & ! lin ( __lm_w_ok ( vec_at [LmW] . m qidx_q L ) )
            ( vec_push [GkBuf] . m qraw ? qsa ( __lm_scratch m * ( lk_qsa_ring . m qkp ) . m idx_hd ) ( gk_buf_none GK_F32 ) )
            ( vec_push [GkBuf] . m qsnap ? qsa ( __lm_scratch m * ( lk_qsa_ring . m qkp ) . m idx_hd ) ( gk_buf_none GK_F32 ) )
            ( vec_push [GkBuf] . m qpool ? qsa ( __lm_ctx_buf m * + / . m n_ctx . m qkp 1 . m idx_hd * . m idx_hd 4 . m qkp 3 ( vec_len [GkBuf] . m qpool ) ) ( gk_buf_none GK_F32 ) )
            ? == L . m ple_L {
                : i ph * * - . m ple_ck 1 . . m ple ng . m xw
                = . m ple_st ( __lm_scratch m ph )
                = . m ple_snap ( __lm_scratch m ph )
                // (a verification's history after each of its positions but
                // the last, as the DeltaNet layers' conv_slots)
                = . m ple_slots ? >= . m mtp_L 0 ( __lm_scratch m * LM_MTP_MAX ph ) ( gk_buf_none GK_F32 )
                // (their raw rows, where the device dequantises them)
                ?? ( gguf_tensor_at . m gg . m ple_tab ) {
                    T pt → {
                        ? & . m warp ( lk_embd_ok . pt gtype ) { = . m ple_raw ( __lm_scratch m + / * * LM_CHUNK ( ple_heads . m ple ) ( __lm_row_bytes . pt gtype . m ple_hd ) 4 1 ) } {}
                    }
                    F → {}
                }
                ? & ( gk_buf_ok . m ple_raw ) ! ( __lm_split m ) {
                    : i sb * 8 / + * * + LM_MTP_MAX 1 ( ple_heads . m ple ) ( __lm_ple_rb m ) 7 8
                    : GpuPinned mem ( gk_pinned . m kit sb )
                    : PleAsker rd ( ple_asker . m gg . m ple_tab ( __lm_ple_rb m ) )
                    ? . rd on { = . . m ple_step buf ( gk_pinned_buf . m kit mem 0 / sb 4 GK_F32 ) } {}
                    = . . m ple_step mem mem
                    = . m ple_ak rd
                } {}
                = . m ple_emb ( __lm_scratch m * * LM_CHUNK ( ple_heads . m ple ) . m ple_hd )
            } {}
        } {}
        = L + L 1
    }
    ( __lm_dev_use m 0 )
    // the MTP block's own KV cache, and its input / scratch rows
    ? >= . m mtp_L 0 {
        : i kvpb ? . m kv16 ( lk_kv_row_bytes . m kvt kvdim ) * kvdim 4
        ( vec_push [GkBuf] . m kcache ( __lm_ctx_buf m kvel kvpb 0 0 ( vec_len [GkBuf] . m kcache ) ) )
        ( vec_push [GkBuf] . m vcache ( __lm_ctx_buf m kvel kvpb 0 1 ( vec_len [GkBuf] . m vcache ) ) )
        ( vec_push [GkBuf] . m conv_state ( gk_buf_none GK_F32 ) )
        ( vec_push [GkBuf] . m rec_state ( gk_buf_none GK_F32 ) )
        ( vec_push [GkBuf] . m snap_conv ( gk_buf_none GK_F32 ) )
        ( vec_push [GkBuf] . m snap_rec ( gk_buf_none GK_F32 ) )
        ( vec_push [GkBuf] . m conv_slots ( gk_buf_none GK_F32 ) )
        ( vec_push [GkBuf] . m rec_slots ( gk_buf_none GK_F32 ) )
        // (the block's indexer keys; qwen4exp's h is a row of the hc
        // streams, and [enorm(e) | hnorm(h)] a stream's each)
        ? . . m nc on {
            ( vec_push [GkBuf] . m qraw ( __lm_ctx_buf m * . m n_ctx . m idx_hd * . m idx_hd 4 0 2 ( vec_len [GkBuf] . m qraw ) ) )
            ( vec_push [GkBuf] . m qpool ( gk_buf_none GK_F32 ) )
        } {}
        ? . m q4 {
            : b mqsa ( __lm_w_ok ( vec_at [LmW] . m qidx_q . m mtp_L ) )
            ( vec_push [GkBuf] . m qraw ? mqsa ( __lm_scratch m * ( lk_qsa_ring . m qkp ) . m idx_hd ) ( gk_buf_none GK_F32 ) )
            ( vec_push [GkBuf] . m qsnap ? mqsa ( __lm_scratch m * ( lk_qsa_ring . m qkp ) . m idx_hd ) ( gk_buf_none GK_F32 ) )
            ( vec_push [GkBuf] . m qpool ? mqsa ( __lm_ctx_buf m * + / . m n_ctx . m qkp 1 . m idx_hd * . m idx_hd 4 . m qkp 3 ( vec_len [GkBuf] . m qpool ) ) ( gk_buf_none GK_F32 ) )
        } {}
        : i hw ? . m q4 . m xw . m n_embd
        = . m hn ( __lm_scratch m * LM_CHUNK hw )
        = . m mtp_hin ( __lm_scratch m * LM_CHUNK hw )
        = . m mtp_hout ( __lm_scratch m hw )
        = . m mtp_hcat ( __lm_scratch m * * * LM_CHUNK 2 . m n_embd ? . m q4 . m hc 1 )
    } {}
    // every device's activation scratch, per-replay scalars and MoE tables
    // (__lm_dev_scratch), the first one last: it stays current
    : i nds ? ( __lm_split m ) ( vec_len [LmDev] . m devs ) 1
    : ~ i dsc - nds 1
    ~ >= dsc 0 {
        ( __lm_dev_use m dsc )
        ( __lm_dev_scratch m is_gemma4 hd_swa kvdim )
        = dsc - dsc 1
    }
    // the token table's raw rows for a chunk (CUDA, a GGUF table of a type
    // lk_embd_dequant reads)
    = . m embq_gt -1
    ? & . m warp >= . m embd_idx 0 {
        ?? ( gguf_tensor_at . m gg . m embd_idx ) {
            T et → {
                : i blk_ ( gguf_type_blck . et gtype )
                : i bsz_ ( gguf_type_size . et gtype )
                ? & & ( lk_embd_ok . et gtype ) > blk_ 0 == % . m n_embd blk_ 0 {
                    = . m embq_rb * / . m n_embd blk_ bsz_
                    = . m embq ( __lm_scratch m + / * LM_CHUNK . m embq_rb 4 1 )
                    = . m embq_gt . et gtype
                } {}
            }
            F → {}
        }
    } {}
    // (a speculative step verifies up to LM_MTP_MAX drafts + 1 at once)
    : i logit_rows ? . m bidir LM_CHUNK . m spec_rows
    = . m logitsd ( __lm_scratch m * logit_rows . m n_vocab )
    = . m logits_host ( gpu_host_alloc * * logit_rows . m n_vocab 4 )
    // (the device argmax buffers: every model's greedy decode uses them)
    = . m amid_d ( gk_buf_view_as ( __lm_scratch m * LM_CHUNK 2 ) 0 LM_CHUNK GK_I64 )
    = . m amprob_d ( __lm_scratch m LM_CHUNK )
    = . m amid_v ( vec_zeroed [i] LM_CHUNK )
    = . m amprob_h ( gpu_host_alloc * LM_CHUNK 4 )
    // (the device top-k buffers: a sampled step's candidates, mode 4)
    : i tkcap * . m spec_rows LM_TOPK_MAX
    = . m topk_id_d ( gk_buf_view_as ( __lm_scratch m * tkcap 2 ) 0 tkcap GK_I64 )
    = . m topk_val_d ( __lm_scratch m tkcap )
    = . m topk_id_v ( vec_zeroed [i] tkcap )
    = . m topk_val_h ( gpu_host_alloc * tkcap 4 )
    ? > . m n_expert 0 {
        ?? ( __lm_experts m ) {
            T _ → {}
            F e → { ^ @ !v String { F e } }
        }
    } {}
    ? . m alloc_failed {
        ^ ( __lm_err `nurllama: out of device memory while loading the model — free GPU memory (close other GPU programs) or use a smaller quantisation` )
    } {}
    // the weights are up — release the upload path's pinned staging, and
    // the pool's idle blocks (the interleaved q8_0 copies)
    ( gpu_staging_free )
    ( gk_pool_release . m kit )
    ( __lm_ws_open m )
    ( __lm_lp `scratch+bias` )
    ?? ( env_get `NURLLAMA_VERBOSE` ) {
        T v → {
            : String dmsg ( string_from `[nurllama] device: ` )
            ( string_push_str dmsg ( gpu_name ( gk_gpu . m kit ) ) )
            ( nurl_eprintln ( string_data dmsg ) )
            : String msg ( string_from `[nurllama] device memory: ` )
            ( string_push_int msg / . m dev_bytes 1048576 )
            ( string_push_str msg ` MiB (weights + KV cache + scratch)` )
            ( nurl_eprintln ( string_data msg ) )
        }
        F → {}
    }
    ^ @ !v String { T 0 }
}

// One device's activation scratch (sized for a whole prefill chunk; decode
// uses the first row of each), its per-replay scalars, the integer paths'
// quantised x and the batched MoE's tables — into the current device's set.
// n ones on the device.
@ __lm_ones inout LlmImpl m i n → GkBuf {
    : ~ ( Vec u ) ob ( vec_with_cap [u] * 4 n )
    : ~ i j 0
    ~ < j n {
        ( bytes_push_u32_le ob # u32 ( f32_to_bits # f32 1.0 ) )
        = j + j 1
    }
    ^ ( __lm_scratch_from m n ob )
}

@ __lm_dev_scratch inout LlmImpl m b is_gemma4 i hd_swa i kvdim → v {
    : i ssm_cdim ( __lm_ssm_cdim m )
    // (M-RoPE: every cache row's three rotary positions)
    ? > ( vec_len [i] . m msec ) 0 { = . m rtab ( __lm_scratch m * 3 . m n_ctx ) } {}
    ? . m mla {
        : i nh_ . m n_head
        = . m qad ( __lm_scratch m * LM_CHUNK . m q_lora )
        = . m qrd ( __lm_scratch m * LM_CHUNK . m q_lora )
        = . m iqd ( __lm_scratch m * * LM_CHUNK . m idx_nh . m idx_hd )
        = . m ikd ( __lm_scratch m * LM_CHUNK . m idx_hd )
        = . m ikn ( __lm_scratch m * LM_CHUNK . m idx_hd )
        = . m iwd ( __lm_scratch m * LM_CHUNK . m idx_nh )
        = . m iscd ( __lm_scratch m * LM_CHUNK . m n_ctx )
        = . m seld ( __lm_scratch m * LM_CHUNK . m n_ctx )
        // the (position, head) → head table the per-head k_b / v_b matvecs
        // index their weight stack by (i64, as lk_matvec_experts reads it)
        : i nhid * LM_CHUNK nh_
        : ( Vec u ) hb ( vec_with_cap [u] * nhid 8 )
        : ~ i ha 0
        ~ < ha nhid {
            ( bytes_push_u32_le hb # u32 % ha nh_ )
            ( bytes_push_u32_le hb # u32 0 )
            = ha + ha 1
        }
        = . m headid ( gk_buf_view_as ( __lm_scratch_from m * nhid 2 hb ) 0 nhid GK_I64 )
    } {
        = . m seld ( __lm_scratch m 1 )
    }
    ? . m hybrid {
        : i vd_ * . m ssm_nv . m ssm_dv
        = . m qkvd ( __lm_scratch m * LM_CHUNK ssm_cdim )
        = . m convd ( __lm_scratch m * LM_CHUNK ssm_cdim )
        = . m zd ( __lm_scratch m * LM_CHUNK vd_ )
        // (dory2: the decay's values behind them)
        = . m betad ( __lm_scratch m * * LM_CHUNK . m ssm_nv ? . . m lo on + . . m nc r 1 . . m nc r )
        = . m alphad ( __lm_scratch m * LM_CHUNK . m ssm_nv )
        = . m dnd ( __lm_scratch m * LM_CHUNK vd_ )
        = . m dnn ( __lm_scratch m * LM_CHUNK vd_ )
        = . m qgd ( __lm_scratch m * * LM_CHUNK 2 . m q_dim )
        = . m gated ( __lm_scratch m * LM_CHUNK . m q_dim )
        = . m ssm_pos 0
        = . m dnsc ( __lm_scratch m * * LM_CHUNK . m ssm_nv ? | . . m nc on . . m lo on ( lk_gdp_ws . . m nc r ) 4 )
    } {}
    ? . . m lo on {
        ? > . . m lo nd 0 { ( __lm_do_chain m ) } {}
        = . . m lo first ( __lm_scratch m * LM_CHUNK . m n_embd )
        = . . m lo state ( __lm_scratch m * LM_CHUNK . m n_embd )
        = . . m lo inp ( __lm_scratch m * LM_CHUNK . m n_embd )
        = . . m lo ad ( __lm_scratch m * LM_CHUNK ? > . . m lo rank 0 . . m lo rank 1 )
    } {}
    // Activation scratch is sized for a whole prefill chunk; decode uses
    // the first row of each.
    // (the residual: xw a position — hc streams of n_embd for qwen4exp)
    = . m xd ( __lm_scratch m * LM_CHUNK . m xw )
    = . m xnd ( __lm_scratch m * LM_CHUNK . m n_embd )
    ? . . m nc on {
        : i maxblk ( __lm_qsa_blocks m )
        : ~ LmQ4S q ( __lm_q4s_none )
        = . q embin ( __lm_scratch m * LM_CHUNK . m n_embd )
        = . q qisc ( __lm_qsa_buf m maxblk )
        = . q qscr ( __lm_qsa_buf m maxblk )
        = . q qidx ( __lm_scratch m * LM_CHUNK + . m idx_topk 2 )
        = . q xperm ( gk_buf_view_as ( __lm_scratch m * * LM_CHUNK . m n_expert_used 2 ) 0 * LM_CHUNK . m n_expert_used GK_I64 )
        = . q xseg ( gk_buf_view_as ( __lm_scratch m * + . m n_expert 1 2 ) 0 + . m n_expert 1 GK_I64 )
        = . q xtoff ( gk_buf_view_as ( __lm_scratch m * + . m n_expert 1 2 ) 0 + . m n_expert 1 GK_I64 )
        = . m q4s q
        = . m iqd ( __lm_scratch m * * LM_CHUNK . m idx_nh . m idx_hd )
        = . m ikd ( __lm_scratch m * LM_CHUNK . m idx_hd )
        = . m ikn ( __lm_scratch m * LM_CHUNK . m idx_hd )
        = . m iwd ( __lm_scratch m * LM_CHUNK . m idx_nh )
        = . m nco ( __lm_scratch m * LM_CHUNK . m n_embd )
        // (the f32 cache's selection: lk_attn's mask)
        ? . m kv16 {} { = . m seld ( __lm_scratch m * LM_CHUNK . m n_ctx ) }
    } {}
    ? . m q4 {
        : i ne4 . m n_embd
        : i hw * . m hc ne4
        : b has_ple & >= . m ple_L 0 == ( __lm_ldev m . m ple_L ) . m cur_dev
        : i maxblk ? > . m qkp 0 ( __lm_qsa_blocks m ) 1
        : i lmax + . m idx_topk . m qkp
        = . m q4s @ LmQ4S { ( __lm_scratch m * LM_CHUNK ne4 ) ( __lm_scratch m * LM_CHUNK hw ) ( __lm_scratch m * LM_CHUNK hw )
            ( __lm_scratch m * LM_CHUNK + . m hc_lr . m hc ) ( __lm_scratch m * LM_CHUNK . m hc_lr ) ( __lm_scratch m * LM_CHUNK . m hc )
            ( __lm_scratch m LM_CHUNK )
            ? has_ple ( __lm_scratch m * LM_CHUNK hw ) ( gk_buf_none GK_F32 ) ? has_ple ( __lm_scratch m * LM_CHUNK hw ) ( gk_buf_none GK_F32 )
            ? has_ple ( __lm_scratch m * LM_CHUNK hw ) ( gk_buf_none GK_F32 ) ? has_ple ( __lm_scratch m * LM_CHUNK hw ) ( gk_buf_none GK_F32 )
            ? has_ple ( __lm_scratch m * LM_CHUNK hw ) ( gk_buf_none GK_F32 ) ? has_ple ( __lm_scratch m * LM_CHUNK ne4 ) ( gk_buf_none GK_F32 )
            ? > . m qkp 0 ( __lm_qsa_buf m maxblk ) ( gk_buf_none GK_F32 ) ? > . m qkp 0 ( __lm_qsa_buf m maxblk ) ( gk_buf_none GK_F32 )
            ? > . m qkp 0 ( __lm_scratch m * LM_CHUNK + lmax 1 ) ( gk_buf_none GK_F32 )
            ? > . m qkp 0 ( __lm_scratch m * * LM_CHUNK . m idx_nh . m idx_hd ) ( gk_buf_none GK_F32 )
            ( gk_buf_view_as ( __lm_scratch m * * LM_CHUNK . m n_expert_used 2 ) 0 * LM_CHUNK . m n_expert_used GK_I64 )
            ( gk_buf_view_as ( __lm_scratch m * + . m n_expert 1 2 ) 0 + . m n_expert 1 GK_I64 )
            ( gk_buf_view_as ( __lm_scratch m * + . m n_expert 1 2 ) 0 + . m n_expert 1 GK_I64 ) }
        ? > . m qkp 0 {
            = . m iqd ( __lm_scratch m * * LM_CHUNK . m idx_nh . m idx_hd )
            = . m ikd ( __lm_scratch m * LM_CHUNK . m idx_hd )
            // (the f32 cache's selection: lk_attn's mask)
            ? . m kv16 {} { = . m seld ( __lm_scratch m * LM_CHUNK . m n_ctx ) }
        } {}
    } {}
    // (MLA's q is each head's [nope | rope] before absorption, and qd later
    // holds every head's up-projected value — neither has to fit in q_dim)
    : i mla_q ? . m mla * . m n_head ? > + . m qk_nope . m rope_dim . m v_mla + . m qk_nope . m rope_dim . m v_mla 0
    = . m qd ( __lm_scratch m * LM_CHUNK ? > mla_q . m q_dim mla_q . m q_dim )
    = . m kd ( __lm_scratch m * LM_CHUNK kvdim )
    = . m vd ( __lm_scratch m * LM_CHUNK kvdim )
    = . m aod ( __lm_scratch m * LM_CHUNK . m q_dim )
    = . m tmpd ( __lm_scratch m * LM_CHUNK . m n_embd )
    = . m qn2d ( __lm_scratch m * LM_CHUNK . m q_dim )
    = . m kn2d ( __lm_scratch m * LM_CHUNK kvdim )
    = . m tn2d ( __lm_scratch m * LM_CHUNK . m n_embd )
    = . m gd ( __lm_scratch m * LM_CHUNK . m n_ff )
    // (ReLU² has no gate: one projection's rows)
    = . m ud ( __lm_scratch m ? | . . m nc on . . m lo on 1 * LM_CHUNK . m n_ff )
    = . m scored ( __lm_scratch m ? . m kv16 1 * * LM_CHUNK . m n_head . m n_ctx )
    // (the most any batch size needs: batch × splits peaks between the
    // ends, where the split count's floor division leaves the most)
    : ~ i fplm 1
    ? . m kv16 {
        // (over every layer's head shape)
        : ~ i fL 0
        ~ < fL . m n_layer {
            : i fh ( __lm_l_i . m l_hd fL . m head_dim )
            : i fk ( __lm_l_i . m l_nkv fL . m n_kv )
            ? < fk 1 {} ? | == fL 0 | != fh ( __lm_l_i . m l_hd - fL 1 0 ) != fk ( __lm_l_i . m l_nkv - fL 1 0 ) {
                : ~ i fb 1
                ~ <= fb LM_CHUNK {
                    : i fl ( lk_fattn_part_len fb . m n_head fk fh )
                    ? > fl fplm { = fplm fl } {}
                    = fb + fb 1
                }
            } {}
            = fL + fL 1
        }
    } {}
    = . m fpart ( __lm_scratch m fplm )
    // gemma4 RMSNorms each value head with no weight: a weight of ones
    ? is_gemma4 { = . m ones ( __lm_ones m ? > hd_swa . m head_dim hd_swa . m head_dim ) } {}
    // … muse-glimmer the token rows; and its attention's gate
    ? . m muse {
        ? == . m cur_dev 0 { = . m emb_ones ( __lm_ones m . m n_embd ) } {}
        = . m gated ( __lm_scratch m * LM_CHUNK . m q_dim )
    } {}
    // A diffusion model needs logits for EVERY window position, not just
    // the last — the denoise step samples all of them at once.
    // the integer batched matvecs' quantised x: 8 positions of up to 32768
    = . m x8q ( __lm_scratch m * 8 8192 )
    = . m x8d ( __lm_scratch m * 8 1024 )
    // the int8 GEMM's quantised x: a prefill chunk of the widest input a
    // matvec takes (CUDA)
    // (NURLLAMA_G8=0: none of them — the f16 GEMM takes the float x)
    ? & . m warp ( lk_g8_on ) {
        : ~ i g8c * 2 . m n_embd
        ? > . m n_ff g8c { = g8c . m n_ff } {}
        ? > . m q_dim g8c { = g8c . m q_dim } {}
        ? > . m moe_ff g8c { = g8c . m moe_ff } {}
        ? . m hybrid { ? > * . m ssm_nv . m ssm_dv g8c { = g8c * . m ssm_nv . m ssm_dv } {} } {}
        ? > . m shexp_ff g8c { = g8c . m shexp_ff } {}
        // (qwen4exp's mixers read all hc streams, its PLE the gathered rows)
        ? . m q4 {
            ? > . m xw g8c { = g8c . m xw } {}
            : i pw * ( ple_heads . m ple ) . m ple_hd
            ? > pw g8c { = g8c pw } {}
        } {}
        = . m g8q ( __lm_scratch m / * LM_CHUNK g8c 4 )
        = . m g8d ( __lm_scratch m / * LM_CHUNK g8c 32 )
        = . m g8s ( __lm_scratch m / * LM_CHUNK g8c 32 )
        ? & ( __lm_glu_on ) > . m n_ff 0 {
            = . m g8q2 ( __lm_scratch m / * LM_CHUNK . m n_ff 4 )
            = . m g8d2 ( __lm_scratch m / * LM_CHUNK . m n_ff 32 )
            = . m g8s2 ( __lm_scratch m / * LM_CHUNK . m n_ff 32 )
        } {}
        = . m nsm ( gk_sm_count . m kit )
        = . m g8p ( __lm_scratch m ? > . m nsm 0 * . m nsm 16384 1 )
    } {}
    // (the per-replay scalars of graph-replayed plans)
    ? . m warp { = . m prm ( gk_buf_view_as ( __lm_scratch m 8 ) 0 4 GK_I64 ) } {}
    ? > . m n_expert 0 {
        = . m rlogitsd ( __lm_scratch m * LM_CHUNK . m n_expert )
        = . m router_host ( gpu_host_alloc * * LM_CHUNK . m n_expert 4 )
        = . m moe_outd ( __lm_scratch m . m n_embd )
        // n_assign = LM_CHUNK · n_expert_used at most
        : i nasn * LM_CHUNK . m n_expert_used
        = . m moe_expid ( gk_buf_view_as ( __lm_scratch m * nasn 2 ) 0 nasn GK_I64 )
        = . m moe_wts ( __lm_scratch m nasn )
        = . m moe_gate ( __lm_scratch m ? < . m xp_np 3 1 * nasn . m moe_ff )
        = . m moe_up ( __lm_scratch m * nasn . m moe_ff )
        = . m moe_downb ( __lm_scratch m * nasn . m moe_d )
        // upload all layers' expert bias (f32) for the on-device router
        // (the MTP block's row too: it routes as layer mtp_L)
        : i nbias * + . m n_layer ? >= . m mtp_L 0 1 0 . m n_expert
        : ( Vec u ) bb ( vec_new [u] )
        : ~ i bi 0
        ~ < bi nbias {
            : ~ f bv 0.0
            ?? ( vec_get [f] . m exp_bias bi ) { T x → { = bv x } F → {} }
            ( bytes_push_u32_le bb # u32 ( f32_to_bits # f32 bv ) )
            = bi + bi 1
        }
        = . m bias_all ( __lm_scratch_from m nbias bb )
        // …and their output scales (gemma4; ones elsewhere)
        : ( Vec u ) eb ( vec_new [u] )
        = bi 0
        ~ < bi nbias {
            : ~ f ev 1.0
            ?? ( vec_get [f] . m exp_scale bi ) { T x → { = ev x } F → {} }
            ( bytes_push_u32_le eb # u32 ( f32_to_bits # f32 ev ) )
            = bi + bi 1
        }
        = . m escale_all ( __lm_scratch_from m nbias eb )
        // gemma4: the experts' weighted sum, normed before it joins the MLP's
        ?? ( vec_get [GkBuf] . m moe_pre_norm . m first_dense ) {
            T pn → { ? ( gk_buf_ok pn ) { = . m moe_y ( __lm_scratch m * LM_CHUNK . m n_embd ) } {} }
            F → {}
        }
    } {}
}

// NURLLAMA_PROF=2: every kernel `kit` runs timed on its device, ranked
// when the model goes.
@ __lm_prof_kit GpuKit kit → v {
    ?? ( env_get `NURLLAMA_PROF` ) { T v → { ? ( nurl_str_eq ( string_data v ) `2` ) { ( gk_prof kit T ) } {} } F → {} }
}

// The profiler's totals (NURLLAMA_PROF) are printed when the model goes:
// its last owner drops the LlmImpl, and the compiler then drops every
// weight buffer, the tokenizer, the mappings and the device context.
% Drop LlmImpl {
    @ drop LlmImpl m → v {
        ? . m prof_on {
            : String pm ( string_from `[prof] attn=` )
            ( string_push_int pm / . m prof_attn_ns 1000000 )
            ( string_push_str pm `ms shexp=` )
            ( string_push_int pm / . m prof_shexp_ns 1000000 )
            ( string_push_str pm `ms moe_total=` )
            ( string_push_int pm / . m prof_moe_ns 1000000 )
            ( string_push_str pm `ms (experts=` )
            ( string_push_int pm / - . m prof_moe_ns . m prof_shexp_ns 1000000 )
            ( string_push_str pm `ms) dense=` )
            ( string_push_int pm / . m prof_dense_ns 1000000 )
            ( string_push_str pm `ms out=` )
            ( string_push_int pm / . m prof_out_ns 1000000 )
            ( string_push_str pm `ms` )
            ( nurl_eprintln ( string_data pm ) )
            ? ( gk_prof_on ) {
                ( gk_prof_report . m kit )
                ? ( gk_ok . m df_kit ) { ( gk_prof_report . m df_kit ) } {}
                // (a split's other devices: each its own kit, its own report)
                : ~ i dv 1
                ~ < dv ( vec_len [LmDev] . m devs ) { ( gk_prof_report . ( vec_at [LmDev] . m devs dv ) kit ) = dv + dv 1 }
            } {}
        } {}
        : b loud | . m prof_on ( _lm_verbose )
        ? & loud . . m xc on {
            : String xm ( string_from `[experts] slots=` )
            ( string_push_int xm . . m xc slots )
            ( string_push_str xm ` loads=` )
            ( string_push_int xm . . m xc loads )
            ( string_push_str xm ` hits=` )
            ( string_push_int xm . . m xc hits )
            // (of the loads, those out of RAM's level; and copied back to it)
            ( string_push_str xm ` ram=` )
            ( string_push_int xm . . . m xc ram ins )
            ( string_push_str xm ` saved=` )
            ( string_push_int xm . . . m xc ram outs )
            // (and those a layer-major prefill read before it had to)
            ( string_push_str xm ` queued=` )
            ( string_push_int xm . . . m xc xd queued )
            // (routings the host waited for)
            ( string_push_str xm ` waits=` )
            ( string_push_int xm . . m xc asks )
            // (experts decoded, a tile of positions each, in a prompt's rounds)
            ( string_push_str xm ` early=` )
            ( string_push_int xm . . m xc early )
            ( string_push_str xm ` tiles=` )
            ( string_push_int xm . . m xc tiles )
            // (down projections read where their copies are)
            ( string_push_str xm ` far=` )
            ( string_push_int xm . . . m xc late far )
            ( string_push_str xm ` read=` )
            ( string_push_int xm / . . m xc load_bytes 1048576 )
            ( string_push_str xm `MiB in ` )
            ( string_push_int xm / . . m xc load_ns 1000000 )
            ( string_push_str xm `ms` )
            ( nurl_eprintln ( string_data xm ) )
        } {}
    }
}

@ _lm_verbose → b {
    ?? ( env_get `NURLLAMA_VERBOSE` ) { T v → { ^ T } F → { ^ F } }
}

// Early release (optional): the model's last owner gives everything back.
@ llm_close sink Llm m → v {}

// Make the model's device usable from the calling thread (CUDA contexts
// are per thread): a server whose worker threads take turns with one
// model calls this before each of them touches it.
@ llm_bind_thread Llm h → b {
    : ~ b r F
    ( __lm_with h \ inout LlmImpl m → v { = r ( gk_bind_thread . m kit ) } )
    ^ r
}

// Device memory the model holds, in bytes.
@ llm_dev_bytes Llm h → i {
    : ~ i r 0
    ( __lm_with h \ inout LlmImpl m → v { = r . m dev_bytes } )
    ^ r
}

// The routed experts the expert cache holds on the device, and how many
// there are (MoE layers × experts); 0 slots when they are up whole (or the
// model has none).
@ llm_expert_slots Llm h → i {
    : ~ i r 0
    ( __lm_with h \ inout LlmImpl m → v { = r ? . . m xc on ( xc_room . m xc ) 0 } )
    ^ r
}

// ── before anybody asks ─────────────────────────────────────────────
//
// An expert cache starts empty, and the first prompt reads what it needs from
// the disk, layer by layer: 40 GB and twenty seconds for NemoChonk. A server
// that has nothing to do fills it instead (llm_warm), a step at a time, with
// the experts the prompts of the last run used most (llm_heat_save).

// The experts a step loads: a tenth of a second's reading.
: i LM_WARM_STEP 64

// One step of it: LM_WARM_DONE, LM_WARM_MORE, LM_WARM_WAIT — the RAM level is
// still being made ready, and there is nowhere to put what the slots hold —, or
// LM_WARM_OFF: it ends short of a full cache (somebody asked, a load failed,
// there is no cache to fill).
: i LM_WARM_DONE 0

: i LM_WARM_MORE 1

: i LM_WARM_WAIT 2

: i LM_WARM_OFF 3

@ llm_warm Llm h → i {
    : ~ i r LM_WARM_OFF
    ( __lm_with h \ inout LlmImpl m → v { = r ( __lm_warm_step m ) } )
    ^ r
}

@ __lm_warm_step inout LlmImpl m → i {
    ? & . . m xc on > . . m xc nexp 0 {} { ^ LM_WARM_OFF }
    ( __lm_ram_tend m )
    ( xc_fill_plan . m xc )
    // (no more than there are empty slots, and places in RAM for what the
    // others hold: with fewer, wait for the level's next chunk rather than
    // give up what was read)
    : ~ i most ( __lm_xc_empty m LM_WARM_STEP )
    ? < most LM_WARM_STEP {
        : ~ b more T
        ~ & more < + most ( vec_len [i] . . . m xc ram free ) LM_WARM_STEP { = more ( __lm_ram_grow m ) }
        = most + most ( vec_len [i] . . . m xc ram free )
    } {}
    ? > most ( xc_room . m xc ) { = most ( xc_room . m xc ) } {}
    ? < most 1 {
        : b soon ?? ( vec_get [XcFill] . . . m xc ram fill 0 ) { T f → ( xc_fill_busy f ) F → F }
        ^ ? soon LM_WARM_WAIT LM_WARM_DONE
    } {}
    : ( Vec i ) ks ( xc_fill_next . m xc ? < most LM_WARM_STEP most LM_WARM_STEP )
    : i n ( vec_len [i] ks )
    ? == n 0 { ^ ? == ( __lm_xc_empty m 1 ) 0 LM_WARM_DONE LM_WARM_OFF } {}
    ( xc_next_pass . m xc )
    ( __lm_ram_join m )
    : i nx . m n_expert
    : i L / ( vec_at [i] ks 0 ) nx
    : ( Vec i ) es ( vec_new [i] )
    : ~ i j 0
    ~ < j n { ( vec_push [i] es % ( vec_at [i] ks j ) nx ) = j + j 1 }
    : ( Vec i ) ss ( xc_fill_victims . m xc n )
    ? < ( vec_len [i] ss ) n { ^ LM_WARM_OFF } {}
    = j 0
    ~ < j n { ( xc_pin . m xc ( vec_at [i] ss j ) ) = j + j 1 }
    ? ( __lm_xp_fill m L es ss ) {} {
        ( __lm_xc_drop m ss )
        ^ LM_WARM_OFF
    }
    = j 0
    ~ < j n { ( xc_bind . m xc ( vec_at [i] ss j ) ( vec_at [i] ks j ) ) = j + j 1 }
    ( xc_next_pass . m xc )
    ^ LM_WARM_MORE
}

// How many of the cache's slots are empty, up to `n`?
@ __lm_xc_empty LlmImpl m i n → i {
    : ~ i got 0
    : ~ i s 0
    ~ & < got n < s . . m xc slots {
        ? & < ( vec_at [i] . . m xc key s ) 0 != ( vec_at [i] . . m xc pin s ) XC_LENT { = got + got 1 } {}
        = s + s 1
    }
    ^ got
}

// `NLH1`
: i LM_HEAT_MAGIC 826821710

// The counts of what the prompts used, into file `path` for the next run (F:
// there are none, or it cannot be written) …
@ llm_heat_save Llm h s path → b {
    : ( Vec u ) raw ( vec_new [u] )
    ( __lm_with h \ inout LlmImpl m → v {
        ? . . m xc on {
            ( bytes_push_u32_le raw # u32 LM_HEAT_MAGIC )
            ( bytes_push_u32_le raw # u32 . . m xc nexp )
            : ~ i k 0
            ~ < k ( vec_len [i] . . m xc cnt ) {
                : i c ( vec_at [i] . . m xc cnt k )
                ( bytes_push_u32_le raw # u32 ? > c 4294967295 4294967295 c )
                = k + k 1
            }
        } {}
    } )
    ? < ( vec_len [u] raw ) 12 { ^ F } {}
    // (whole or not at all: a reader never sees half a file)
    : String tmp ( string_from path )
    ( string_push_str tmp `.new` )
    ^ ?? ( write_file_bytes ( string_data tmp ) raw ) {
        T _ → ?? ( fs_rename ( string_data tmp ) path ) { T _r → T F _e → F }
        F _ → F
    }
}

// … and from it. F: no such file, or another model's: the counts stay 0.
@ llm_heat_load Llm h s path → b {
    : ( Vec u ) raw ?? ( read_file_bytes path ) { T b → b F _ → { ^ F } }
    : ~ b ok F
    ( __lm_with h \ inout LlmImpl m → v {
        : i nk ( vec_len [i] . . m xc cnt )
        : ( Slice u ) b ( slice_from_vec [u] raw )
        ? & & . . m xc on > nk 0 == ( vec_len [u] raw ) + 8 * 4 nk {
            ? & == # i ( slice_u32_le b 0 ) LM_HEAT_MAGIC == # i ( slice_u32_le b 4 ) . . m xc nexp {
                : ~ i k 0
                ~ < k nk { : b _c ( vec_set [i] . . m xc cnt k # i ( slice_u32_le b + 8 * 4 k ) ) = k + k 1 }
                = ok T
            } {}
        } {}
    } )
    ^ ok
}

// What the expert cache has done since the model loaded: its slots, the
// routed picks it held and the experts it loaded — of these, how many out of
// RAM's level rather than the file — the experts it copied back to RAM, the
// loads' bytes and the time they took, the picks whose down projection was
// read where its copy in RAM is (all 0 without a cache).
: LmXcStat {
    i slots
    i hits
    i loads
    i ram
    i saved
    i bytes
    i ns
    i far
}

@ llm_xc_stat Llm h → LmXcStat {
    : ~ LmXcStat r @ LmXcStat { 0 0 0 0 0 0 0 0 }
    ( __lm_with h \ inout LlmImpl m → v { ? . . m xc on { = r @ LmXcStat { ( xc_room . m xc ) . . m xc hits . . m xc loads . . . m xc ram ins . . . m xc ram outs . . m xc load_bytes . . m xc load_ns . . . m xc late far } } {} } )
    ^ r
}

@ llm_expert_count Llm h → i {
    : ~ i r 0
    ( __lm_with h \ inout LlmImpl m → v { = r ? > . m n_expert 0 * . m n_moe . m n_expert 0 } )
    ^ r
}

// T when the model whose metadata is `gg` reads image rows (qwen35,
// qwen35moe, qwen4exp with M-RoPE's sections; nemochonk, which has no
// rotary) — llm_media_ok before it is loaded.
@ llm_meta_media_ok Gguf gg → b {
    : s arch ( gguf_kv_str_or gg `general.architecture` `` )
    ? != 0 ( nurl_str_eq arch `nemochonk` ) { ^ T } {}
    ? | | != 0 ( nurl_str_eq arch `qwen35` ) != 0 ( nurl_str_eq arch `qwen35moe` ) != 0 ( nurl_str_eq arch `qwen4exp` ) {} { ^ F }
    : String sk ( __lm_key arch `rope.dimension_sections` )
    : i ski ( gguf_find_kv gg ( string_data sk ) )
    ? < ski 0 { ^ F } {}
    ?? ( gguf_kv_at gg ski ) { T a → { ^ >= ( vec_len [i] . a ai ) 3 } F → { ^ F } }
}

@ llm_media_ok Llm h → b {
    : ~ b r F
    ( __lm_with h \ inout LlmImpl m → v { = r ( __lm_reads_media m ) } )
    ^ r
}

@ __lm_reads_media LlmImpl m → b { ^ | > ( vec_len [i] . m msec ) 0 . . m nc on }

@ llm_n_embd Llm h → i {
    : ~ i r 0
    ( __lm_with h \ inout LlmImpl m → v { = r . m n_embd } )
    ^ r
}

// The model's (first) device, and whether it runs the CUDA kernel shapes —
// where its vision tower runs (vision.nu).
@ llm_kit Llm h → GpuKit {
    : i _g ( locked_take [i] g_lm_gpu )
    : GpuKit r ( locked_apply [LlmImpl GpuKit] . h l \ inout LlmImpl m → GpuKit { ^ ( GpuKit_share . m kit ) } )
    ( locked_restore [i] g_lm_gpu 0 )
    ^ r
}

@ llm_warp Llm h → b {
    : ~ b r F
    ( __lm_with h \ inout LlmImpl m → v { = r . m warp } )
    ^ r
}

// The images of the sequence evaluated from here on: `spans` four numbers
// an image — its first cache row, its tokens, its tokens across and down —
// in order, and `rows` their tokens' rows (f32, n_embd each, in the same
// order), read in place of the image tokens' embeddings. Every later
// evaluation rotates its rows by the positions they make (M-RoPE; an image
// whose rows other tokens stand between is a span a row). No spans:
// a text-only sequence. F (and nothing set) when the model reads no images
// or the rows are not the spans'.
@ llm_set_media Llm h ( Vec i ) spans ( Vec u ) rows → b {
    : i ns / ( vec_len [i] spans ) 4
    : ~ i nt 0
    : ~ i k 0
    ~ < k ns { = nt + nt ( vec_at [i] spans + * k 4 1 ) = k + k 1 }
    : ~ b ok F
    ( __lm_with h \ inout LlmImpl m → v {
        = ok & & == % ( vec_len [i] spans ) 4 0 == ( vec_len [u] rows ) * * nt . m n_embd 4 | == ns 0 ( __lm_reads_media m )
        ? ok {
            = . m msp ( vec_clone [i] spans )
            = . m mrows ( vec_clone [u] rows )
        } {}
    } )
    ^ ok
}

@ llm_tok Llm h → Tok { ^ ( Tok_share . ( arc_get [LlmInfo] . h info ) tok ) }

@ llm_n_vocab Llm h → i { ^ . ( arc_get [LlmInfo] . h info ) n_vocab }

@ llm_n_ctx Llm h → i { ^ . ( arc_get [LlmInfo] . h info ) n_ctx }

@ llm_logit Llm h i idx → f {
    : ~ f r 0.0
    ( __lm_with h \ inout LlmImpl m → v { = r ( gpu_host_get_f32 . m logits_host idx ) } )
    ^ r
}

// One decode step: token at position pos (0-based; caller feeds
// positions sequentially). Logits for the NEXT token land in
// logits_host.
// One decode step: token at position pos.
// The most loops a looped model (dory2) was loaded to run, 0 for any other.
@ llm_loops_max Llm h → i {
    : ~ i r 0
    ( __lm_with h \ inout LlmImpl m → v { ? . . m lo on { = r . . m lo loops } {} } )
    ^ r
}

// How many loops the next sequence runs (0: what the model was loaded with).
// → whether that is another number than before: the states and rows held are
// of no use to it then, and it starts at position 0. A number the model was not
// loaded for, or a model that does not loop, leaves all as it is.
@ llm_set_loops Llm h i k → b {
    : ~ b r F
    ( __lm_with h \ inout LlmImpl m → v {
        : i n ? < k 1 . . m lo def k
        ? & & . . m lo on <= n . . m lo loops != n . . m lo run {
            : b _s ( gk_sync . m kit )
            = . . m lo run n
            ( vec_clear [LmPlan] . m plans )
            = . m snap_pos -1
            = . m ssm_pos -1
            = r T
        } {}
    } )
    ^ r
}

@ llm_eval Llm h i token i pos → v {
    : ( Vec i ) one ( vec_new [i] )
    ( vec_push [i] one token )
    ( llm_eval_n h one 0 1 pos )
}

// Evaluate `count` tokens — ids[first .. first+count) — starting at
// absolute position pos0. The matmuls run over the whole batch; attention
// runs per position over the cache this same batch already filled (its
// causal window differs per position). Logits are produced for the LAST
// position only, which is all a prefill or a decode step needs.
@ llm_eval_n Llm h ( Vec i ) ids i first i count i pos0 → v {
    ( __lm_with h \ inout LlmImpl m → v { ( __lm_eval_core m ids first count pos0 0 T 1 ) } )
}

// Diffusion window evaluation (llada2): the batch is a block window at
// positions pos0.., every query attends the SAME fixed cache range
// [0, kvlen) — bidirectional inside the window, all earlier blocks
// visible — and logits come back for EVERY position when wanted (the
// denoise step samples all of them). The window's K/V rows land in the
// cache at pos0.., overwriting the previous step's; earlier (frozen)
// blocks keep theirs, which is exactly the block-diffusion mask.
@ llm_eval_win Llm h ( Vec i ) ids i first i count i pos0 i kvlen b want_logits → v {
    ( __lm_with h \ inout LlmImpl m → v { ( __lm_eval_core m ids first count pos0 kvlen F ? want_logits 2 0 ) } )
}

// MoE routing for window row `b2` of the just-downloaded router logits:
// sigmoid scores, a selection-only bias, group-limited top-k (the
// n_group_used best groups by their top-2 biased sums, then the
// n_expert_used best experts inside them), weights = the UNBIASED
// scores of the winners, normalised, times expert_weights_scale.
// Appends (expert, weight) pairs to sel/wts.
@ __lm_moe_route inout LlmImpl m i L i b2 ( Vec i ) sel ( Vec f ) wts → v {
    : i nx . m n_expert
    : i per_grp ? > . m n_group 0 / nx . m n_group nx
    : ( Vec f ) sc ( vec_new [f] )
    : ( Vec f ) biased ( vec_new [f] )
    // the gate: a sigmoid of each logit (llada2, glm-dsa), or the softmax
    // over all of them (gemma4, qwen4exp: gating 1)
    : ~ f lmax -1.0e30
    : ~ f lsum 0.0
    : ~ i e 0
    ? == . m gating 1 {
        ~ < e nx {
            : f lg0 # f ( gpu_host_get_f32 . m router_host + * b2 nx e )
            ? > lg0 lmax { = lmax lg0 } {}
            = e + e 1
        }
        = e 0
        ~ < e nx {
            = lsum + lsum ( exp - # f ( gpu_host_get_f32 . m router_host + * b2 nx e ) lmax )
            = e + e 1
        }
        = e 0
    } {}
    ~ < e nx {
        : f lg # f ( gpu_host_get_f32 . m router_host + * b2 nx e )
        : f s ? == . m gating 1 / ( exp - lg lmax ) lsum / 1.0 + 1.0 ( exp - 0.0 lg )
        ( vec_push [f] sc s )
        : ~ f bv 0.0
        ?? ( vec_get [f] . m exp_bias + * L nx e ) { T x → { = bv x } F → {} }
        ( vec_push [f] biased + s bv )
        = e + e 1
    }
    // group mask: keep the n_group_used groups with the largest
    // top-2-sum of biased scores (all groups allowed when n_group ≤ 1)
    : ( Vec i ) allowed ( vec_new [i] )
    ? > . m n_group 1 {
        : ( Vec f ) gsc ( vec_new [f] )
        : ~ i g 0
        ~ < g . m n_group {
            : ~ f m1 -1.0e30
            : ~ f m2 -1.0e30
            : ~ i k2 0
            ~ < k2 per_grp {
                : ~ f v 0.0
                ?? ( vec_get [f] biased + * g per_grp k2 ) { T x → { = v x } F → {} }
                ? > v m1 {
                    = m2 m1
                    = m1 v
                } {
                    ? > v m2 { = m2 v } {}
                }
                = k2 + k2 1
            }
            ( vec_push [f] gsc + m1 m2 )
            = g + g 1
        }
        // top n_group_used groups
        : ( Vec i ) picked ( vec_new [i] )
        : ~ i r 0
        ~ < r . m n_group_used {
            : ~ i best -1
            : ~ f bestv -1.0e30
            = g 0
            ~ < g . m n_group {
                : ~ b taken F
                : ~ i t2 0
                ~ < t2 ( vec_len [i] picked ) {
                    ?? ( vec_get [i] picked t2 ) { T x → { ? == x g { = taken T } {} } F → {} }
                    = t2 + t2 1
                }
                ? taken {} {
                    : ~ f v -1.0e30
                    ?? ( vec_get [f] gsc g ) { T x → { = v x } F → {} }
                    ? > v bestv {
                        = best g
                        = bestv v
                    } {}
                }
                = g + g 1
            }
            ? >= best 0 { ( vec_push [i] picked best ) } {}
            = r + r 1
        }
        = e 0
        ~ < e nx {
            : i g2 / e per_grp
            : ~ b in F
            : ~ i t2 0
            ~ < t2 ( vec_len [i] picked ) {
                ?? ( vec_get [i] picked t2 ) { T x → { ? == x g2 { = in T } {} } F → {} }
                = t2 + t2 1
            }
            ( vec_push [i] allowed ? in 1 0 )
            = e + e 1
        }
    } {
        = e 0
        ~ < e nx {
            ( vec_push [i] allowed 1 )
            = e + e 1
        }
    }
    // top n_expert_used among allowed, by biased score
    : ( Vec i ) chosen ( vec_new [i] )
    : ~ i r 0
    ~ < r . m n_expert_used {
        : ~ i best -1
        : ~ f bestv -1.0e30
        = e 0
        ~ < e nx {
            : ~ i okg 0
            ?? ( vec_get [i] allowed e ) { T x → { = okg x } F → {} }
            ? != okg 0 {
                : ~ b taken F
                : ~ i t2 0
                ~ < t2 ( vec_len [i] chosen ) {
                    ?? ( vec_get [i] chosen t2 ) { T x → { ? == x e { = taken T } {} } F → {} }
                    = t2 + t2 1
                }
                ? taken {} {
                    : ~ f v -1.0e30
                    ?? ( vec_get [f] biased e ) { T x → { = v x } F → {} }
                    ? > v bestv {
                        = best e
                        = bestv v
                    } {}
                }
            } {}
            = e + e 1
        }
        ? >= best 0 { ( vec_push [i] chosen best ) } {}
        = r + r 1
    }
    // weights: unbiased scores, normalised, scaled
    : ~ f wsum 0.0
    : ~ i t2 0
    ~ < t2 ( vec_len [i] chosen ) {
        ?? ( vec_get [i] chosen t2 ) {
            T e2 → {
                ?? ( vec_get [f] sc e2 ) { T x → { = wsum + wsum x } F → {} }
            }
            F → {}
        }
        = t2 + t2 1
    }
    = t2 0
    ~ < t2 ( vec_len [i] chosen ) {
        : ~ i e2 -1
        ?? ( vec_get [i] chosen t2 ) { T x → { = e2 x } F → {} }
        : ~ f w 0.0
        ?? ( vec_get [f] sc e2 ) { T x → { = w x } F → {} }
        ? . m weights_norm { = w / w + wsum 0.00000000000000000001 } {}
        = w * w . m route_scale
        // (an expert's own output scale: gemma4's ffn_down_exps.scale)
        = w * w ( __lm_l_f . m exp_scale + * L nx e2 1.0 )
        ( vec_push [i] sel e2 )
        ( vec_push [f] wts w )
        = t2 + t2 1
    }
}

// ── routed experts streamed (experts.nu, Agora #521) ──────────────────
//
// A MoE layer's routed experts go up whole, as every other weight, when
// they fit the device beside everything else. When they do not — or when
// NURLLAMA_EXPERT_CACHE (MiB) / NURLLAMA_EXPERT_SLOTS (experts) says how
// much to give them — they live in the expert cache: `slots` experts on the
// device, loaded from the file when the router picks one that is not there.
// EXL3 experts always go through it (sized to hold all of them when they
// fit): their tensor groups are per expert, never one stack.

// Is layer L a Mixture-of-Experts layer?
@ __lm_is_moe LlmImpl m i L → b { ^ == 1 ( __lm_l_i . m l_moe L 0 ) }

// An expert's projections: gate, up, down — or up and down alone (xp_np 2,
// a gateless FFN). What its p-th one is: 0 gate, 1 up, 2 down.
@ __lm_xp_kind LlmImpl m i p → i { ^ + p - 3 . m xp_np }

// The p-th projection of an expert is [rows × cols].
@ __lm_xp_rows LlmImpl m i p → i { ^ ? == ( __lm_xp_kind m p ) 2 . m moe_d . m moe_ff }

@ __lm_xp_cols LlmImpl m i p → i { ^ ? == ( __lm_xp_kind m p ) 2 . m moe_ff . m moe_d }

// (fused: gemma4's one [gate | up] stack holds projections 0 and 1 — each
// expert's ff gate rows, then its ff up rows)
// (by its kind)
@ __lm_xp_gguf b fused i p → s { ^ ? == p 2 `ffn_down_exps.weight` ? fused `ffn_gate_up_exps.weight` ? == p 0 `ffn_gate_exps.weight` `ffn_up_exps.weight` }

// The checkpoint name of layer L's expert e's projection p, without a suffix.
@ __lm_xp_prefix i L i e i p → String {
    : String nm ( string_from `model.layers.` )
    ( string_push_int nm L )
    ( string_push_str nm `.mlp.experts.` )
    ( string_push_int nm e )
    ( string_push_str nm ? == p 0 `.gate_proj` ? == p 1 `.up_proj` `.down_proj` )
    ^ nm
}

// The device memory free for the model: the device's, or — under
// NURLLAMA_DEVICE_MIB (tests: a smaller device on a large one) — what that
// many MiB leave beside what the model holds, whichever is less.
@ __lm_mem_free inout LlmImpl m → i {
    : i fr ( gk_mem_free . m kit )
    : i cap ( __lm_env_int `NURLLAMA_DEVICE_MIB` 0 )
    ? == cap 0 { ^ fr } {}
    // (at least a byte: 0 is a backend that cannot say, to __lm_experts)
    : ~ i left - * cap 1048576 . m dev_bytes
    ? < left 1 { = left 1 } {}
    ^ ? < left fr left fr
}

@ __lm_env_int s name i def → i {
    ?? ( env_get name ) {
        T v → {
            ?? ( string_to_int v ) {
                T x → { ? > x 0 { ^ x } {} }
                F _ → {}
            }
        }
        F → {}
    }
    ^ def
}

// The same where 0 is an answer (a level turned off), -1 when unset.
@ __lm_env_int0 s name → i {
    ?? ( env_get name ) {
        T v → {
            ?? ( string_to_int v ) {
                T x → { ? >= x 0 { ^ x } {} }
                F _ → {}
            }
        }
        F → {}
    }
    ^ -1
}

// Where the routed experts are read from: a checkpoint's EXL3 groups
// (XC_EXL3) or tensors (XC_ST), else the GGUF (XC_GGUF).
@ __lm_xc_src inout LlmImpl m → i {
    : i L0 . m first_dense
    : ~ i src XC_GGUF
    ?? . m st {
        T ss → {
            : String pre ( __lm_xp_prefix L0 0 0 )
            ? | >= ( _exl3_part ss ( string_data pre ) -1 `trellis` ) 0 >= ( _exl3_part ss ( string_data pre ) 0 `trellis` ) 0 {
                = src XC_EXL3
            } {
                // per expert, or transformers 5's fused stacks
                : String w ( string_clone pre )
                ( string_push_str w `.weight` )
                : String fz ( string_from `model.layers.` )
                ( string_push_int fz L0 )
                ( string_push_str fz `.mlp.experts.gate_up_proj` )
                ? | >= ( stset_find ss ( string_data w ) ) 0 >= ( stset_find ss ( string_data fz ) ) 0 { = src XC_ST } {}
            }
        }
        F → {}
    }
    ^ src
}

// The expert cache's shape — what __lm_experts allocates it from, and
// --ctx max's reservation for it, so the two cannot drift: where the
// experts are read from (XC_*), gemma4's one [gate | up] stack, and each
// projection's slot stride — the largest expert of any layer's, f32 where
// the kernels do not read the file's type — with EXL3's per-slot scale
// words; `batched`: every layer's experts are of the one type the
// batched matvec reads. F: a MoE layer has no routed expert stack.
: LmXcShape {
    i src
    b fused
    ( Vec i ) stride
    ( Vec i ) sstride
    b batched
}

@ __lm_xc_shape inout LlmImpl m → !LmXcShape String {
    : Gguf gg ( Gguf_share . m gg )
    : i nl . m n_layer
    : i ne . m n_expert
    : i L0 . m first_dense
    // gemma4's experts: gate and up one stack (rows ff apart, 2·ff an expert)
    : b fused & ! ( __lm_has_st m ) >= ( gguf_find_tensor gg ( string_data ( __lm_tname L0 `ffn_gate_up_exps.weight` ) ) ) 0
    : i src ( __lm_xc_src m )
    // (EXL3's groups and a checkpoint's tensors are those of gated experts)
    ? & < . m xp_np 3 != src XC_GGUF { ^ @ !LmXcShape String { F ( string_from `nurllama: experts without a gate are read from a GGUF only` ) } } {}
    // device bytes an expert's projection takes (the largest of any layer),
    // and whether every layer's has the one type the batched matvec reads
    : ( Vec i ) stride ( vec_new [i] )
    : ( Vec i ) sstride ( vec_new [i] )
    : ~ b batched != src XC_EXL3
    : ~ i p 0
    ~ < p . m xp_np {
        : i rows ( __lm_xp_rows m p )
        : i cols ( __lm_xp_cols m p )
        : ~ i st_b * * rows cols 4
        : ~ i sst 0
        ? == src XC_EXL3 {
            // a K-bit trellis: K/8 bytes a weight, K ≤ 8
            = st_b * ( lk_exl3_pad rows ) ( lk_exl3_pad cols )
            = sst + ( lk_exl3_pad rows ) ( lk_exl3_pad cols )
        } {}
        ? == src XC_GGUF {
            = st_b 0
            : ~ i gt0 -1
            : ~ i L L0
            ~ < L nl {
                ? ( __lm_is_moe m L ) {} { = L + L 1 continue }
                : i ti ( gguf_find_tensor gg ( string_data ( __lm_tname L ( __lm_xp_gguf fused ( __lm_xp_kind m p ) ) ) ) )
                ? < ti 0 { ^ @ !LmXcShape String { F ( string_from `nurllama: a MoE layer has no routed expert stack` ) } } {}
                : GgufTensor t ( __lm_tensor gg ti )
                : i gt ? ( _lm_native . t gtype cols ) . t gtype 0
                // (a fused stack's projection: half an expert's bytes)
                : i nbe ? ( _lm_native . t gtype cols ) / / . t nbytes ne ? & fused < p 2 2 1 * * rows cols 4
                ? > nbe st_b { = st_b nbe } {}
                ? < gt0 0 { = gt0 gt } {}
                ? != gt gt0 { = batched F } {}
                = L + L 1
            }
            ? ( lk_experts_supported . m kit gt0 ) {} { = batched F }
        } {}
        ( vec_push [i] stride st_b )
        ( vec_push [i] sstride sst )
        = p + p 1
    }
    ^ @ !LmXcShape String { T @ LmXcShape { src fused stride sstride batched } }
}

// An expert-cache slot's device bytes: its three projections, and EXL3's
// scale words (two pools of them).
@ __lm_xc_per LmXcShape x → i {
    : ~ i b 0
    : ~ i p 0
    ~ < p ( vec_len [i] . x stride ) {
        = b + + b ( vec_at [i] . x stride p ) * 2 ( vec_at [i] . x sstride p )
        = p + p 1
    }
    ^ b
}

// The staging buffer an expert is read into before its slot: the largest
// projection's.
@ __lm_xc_stage LmXcShape x → i {
    : ~ i b 0
    : ~ i p 0
    ~ < p ( vec_len [i] . x stride ) {
        ? > ( vec_at [i] . x stride p ) b { = b ( vec_at [i] . x stride p ) } {}
        = p + p 1
    }
    ^ b
}

// The cache's slots: `forced` (NURLLAMA_EXPERT_SLOTS) when given, else as
// many as `budget` bytes hold — never more than the `all` experts there are.
@ __lm_xc_slots LmXcShape x i all i budget i forced → i {
    : i per ( __lm_xc_per x )
    : ~ i n ? > forced 0 forced ? > per 0 / budget per 0
    ? > n all { = n all } {}
    ^ n
}

// The context positions, `per_pos` bytes each, that `base` bytes hold
// beside an expert cache of `need` bytes: __lm_experts gives the cache what
// is free when it runs less a tenth of it, at least 512 MiB, so that much
// has to be left over the cache (≤ 0: none).
@ __lm_xc_ctx i base i per_pos i need → i {
    : i left ? > + need 536870912 / * need 10 9 + need 536870912 / * need 10 9
    ? <= per_pos 0 { ^ ? >= base left 4611686018427387904 0 } {}
    ^ / - base left per_pos
}

// The device bytes __lm_experts allocates for a cache of `slots`: the
// slots' pools, EXL3's scale pools, the staging buffer and EXL3's decode
// scratch, each a block as __lm_block rounds it.
@ __lm_xc_bytes inout LlmImpl m LmXcShape x i slots → i {
    : ~ i b 0
    : ~ i p 0
    ~ < p . m xp_np {
        = b + b ( __lm_block_bytes * slots ( vec_at [i] . x stride p ) )
        : i ssb * 2 * slots ( vec_at [i] . x sstride p )
        ? > ssb 0 { = b + b ( __lm_block_bytes ssb ) } {}
        = p + p 1
    }
    = b + b ( __lm_block_bytes * LM_XC_STAGE ( __lm_xc_stage x ) )
    ? == . x src XC_EXL3 { = b + b ( __lm_block_bytes * 4 + ( lk_exl3_pad . m n_embd ) ( lk_exl3_pad . m moe_ff ) ) } {}
    ^ b
}

// What the routed experts may take of `free` bytes of the device: a tenth of
// them stays, at least 512 MiB (no more than that beside a context that
// grows: what it or a prompt needs the cache lends), and a vision tower's
// reserve (llm_set_reserve: it goes on this device after the model). 0 free is a
// backend that cannot say how much it has (gpu_mem_free: wasm's CPU
// backend): not "no room" but "do not second-guess the allocator", so every
// expert goes up whole, as with any other weight.
@ __lm_xp_budget i free b grow → i {
    ? <= free 0 { ^ 4611686018427387904 } {}
    : i margin ? | grow < / free 10 536870912 536870912 / free 10
    : i b - - free margin g_lm_reserve
    ^ ? < b 0 0 b
}

// The cache's slots, `slots` of them beside the memory kept for a tower that
// wants it only at times (llm_set_reserve): with that memory among them when
// they can then lend as much (__lm_store_most) — or when a token's experts of
// every layer would not fit without it, and the tower makes do.
@ __lm_xc_lending LlmImpl m LmXcShape x i slots i all b grow → i {
    ? & & g_lm_reserve_lent > g_lm_reserve 0 grow {} { ^ slots }
    : i per ( __lm_xc_per x )
    : ~ i n + slots / g_lm_reserve per
    ? > n all { = n all } {}
    ? < slots * . m n_expert_used . m n_moe { ^ n } {}
    : i a / n 2
    : i b - n * 2 . m n_expert
    ^ ? >= * per ? < a b a b g_lm_reserve n slots
}

// Will the routed experts be streamed through the expert cache — asked for,
// or because they do not fit the memory that is free now, whatever else
// takes some of it before they load?
@ __lm_xp_streamed inout LlmImpl m → b {
    : i all * . m n_moe . m n_expert
    ? | < all 1 ( __lm_split m ) { ^ F } {}
    ?? ( __lm_xc_shape m ) {
        T x → {
            ? | | == . x src XC_EXL3 > ( __lm_env_int `NURLLAMA_EXPERT_SLOTS` 0 ) 0 > ( __lm_env_int `NURLLAMA_EXPERT_CACHE` 0 ) 0 { ^ T } {}
            ^ > * all ( __lm_xc_per x ) ( __lm_xp_budget ( __lm_mem_free m ) . m ctx_grow )
        }
        F _ → { ^ F }
    }
}

// Do drafts pay? A verification reads the experts of every position it
// checks, the refused ones' too. Where most of the experts are on the device
// that is cheap beside a step of its own; where they are not, the step waits
// for twice the loads: Qwen4-35B-A3B Q8_0 with 57 % of its experts resident
// decodes a fifth faster with drafts, NemoChonk-Nano-95B with 35 % a fifth
// slower. So: when half of them will fit, beside the `later` bytes that are
// to go onto the device before them (__lm_drafts_later) and a context that
// `grows` or not.
@ __lm_drafts_pay inout LlmImpl m i later b grows → b {
    : i all * . m n_moe . m n_expert
    ? | | g_lm_mtp_asked < all 1 ( __lm_split m ) { ^ T } {}
    ?? ( __lm_xc_shape m ) {
        T x → {
            // (as many slots as __lm_experts will make, or was told to)
            : i forced ( __lm_env_int `NURLLAMA_EXPERT_SLOTS` 0 )
            ? > forced 0 { ^ >= * 2 forced all } {}
            : i mib ( __lm_env_int `NURLLAMA_EXPERT_CACHE` 0 )
            : i free ( __lm_mem_free m )
            // (a backend that cannot say how much is free holds them whole)
            ? & == mib 0 <= free 0 { ^ T } {}
            // (`later` is a bound: where it takes everything, experts that
            // fit what is free now may still go up whole — the load finds
            // out, and does without the block if it must — but streamed ones
            // have no room worth the block)
            ? & == mib 0 <= free later { ^ <= * all ( __lm_xc_per x ) free } {}
            : i room ? > mib 0 * mib 1048576 ( __lm_xp_budget - free later grows )
            : i fit0 / room ( __lm_xc_per x )
            : i fit ? > mib 0 fit0 ( __lm_xc_lending m x fit0 all grows )
            ? ( _lm_verbose ) {
                : String fm ( string_from `[nurllama] experts beside an MTP block: about ` )
                ( string_push_int fm fit ) ( string_push_str fm ` of ` ) ( string_push_int fm all )
                ( nurl_eprintln ( string_data fm ) )
            } {}
            ^ >= * 2 fit all
        }
        F _ → { ^ T }
    }
}

// What goes onto the device between the MTP block's turn and the experts':
// the block — of the file `mtpf`, or the model's own — the context's rows (as
// f16: a bound for q8 and q4), the activations of a prefill chunk.
@ __lm_drafts_later inout LlmImpl m Gguf gg s mtpf b ctx_max b grows → i {
    : ~ i b * 640 1048576
    ? > ( nurl_str_len mtpf ) 0 { ?? ( gguf_open mtpf ) { T g → { = b + b ( __lm_layers_bytes g 0 ) } F _ → {} } } { = b + b ( __lm_layers_bytes gg . m n_layer ) }
    : i pos ? grows LM_CTX_GROW0 ? ctx_max LM_XC_CTX . m n_ctx
    : ~ i L 0
    ~ < L . m n_layer {
        ? ( __lm_lin m L ) {} { = b + b * * 4 pos ( __lm_l_kvd m L ) }
        = L + L 1
    }
    ^ b
}

// The bytes of the tensors of `gg`'s layers from `L0` on.
@ __lm_layers_bytes Gguf gg i L0 → i {
    : ~ i b 0
    : ~ i j 0
    ~ < j ( gguf_n_tensors gg ) {
        : GgufTensor t ( __lm_tensor gg j )
        ? >= ( __lm_tensor_layer . t name ) L0 { = b + b ? > . t nbytes 0 . t nbytes 0 } {}
        = j + j 1
    }
    ^ b
}

// The routed experts of every MoE layer: whole when they fit, else the
// expert cache (see above). Runs once the rest of the model is up, so what
// is free is what they can have.
@ __lm_experts inout LlmImpl m → !v String {
    : Gguf gg ( Gguf_share . m gg )
    : i nl . m n_layer
    : i ne . m n_expert
    : i L0 . m first_dense
    : i nmoe . m n_moe
    ? < nmoe 1 { ^ @ !v String { T 0 } } {}
    : LmXcShape x ?? ( __lm_xc_shape m ) { T x0 → x0 F e → { ^ @ !v String { F e } } }
    : b fused . x fused
    : i src . x src
    = . m xp_fused fused
    = . m xp_rstride ? fused * 2 . m moe_ff . m moe_ff
    : i per ( __lm_xc_per x )
    : i all * nmoe ne
    : i free ( __lm_mem_free m )
    : ~ i budget ( __lm_xp_budget free . m ctx_grow )
    : i forced ( __lm_env_int `NURLLAMA_EXPERT_SLOTS` 0 )
    : i mib ( __lm_env_int `NURLLAMA_EXPERT_CACHE` 0 )
    // (the expert cache is one device's: asked for beside a split the user
    // chose, it is refused, not ignored — an automatic split never takes
    // one, __lm_devplan)
    ? & ( __lm_split m ) | > forced 0 > mib 0 {
        ^ @ !v String { F ( string_from `nurllama: NURLLAMA_EXPERT_CACHE / NURLLAMA_EXPERT_SLOTS stream the routed experts through one device's cache, and a model split across devices keeps them whole on their layers' devices — unset them, or run this model on one device (--gpus N)` ) }
    } {}
    ? > mib 0 { = budget * mib 1048576 } {}
    : ~ i slots ( __lm_xc_slots x all budget forced )
    ? > forced 0 {} {
        // they all fit: up whole, as any weight (EXL3 still per expert) —
        // across a split always, each layer's on its own device (the split
        // was sized with them)
        ? & != src XC_EXL3 | ( __lm_split m ) & == mib 0 <= * all per budget {
            : ~ i L L0
            ~ < L nl {
                ? ( __lm_is_moe m L ) {} { = L + L 1 continue }
                ( __lm_dev_use m ( __lm_ldev m L ) )
                ? ( __lm_xp_whole m gg L fused ) {} {
                    ( __lm_dev_use m 0 )
                    ^ @ !v String { F ( string_from ? . m alloc_failed `nurllama: out of device memory while loading the experts` `nurllama: a MoE layer's routed experts did not load` ) }
                }
                = L + L 1
            }
            ( __lm_dev_use m 0 )
            ^ @ !v String { T 0 }
        } {}
        // (the expert cache is one device's: a split model's experts are
        // its layers', on their devices, whole)
        ? ( __lm_split m ) {
            ^ @ !v String { F ( string_from `nurllama: a model split across devices keeps its routed experts whole on their layers' devices — EXL3 experts and NURLLAMA_EXPERT_CACHE stream through one device's cache; run this model on one device (--gpus N)` ) }
        } {}
        ? == mib 0 { = slots ( __lm_xc_lending m x slots all . m ctx_grow ) } {}
        ? < slots . m n_expert_used {
            : String msg ( string_from `nurllama: the device has room for ` )
            ( string_push_int msg slots )
            ( string_push_str msg ` routed experts beside the rest of the model; a token needs ` )
            ( string_push_int msg . m n_expert_used )
            ( string_push_str msg ` (one is ` )
            ( string_push_int msg / per 1048576 )
            ( string_push_str msg ` MiB) — free device memory or set NURLLAMA_EXPERT_CACHE (MiB)` )
            ^ @ !v String { F msg }
        } {}
    }
    // the cache (__lm_xc_bytes counts what it takes)
    : ~ LmExp c ( xc_none )
    = . c on T
    = . c src src
    = . c batched . x batched
    ( xc_tables c slots * nl ne )
    ( xc_layers c ne nl )
    : ~ i Lx 0
    ~ < Lx nl { ? ( __lm_is_moe m Lx ) { ( xc_moe_layer c Lx ) } {} = Lx + Lx 1 }
    : ~ i p 0
    ~ < p . m xp_np {
        : i sb ( vec_at [i] . x stride p )
        // (a growing context's cache is a growable buffer: it gives slots
        // back from its end when the context needs the memory)
        : GkBuf blk ? . m ctx_grow ( __lm_xc_vpool m * slots sb ) ( __lm_block m * slots sb )
        ? ( gk_buf_ok blk ) {} { ^ @ !v String { F ( string_from `nurllama: out of device memory for the expert cache — lower NURLLAMA_EXPERT_CACHE` ) } }
        ( vec_push [i] . c stride sb )
        ( vec_push [i] . c sstride ( vec_at [i] . x sstride p ) )
        : i ssb * 2 * slots ( vec_at [i] . x sstride p )
        ? > ssb 0 {
            : GkBuf sblk ( __lm_block m ssb )
            ? ( gk_buf_ok sblk ) {} { ^ @ !v String { F ( string_from `nurllama: out of device memory for the expert cache — lower NURLLAMA_EXPERT_CACHE` ) } }
            ( vec_push [GkBuf] . c spool sblk )
        } { ( vec_push [GkBuf] . c spool ( gk_buf_none GK_F32 ) ) }
        // batched: the slots as one stack of the layers' (one) type
        : ~ i gtp 0
        ? == src XC_GGUF {
            : GgufTensor t ( __lm_tensor gg ( gguf_find_tensor gg ( string_data ( __lm_tname L0 ( __lm_xp_gguf fused ( __lm_xp_kind m p ) ) ) ) ) )
            = gtp ? ( _lm_native . t gtype . t d0 ) . t gtype 0
            // (behind a ReLU² most of a down projection's columns are not
            // needed: it lies by columns, downkern.nu)
            ? & & & . . m nc on . c batched ! fused == p - . m xp_np 1 {
                ? ( lk_cols_ok . m kit gtp . m moe_d . m moe_ff ) { = gtp LK_MX4_COLS } {}
            } {}
        } {}
        ( vec_push [LkW] . c poolw ( lk_w_at blk 0 gtp * slots sb ) )
        ( vec_push [i] . c pgt gtp )
        ( vec_push [GkBuf] . c pool blk )
        = p + p 1
    }
    = . c stage ( __lm_block m * LM_XC_STAGE ( __lm_xc_stage x ) )
    = . c sst ( __lm_xc_stage x )
    // batched: the expert → slot table in memory the host writes and the
    // kernels read, and each layer's answer in a decode step (__lm_moe_drs)
    ? . c batched {
        : i nk * nl ne
        : i nsa * + LM_MTP_MAX 1 . m n_expert_used
        ? != 0 ( nurl_str_eq ( gk_backend . m kit ) `cuda` ) {
            // (a layer's answer: its slots and where its down projections are)
            = . c askh ( gk_pinned . m kit * 8 + * 2 nk * 3 * nl nsa )
            = . c atd ( gk_pinned_buf . m kit . c askh 0 nk GK_I64 )
            = . c idsh ( gk_pinned_buf . m kit . c askh * 8 nk * nl nsa GK_I64 )
            = . c sloth ( gk_pinned_buf . m kit . c askh * 8 + nk * nl nsa * * 2 nl nsa GK_I64 )
            = . c dtd ( gk_pinned_buf . m kit . c askh * 8 + nk * 3 * nl nsa nk GK_I64 )
        } {}
        = . c slotd ( gk_buf_view_as ( __lm_block m * nsa 16 ) 0 * 2 nsa GK_I64 )
        = . c esld ( gk_buf_view_as ( __lm_block m * ne 8 ) 0 ne GK_I64 )
        ? & & ( gk_buf_ok . c idsh ) ( gk_buf_ok . c sloth ) ( gk_buf_ok . c dtd ) {} { = . c atd ( gk_buf_none GK_I64 ) }
    } {}
    ? == src XC_EXL3 {
        ? . m exl3_on {} {
            = . m exl3 ( exl3_luts . m kit )
            = . m exl3_on T
        }
        = . c aux ( __lm_scratch m + ( lk_exl3_pad . m n_embd ) ( lk_exl3_pad . m moe_ff ) )
    } {}
    ? . m alloc_failed { ^ @ !v String { F ( string_from `nurllama: out of device memory for the expert cache — lower NURLLAMA_EXPERT_CACHE` ) } } {}
    = . m xc c
    ( __lm_xd_setup m all )
    ( __lm_ram_setup m all )
    ( __lm_late_setup m all )
    ?? ( env_get `NURLLAMA_VERBOSE` ) {
        T v → {
            : String msg ( string_from `[nurllama] routed experts: ` )
            ( string_push_int msg slots )
            ( string_push_str msg ` of ` )
            ( string_push_int msg all )
            ( string_push_str msg ` on the device (` )
            ( string_push_int msg / * slots per 1048576 )
            ( string_push_str msg ` MiB), ` )
            ? > . . . m xc ram nmax 0 {
                ( string_push_str msg `up to ` )
                ( string_push_int msg . . . m xc ram nmax )
                ( string_push_str msg ` in RAM (` )
                ( string_push_int msg / * . . . m xc ram nmax . . . m xc ram per 1048576 )
                ( string_push_str msg ` MiB), ` )
            } {}
            ( string_push_str msg `the rest loaded on demand` )
            ( nurl_eprintln ( string_data msg ) )
        }
        F → {}
    }
    ^ @ !v String { T 0 }
}

// Layer L's routed experts up whole, as any weight (onto the current
// device): its three stacks — of `fused`, gemma4's one [gate | up] stack,
// two views. F when one did not load.
@ __lm_xp_whole inout LlmImpl m Gguf gg i L b fused → b {
    ? fused {
        // two views of the one stack: the up view ff rows in
        : LkW gu ( __lm_upload m gg ( string_data ( __lm_tname L `ffn_gate_up_exps.weight` ) ) )
        : i urb ( __lm_row_bytes . gu gt . m n_embd )
        : b _g ( vec_set [LmW] . m gate_exps L @ LmW { ( mem_dup gu ) 0 } )
        : b _u ( vec_set [LmW] . m up_exps L @ LmW { gu * . m moe_ff urb } )
    } {
        ? == . m xp_np 3 { : b _g ( vec_set [LmW] . m gate_exps L ( __lm_upload_layer m gg L `ffn_gate_exps.weight` ) ) } {}
        : b _u ( vec_set [LmW] . m up_exps L ( __lm_upload_layer m gg L `ffn_up_exps.weight` ) )
    }
    : b _d ( vec_set [LmW] . m down_exps L ( __lm_upload_layer m gg L `ffn_down_exps.weight` ) )
    ^ & & | < . m xp_np 3 ( __lm_w_ok ( vec_at [LmW] . m gate_exps L ) ) ( __lm_w_ok ( vec_at [LmW] . m up_exps L ) ) ( __lm_w_ok ( vec_at [LmW] . m down_exps L ) )
}

// Load layer L's expert e into slot s: its projections, each in the
// form the slot holds. F (and a word on stderr) when the file fails it.
@ __lm_xp_load inout LlmImpl m i L i e i s → b {
    : i t0 ( monotonic_ns )
    : Gguf gg ( Gguf_share . m gg )
    : ~ b ok T
    : ~ i p 0
    ~ & ok < p . m xp_np {
        = ok ( __lm_xp_load1 m gg L e p s )
        = p + p 1
    }
    = . . m xc load_ns + . . m xc load_ns - ( monotonic_ns ) t0
    ? ok {} {
        : String msg ( string_from `nurllama: routed expert ` )
        ( string_push_int msg e )
        ( string_push_str msg ` of layer ` )
        ( string_push_int msg L )
        ( string_push_str msg ` did not load` )
        ( nurl_eprintln ( string_data msg ) )
    }
    ^ ok
}

@ __lm_xp_load1 inout LlmImpl m Gguf gg i L i e i p i s → b {
    : GpuKit kit . m kit
    : i rows ( __lm_xp_rows m p )
    : i cols ( __lm_xp_cols m p )
    : i sb ( vec_at [i] . . m xc stride p )
    : i off * s sb
    : i src . . m xc src
    ? == src XC_EXL3 {
        : StSet ss ?? . m st { T s0 → s0 F → { ^ F } }
        : String pre ( __lm_xp_prefix L e p )
        // stored at its padded widths (lk_exl3_pad)
        ?? ( exl3_host ss ( string_data pre ) ( lk_exl3_pad cols ) ( lk_exl3_pad rows ) ) {
            T hx → {
                : i nq ( vec_len [u] . hx q )
                : i nh / ( vec_len [u] . hx h ) 2
                ? | > nq sb > nh ( vec_at [i] . . m xc sstride p ) { ^ F } {}
                : GkBBuf q ( gk_bbuf_of ( vec_at [GkBuf] . . m xc pool p ) off nq )
                : GkHBuf h ( gk_hbuf_of ( vec_at [GkBuf] . . m xc spool p ) * * s ( vec_at [i] . . m xc sstride p ) 2 nh F )
                ? & ( gk_bbuf_upload_bytes kit q ( slice_from_vec [u] . hx q ) ) ( gk_hbuf_upload_bytes kit h ( slice_from_vec [u] . hx h ) ) {} { ^ F }
                = . . m xc load_bytes + . . m xc load_bytes + nq * 2 nh
                : i cb / - . hx gt LK_EXL3 100
                : GkBuf lut ? == cb 2 . . m exl3 cb2 ? == cb 1 . . m exl3 cb1 . . m exl3 cb0
                : b _w ( vec_set [LkW] . . m xc slotw + * s 3 p @ LkW { . hx gt q lut h . . m xc aux } )
                ^ T
            }
            F msg → {
                ( nurl_eprintln ( string_data msg ) )
                ^ F
            }
        }
    } {}
    : i nf * rows cols
    ? == src XC_ST {
        // a checkpoint's expert as f32: its own tensor, or its part of
        // transformers 5's fused gate_up_proj / down_proj
        : StSet ss ?? . m st { T s0 → s0 F → { ^ F } }
        : String pre ( __lm_xp_prefix L e p )
        ( string_push_str pre `.weight` )
        : ~ i h ( stset_find ss ( string_data pre ) )
        : ~ i first 0
        ? < h 0 {
            : String fn ( string_from `model.layers.` )
            ( string_push_int fn L )
            ( string_push_str fn ? == p 2 `.mlp.experts.down_proj` `.mlp.experts.gate_up_proj` )
            = h ( stset_find ss ( string_data fn ) )
            = first ? == p 2 * e nf + * * e 2 nf ? == p 1 nf 0
        } {}
        ? < h 0 { ^ F } {}
        ?? ( stset_dequant_range ss h first nf ) {
            T raw → { ^ ( __lm_xp_put m raw s p ) }
            F _ → { ^ F }
        }
    } {}
    // a GGUF stack: the expert's range of it (of a fused [gate | up]
    // stack, the half that is projection p)
    : b fz & . m xp_fused < p 2
    : i ti ( gguf_find_tensor gg ( string_data ( __lm_tname L ( __lm_xp_gguf . m xp_fused ( __lm_xp_kind m p ) ) ) ) )
    ? < ti 0 { ^ F } {}
    : GgufTensor t ( __lm_tensor gg ti )
    : i gt . t gtype
    ? ( _lm_native gt cols ) {} {
        ?? ( gguf_dequant_range gg ti ? fz + * * e 2 nf ? == p 1 nf 0 * e nf nf ) {
            T raw → { ^ ( __lm_xp_put m raw s p ) }
            F _ → { ^ F }
        }
    }
    : i nbx / . t nbytes . m n_expert
    : i nbe ? fz / nbx 2 nbx
    ? > nbe sb { ^ F } {}
    : ( Slice u ) bytes ( slice_window [u] ( gguf_tensor_bytes gg t ) + * e nbx ? & fz == p 1 nbe 0 nbe )
    : GkBuf pool ( vec_at [GkBuf] . . m xc pool p )
    = . . m xc load_bytes + . . m xc load_bytes nbe
    ? & ( lk_repacked gt ) == % cols 32 0 {
        // q8_0, mxfp4: up as it is stored, then repacked into the slot (the
        // layout their kernels read — __lm_upload)
        : GkBuf stg . . m xc stage
        ? ( gk_hbuf_upload_bytes kit ( gk_hbuf_of stg 0 / nbe 2 F ) bytes ) {} { ^ F }
        : ~ ( Vec GkLaunch ) rp ( vec_new [GkLaunch] )
        : b ok & ( lk_repack kit ( __lm_xc_type m p gt ) ( gk_bbuf_of stg 0 nbe ) ( gk_bbuf_of pool off nbe ) / cols 32 / nbe ( gguf_type_size gt ) rp ) ( lk_run rp )
        : b _s ( gk_sync kit )
        ? ok {} { ^ F }
    } {
        ? ( gk_hbuf_upload_bytes kit ( gk_hbuf_of pool off / nbe 2 F ) bytes ) {} { ^ F }
    }
    : b _w ( vec_set [LkW] . . m xc slotw + * s 3 p ( lk_w_at pool off ( __lm_xc_type m p gt ) nbe ) )
    // (on the device: the expert's pages leave the resident set)
    ( gguf_tensor_dontneed gg t + * e nbx ? & fz == p 1 nbe 0 nbe )
    ^ T
}

// How a slot holds projection `p` of an expert the file has as `gt`: that
// (layers need not agree), or by columns, which every layer's is then.
@ __lm_xc_type LlmImpl m i p i gt → i { ^ ? == ( vec_at [i] . . m xc pgt p ) LK_MX4_COLS LK_MX4_COLS gt }

// Slots ss after a failed load into them: whatever they held is gone (the
// load may have written part of the new expert), so nothing maps to them.
@ __lm_xc_drop inout LlmImpl m ( Vec i ) ss → v {
    : ~ i k 0
    ~ < k ( vec_len [i] ss ) { ( xc_unbind . m xc ( vec_at [i] ss k ) ) = k + k 1 }
    ? ( gk_buf_ok . . m xc atd ) { ( __lm_xc_sync_at m ) } {}
}

// ── the experts' second level in RAM (experts.nu: XcRam) ─────────────────

// The RAM the system keeps whatever this level would like: an eighth of the
// machine's, at least 2 GiB — available memory (the page cache's included)
// for everything else that runs here.
@ __lm_ram_reserve → i {
    : i t ?? ( sys_mem_total ) { T x → / x 8 F → 0 }
    ^ ? > t 2147483648 t 2147483648
}

// The second level sized for a cache just made, of `all` experts: a place
// for each the device does not hold and, of those it does, for as many as
// one layer can ask for at once and a quarter more — the clean slots a load
// goes to — or for every expert where RAM has the room, so that none is
// ever copied back. Only where the device copies to and from page-locked
// memory by itself (CUDA) and a layer runs over the slots. NURLLAMA_EXPERT_RAM
// = MiB sets it (0: none — the page cache is the second level).
@ __lm_ram_setup inout LlmImpl m i all → v {
    // (asked for by its size, the CPU backend has one too: its copies are
    // memcpys — the tests')
    ? & == 0 ( nurl_str_eq ( gk_backend . m kit ) `cuda` ) < ( __lm_env_int0 `NURLLAMA_EXPERT_RAM` ) 1 { ^ } {}
    ? . . m xc batched {} { ^ }
    ? == . . m xc src XC_EXL3 { ^ } {}
    : ~ i per 0
    : ~ i p 0
    ~ < p . m xp_np {
        : i sb ( vec_at [i] . . m xc stride p )
        ? != % sb 4 0 { ^ } {}
        = per + per sb
        = p + p 1
    }
    ? < per 1 { ^ } {}
    : i n ( __lm_ram_target m all per 0 )
    // (too few to keep a layer's loads clean: not worth its memory)
    ? < n * 2 ( __lm_ram_clean m ) { ^ } {}
    // (its memory comes in pieces of 64 MiB, or whole where that is less, no
    // piece past the size it may have: the first now, the rest from a
    // thread while the model gets to work)
    : i grain / 67108864 per
    : i g ? < grain n ? < grain 1 1 grain n
    ( xc_ram_tables . m xc per * / n g g g * . m n_layer . m n_expert )
    : GpuPinned mem ( gk_pinned . m kit * . . . m xc ram grain per )
    ? ( gpu_pinned_ok mem ) { ( __lm_ram_chunk m mem ) } {
        = . . . m xc ram nmax 0
        = . . . m xc ram per 0
        ^
    }
    ( __lm_ram_fill m )
}

// May slots be late (experts.nu: XcLate)? With copies in RAM and down
// projections by columns, a decode step replayed as graphs over tables the
// host keeps.
@ __lm_late_setup inout LlmImpl m i all → v {
    ? | | . . . m xc late on == . . . m xc ram nmax 0 ! ( gk_buf_ok . . m xc atd ) { ^ } {}
    ? | != . m xp_np 2 != ( vec_at [i] . . m xc pgt 1 ) LK_MX4_COLS { ^ } {}
    : i grain . . . m xc ram grain
    : GkPieces t ( gk_pieces . m kit + / all grain 1 * grain . . . m xc ram per )
    ? ( gk_pieces_ok t ) {} { ^ }
    : ~ i k 0
    ~ < k ( vec_len [GpuPinned] . . . m xc ram mem ) {
        ? ( gk_pieces_put t k ( gpu_pinned_share ( vec_at [GpuPinned] . . . m xc ram mem k ) ) ) {} { ^ }
        = k + k 1
    }
    ( xc_late_on . m xc t )
    // (a plan kept maps the slots alone)
    ( vec_clear [LmPlan] . m plans )
    = . . m xc dirty T
    ( __lm_xc_sync_at m )
}

// Start readying memory for the places the level may have and has not: on a
// thread, a chunk at a time, while the machine has it to give.
@ __lm_ram_fill inout LlmImpl m → v {
    : i grain . . . m xc ram grain
    : i more - . . . m xc ram nmax ( vec_len [i] . . . m xc ram key )
    ? < more 1 { ^ } {}
    // (one at work, or its chunks not all taken yet)
    ?? ( vec_get [XcFill] . . . m xc ram fill 0 ) {
        T f → { ? ( xc_fill_busy f ) { ^ } {} }
        F → {}
    }
    ( vec_clear [XcFill] . . . m xc ram fill )
    : i n / more grain
    ? < n 1 { ^ } {}
    : i bytes * grain . . . m xc ram per
    : i keep ( __lm_ram_reserve )
    : ( Vec GpuKit ) kits ( vec_new [GpuKit] )
    ( vec_push [GpuKit] kits ( GpuKit_share . m kit ) )
    : ( Locked XcReady ) box ( locked_new [XcReady] @ XcReady { kits ( vec_new [GpuPinned] ) F F } )
    : ( Locked XcReady ) mine ( Locked_share [XcReady] box )
    : ( @ v ) body \ → v {
        ( xc_fill_run mine n bytes keep )
        ( locked_update [XcReady] mine \ inout XcReady r → v { = . r done T } )
    }
    // (no thread to be had: the level stays as it is)
    ?? ( thread_spawn_owned body ) {
        T th → {
            ( thread_detach th )
            ( vec_push [XcFill] . . . m xc ram fill @ XcFill { box } )
        }
        F _ → {}
    }
}

// The clean slots the level is sized to keep: as many as one layer can ask
// for at once and a quarter more.
@ __lm_ram_clean LlmImpl m → i { ^ + . m n_expert / . m n_expert 4 }

// The places the level should have, of `per` bytes, for `all` experts and
// the slots the device has now less `lent`, about to go to something else.
@ __lm_ram_target LlmImpl m i all i per i lent → i {
    : i avail ?? ( sys_mem_available ) { T x → x F → 0 }
    // (what it holds already is not in what is available)
    : ~ i room + ( vec_len [i] . . . m xc ram key ) / - avail ( __lm_ram_reserve ) per
    // (a size asked for is a bound, not a claim on memory others use)
    : i mib ( __lm_env_int0 `NURLLAMA_EXPERT_RAM` )
    ? & >= mib 0 < / * mib 1048576 per room { = room / * mib 1048576 per } {}
    : i want ? >= room all all + - all - ( xc_room . m xc ) lent ( __lm_ram_clean m )
    : i n ? < want room want room
    ^ ? > n all all ? < n 0 0 n
}

// The transfers out of the device that are under way, waited for: each copy
// is in its place, and every slot whole (__lm_late_all).
@ __lm_ram_join inout LlmImpl m → v {
    ( __lm_late_all m )
    ( __lm_ram_join1 m )
}

// … for a decode step, which takes late slots as they are.
@ __lm_ram_join1 inout LlmImpl m → v {
    ? == ( vec_len [GkXfer] . . . m xc ram wb ) 0 { ^ } {}
    : ~ b ok T
    : ~ i j 0
    ~ < j ( vec_len [GkXfer] . . . m xc ram wb ) {
        ?? ( vec_get [GkXfer] . . . m xc ram wb j ) { T x → { = ok & ok ( gk_xfer_wait x ) } F → {} }
        = j + j 1
    }
    ( vec_clear [GkXfer] . . . m xc ram wb )
    ( xc_ram_kept . m xc ok )
}

// A chunk of places more, and for the kernels that read copies.
@ __lm_ram_chunk inout LlmImpl m sink GpuPinned mem → v {
    ? . . . m xc late on {
        // (one they do not find: no slot is late from here on)
        ? ( gk_pieces_put ( vec_at [GkPieces] . . . m xc late pcs 0 ) ( vec_len [GpuPinned] . . . m xc ram mem ) mem ) {} { = . . . m xc late shut T }
    } {}
    ( xc_ram_chunk . m xc mem )
}

// The last one's memory given back: no slot is late (__lm_ram_join). F, and
// it stays, when the device still finds it.
@ __lm_ram_unchunk inout LlmImpl m → b {
    ? . . . m xc late on {
        ? ( gk_pieces_put ( vec_at [GkPieces] . . . m xc late pcs 0 ) - ( vec_len [GpuPinned] . . . m xc ram mem ) 1 ( gpu_pinned_none ) ) {} { ^ F }
    } {}
    ( xc_ram_unchunk . m xc )
    ^ T
}

// A chunk more of places, if one is ready (__lm_ram_fill); F when not.
@ __lm_ram_grow inout LlmImpl m → b {
    ? >= ( vec_len [i] . . . m xc ram key ) . . . m xc ram nmax { ^ F } {}
    ?? ( vec_get [XcFill] . . . m xc ram fill 0 ) {
        T f → {
            ?? ( xc_fill_take f ) {
                T mem → {
                    ( __lm_ram_chunk m mem )
                    ^ T
                }
                F → {}
            }
        }
        F → {}
    }
    ^ F
}

// … for a caller that reads its prompt another way than llm_prefill
// (a diffusion model's blocks, diffuse.nu).
@ llm_ram_tend Llm h → v { ( __lm_with h \ inout LlmImpl m → v { ( __lm_ram_tend m ) } ) }

// Once a prompt, the page-locked memory follows the machine's: given back
// while less than half of what the system should keep is left — other
// programs came to need it — the second level's a chunk at a time, then the
// direct reads' buffers; and had again, those first, when they are done
// with it.
@ __lm_ram_tend inout LlmImpl m → v {
    : i all * . m n_moe . m n_expert
    ? . . . m xc xd short { ( __lm_xd_setup m all ) } {}
    ( __lm_ram_size m all 0 )
    ( __lm_xd_shed m / ( __lm_ram_reserve ) 2 )
}

// The second level sized again, `lent` of the device's slots about to go.
@ __lm_ram_size inout LlmImpl m i all i lent → v {
    : i per . . . m xc ram per
    // (it has none yet: the machine had no memory to give when the model was
    // loaded, or the level is not for this model or not wanted)
    ? == per 0 {
        ? . . m xc on {
            ( __lm_ram_setup m all )
            ( __lm_late_setup m all )
        } {}
        ^
    } {}
    : i low / ( __lm_ram_reserve ) 2
    : ~ i avail ?? ( sys_mem_available ) { T x → x F → low }
    ? >= avail low {
        : i n ( __lm_ram_target m all per lent )
        : i g . . . m xc ram grain
        ? > n . . . m xc ram nmax { = . . . m xc ram nmax * / n g g } {}
        ( __lm_ram_fill m )
        ^
    } {}
    ( vec_clear [XcFill] . . . m xc ram fill )
    ( __lm_ram_join m )
    : ~ b gone T
    ~ & & gone < avail low > ( vec_len [GpuPinned] . . . m xc ram mem ) 0 {
        = gone ( __lm_ram_unchunk m )
        ? gone { = avail + avail * . . . m xc ram grain per } {}
    }
    = . . . m xc ram nmax ( vec_len [i] . . . m xc ram key )
}

// The copies between slot `s` and place `p` of RAM, a projection each, onto
// `q`.
@ __lm_ram_pair LlmImpl m i s i p ( Vec GkPinCopy ) q → v { ( __lm_ram_part m s p 0 . m xp_np q ) }

// … of the projections from `j0` up to `j1` alone.
@ __lm_ram_part LlmImpl m i s i p i j0 i j1 ( Vec GkPinCopy ) q → v {
    : i grain . . . m xc ram grain
    ?? ( vec_get [GpuPinned] . . . m xc ram mem / p grain ) {
        T mem → {
            : ~ i off * % p grain . . . m xc ram per
            : ~ i j 0
            ~ < j . m xp_np {
                : i sb ( vec_at [i] . . m xc stride j )
                ? & >= j j0 < j j1 { ( vec_push [GkPinCopy] q @ GkPinCopy { ( gk_buf_view ( vec_at [GkBuf] . . m xc pool j ) / * s sb 4 / sb 4 ) ( gpu_pinned_share mem ) off } ) } {}
                = off + off sb
                = j + j 1
            }
        }
        F → {}
    }
}

// The repacks of experts just staged. From here on the turn's transfers go
// behind the work submitted: the next batch's upload is over the block these
// read.
@ __lm_repack_run inout LlmImpl m ( Vec GkLaunch ) rp → b {
    = . . m xc beside F
    ^ ( lk_run rp )
}

// A transfer of the host's turn: behind the work submitted so far, or — the
// device busy with a layer's mixer (`beside`), which touches no slot —
// behind the layer's answer alone.
@ __lm_xfer inout LlmImpl m sink ( Vec GkPinCopy ) ups sink ( Vec GkPinCopy ) dns → GkXfer {
    ? . . m xc beside {} { ^ ( gk_xfer . m kit ups dns ) }
    : GpuMark k ?? ( vec_get [GpuMark] . . m xc ask 0 ) { T k0 → ( gpu_mark_share k0 ) F → ( gk_mark . m kit ) }
    ^ ( gk_xfer_after . m kit k ups dns )
}

// Before the slots of `ss` are loaded into: those whose expert has no copy
// are copied out, as far as there are places worth giving them
// (xc_ram_saves; `spare`: places nobody needs), beside the uploads `ups`.
// Started only: `ups` are on the device and the slots may be written once
// __lm_ram_done says T.
@ __lm_ram_start inout LlmImpl m ( Vec i ) ss sink ( Vec GkPinCopy ) ups b spare → GkXfer {
    : ( Vec GkPinCopy ) dns ( vec_new [GkPinCopy] )
    : ( Vec i ) sp ( __lm_ram_places m ss spare )
    : ~ i j 0
    ~ < j ( vec_len [i] sp ) {
        ( __lm_ram_out m ( vec_at [i] sp j ) ( vec_at [i] sp + j 1 ) dns )
        = j + j 2
    }
    ^ ( __lm_xfer m ups dns )
}

// The copy of slot `s`'s expert to place `p`, onto `dns`.
@ __lm_ram_out inout LlmImpl m i s i p ( Vec GkPinCopy ) dns → v {
    ( xc_ram_leaving . m xc ( vec_at [i] . . m xc key s ) p )
    ( __lm_ram_pair m s p dns )
}

// The slots of `ss` whose expert has no copy and gets one, each followed by
// its place (xc_ram_saves).
@ __lm_ram_places inout LlmImpl m ( Vec i ) ss b spare → ( Vec i ) {
    : ( Vec i ) dirty ( vec_new [i] )
    ? == . . . m xc ram nmax 0 { ^ dirty } {}
    : ~ i j 0
    ~ < j ( vec_len [i] ss ) {
        : i s ( vec_at [i] ss j )
        : i k ( vec_at [i] . . m xc key s )
        ? & >= k 0 == ( xc_ram_at . m xc k ) -1 { ( vec_push [i] dirty s ) } {}
        = j + j 1
    }
    : i nd ( vec_len [i] dirty )
    ? == nd 0 { ^ dirty } {}
    : ~ b more T
    ~ & more < ( vec_len [i] . . . m xc ram free ) nd { = more ( __lm_ram_grow m ) }
    ^ ( xc_ram_saves . m xc dirty spare )
}

@ __lm_ram_done inout LlmImpl m sink GkXfer x → b {
    : b ok ( gk_xfer_wait x )
    ? > ( vec_len [i] . . . m xc ram wbk ) 0 {
        ( vec_push [GkXfer] . . . m xc ram wb x )
        ( __lm_ram_join1 m )
    } {}
    ^ ok
}

// `n` experts of a layer-major prefill's layer L came to the device, and the
// next layer will want about as many slots: what those hold is copied out
// beside this layer's kernels (joined before slots are chosen again), not
// between two layers with the device waiting.
@ __lm_ram_ahead inout LlmImpl m i L i n → v {
    ? | | == n 0 == . . . m xc ram nmax 0 >= + L 1 . m n_layer { ^ } {}
    : ( Vec i ) sp ( xc_ahead . m xc n )
    : ( Vec i ) vs ( vec_new [i] )
    : ~ i j 0
    ~ < j ( vec_len [i] sp ) { ( vec_push [i] vs ( vec_at [i] sp j ) ) = j + j 2 }
    : GkXfer x ( __lm_ram_start m vs ( vec_new [GkPinCopy] ) T )
    ? > ( vec_len [i] . . . m xc ram wbk ) 0 { ( vec_push [GkXfer] . . . m xc ram wb x ) } {}
    ( xc_ahead_over . m xc sp )
}

// Experts `les` of layer L are on the device now, the last that will leave
// it: as many of the coldest slots whose experts have no copy are copied
// out beside the kernels from here on (joined at the next step's first
// miss), to the places of `les`' own copies: the clean slots stay the
// coldest ones. (With places for every expert no copy is ever given up.)
// The step after takes those slots with nothing to save.
@ __lm_ram_swap inout LlmImpl m i L ( Vec i ) les → v {
    : ( Vec i ) ks ( vec_new [i] )
    : ~ i a 0
    ~ < a ( vec_len [i] les ) { ( vec_push [i] ks + * L . m n_expert ( vec_at [i] les a ) ) = a + a 1 }
    ( __lm_ram_swap_for m ks )
}

@ __lm_ram_swap_for inout LlmImpl m ( Vec i ) ks → v {
    : b whole >= . . . m xc ram nmax * . m n_moe . m n_expert
    : ( Vec GkPinCopy ) dns ( vec_new [GkPinCopy] )
    : ~ i a 0
    ~ < a ( vec_len [i] ks ) {
        : i s ( xc_step_dirty . m xc )
        ? >= s 0 {
            : ~ i p ? whole -1 ( xc_ram_take . m xc ( vec_at [i] ks a ) )
            // (it came from the file: a place nothing has)
            ? & < p 0 == ( vec_len [i] . . . m xc ram free ) 0 { : b _g ( __lm_ram_grow m ) } {}
            ? < p 0 { = p ?? ( vec_pop [i] . . . m xc ram free ) { T x → x F → -1 } } {}
            ? >= p 0 {
                ( xc_ram_leaving . m xc ( vec_at [i] . . m xc key s ) p )
                ( __lm_ram_pair m s p dns )
            } {}
        } {}
        = a + a 1
    }
    ? == ( vec_len [GkPinCopy] dns ) 0 { ^ } {}
    // (behind the uploads that read those places, if they are not over)
    ?? ( vec_get [GkXfer] . . m xc arr 0 ) {
        T x0 → { ( vec_push [GkXfer] . . . m xc ram wb ( gk_xfer_behind . m kit x0 ( vec_new [GkPinCopy] ) dns ) ) }
        F → { ( vec_push [GkXfer] . . . m xc ram wb ( __lm_xfer m ( vec_new [GkPinCopy] ) dns ) ) }
    }
}

// Experts `es` of layer L into slots `ss` (pinned, unbound): from their
// copies in RAM, and those that have none out of the file.
@ __lm_xp_fill inout LlmImpl m i L ( Vec i ) es ( Vec i ) ss → b {
    : i n ( vec_len [i] es )
    = . . . m xc late half F
    ? == n 0 { ^ T } {}
    ? == . . . m xc ram nmax 0 {
        ( __lm_xp_ask m L es )
        ^ ( __lm_xp_load_many m L es ss ( vec_new [XcRead] ) )
    } {}
    : i t0 ( monotonic_ns )
    // (none of these is on its way out: such an expert is on the device)
    : i base * L . m n_expert
    : ( Vec i ) fe ( vec_new [i] )
    : ( Vec i ) fs ( vec_new [i] )
    : ( Vec GkPinCopy ) now ( vec_new [GkPinCopy] )
    : ( Vec GkPinCopy ) later ( vec_new [GkPinCopy] )
    : ( Vec i ) dirty ( vec_new [i] )
    : ~ i j 0
    // a graph waits for them, all in RAM, their slots with nothing to save:
    // the up projections alone, the rest later (__lm_late_turn)
    : ~ b half & & . . m xc gated . . . m xc late on ! . . . m xc late shut
    ~ & half < j n {
        : i k ( vec_at [i] . . m xc key ( vec_at [i] ss j ) )
        = half & >= ( xc_ram_at . m xc + base ( vec_at [i] es j ) ) 0 | < k 0 >= ( xc_ram_at . m xc k ) 0
        = j + j 1
    }
    = . . . m xc late half half
    = j 0
    ~ < j n {
        : i e ( vec_at [i] es j )
        : i s ( vec_at [i] ss j )
        : i p ( xc_ram_at . m xc + base e )
        : i k ( vec_at [i] . . m xc key s )
        : b save & >= k 0 < ( xc_ram_at . m xc k ) 0
        ? save { ( vec_push [i] dirty s ) } {}
        ? >= p 0 {
            // (a slot to be saved first is loaded into after)
            ( xc_ram_wanted . m xc + base e )
            ? half { ( __lm_ram_part m s p 0 - . m xp_np 1 now ) } { ( __lm_ram_pair m s p ? save later now ) }
            = . . . m xc ram ins + . . . m xc ram ins 1
            // (the down projection counts when it is sent: __lm_late_start)
            = . . m xc load_bytes + . . m xc load_bytes - . . . m xc ram per ? half ( vec_at [i] . . m xc stride - . m xp_np 1 ) 0
        } {
            ( vec_push [i] fe e )
            ( vec_push [i] fs s )
        }
        = j + j 1
    }
    // (the disk reads while the bus is busy with the copies)
    ( __lm_xp_ask m L fe )
    : i w0 ( vec_len [i] . . . m xc ram wbk )
    : GkXfer x0 ( __lm_ram_start m dirty now F )
    // (what other slots' copies out are still under way for is not ours)
    : b outs > ( vec_len [i] . . . m xc ram wbk ) w0
    // all of them in RAM, into slots with nothing to save, and a graph to run
    // over them: it is what waits, on the device
    ? & & & . . m xc gated ! outs == ( vec_len [i] fe ) 0 == ( vec_len [GkPinCopy] later ) 0 {
        ? ( gk_graph_behind . m kit x0 ) {
            ( vec_push [GkXfer] . . m xc arr x0 )
            = j 0
            ~ < j n { ( vec_push [i] . . m xc arrs ( vec_at [i] ss j ) ) = j + j 1 }
            = . . m xc load_ns + . . m xc load_ns - ( monotonic_ns ) t0
            ^ T
        } {}
    } {}
    : ( Vec XcRead ) rd ( vec_new [XcRead] )
    ? > ( vec_len [PFile] . . . m xc xd files ) 0 { : i _j ( __lm_xd_more m L fe 0 ( vec_len [GpuPinned] . . . m xc xd buf ) rd ) } {}
    : ~ b ok ? outs ( __lm_ram_done m x0 ) ( gk_xfer_wait x0 )
    ? & ok > ( vec_len [GkPinCopy] later ) 0 {
        : GkXfer x ( __lm_xfer m later ( vec_new [GkPinCopy] ) )
        = ok ( gk_xfer_wait x )
    } {}
    = . . m xc load_ns + . . m xc load_ns - ( monotonic_ns ) t0
    ^ & ok ( __lm_xp_load_many m L fe fs rd )
}

// Every range of the file that experts `es` of layer L are in, asked for at
// once before the copies read them: the disk reads what is not in memory at
// its queue depth, not a page fault at a time (exactly the experts loaded —
// a guess at more cost a warm prefill four times its time, its reads
// pushing out pages it needed).
@ __lm_xp_ask LlmImpl m i L ( Vec i ) es → v {
    ? | == ( vec_len [i] es ) 0 != . . m xc src XC_GGUF { ^ } {}
    ? > ( vec_len [PFile] . . . m xc xd files ) 0 { ^ } {}
    : Gguf gg ( Gguf_share . m gg )
    : ~ i p 0
    ~ < p . m xp_np {
        : i ti ( gguf_find_tensor gg ( string_data ( __lm_tname L ( __lm_xp_gguf . m xp_fused ( __lm_xp_kind m p ) ) ) ) )
        ? >= ti 0 {
            : GgufTensor t ( __lm_tensor gg ti )
            : i nb / . t nbytes . m n_expert
            : ~ i j 0
            ~ < j ( vec_len [i] es ) {
                ( gguf_tensor_willneed gg t * ( vec_at [i] es j ) nb nb )
                = j + j 1
            }
        } {}
        = p + p 1
    }
}

// Layer L's expert stacks when they go up in batches, repacked on the
// device into the layout its type's kernels read (lk_repacked): a GGUF's
// q8_0 or mxfp4 tensors, one a projection, all held so. None otherwise. (Rows of whole
// blocks, and an expert's bytes in a stack whole floats.)
@ __lm_xp_rpk LlmImpl m i L → ( Vec GgufTensor ) {
    : ~ ( Vec GgufTensor ) ts ( vec_new [GgufTensor] )
    ? | != . . m xc src XC_GGUF . m xp_fused { ^ ts } {}
    : Gguf gg ( Gguf_share . m gg )
    : ~ i p 0
    ~ < p . m xp_np {
        : i ti ( gguf_find_tensor gg ( string_data ( __lm_tname L ( __lm_xp_gguf F ( __lm_xp_kind m p ) ) ) ) )
        ? < ti 0 { ^ ( vec_new [GgufTensor] ) } {}
        : GgufTensor t ( __lm_tensor gg ti )
        ? | | | ! ( lk_repacked . t gtype ) ! ( _lm_native . t gtype . t d0 ) != % . t d0 32 0 != % / . t nbytes . m n_expert 4 0 { ^ ( vec_new [GgufTensor] ) } {}
        ( vec_push [GgufTensor] ts t )
        = p + p 1
    }
    ^ ts
}

// The reads a batch has under way at once: enough for a disk to reach its
// rate (an NVMe one reads 1 MiB ranges as fast at 4 as at 16).
: i LM_XD_QD 4

// A batch's experts, and the batches there are buffers for: one going to the
// device while the others are read.
: i LM_XD_PER 16

: i LM_XD_BUFS 4

// Read the experts past the page cache from here on? Where the cache could
// not hold the `all` routed experts, a page kept is one another load pushes
// out: each read is then copied through it for nothing — three crossings of
// the memory bus, and a core — while a direct read lands in page-locked
// memory the device copies from. Where it can hold them, the cache makes
// the next start quick, and the mapping is read. NURLLAMA_EXPERT_DIRECT = 1
// or 0 decides instead. (The buffers come and go with the machine's memory
// after that: __lm_ram_tend.)
@ __lm_xd_setup inout LlmImpl m i all → v {
    : i say ( __lm_env_int0 `NURLLAMA_EXPERT_DIRECT` )
    ? == say 0 { ^ } {}
    : i L0 . m first_dense
    : ( Vec GgufTensor ) t0 ( __lm_xp_rpk m L0 )
    ? == ( vec_len [GgufTensor] t0 ) 0 { ^ } {}
    : ~ i big 0
    : ~ i per 0
    : ~ i q 0
    ~ < q . m xp_np {
        : i nb / . ( vec_at [GgufTensor] t0 q ) nbytes . m n_expert
        ? > nb big { = big nb } {}
        = per + per nb
        = q + q 1
    }
    // (a range's ends are rounded out to whole pages)
    : i pg PFILE_DIRECT_ALIGN
    : i piece * / + big - * 3 pg 1 pg pg
    : i bytes * * . m xp_np LM_XD_PER piece
    ? < say 1 {
        ? == 0 ( nurl_str_eq ( gk_backend . m kit ) `cuda` ) { ^ } {}
        // (nor where its buffers, page-locked, would take what the system
        // should keep: the mapping's pages it can take back)
        ?? ( sys_mem_available ) {
            T avail → {
                ? >= avail * all per { ^ } {}
                = . . . m xc xd short < - avail * LM_XD_BUFS bytes ( __lm_ram_reserve )
                ? . . . m xc xd short { ^ } {}
            }
            F → { ^ }
        }
    } {}
    // a handle for each file of a split model the experts are in
    : Gguf gg ( Gguf_share . m gg )
    : ( Vec PFile ) files ( vec_new [PFile] )
    : ~ i part 0
    : ~ i last 0
    ~ <= part last {
        : ~ b got F
        : ~ i j 0
        ~ < j ( gguf_n_tensors gg ) {
            : GgufTensor t ( __lm_tensor gg j )
            ? > . t part last { = last . t part } {}
            ? & ! got == . t part part {
                ?? ( gguf_tensor_direct gg t ) {
                    T f → {
                        ( vec_push [PFile] files f )
                        = got T
                    }
                    F → { ^ }
                }
            } {}
            = j + j 1
        }
        ? got {} { ^ }
        = part + part 1
    }
    : ~ i h 0
    ~ < h LM_XD_BUFS {
        : GpuPinned mem ( gk_pinned . m kit bytes )
        ? ( gpu_pinned_ok mem ) {} {
            ( vec_clear [GpuPinned] . . . m xc xd buf )
            ^
        }
        ( vec_push [GpuPinned] . . . m xc xd buf mem )
        = h + h 1
    }
    = . . . m xc xd piece piece
    = . . . m xc xd files files
    // (a file system that opens a file so and then reads it otherwise)
    : ( Vec i ) one ( vec_new [i] )
    ( vec_push [i] one 0 )
    ? ( __lm_xd_got ( __lm_xd_begin m L0 one 0 ) ) {} {
        ( vec_clear [PFile] . . . m xc xd files )
        ( vec_clear [GpuPinned] . . . m xc xd buf )
    }
}

// The buffers of reads that were not asked for go back while the machine is
// short of memory: the experts are read through the mapping from here on,
// whose pages the system can take. (Between prompts no read is under way.)
@ __lm_xd_shed inout LlmImpl m i low → v {
    ? | == ( vec_len [PFile] . . . m xc xd files ) 0 >= ( __lm_env_int0 `NURLLAMA_EXPERT_DIRECT` ) 1 { ^ } {}
    ? >= ?? ( sys_mem_available ) { T x → x F → low } low { ^ } {}
    ( vec_clear [PFile] . . . m xc xd files )
    ( vec_clear [GpuPinned] . . . m xc xd buf )
    = . . . m xc xd short T
}

// Where expert e's bytes of stack `t` start in their file.
@ __lm_xd_pos LlmImpl m GgufTensor t i e → i {
    ^ + ( gguf_tensor_pos . m gg t ) * e / . t nbytes . m n_expert
}

// Experts `es` of layer L (as many as a buffer holds: LM_XD_PER) being read
// into buffer `h` from here on.
@ __lm_xd_begin LlmImpl m i L ( Vec i ) es i h → XcRead {
    : ( Vec GgufTensor ) ts ( __lm_xp_rpk m L )
    : i np . m xp_np
    : i n ? == ( vec_len [GgufTensor] ts ) 0 0 * np ( vec_len [i] es )
    : i pg PFILE_DIRECT_ALIGN
    : i piece . . . m xc xd piece
    : ( Vec i ) need ( vec_new [i] )
    : ( Vec GpuPinRead ) rs ( vec_new [GpuPinRead] )
    : ~ i k 0
    ~ < k n {
        : GgufTensor t ( vec_at [GgufTensor] ts % k np )
        : i pos ( __lm_xd_pos m t ( vec_at [i] es / k np ) )
        : i a * / pos pg pg
        : i want - + pos / . t nbytes . m n_expert a
        ( vec_push [i] need want )
        ( vec_push [GpuPinRead] rs @ GpuPinRead { * k piece ( PFile_share ( vec_at [PFile] . . . m xc xd files . t part ) ) a * / + want - pg 1 pg pg } )
        = k + k 1
    }
    ^ @ XcRead { L h ( mem_dup es ) need ( gpu_pinned_read_start ( vec_at [GpuPinned] . . . m xc xd buf h ) rs LM_XD_QD ) }
}

// Batch `r`'s reads have ended: is every expert's every byte there?
@ __lm_xd_got XcRead r → b {
    : ( Vec i ) got ( gpu_pinned_read_wait . r r )
    : i n ( vec_len [i] . r need )
    : ~ b ok & > n 0 == ( vec_len [i] got ) n
    : ~ i k 0
    ~ & ok < k n { = ok >= ( vec_at [i] got k ) ( vec_at [i] . r need k ) = k + k 1 }
    ^ ok
}

// Batch `r`, read, on its way into slots `ss` (one an expert): its copies
// onto the device's stage on `ups`, the repacks from there on `rp`.
@ __lm_xd_place inout LlmImpl m XcRead r ( Vec i ) ss ( Vec GkPinCopy ) ups inout ( Vec GkLaunch ) rp → b {
    : GpuKit kit . m kit
    : ( Vec GgufTensor ) ts ( __lm_xp_rpk m . r L )
    ? == ( vec_len [GgufTensor] ts ) 0 { ^ F } {}
    : i sst . . m xc sst
    : GkBuf stg . . m xc stage
    : i piece . . . m xc xd piece
    : ~ i j 0
    ~ < j ( vec_len [i] . r es ) {
        : i s ( vec_at [i] ss j )
        : ~ i q 0
        ~ < q . m xp_np {
            : GgufTensor t ( vec_at [GgufTensor] ts q )
            : i nbx / . t nbytes . m n_expert
            : i sb ( vec_at [i] . . m xc stride q )
            ? | > nbx sb > nbx sst { ^ F } {}
            : i k + * j . m xp_np q
            ( vec_push [GkPinCopy] ups @ GkPinCopy { ( gk_buf_view stg / * k sst 4 / nbx 4 ) ( gpu_pinned_share ( vec_at [GpuPinned] . . . m xc xd buf . r h ) ) + * k piece % ( __lm_xd_pos m t ( vec_at [i] . r es j ) ) PFILE_DIRECT_ALIGN } )
            : GkBuf pool ( vec_at [GkBuf] . . m xc pool q )
            : i off * s sb
            ? ( lk_repack kit ( __lm_xc_type m q . t gtype ) ( gk_bbuf_of stg * k sst nbx ) ( gk_bbuf_of pool off nbx ) / ( __lm_xp_cols m q ) 32 / nbx ( gguf_type_size . t gtype ) rp ) {} { ^ F }
            : b _w ( vec_set [LkW] . . m xc slotw + * s 3 q ( lk_w_at pool off ( __lm_xc_type m q . t gtype ) nbx ) )
            = . . m xc load_bytes + . . m xc load_bytes nbx
            = q + q 1
        }
        = j + j 1
    }
    ^ T
}

// Reads started for es[jr], es[jr + 1], … (layer L's), a batch a buffer,
// until `most` batches are under way on `rd`; the first expert not yet read.
@ __lm_xd_more LlmImpl m i L ( Vec i ) es i jr i most ( Vec XcRead ) rd → i {
    : i n ( vec_len [i] es )
    : ~ i j jr
    ~ & < j n < ( vec_len [XcRead] rd ) most {
        : ( Vec i ) b ( vec_new [i] )
        : i h % / j LM_XD_PER ( vec_len [GpuPinned] . . . m xc xd buf )
        ~ & < j n < ( vec_len [i] b ) LM_XD_PER {
            ( vec_push [i] b ( vec_at [i] es j ) )
            = j + j 1
        }
        ( vec_push [XcRead] rd ( __lm_xd_begin m L b h ) )
    }
    ^ j
}

// __lm_xp_load_many with the bytes read past the page cache: a batch goes
// to the device while the next ones are read (`rd`: those already begun,
// the first of `es`).
@ __lm_xd_load inout LlmImpl m i L ( Vec i ) es ( Vec i ) ss ( Vec XcRead ) rd → b {
    : i n ( vec_len [i] es )
    : i nb ( vec_len [GpuPinned] . . . m xc xd buf )
    : ~ i jr 0
    : ~ i k 0
    ~ < k ( vec_len [XcRead] rd ) { = jr + jr ( vec_len [i] . ( vec_at [XcRead] rd k ) es ) = k + k 1 }
    : ~ b ok T
    : ~ i j0 0
    ~ & ok < j0 n {
        = jr ( __lm_xd_more m L es jr nb rd )
        ?? ( vec_remove [XcRead] rd 0 ) {
            T r → {
                = ok ( __lm_xd_got r )
                ? ok {
                    : i rn ( vec_len [i] . r es )
                    : ( Vec i ) rss ( vec_new [i] )
                    = k 0
                    ~ < k rn { ( vec_push [i] rss ( vec_at [i] ss + j0 k ) ) = k + k 1 }
                    : ( Vec GkPinCopy ) ups ( vec_new [GkPinCopy] )
                    : ~ ( Vec GkLaunch ) rp ( vec_new [GkLaunch] )
                    = ok ( __lm_xd_place m r rss ups rp )
                    // (behind the last batch's repacks, which read the same
                    // stage)
                    : GkXfer x ( __lm_xfer m ups ( vec_new [GkPinCopy] ) )
                    = jr ( __lm_xd_more m L es jr - nb 1 rd )
                    = ok & ( gk_xfer_wait x ) ok
                    ? ok { = ok ( __lm_repack_run m rp ) } {}
                    = j0 + j0 rn
                } {}
            }
            F → { = ok F }
        }
    }
    ^ ok
}

// ── a layer-major prefill's queue (experts.nu: XcDirect) ────────────────

// May the pass's misses of layer L go through it: the file read past the
// page cache, and a cache with room for them beside what they replace?
@ __lm_xd_can LlmImpl m i L → b {
    ? | == ( vec_len [PFile] . . . m xc xd files ) 0 ! . . m xc batched { ^ F } {}
    ^ & >= ( xc_room . m xc ) * 2 . m n_expert > ( vec_len [GgufTensor] ( __lm_xp_rpk m L ) ) 0
}

// Batch `r` has been read: on its way (`up`, its copies `upx`) into slots
// nothing uses, whose experts are copied out beside it.
@ __lm_xd_up inout LlmImpl m XcRead r ( Vec XcLand ) up ( Vec GkXfer ) upx → v {
    ? ( __lm_xd_got r ) {} { ^ }
    : i n ( vec_len [i] . r es )
    : ( Vec i ) ss ( __lm_xc_victims m n )
    ? < ( vec_len [i] ss ) n { ^ } {}
    : ( Vec GkPinCopy ) ups ( vec_new [GkPinCopy] )
    : ~ ( Vec GkLaunch ) rp ( vec_new [GkLaunch] )
    ? ( __lm_xd_place m r ss ups rp ) {} {
        ( __lm_xc_drop m ss )
        ^
    }
    : GkXfer x ( __lm_ram_start m ss ups F )
    : ~ i j 0
    ~ < j n { ( xc_vacate . m xc ( vec_at [i] ss j ) ) = j + j 1 }
    ( vec_push [XcLand] up @ XcLand { . r L ( mem_dup . r es ) ss rp } )
    ( vec_push [GkXfer] upx x )
}

// The batch that was on its way, if one was, is in its slots: bound. (One
// that failed leaves them empty: who wants its experts loads them, and tells
// why it cannot.)
@ __lm_xd_down inout LlmImpl m ( Vec XcLand ) up ( Vec GkXfer ) upx → v {
    ?? ( vec_pop [XcLand] up ) {
        T u → {
            : b ok ?? ( vec_pop [GkXfer] upx ) { T x → ( __lm_ram_done m x ) F → F }
            ? ok {
                ? ( lk_run . u rp ) {
                    : ~ i j 0
                    ~ < j ( vec_len [i] . u es ) {
                        ( xc_bind . m xc ( vec_at [i] . u ss j ) + * . u L . m n_expert ( vec_at [i] . u es j ) )
                        = j + j 1
                    }
                } {}
            } {}
        }
        F → {}
    }
}

// The pass wants the experts of layer L whose `state` is 1: those in neither
// level are read and put into slots — one batch on its way to the device
// while a buffer each of the next ones is read, so that the disk waits
// neither for the bus nor for the device. (One that cannot be read is left
// to the caller's own load.)
@ __lm_xd_want inout LlmImpl m i L ( Vec i ) state → v {
    ? ( __lm_xd_can m L ) {} { ^ }
    : i t0 ( monotonic_ns )
    : ( Vec i ) want ( vec_new [i] )
    : ~ i e 0
    ~ < e . m n_expert {
        ? == ( vec_at [i] state e ) 1 {
            : i key + * L . m n_expert e
            : i s ( vec_at [i] . . m xc at key )
            ? >= s 0 { ( xc_pin . m xc s ) } { ? == ( xc_ram_at . m xc key ) -1 { ( vec_push [i] want e ) } {} }
        } {}
        = e + e 1
    }
    : i n ( vec_len [i] want )
    ? == n 0 { ^ } {}
    ( __lm_ram_join m )
    : i ld0 . . m xc loads
    : i nb ( vec_len [GpuPinned] . . . m xc xd buf )
    : ( Vec XcRead ) rd ( vec_new [XcRead] )
    : ( Vec XcLand ) up ( vec_new [XcLand] )
    : ( Vec GkXfer ) upx ( vec_new [GkXfer] )
    : ~ i jr 0
    ~ | < jr n > ( vec_len [XcRead] rd ) 0 {
        = jr ( __lm_xd_more m L want jr - nb ( vec_len [XcLand] up ) rd )
        ( __lm_xd_down m up upx )
        ?? ( vec_remove [XcRead] rd 0 ) { T r → { ( __lm_xd_up m r up upx ) } F → {} }
    }
    ( __lm_xd_down m up upx )
    // (the caller finds those that came on the device: loaded, not hits)
    : i came - . . m xc loads ld0
    = . . m xc hits - . . m xc hits came
    = . . . m xc xd queued + . . . m xc xd queued came
    = . . m xc load_ns + . . m xc load_ns - ( monotonic_ns ) t0
}

// Experts es[j] of layer L into slots ss[j] (bound to them once this
// succeeds; on a failure the caller unbinds the slots: __lm_xc_drop). A
// GGUF's q8_0 stacks: the experts' ranges go up in batches through the
// pinned staging pair onto the device staging block (gk_dbuf_upload_batch:
// one pass, not a synchronous copy each), each repacked into its slot in
// the layout every q8_0 kernel reads (__lm_xp_load1's) — no host wait per
// expert; the device keeps the copies and the repacks in order. Anything
// else one at a time (__lm_xp_load).
@ __lm_xp_load_many inout LlmImpl m i L ( Vec i ) es ( Vec i ) ss ( Vec XcRead ) rd → b {
    : i n ( vec_len [i] es )
    ? == n 0 { ^ T } {}
    : i t0 ( monotonic_ns )
    : Gguf gg ( Gguf_share . m gg )
    : ( Vec GgufTensor ) ts ( __lm_xp_rpk m L )
    ? == ( vec_len [GgufTensor] ts ) 0 {
        : ~ i j1 0
        ~ < j1 n {
            ? ( __lm_xp_load m L ( vec_at [i] es j1 ) ( vec_at [i] ss j1 ) ) {} { ^ F }
            = j1 + j1 1
        }
        ^ T
    } {}
    ? > ( vec_len [PFile] . . . m xc xd files ) 0 {
        ? ( __lm_xd_load m L es ss rd ) {
            = . . m xc load_ns + . . m xc load_ns - ( monotonic_ns ) t0
            ^ T
        } {}
        // (a read that failed: all of them through the mapping, below)
    } {}
    : GpuKit kit . m kit
    : i sst . . m xc sst
    : GkBuf stg . . m xc stage
    : i per / LM_XC_STAGE . m xp_np
    : ~ i j0 0
    ~ < j0 n {
        : i jn ? < + j0 per n + j0 per n
        : ( Vec GkBuf ) dsts ( vec_new [GkBuf] )
        : ( Vec ( Slice u ) ) srcs ( vec_new [( Slice u )] )
        : ~ ( Vec GkLaunch ) rp ( vec_new [GkLaunch] )
        : ~ i j j0
        ~ < j jn {
            : i e ( vec_at [i] es j )
            : i s ( vec_at [i] ss j )
            : ~ i q 0
            ~ < q . m xp_np {
                : GgufTensor t ( vec_at [GgufTensor] ts q )
                : i nbx / . t nbytes . m n_expert
                : i sb ( vec_at [i] . . m xc stride q )
                ? | > nbx sb > nbx sst { ^ F } {}
                : i r * + * - j j0 . m xp_np q sst
                ( vec_push [GkBuf] dsts ( gk_buf_view stg / r 4 / nbx 4 ) )
                ( vec_push [( Slice u )] srcs ( slice_window [u] ( gguf_tensor_bytes gg t ) * e nbx nbx ) )
                : GkBuf pool ( vec_at [GkBuf] . . m xc pool q )
                : i off * s sb
                ? ( lk_repack kit ( __lm_xc_type m q . t gtype ) ( gk_bbuf_of stg r nbx ) ( gk_bbuf_of pool off nbx ) / ( __lm_xp_cols m q ) 32 / nbx ( gguf_type_size . t gtype ) rp ) {} { ^ F }
                : b _w ( vec_set [LkW] . . m xc slotw + * s 3 q ( lk_w_at pool off ( __lm_xc_type m q . t gtype ) nbx ) )
                = . . m xc load_bytes + . . m xc load_bytes nbx
                = q + q 1
            }
            = j + j 1
        }
        ? ( gk_dbuf_upload_batch kit dsts srcs F ) {} { ^ F }
        ? ( __lm_repack_run m rp ) {} { ^ F }
        // (copied out: the experts' pages leave the resident set — the
        // page cache keeps them for their next load)
        : ~ i jd j0
        ~ < jd jn {
            : ~ i qd 0
            ~ < qd . m xp_np {
                : GgufTensor td ( vec_at [GgufTensor] ts qd )
                : i nbd / . td nbytes . m n_expert
                ( gguf_tensor_dontneed gg td * ( vec_at [i] es jd ) nbd nbd )
                = qd + qd 1
            }
            = jd + jd 1
        }
        = j0 jn
    }
    = . . m xc load_ns + . . m xc load_ns - ( monotonic_ns ) t0
    ^ T
}

// f32 bytes `raw` into slot s's projection p.
@ __lm_xp_put inout LlmImpl m ( Vec u ) raw i s i p → b {
    : i nb ( vec_len [u] raw )
    : i sb ( vec_at [i] . . m xc stride p )
    ? > nb sb { ^ F } {}
    : GkBuf pool ( vec_at [GkBuf] . . m xc pool p )
    ? ( gk_dbuf_upload_bytes . m kit ( gk_buf_view pool / * s sb 4 / nb 4 ) ( slice_from_vec [u] raw ) ) {} { ^ F }
    = . . m xc load_bytes + . . m xc load_bytes nb
    : b _w ( vec_set [LkW] . . m xc slotw + * s 3 p ( lk_w_at pool * s sb 0 nb ) )
    ^ T
}

// The slot of layer L's expert e, loaded when it is not on the device; -1
// when it cannot be (a load failed). A full cache whose slots the pass
// being recorded reads runs that pass first (keep: see __lm_flush).
@ __lm_xp_slot inout LlmImpl m inout ( Vec GkLaunch ) p inout b keep i L i e → i {
    : i key + * L . m n_expert e
    : i s0 ( xc_find . m xc key )
    ? >= s0 0 { ^ s0 } {}
    : ~ i v ( xc_victim . m xc )
    ? < v 0 {
        ( __lm_flush m p keep )
        : b _s ( gk_sync . m kit )
        ( xc_next_pass . m xc )
        = v ( xc_victim . m xc )
    } {}
    ? < v 0 { ^ -1 } {}
    // the slot may still be read by launches already run but not finished
    : b _s2 ( gk_sync . m kit )
    ? ( __lm_xp_load m L e v ) {} {
        ( xc_unbind . m xc v )
        ^ -1
    }
    ( xc_bind . m xc v key )
    ^ v
}

// The expert MLP's gate: GeGLU (gemma) or SwiGLU, in place over n values.
@ __lm_xp_act inout LlmImpl m GkBuf g GkBuf u i n inout ( Vec GkLaunch ) p → b {
    ? . m ffn_gelu { ^ ( lk_gelumul . m kit g u n p ) } {}
    ^ ( lk_silumul . m kit g u n p )
}

// The routed experts' input rows, moe_d wide: the layer's normed input, or
// its latent form.
@ __lm_xp_in LlmImpl m → GkBuf { ^ ? . . m nc on ( mem_dup . m tn2d ) ( mem_dup . m xnd ) }

// `nasn` assignments through their experts, a matvec an (assignment, row):
// into moe_downb, from the rows __lm_xp_in, K assignments a row. `w` are the
// stacks (xp_np of them; `og` … bytes into them, their experts rst rows
// apart, the last's moe_d), `ids` each assignment's expert in them (-1:
// none, its rows stay).
@ __lm_xp_mlp inout LlmImpl m ( Vec LmW ) w GkBuf ids i rst i nasn inout ( Vec GkLaunch ) p → b {
    : GpuKit kit . m kit
    : i d . m moe_d
    : i ff . m moe_ff
    : i K . m n_expert_used
    : GkBuf x ( __lm_xp_in m )
    : i nw . m xp_np
    : LmW wu ( vec_at [LmW] w - nw 2 )
    : LmW wd ( vec_at [LmW] w - nw 1 )
    // (a decode step's in q8_0: two launches)
    ? & == nw 3 ! . m ffn_gelu {
        : LmW g0 ( vec_at [LmW] w 0 )
        ? ( lk_experts_glu kit . g0 w . g0 off . wu w . wu off x . m moe_gate ids ff rst d K nasn p ) {
            ? & == . wd off 0 ( lk_experts_down kit . wd w . m moe_gate . m moe_downb ids d ff nasn p ) { ^ T } {}
            ^ ( lk_matvec_experts kit . wd w . m moe_gate ff . m moe_downb d ids d ff 1 nasn p )
        } {}
    } {}
    : ~ b ok T
    ? == nw 3 {
        : LmW wg ( vec_at [LmW] w 0 )
        = ok ( lk_matvec_experts_r kit . wg w . wg off x d . m moe_gate ff ids ff rst d K nasn p )
    } {}
    = ok & ok ( lk_matvec_experts_r kit . wu w . wu off x d . m moe_up ff ids ff rst d K nasn p )
    = ok & ok ( __lm_xp_actn m * nasn ff p )
    ^ & ok ( lk_matvec_experts kit . wd w ( __lm_xp_hid m ) ff . m moe_downb d ids d ff 1 nasn p )
}

// A decode step's, over the cache's slots `ids`, each down projection where
// `ds` says: a slot, or a copy in RAM (xc_down_of).
@ __lm_xp_mlp_far inout LlmImpl m GkBuf ids GkBuf ds i nasn inout ( Vec GkLaunch ) p → b {
    : GpuKit kit . m kit
    : i d . m moe_d
    : i ff . m moe_ff
    : i nw . m xp_np
    : LkW wu ( mem_dup ( vec_at [LkW] . . m xc poolw - nw 2 ) )
    : LkW wd ( mem_dup ( vec_at [LkW] . . m xc poolw - nw 1 ) )
    : ~ i off 0
    : ~ i j 0
    ~ < j - nw 1 { = off + off ( vec_at [i] . . m xc stride j ) = j + j 1 }
    : LkFar far @ LkFar { ( GkPieces_share ( vec_at [GkPieces] . . . m xc late pcs 0 ) ) . . . m xc ram grain . . . m xc ram per off }
    : ~ b ok ( lk_matvec_experts_r kit wu 0 ( __lm_xp_in m ) d . m moe_up ff ids ff ff d . m n_expert_used nasn p )
    = ok & ok ( __lm_xp_actn m * nasn ff p )
    ^ & ok ( lk_down_cols_far kit . wd q far ( __lm_xp_hid m ) . m moe_downb ds d ff nasn p )
}

// What the down projection reads: a gated expert's product is in the gate's
// rows, a gateless one's activation in the up projection's.
@ __lm_xp_hid LlmImpl m → GkBuf { ^ ? == . m xp_np 3 ( mem_dup . m moe_gate ) ( mem_dup . m moe_up ) }

// … and the activation over n values that makes it.
@ __lm_xp_actn inout LlmImpl m i n inout ( Vec GkLaunch ) p → b {
    ? == . m xp_np 3 { ^ ( __lm_xp_act m . m moe_gate . m moe_up n p ) } {}
    ^ ( lk_relu2 . m kit . m moe_up . . m nc lim n p )
}

// The same for a prefill chunk whose assignments are sorted by expert
// (lk_moe_sort: xperm, xseg, xtoff): each expert's rows one GEMM over its
// positions, its weights in slot xsl[e] of the stacks (no `xsl`: at e). `F`
// with nothing recorded when the first stack's type has no such GEMM; a
// later one's goes a matvec an assignment (both write the rows in
// assignment order).
@ __lm_xp_gemm inout LlmImpl m ( Vec LmW ) w GkBuf xsl GkBuf ids i rst i nasn inout b ok inout ( Vec GkLaunch ) p → b {
    : GpuKit kit . m kit
    : LmQ4S q . m q4s
    : i ne . m n_expert
    : i d . m moe_d
    : i ff . m moe_ff
    : i K . m n_expert_used
    : GkBuf x ( __lm_xp_in m )
    : i nw . m xp_np
    : ~ i k 0
    ~ < k - nw 1 {
        : LmW wk ( vec_at [LmW] w k )
        : GkBuf y ? & == nw 3 == k 0 ( mem_dup . m moe_gate ) ( mem_dup . m moe_up )
        : b g ( lk_gemm_experts_sl kit . wk w . wk off x d y ff . q xperm . q xseg . q xtoff xsl ff rst d K nasn ne p )
        ? g {} {
            ? == k 0 { ^ F } {}
            = ok & ok ( lk_matvec_experts_r kit . wk w . wk off x d y ff ids ff rst d K nasn p )
        }
        = k + k 1
    }
    = ok & ok ( __lm_xp_actn m * nasn ff p )
    : LmW wd ( vec_at [LmW] w - nw 1 )
    : b g ( lk_gemm_experts_sl kit . wd w . wd off ( __lm_xp_hid m ) ff . m moe_downb d . q xperm . q xseg . q xtoff xsl d d ff 1 nasn ne p )
    ? g {} { = ok & ok ( lk_matvec_experts kit . wd w ( __lm_xp_hid m ) ff . m moe_downb d ids d ff 1 nasn p ) }
    ^ T
}

// The expert cache's slots as stacks, and layer L's own.
@ __lm_xp_pools LlmImpl m → ( Vec LmW ) {
    : ( Vec LmW ) w ( vec_new [LmW] )
    : ~ i p 0
    ~ < p . m xp_np {
        ( vec_push [LmW] w @ LmW { ( mem_dup ( vec_at [LkW] . . m xc poolw p ) ) 0 } )
        = p + p 1
    }
    ^ w
}

@ __lm_xp_own LlmImpl m i L → ( Vec LmW ) {
    : ( Vec LmW ) w ( vec_new [LmW] )
    ? == . m xp_np 3 { ( vec_push [LmW] w ( mem_dup ( vec_at [LmW] . m gate_exps L ) ) ) } {}
    ( vec_push [LmW] w ( mem_dup ( vec_at [LmW] . m up_exps L ) ) )
    ( vec_push [LmW] w ( mem_dup ( vec_at [LmW] . m down_exps L ) ) )
    ^ w
}

// Does the grouped GEMM take the cache's slots `w` — every projection of a
// type the slots hold repacked, on a device that has it?
@ __lm_xp_sorted LlmImpl m ( Vec LmW ) w → b {
    : ~ i k 0
    ~ < k ( vec_len [LmW] w ) {
        : i gt . . ( vec_at [LmW] w k ) w gt
        ? & | ( lk_repacked gt ) == gt LK_MX4_COLS ( lk_gemm_experts_ok . m kit gt ( __lm_xp_cols m k ) ) {} { ^ F }
        = k + k 1
    }
    ^ T
}

// One (position, expert) of a layer routed on the host: position b2's input
// through the expert whose projections start `og` / `ou` / `od` bytes into
// `w`, w times its output onto dst's row.
@ __lm_xp_one inout LlmImpl m ( Vec LmW ) w i og i ou i od i b2 f wt GkBuf dst inout ( Vec GkLaunch ) p → b {
    : i d . m moe_d
    : i ff . m moe_ff
    : GkBuf x ( __lm_xp_in m )
    : i nw . m xp_np
    : ~ b ok T
    ? == nw 3 {
        = ok & ok ( __lm_mv m ( vec_at [LmW] w 0 ) og x * b2 d . m gd ff d 1 p )
        = ok & ok ( __lm_mv m ( vec_at [LmW] w 1 ) ou x * b2 d . m ud ff d 1 p )
        = ok & ok ( __lm_xp_act m . m gd . m ud ff p )
    } {
        = ok & ok ( __lm_mv m ( vec_at [LmW] w 0 ) ou x * b2 d . m gd ff d 1 p )
        = ok & ok ( lk_relu2 . m kit . m gd . . m nc lim ff p )
    }
    = ok & ok ( __lm_mv m ( vec_at [LmW] w - nw 1 ) od . m gd 0 . m moe_outd d ff 1 p )
    ^ & ok ( lk_axpy . m kit dst * b2 d . m moe_outd 0 wt d p )
}

// Are all of `w` of types the batched matvec reads?
@ __lm_xp_batched LlmImpl m ( Vec LmW ) w → b {
    : ~ i k 0
    ~ < k ( vec_len [LmW] w ) {
        ? ( lk_experts_supported . m kit . . ( vec_at [LmW] w k ) w gt ) {} { ^ F }
        = k + k 1
    }
    ^ T
}

// Layer L's router over count positions' logits (rlogitsd) into the
// assignment table, on the device.
@ __lm_route_dev inout LlmImpl m i L i count inout ( Vec GkLaunch ) p → b {
    ^ ( lk_moe_route . m kit . m rlogitsd . m bias_all . m escale_all * L . m n_expert . m moe_expid . m moe_wts . m gating
    . m n_expert . m n_group . m n_group_used . m n_expert_used . m route_scale ? . m weights_norm 1 0 count p )
}

// The host's turns in a decode step (__lm_moe_drs): all of it, or its two halves.
: i XC_TURN 0

: i XC_ASK 1

: i XC_SERVE 2

// … and one for a decode step's PLE rows (__lm_ple_late).
: i XC_PLE 3

// A decode step's routed experts through the cache with no host turn
// unless one is missing: the router and the slot mapping on the device
// (lk_moe_slotmap), then the host's turn — a cut of the plan, taken between
// its graphs (__lm_run_cut_m: __lm_xc_step) — then the expert matvecs over
// the slots. The plan is kept and replayed: what changes from step to step
// is in device memory (the assignments, the slot table, the LRU clock in
// PRM[3]).
//
// A layer whose router reads what is there before its token mixer
// (nemochonk) takes the turn in two: the device answers (XC_ASK) and goes
// on with the mixer while the host finds and loads what is missing, and
// waits (XC_SERVE) only for what is not there when the mixer is done.
@ __lm_moe_drs inout LlmImpl m inout ( Vec GkLaunch ) p i L i count GkBuf dst → b {
    ^ & ( __lm_drs_map m p L count XC_TURN ) ( __lm_drs_run m p L count dst )
}

// Can layer L's routed experts go through __lm_moe_drs: a decode step (or a
// draft's verification) replayed as graphs, as many slots as it has
// assignments at least — a step's experts all on the device at once?
@ __lm_drs_ok LlmImpl m i L i count → b {
    ^ & & & & & . . m xc on < L . m n_layer . . m xc batched & ( lk_prm_active ) ( gk_buf_ok . . m xc atd ) <= count + LM_MTP_MAX 1 >= ( xc_room . m xc ) * count . m n_expert_used
}

// The router and the slot mapping, and the host's turn `kind` after them.
@ __lm_drs_map inout LlmImpl m inout ( Vec GkLaunch ) p i L i count i kind → b {
    : i nasn * count . m n_expert_used
    : ~ b ok ( __lm_route_dev m L count p )
    : i nsa * + LM_MTP_MAX 1 . m n_expert_used
    : i at * * 2 L nsa
    ? . . . m xc late on {
        = ok & ok ( lk_moe_slotmap_d . m kit . m moe_expid . . m xc atd . . m xc dtd * L . m n_expert ( gk_buf_view . . m xc idsh * L nsa nasn ) ( gk_buf_view . . m xc sloth at nasn ) ( gk_buf_view . . m xc sloth + at nsa nasn ) nasn p )
    } {
        = ok & ok ( lk_moe_slotmap . m kit . m moe_expid . . m xc atd * L . m n_expert ( gk_buf_view . . m xc idsh * L nsa nasn ) ( gk_buf_view . . m xc sloth at nasn ) nasn p )
    }
    ( __lm_hcut m p L count kind )
    ^ ok
}

// The experts, over the slots the host's turn left in the layer's answer.
@ __lm_drs_run inout LlmImpl m inout ( Vec GkLaunch ) p i L i count GkBuf dst → b {
    : i K . m n_expert_used
    : i nasn * count K
    : i nsa * + LM_MTP_MAX 1 K
    : GkBuf sl ( gk_buf_view . . m xc slotd 0 nasn )
    : i at * * 2 L nsa
    // (down projections still on their way are read where their copies are)
    ? . . . m xc late on {
        : ~ b got ( lk_copy_i . m kit ( gk_buf_view . . m xc sloth at + nsa nasn ) ( gk_buf_view . . m xc slotd 0 + nsa nasn ) + nsa nasn p )
        = got & got ( __lm_xp_mlp_far m sl ( gk_buf_view . . m xc slotd nsa nasn ) nasn p )
        ^ & got ( lk_moe_scatter . m kit . m moe_downb . m moe_wts dst K . m moe_d count p )
    } {}
    : ~ b ok ( lk_copy_i . m kit ( gk_buf_view . . m xc sloth at nasn ) sl nasn p )
    = ok & ok ( __lm_xp_mlp m ( __lm_xp_pools m ) sl . m moe_ff nasn p )
    ^ & ok ( lk_moe_scatter . m kit . m moe_downb . m moe_wts dst K . m moe_d count p )
}

// A cut of the plan that is the host's turn for layer L's experts (count
// positions), told from a device change (cdev ≥ 0) by its sign.
@ __lm_hcut inout LlmImpl m ( Vec GkLaunch ) p i L i count i kind → v {
    ( vec_push [i] . m pl_cut ( vec_len [GkLaunch] p ) )
    ( vec_push [i] . m pl_cdev - -1 + * + * L 256 count 4 kind )
    ( vec_push [GkBuf] . m pl_csrc ( gk_buf_none GK_F32 ) )
    ( vec_push [GkBuf] . m pl_cdst ( gk_buf_none GK_F32 ) )
}

// The kernels' expert → slot table brought up to date: what changed of it,
// or all. It is the host's memory (LmExp.askh): there is nothing to copy.
// No kernel under way may be reading it — a layer's mapping has run when
// its turn begins, and the next one is not launched yet.
@ __lm_xc_sync_at inout LlmImpl m → v {
    ? ( gk_buf_ok . . m xc atd ) {} { ^ }
    : i n ? . . m xc dirty ( vec_len [i] . . m xc at ) ( vec_len [i] . . m xc chg )
    : i dn + ( vec_len [i] . . m xc at ) * * 3 . m n_layer * + LM_MTP_MAX 1 . m n_expert_used
    : ~ i j 0
    ~ < j n {
        : i k ? . . m xc dirty j ( vec_at [i] . . m xc chg j )
        ( gpu_pinned_put_i64 . . m xc askh * 8 k ( vec_at [i] . . m xc at k ) )
        ? . . . m xc late on { ( gpu_pinned_put_i64 . . m xc askh * 8 + dn k ( xc_down_of . m xc k ) ) } {}
        = j + j 1
    }
    = . . m xc dirty F
    ( vec_clear [i] . . m xc chg )
}

// A slot to load into outside the step's queue; -1 when every one is used
// by the layer being run.
@ __lm_xc_victim1 inout LlmImpl m → i {
    : ( Vec i ) v ( __lm_xc_victims m 1 )
    ^ ? > ( vec_len [i] v ) 0 ( vec_at [i] v 0 ) -1
}

// Slots for `n` experts, as many as the pass being recorded leaves
// (xc_victims) — with few slots, the ones on their way out to RAM among
// them, once they have left, and those a down projection is on its way to.
@ __lm_xc_victims inout LlmImpl m i n → ( Vec i ) {
    : ( Vec i ) v ( xc_victims . m xc n )
    ? | >= ( vec_len [i] v ) n & == ( vec_len [GkXfer] . . . m xc ram wb ) 0 == ( vec_len [GkXfer] . . . m xc late x ) 0 { ^ v } {}
    ( __lm_ram_join1 m )
    ~ > ( vec_len [GkXfer] . . . m xc late x ) 0 { : ( Vec i ) _k ( __lm_late_over m ) }
    ^ ( xc_victims . m xc n )
}

// The last turn's uploads are over (the graph behind them, or whoever asks,
// has seen to it): F when they failed, and then their slots hold nothing.
@ __lm_xc_arrived inout LlmImpl m → b {
    : b ok ?? ( vec_get [GkXfer] . . m xc arr 0 ) { T x → ( gk_xfer_wait x ) F → T }
    ( vec_clear [GkXfer] . . m xc arr )
    ? ok {} { ( __lm_xc_drop m . . m xc arrs ) }
    ( vec_clear [i] . . m xc arrs )
    ^ ok
}

// The down projections a turn with no expert to load starts on their way.
: i LM_LATE_PER 2

// More slots late than this, and one with some does too, after them: as many as
// it adds, so that there are never many more.
: i LM_LATE_MAX 96

// In the host's turn: what came of the late down projections is noted — begun
// two turns ago, they have had the bus for a layer's time — and the next ones
// start, when the bus has nothing better to do (`quiet`; else __lm_late_more).
@ __lm_late_turn inout LlmImpl m b quiet → v {
    = . . . m xc late turn + . . . m xc late turn 1
    ~ & > ( vec_len [i] . . . m xc late xt ) 0 >= - . . . m xc late turn ?? ( vec_get [i] . . . m xc late xt 0 ) { T t → t F → 0 } 2 {
        : ( Vec i ) ks ( __lm_late_over m )
        // (their copies' places are free for others now)
        ( __lm_ram_swap_for m ks )
    }
    ? quiet { ( __lm_late_start m LM_LATE_PER ) } {}
}

// At the end of a turn that loaded `n` experts, their up projections on the
// bus already.
@ __lm_late_more inout LlmImpl m i n → v {
    ? & . . . m xc late on > . . . m xc late n LM_LATE_MAX { ( __lm_late_start m ? > n LM_LATE_PER n LM_LATE_PER ) } {}
}

// Up to `n` of them on their way.
@ __lm_late_start inout LlmImpl m i n → v {
    : ( Vec i ) ss ( xc_late_next . m xc n )
    ? == ( vec_len [i] ss ) 0 { ^ } {}
    : ( Vec GkPinCopy ) ups ( vec_new [GkPinCopy] )
    : ~ i j 0
    ~ < j ( vec_len [i] ss ) {
        : i s ( vec_at [i] ss j )
        ( __lm_ram_part m s ( vec_at [i] . . . m xc late at s ) - . m xp_np 1 . m xp_np ups )
        ( vec_push [i] . . . m xc late xs s )
        = . . m xc load_bytes + . . m xc load_bytes ( vec_at [i] . . m xc stride - . m xp_np 1 )
        = j + j 1
    }
    ( vec_push [i] . . . m xc late xn ( vec_len [i] ss ) )
    ( vec_push [i] . . . m xc late xt . . . m xc late turn )
    ( vec_push [GkXfer] . . . m xc late x ( __lm_xfer m ups ( vec_new [GkPinCopy] ) ) )
}

// The oldest transfer of them waited for: its slots are whole, their experts
// returned; after one that failed they wait for another.
@ __lm_late_over inout LlmImpl m → ( Vec i ) {
    : ( Vec i ) ks ( vec_new [i] )
    : b ok ?? ( vec_get [GkXfer] . . . m xc late x 0 ) { T x → ( gk_xfer_wait x ) F → F }
    : i n ( vec_at [i] . . . m xc late xn 0 )
    : ~ i j 0
    ~ < j n {
        : i s ( vec_at [i] . . . m xc late xs j )
        ? ok {
            ( vec_push [i] ks ( vec_at [i] . . m xc key s ) )
            ( xc_late_whole . m xc s )
        } { ( xc_late_again . m xc s ) }
        = j + j 1
    }
    = j 0
    ~ < j n { : ?i _a ( vec_remove [i] . . . m xc late xs 0 ) = j + j 1 }
    : ?i _b ( vec_remove [i] . . . m xc late xn 0 )
    : ?i _c ( vec_remove [i] . . . m xc late xt 0 )
    : ?GkXfer _d ( vec_remove [GkXfer] . . . m xc late x 0 )
    ^ ks
}

// Every slot whole: what is on its way waited for, what is not sent for. One
// that does not come leaves its slot empty.
@ __lm_late_all inout LlmImpl m → v {
    ? | ! . . . m xc late on == . . . m xc late n 0 { ^ } {}
    : b _a ( __lm_xc_arrived m )
    ~ > ( vec_len [GkXfer] . . . m xc late x ) 0 { : ( Vec i ) _k ( __lm_late_over m ) }
    : ~ i tries 0
    ~ & > . . . m xc late n 0 < tries 2 {
        ( __lm_late_start m . . . m xc late n )
        ? > ( vec_len [GkXfer] . . . m xc late x ) 0 { : ( Vec i ) _k ( __lm_late_over m ) } {}
        = tries + tries 1
    }
    : ~ i s 0
    ~ & > . . . m xc late n 0 < s . . m xc slots {
        ? ( xc_is_late . m xc s ) { ( xc_unbind . m xc s ) } {}
        = s + s 1
    }
    ( __lm_xc_sync_at m )
}

// Where layer L's assignments (experts `ids`) find their down projections,
// into its answer: the kernels read it once the host's turn is over, the
// places given to others in the turn included.
@ __lm_late_answer inout LlmImpl m i L ( Vec i ) ids → v {
    : i nsa * + LM_MTP_MAX 1 . m n_expert_used
    : i nk * . m n_layer . m n_expert
    : i at + + nk * . m n_layer nsa + * * 2 L nsa nsa
    : ~ i a 0
    ~ < a ( vec_len [i] ids ) {
        : i d ( xc_down_of . m xc + * L . m n_expert ( vec_at [i] ids a ) )
        ? < d -1 { = . . . m xc late far + . . . m xc late far 1 } {}
        ( gpu_pinned_put_i64 . . m xc askh * 8 + at a d )
        = a + a 1
    }
}

// The first half of the host's turn: the point the device answers at. What
// it does next, it does while the host waits for that point (__lm_xc_step).
@ __lm_xc_ask inout LlmImpl m → v {
    ( vec_clear [GpuMark] . . m xc ask )
    ( vec_push [GpuMark] . . m xc ask ( gk_mark . m kit ) )
}

// The host's turn in a decode step, layer L (nasn assignments), once the
// device has answered which experts it picked and which slots they are in:
// nothing but their uses noted when every one is in a slot; else the
// missing ones are loaded into the least recently used slots and the
// assignments pointed at them, before the expert matvecs run. `beside`: the
// device is busy with other work meanwhile (__lm_xc_ask came before it).
@ __lm_xc_step inout LlmImpl m i L i nasn b beside → b {
    = . . m xc beside beside
    : b ok ( __lm_xc_step1 m L nasn )
    = . . m xc beside F
    ^ ok
}

@ __lm_xc_step1 inout LlmImpl m i L i nasn → b {
    : GpuKit kit . m kit
    ?? ( vec_get [GpuMark] . . m xc ask 0 ) { T k → { ? ( gpu_mark_wait k ) {} { ^ F } } F → { ^ F } }
    ? ( __lm_xc_arrived m ) {} { ^ F }
    = . . m xc asks + . . m xc asks 1
    : i ne . m n_expert
    // where the layer's answer is: its assignments, and their slots
    : i nsa * + LM_MTP_MAX 1 . m n_expert_used
    : i io * 8 + * . m n_layer ne * L nsa
    : i so * 8 + + * . m n_layer ne * . m n_layer nsa * * 2 L nsa
    : ( Vec i ) ids ( vec_new [i] )
    : ~ i miss 0
    ( xc_next_pass . m xc )
    : ~ i a 0
    ~ < a nasn {
        : i e ( gpu_pinned_i64 . . m xc askh + io * 8 a )
        ? | < e 0 >= e ne { ^ F } {}
        ( vec_push [i] ids e )
        : i s0 ( vec_at [i] . . m xc at + * L ne e )
        ? >= s0 0 { ( xc_mark . m xc s0 ) = . . m xc hits + . . m xc hits 1 } { = miss + miss 1 }
        = a + a 1
    }
    : b late . . . m xc late on
    ? late { ( __lm_late_turn m == miss 0 ) } {}
    ? == miss 0 {
        ? late {
            ( __lm_late_answer m L ids )
            ( __lm_xc_sync_at m )
        } {}
        ^ T
    } {}
    : b ram > . . . m xc ram nmax 0
    // the step's first miss: the slots its misses will take
    ? != . . m xc qtick . . m xc stick {
        // (the last step's copies out: over long since)
        ( __lm_ram_join1 m )
        ? ram { ( xc_step_queues . m xc ) } { = . . m xc qtick . . m xc stick }
    } {}
    : ( Vec i ) sl ( vec_zeroed [i] nasn )
    : ( Vec i ) les ( vec_new [i] )
    : ( Vec i ) lss ( vec_new [i] )
    : ~ b ok T
    = a 0
    ~ & ok < a nasn {
        : i e ( vec_at [i] ids a )
        : i key + * L ne e
        : ~ i s ( vec_at [i] . . m xc at key )
        ? < s 0 {
            // (an expert two assignments pick is loaded once)
            : ~ i dup -1
            : ~ i q 0
            ~ < q ( vec_len [i] les ) { ? == ( vec_at [i] les q ) e { = dup ( vec_at [i] lss q ) } {} = q + q 1 }
            ? >= dup 0 { = s dup } {
                ? ram { = s ( xc_step_victim . m xc ) } {}
                ? < s 0 { = s ( __lm_xc_victim1 m ) } {}
                ? < s 0 { = ok F } {
                    // (pinned until bound: bound only once loaded)
                    ( xc_pin . m xc s )
                    ( vec_push [i] les e )
                    ( vec_push [i] lss s )
                }
            }
        } {}
        : b _s ( vec_set [i] sl a s )
        = a + a 1
    }
    ? ok {} { ^ F }
    ? ( __lm_xp_fill m L les lss ) {} {
        ( __lm_xc_drop m lss )
        ^ F
    }
    = a 0
    ~ < a ( vec_len [i] les ) {
        ( xc_bind . m xc ( vec_at [i] lss a ) + * L ne ( vec_at [i] les a ) )
        = a + a 1
    }
    // (an expert whose down projection is still read from its copy keeps it)
    ? . . . m xc late half {
        = . . . m xc late half F
        = a 0
        ~ < a ( vec_len [i] les ) {
            ( xc_late_add . m xc ( vec_at [i] lss a ) ( xc_ram_at . m xc + * L ne ( vec_at [i] les a ) ) )
            = a + a 1
        }
    } { ? ram { ( __lm_ram_swap m L les ) } {} }
    ? late { ( __lm_late_answer m L ids ) } {}
    = a 0
    ~ < a nasn { ( gpu_pinned_put_i64 . . m xc askh + so * 8 a ( vec_at [i] sl a ) ) = a + a 1 }
    ( __lm_xc_sync_at m )
    ( __lm_late_more m ( vec_len [i] les ) )
    ^ T
}

// Layer L's routed experts through the cache, the router logits for the
// count positions in rlogitsd: their weighted down-projections land on xd
// (to_y: on gemma4's moe_y, normed before it joins the residual).
@ __lm_moe_cached inout LlmImpl m inout ( Vec GkLaunch ) p i L i count GkBuf dst inout b keep → b {
    : GpuKit kit . m kit
    : i d . m moe_d
    : i ff . m moe_ff
    : i K . m n_expert_used
    : i nasn * count K
    : ~ b ok T
    ? . . m xc batched {
        // a decode step replayed as graphs: the slots mapped on the device
        // (as many slots as the step has assignments at least: a step's
        // experts all on the device at once; fewer go in rounds, below)
        ? ( __lm_drs_ok m L count ) { ^ ( __lm_moe_drs m p L count dst ) } {}
        ( __lm_late_all m )
        // the device router writes the assignment table; the host reads its
        // experts, puts them in slots — in rounds when they are more than
        // the slots — and points the table at the slots. An assignment not
        // in this round is -1 (skipped); the scatter runs once, after.
        = ok & ok ( __lm_route_dev m L count p )
        ( __lm_flush m p keep )
        : b _s ( gk_sync kit )
        = . . m xc asks + . . m xc asks 1
        ( xc_next_pass . m xc )
        : ( Vec i ) ids ( vec_zeroed [i] ( gk_buf_len . m moe_expid ) )
        ? ( gk_dbuf_download_i kit . m moe_expid ids ) {} { ^ F }
        // per expert of this layer: 0 not wanted, 1 wanted, 2 in this round
        // (its slot in `slot`), 3 done
        : ( Vec i ) state ( vec_zeroed [i] . m n_expert )
        : ( Vec i ) slot ( vec_zeroed [i] . m n_expert )
        : ( Vec i ) picks ( vec_zeroed [i] . m n_expert )
        : ~ i left 0
        : ~ i a 0
        ~ < a nasn {
            : i e ( vec_at [i] ids a )
            : b _p ( vec_set [i] picks e + ( vec_at [i] picks e ) 1 )
            ? == ( vec_at [i] state e ) 0 {
                : b _a ( vec_set [i] state e 1 )
                = left + left 1
            } {}
            = a + a 1
        }
        ( xc_count . m xc L picks count )
        ? >= . m lm_L1 0 { ( __lm_xd_want m L state ) } {}
        // a prefill chunk: every wanted expert into a slot (one round: the
        // slots outnumber a layer's experts), then each expert's rows one
        // GEMM over its positions — as with the experts whole — read from
        // its slot (lk_gemm_experts_sl). A thread a (row, assignment)
        // instead re-reads every weight row for each of a chunk's
        // assignments: 14 ms a projection on Qwen4-35B-A3B's 512 positions.
        : ( Vec LmW ) pws ( __lm_xp_pools m )
        ? & & & >= count ( lk_gemm_min ) ( gk_buf_ok . . m q4s xperm ) & ( lk_moe_sort_ok nasn . m n_expert ) ( gk_buf_ok . . m xc esld ) ( __lm_xp_sorted m pws ) {
            : ( Vec i ) esl ( vec_new [i] )
            : ~ i e 0
            ~ < e . m n_expert {
                ( vec_push [i] esl ? == ( vec_at [i] state e ) 1 ( xc_find . m xc + * L . m n_expert e ) -1 )
                = e + e 1
            }
            : ~ b all T
            : ( Vec i ) les ( vec_new [i] )
            = e 0
            ~ < e . m n_expert {
                ? & == ( vec_at [i] state e ) 1 < ( vec_at [i] esl e ) 0 { ( vec_push [i] les e ) } {}
                = e + e 1
            }
            // (the copies out under way are of the slots to take now)
            ? > ( vec_len [i] les ) 0 { ( __lm_ram_join m ) } {}
            : ( Vec i ) lss ( __lm_xc_victims m ( vec_len [i] les ) )
            = all == ( vec_len [i] lss ) ( vec_len [i] les )
            ? all {
                : ~ i pj 0
                ~ < pj ( vec_len [i] les ) {
                    // (pinned until bound: bound only once loaded)
                    ( xc_pin . m xc ( vec_at [i] lss pj ) )
                    : b _b ( vec_set [i] esl ( vec_at [i] les pj ) ( vec_at [i] lss pj ) )
                    = pj + pj 1
                }
                ? ( __lm_xp_fill m L les lss ) {
                    : ~ i bj 0
                    ~ < bj ( vec_len [i] les ) {
                        ( xc_bind . m xc ( vec_at [i] lss bj ) + * L . m n_expert ( vec_at [i] les bj ) )
                        = bj + bj 1
                    }
                    ? >= . . m xc done 0 { ( __lm_ram_ahead m L ( vec_len [i] les ) ) } {}
                } {
                    ( __lm_xc_drop m lss )
                    = ok F
                    = all F
                }
            } {}
            ? & ok all {
                ? ( gk_dbuf_upload_i kit . . m xc esld esl ) {} { ^ F }
                = ok & ok ( lk_moe_sort kit . m moe_expid . . m q4s xperm . . m q4s xseg . . m q4s xtoff nasn . m n_expert ( lk_gemm_experts_tn kit ) p )
                : ~ b gok T
                = ok & ok ( __lm_xp_gemm m pws ( mem_dup . . m xc esld ) ( mem_dup . m moe_expid ) ff nasn gok p )
                ^ & & ok gok ( lk_moe_scatter kit . m moe_downb . m moe_wts dst K d count p )
            } {}
            // (no room for the layer's experts at once: in rounds, below)
            ( xc_next_pass . m xc )
        } {}
        // a decode step's rounds trade places in RAM as its graphs' host
        // turn does (__lm_xc_step); a chunk's only take clean slots first
        : b swap & > . . . m xc ram nmax 0 <= count + LM_MTP_MAX 1
        ? & swap != . . m xc qtick . . m xc stick {
            ( __lm_ram_join m )
            ( xc_step_queues . m xc )
        } {}
        ~ & ok > left 0 {
            // the round: the wanted experts already on the device, then as
            // many more as there are slots this pass has not used
            : ~ i e 0
            ~ < e . m n_expert {
                ? == ( vec_at [i] state e ) 1 {
                    : i s ( xc_find . m xc + * L . m n_expert e )
                    ? >= s 0 {
                        : b _a ( vec_set [i] state e 2 )
                        : b _b ( vec_set [i] slot e s )
                    } {}
                } {}
                = e + e 1
            }
            : ( Vec i ) want ( vec_new [i] )
            = e 0
            ~ < e . m n_expert {
                ? == ( vec_at [i] state e ) 1 { ( vec_push [i] want e ) } {}
                = e + e 1
            }
            : ( Vec i ) rss ( __lm_xc_victims m ( vec_len [i] want ) )
            : ( Vec i ) res ( vec_new [i] )
            : ~ i rj 0
            ~ & < rj ( vec_len [i] rss ) < rj ( vec_len [i] want ) {
                // (pinned until bound: bound only once loaded — a slot whose
                // load failed holds what it held, not this expert)
                ( xc_pin . m xc ( vec_at [i] rss rj ) )
                ( vec_push [i] res ( vec_at [i] want rj ) )
                = rj + rj 1
            }
            ? ( __lm_xp_fill m L res rss ) {
                = rj 0
                ~ < rj ( vec_len [i] res ) {
                    : i e3 ( vec_at [i] res rj )
                    ( xc_bind . m xc ( vec_at [i] rss rj ) + * L . m n_expert e3 )
                    : b _a ( vec_set [i] state e3 2 )
                    : b _b ( vec_set [i] slot e3 ( vec_at [i] rss rj ) )
                    = rj + rj 1
                }
                ? swap { ( __lm_ram_swap m L res ) } {}
            } {
                ( __lm_xc_drop m rss )
                = ok F
            }
            : ( Vec i ) map ( vec_zeroed [i] ( vec_len [i] ids ) )
            = a 0
            ~ < a nasn {
                : i e2 ( vec_at [i] ids a )
                : b _m ( vec_set [i] map a ? == ( vec_at [i] state e2 ) 2 ( vec_at [i] slot e2 ) -1 )
                = a + a 1
            }
            ? ( gk_dbuf_upload_i kit . m moe_expid map ) {} { = ok F }
            = ok & ok ( __lm_xp_mlp m pws ( mem_dup . m moe_expid ) ff nasn p )
            = e 0
            ~ < e . m n_expert {
                ? == ( vec_at [i] state e ) 2 {
                    : b _a ( vec_set [i] state e 3 )
                    = left - left 1
                } {}
                = e + e 1
            }
            ? > left 0 {
                // the next round rewrites the table and may reuse these slots
                ( __lm_flush m p keep )
                : b _s2 ( gk_sync kit )
                ( xc_next_pass . m xc )
            } {}
        }
        = ok & ok ( lk_moe_scatter kit . m moe_downb . m moe_wts dst K d count p )
        ^ ok
    } {}
    // one matvec per (position, expert), routed on the host — the
    // all-resident fallback's arithmetic, over the slots' weights
    ( __lm_flush m p keep )
    // (no routing from router logits that did not come down)
    = ok & ok ( gk_dbuf_download_host kit . m rlogitsd . m router_host )
    ( xc_next_pass . m xc )
    : ~ i b2 0
    ~ & ok < b2 count {
        : ( Vec i ) sel ( vec_new [i] )
        : ( Vec f ) wts ( vec_new [f] )
        ( __lm_moe_route m L b2 sel wts )
        : ~ i j 0
        ~ & ok < j ( vec_len [i] sel ) {
            : i e2 ( vec_at [i] sel j )
            : f w ( vec_at [f] wts j )
            : i s ( __lm_xp_slot m p keep L e2 )
            ? < s 0 { = ok F } {
                : ( Vec LmW ) ws ( vec_new [LmW] )
                : ~ i q 0
                ~ < q . m xp_np {
                    ( vec_push [LmW] ws @ LmW { ( mem_dup ( vec_at [LkW] . . m xc slotw + * s 3 q ) ) 0 } )
                    = q + q 1
                }
                = ok & ok ( __lm_xp_one m ws 0 0 0 b2 w dst p )
            }
            = j + j 1
        }
        = b2 + b2 1
    }
    ^ ok
}

// Does every layer's head take the f16 cache's kernels — a multiple of 64
// wide, its KV heads dividing the query heads?
// Does the KV cache keep f32 rows on CUDA (kv16 F)? MLA's, a head shape
// the f16 kernels do not read, or NURLLAMA_KV=f32 — what __lm_devplan
// sizes a device's cache by before the load decides kv16.
@ __lm_kv32 LlmImpl m → b {
    ? | . m mla ! ( __lm_kv16_shapes m ) { ^ T } {}
    ?? ( env_get `NURLLAMA_KV` ) { T kvv → { ^ ( string_eq_raw kvv `f32` ) } F → {} }
    ^ F
}

@ __lm_kv16_shapes LlmImpl m → b {
    : ~ i L 0
    ~ < L . m n_layer {
        : i hd ( __lm_l_i . m l_hd L . m head_dim )
        : i nkv ( __lm_l_i . m l_nkv L . m n_kv )
        // (a looped model's passes that keep no rows have no say)
        : b none & . . m lo on == nkv 0
        ? & ! none | | != 0 % hd 64 < nkv 1 != 0 % . m n_head nkv { ^ F } {}
        = L + L 1
    }
    ^ T
}

// …and the quantised (q8 / q4) rows' — the head shapes lk_fattn reads
// compact: hd / 32 dims a lane, an even count of at least 4 dividing a
// 32-element group (128-, 256- and 512-wide heads).
@ __lm_kvq_shapes LlmImpl m → b {
    : ~ i L 0
    ~ < L . m n_layer {
        : i hd ( __lm_l_i . m l_hd L . m head_dim )
        : i dpl / hd 32
        ? | | < hd 128 != % 32 dpl 0 | != % dpl 2 0 < dpl 4 { ^ F } {}
        = L + L 1
    }
    ^ T
}

// A matvec of weight `w` (its range starting `w.off` bytes in), the dispatch
// kernels.nu picks for the shape.
// A chunk's K or V rows into the cache at element `off`: f16 pairs when the
// cache is (kv16), f32 otherwise. One launch either way, its `off` scalar
// moved by a recorded step.
// (`kvw`: the layer's row width)
@ __lm_kv_put inout LlmImpl m GkBuf cache GkBuf src i off i n i kvw inout ( Vec GkLaunch ) p → b {
    ? & . m kv16 != . m kvt 16 { ^ ( lk_kv_putq . m kit . m kvt cache src off n kvw p ) } {}
    ? . m kv16 { ^ ( lk_kv_put16 . m kit cache src off kvw n p ) } {}
    ^ ( lk_copyat . m kit cache src off n p )
}

// Attention over the cache (non-MLA): flash attention over f16 rows when the
// cache is, lk_attn's score matrix otherwise. Two launches either way, both
// taking `npos0`.
@ __lm_attend inout LlmImpl m GkBuf q GkBuf kc GkBuf vc i nh i nkv i hd i npos0 i count i window i causal inout ( Vec GkLaunch ) p → b {
    ? & . m kv16 ( lk_fattn_tc_ok . m kit . m kvt nh nkv hd count ) { ^ ( lk_fattn_tc . m kit . m kvt q kc vc . m aod nh nkv hd npos0 count . m attn_scale window causal p ) } {}
    ? . m kv16 { ^ ( lk_fattn . m kit . m kvt q kc vc . m aod . m fpart nh nkv hd npos0 count . m attn_scale window causal p ) } {}
    ^ ( lk_attn . m kit . m warp q kc vc . m aod . m scored . m seld 0 nh nkv hd npos0 count . m n_ctx . m attn_scale window causal p )
}

// xd ← xd + W·x over count rows (an out-projection onto the residual
// stream): the integer matvec (a few positions on CUDA) or the int8 GEMM
// (a prefill chunk) adds into xd itself where it takes the product — the
// RMSNorm that reads xd next then
// does not write it, and spreads over n / 256 blocks (lk_rmsnorm_x8);
// else into tmpd, T returned: the caller adds tmpd (__lm_resid).
@ __lm_mv_res inout LlmImpl m LmW w GkBuf x i rows i cols i count inout b ok inout ( Vec GkLaunch ) p → b {
    : i gt . . w w gt
    : i boff . w off
    : i woff ? == gt 0 / boff 4 ? == gt 1 / boff 2 boff
    : b g8 ( lk_g8_ok . m kit . w w woff rows cols count . m g8q )
    : b x8 & & & ! g8 ( lk_x8_ok . m kit . m warp . w w 0 cols count . m x8q ) | != gt 8 >= rows 256 <= count 8
    : b acc & ( __lm_acc_on ) | g8 x8
    ? acc {
        = ok & ok ( __lm_res_flush m p count )
        = . m mv_acc T
        = ok & ok ( __lm_mv m w 0 x 0 . m xd rows cols count p )
        = . m mv_acc F
        ^ F
    } {}
    = ok & ok ( __lm_mv m w 0 x 0 . m tmpd rows cols count p )
    ^ T
}

// xd ← xd + tmpd: deferred (__lm_resid) or now.
@ __lm_res_tmp inout LlmImpl m b defer i count inout ( Vec GkLaunch ) p → b {
    ? defer { ^ ( __lm_resid m . m tmpd count p ) } {}
    ^ ( lk_addv . m kit . m xd . m tmpd * . m n_embd count p )
}

@ __lm_acc_on → b {
    ?? ( env_get `NURLLAMA_ACC` ) { T v → { ^ ! ( string_eq_raw v `0` ) } F → { ^ T } }
}

// xd ← xd + t over count rows: deferred to the next __lm_norm of xd where
// that can fuse it (a dense hybrid model on CUDA), else now.
@ __lm_resid inout LlmImpl m GkBuf t i count inout ( Vec GkLaunch ) p → b {
    : i ne . m n_embd
    ? & & & . m hybrid . m warp > ne 2048 == . m n_expert 0 {
        : b ok ( __lm_res_flush m p count )
        = . m pend_res t
        = . m pend_on T
        ^ ok
    } {}
    ^ ( lk_addv . m kit . m xd t * ne count p )
}

// The deferred residual add, launched (before anything else reads xd).
@ __lm_res_flush inout LlmImpl m inout ( Vec GkLaunch ) p i count → b {
    ? . m pend_on {} { ^ T }
    = . m pend_on F
    ^ ( lk_addv . m kit . m xd . m pend_res * . m n_embd count p )
}

// RMSNorm of `count` rows of n into y, leaving y quantised for the
// integer matvecs that read it next (lk_rmsnorm_x8) when they will.
@ __lm_norm inout LlmImpl m GkBuf x GkBuf w GkBuf y i n i count inout ( Vec GkLaunch ) p → b {
    // (a prefill chunk: y quantised for the int8 GEMM as it is written)
    : b g8 ( __lm_g8_shape m n count )
    ? & & . m pend_on == . x dptr . . m xd dptr > n 2048 {
        = . m pend_on F
        : b q8 | g8 ( lk_x8_shape_ok . m kit . m warp n count . m x8q )
        : b ok ( lk_add_rmsnorm . m kit . m xd . m pend_res w y n . m eps count q8 ? g8 . m g8q . m x8q ? g8 . m g8d . m x8d ? g8 . m g8s ( gk_buf_none GK_F32 ) p )
        ? g8 { ( __lm_g8_mark m y n count p ) } { ? q8 { ( __lm_x8_mark m y n count p ) } {} }
        ^ ok
    } {}
    ? . m pend_on { : b _f ( __lm_res_flush m p count ) } {}
    ? & > n 2048 | g8 ( lk_x8_shape_ok . m kit . m warp n count . m x8q ) {
        : b ok ( lk_rmsnorm_x8 . m kit x n w y n n . m eps count ? g8 . m g8q . m x8q ? g8 . m g8d . m x8d ? g8 . m g8s ( gk_buf_none GK_F32 ) p )
        ? g8 { ( __lm_g8_mark m y n count p ) } { ( __lm_x8_mark m y n count p ) }
        ^ ok
    } {}
    ^ ( lk_rmsnorm . m kit x w y n . m eps count p )
}

// SwiGLU in place (g ← silu(g)·u over count rows of n), quantised alike.
// (`wd`: the matvec that reads g next — when the int8 GEMM takes it, only
// the quantised g is written)
@ __lm_silumul inout LlmImpl m GkBuf g GkBuf u i n i count LmW wd inout ( Vec GkLaunch ) p → b {
    ? ( __lm_g8_shape m n count ) {
        : i wgt . . wd w gt
        : i wbo . wd off
        : b eaten ( lk_g8_ok . m kit . wd w ? == wgt 0 / wbo 4 ? == wgt 1 / wbo 2 wbo . m n_embd n count . m g8q )
        : b ok ( lk_silumul_x8 . m kit g u * n count . m g8q . m g8d . m g8s ! eaten p )
        ( __lm_g8_mark m g n count p )
        ^ ok
    } {}
    ? ( lk_x8_shape_ok . m kit . m warp n count . m x8q ) {
        : b ok ( lk_silumul_x8 . m kit g u * n count . m x8q . m x8d ( gk_buf_none GK_F32 ) T p )
        ( __lm_x8_mark m g n count p )
        ^ ok
    } {}
    ^ ( lk_silumul . m kit g u * n count p )
}

// Is a `count` × n x one the int8 GEMM's buffers hold, and a prefill
// chunk's size (CUDA)?
@ __lm_g8_shape LlmImpl m i n i count → b {
    ^ & & & & . m warp ( gk_buf_ok . m g8q ) >= count 16 == % n 256 0 <= * count n * 4 ( gk_buf_len . m g8q )
}

// The int8 GEMM's quantised x now holds `count` rows of n from buf.
@ __lm_g8_mark inout LlmImpl m GkBuf buf i n i count inout ( Vec GkLaunch ) p → v {
    = . m g8_ptr . buf dptr
    = . m g8_off 0
    = . m g8_cols n
    = . m g8_batch count
    = . m g8_plen ( vec_len [GkLaunch] p )
    = . m g8_alt F
}

@ __lm_glu_on → b {
    ?? ( env_get `NURLLAMA_GLU` ) { T v → { ^ == 0 ( nurl_str_eq ( string_data v ) `0` ) } F → { ^ T } }
}

// u ← W_up·x and g ← silu(g)·u (g the gate projection's output, n rows),
// ready for the down projection `wd`: on the int8 tensor cores the two are
// one launch (lk_gemm8_glu) and only the down projection's quantised x is
// written — into the second g8 set, x's own quantisation in the first
// being what the up projection reads.
@ __lm_upglu inout LlmImpl m LmW wu GkBuf x GkBuf g GkBuf u i n i ne i count LmW wd inout ( Vec GkLaunch ) p → b {
    : i gt . . wu w gt
    : i boff . wu off
    : i woff ? == gt 0 / boff 4 ? == gt 1 / boff 2 boff
    : i dgt . . wd w gt
    : i dbo . wd off
    : i dwoff ? == dgt 0 / dbo 4 ? == dgt 1 / dbo 2 dbo
    : b g8_live == . m g8_plen ( vec_len [GkLaunch] p )
    : b gsame & & & & & == . m g8_ptr . x dptr == . m g8_off 0 == . m g8_cols ne == . m g8_batch count g8_live != . m g8_ptr 0
    : b fuse & & & & & & ( gk_buf_ok . m g8q2 ) == % n 32 0 <= * count n * 4 ( gk_buf_len . m g8q2 ) ! & gsame . m g8_alt ( __lm_g8_shape m n count ) ( lk_g8_ok . m kit . wu w woff n ne count . m g8q ) ( lk_g8_ok . m kit . wd w dwoff ne n count . m g8q )
    ? fuse {
        : b ok ( lk_gemm8_glu . m kit . wu w woff x 0 g n ne count . m g8q . m g8d . m g8s ! gsame . m g8p . m nsm . m g8q2 . m g8d2 . m g8s2 p )
        = . m g8_ptr . g dptr
        = . m g8_off 0
        = . m g8_cols n
        = . m g8_batch count
        = . m g8_plen ( vec_len [GkLaunch] p )
        = . m g8_alt T
        ^ ok
    } {}
    : ~ b ok ( __lm_mv m wu 0 x 0 u n ne count p )
    = ok & ok ( __lm_silumul m g u n count wd p )
    ^ ok
}

// The quantised x now holds `count` rows of n from buf (offset 0), written
// by the launch just recorded.
@ __lm_x8_mark inout LlmImpl m GkBuf buf i n i count inout ( Vec GkLaunch ) p → v {
    = . m x8_ptr . buf dptr
    = . m x8_off 0
    = . m x8_cols n
    = . m x8_batch count
    = . m x8_plen ( vec_len [GkLaunch] p )
}

// Where a producer leaves `count` rows of n quantised for the matvec that reads
// them next: 0 nowhere, 1 lk_matvec_x8's buffers, 2 the int8 GEMM's.
@ __lm_xq_kind LlmImpl m i n i count → i {
    ? ( __lm_g8_shape m n count ) { ^ 2 } {}
    ^ ? ( lk_x8_shape_ok . m kit . m warp n count . m x8q ) 1 0
}

@ __lm_xq_q LlmImpl m i kind → GkBuf { ^ ? == kind 2 ( mem_dup . m g8q ) ( mem_dup . m x8q ) }

@ __lm_xq_d LlmImpl m i kind → GkBuf { ^ ? == kind 2 ( mem_dup . m g8d ) ( mem_dup . m x8d ) }

@ __lm_xq_s LlmImpl m i kind → GkBuf { ^ ? == kind 2 ( mem_dup . m g8s ) ( gk_buf_none GK_F32 ) }

@ __lm_xq_mark inout LlmImpl m i kind GkBuf x i n i count inout ( Vec GkLaunch ) p → v {
    ? == kind 1 { ( __lm_x8_mark m x n count p ) } {}
    ? == kind 2 { ( __lm_g8_mark m x n count p ) } {}
}

@ __lm_mv inout LlmImpl m LmW w i extra GkBuf x i xoff GkBuf y i rows i cols i batch inout ( Vec GkLaunch ) p → b {
    : i gt . . w w gt
    : i boff + . w off extra
    : i woff ? == gt 0 / boff 4 ? == gt 1 / boff 2 boff
    : ~ b ok T
    // (the tag holds only while nothing but matvecs ran since it was set)
    : b tag_live == . m x8_plen ( vec_len [GkLaunch] p )
    : b g8_live == . m g8_plen ( vec_len [GkLaunch] p )
    : b g8 ( lk_g8_ok . m kit . w w woff rows cols batch . m g8q )
    ? g8 {
        // a prefill chunk on the int8 tensor cores, x quantised once for
        // the matvecs that read it in a row
        : b gsame & & & & & == . m g8_ptr . x dptr == . m g8_off xoff == . m g8_cols cols == . m g8_batch batch g8_live != . m g8_ptr 0
        : b alt & gsame . m g8_alt
        = ok ( lk_gemm8 . m kit . w w woff x xoff y 0 rows cols batch ? alt . m g8q2 . m g8q ? alt . m g8d2 . m g8d ? alt . m g8s2 . m g8s ! gsame . m g8p . m nsm . m mv_acc p )
        = . m g8_alt alt
        = . m g8_ptr . x dptr
        = . m g8_off xoff
        = . m g8_cols cols
        = . m g8_batch batch
    } ? & ( lk_x8_ok . m kit . m warp . w w xoff cols batch . m x8q ) | != gt 8 >= rows 256 {
        // x quantised once for the matvecs that read it in a row (q/k/v,
        // gate/up)
        : b same & & & & & == . m x8_ptr . x dptr == . m x8_off xoff == . m x8_cols cols == . m x8_batch batch == . m x8_plen ( vec_len [GkLaunch] p ) != . m x8_ptr 0
        ? . m mv_acc
        { = ok ( lk_matvec_x8_acc . m kit . w w woff x xoff y 0 rows cols batch . m x8q . m x8d ! same p ) }
        { = ok ( lk_matvec_x8 . m kit . w w woff x xoff y 0 rows cols batch . m x8q . m x8d ! same p ) }
        = . m x8_ptr . x dptr
        = . m x8_off xoff
        = . m x8_cols cols
        = . m x8_batch batch
    } {
        = ok ( lk_matvec_sk . m kit . m warp . w w woff x xoff y 0 rows cols batch . m g8p . m nsm p )
    }
    // a matvec writing where the quantised x came from spoils it; a float
    // matvec carries the tag on only when it was live (an x rewritten by a
    // kernel in between — a norm — must not be matched later)
    ? == . y dptr . m x8_ptr { = . m x8_ptr 0 } {}
    // (a q8_0 of under 256 rows — DeltaNet's alpha / beta — keeps the
    // block-a-row float kernel: 4.3 µs against 4.7)
    ? | tag_live & ( lk_x8_ok . m kit . m warp . w w xoff cols batch . m x8q ) | != gt 8 >= rows 256 { = . m x8_plen ( vec_len [GkLaunch] p ) } { = . m x8_ptr 0 }
    ? == . y dptr . m g8_ptr { = . m g8_ptr 0 } {}
    ? | g8_live g8 { = . m g8_plen ( vec_len [GkLaunch] p ) } { = . m g8_ptr 0 }
    ^ ok
}

// Two q8_0 matvecs of few rows over the same x in one launch
// (lk_matvec2_q8): where __lm_mv would take each to the block-a-row kernel.
@ __lm_mv2_ok LlmImpl m LmW w LmW w2 i rows i cols i batch → b {
    ? | != . . w w gt 8 != . . w2 w gt 8 { ^ F } {}
    ^ & & & & . m warp < rows 2048 < batch 16 == % . w off 4 0 == % . w2 off 4 0
}

@ __lm_mv2 inout LlmImpl m LmW w LmW w2 GkBuf x GkBuf y GkBuf y2 i rows i cols i batch inout ( Vec GkLaunch ) p → b {
    : b tag_live == . m x8_plen ( vec_len [GkLaunch] p )
    : b g8_live == . m g8_plen ( vec_len [GkLaunch] p )
    : b ok ( lk_matvec2_q8 . m kit . w w . w off . w2 w . w2 off x 0 y y2 rows cols batch p )
    // (the tags as __lm_mv's float path leaves them)
    ? | == . y dptr . m x8_ptr == . y2 dptr . m x8_ptr { = . m x8_ptr 0 } {}
    ? tag_live { = . m x8_plen ( vec_len [GkLaunch] p ) } { = . m x8_ptr 0 }
    ? | == . y dptr . m g8_ptr == . y2 dptr . m g8_ptr { = . m g8_ptr 0 } {}
    ? g8_live { = . m g8_plen ( vec_len [GkLaunch] p ) } { = . m g8_ptr 0 }
    ^ ok
}

// Run what `p` holds now and start it afresh — the host needs a result
// mid-evaluation (the profiler's clock, the host MoE router). An
// evaluation that does this is not kept as a plan.
// ── a layer split: the device whose set the fields hold ─────────────────

// Is the model split across devices?
@ __lm_split LlmImpl m → b { ^ > ( vec_len [LmDev] . m devs ) 1 }

// Decide the devices (llm_set_gpus) and, across several, every layer's:
// fills m.devs, m.l_dev and m.out_dev; m.kit is the first device's. A model
// split across devices costs two small copies an evaluation (the residual
// to the next device, and back for the output), so the default splits only
// a model that does not fit on the best device alone. `pctx`: the context
// to plan the KV caches for. F, with why, for a setting it cannot honour.
@ __lm_devplan inout LlmImpl m Gguf gg b mtp_off b tied i pctx b ctx_max ( Vec i ) gords → !v String {
    ? . m warp {} { ^ @ !v String { T 0 } }
    // (a looped model's passes share their weights, and its loops go back and
    // forth over the same layers: one device)
    ? . . m lo on {
        ? > ( vec_len [i] gords ) 1 { ^ @ !v String { F ( string_from `nurllama: a looped model (dory2) runs on one device — name one with --gpus` ) } } {}
        ^ @ !v String { T 0 }
    } {}
    // (`gords`: the --gpus list, checked and its first device m.kit
    // already — __lm_gpu_list; empty for the default)
    : b auto == 0 ( vec_len [i] gords )
    : i ndev ( gpu_device_count )
    : ~ ( Vec i ) ords ( vec_clone [i] gords )
    ? auto {
        : i best ( gpu_best_device )
        ( vec_push [i] ords best )
        : ~ i o 0
        ~ < o ndev { ? != o best { ( vec_push [i] ords o ) } {} = o + o 1 }
    } {}
    : b one < ( vec_len [i] ords ) 2

    // what each layer takes on a device: its weights as the arena lays them
    // out, its KV cache at pctx positions (f16 rows: a bound for q8 / q4) and
    // its recurrent state; the rest — the output, the MTP block, a tied
    // token table — is the first device's
    : i nl . m n_layer
    : ~ ( Vec i ) lb ( vec_zeroed [i] nl )
    : ~ i rest 0
    // (the layers' weights summed: none known, and the plan needs shares)
    : ~ i wsum 0
    // each weight from the source the loader takes it from: the
    // safetensors source's tensors as each goes up — f32, an EXL3 trellis
    // as it is stored — and every GGUF tensor that source does not supply
    // (a partial --weights file; a checkpoint directory's GGUF holds
    // metadata alone) as the GGUF stores it
    ?? . m st {
        T sset → {
            : ~ i fi 0
            ~ < fi ( vec_len [St] . sset files ) {
                : ( Vec StTensor ) sts ( st_tensors ( vec_at [St] . sset files fi ) )
                : ~ i ti 0
                ~ < ti ( vec_len [StTensor] sts ) {
                    : StTensor tt ( vec_at [StTensor] sts ti )
                    : i tl ( __lm_st_layer . tt name )
                    : b skip | & ! tied ( string_eq_raw . tt name `model.embed_tokens.weight` ) & mtp_off >= tl nl
                    ? skip {} {
                        : i rb ( __lm_block_bytes ? ( string_ends_with . tt name `.trellis` ) . tt nbytes * . tt nelems 4 )
                        ? & >= tl 0 < tl nl { ( vec_set [i] lb tl + ( vec_at [i] lb tl ) rb ) = wsum + wsum rb } { = rest + rest rb }
                    }
                    = ti + ti 1
                }
                = fi + fi 1
            }
        }
        F → {}
    }
    : String mpre ( __lm_tname nl `` )
    : ( Vec GgufTensor ) tts ( gguf_tensors gg )
    : ~ i ti 0
    ~ < ti ( vec_len [GgufTensor] tts ) {
        : GgufTensor tt ( vec_at [GgufTensor] tts ti )
        : ~ b skip | | | & ! tied ( string_eq_raw . tt name `token_embd.weight` ) & mtp_off ( string_starts_with . tt name ( string_data mpre ) ) < . tt nbytes 0 ( string_eq_raw . tt name `per_layer_token_embd.weight` )
        ?? . m st { T sset → { ? skip {} { = skip ( _lm_st_supplies m sset ( string_data . tt name ) ) } } F → {} }
        ? skip {} {
            : i rb ( __lm_block_bytes ( __lm_tt_bytes m gg tt ) )
            : i tl ( __lm_tensor_layer . tt name )
            ? & >= tl 0 < tl nl { ( vec_set [i] lb tl + ( vec_at [i] lb tl ) rb ) = wsum + wsum rb } { = rest + rest rb }
        }
        = ti + ti 1
    }
    : String ss ? one ( string_new ) ( __lm_setting g_lm_split `NURLLAMA_SPLIT` )
    // (weights of no known size are not planned as weightless: the
    // default keeps the best device alone, a list asks for the shares)
    ? & == wsum 0 == 0 ( string_len ss ) {
        ? | auto one { ^ @ !v String { T 0 } } {}
        ^ @ !v String { F ( string_from `nurllama: the weights' sizes are not known here — give --split / NURLLAMA_SPLIT shares for --gpus` ) }
    } {}
    // (rows of f16 — a bound for q8 / q4 — or f32, as the load will keep)
    : b kv32 ( __lm_kv32 m )
    : ~ i L 0
    ~ < L nl {
        : b attends ! ( __lm_lin m L )
        : ~ i st 0
        ? attends { = st * * ? kv32 8 4 ? kv32 pctx ( __lm_kv_rows m L pctx ) ( __lm_l_kvd m L ) } {
            : i cdim ( __lm_ssm_cdim m )
            = st * 8 + * - . m ssm_kconv 1 cdim * * . m ssm_nv . m ssm_dk . m ssm_dv
        }
        ( vec_set [i] lb L + ( vec_at [i] lb L ) st )
        = L + L 1
    }
    // activation scratch, a prefill chunk's, and slack: what a device keeps
    // beside its layers — and for a MoE the margin __lm_experts keeps before
    // it loads the routed experts whole (a tenth of what is free, 512 MB at
    // least), so that "fits" means here what it means there
    // (+ f32 attention's score rows, LM_CHUNK × n_head a position, on
    // every device: __lm_dev_scratch)
    : i reserve + * 640 1048576 ? kv32 * * * LM_CHUNK . m n_head pctx 4 0
    : i xmargin0 ? > . m n_expert 0 ? > / ( gk_mem_free . m kit ) 10 536870912 / ( gk_mem_free . m kit ) 10 536870912 0
    // (+ a vision tower's reserve on the first device: llm_set_reserve)
    : ~ i total + + + rest reserve xmargin0 g_lm_reserve
    = L 0
    ~ < L nl { = total + total ( vec_at [i] lb L ) = L + L 1 }
    // (a draft model that has to go here: not where that alone would make the
    // model stream)
    ? > . m df_bytes 0 {
        ? & <= total ( gk_mem_free . m kit ) > + total . m df_bytes ( gk_mem_free . m kit ) {
            ( __lm_draft_note ( string_data . m df_path ) `left off: the model needs the device's memory` )
            = . m df_path ( string_new )
            = . m df_bytes 0
        } { = total + total . m df_bytes }
    } {}
    // (NURLLAMA_STREAM=MiB: a dense model streams at least so much of itself,
    // whether it has to or not — on the best device alone)
    : i ask * 1048576 ( __lm_env_int `NURLLAMA_STREAM` 0 )
    ? & | auto one > ask 0 {
        ?? ( __lm_ws_plan m gg total pctx ctx_max ask ) {
            // (a model that streams nothing is placed like any other)
            T _ → { ? | one . . m ws on { ^ @ !v String { T 0 } } {} }
            F e → { ^ @ !v String { F e } }
        }
    } {}
    ? & | auto one <= total ( gk_mem_free . m kit ) { ^ @ !v String { T 0 } } {}
    ? one { ^ ( __lm_ws_plan m gg total pctx ctx_max 0 ) } {}
    // (an expert cache asked for streams a MoE's experts through the best
    // device alone, and so do EXL3 experts, always — a split keeps whole
    // stacks, __lm_experts: the automatic plan does not split either)
    ? & & auto > . m n_expert 0 | | > ( __lm_env_int `NURLLAMA_EXPERT_SLOTS` 0 ) 0 > ( __lm_env_int `NURLLAMA_EXPERT_CACHE` 0 ) 0 == ( __lm_xc_src m ) XC_EXL3 { ^ @ !v String { T 0 } } {}

    // the devices' kits and the room each has (a GPU named twice — --gpus
    // 0,0 — is one pool: an entry's room is less what the earlier entries
    // on that GPU keep beside their layers)
    : ~ ( Vec GpuKit ) kits ( vec_new [GpuKit] )
    : ~ ( Vec i ) cap ( vec_new [i] )
    : ~ ( Vec i ) phys ( vec_new [i] )
    : ~ ( Vec i ) ovh ( vec_new [i] )
    : ~ i d 0
    ~ < d ( vec_len [i] ords ) {
        : GpuKit kd ? == d 0 ( GpuKit_share . m kit ) ( gk_open ( vec_at [i] ords d ) )
        // (gk_open falls back to the CPU backend — the process's — when a
        // CUDA context will not open: a split's device is CUDA's, as the
        // first is, or the load fails)
        ? & ( gk_ok kd ) != 0 ( nurl_str_eq ( gk_backend kd ) `cuda` ) {} {
            : String de ( string_from `nurllama: CUDA device ` )
            ( string_push_int de ( vec_at [i] ords d ) ) ( string_push_str de ` of the split does not open` )
            ^ @ !v String { F de }
        }
        ( gk_async kd T )
        ? > d 0 { ( __lm_prof_kit kd ) } {}
        : i fr ( gk_mem_free kd )
        : i xm ? > . m n_expert 0 ? > / fr 10 536870912 / fr 10 536870912 0
        : i ph . ( gk_gpu kd ) dev
        : ~ i shared 0
        : ~ i d2 0
        ~ < d2 d { ? == ( vec_at [i] phys d2 ) ph { = shared + shared ( vec_at [i] ovh d2 ) } {} = d2 + d2 1 }
        ( vec_push [i] ovh + + reserve xm ? == d 0 + rest g_lm_reserve 0 )
        ( vec_push [i] cap - - fr ( vec_at [i] ovh d ) shared )
        ( vec_push [i] phys ph )
        ( vec_push [GpuKit] kits kd )
        = d + d 1
    }
    : i nd ( vec_len [GpuKit] kits )
    // each layer's device: in proportion to the shares asked for, or as
    // many as each one holds, in order (the last takes what is left)
    : ~ ( Vec i ) ld ( vec_zeroed [i] nl )
    ? > ( string_len ss ) 0 {
        ?? ( __lm_share_list ss ) {
            T sh → {
                ? != ( vec_len [f] sh ) nd {
                    ^ @ !v String { F ( string_from `nurllama: --split / NURLLAMA_SPLIT needs one share per device` ) }
                } {}
                : ~ f tot 0.0
                = d 0
                ~ < d nd { = tot + tot ( vec_at [f] sh d ) = d + d 1 }
                // (shares whose sum overflows have no proportion)
                ? | ( float_is_inf tot ) ( float_is_nan tot ) {
                    ^ @ !v String { F ( string_from `nurllama: --split / NURLLAMA_SPLIT takes comma-separated positive shares (3,1)` ) }
                } {}
                : ~ f acc 0.0
                : ~ i first 0
                = d 0
                ~ < d nd {
                    = acc + acc ( vec_at [f] sh d )
                    : i upto ? == d - nd 1 nl # i + * / acc tot # f nl 0.5
                    = L first
                    ~ < L upto { ( vec_set [i] ld L d ) = L + L 1 }
                    ? > upto first { = first upto } {}
                    = d + d 1
                }
            }
            F → { ^ @ !v String { F ( string_from `nurllama: --split / NURLLAMA_SPLIT takes comma-separated positive shares (3,1)` ) } }
        }
    } {
        = d 0
        : ~ i used 0
        : ~ i room ( vec_at [i] cap 0 )
        // (the layers each entry was given: a later entry on the same GPU
        // has that much less room)
        : ~ ( Vec i ) placed ( vec_zeroed [i] nd )
        = L 0
        ~ < L nl {
            : i need ( vec_at [i] lb L )
            // (on past every device that cannot hold the layer — a small
            // one between larger ones takes none; the last takes what is
            // left, and the load fails, out of device memory, if it cannot)
            ~ & > + used need room < d - nd 1 {
                ( vec_set [i] placed d used )
                = d + d 1
                = used 0
                = room ( vec_at [i] cap d )
                : ~ i d2 0
                ~ < d2 d { ? == ( vec_at [i] phys d2 ) ( vec_at [i] phys d ) { = room - room ( vec_at [i] placed d2 ) } {} = d2 + d2 1 }
            }
            ( vec_set [i] ld L d )
            = used + used need
            = L + L 1
        }
        // (a MoE the devices cannot hold whole between them is not split:
        // across a split its routed experts are whole stacks, and the
        // best device alone streams them through its expert cache — so an
        // automatic plan whose last device overflows keeps that device)
        ? & & auto > . m n_expert 0 > used room { ^ @ !v String { T 0 } } {}
        // (nor a dense one: the best device streams what it has no room for)
        ? & auto > used room { ^ ( __lm_ws_plan m gg total pctx ctx_max 0 ) } {}
    }
    // (a device left without a layer is not used: the others renumber)
    : ~ ( Vec i ) keep ( vec_zeroed [i] nd )
    = L 0
    ~ < L nl { ( vec_set [i] keep ( vec_at [i] ld L ) 1 ) = L + L 1 }
    ( vec_set [i] keep 0 1 )
    : ~ ( Vec i ) renum ( vec_zeroed [i] nd )
    : ~ i nk 0
    = d 0
    ~ < d nd { ? == ( vec_at [i] keep d ) 1 { ( vec_set [i] renum d nk ) = nk + nk 1 } {} = d + d 1 }
    ? < nk 2 { ^ @ !v String { T 0 } } {}
    = L 0
    ~ < L nl { ( vec_set [i] ld L ( vec_at [i] renum ( vec_at [i] ld L ) ) ) = L + L 1 }
    // every device's set starts as the first one's, empty, with its own kit
    = d 0
    ~ < d nd {
        ? == ( vec_at [i] keep d ) 1 {
            : ~ LmDev dv ( mem_dup ( __lm_dev_save m ) )
            = . dv kit ( GpuKit_share ( vec_at [GpuKit] kits d ) )
            ( vec_push [LmDev] . m devs dv )
        } {}
        = d + d 1
    }
    = . m l_dev ( vec_clone [i] ld )
    = . m cur_dev 0
    = . m out_dev 0
    ? ( _lm_verbose ) {
        = d 0
        ~ < d nk {
            : ~ i lo -1
            : ~ i hi -1
            = L 0
            ~ < L nl { ? == ( vec_at [i] ld L ) d { ? < lo 0 { = lo L } {} = hi L } {} = L + L 1 }
            : String sm ( string_from `[nurllama] split: layers ` )
            ( string_push_int sm lo ) ( string_push_str sm `-` ) ( string_push_int sm hi )
            ( string_push_str sm ` on ` ) ( string_push_str sm ( gpu_name ( gk_gpu . ( vec_at [LmDev] . m devs d ) kit ) ) )
            ? == d 0 { ( string_push_str sm ` (with the embeddings and the output)` ) } {}
            ( nurl_eprintln ( string_data sm ) )
            = d + d 1
        }
    } {}
    ^ @ !v String { T 0 }
}

// The current device's set, as an LmDev.
@ __lm_dev_save LlmImpl m → LmDev {
    ^ @ LmDev { . m kit . m nsm . m prm . m arena . m arena_off . m arena_len . m chunk . m chunk_off . m chunk_len
        . m xd . m xnd . m qd . m kd . m vd . m aod . m tmpd . m qn2d . m kn2d . m tn2d . m gd . m ud . m scored . m fpart . m ones
        . m qkvd . m convd . m zd . m betad . m alphad . m dnd . m dnn . m qgd . m gated . m dnsc
        . m qad . m qrd . m iqd . m ikd . m ikn . m iwd . m iscd . m seld . m headid
        . m x8q . m x8d . m g8q . m g8d . m g8s . m g8q2 . m g8d2 . m g8s2 . m g8p
        . m rlogitsd . m router_host . m moe_outd . m moe_expid . m moe_wts . m moe_gate . m moe_up . m moe_downb . m bias_all . m escale_all . m moe_y . m nco
        . m exl3_on . m exl3 . m exl3_aux . m rff . m q4s . m rtab }
}

// Device d's set into the fields.
@ __lm_dev_load inout LlmImpl m i k → v {
    : LmDev d ( mem_dup ( vec_at [LmDev] . m devs k ) )
    = . m kit . d kit
    = . m nsm . d nsm
    = . m prm . d prm
    = . m arena . d arena
    = . m arena_off . d arena_off
    = . m arena_len . d arena_len
    = . m chunk . d chunk
    = . m chunk_off . d chunk_off
    = . m chunk_len . d chunk_len
    = . m xd . d xd
    = . m xnd . d xnd
    = . m qd . d qd
    = . m kd . d kd
    = . m vd . d vd
    = . m aod . d aod
    = . m tmpd . d tmpd
    = . m qn2d . d qn2d
    = . m kn2d . d kn2d
    = . m tn2d . d tn2d
    = . m gd . d gd
    = . m ud . d ud
    = . m scored . d scored
    = . m fpart . d fpart
    = . m ones . d ones
    = . m qkvd . d qkvd
    = . m convd . d convd
    = . m zd . d zd
    = . m betad . d betad
    = . m alphad . d alphad
    = . m dnd . d dnd
    = . m dnn . d dnn
    = . m qgd . d qgd
    = . m gated . d gated
    = . m dnsc . d dnsc
    = . m qad . d qad
    = . m qrd . d qrd
    = . m iqd . d iqd
    = . m ikd . d ikd
    = . m ikn . d ikn
    = . m iwd . d iwd
    = . m iscd . d iscd
    = . m seld . d seld
    = . m headid . d headid
    = . m x8q . d x8q
    = . m x8d . d x8d
    = . m g8q . d g8q
    = . m g8d . d g8d
    = . m g8s . d g8s
    = . m g8q2 . d g8q2
    = . m g8d2 . d g8d2
    = . m g8s2 . d g8s2
    = . m g8p . d g8p
    = . m rlogitsd . d rlogitsd
    = . m router_host . d router_host
    = . m moe_outd . d moe_outd
    = . m moe_expid . d moe_expid
    = . m moe_wts . d moe_wts
    = . m moe_gate . d moe_gate
    = . m moe_up . d moe_up
    = . m moe_downb . d moe_downb
    = . m bias_all . d bias_all
    = . m escale_all . d escale_all
    = . m moe_y . d moe_y
    = . m nco . d nco
    = . m exl3_on . d exl3_on
    = . m exl3 . d exl3
    = . m exl3_aux . d exl3_aux
    = . m rff . d rff
    = . m q4s . d q4s
    = . m rtab . d rtab
}

// Make device d's set the current one (the current one saved first). The
// quantised-x tags name buffers of the device they were made on: forgotten.
@ __lm_dev_use inout LlmImpl m i d → v {
    ? | ! ( __lm_split m ) == d . m cur_dev { ^ } {}
    ( vec_set [LmDev] . m devs . m cur_dev ( __lm_dev_save m ) )
    ( __lm_dev_load m d )
    = . m cur_dev d
    = . m x8_ptr 0
    = . m g8_ptr 0
    = . m g8_alt F
}

// Layer L's device (0 on one device).
@ __lm_ldev LlmImpl m i L → i { ? ( __lm_split m ) { ^ ( __lm_l_i . m l_dev L 0 ) } {} ^ 0 }

// The kit of layer L's device — what a launch over that layer's own buffers
// (its KV cache, its recurrent states) is made with.
@ __lm_lkit LlmImpl m i L → GpuKit {
    ? ( __lm_split m ) { ^ ( GpuKit_share . ( vec_at [LmDev] . m devs ( __lm_ldev m L ) ) kit ) } {}
    ^ ( GpuKit_share . m kit )
}

// The output device's kit (the output projection, the MTP block, the
// logits and argmax buffers live there).
@ __lm_okit LlmImpl m → GpuKit {
    ? ( __lm_split m ) { ^ ( GpuKit_share . ( vec_at [LmDev] . m devs . m out_dev ) kit ) } {}
    ^ ( GpuKit_share . m kit )
}

// Recording: the launches that follow run on device d. The residual so far
// (the batch's xd rows, its pending add flushed first) goes along — a copy
// the replay makes between the two devices' launches (__lm_run_cut) —
// and, for MLA, the last indexer's selection a shared layer attends.
@ __lm_seg_enter inout LlmImpl m inout ( Vec GkLaunch ) p i d i count → b {
    ? | ! ( __lm_split m ) == d . m cur_dev { ^ T } {}
    : b ok ( __lm_res_flush m p count )
    : i rows * count . m xw
    : GkBuf xs ( gk_buf_view . m xd 0 rows )
    : GkBuf ss ( gk_buf_view . m seld 0 * count . m n_ctx )
    : b xok ( gk_buf_ok xs )
    ( __lm_dev_use m d )
    ( vec_push [i] . m pl_cut ( vec_len [GkLaunch] p ) )
    ( vec_push [i] . m pl_cdev d )
    ( vec_push [GkBuf] . m pl_csrc xs )
    ( vec_push [GkBuf] . m pl_cdst ( gk_buf_view . m xd 0 rows ) )
    ? . m mla {
        ( vec_push [i] . m pl_cut ( vec_len [GkLaunch] p ) )
        ( vec_push [i] . m pl_cdev d )
        ( vec_push [GkBuf] . m pl_csrc ss )
        ( vec_push [GkBuf] . m pl_cdst ( gk_buf_view . m seld 0 * count . m n_ctx ) )
    } {}
    // (a PRM recording reads its scalars from this device's PRM from here on)
    ? ( lk_prm_active ) { ( lk_prm_on . m prm ) } {}
    ^ & & ok xok ( gk_buf_ok ( gk_buf_view . m xd 0 rows ) )
}

// Launches l[from .. to), in order (F on the first that fails).
@ __lm_run_range ( Vec GkLaunch ) l i from i to → b {
    : ~ i j from
    ~ < j to {
        ? ( gk_replay ( vec_at [GkLaunch] l j ) ) {} { ^ F }
        = j + j 1
    }
    ^ T
}

// A PRM plan: its launches read the uploaded scalars — as one graph a segment,
// or (no graph) launch by launch, never patched.
@ __lm_plan_graphs inout LlmImpl m inout LmPlan q b prm_up ( Vec Gpu ) dgpu → b {
    ? prm_up {} { ^ F }
    : i nseg + ( vec_len [i] . q cut ) 1
    : ~ i from 0
    : ~ i sg 0
    ~ < sg nseg {
        : i to ? < sg - nseg 1 ( vec_at [i] . q cut sg ) ( vec_len [GkLaunch] . q l )
        : i sd ( __lm_seg_dev . q cdev . q dev0 sg )
        : Gpu sgpu ( vec_at [Gpu] dgpu ? < sd ( vec_len [Gpu] dgpu ) sd 0 )
        ? < from to {
            ? & . q gtry ! ( gpu_graph_ok ( vec_at [GpuGraph] . q grs sg ) ) {
                ? ( gpu_graph_begin sgpu ) {
                    : b rec ( __lm_run_range . q l from to )
                    : GpuGraph g1 ( gpu_graph_end sgpu )
                    // (a recording that failed part way: no graph)
                    ( vec_set [GpuGraph] . q grs sg ? rec g1 ( gpu_graph_none ) )
                } {}
                // (no capture: never tried again; the plan runs as is)
                ? ( gpu_graph_ok ( vec_at [GpuGraph] . q grs sg ) ) {} { = . q gtry F }
            } {}
            ? ( gpu_graph_ok ( vec_at [GpuGraph] . q grs sg ) ) {
                // (the host goes on: what it does next on the device
                // waits for it — but the answers and the experts that
                // come beside a layer's mixer, __lm_xc_ask)
                ? == 0 ( gpu_graph_start sgpu ( vec_at [GpuGraph] . q grs sg ) ) {} { ^ F }
            } {
                ? ( __lm_run_range . q l from to ) {} { ^ F }
            }
        } {}
        ? < sg - nseg 1 {
            // (the next one is a graph already: it can wait for itself)
            = . . m xc gated & . q gtry ( gpu_graph_ok ( vec_at [GpuGraph] . q grs + sg 1 ) )
            = . . m ws graphs . . m xc gated
            : b took ( __lm_cut_take m ( vec_at [i] . q cdev sg ) ( vec_at [GkBuf] . q cdst sg ) ( vec_at [GkBuf] . q csrc sg ) )
            = . . m xc gated F
            = . . m ws graphs F
            ? took {} { ^ F }
        } {}
        = from to
        = sg + sg 1
    }
    // (one that failed on the device says so here)
    : ~ b over T
    : ~ i d 0
    ~ < d ( vec_len [Gpu] dgpu ) { = over & over ( gpu_graph_wait ( vec_at [Gpu] dgpu d ) ) = d + d 1 }
    ^ over
}

// Replay plan q (recorded for this call's shape): PRM's scalars uploaded
// (prm_up) or its launches patched with this call's positions, segment by
// segment — as graphs where captured — with each cut's copy or host's turn
// between them.
@ __lm_plan_run inout LlmImpl m inout LmPlan q b prm_up ( Vec Gpu ) dgpu i pos0 i npos0 i ssin → b {
    ? . q prm {
        // (the experts its last turn sent for are over with it: whoever asked
        // for them hears of a failure, not a request after it)
        : b ran ( __lm_plan_graphs m q prm_up dgpu )
        ^ & ( __lm_xc_arrived m ) ran
    } {}
    : ~ b ok T
    : ~ i j 0
    ~ < j ( vec_len [i] . q rope ) { = ok & ok ( lk_set . q l ( vec_at [i] . q rope j ) `pos0` pos0 ) = j + j 1 }
    = j 0
    ~ < j ( vec_len [i] . q copy ) {
        // (a sliding layer's rows, two launches a layer, and its attention's
        // position count from its base on)
        = ok & ok ( lk_set . q l ( vec_at [i] . q copy j ) `off` * - pos0 ( __lm_kb m / j 2 ) ( vec_at [i] . q copyw j ) )
        = j + j 1
    }
    = j 0
    ~ < j ( vec_len [i] . q attn ) {
        : i at ( vec_at [i] . q attn j )
        : i nposb - npos0 ( __lm_kb m j )
        = ok & ok ( lk_set . q l at `npos0` nposb )
        // (the split kernel's join takes it too; the tensor-core
        // kernel is one launch, and the next has no npos0)
        : b _j ( lk_set . q l + at 1 `npos0` nposb )
        = j + j 1
    }
    = j 0
    ~ < j ( vec_len [i] . q npos ) { = ok & ok ( lk_set . q l ( vec_at [i] . q npos j ) `npos0` npos0 ) = j + j 1 }
    = j 0
    ~ < j ( vec_len [i] . q sin ) { = ok & ok ( lk_set . q l ( vec_at [i] . q sin j ) `sfrom` ssin ) = j + j 1 }
    ^ & ok ( __lm_run_cut_m m . q l . q cut . q cdev . q cdst . q csrc )
}

// Run a recorded plan: launch by launch, and across a split segment by
// segment with each
// cut's copy between them (gk_dbuf_copy, peer to peer: ordered after
// everything the earlier device was given and before anything the next one
// is, so a boundary costs no host sync) or the host's turn (cdev < 0:
// __lm_hcut) taken there.
@ __lm_run_cut_m inout LlmImpl m ( Vec GkLaunch ) l ( Vec i ) cut ( Vec i ) cdev ( Vec GkBuf ) cdst ( Vec GkBuf ) csrc → b {
    : i nc ( vec_len [i] cut )
    ? == nc 0 { ^ ( lk_run l ) } {}
    : ~ i j 0
    : ~ i s 0
    ~ < s nc {
        : i c ( vec_at [i] cut s )
        ? ( __lm_run_range l j c ) {} { ^ F }
        = j c
        ? ( __lm_cut_take m ( vec_at [i] cdev s ) ( vec_at [GkBuf] cdst s ) ( vec_at [GkBuf] csrc s ) ) {} { ^ F }
        = s + s 1
    }
    ^ ( __lm_run_range l j ( vec_len [GkLaunch] l ) )
}

// What happens at a plan's cut: the host's turn (cd < 0), or the copy of a
// device change.
@ __lm_cut_take inout LlmImpl m i cd GkBuf dst GkBuf src → b {
    ? <= cd - 0 LM_TAP_CUT { ^ ( __lm_tap_take m - - 0 cd LM_TAP_CUT src ) } {}
    ? <= cd - 0 LM_WS_CUT {
        : i v - - 0 cd LM_WS_CUT
        : i u / v 8
        : i what % v 8
        ? == what WS_ASK { ^ ( ws_ask . m kit . m ws u ) } {}
        ? == what WS_GET { ^ ( ws_get . m kit . m ws u ) } {}
        : b part >= what WS_PART
        ^ ? == % what 2 WS_USE ( ws_use . m kit . m ws u part ) ( ws_done . m kit . m ws u part )
    } {}
    ? < cd 0 {
        : i v - -1 cd
        : i kind % v 4
        : i L / v 1024
        ? == kind XC_PLE { ^ ( __lm_ple_pick m ) } {}
        : i nasn * % / v 4 256 . m n_expert_used
        ? == kind XC_SERVE {} { ( __lm_xc_ask m ) }
        ^ | == kind XC_ASK ( __lm_xc_step m L nasn == kind XC_SERVE )
    } {}
    ^ ( gk_dbuf_copy . m kit dst src )
}

// The device segment sg of a plan runs on: dev0, or the last device change
// before it (a host's turn changes none).
@ __lm_seg_dev ( Vec i ) cdev i dev0 i sg → i {
    : ~ i k - sg 1
    ~ >= k 0 {
        : i d ( vec_at [i] cdev k )
        ? >= d 0 { ^ d } {}
        = k - k 1
    }
    ^ dev0
}

// The recording's device changes, forgotten (a new recording starts at the
// current device).
@ __lm_cut_reset inout LlmImpl m → v {
    ( vec_clear [i] . m pl_cut )
    ( vec_clear [i] . m pl_cdev )
    ( vec_clear [GkBuf] . m pl_cdst )
    ( vec_clear [GkBuf] . m pl_csrc )
    = . m pl_dev0 . m cur_dev
}

@ __lm_flush inout LlmImpl m inout ( Vec GkLaunch ) p inout b keep → v {
    = . m x8_ptr 0
    = . m g8_ptr 0
    // (a launch or a split's boundary copy that failed fails the evaluation)
    : ( Vec i ) fcut ( mem_replace [( Vec i )] . m pl_cut ( vec_new [i] ) )
    : ( Vec i ) fdev ( mem_replace [( Vec i )] . m pl_cdev ( vec_new [i] ) )
    : ( Vec GkBuf ) fdst ( mem_replace [( Vec GkBuf )] . m pl_cdst ( vec_new [GkBuf] ) )
    : ( Vec GkBuf ) fsrc ( mem_replace [( Vec GkBuf )] . m pl_csrc ( vec_new [GkBuf] ) )
    ? ( __lm_run_cut_m m p fcut fdev fdst fsrc ) {} { ( __lm_fail `nurllama: the device failed in an evaluation (a launch, or the copy between a split's devices)` ) }
    ( vec_clear [GkLaunch] p )
    ( __lm_cut_reset m )
    = keep F
}

@ __lm_prof_mark inout LlmImpl m inout ( Vec GkLaunch ) p inout b keep → i {
    ? . m prof_on {} { ^ 0 }
    ( __lm_flush m p keep )
    ^ ( __lm_prof_now m )
}

// Record (into `p`) every launch of one evaluation of `count` positions at
// pos0 — the forward pass and the logits its mode asks for. `keep` is
// cleared when the host had to step in on the way (see __lm_flush).
// A qwen35 layer's token mixer over the batch, into tmpd (the caller adds it
// to the residual):
//   full attention  [q | gate] = attn_q·x̂; q, k RMSNormed per head; NEOX
//                   rotary on the first rope_dim dims; causal GQA attention
//                   over the KV cache; · sigmoid(gate); attn_output
//   Gated DeltaNet  qkv = attn_qkv·x̂ through the causal conv (+ SiLU); the
//                   delta rule over the layer's recurrent state; RMSNorm per
//                   head gated by silu(attn_gate·x̂); ssm_out
// x̂ is the layer's input norm of x. The rope / copy / attention launches go
// on the same lists as a llama layer's, so a replay moves them to its
// position; the DeltaNet ones have no position — their state carries it.
// (the layer's output is added onto xd: __lm_mv_res, `defer` as it says)
@ __lm_q35_mix inout LlmImpl m inout ( Vec GkLaunch ) p i L i count i pos0 i kvlen b causal b defer → b {
    : GpuKit kit . m kit
    : i ne . m n_embd
    : i hd . m head_dim
    : i nh . m n_head
    : i nkv . m n_kv
    : i kvdim * nkv hd
    : i qd_ . m q_dim
    : ~ b ok ( __lm_norm m . m xd ( vec_at [GkBuf] . m attn_norm L ) . m xnd ne count p )
    ? ! ( __lm_lin m L ) {
        // (q, k and v back to back: they share one quantised x)
        = ok & ok ( __lm_mv m ( vec_at [LmW] . m wq L ) 0 . m xnd 0 . m qgd * 2 qd_ ne count p )
        = ok & ok ( __lm_mv m ( vec_at [LmW] . m wk L ) 0 . m xnd 0 . m kd kvdim ne count p )
        = ok & ok ( __lm_mv m ( vec_at [LmW] . m wv L ) 0 . m xnd 0 . m vd kvdim ne count p )
        = ok & ok ( lk_qgate_split kit . m qgd . m qd . m gated nh hd count p )
        = ok & ok ( lk_rmsnorm kit . m qd ( vec_at [GkBuf] . m q_norm L ) . m qn2d hd . m eps * nh count p )
        = ok & ok ( lk_rmsnorm kit . m kd ( vec_at [GkBuf] . m k_norm L ) . m kn2d hd . m eps * nkv count p )
        ( vec_push [i] . m pl_rope ( vec_len [GkLaunch] p ) )
        = ok & ok ( __lm_rope_m m kit . m qn2d nh hd count pos0 p )
        ( vec_push [i] . m pl_rope ( vec_len [GkLaunch] p ) )
        = ok & ok ( __lm_rope_m m kit . m kn2d nkv hd count pos0 p )
        ( vec_push [i] . m pl_copy ( vec_len [GkLaunch] p ) )
        ( vec_push [i] . m pl_copyw kvdim )
        = ok & ok ( __lm_kv_put m ( vec_at [GkBuf] . m kcache L ) . m kn2d * pos0 kvdim * count kvdim kvdim p )
        ( vec_push [i] . m pl_copy ( vec_len [GkLaunch] p ) )
        ( vec_push [i] . m pl_copyw kvdim )
        = ok & ok ( __lm_kv_put m ( vec_at [GkBuf] . m vcache L ) . m vd * pos0 kvdim * count kvdim kvdim p )
        ( vec_push [i] . m pl_attn ( vec_len [GkLaunch] p ) )
        = ok & ok ( __lm_attend m . m qn2d ( vec_at [GkBuf] . m kcache L ) ( vec_at [GkBuf] . m vcache L ) nh nkv hd ? causal + pos0 1 kvlen count 0 ? causal 1 0 p )
        ? & ! ( __lm_g8_shape m qd_ count ) ( lk_x8_shape_ok kit . m warp qd_ count . m x8q ) {
            = ok & ok ( lk_sigmul_x8 kit . m aod . m gated * qd_ count . m x8q . m x8d p )
            ( __lm_x8_mark m . m aod qd_ count p )
        } { = ok & ok ( lk_sigmul kit . m aod . m gated * qd_ count p ) }
        ? ( __lm_mv_res m ( vec_at [LmW] . m wo L ) . m aod ne qd_ count ok p ) { = ok & ok ( __lm_res_tmp m defer count p ) } {}
        ^ ok
    } {}
    : i nk . m ssm_nk
    : i nv . m ssm_nv
    : i dk . m ssm_dk
    : i dv . m ssm_dv
    : i vd_ * nv dv
    : i cdim + * * 2 nk dk vd_
    = ok & ok ( __lm_mv m ( vec_at [LmW] . m ssm_qkv L ) 0 . m xnd 0 . m qkvd cdim ne count p )
    = ok & ok ( __lm_mv m ( vec_at [LmW] . m ssm_z L ) 0 . m xnd 0 . m zd vd_ ne count p )
    ? ( __lm_mv2_ok m ( vec_at [LmW] . m ssm_beta L ) ( vec_at [LmW] . m ssm_alpha L ) nv ne count ) {
        = ok & ok ( __lm_mv2 m ( vec_at [LmW] . m ssm_beta L ) ( vec_at [LmW] . m ssm_alpha L ) . m xnd . m betad . m alphad nv ne count p )
    } {
        = ok & ok ( __lm_mv m ( vec_at [LmW] . m ssm_beta L ) 0 . m xnd 0 . m betad nv ne count p )
        = ok & ok ( __lm_mv m ( vec_at [LmW] . m ssm_alpha L ) 0 . m xnd 0 . m alphad nv ne count p )
    }
    : i kp ? . m spec_keep 1 0
    : b sinp <= count + LM_MTP_MAX 1
    ? sinp { ( vec_push [i] . m pl_sin ( vec_len [GkLaunch] p ) ) } {}
    = ok & ok ( lk_ssm_conv kit . m qkvd ( vec_at [GkBuf] . m ssm_conv L ) ( vec_at [GkBuf] . m conv_state L ) . m convd cdim . m ssm_kconv count ( vec_at [GkBuf] . m conv_slots L ) kp . m spec_sin p )
    // (the per-position norms and gates first, so the recurrence is only
    // what waits for the state)
    // (a prefill chunk: a decode step's few positions keep the one-launch
    // kernel — 9 µs a layer against 16 for the pair)
    // (and no per-position states kept: the prefill form keeps none)
    // (lk_deltanet_prep: a warp a key head, a lane each of its value heads)
    : b dprep & & & & & . m warp == dk 128 ( gk_buf_ok . m dnsc ) >= count 16 == kp 0 <= / nv nk 32
    ? dprep { = ok & ok ( lk_deltanet_prep kit . m convd . m betad . m alphad ( vec_at [GkBuf] . m ssm_dt L ) ( vec_at [GkBuf] . m ssm_a L ) . m dnsc nk nv dk dv count p ) } {}
    ? sinp { ( vec_push [i] . m pl_sin ( vec_len [GkLaunch] p ) ) } {}
    = ok & ok ( lk_deltanet kit . m convd . m betad . m alphad ( vec_at [GkBuf] . m ssm_dt L ) ( vec_at [GkBuf] . m ssm_a L )
    ( vec_at [GkBuf] . m rec_state L ) . m dnd nk nv dk dv count ( vec_at [GkBuf] . m rec_slots L ) kp . m spec_sin ? dprep . m dnsc ( gk_buf_none GK_F32 ) p )
    ? & & & ! ( __lm_g8_shape m vd_ count ) ( lk_x8_shape_ok kit . m warp vd_ count . m x8q ) == % dv 32 0 != 0 ( nurl_str_eq ( gk_backend kit ) `cuda` ) {
        = ok & ok ( lk_gnorm_x8 kit . m dnd . m zd ( vec_at [GkBuf] . m ssm_norm L ) . m dnn dv . m eps * count nv F . m x8q . m x8d p )
        ( __lm_x8_mark m . m dnn vd_ count p )
    } { = ok & ok ( lk_gnorm kit . m dnd . m zd ( vec_at [GkBuf] . m ssm_norm L ) . m dnn dv . m eps * count nv p ) }
    ? ( __lm_mv_res m ( vec_at [LmW] . m ssm_out L ) . m dnn ne vd_ count ok p ) { = ok & ok ( __lm_res_tmp m defer count p ) } {}
    ^ ok
}

// A glm-dsa layer's attention over the batch, into tmpd (the caller adds it
// to the residual). x̂ = the layer's input norm of x; per head the query and
// key are [nope | rope] before absorption, kvl = kv_lora, hd = kvl + rope.
//   q       q_b · RMSNorm(q_a · x̂)                    count × nh × (nope+rope)
//   absorb  qfull[pos, h] = [k_b[h] · q_nope | q_rope]  (rope rotated)
//   latent  [RMSNorm(c) | rotated k_rope] = kv_a · x̂ → the cache row
//   DSA     a full layer's indexer selects the keys each position attends
//           (seld); a shared layer attends the selection already there
//   attend  every head over the ONE latent cache (MQA, head_dim hd), its
//           first kvl outputs the head's latent value
//   out     attn_output · [v_b[h] · latent_h for every head]
// The rope / cache / attention / indexer launches go on the replay lists,
// each with what it moves by.
@ __lm_mla_mix inout LlmImpl m inout ( Vec GkLaunch ) p i L i count i pos0 i kvlen b causal → b {
    : GpuKit kit . m kit
    : i ne . m n_embd
    : i nh . m n_head
    : i hd . m head_dim
    : i kvl . m kv_lora
    : i rd . m rope_dim
    : i nope . m qk_nope
    : i qkh + nope rd
    : i vm . m v_mla
    : i nasn * count nh
    : i npos0 ? causal + pos0 1 kvlen
    : ~ b ok ( lk_rmsnorm kit . m xd ( vec_at [GkBuf] . m attn_norm L ) . m xnd ne . m eps count p )
    // the query: low rank, normed, then up to every head's [nope | rope]
    = ok & ok ( __lm_mv m ( vec_at [LmW] . m wq_a L ) 0 . m xnd 0 . m qad . m q_lora ne count p )
    = ok & ok ( lk_rmsnorm kit . m qad ( vec_at [GkBuf] . m q_a_norm L ) . m qrd . m q_lora . m eps count p )
    = ok & ok ( __lm_mv m ( vec_at [LmW] . m wq L ) 0 . m qrd 0 . m qd * nh qkh . m q_lora count p )
    // absorbed: each head's nope part through its k_b into the latent space,
    // its rope part beside it — qfull (qn2d) rows of hd per (position, head)
    = ok & ok ( lk_matvec_experts kit . ( vec_at [LmW] . m wk_b L ) w . m qd qkh . m qn2d hd . m headid kvl nope 1 nasn p )
    = ok & ok ( lk_copy2d kit . m qn2d kvl hd . m qd nope qkh rd nasn p )
    ( vec_push [i] . m pl_rope ( vec_len [GkLaunch] p ) )
    = ok & ok ( lk_rope kit . m qn2d nh hd kvl rd pos0 . m rope_base . m rope_style count p )
    // the key/value latent: [c | k_rope] = kv_a·x̂, c normed, k_rope rotated
    // — the cache row (kn2d), appended at pos0
    = ok & ok ( __lm_mv m ( vec_at [LmW] . m wkv_a L ) 0 . m xnd 0 . m kd hd ne count p )
    = ok & ok ( lk_rmsnorm_s kit . m kd hd ( vec_at [GkBuf] . m kv_a_norm L ) . m kn2d hd kvl . m eps count p )
    = ok & ok ( lk_copy2d kit . m kn2d kvl hd . m kd kvl hd rd count p )
    ( vec_push [i] . m pl_rope ( vec_len [GkLaunch] p ) )
    = ok & ok ( lk_rope kit . m kn2d 1 hd kvl rd pos0 . m rope_base . m rope_style count p )
    ( vec_push [i] . m pl_copy ( vec_len [GkLaunch] p ) )
    ( vec_push [i] . m pl_copyw hd )
    = ok & ok ( lk_copyat kit ( vec_at [GkBuf] . m kcache L ) . m kn2d * pos0 hd * count hd p )
    // the lightning indexer (a full layer): its own query from the q_a
    // latent and key from x̂, both rotated on their first rope dims, the key
    // LayerNormed and cached; weights per indexer head; then the selection
    : LmW wik ( vec_at [LmW] . m idx_k L )
    ? ( __lm_w_ok wik ) {
        : i nhi . m idx_nh
        : i dhi . m idx_hd
        : GkBuf ikc ( vec_at [GkBuf] . m idx_kcache L )
        = ok & ok ( __lm_mv m ( vec_at [LmW] . m idx_qb L ) 0 . m qrd 0 . m iqd * nhi dhi . m q_lora count p )
        ( vec_push [i] . m pl_rope ( vec_len [GkLaunch] p ) )
        = ok & ok ( lk_rope kit . m iqd nhi dhi 0 rd pos0 . m rope_base . m rope_style count p )
        = ok & ok ( __lm_mv m wik 0 . m xnd 0 . m ikd dhi ne count p )
        = ok & ok ( lk_layernorm kit . m ikd ( vec_at [GkBuf] . m idx_kn_w L ) ( vec_at [GkBuf] . m idx_kn_b L ) . m ikn dhi . m idx_eps count p )
        ( vec_push [i] . m pl_rope ( vec_len [GkLaunch] p ) )
        = ok & ok ( lk_rope kit . m ikn 1 dhi 0 rd pos0 . m rope_base . m rope_style count p )
        ( vec_push [i] . m pl_copy ( vec_len [GkLaunch] p ) )
        ( vec_push [i] . m pl_copyw dhi )
        = ok & ok ( lk_copyat kit ikc . m ikn * pos0 dhi * count dhi p )
        = ok & ok ( __lm_mv m ( vec_at [LmW] . m idx_proj L ) 0 . m xnd 0 . m iwd nhi ne count p )
        : f isc / 1.0 ( sqrt # f * dhi nhi )
        ( vec_push [i] . m pl_npos ( vec_len [GkLaunch] p ) )
        = ok & ok ( lk_dsa_score kit . m iqd ikc . m iwd . m iscd nhi dhi isc npos0 count . m n_ctx . m idx_topk p )
        ( vec_push [i] . m pl_npos ( vec_len [GkLaunch] p ) )
        = ok & ok ( lk_dsa_select kit . m warp . m iscd . m seld npos0 count . m n_ctx . m idx_topk p )
    } {}
    ( vec_push [i] . m pl_attn ( vec_len [GkLaunch] p ) )
    = ok & ok ( lk_attn kit . m warp . m qn2d ( vec_at [GkBuf] . m kcache L ) ( vec_at [GkBuf] . m kcache L ) . m aod . m scored . m seld 1
    nh 1 hd npos0 count . m n_ctx . m attn_scale 0 ? causal 1 0 p )
    // each head's latent output (the first kvl of its hd) up through its v_b
    // (into qd, free again), then attn_output
    = ok & ok ( lk_matvec_experts kit . ( vec_at [LmW] . m wv_b L ) w . m aod hd . m qd vm . m headid vm kvl 1 nasn p )
    = ok & ok ( __lm_mv m ( vec_at [LmW] . m wo L ) 0 . m qd 0 . m tmpd ne * nh vm count p )
    ^ ok
}

// The MTP block over `count` rows at MTP positions pos0..: xd holds the
// embeddings of the tokens that follow, mtp_hin the h rows —
//   x = eh_proj · [enorm(e) | hnorm(h)], one full-attention layer (its own
//   KV cache), shared_head_norm of the last row → mtp_hout (the next
//   draft's h), the output projection and argmax (mode 13 downloads it).
// The token ids a cut draft head covers (llm_mtp_draft with `cut`): the
// first 151936 — the original Qwen vocabulary; Qwen3.5's 96k additions are
// mostly other scripts and languages — or NURLLAMA_DRAFT_VOCAB (0: none).
@ __lm_draft_cut i nv → i {
    ?? ( env_get `NURLLAMA_DRAFT_VOCAB` ) {
        T v → { ?? ( string_to_int v ) { T n → { ^ ? & > n 0 < n nv n nv } F _ → {} } }
        F → {}
    }
    ^ ? > nv 151936 151936 nv
}

@ llm_draft_cut Llm h → i { ^ ( __lm_draft_cut ( llm_n_vocab h ) ) }

@ __lm_mtp_emit inout LlmImpl m inout ( Vec GkLaunch ) p i count i pos0 b cut inout b keep → b {
    : i ne . m n_embd
    : i L . m mtp_L
    ( vec_clear [i] . m pl_rope )
    ( vec_clear [i] . m pl_copy )
    ( vec_clear [i] . m pl_copyw )
    ( vec_clear [i] . m pl_attn )
    ( vec_clear [i] . m pl_npos )
    ( vec_clear [i] . m pl_sin )
    ( __lm_cut_reset m )
    // (split: the block is the output device's; the token rows go there)
    : b sok ( __lm_seg_enter m p . m out_dev count )
    : GpuKit kit . m kit
    : ~ b ok & sok ( lk_rmsnorm_s kit . m xd ne . m mtp_enorm . m mtp_hcat * 2 ne ne . m eps count p )
    = ok & ok ( lk_rmsnorm_s kit . m mtp_hin ne . m mtp_hnorm ( gk_buf_view . m mtp_hcat ne * - * 2 count 1 ne ) * 2 ne ne . m eps count p )
    = ok & ok ( __lm_mv m . m mtp_eh 0 . m mtp_hcat 0 . m xd ne * 2 ne count p )
    = ok & ok ( __lm_q35_mix m p L count pos0 0 T F )
    // (qwen35moe's block: its MoE, as a main layer's)
    ? ( __lm_is_moe m L ) { = ok & ok ( __lm_q35_moe m p L count keep ) } {
        = ok & ok ( __lm_norm m . m xd ( vec_at [GkBuf] . m ffn_norm L ) . m xnd ne count p )
        = ok & ok ( __lm_mv m ( vec_at [LmW] . m w_gate L ) 0 . m xnd 0 . m gd . m n_ff ne count p )
        = ok & ok ( __lm_upglu m ( vec_at [LmW] . m w_up L ) . m xnd . m gd . m ud . m n_ff ne count ( vec_at [LmW] . m w_down L ) p )
        ? ( __lm_mv_res m ( vec_at [LmW] . m w_down L ) . m gd ne . m n_ff count ok p ) { = ok & ok ( __lm_res_tmp m F count p ) } {}
    }
    = ok & ok ( lk_rmsnorm kit ( gk_buf_view . m xd * - count 1 ne ne ) . m mtp_shn . m mtp_hout ne . m eps 1 p )
    // (cut: the head over the first __lm_draft_cut token ids only — a draft
    // need not be the block's argmax, only likely; 40 % of the 248k-row
    // head less to read)
    : i dv ? cut ( __lm_draft_cut . m n_vocab ) . m n_vocab
    = ok & ok ( __lm_mv m . m w_output 0 . m mtp_hout 0 . m logitsd dv ne 1 p )
    = ok & ok ( lk_argmax_conf kit . m warp . m logitsd . m amid_d . m amprob_d dv 1 p )
    ( __lm_dev_use m 0 )
    ^ ok
}

// qwen4exp's MTP block over `count` rows at MTP positions pos0..: the
// token rows (embin) are the embeddings of the tokens that follow,
// mtp_hin the main model's streams (xw a row) —
//   streams = eh_proj · [enorm(e) | hnorm_s(h_s)] a stream each, then the
//   block as a QSA layer (stream mixers, attention with its indexer and
//   own KV cache, MoE); the last row's streams → mtp_hout (the next
//   draft's h), and through the block's output mixer the output
//   projection and argmax (mode 13 downloads it).
@ __lm_q4_mtp_emit inout LlmImpl m inout ( Vec GkLaunch ) p i count i pos0 b cut inout b keep → b {
    : i ne . m n_embd
    : i hc . m hc
    : i hw . m xw
    : i L . m mtp_L
    ( vec_clear [i] . m pl_rope )
    ( vec_clear [i] . m pl_copy )
    ( vec_clear [i] . m pl_copyw )
    ( vec_clear [i] . m pl_attn )
    ( vec_clear [i] . m pl_npos )
    ( vec_clear [i] . m pl_sin )
    ( __lm_cut_reset m )
    : b sok ( __lm_seg_enter m p . m out_dev count )
    : GpuKit kit . m kit
    : GkBuf emb . . m q4s embin
    : i cw * * hc 2 ne
    : i cn * count cw
    : ~ b ok sok
    : ~ i s 0
    ~ < s hc {
        : i co * * s 2 ne
        = ok & ok ( lk_rmsnorm_s kit emb ne . m mtp_enorm ( gk_buf_view . m mtp_hcat co - cn co ) cw ne . m eps count p )
        = ok & ok ( lk_rmsnorm_s kit ( gk_buf_view . m mtp_hin * s ne - * count hw * s ne ) hw ( gk_buf_view . m mtp_hnorm * s ne ne ) ( gk_buf_view . m mtp_hcat + co ne - cn + co ne ) cw ne . m eps count p )
        = s + s 1
    }
    = ok & ok ( __lm_mv m . m mtp_eh 0 . m mtp_hcat 0 . m xd ne * 2 ne * count hc p )
    = ok & ok ( __lm_q4_block m p L count pos0 0 T keep )
    = ok & ok ( lk_copyat kit . m mtp_hout ( gk_buf_view . m xd * - count 1 hw hw ) 0 hw p )
    = ok & ok ( __lm_hc_mix m p . m mtp_hcn . m mtp_hcd . m mtp_hcu F count )
    // (cut: the head over the first __lm_draft_cut token ids only)
    : i dv ? cut ( __lm_draft_cut . m n_vocab ) . m n_vocab
    = ok & ok ( __lm_mv m . m w_output 0 . m xnd * - count 1 ne . m logitsd dv ne 1 p )
    = ok & ok ( lk_argmax_conf kit . m warp . m logitsd . m amid_d . m amprob_d dv 1 p )
    ( __lm_dev_use m 0 )
    ^ ok
}

// nemochonk's MTP block over `count` rows at MTP positions pos0..: the
// token rows (embin) are the embeddings of the tokens that follow, mtp_hin
// the main model's output-normed rows —
//   x = eh_proj · [enorm(e) | hnorm(h)]
//   y = x + attention(attn_norm(x))            its own KV cache and indexer keys
//   z = y + shared(ffn_norm(y)) + routed(…)    the routed experts read
//       ffn_pre_exp_norm(x), as a main layer's read what is before its mixer
//       (a block without that norm: what the shared expert reads)
// one residual row a position, no streams; shared_head_norm of the last
// row → mtp_hout (the next draft's h), the output projection and argmax
// (mode 13 downloads it).
@ __lm_nc_mtp_emit inout LlmImpl m inout ( Vec GkLaunch ) p i count i pos0 b cut inout b keep → b {
    : i ne . m n_embd
    : i L . m mtp_L
    ( vec_clear [i] . m pl_rope )
    ( vec_clear [i] . m pl_copy )
    ( vec_clear [i] . m pl_copyw )
    ( vec_clear [i] . m pl_attn )
    ( vec_clear [i] . m pl_npos )
    ( vec_clear [i] . m pl_sin )
    ( __lm_cut_reset m )
    : b sok ( __lm_seg_enter m p . m out_dev count )
    : GpuKit kit . m kit
    : ~ b ok & sok ( lk_rmsnorm_s kit . . m q4s embin ne . m mtp_enorm . m mtp_hcat * 2 ne ne . m eps count p )
    = ok & ok ( lk_rmsnorm_s kit . m mtp_hin ne . m mtp_hnorm ( gk_buf_view . m mtp_hcat ne * - * 2 count 1 ne ) * 2 ne ne . m eps count p )
    = ok & ok ( __lm_mv m . m mtp_eh 0 . m mtp_hcat 0 . m xd ne * 2 ne count p )
    : b pre ( gk_buf_ok ( vec_at [GkBuf] . m moe_pre_norm L ) )
    ? pre {
        = ok & ok ( lk_rmsnorm kit . m xd ( vec_at [GkBuf] . m moe_pre_norm L ) . m xnd ne . m eps count p )
        = ok & ok ( __lm_nc_experts m p L count keep )
    } {}
    = ok & ok ( lk_rmsnorm kit . m xd ( vec_at [GkBuf] . m attn_norm L ) . m xnd ne . m eps count p )
    = ok & ok ( __lm_nc_attn m p L count pos0 )
    = ok & ok ( lk_addv kit . m xd . m tmpd * ne count p )
    = ok & ok ( lk_rmsnorm kit . m xd ( vec_at [GkBuf] . m ffn_norm L ) . m xnd ne . m eps count p )
    ? pre {} { = ok & ok ( __lm_nc_experts m p L count keep ) }
    = ok & ok ( __lm_nc_ffn m p ( vec_at [LmW] . m up_shexp L ) ( vec_at [LmW] . m down_shexp L ) . m shexp_ff count )
    = ok & ok ( lk_addv kit . m tmpd . m nco * ne count p )
    = ok & ok ( lk_addv kit . m xd . m tmpd * ne count p )
    = ok & ok ( lk_rmsnorm kit ( gk_buf_view . m xd * - count 1 ne ne ) . m mtp_shn . m mtp_hout ne . m eps 1 p )
    // (cut: the head over the first __lm_draft_cut token ids only)
    : i dv ? cut ( __lm_draft_cut . m n_vocab ) . m n_vocab
    = ok & ok ( __lm_mv m . m w_output 0 . m mtp_hout 0 . m logitsd dv ne 1 p )
    = ok & ok ( lk_argmax_conf kit . m warp . m logitsd . m amid_d . m amprob_d dv 1 p )
    ( __lm_dev_use m 0 )
    ^ ok
}

// ── qwen4exp: a layer's launches ─────────────────────────────────────

// A hyper-connection mixer over the streams in xd: the block's input into
// xnd, and (inj) the streams' injection weights into hcinj.
@ __lm_hc_mix inout LlmImpl m inout ( Vec GkLaunch ) p GkBuf wn LmW wdi LmW wup b inj i count → b {
    : GpuKit kit . m kit
    : i ne . m n_embd
    : i hc . m hc
    : i lr . m hc_lr
    : i hw . m xw
    : i ni ? inj hc 0
    : LmQ4S q . m q4s
    // (quantised by the kernel that writes them: a stream's rows whole blocks
    // of 32, an injection's values no more than the product's beside them)
    : i q1 ? == 0 % ne 32 ( __lm_xq_kind m hw count ) 0
    : i q2 ? > ni lr 0 ( __lm_xq_kind m lr count )
    : i q3 ? == . . . m xc flow part 3 0 ( __lm_xq_kind m ne count )
    : ~ b ok ? | == q1 0 < ne 1024 ( lk_rmsnorm_g kit . m xd wn . q hcn ne hc . m eps * count hc p )
    ( lk_rmsnorm_g_x8 kit . m xd wn . q hcn ne hc . m eps * count hc ( __lm_xq_q m q1 ) ( __lm_xq_d m q1 ) ( __lm_xq_s m q1 ) p )
    ? >= ne 1024 { ( __lm_xq_mark m q1 . q hcn hw count p ) } {}
    = ok & ok ( __lm_mv m wdi 0 . q hcn 0 . q hcli + lr ni hw count p )
    = ok & ok ? == q2 0 ( lk_hc_act kit . q hcli . q hclo . q hcinj lr ni hc count p )
    ( lk_hc_act_x8 kit . q hcli . q hclo . q hcinj lr ni hc count ( __lm_xq_q m q2 ) ( __lm_xq_d m q2 ) ( __lm_xq_s m q2 ) p )
    ( __lm_xq_mark m q2 . q hclo lr count p )
    = ok & ok ( __lm_mv m wup 0 . q hclo 0 . q hcg hw lr count p )
    // (what a window's router reads alone is not quantised: XcFlow.part)
    = ok & ok ? == q3 0 ( lk_hc_pre kit . q hcn . q hcg . m xnd ne hc count p )
    ( lk_hc_pre_x8 kit . q hcn . q hcg . m xnd ne hc count ( __lm_xq_q m q3 ) ( __lm_xq_d m q3 ) ( __lm_xq_s m q3 ) p )
    ( __lm_xq_mark m q3 . m xnd ne count p )
    ^ ok
}

// Do the PLE rows of an evaluation of `count` positions come while it runs?
@ __lm_ple_late LlmImpl m i count → b {
    ^ & & & ( gk_buf_ok . . m ple_step buf ) <= count + LM_MTP_MAX 1 == . m lm_L0 0 < . m lm_L1 0
}

// Such an evaluation begins: its rows are those of the sequence's positions
// pos0 …
@ __lm_ple_step inout LlmImpl m i pos0 i count → b {
    ? < ( vec_len [i] . m seq_tok ) + pos0 count { ^ F } {}
    ( ple_asker_want . m ple_ak ( ple_row_ids . m ple . m seq_tok pos0 count ) )
    ^ . . m ple_ak on
}

// The next evaluation will most likely be of `toks` at position `at`: their
// rows are asked for. (Wrong, it costs the reads.)
@ __lm_ple_soon inout LlmImpl m ( Vec i ) toks i at → v {
    ? & & ( gk_buf_ok . . m ple_step buf ) >= at 0 >= ( vec_len [i] . m seq_tok ) at {} { ^ }
    : i lo ? > at . . m ple ng - at . . m ple ng 0
    : ( Vec i ) tk ( vec_new [i] )
    ( vec_extend_range [i] tk . m seq_tok lo - at lo )
    ( vec_extend [i] tk toks )
    ( ple_asker_want . m ple_ak ( ple_row_ids . m ple tk - at lo ( vec_len [i] toks ) ) )
}

// The bytes of a row of the table.
@ __lm_ple_rb LlmImpl m → i { ^ ( __lm_row_bytes . ( __lm_tensor . m gg . m ple_tab ) gtype . m ple_hd ) }

// The launches that read them come next: into the memory they read.
@ __lm_ple_pick inout LlmImpl m → b {
    : ~ ( Vec u ) raw ?? ( ple_asker_get . m ple_ak ) { T x → x F → ( vec_new [u] ) }
    ~ != % ( vec_len [u] raw ) 8 0 { ( vec_push [u] raw 0 ) }
    : i n ( vec_len [u] raw )
    ? | == n 0 > n ( gpu_pinned_bytes . . m ple_step mem ) { ^ F } {}
    : ( Slice u ) sl ( slice_from_vec [u] raw )
    : ~ i at 0
    ~ < at n { ( gpu_pinned_put_i64 . . m ple_step mem at ( slice_u64_le sl at ) ) = at + at 8 }
    ^ T
}

@ __lm_ple_step_none → PleStep { ^ @ PleStep { ( gpu_pinned_none ) ( gk_buf_none GK_F32 ) 0 } }

// PLE: the gathered n-gram rows (ple_emb, uploaded for this call) gate a
// value into every stream, and the dilated conv adds its local context.
@ __lm_q4_ple inout LlmImpl m inout ( Vec GkLaunch ) p i count → b {
    : GpuKit kit . m kit
    : i ne . m n_embd
    : i hc . m hc
    : i hw . m xw
    : i pw * ( ple_heads . m ple ) . m ple_hd
    : LmQ4S q . m q4s
    : ~ b ok ( __lm_mv m . m ple_key 0 . m ple_emb 0 . q pkd hw pw count p )
    = ok & ok ( __lm_mv m . m ple_val 0 . m ple_emb 0 . q pvd ne pw count p )
    = ok & ok ( lk_rmsnorm_g kit . q pkd . m ple_nk . q pkn ne hc . m eps * count hc p )
    = ok & ok ( lk_rmsnorm_g kit . m xd . m ple_nq . q pqn ne hc . m eps * count hc p )
    = ok & ok ( lk_ple_gate kit . q pkn . q pqn . q pvd . q pgv ne hc count p )
    = ok & ok ( lk_rmsnorm_g kit . q pgv . m ple_nc . q pgn ne hc . m eps * count hc p )
    // (a verification keeps the history after each of its positions, as
    // the DeltaNet layers keep their states, and a pending rollback
    // starts from one: spec_keep, spec_sin)
    : i kp ? . m spec_keep 1 0
    ? <= count + LM_MTP_MAX 1 { ( vec_push [i] . m pl_sin ( vec_len [GkLaunch] p ) ) } {}
    = ok & ok ( lk_ple_conv kit . q pgn . q pgv . m ple_cw . m ple_st . m xd hw . m ple_ck . . m ple ng count . m ple_slots kp . m spec_sin p )
    ^ ok
}

// A QSA layer's token mixer over xnd, into tmpd: the gated attention of a
// qwen35 full layer, attending — once a position is past its budget — only
// the keys the indexer picks (q4sp: this evaluation's plan has such a
// position). The indexer keeps every position's raw key and every complete
// block's pooled key whatever the regime, so a later position can pick.
// M-RoPE's section k (0 without sections).
@ __lm_sec LlmImpl m i k → i { ^ ?? ( vec_get [i] . m msec k ) { T v → v F → 0 } }

// The rotary turn of a qwen35 / qwen4exp attention's heads: by every row's
// three positions (rtab) when the model has M-RoPE's sections, by the row
// index otherwise.
@ __lm_rope_m inout LlmImpl m GpuKit kit GkBuf x i nh i hd i count i pos0 inout ( Vec GkLaunch ) p → b {
    ? ( gk_buf_ok . m rtab ) {
        ^ ( lk_rope_mt kit x nh hd . m rope_dim pos0 . m rope_base . m rtab ( __lm_sec m 0 ) ( __lm_sec m 1 ) ( __lm_sec m 2 ) count p )
    } {}
    ^ ( lk_rope kit x nh hd 0 . m rope_dim pos0 . m rope_base . m rope_style count p )
}

@ __lm_q4_attn inout LlmImpl m inout ( Vec GkLaunch ) p i L i count i pos0 i kvlen b causal → b {
    : GpuKit kit . m kit
    : i ne . m n_embd
    : i hd . m head_dim
    : i nh . m n_head
    : i nkv . m n_kv
    : i kvdim * nkv hd
    : i qd_ . m q_dim
    : ~ b ok ( __lm_mv m ( vec_at [LmW] . m wq L ) 0 . m xnd 0 . m qgd * 2 qd_ ne count p )
    = ok & ok ( __lm_mv m ( vec_at [LmW] . m wk L ) 0 . m xnd 0 . m kd kvdim ne count p )
    = ok & ok ( __lm_mv m ( vec_at [LmW] . m wv L ) 0 . m xnd 0 . m vd kvdim ne count p )
    = ok & ok ( lk_qgate_split kit . m qgd . m qd . m gated nh hd count p )
    = ok & ok ( lk_rmsnorm kit . m qd ( vec_at [GkBuf] . m q_norm L ) . m qn2d hd . m eps * nh count p )
    = ok & ok ( lk_rmsnorm kit . m kd ( vec_at [GkBuf] . m k_norm L ) . m kn2d hd . m eps * nkv count p )
    ( vec_push [i] . m pl_rope ( vec_len [GkLaunch] p ) )
    = ok & ok ( __lm_rope_m m kit . m qn2d nh hd count pos0 p )
    ( vec_push [i] . m pl_rope ( vec_len [GkLaunch] p ) )
    = ok & ok ( __lm_rope_m m kit . m kn2d nkv hd count pos0 p )
    ( vec_push [i] . m pl_copy ( vec_len [GkLaunch] p ) )
    ( vec_push [i] . m pl_copyw kvdim )
    = ok & ok ( __lm_kv_put m ( vec_at [GkBuf] . m kcache L ) . m kn2d * pos0 kvdim * count kvdim kvdim p )
    ( vec_push [i] . m pl_copy ( vec_len [GkLaunch] p ) )
    ( vec_push [i] . m pl_copyw kvdim )
    = ok & ok ( __lm_kv_put m ( vec_at [GkBuf] . m vcache L ) . m vd * pos0 kvdim * count kvdim kvdim p )
    : b qsa ( __lm_w_ok ( vec_at [LmW] . m qidx_q L ) )
    : i dhi . m idx_hd
    : i nhi . m idx_nh
    : i kp . m qkp
    ? qsa {
        // the indexer's keys: the blocks this batch completes pooled, and its
        // last raw ones kept for the block it leaves unfinished
        = ok & ok ( __lm_mv m ( vec_at [LmW] . m qidx_k L ) 0 . m xnd 0 . m ikd dhi ne count p )
        ( vec_push [i] . m pl_rope ( vec_len [GkLaunch] p ) )
        = ok & ok ( lk_qsa_pool kit ( vec_at [GkBuf] . m qraw L ) . m ikd ( vec_at [GkBuf] . m qidx_kn L ) ( vec_at [GkBuf] . m qpool L )
        dhi kp . m rope_dim . m rope_base . m eps pos0 . m rtab ( __lm_sec m 0 ) ( __lm_sec m 1 ) ( __lm_sec m 2 ) count p )
        ( vec_push [i] . m pl_rope ( vec_len [GkLaunch] p ) )
        = ok & ok ( lk_qsa_keep kit ( vec_at [GkBuf] . m qraw L ) . m ikd dhi kp pos0 count p )
    } {}
    ? & qsa . m q4sp {
        // past the budget: the indexer's queries score the pooled blocks,
        // and each position's keys are its best blocks and its tail
        : LmQ4S q . m q4s
        : i topkb / . m idx_topk kp
        : i maxblk ( __lm_qsa_blocks m )
        : i lmax + . m idx_topk kp
        = ok & ok ( __lm_mv m ( vec_at [LmW] . m qidx_q L ) 0 . m xnd 0 . m iqd * nhi dhi ne count p )
        = ok & ok ( lk_rmsnorm kit . m iqd ( vec_at [GkBuf] . m qidx_qn L ) . q iqn dhi . m eps * nhi count p )
        ( vec_push [i] . m pl_rope ( vec_len [GkLaunch] p ) )
        = ok & ok ( __lm_rope_m m kit . q iqn nhi dhi count pos0 p )
        : i rows ( __lm_score_rows_now m maxblk )
        : ~ i b0 0
        ~ < b0 count {
            : i nb ? < - count b0 rows - count b0 rows
            ( vec_push [i] . m pl_rope ( vec_len [GkLaunch] p ) )
            = ok & ok ( lk_qsa_score_w kit . q iqn ( gk_buf_none GK_F32 ) ( vec_at [GkBuf] . m qpool L ) . q qisc nhi dhi kp topkb pos0 b0 nb maxblk p )
            : i j0 ( vec_len [GkLaunch] p )
            = ok & ok ( lk_qsa_select_b kit . q qisc . q qscr . q qidx . m seld ? . m kv16 0 1 kp topkb lmax pos0 b0 nb maxblk . m n_ctx p )
            ( __lm_rope_from m p j0 )
            = b0 + b0 nb
        }
        ( vec_push [i] . m pl_attn ( vec_len [GkLaunch] p ) )
        ? . m kv16 {
            = ok & ok ( lk_fattn_sel kit . m kvt . m qn2d ( vec_at [GkBuf] . m kcache L ) ( vec_at [GkBuf] . m vcache L ) . m aod . m fpart nh nkv hd + pos0 1 count . m attn_scale . q qidx lmax p )
        } {
            = ok & ok ( lk_attn kit . m warp . m qn2d ( vec_at [GkBuf] . m kcache L ) ( vec_at [GkBuf] . m vcache L ) . m aod . m scored . m seld 1 nh nkv hd + pos0 1 count . m n_ctx . m attn_scale 0 1 p )
        }
    } {
        ( vec_push [i] . m pl_attn ( vec_len [GkLaunch] p ) )
        = ok & ok ( __lm_attend m . m qn2d ( vec_at [GkBuf] . m kcache L ) ( vec_at [GkBuf] . m vcache L ) nh nkv hd ? causal + pos0 1 kvlen count 0 ? causal 1 0 p )
    }
    ? == ( __lm_xq_kind m qd_ count ) 1 {
        = ok & ok ( lk_sigmul_x8 kit . m aod . m gated * qd_ count . m x8q . m x8d p )
        ( __lm_x8_mark m . m aod qd_ count p )
    } { = ok & ok ( lk_sigmul kit . m aod . m gated * qd_ count p ) }
    ^ & ok ( __lm_mv m ( vec_at [LmW] . m wo L ) 0 . m aod 0 . m tmpd ne qd_ count p )
}

// The plan's launches from `j0` on all take the position (`pos0`): a plan that
// is kept and run again at another one gives it to each (pl_rope).
@ __lm_rope_from inout LlmImpl m ( Vec GkLaunch ) p i j0 → v {
    : ~ i j j0
    ~ < j ( vec_len [GkLaunch] p ) { ( vec_push [i] . m pl_rope j ) = j + j 1 }
}

// A Gated DeltaNet layer's token mixer over xnd, into tmpd (qwen35's, with
// the sigmoid output gate).
@ __lm_q4_gdn inout LlmImpl m inout ( Vec GkLaunch ) p i L i count → b {
    : GpuKit kit . m kit
    : i ne . m n_embd
    : i nk . m ssm_nk
    : i nv . m ssm_nv
    : i dk . m ssm_dk
    : i dv . m ssm_dv
    : i vd_ * nv dv
    : i cdim + * * 2 nk dk vd_
    : ~ b ok ( __lm_mv m ( vec_at [LmW] . m ssm_qkv L ) 0 . m xnd 0 . m qkvd cdim ne count p )
    = ok & ok ( __lm_mv m ( vec_at [LmW] . m ssm_z L ) 0 . m xnd 0 . m zd vd_ ne count p )
    ? ( __lm_mv2_ok m ( vec_at [LmW] . m ssm_beta L ) ( vec_at [LmW] . m ssm_alpha L ) nv ne count ) {
        = ok & ok ( __lm_mv2 m ( vec_at [LmW] . m ssm_beta L ) ( vec_at [LmW] . m ssm_alpha L ) . m xnd . m betad . m alphad nv ne count p )
    } {
        = ok & ok ( __lm_mv m ( vec_at [LmW] . m ssm_beta L ) 0 . m xnd 0 . m betad nv ne count p )
        = ok & ok ( __lm_mv m ( vec_at [LmW] . m ssm_alpha L ) 0 . m xnd 0 . m alphad nv ne count p )
    }
    : i kp ? . m spec_keep 1 0
    : b sinp <= count + LM_MTP_MAX 1
    ? sinp { ( vec_push [i] . m pl_sin ( vec_len [GkLaunch] p ) ) } {}
    = ok & ok ( lk_ssm_conv kit . m qkvd ( vec_at [GkBuf] . m ssm_conv L ) ( vec_at [GkBuf] . m conv_state L ) . m convd cdim . m ssm_kconv count ( vec_at [GkBuf] . m conv_slots L ) kp . m spec_sin p )
    : b dprep & & & & & . m warp == dk 128 ( gk_buf_ok . m dnsc ) >= count 16 == kp 0 <= / nv nk 32
    ? dprep { = ok & ok ( lk_deltanet_prep kit . m convd . m betad . m alphad ( vec_at [GkBuf] . m ssm_dt L ) ( vec_at [GkBuf] . m ssm_a L ) . m dnsc nk nv dk dv count p ) } {}
    ? sinp { ( vec_push [i] . m pl_sin ( vec_len [GkLaunch] p ) ) } {}
    = ok & ok ( lk_deltanet kit . m convd . m betad . m alphad ( vec_at [GkBuf] . m ssm_dt L ) ( vec_at [GkBuf] . m ssm_a L )
    ( vec_at [GkBuf] . m rec_state L ) . m dnd nk nv dk dv count ( vec_at [GkBuf] . m rec_slots L ) kp . m spec_sin ? dprep . m dnsc ( gk_buf_none GK_F32 ) p )
    ? & == ( __lm_xq_kind m vd_ count ) 1 == % dv 32 0 {
        = ok & ok ( lk_gnorm_x8 kit . m dnd . m zd ( vec_at [GkBuf] . m ssm_norm L ) . m dnn dv . m eps * count nv T . m x8q . m x8d p )
        ( __lm_x8_mark m . m dnn vd_ count p )
    } { = ok & ok ( lk_gnorm_sig kit . m dnd . m zd ( vec_at [GkBuf] . m ssm_norm L ) . m dnn dv . m eps * count nv p ) }
    ^ & ok ( __lm_mv m ( vec_at [LmW] . m ssm_out L ) 0 . m dnn 0 . m tmpd ne vd_ count p )
}

// The MoE block over xnd, into tmpd: the shared expert through its sigmoid
// gate, and the routed experts' weighted outputs added onto it.
@ __lm_q4_moe inout LlmImpl m inout ( Vec GkLaunch ) p i L i count inout b keep → b {
    : ~ b ok ( __lm_q4_shexp m p L count )
    ? . . . m xc flow on { ^ & ok ( __lm_flow_run m p count ( mem_dup . m tmpd ) ) } {}
    = ok & ok ( __lm_mv m ( vec_at [LmW] . m gate_inp L ) 0 . m xnd 0 . m rlogitsd . m n_expert . m n_embd count p )
    ^ & ok ( __lm_moe_routed m p L count ( mem_dup . m tmpd ) keep )
}

// … its shared expert.
@ __lm_q4_shexp inout LlmImpl m inout ( Vec GkLaunch ) p i L i count → b {
    : GpuKit kit . m kit
    : i ne . m n_embd
    : i shf . m shexp_ff
    : LmQ4S q . m q4s
    : ~ b ok ( __lm_mv m ( vec_at [LmW] . m gate_shexp L ) 0 . m xnd 0 . m gd shf ne count p )
    = ok & ok ( __lm_mv m ( vec_at [LmW] . m up_shexp L ) 0 . m xnd 0 . m ud shf ne count p )
    // (a chunk's: lk_silumul_x8 rounds its scales otherwise than lk_quant_g8)
    = ok & ok ? == ( __lm_xq_kind m shf count ) 1 ( __lm_silumul m . m gd . m ud shf count ( vec_at [LmW] . m down_shexp L ) p ) ( lk_silumul kit . m gd . m ud * shf count p )
    = ok & ok ( __lm_mv m ( vec_at [LmW] . m down_shexp L ) 0 . m gd 0 . m tmpd ne shf count p )
    = ok & ok ( __lm_mv m ( vec_at [LmW] . m shexp_gi L ) 0 . m xnd 0 . q sgd 1 ne count p )
    ^ & ok ( lk_rowsig kit . m tmpd . q sgd ne count p )
}

// A qwen4exp layer: PLE (on its layer), the token mixer and the MoE block,
// each between its stream mixer and the injection back into the streams. In a
// layer-major prefill the two are run apart (XcFlow.part): the MoE's input
// and its injection weights wait in the flow's memory, where xnd and hcinj are
// views of then (__lm_lm_chunks).
@ __lm_q4_block inout LlmImpl m inout ( Vec GkLaunch ) p i L i count i pos0 i kvlen b causal inout b keep → b {
    : GpuKit kit . m kit
    : i ne . m n_embd
    : i hc . m hc
    : i part . . . m xc flow part
    : ~ b ok T
    ? == part 4 {
        = ok ( __lm_q4_moe m p L count keep )
        ^ & ok ( lk_hc_post kit . m xd . m tmpd . . m q4s hcinj ne hc count p )
    } {}
    ? == L . m ple_L {
        ? ( __lm_ple_late m count ) {
            ( __lm_hcut m p L count XC_PLE )
            : i nr * count ( ple_heads . m ple )
            = ok ( lk_embd_dequant kit . . m ple_step buf . ( __lm_tensor . m gg . m ple_tab ) gtype ( __lm_ple_rb m ) . m ple_hd nr . m ple_emb p )
        } {}
        = ok & ok ( __lm_q4_ple m p count )
    } {}
    = ok & ok ( __lm_hc_mix m p ( vec_at [GkBuf] . m hca_norm L ) ( vec_at [LmW] . m hca_di L ) ( vec_at [LmW] . m hca_up L ) T count )
    ? ! ( __lm_lin m L ) {
        = ok & ok ( __lm_q4_attn m p L count pos0 kvlen causal )
    } { = ok & ok ( __lm_q4_gdn m p L count ) }
    = ok & ok ( lk_hc_post kit . m xd . m tmpd . . m q4s hcinj ne hc count p )
    = ok & ok ( __lm_hc_mix m p ( vec_at [GkBuf] . m hcf_norm L ) ( vec_at [LmW] . m hcf_di L ) ( vec_at [LmW] . m hcf_up L ) T count )
    ? == part 3 { ^ & ok ( __lm_flow_picks m p L count ) } {}
    = ok & ok ( __lm_q4_moe m p L count keep )
    ^ & ok ( lk_hc_post kit . m xd . m tmpd . . m q4s hcinj ne hc count p )
}

// ── nemochonk: a layer's launches ────────────────────────────────────

// The parts of a layer's stream weights (LmNc.hcw).
: i NC_READ_A 0  // reading for the mixer
: i NC_WRITE_A 1  // its output's weights
: i NC_MIX_A 2  // the streams' mixing after it
: i NC_READ_F 3  // the same for the FFN
: i NC_WRITE_F 4
: i NC_MIX_F 5
: i NC_READ_M 6  // reading for the routed experts

// Where in a layer's stream weights (LmNc.hcw) each part starts.
@ __lm_nc_at LlmImpl m i part → i {
    : i hc . m hc
    : i mix * hc hc
    ^ ? == part NC_READ_A 0 ? == part NC_WRITE_A hc ? == part NC_MIX_A * 2 hc
    ? == part NC_READ_F + * 2 hc mix ? == part NC_WRITE_F + * 3 hc mix ? == part NC_MIX_F + * 4 hc mix + * 4 hc * 2 mix
}

// The recurrent mixer over xnd, into tmpd: [q | k | v] through the causal
// conv, the delta rules over the layer's state, their output gated and normed a
// key head's worth at a time, and out (`gate`: __lm_mv_out's).
@ __lm_nc_gdp inout LlmImpl m inout ( Vec GkLaunch ) p i L i count GkBuf gate → b {
    : GpuKit kit . m kit
    : i ne . m n_embd
    : i nh . m ssm_nv
    : i dk . m ssm_dk
    : i dv . m ssm_dv
    : i vd_ * nh dv
    : i cdim ( __lm_ssm_cdim m )
    : i r . . m nc r
    : ~ b ok ( __lm_mv m ( vec_at [LmW] . m ssm_qkv L ) 0 . m xnd 0 . m qkvd cdim ne count p )
    = ok & ok ( __lm_mv m ( vec_at [LmW] . m ssm_z L ) 0 . m xnd 0 . m zd vd_ ne count p )
    // (dory2: both in one weight, the decay's rows behind the gates')
    : b joined ! ( __lm_w_ok ( vec_at [LmW] . m ssm_alpha L ) )
    : i ab ? joined * nh + r 1 0
    = ok & ok ( __lm_mv m ( vec_at [LmW] . m ssm_beta L ) 0 . m xnd 0 . m betad ? joined ab * nh r ne count p )
    ? joined {} { = ok & ok ( __lm_mv m ( vec_at [LmW] . m ssm_alpha L ) 0 . m xnd 0 . m alphad nh ne count p ) }
    : GkBuf al ? joined ( gk_buf_view . m betad * nh r - * ab count * nh r ) ( mem_dup . m alphad )
    // (a draft chain's states are its own, and never a slot's)
    : b own & . . m lo on >= L . . m lo main
    : GkBuf cst ? own ( __lm_do_state m L F ) ( mem_dup ( vec_at [GkBuf] . m conv_state L ) )
    : GkBuf rst ? own ( __lm_do_state m L T ) ( mem_dup ( vec_at [GkBuf] . m rec_state L ) )
    : i kp ? & . m spec_keep ! own 1 0
    : i sin ? own -1 . m spec_sin
    : b sinp & ! own <= count + LM_MTP_MAX 1
    ? sinp { ( vec_push [i] . m pl_sin ( vec_len [GkLaunch] p ) ) } {}
    = ok & ok ( lk_ssm_conv kit . m qkvd ( vec_at [GkBuf] . m ssm_conv L ) cst . m convd cdim . m ssm_kconv count ( vec_at [GkBuf] . m conv_slots L ) kp sin p )
    ? sinp { ( vec_push [i] . m pl_sin ( vec_len [GkLaunch] p ) ) } {}
    = ok & ok ( lk_gdp kit . m convd . m betad al ( vec_at [GkBuf] . m ssm_dt L ) ( vec_at [GkBuf] . m ssm_a L ) . . m nc dmin
    rst . m dnd . m dnsc nh . m ssm_nk dk dv r count ab ( vec_at [GkBuf] . m rec_slots L ) kp sin p )
    = ok & ok ( lk_gdp_norm kit . m dnd . m zd ( vec_at [GkBuf] . m ssm_norm L ) . m dnn / vd_ . m ssm_nk . m ssm_nk . m eps * count . m ssm_nk p )
    ^ & ok ( __lm_mv_out m ( vec_at [LmW] . m ssm_out L ) . m dnn vd_ count gate p )
}

// The attention mixer over xnd, into tmpd: n_head query heads over one KV
// head, no rotary. The indexer keeps a key of every position; once a
// position has more than idx_topk of them (q4sp: this evaluation's plan has
// such a position) it attends those its queries score best.
@ __lm_nc_attn inout LlmImpl m inout ( Vec GkLaunch ) p i L i count i pos0 → b {
    : GpuKit kit . m kit
    : i ne . m n_embd
    : i hd . m head_dim
    : i nh . m n_head
    : i qd_ . m q_dim
    : i dhi . m idx_hd
    : i nhi . m idx_nh
    : ~ b ok ( __lm_mv m ( vec_at [LmW] . m wq L ) 0 . m xnd 0 . m qd qd_ ne count p )
    = ok & ok ( __lm_mv m ( vec_at [LmW] . m wk L ) 0 . m xnd 0 . m kd hd ne count p )
    = ok & ok ( __lm_mv m ( vec_at [LmW] . m wv L ) 0 . m xnd 0 . m vd hd ne count p )
    = ok & ok ( __lm_mv m ( vec_at [LmW] . m idx_k L ) 0 . m xnd 0 . m ikd dhi ne count p )
    ( vec_push [i] . m pl_copy ( vec_len [GkLaunch] p ) )
    ( vec_push [i] . m pl_copyw hd )
    = ok & ok ( __lm_kv_put m ( vec_at [GkBuf] . m kcache L ) . m kd * pos0 hd * count hd hd p )
    ( vec_push [i] . m pl_copy ( vec_len [GkLaunch] p ) )
    ( vec_push [i] . m pl_copyw hd )
    = ok & ok ( __lm_kv_put m ( vec_at [GkBuf] . m vcache L ) . m vd * pos0 hd * count hd hd p )
    = ok & ok ( lk_layernorm kit . m ikd ( vec_at [GkBuf] . m idx_kn_w L ) ( vec_at [GkBuf] . m idx_kn_b L ) . m ikn dhi . m idx_eps count p )
    : GkBuf keys ( mem_dup ( vec_at [GkBuf] . m qraw L ) )
    ( vec_push [i] . m pl_copy ( vec_len [GkLaunch] p ) )
    ( vec_push [i] . m pl_copyw dhi )
    = ok & ok ( lk_copyat_pos kit keys . m ikn * pos0 dhi dhi * count dhi p )
    ? . m q4sp {
        : LmQ4S q . m q4s
        : i topk . m idx_topk
        : i lmax + topk 1
        : i maxblk ( __lm_qsa_blocks m )
        = ok & ok ( __lm_mv m ( vec_at [LmW] . m idx_proj L ) 0 . m xnd 0 . m iwd nhi ne count p )
        = ok & ok ( lk_layernorm kit . m xnd ( vec_at [GkBuf] . . m nc iqn_w L ) ( vec_at [GkBuf] . . m nc iqn_b L ) . m tmpd ne . m idx_eps count p )
        = ok & ok ( __lm_mv m ( vec_at [LmW] . m idx_qb L ) 0 . m tmpd 0 . m iqd * nhi dhi ne count p )
        : i rows ( __lm_score_rows_now m maxblk )
        : ~ i b0 0
        ~ < b0 count {
            : i nb ? < - count b0 rows - count b0 rows
            ( vec_push [i] . m pl_rope ( vec_len [GkLaunch] p ) )
            = ok & ok ( lk_qsa_score_w kit . m iqd . m iwd keys . q qisc nhi dhi 1 topk pos0 b0 nb maxblk p )
            : i j0 ( vec_len [GkLaunch] p )
            = ok & ok ( lk_qsa_select_b kit . q qisc . q qscr . q qidx . m seld ? . m kv16 0 1 1 topk lmax pos0 b0 nb maxblk . m n_ctx p )
            ( __lm_rope_from m p j0 )
            = b0 + b0 nb
        }
        ( vec_push [i] . m pl_attn ( vec_len [GkLaunch] p ) )
        ? . m kv16 {
            = ok & ok ( lk_fattn_sel kit . m kvt . m qd ( vec_at [GkBuf] . m kcache L ) ( vec_at [GkBuf] . m vcache L ) . m aod . m fpart nh 1 hd + pos0 1 count . m attn_scale . q qidx lmax p )
        } {
            = ok & ok ( lk_attn kit . m warp . m qd ( vec_at [GkBuf] . m kcache L ) ( vec_at [GkBuf] . m vcache L ) . m aod . m scored . m seld 1 nh 1 hd + pos0 1 count . m n_ctx . m attn_scale 0 1 p )
        }
    } {
        ( vec_push [i] . m pl_attn ( vec_len [GkLaunch] p ) )
        = ok & ok ( __lm_attend m . m qd ( vec_at [GkBuf] . m kcache L ) ( vec_at [GkBuf] . m vcache L ) nh 1 hd + pos0 1 count 0 1 p )
    }
    ^ & ok ( __lm_mv m ( vec_at [LmW] . m wo L ) 0 . m aod 0 . m tmpd ne qd_ count p )
}

// ── dory2: a pass through a layer ───────────────────────────────────

// Pass L over `count` rows of xd; where it is a loop's first or last, the
// loop's entry before it and its exit after. `put` F: the KV rows of these
// positions are there already.
@ __lm_do_block inout LlmImpl m inout ( Vec GkLaunch ) p i L i count i pos0 b put → b {
    : GpuKit kit . m kit
    : i ne . m n_embd
    : i n * ne count
    : i kd ( vec_at [i] . . m lo kind L )
    : i k ( __lm_do_loop m L )
    : i run ( __lm_do_run m L )
    : i at ? >= k 0 % - - L ? >= L . . m lo main . . m lo main 0 . . m lo n_in . . m lo n_rec -1
    : i nth ( __lm_do_nth run k )
    : i row ( __lm_do_row m L )
    : ~ b ok T
    ? == at 0 {
        ? == k 0 {
            = ok & ok ( lk_copyat kit . . m lo first . m xd 0 n p )
            = ok & ok ( lk_copyat kit . . m lo state . m xd 0 n p )
        } {}
        = ok & ok ( lk_sumto kit . . m lo inp . . m lo state . . m lo first n p )
        ? == k 0 { = ok & ok ( lk_copyat kit . m xd . . m lo inp 0 n p ) } {
            = ok & ok ( lk_rmsnorm kit . . m lo inp ( vec_at [GkBuf] . . m lo es nth ) . m xd ne . m eps count p )
            = ok & ok ( lk_loop_in kit . m xd ( vec_at [GkBuf] . . m lo et nth ) . . m lo first ( vec_at [GkBuf] . . m lo eu nth ) ne count p )
        }
    } {}
    // the norm, conditioned, and its adapter
    : GkBuf shift ( mem_dup ( vec_at [GkBuf] . . m lo ct row ) )
    : b cond ( gk_buf_ok shift )
    = ok & ok ? cond ( lk_rmsnorm_t kit . m xd ( vec_at [GkBuf] . . m lo cs row ) shift . m xnd ne . m eps count p ) ( lk_rmsnorm kit . m xd ( vec_at [GkBuf] . . m lo cs row ) . m xnd ne . m eps count p )
    : GkBuf none ( gk_buf_none GK_F32 )
    ? ( __lm_w_ok ( vec_at [LmW] . . m lo adn L ) ) {
        : i rk . . m lo rank
        = ok & ok ( __lm_mv_to m ( vec_at [LmW] . . m lo adn L ) . m xnd . . m lo ad none rk ne count ( mem_dup ( vec_at [GkBuf] . . m lo ca row ) ) F p )
        = ok & ok ( __lm_mv_to m ( vec_at [LmW] . . m lo aup L ) . . m lo ad . m xnd . m tn2d ne rk count none T p )
    } {}
    : GkBuf gate ( mem_dup ( vec_at [GkBuf] . . m lo cg row ) )
    = ok & ok ? == kd 77 ( __lm_nc_gdp m p L count gate ) ? == kd 42 ( __lm_do_attn m p L count pos0 gate put ) ( __lm_do_ffn m p L count gate )
    ? == at - . . m lo n_rec 1 {
        = ok & ok ( __lm_mv m . . m lo su 0 . . m lo inp 0 . m tmpd ne ne count p )
        = ok & ok ( lk_loop_out kit . . m lo state . m xd . m tmpd . . m lo su_b ( vec_at [GkBuf] . . m lo ex nth ) ne count p )
        ? == k - run 1 { = ok & ok ( lk_copyat kit . m xd . . m lo state 0 n p ) } {}
    } {}
    ^ ok
}

// A mixer's or FFN's way out, W · x over count rows of n: into tmpd — or, in a
// looped model (`gate`: the pass's, none in its input layers), onto xd through
// the gate.
@ __lm_mv_out inout LlmImpl m LmW w GkBuf x i n i count GkBuf gate inout ( Vec GkLaunch ) p → b {
    : i ne . m n_embd
    ? . . m lo on {} { ^ ( __lm_mv m w 0 x 0 . m tmpd ne n count p ) }
    ^ ( __lm_mv_to m w x . m xd . m tmpd ne n count gate T p )
}

// y ← W · x (add: y + W · x), times `g` a row where there is one, for `count`
// positions: in one launch where the weight's kernel has it, else through
// `tmp`.
@ __lm_mv_to inout LlmImpl m LmW w GkBuf x GkBuf y GkBuf tmp i rows i cols i count GkBuf g b add inout ( Vec GkLaunch ) p → b {
    : GpuKit kit . m kit
    ? & & & . m warp == . . w w gt LK_PBF == . w off 0 ( lk_pbf_few count ) {
        ^ ( lk_matvec_pbf_to kit . w w x y rows cols count g 0.0 add p )
    } {}
    : b gain ( gk_buf_ok g )
    ? add {
        : b ok ( __lm_mv m w 0 x 0 tmp rows cols count p )
        ^ & ok ? gain ( lk_gateadd kit y tmp g rows count p ) ( lk_addv kit y tmp * rows count p )
    } {}
    : b ok ( __lm_mv m w 0 x 0 y rows cols count p )
    ^ & ok | ! gain ( lk_mulrow kit y g rows count p )
}

// ReLU² FFN over xnd, onto xd: DO_SQ² of its output, by the gate that gives
// it back.
@ __lm_do_ffn inout LlmImpl m inout ( Vec GkLaunch ) p i L i count GkBuf gate → b {
    : i ne . m n_embd
    : i ff . m n_ff
    : LmW up ( mem_dup ( vec_at [LmW] . m w_up L ) )
    : b one & & . m warp == . . up w gt LK_PBF ( lk_pbf_few count )
    : ~ b ok F
    ? one { = ok ( lk_matvec_pbf_to . m kit . up w . m xnd . m gd ff ne count ( gk_buf_none GK_F32 ) DO_SQ F p ) } {}
    // (the packed weight's list is too long for that)
    ? ok {} { = ok & ( __lm_mv m up 0 . m xnd 0 . m gd ff ne count p ) ( lk_relu_sq . m kit . m gd DO_SQ * ff count p ) }
    ^ & ok ( __lm_mv_out m ( vec_at [LmW] . m w_down L ) . m gd ff count gate p )
}

// The floats a layer's states take in a draft chain's buffer, and all of them.
@ __lm_do_state_len LlmImpl m → i { ^ + * - . m ssm_kconv 1 ( __lm_ssm_cdim m ) * * . m ssm_nv . m ssm_dk . m ssm_dv }

// Pass L's conv history (rec: its S) in there.
@ __lm_do_state LlmImpl m i L b rec → GkBuf {
    : ~ i at 0
    : ~ i k . . m lo main
    ~ < k L { ? ( __lm_lin m k ) { = at + at 1 } {} = k + k 1 }
    : i one ( __lm_do_state_len m )
    : i cn * - . m ssm_kconv 1 ( __lm_ssm_cdim m )
    ^ ? rec ( gk_buf_view . . m lo ds + * at one cn - one cn ) ( gk_buf_view . . m lo ds * at one cn )
}

// The draft chain's states and the room for their copies.
@ __lm_do_chain inout LlmImpl m → v {
    : ~ i n 0
    : ~ i L . . m lo main
    ~ < L . m n_layer { ? ( __lm_lin m L ) { = n + n 1 } {} = L + L 1 }
    : i all * n ( __lm_do_state_len m )
    = . . m lo ds ( __lm_scratch m all )
    = . . m lo dk ( __lm_scratch m * LM_DO_KEPT all )
    : ( Vec i ) tags ( vec_new [i] )
    : ~ i k 0
    ~ < k LM_DO_KEPT { ( vec_push [i] tags -1 ) = k + k 1 }
    = . . m lo dtag tags
    = . . m lo dpos -1
}

// The draft chain over `count` positions: `ask`, the token after the last in
// amid_d — else only its states and rows (positions the main model has read).
@ __lm_do_draft_emit inout LlmImpl m inout ( Vec GkLaunch ) p i count i pos0 b ask → b {
    ( __lm_cut_reset m )
    ( vec_clear [i] . m pl_rope )
    ( vec_clear [i] . m pl_copy )
    ( vec_clear [i] . m pl_copyw )
    ( vec_clear [i] . m pl_attn )
    ( vec_clear [i] . m pl_npos )
    ( vec_clear [i] . m pl_sin )
    : i ne . m n_embd
    : ~ b ok T
    : ~ i L . . m lo main
    ~ & ok < L . m n_layer {
        : i ph ( vec_at [i] . . m lo phys L )
        = ok ( __lm_do_block m p L count pos0 | ask >= ph . . m lo n_in )
        = L + L 1
    }
    ? ask {
        : GpuKit kit . m kit
        = ok & ok ( lk_rmsnorm kit ( gk_buf_view . m xd * - count 1 ne ne ) . m out_norm . m xnd ne . m eps 1 p )
        = ok & ok ( __lm_mv m . m w_output 0 . m xnd 0 . m logitsd . m n_vocab ne 1 p )
        = ok & ok ( lk_argmax_conf kit . m warp . m logitsd . m amid_d . m amprob_d . m n_vocab 1 p )
    } {}
    ^ ok
}

// Copy k of the chain's states (`back`: into them).
@ __lm_do_copy inout LlmImpl m i k b back → b {
    : i n ( gk_buf_len . . m lo ds )
    : GkBuf kept ( gk_buf_view . . m lo dk * k n n )
    : ~ ( Vec GkLaunch ) p ( vec_new [GkLaunch] )
    ^ & ? back ( lk_copyat . m kit . . m lo ds kept 0 n p ) ( lk_copyat . m kit kept . . m lo ds 0 n p ) ( lk_run p )
}

// The chain at position `at`, by its states as they are or by a copy of them.
@ __lm_do_back inout LlmImpl m i at → b {
    ? == . . m lo dpos at { ^ T } {}
    : ~ i k 0
    ~ < k LM_DO_KEPT {
        ? == ( vec_at [i] . . m lo dtag k ) at {
            = . . m lo dpos -1
            ? ( __lm_do_copy m k T ) {} { ^ F }
            = . . m lo dpos at
            ? > ( vec_len [i] . . m lo dtok ) at { ( vec_truncate [i] . . m lo dtok at ) } {}
            // (what later copies are of was refused)
            : ~ i j 0
            ~ < j LM_DO_KEPT { ? > ( vec_at [i] . . m lo dtag j ) at { ( vec_set [i] . . m lo dtag j -1 ) } {} = j + j 1 }
            ^ T
        } {}
        = k + k 1
    }
    ^ F
}

// The chain reads ids[first .. first + count) at pos0 …; its states before
// them are kept. → the token it has next, −1 when it is not at pos0.
@ __lm_self_draft inout LlmImpl m ( Vec i ) ids i first i count i pos0 → i {
    ? & > . . m lo nd 0 ( __lm_do_back m pos0 ) {} { ^ -1 }
    : i k . . m lo dnext
    ? ( __lm_do_copy m k F ) {} { = . . m lo dpos -1 ^ -1 }
    ( vec_set [i] . . m lo dtag k pos0 )
    = . . m lo dnext % + k 1 - LM_DO_KEPT 1
    = . . m lo dpos -1
    ( __lm_eval_core m ids first count pos0 0 T 13 )
    ? ( __lm_failing ) { ^ -1 } {}
    ( vec_truncate [i] . . m lo dtok pos0 )
    : ~ i j 0
    ~ < j count { ( vec_push [i] . . m lo dtok ( _lm_geti ids + first j ) ) = j + j 1 }
    = . . m lo dpos + pos0 count
    ^ ?? ( vec_get [i] . m amid_v 0 ) { T x → x F → -1 }
}

// The chain reads the sequence up to position n, which the main model has
// read: from where it left the same tokens, or from the start. F: it could
// not.
@ __lm_self_fill inout LlmImpl m i n → b {
    ? & > . . m lo nd 0 >= ( vec_len [i] . . m lo toks ) n {} { ^ F }
    : ~ i same 0
    : i most ? < ( vec_len [i] . . m lo dtok ) n ( vec_len [i] . . m lo dtok ) n
    ~ & < same most == ( vec_at [i] . . m lo dtok same ) ( vec_at [i] . . m lo toks same ) { = same + same 1 }
    : ~ i from ? & >= . . m lo dpos 0 <= . . m lo dpos same . . m lo dpos -1
    : ~ i k 0
    ~ < k LM_DO_KEPT { : i t ( vec_at [i] . . m lo dtag k ) ? & <= t same > t from { = from t } {} = k + k 1 }
    ? | < from 1 ! ( __lm_do_back m from ) {
        = from 0
        : ~ ( Vec GkLaunch ) z ( vec_new [GkLaunch] )
        ? & ( lk_zero . m kit . . m lo ds ( gk_buf_len . . m lo ds ) z ) ( lk_run z ) {} { ^ F }
        ( vec_clear [i] . . m lo dtok )
        = k 0
        ~ < k LM_DO_KEPT { ( vec_set [i] . . m lo dtag k -1 ) = k + k 1 }
    } {}
    = . . m lo dpos -1
    : ( Vec i ) ids ( vec_clone [i] . . m lo toks )
    : i snap . m snap_pos
    ~ < from n {
        // (a copy where the next turn of the conversation begins)
        : i to ? & > snap from < snap n snap n
        : i take ? < - to from LM_CHUNK - to from LM_CHUNK
        ( __lm_eval_core m ids from take from 0 T 14 )
        ? | ( __lm_failing ) ( llm_aborted ) { ^ F } {}
        : ~ i j 0
        ~ < j take { ( vec_push [i] . . m lo dtok ( vec_at [i] ids + from j ) ) = j + j 1 }
        = from + from take
        ? == from snap { ? ( __lm_do_copy m - LM_DO_KEPT 1 F ) { ( vec_set [i] . . m lo dtag - LM_DO_KEPT 1 snap ) } {} } {}
    }
    = . . m lo dpos n
    ^ T
}

// Does the model draft for itself in this sequence?
@ llm_self_on Llm h → b {
    : ~ b r F
    ( __lm_with h \ inout LlmImpl m → v { = r & > . . m lo nd 0 > . . m lo run 1 } )
    ^ r
}

// What a draft of its own costs such a model, in steps: the layers it passes
// for those a step does.
@ llm_self_cost Llm h → f {
    : ~ f r 1.0
    ( __lm_with h \ inout LlmImpl m → v {
        : i once . . m lo n_phys
        ? > once 0 { = r / # f once # f + once * . . m lo n_rec - . . m lo run 1 } {}
    } )
    ^ r
}

@ llm_self_draft Llm h ( Vec i ) ids i first i count i pos0 → i {
    : ~ i r -1
    ( __lm_with h \ inout LlmImpl m → v { = r ( __lm_self_draft m ids first count pos0 ) } )
    ^ r
}

@ llm_self_fill Llm h i n → b {
    : ~ b r F
    ( __lm_with h \ inout LlmImpl m → v { = r ( __lm_self_fill m n ) } )
    ^ r
}

// The attention mixer over xnd, onto xd: no rotary; the KV rows of the pass
// that keeps them (__lm_do_kv).
@ __lm_do_attn inout LlmImpl m inout ( Vec GkLaunch ) p i L i count i pos0 GkBuf gate b put → b {
    : i ne . m n_embd
    : i hd . m head_dim
    : i nh . m n_head
    : i nkv . m n_kv
    : i kvd * nkv hd
    : i qd_ * nh hd
    : i C ( __lm_do_kv m L ( vec_at [i] . . m lo phys L ) )
    : ~ b ok ( __lm_mv m ( vec_at [LmW] . m wq L ) 0 . m xnd 0 . m qd qd_ ne count p )
    ? put {
        = ok & ok ( __lm_mv m ( vec_at [LmW] . m wk L ) 0 . m xnd 0 . m kd kvd ne count p )
        = ok & ok ( __lm_mv m ( vec_at [LmW] . m wv L ) 0 . m xnd 0 . m vd kvd ne count p )
    } {}
    ? put {
        ( vec_push [i] . m pl_copy ( vec_len [GkLaunch] p ) )
        ( vec_push [i] . m pl_copyw kvd )
        = ok & ok ( __lm_kv_put m ( vec_at [GkBuf] . m kcache C ) . m kd * pos0 kvd * count kvd kvd p )
        ( vec_push [i] . m pl_copy ( vec_len [GkLaunch] p ) )
        ( vec_push [i] . m pl_copyw kvd )
        = ok & ok ( __lm_kv_put m ( vec_at [GkBuf] . m vcache C ) . m vd * pos0 kvd * count kvd kvd p )
    } {}
    ( vec_push [i] . m pl_attn ( vec_len [GkLaunch] p ) )
    = ok & ok ( __lm_attend m . m qd ( vec_at [GkBuf] . m kcache C ) ( vec_at [GkBuf] . m vcache C ) nh nkv hd + pos0 1 count 0 1 p )
    ^ & ok ( __lm_mv_out m ( vec_at [LmW] . m wo L ) . m aod qd_ count gate p )
}

// ReLU² FFN over xnd, ff wide, into tmpd.
@ __lm_nc_ffn inout LlmImpl m inout ( Vec GkLaunch ) p LmW up LmW down i ff i count → b {
    : i ne . m n_embd
    : ~ b ok ( __lm_mv m up 0 . m xnd 0 . m gd ff ne count p )
    = ok & ok ( lk_relu2 . m kit . m gd . . m nc lim * ff count p )
    ^ & ok ( __lm_mv m down 0 . m gd 0 . m tmpd ne ff count p )
}

// A MoE block's routed experts, from their input rows in xnd: the router's
// logits, the way into the latent space, the experts, their sum's norm and
// the way out, into nco.
@ __lm_nc_experts inout LlmImpl m inout ( Vec GkLaunch ) p i L i count inout b keep → b {
    : ~ b ok ( __lm_nc_route m p L count )
    = ok & ok ( __lm_moe_routed m p L count ( mem_dup . m moe_y ) keep )
    ^ & ok ( __lm_nc_out m p L count )
}

// … the first two of these: the logits in rlogitsd, the experts' input in
// tn2d, and moe_y cleared for their sum.
@ __lm_nc_route inout LlmImpl m inout ( Vec GkLaunch ) p i L i count → b {
    : i ne . m n_embd
    : i d . m moe_d
    : ~ b ok ( __lm_mv m ( vec_at [LmW] . m gate_inp L ) 0 . m xnd 0 . m rlogitsd . m n_expert ne count p )
    = ok & ok ( __lm_mv m ( vec_at [LmW] . . m nc lat_d L ) 0 . m xnd 0 . m tn2d d ne count p )
    ^ & ok ( lk_zero . m kit . m moe_y * d count p )
}

// … and the last two, from moe_y into nco.
@ __lm_nc_out inout LlmImpl m inout ( Vec GkLaunch ) p i L i count → b {
    : i d . m moe_d
    : b ok ( lk_rmsnorm . m kit . m moe_y ( vec_at [GkBuf] . . m nc lat_n L ) . m tn2d d . m eps count p )
    ^ & ok ( __lm_mv m ( vec_at [LmW] . . m nc lat_u L ) 0 . m tn2d 0 . m nco . m n_embd d count p )
}

// A nemochonk layer: the mixer, then the FFN if it has one, each reading a
// weighted sum of the streams and written back through a mixing matrix. A
// MoE layer's routed experts read the streams as they are before the mixer;
// its shared expert reads them after, as a dense FFN does. In a decode step
// of streamed experts the routing comes first and the experts last: what is
// missing of them loads while the mixer and the shared expert run.
@ __lm_nc_block inout LlmImpl m inout ( Vec GkLaunch ) p i L i count i pos0 inout b keep → b {
    : GpuKit kit . m kit
    : i ne . m n_embd
    : i hc . m hc
    : GkBuf w ( mem_dup ( vec_at [GkBuf] . . m nc hcw L ) )
    : b moe ( __lm_is_moe m L )
    // (a layer-major prefill's: routed already, its experts on their way
    // while the mixers of all its chunks run)
    : b flow . . . m xc flow on
    : i part ? flow . . . m xc flow part 0
    : b late & & moe ! flow ( __lm_drs_ok m L count )
    : ~ b ok T
    ? & moe ! flow {
        = ok ( lk_hc_read kit . m xd w ( __lm_nc_at m NC_READ_M ) ( vec_at [GkBuf] . m moe_pre_norm L ) . m xnd ne hc . m eps count p )
        ? late {
            = ok & ok ( __lm_nc_route m p L count )
            = ok & ok ( __lm_drs_map m p L count XC_ASK )
        } { = ok & ok ( __lm_nc_experts m p L count keep ) }
    } {}
    ? == part 1 {
        = ok & ok ( lk_hc_read kit . m xd w ( __lm_nc_at m NC_READ_M ) ( vec_at [GkBuf] . m moe_pre_norm L ) . m xnd ne hc . m eps count p )
        = ok & ok ( __lm_mv m ( vec_at [LmW] . . m nc lat_d L ) 0 . m xnd 0 ( __lm_flow_lat m count ) . m moe_d ne count p )
    } {}
    ? != part 2 {
        = ok & ok ( lk_hc_read kit . m xd w ( __lm_nc_at m NC_READ_A ) ( vec_at [GkBuf] . m attn_norm L ) . m xnd ne hc . m eps count p )
        = ok & ok ? ( __lm_lin m L ) ( __lm_nc_gdp m p L count ( gk_buf_none GK_F32 ) ) ( __lm_nc_attn m p L count pos0 )
        = ok & ok ( lk_hc_write kit . m xd . m tmpd w ( __lm_nc_at m NC_MIX_A ) ( __lm_nc_at m NC_WRITE_A ) ne hc count p )
    } {}
    ? | == part 1 ! ( gk_buf_ok ( vec_at [GkBuf] . m ffn_norm L ) ) { ^ ok } {}
    = ok & ok ( lk_hc_read kit . m xd w ( __lm_nc_at m NC_READ_F ) ( vec_at [GkBuf] . m ffn_norm L ) . m xnd ne hc . m eps count p )
    ? moe {
        = ok & ok ( __lm_nc_ffn m p ( vec_at [LmW] . m up_shexp L ) ( vec_at [LmW] . m down_shexp L ) . m shexp_ff count )
        ? late {
            ( __lm_hcut m p L count XC_SERVE )
            = ok & ok ( __lm_drs_run m p L count ( mem_dup . m moe_y ) )
        } {}
        ? flow { = ok & ok ( __lm_flow_run m p count ( mem_dup . m moe_y ) ) } {}
        ? | late flow { = ok & ok ( __lm_nc_out m p L count ) } {}
        = ok & ok ( lk_addv kit . m tmpd . m nco * ne count p )
    } { = ok & ok ( __lm_nc_ffn m p ( vec_at [LmW] . m w_up L ) ( vec_at [LmW] . m w_down L ) ( vec_at [i] . . m nc ff L ) count ) }
    ^ & ok ( lk_hc_write kit . m xd . m tmpd w ( __lm_nc_at m NC_MIX_F ) ( __lm_nc_at m NC_WRITE_F ) ne hc count p )
}

// qwen35moe's MoE block over xd's `count` rows (llama.cpp's
// build_layer_ffn for the architecture): its input norm into xnd; the
// shared expert (SwiGLU) into tmpd, scaled by the sigmoid of its gate's
// one logit a position; the routed experts' weighted outputs added onto
// it; and tmpd onto the residual — xd + (σ(g)·shexp + Σ w·expert). The
// four projections of xnd go back to back (one quantised x); the gate's
// logits wait in moe_wts, which the router writes only after they are
// read.
@ __lm_q35_moe inout LlmImpl m inout ( Vec GkLaunch ) p i L i count inout b keep → b {
    : GpuKit kit . m kit
    : i ne . m n_embd
    : i shf . m shexp_ff
    : ~ b ok ( __lm_norm m . m xd ( vec_at [GkBuf] . m ffn_norm L ) . m xnd ne count p )
    = ok & ok ( __lm_mv m ( vec_at [LmW] . m gate_shexp L ) 0 . m xnd 0 . m gd shf ne count p )
    = ok & ok ( __lm_mv m ( vec_at [LmW] . m up_shexp L ) 0 . m xnd 0 . m ud shf ne count p )
    = ok & ok ( __lm_mv m ( vec_at [LmW] . m shexp_gi L ) 0 . m xnd 0 . m moe_wts 1 ne count p )
    = ok & ok ( __lm_mv m ( vec_at [LmW] . m gate_inp L ) 0 . m xnd 0 . m rlogitsd . m n_expert ne count p )
    = ok & ok ( lk_silumul kit . m gd . m ud * shf count p )
    = ok & ok ( __lm_mv m ( vec_at [LmW] . m down_shexp L ) 0 . m gd 0 . m tmpd ne shf count p )
    = ok & ok ( lk_rowsig kit . m tmpd . m moe_wts ne count p )
    = ok & ok ( __lm_moe_routed m p L count ( mem_dup . m tmpd ) keep )
    ^ & ok ( lk_addv kit . m xd . m tmpd * ne count p )
}

// Layer L's routed experts over `count` positions, the router logits in
// rlogitsd: their weighted down-projections added onto dst — through the
// expert cache (a main layer's, when the experts are streamed), the
// batched on-device path, or the host-routed fallback (a weight type
// with no batched kernel).
@ __lm_moe_routed inout LlmImpl m inout ( Vec GkLaunch ) p i L i count GkBuf dst inout b keep → b {
    // (streamed: the main layers'; an MTP block's experts are whole)
    ? & . . m xc on < L . m n_layer { ^ ( __lm_moe_cached m p L count dst keep ) } {}
    : GpuKit kit . m kit
    : ~ b ok T
    : i K . m n_expert_used
    : i nasn * count K
    : ( Vec LmW ) ws ( __lm_xp_own m L )
    // (gate and up: ff rows of an expert, experts xp_rstride rows
    // apart — 2·ff in gemma4's one [gate | up] stack)
    : i rst . m xp_rstride
    ? ( __lm_xp_batched m ws ) {
        // fully on the device: the router runs there and writes the
        // assignment table straight to device memory, then the layer's
        // expert FFN is a launch a projection, one for the activation, and
        // the scatter. Nothing crosses to the host
        = ok & ok ( __lm_route_dev m L count p )
        // a prefill chunk (CUDA; the models that keep the sort's tables):
        // the assignments gathered by expert, each expert's rows one GEMM
        // over its positions
        ? & & >= count ( lk_gemm_min ) ( gk_buf_ok . . m q4s xperm ) ( lk_moe_sort_ok nasn . m n_expert ) {
            = ok & ok ( lk_moe_sort kit . m moe_expid . . m q4s xperm . . m q4s xseg . . m q4s xtoff nasn . m n_expert ( lk_gemm_experts_tn kit ) p )
            : ~ b gok T
            ? ( __lm_xp_gemm m ws ( gk_buf_none GK_I64 ) ( mem_dup . m moe_expid ) rst nasn gok p ) {
                ^ & & ok gok ( lk_moe_scatter kit . m moe_downb . m moe_wts dst K . m moe_d count p )
            } {}
        } {}
        = ok & ok ( __lm_xp_mlp m ws ( mem_dup . m moe_expid ) rst nasn p )
        ^ & ok ( lk_moe_scatter kit . m moe_downb . m moe_wts dst K . m moe_d count p )
    } {}
    // (a weight type without the batched expert kernel: routed on the host,
    // one matvec a (position, expert))
    ( __lm_flush m p keep )
    // (no routing from router logits that did not come down: stale ones
    // would pick the experts)
    ? ( gk_dbuf_download_host kit . m rlogitsd . m router_host ) {} { ^ F }
    : i d . m moe_d
    : i nw . m xp_np
    : i stride_g * rst ( __lm_row_bytes . . ( vec_at [LmW] ws 0 ) w gt d )
    : i stride_u * rst ( __lm_row_bytes . . ( vec_at [LmW] ws - nw 2 ) w gt d )
    : i stride_d * d ( __lm_row_bytes . . ( vec_at [LmW] ws - nw 1 ) w gt . m moe_ff )
    : ~ i b2 0
    ~ & ok < b2 count {
        : ( Vec i ) sel ( vec_new [i] )
        : ( Vec f ) wts ( vec_new [f] )
        ( __lm_moe_route m L b2 sel wts )
        : ~ i j 0
        ~ < j ( vec_len [i] sel ) {
            : i e2 ( vec_at [i] sel j )
            = ok & ok ( __lm_xp_one m ws * e2 stride_g * e2 stride_u * e2 stride_d b2 ( vec_at [f] wts j ) dst p )
            = j + j 1
        }
        = b2 + b2 1
    }
    ^ ok
}

@ __lm_emit inout LlmImpl m inout ( Vec GkLaunch ) p i count i pos0 i kvlen b causal i logits_mode inout b keep → b {
    ? | == logits_mode 13 == logits_mode 14 {
        ? . . m lo on { ^ ( __lm_do_draft_emit m p count pos0 == logits_mode 13 ) } {}
        ? . m q4 { ^ ( __lm_q4_mtp_emit m p count pos0 == logits_mode 14 keep ) } {}
        ? . . m nc on { ^ ( __lm_nc_mtp_emit m p count pos0 == logits_mode 14 keep ) } {}
        ^ ( __lm_mtp_emit m p count pos0 == logits_mode 14 keep )
    } {}
    ( __lm_cut_reset m )
    // (split: the current device's kit — reassigned as the layers move on)
    : ~ GpuKit kit . m kit
    : b wp . m warp
    : i ne . m n_embd
    : i hd . m head_dim
    : i nh . m n_head
    : i nkv . m n_kv
    : i kvdim * nkv hd
    : i qd_ . m q_dim
    : GkBuf none ( gk_buf_none GK_F32 )
    ( vec_clear [i] . m pl_rope )
    ( vec_clear [i] . m pl_copy )
    ( vec_clear [i] . m pl_copyw )
    ( vec_clear [i] . m pl_attn )
    ( vec_clear [i] . m pl_npos )
    ( vec_clear [i] . m pl_sin )
    : ~ b ok T

    // (a layer-major prefill's pass: its layers only — __lm_prefill_lm)
    // (behind a looped model's main passes come its draft chain's)
    : i Lall ? . . m lo on . . m lo main . m n_layer
    : i Lend ? | < . m lm_L1 0 > . m lm_L1 Lall Lall . m lm_L1
    ? & == . m lm_L0 0 != . . . m xc flow part 4 {
        // gemma scales the embedding row by sqrt(n_embd) before the first block.
        ? != . m embd_scale 1.0 { = ok & ok ( lk_scale kit . m xd . m embd_scale * ne count p ) } {}
        // muse-glimmer: its token rows are in xnd (__lm_embt), normed into xd
        ? . m muse { = ok & ok ( lk_rmsnorm kit . m xnd . m emb_ones . m xd ne . m eps count p ) } {}
        // qwen4exp, nemochonk: the streams start as hc copies of the token rows
        ? ( __lm_strm m ) { = ok & ok ( lk_hc_init kit . . m q4s embin . m xd ne . m hc count p ) } {}
    } {}

    : ~ i L . m lm_L0
    ~ & ok < L Lend {
        // (a layer on another device: the residual follows it there)
        = ok & ok ( __lm_seg_enter m p ( __lm_ldev m L ) count )
        = kit . m kit
        ? . . m lo on {
            // (a loop this sequence does not run)
            ? < ( __lm_do_loop m L ) . . m lo run { = ok & ok ( __lm_do_block m p L count pos0 T ) } {}
            = L + L 1
            continue
        } {}
        ? > ( vec_len [i] . m tap_at ) 0 { ( __lm_tap_mark m p L count ) } {}
        ? ( __lm_strm m ) {
            = ok & ok ? . m q4 ( __lm_q4_block m p L count pos0 kvlen causal keep ) ( __lm_nc_block m p L count pos0 keep )
            = L + L 1
            continue
        } {}
        // The layer's attention shape (the loader's l_* columns): its head
        // width and KV heads, rotary span, base and factors, and window — 0
        // where it attends every earlier position (llama, qwen2, gemma's
        // global layers), else gemma's or phi3's sliding window.
        : i hdl ( __lm_l_i . m l_hd L hd )
        : i nkvl ( __lm_l_i . m l_nkv L nkv )
        : i kvdl * nkvl hdl
        : i qdl * nh hdl
        : i rdl ( __lm_l_i . m l_rd L . m rope_dim )
        : i window ( __lm_l_i . m l_window L 0 )
        : f rbase ( __lm_l_f . m l_rbase L . m rope_base )
        : GkBuf rff ?? ( vec_get [GkBuf] . m l_rff L ) { T b0 → b0 F → ( gk_buf_none GK_F32 ) }

        // ── attention ──
        : i _pa ( __lm_prof_mark m p keep )
        ? | . m hybrid . m mla {
            ? . m hybrid
            { = ok & ok ( __lm_q35_mix m p L count pos0 kvlen causal T ) }
            {
                = ok & ok ( __lm_mla_mix m p L count pos0 kvlen causal )
                = ok & ok ( __lm_resid m . m tmpd count p )
            }
            ? . m prof_on { = . m prof_attn_ns + . m prof_attn_ns - ( __lm_prof_mark m p keep ) _pa } {}
        } {
            = ok & ok ( lk_rmsnorm kit . m xd ( vec_at [GkBuf] . m attn_norm L ) . m xnd ne . m eps count p )
            // gemma4 RMSNorms every value head too, without a weight (`ones`
            // is there for it): the raw value goes to aod, free until the
            // attention writes it, and is normed into vd. Its global layers
            // have no attn_v — the value is the key, as projected.
            : b vnorm ( gk_buf_ok . m ones )
            : b has_v ( __lm_w_ok ( vec_at [LmW] . m wv L ) )
            : GkBuf vraw ? has_v ? vnorm . m aod . m vd . m kd
            = ok & ok ( __lm_mv m ( vec_at [LmW] . m wq L ) 0 . m xnd 0 . m qd qdl ne count p )
            = ok & ok ( __lm_mv m ( vec_at [LmW] . m wk L ) 0 . m xnd 0 . m kd kvdl ne count p )
            ? has_v { = ok & ok ( __lm_mv m ( vec_at [LmW] . m wv L ) 0 . m xnd 0 vraw kvdl ne count p ) } {}
            // muse-glimmer: the output gate's logits, off the same input
            ? . m muse { = ok & ok ( __lm_mv m ( vec_at [LmW] . m w_agate L ) 0 . m xnd 0 . m gated qdl ne count p ) } {}
            // qwen2: Q/K/V biases, broadcast over the batch (llama has none)
            ? ( gk_buf_ok ( vec_at [GkBuf] . m bq L ) ) { = ok & ok ( lk_addrow kit . m qd ( vec_at [GkBuf] . m bq L ) qdl count p ) } {}
            ? ( gk_buf_ok ( vec_at [GkBuf] . m bk L ) ) { = ok & ok ( lk_addrow kit . m kd ( vec_at [GkBuf] . m bk L ) kvdl count p ) } {}
            ? ( gk_buf_ok ( vec_at [GkBuf] . m bv L ) ) { = ok & ok ( lk_addrow kit vraw ( vec_at [GkBuf] . m bv L ) kvdl count p ) } {}
            ? vnorm { = ok & ok ( lk_rmsnorm kit vraw . m ones . m vd hdl . m eps * nkvl count p ) } {}
            // gemma3 / qwen3: RMSNorm every head's Q and K vector before the
            // rotation. The rows of q are head_dim wide and there are nh of them
            // per position, so this is the ordinary rmsnorm over nh*count rows.
            : ~ GkBuf qbuf . m qd
            : ~ GkBuf kbuf . m kd
            ? ( gk_buf_ok ( vec_at [GkBuf] . m q_norm L ) ) {
                = ok & ok ( lk_rmsnorm kit . m qd ( vec_at [GkBuf] . m q_norm L ) . m qn2d hdl . m eps * nh count p )
                = qbuf . m qn2d
            } {}
            ? ( gk_buf_ok ( vec_at [GkBuf] . m k_norm L ) ) {
                = ok & ok ( lk_rmsnorm kit . m kd ( vec_at [GkBuf] . m k_norm L ) . m kn2d hdl . m eps * nkvl count p )
                = kbuf . m kn2d
            } {}
            ? > rdl 0 {
                ( vec_push [i] . m pl_rope ( vec_len [GkLaunch] p ) )
                = ok & ok ( lk_rope_ff kit qbuf nh hdl 0 rdl pos0 rbase . m rope_style rff count p )
                ( vec_push [i] . m pl_rope ( vec_len [GkLaunch] p ) )
                = ok & ok ( lk_rope_ff kit kbuf nkvl hdl 0 rdl pos0 rbase . m rope_style rff count p )
            } {}
            // the whole batch's K/V rows land in the cache before any position
            // attends, so a position can see every earlier one in this chunk
            ( vec_push [i] . m pl_copy ( vec_len [GkLaunch] p ) )
            ( vec_push [i] . m pl_copyw kvdl )
            : i kb ( __lm_kb m L )
            = ok & ok ( __lm_kv_put m ( vec_at [GkBuf] . m kcache L ) kbuf * - pos0 kb kvdl * count kvdl kvdl p )
            ( vec_push [i] . m pl_copy ( vec_len [GkLaunch] p ) )
            ( vec_push [i] . m pl_copyw kvdl )
            = ok & ok ( __lm_kv_put m ( vec_at [GkBuf] . m vcache L ) . m vd * - pos0 kb kvdl * count kvdl kvdl p )
            ( vec_push [i] . m pl_attn ( vec_len [GkLaunch] p ) )
            = ok & ok ( __lm_attend m qbuf ( vec_at [GkBuf] . m kcache L ) ( vec_at [GkBuf] . m vcache L ) nh nkvl hdl - ? causal + pos0 1 kvlen kb count window ? causal 1 0 p )
            ? . m muse { = ok & ok ( lk_sigmul kit . m aod . m gated * qdl count p ) } {}
            = ok & ok ( __lm_mv m ( vec_at [LmW] . m wo L ) 0 . m aod 0 . m tmpd ne qdl count p )
            // gemma3 norms the block's OUTPUT as well, before the residual add.
            : ~ GkBuf abuf . m tmpd
            ? ( gk_buf_ok ( vec_at [GkBuf] . m post_attn_norm L ) ) {
                = ok & ok ( lk_rmsnorm kit . m tmpd ( vec_at [GkBuf] . m post_attn_norm L ) . m tn2d ne . m post_eps count p )
                = abuf . m tn2d
            } {}
            = ok & ok ( lk_addv kit . m xd abuf * ne count p )
            ? . m prof_on { = . m prof_attn_ns + . m prof_attn_ns - ( __lm_prof_mark m p keep ) _pa } {}
        }

        // ── FFN ──
        : i _pf ( __lm_prof_mark m p keep )
        ? & . m hybrid ( __lm_is_moe m L ) {
            // qwen35moe: the gated shared expert and the routed experts
            = ok & ok ( __lm_q35_moe m p L count keep )
        } ? ( __lm_is_moe m L ) {
            // MoE (llada2): shared expert over the whole batch, then the
            // fp32-sigmoid router picks n_expert_used experts per position
            // out of the fused 3D expert tensors — each expert is a row
            // RANGE inside the uploaded (still quantised) tensor, the phi3
            // fused-weight trick — and their weighted down-projections
            // accumulate onto the residual.
            // gemma4 (moe_pre_norm): a dense GeGLU MLP beside the experts
            // instead of a shared expert, each branch normed on its way out
            // and their sum normed once more onto the residual; the router
            // and the experts each read their own norm of the residual, and
            // the router gates by a softmax.
            : b g4 ( gk_buf_ok ( vec_at [GkBuf] . m moe_pre_norm L ) )
            : ~ GkBuf dst . m xd
            : i _psh ( __lm_prof_mark m p keep )
            ? g4 {
                // the MLP, normed into tn2d
                = ok & ok ( __lm_norm m . m xd ( vec_at [GkBuf] . m ffn_norm L ) . m xnd ne count p )
                = ok & ok ( __lm_mv m ( vec_at [LmW] . m w_gate L ) 0 . m xnd 0 . m gd . m n_ff ne count p )
                = ok & ok ( __lm_mv m ( vec_at [LmW] . m w_up L ) 0 . m xnd 0 . m ud . m n_ff ne count p )
                = ok & ok ( lk_gelumul kit . m gd . m ud * . m n_ff count p )
                = ok & ok ( __lm_mv m ( vec_at [LmW] . m w_down L ) 0 . m gd 0 . m tmpd ne . m n_ff count p )
                = ok & ok ( lk_rmsnorm kit . m tmpd ( vec_at [GkBuf] . m mlp_post_norm L ) . m tn2d ne . m eps count p )
                // the router's logits off its own norm, then the experts'
                // input norm in xnd, their sum into moe_y
                = ok & ok ( lk_rmsnorm kit . m xd ( vec_at [GkBuf] . m router_norm L ) . m xnd ne . m eps count p )
                = ok & ok ( __lm_mv m ( vec_at [LmW] . m gate_inp L ) 0 . m xnd 0 . m rlogitsd . m n_expert ne count p )
                = ok & ok ( lk_rmsnorm kit . m xd ( vec_at [GkBuf] . m moe_pre_norm L ) . m xnd ne . m eps count p )
                = ok & ok ( lk_zero kit . m moe_y * ne count p )
                = dst . m moe_y
            } {
                = ok & ok ( lk_rmsnorm kit . m xd ( vec_at [GkBuf] . m ffn_norm L ) . m xnd ne . m eps count p )
                : i shf . m shexp_ff
                = ok & ok ( __lm_mv m ( vec_at [LmW] . m gate_shexp L ) 0 . m xnd 0 . m gd shf ne count p )
                = ok & ok ( __lm_mv m ( vec_at [LmW] . m up_shexp L ) 0 . m xnd 0 . m ud shf ne count p )
                = ok & ok ( lk_silumul kit . m gd . m ud * shf count p )
                = ok & ok ( __lm_mv m ( vec_at [LmW] . m down_shexp L ) 0 . m gd 0 . m tmpd ne shf count p )
                = ok & ok ( lk_addv kit . m xd . m tmpd * ne count p )
                // router logits for every position (256 per position)
                = ok & ok ( __lm_mv m ( vec_at [LmW] . m gate_inp L ) 0 . m xnd 0 . m rlogitsd . m n_expert ne count p )
            }
            ? . m prof_on { = . m prof_shexp_ns + . m prof_shexp_ns - ( __lm_prof_mark m p keep ) _psh } {}
            = ok & ok ( __lm_moe_routed m p L count ( mem_dup dst ) keep )
            ? g4 {
                // the experts' sum normed, joined to the MLP's, the two
                // normed (post_ffw_norm) onto the residual
                = ok & ok ( lk_rmsnorm kit . m moe_y ( vec_at [GkBuf] . m moe_post_norm L ) . m tmpd ne . m eps count p )
                = ok & ok ( lk_addv kit . m tn2d . m tmpd * ne count p )
                = ok & ok ( lk_rmsnorm kit . m tn2d ( vec_at [GkBuf] . m post_ffn_norm L ) . m tmpd ne . m eps count p )
                = ok & ok ( lk_addv kit . m xd . m tmpd * ne count p )
            } {}
        } {
            // dense FFN (SwiGLU for llama/qwen2/llada2 layer 0, GeGLU for gemma)
            // (a matrix that streams: the host's turns around its launches)
            = ok & ok ( __lm_norm m . m xd ( vec_at [GkBuf] . m ffn_norm L ) . m xnd ne count p )
            = ok & ok ( __lm_ws_mul m p L WS_GATE ( vec_at [LmW] . m w_gate L ) . m xnd . m gd . m n_ff ne count )
            // (the CPU reads the products of the two as floats, which the
            // launches made for the int8 products leave out)
            : b dnsh ( __lm_ws_shares m L WS_DOWN count )
            : b upsh | dnsh ( __lm_ws_shares m L WS_UP count )
            ? | . m ffn_gelu upsh {
                = ok & ok ( __lm_ws_mul m p L WS_UP ( vec_at [LmW] . m w_up L ) . m xnd . m ud . m n_ff ne count )
                ? . m ffn_gelu { = ok & ok ( lk_gelumul kit . m gd . m ud * . m n_ff count p ) } ? dnsh { = ok & ok ( lk_silumul kit . m gd . m ud * . m n_ff count p ) }
                { = ok & ok ( __lm_silumul m . m gd . m ud . m n_ff count ( vec_at [LmW] . m w_down L ) p ) }
            } {
                ( __lm_ws_mark m p L WS_UP F )
                = ok & ok ( __lm_upglu m ( vec_at [LmW] . m w_up L ) . m xnd . m gd . m ud . m n_ff ne count ( vec_at [LmW] . m w_down L ) p )
                ( __lm_ws_mark m p L WS_UP T )
            }
            ? ( gk_buf_ok ( vec_at [GkBuf] . m post_ffn_norm L ) ) {
                = ok & ok ( __lm_ws_mul m p L WS_DOWN ( vec_at [LmW] . m w_down L ) . m gd . m tmpd ne . m n_ff count )
                = ok & ok ( lk_rmsnorm kit . m tmpd ( vec_at [GkBuf] . m post_ffn_norm L ) . m tn2d ne . m post_eps count p )
                = ok & ok ( __lm_resid m . m tn2d count p )
            } {
                : ~ b apart T
                ? dnsh { = ok & ok ( __lm_ws_mul m p L WS_DOWN ( vec_at [LmW] . m w_down L ) . m gd . m tmpd ne . m n_ff count ) } {
                    ( __lm_ws_mark m p L WS_DOWN F )
                    = apart ( __lm_mv_res m ( vec_at [LmW] . m w_down L ) . m gd ne . m n_ff count ok p )
                    ( __lm_ws_mark m p L WS_DOWN T )
                }
                ? apart { = ok & ok ( __lm_res_tmp m T count p ) } {}
            }
        }
        // gemma4: the layer's output scaled as a whole (layer_output_scale)
        : f osc ( __lm_l_f . m l_oscale L 1.0 )
        ? != osc 1.0 {
            = ok & ok ( __lm_res_flush m p count )
            = ok & ok ( lk_scale kit . m xd osc * ne count p )
        } {}
        ? . m prof_on {
            ? ( __lm_is_moe m L )
            { = . m prof_moe_ns + . m prof_moe_ns - ( __lm_prof_mark m p keep ) _pf }
            { = . m prof_dense_ns + . m prof_dense_ns - ( __lm_prof_mark m p keep ) _pf }
        } {}
        = L + L 1
    }

    = ok & ok ( __lm_res_flush m p count )
    // (a pass that stops before the last layer: no output)
    ? < Lend Lall {
        ( __lm_dev_use m 0 )
        ^ ok
    } {}
    // (split: the residual back to the output's device)
    = ok & ok ( __lm_seg_enter m p . m out_dev count )
    = kit . m kit
    // the MTP block's input: every row's output-normed hidden state —
    // qwen4exp's, its hc streams before the output mixer
    // (nemochonk's are the output's reading of the streams, normed)
    ? . . m nc on {
        = ok & ok ( lk_hc_read kit . m xd . . m nc hco 0 . m out_norm ? >= . m mtp_L 0 . m hn . m xnd ne . m hc . m eps count p )
    } ? >= . m mtp_L 0 {
        ? . m q4 { = ok & ok ( lk_copyat kit . m hn ( gk_buf_view . m xd 0 * count . m xw ) 0 * count . m xw p ) } {
            = ok & ok ( lk_rmsnorm kit . m xd . m out_norm . m hn ne . m eps count p )
        }
    } {}
    // logits: 0 = none (a prefill block), 1 = last position only
    // (autoregressive decode), 2 = every position (diffusion denoise),
    // 3 = greedy argmax + confidence for every position, on the device
    ? > logits_mode 0 {
        // (qwen4exp: the output mixer is the output norm; nemochonk's rows
        // are there)
        ? . m q4 { = ok & ok ( __lm_hc_mix m p . m hco_norm . m hco_down . m hco_up F count ) } ? . . m nc on {} {
            = ok & ok ( __lm_norm m . m xd . m out_norm . m xnd ne count p )
        }
        : GkBuf hx ? & . . m nc on >= . m mtp_L 0 ( mem_dup . m hn ) ( mem_dup . m xnd )
        ? == logits_mode 1 {
            = ok & ok ( __lm_mv m . m w_output 0 hx * - count 1 ne . m logitsd . m n_vocab ne 1 p )
        } {
            = ok & ok ( __lm_mv m . m w_output 0 hx 0 . m logitsd . m n_vocab ne count p )
        }
        // muse-glimmer: scaled logits
        ? != . m logit_scale 1.0 { = ok & ok ( lk_scale kit . m logitsd . m logit_scale * ? == logits_mode 1 1 count . m n_vocab p ) } {}
        // gemma2, gemma4, muse-glimmer: soft-capped logits
        ? > . m logit_cap 0.0 {
            = ok & ok ( lk_softcap kit . m logitsd . m logit_cap * ? == logits_mode 1 1 count . m n_vocab p )
        } {}
        ? == logits_mode 3 {
            = ok & ok ( lk_argmax_conf kit wp . m logitsd . m amid_d . m amprob_d . m n_vocab count p )
        } {}
        ? == logits_mode 4 {
            = ok & ok ( lk_topk kit wp . m logitsd . m topk_id_d . m topk_val_d . m n_vocab count . m topk_req p )
        } {}
    } {}
    // (between evaluations the fields hold the home device's set)
    ( __lm_dev_use m 0 )
    ^ ok
}

@ __lm_graph_on → b {
    ?? ( env_get `NURLLAMA_GRAPH` ) { T v → { ^ ! ( string_eq_raw v `0` ) } F → { ^ T } }
}

// Where an evaluation's token rows go: xd, or qwen4exp's embin (its xd
// holds the hc streams they become), or muse-glimmer's xnd (normed into xd).
@ __lm_embt LlmImpl m → GkBuf {
    ? . m muse { ^ ( gk_buf_view . m xnd 0 ( gk_buf_len . m xnd ) ) } {}
    ? ( __lm_strm m ) { ^ ( gk_buf_view . . m q4s embin 0 ( gk_buf_len . . m q4s embin ) ) } {}
    ^ ( gk_buf_view . m xd 0 ( gk_buf_len . m xd ) )
}

// qwen4exp's PLE rows for ids[first .. first + count) at pos0 …, into
// ple_emb: per token, the n-gram hash of it and its ng − 1 predecessors
// (the sequence's tokens so far, seq_tok — a missing one, an EOS and
// everything before an EOS read as EOS; the token's own EOS cuts nothing)
// picks hpg rows of the host table a gram size, each head its range:
//   mixed_n = t₀·m₀ ⊕ t₁·m₁ ⊕ … ⊕ t_{n−1}·m_{n−1},  row = mixed_n % vs[h] + off[h]
// (every product is below 2⁶³: the converter's multipliers are bounded by
// 2⁶³ / vocab). The rows dequantise on the host, the gathered rows go up
// in one copy. F when the device would not take them.
// A layer-major prefill's rows, positions pos0 … pos0 + count − 1 (in
// seq_tok), on their way: 16 a position, scattered over 21 GB.
@ __lm_ple_prefetch inout LlmImpl m i pos0 i count → v {
    ? | < . m ple_L 0 < . m ple_tab 0 { ^ } {}
    ? < ( vec_len [i] . m seq_tok ) + pos0 count { ^ } {}
    : GgufTensor t ( __lm_tensor . m gg . m ple_tab )
    = . m ple_rd ( ple_reader . m gg . m ple_tab . m ple . m seq_tok pos0 count LM_CHUNK ( __lm_row_bytes . t gtype . m ple_hd ) )
}

// `seq`: the tokens join the sequence; `up`: their rows go up (a layer-major
// prefill's pass that runs the PLE layer — the tokens joined in its first).
@ __lm_ple_rows inout LlmImpl m ( Vec i ) ids i first i count i pos0 b seq b up → b {
    ? < . m ple_L 0 { ^ T } {}
    : ~ i t 0
    ? seq {
        // the sequence so far: from 0 it starts again; a step back (a
        // rejected draft) drops what follows it
        ? == pos0 0 { ( vec_clear [i] . m seq_tok ) } {}
        ? < pos0 ( vec_len [i] . m seq_tok ) { ( vec_truncate [i] . m seq_tok pos0 ) } {}
        ? != pos0 ( vec_len [i] . m seq_tok ) { ^ F } {}
        ~ < t count { ( vec_push [i] . m seq_tok ( _lm_geti ids + first t ) ) = t + t 1 }
    } {}
    ? up {} { ^ T }
    ? < ( vec_len [i] . m seq_tok ) + pos0 count { ^ F } {}
    : i nw * * count ( ple_heads . m ple ) . m ple_hd
    : GpuKit kit ( __lm_lkit m . m ple_L )
    : i gt . ( __lm_tensor . m gg . m ple_tab ) gtype
    : i rq ( __lm_row_bytes gt . m ple_hd )
    : ( Vec u ) raw ?? ( ple_take . m ple_rd pos0 ) {
        T x → x
        F → ( ple_gather . m gg . m ple_tab ( ple_row_ids . m ple . m seq_tok pos0 count ) rq )
    }
    ? ( gk_buf_ok . m ple_raw ) {
        ~ != % ( vec_len [u] raw ) 4 0 { ( vec_push [u] raw 0 ) }
        : ~ ( Vec GkLaunch ) p ( vec_new [GkLaunch] )
        : b ok ( gk_dbuf_upload_bytes kit ( gk_buf_view . m ple_raw 0 / ( vec_len [u] raw ) 4 ) ( slice_from_vec [u] raw ) )
        ^ & & ok ( lk_embd_dequant kit . m ple_raw gt rq . m ple_hd * count ( ple_heads . m ple ) . m ple_emb p ) ( lk_run p )
    } {}
    ?? ( gguf_dequant_bytes gt ( slice_from_vec [u] raw ) ) {
        T rows → { ^ ( gk_dbuf_upload_bytes kit ( gk_buf_view . m ple_emb 0 nw ) ( slice_from_vec [u] rows ) ) }
        F _e → { ^ F }
    }
}

// The image rows of cache rows pos0 … pos0 + count − 1 over their tokens'
// embeddings (the rows __lm_embt holds for this call). `sync`: the
// embeddings were dequantised by a kernel still in flight.
@ __lm_media_rows inout LlmImpl m i pos0 i count b sync → b {
    : i ns / ( vec_len [i] . m msp ) 4
    : i ne . m n_embd
    : ~ i roff 0
    : ~ b ok T
    : ~ b synced ! sync
    : ~ i k 0
    ~ < k ns {
        : i st ( vec_at [i] . m msp * k 4 )
        : i nt ( vec_at [i] . m msp + * k 4 1 )
        : i lo ? > st pos0 st pos0
        : i hi ? < + st nt + pos0 count + st nt + pos0 count
        ? < lo hi {
            ? synced {} { : b _s ( gk_sync . m kit ) = synced T }
            : ( Slice u ) src ( slice_window [u] ( slice_from_vec [u] . m mrows ) * * + roff - lo st ne 4 * * - hi lo ne 4 )
            = ok & ok ( gk_dbuf_upload_bytes . m kit ( gk_buf_view ( __lm_embt m ) * - lo pos0 ne * - hi lo ne ) src )
        } {}
        = roff + roff nt
        = k + k 1
    }
    ^ ok
}

// Cache rows pos0 … pos0 + count − 1's three rotary positions into rtab, on
// every device. A text row's are its index plus the shift of the images
// before it (each moves the positions on by its larger side, not by its
// token count); an image token's are its image's first position, plus its
// row and its column for the second and third.
@ __lm_rtab_put inout LlmImpl m i pos0 i count → b {
    : ~ ( Vec u ) by ( vec_with_cap [u] * count 12 )
    : i ns / ( vec_len [i] . m msp ) 4
    : ~ i r 0
    ~ < r count {
        : i c + pos0 r
        : ~ i shift 0
        : ~ i t 0
        : ~ i hh -1
        : ~ i ww -1
        : ~ b done F
        : ~ i k 0
        ~ & ! done < k ns {
            : i st ( vec_at [i] . m msp * k 4 )
            : i nt ( vec_at [i] . m msp + * k 4 1 )
            : i nx ( vec_at [i] . m msp + * k 4 2 )
            : i ny ( vec_at [i] . m msp + * k 4 3 )
            ? < c st { = done T } {
                ? < c + st nt {
                    : i t0 + st shift
                    : i ii - c st
                    = t t0
                    = hh + t0 / ii nx
                    = ww + t0 % ii nx
                    = done T
                } { = shift + shift - ? > nx ny nx ny nt }
            }
            = k + k 1
        }
        ? < hh 0 { = t + c shift = hh t = ww t } {}
        ( bytes_push_f32_le by # f32 # f t ) ( bytes_push_f32_le by # f32 # f hh ) ( bytes_push_f32_le by # f32 # f ww )
        = r + r 1
    }
    : ~ b ok T
    ? ( __lm_split m ) {
        : ~ i dp 0
        ~ < dp ( vec_len [LmDev] . m devs ) {
            // (the current device's set is the live fields, not its entry)
            : LmDev dd ( vec_at [LmDev] . m devs dp )
            : b here == dp . m cur_dev
            : GkBuf rt ? here . m rtab . dd rtab
            = ok & ok ( gk_dbuf_upload_bytes ? here . m kit . dd kit ( gk_buf_view rt * pos0 3 * count 3 ) ( slice_from_vec [u] by ) )
            = dp + dp 1
        }
    } { = ok ( gk_dbuf_upload_bytes . m kit ( gk_buf_view . m rtab * pos0 3 * count 3 ) ( slice_from_vec [u] by ) ) }
    ^ ok
}

// Would an evaluation from pos0 on read rows a failed growth lost
// (ctx_lost: until one from 0 is through)? It fails then.
@ __lm_rows_lost LlmImpl m i pos0 → b {
    ? & . m ctx_lost > pos0 0 {} { ^ F }
    ( __lm_fail `nurllama: the device failed while the context grew, and what it had read was lost — start again` )
    ^ T
}

@ __lm_eval_core inout LlmImpl m ( Vec i ) ids i first i count i pos0 i kvlen b causal i logits_mode → v {
    ? < count 1 { ^ } {}
    ( xc_plan_over . m xc )
    : i ne . m n_embd
    ? < logits_mode 13 {
        = . m cur_pos pos0
        = . m cur_n count
        ? . m tap_hold {} { = . m tap_from pos0 = . m tap_lo pos0 }
    } {}
    // a layer-major prefill's pass (__lm_prefill_lm): some layers only —
    // the embedding when they start at 0, never a kept plan, and the
    // recurrent states' bookkeeping the prefill's own (and the second part of a
    // layer reads what the first left: no tokens, no positions)
    : b lrest == . . . m xc flow part 4
    : b lhead & == . m lm_L0 0 ! lrest
    : b lpart | > . m lm_L0 0 >= . m lm_L1 0
    // (a growing context backed through this call's positions first)
    ? ( __lm_ctx_ensure m ? causal + pos0 count ? > kvlen + pos0 count kvlen + pos0 count ) {} {
        ( __lm_fail `nurllama: the context is full — the device has no memory for more positions, even with the expert cache at its fewest` )
        ^
    }
    ? & ! lpart ( __lm_rows_lost m pos0 ) { ^ } {}
    ? < logits_mode 13 { ? ( __lm_slide m pos0 count ) {} { ^ } } {}
    // (a layer-major prefill's store outlives it only between its passes —
    // its tails and its MTP block's rows: one that failed part way left it,
    // and any other evaluation of the main model lets it go)
    ? & & ! lpart < logits_mode 13 ( __lm_store_on m ) { ( __lm_store_drop m ) } {}

    // qwen35's DeltaNet states hold every position seen so far, and nothing
    // can take one back out: a sequence starts at 0 (the states reset — a
    // launch of its own, never part of a recorded plan, which a later call
    // at another position would replay) or goes on exactly where the last
    // call stopped. (The MTP block, mode 13, keeps no such state.)
    ? < logits_mode 13 { = . m last_count count } {}
    // (a pending rollback is consumed by this evaluation's launches — at
    // the end of it)
    : b eat_sin < logits_mode 13
    // (what a draft chain is to read, or has read: __lm_self_fill)
    ? & > . . m lo nd 0 < logits_mode 13 {
        ? > ( vec_len [i] . . m lo toks ) pos0 { ( vec_truncate [i] . . m lo toks pos0 ) } {}
        ? == ( vec_len [i] . . m lo toks ) pos0 {
            : ~ i t 0
            ~ < t count { ( vec_push [i] . . m lo toks ( _lm_geti ids + first t ) ) = t + t 1 }
        } {}
    } {}
    = . m x8_ptr 0
    = . m g8_ptr 0
    = . m pend_on F
    = . m spec_keep & & & & ( __lm_drafts m ) | | == logits_mode 3 == logits_mode 2 == logits_mode 4 causal > count 1 <= count + LM_MTP_MAX 1
    ? & & . m hybrid < logits_mode 13 ! lpart {
        // a pending rollback: a new sequence drops it; a prefill-sized
        // batch (whose launches take no `sfrom`) has it copied first
        ? == pos0 0 { = . m spec_sin -1 } {}
        ? > count + LM_MTP_MAX 1 {
            ? ( __lm_sin_apply m ) {} {
                ( __lm_fail `nurllama: the device failed taking back a rejected draft's states` )
                ^
            }
        } {}
        ? == pos0 0 {
            : ~ ( Vec GkLaunch ) zp ( vec_new [GkLaunch] )
            : ~ b zok T
            : ~ i zl 0
            ~ < zl . m n_layer {
                : GkBuf cs ( vec_at [GkBuf] . m conv_state zl )
                : GkBuf rs ( vec_at [GkBuf] . m rec_state zl )
                ? ( gk_buf_ok cs ) { = zok & zok ( lk_zero ( __lm_lkit m zl ) cs ( gk_buf_len cs ) zp ) } {}
                ? ( gk_buf_ok rs ) { = zok & zok ( lk_zero ( __lm_lkit m zl ) rs ( gk_buf_len rs ) zp ) } {}
                = zl + zl 1
            }
            // (and qwen4exp's PLE conv history)
            ? ( gk_buf_ok . m ple_st ) { = zok & zok ( lk_zero ( __lm_lkit m . m ple_L ) . m ple_st ( gk_buf_len . m ple_st ) zp ) } {}
            // (states not reset are no position's: the sequence has to
            // start at 0 again)
            ? & zok ( lk_run zp ) {} {
                = . m ssm_pos -1
                ( __lm_fail `nurllama: the device failed resetting a recurrent model's states for a new sequence` )
                ^
            }
        } {
            ? != pos0 . m ssm_pos {
                ( __lm_fail `nurllama: a qwen35 model's recurrent state cannot go back to an earlier position — evaluate the sequence from position 0 again` )
                ^
            } {}
        }
        = . m ssm_pos + pos0 count
    } {}

    // x ← the batch's embedding rows, dequantised on demand out of the
    // still-open GGUF mapping (no full-table expansion). A safetensors row
    // range is exact (no block quantisation), a GGUF one is block-aligned —
    // both land here as f32.
    // The rows gather on the host and go up in one copy (a copy a row
    // waits on the device that many times).
    : ~ b dev_embd F
    : ~ b emb_ok T
    ? lhead {
        : ~ ( Vec u ) rows ( vec_with_cap [u] ? >= . m embq_gt 0 0 * * count ne 4 )
        : i rb * ne 4
        // (not under --weights: the rows come from the safetensors table then)
        : ~ b st_on F
        ?? . m st { T _sf → { = st_on T } F → {} }
        = dev_embd & & & ! st_on >= . m embq_gt 0 <= count LM_CHUNK ( gk_buf_ok . m embq )
        ? dev_embd {
            // (the raw rows out of the mapping, dequantised on the device)
            : i rq . m embq_rb
            : ~ ( Vec u ) raw ( vec_with_cap [u] + * count rq 4 )
            ?? ( gguf_tensor_at . m gg . m embd_idx ) {
                T et → {
                    : ( Slice u ) tb ( gguf_tensor_bytes . m gg et )
                    : i nrow / ( slice_len [u] tb ) rq
                    : ~ i bi 0
                    ~ < bi count {
                        : i tok ( _lm_geti ids + first bi )
                        : i tk ? | < tok 0 >= tok nrow 0 tok
                        ( bytes_extend_slice raw ( slice_window [u] tb * tk rq rq ) )
                        = bi + bi 1
                    }
                }
                F → {}
            }
            ~ != % ( vec_len [u] raw ) 4 0 { ( vec_push [u] raw 0 ) }
            : b ur ( gk_dbuf_upload_bytes . m kit ( gk_buf_view . m embq 0 / ( vec_len [u] raw ) 4 ) ( slice_from_vec [u] raw ) )
            : ~ ( Vec GkLaunch ) ep ( vec_new [GkLaunch] )
            // (a failed upload or dequantise: the host rows below instead)
            = dev_embd & ur & ( lk_embd_dequant . m kit . m embq . m embq_gt rq ne count ( __lm_embt m ) ep ) ( lk_run ep )
        } {}
        ? | dev_embd != ( vec_len [i] . m embd_tag ) 0 {} {
            = . m embd_host ( vec_zeroed [u] * LM_EMB_SLOTS rb )
            : ~ i ti 0
            ~ < ti LM_EMB_SLOTS { ( vec_push [i] . m embd_tag -1 ) = ti + ti 1 }
        } {}
        : ~ i bi ? dev_embd count 0
        ~ < bi count {
            : i tok ( _lm_geti ids + first bi )
            : i at ( vec_len [u] rows )
            : i slot % ? < tok 0 0 tok LM_EMB_SLOTS
            ? == ( vec_at [i] . m embd_tag slot ) tok {
                ( vec_extend_range [u] rows . m embd_host * slot rb rb )
            } {
                ?? . m st {
                    T sf → {
                        ?? ( stset_dequant_range sf . m st_embd * tok ne ne ) {
                            T row → { ( vec_extend [u] rows row ) }
                            F _e → {}
                        }
                    }
                    F → {
                        ?? ( gguf_dequant_range . m gg . m embd_idx * tok ne ne ) {
                            T row → { ( vec_extend [u] rows row ) }
                            F _e → {}
                        }
                    }
                }
                // a row that would not dequantise stays zero, as it stayed
                // whatever the device held before
                ? == ( vec_len [u] rows ) at { : b _z ( vec_resize_zeroed [u] rows + at * ne 4 ) } {
                    : i _c ( slice_copy [u] ( slice_window [u] ( slice_from_vec [u] . m embd_host ) * slot rb rb ) ( slice_window [u] ( slice_from_vec [u] rows ) at rb ) )
                    ( vec_set [i] . m embd_tag slot tok )
                }
            }
            = bi + bi 1
        }
        ? dev_embd {} { = emb_ok ( gk_dbuf_upload_bytes . m kit ( gk_buf_view ( __lm_embt m ) 0 * count ne ) ( slice_from_vec [u] rows ) ) }
    } {}
    // qwen4exp: PLE's n-gram rows for these tokens (the MTP block reads none)
    ? & & emb_ok . m q4 < logits_mode 13 {
        : b late ( __lm_ple_late m count )
        ? ( __lm_ple_rows m ids first count pos0 lhead & & ! lrest ! late ( __lm_lrange_has m . m ple_L ) ) {} { = emb_ok F }
        ? & & emb_ok late ! ( __lm_ple_step m pos0 count ) { = emb_ok F } {}
    } {}
    // images: their rows in place of their tokens' embeddings (the main
    // model's evaluations — the MTP block drafts from the placeholder's),
    // and every row's three rotary positions
    ? & & & lhead emb_ok < logits_mode 13 > ( vec_len [i] . m msp ) 0 {
        ? ( __lm_media_rows m pos0 count dev_embd ) {} { = emb_ok F }
    } {}
    // (the table has a row for every position of the context: a layer-major
    // prefill's first layer puts its chunks' there for all the others — each
    // upload waits for all the device was given)
    ? & & emb_ok lhead ( gk_buf_ok . m rtab ) {
        ? ( __lm_rtab_put m pos0 count ) {} { = emb_ok F }
    } {}
    // (a device that will not take the embeddings would hand back stale
    // logits as this step's)
    ? emb_ok {} { ( __lm_fail `nurllama: the device would not take the token embeddings` ) }

    // The launches of this call shape were recorded by an earlier call:
    // give them this call's position and run them again. Otherwise record
    // them now (and keep them unless the host had to step in).
    : i npos0 ? causal + pos0 1 kvlen
    // A few positions (a decode step, a verification, a draft) on a qwen35
    // model on CUDA: the plan reads its position scalars from PRM, so it
    // replays as one CUDA graph (NURLLAMA_GRAPH=0: launch by launch) — one
    // a device across a split
    : b gok & & & & & . m warp . m hybrid ! . m mla . m kv16 <= count + LM_MTP_MAX 1 ( gk_buf_ok . m prm )
    : b gok2 & gok ( __lm_graph_on )
    // (the upload completes before a graph launch reads it:
    // gpu_graph_launch orders itself after the legacy stream's copies)
    : ~ b prm_up T
    // every device's Gpu (one entry on one device)
    : ~ ( Vec Gpu ) dgpu ( vec_new [Gpu] )
    ? ( __lm_split m ) {
        : ~ i dk 0
        ~ < dk ( vec_len [LmDev] . m devs ) {
            ( vec_push [Gpu] dgpu ( gk_gpu . ( vec_at [LmDev] . m devs dk ) kit ) )
            = dk + dk 1
        }
    } { ( vec_push [Gpu] dgpu ( gk_gpu . m kit ) ) }
    ? gok2 {
        // (PRM[3]: the expert cache's LRU clock, what a decode step's
        // device-side slot mapping marks its slots with)
        = . . m xc tick + . . m xc tick 1
        = . . m xc stick . . m xc tick
        ? . . m xc on { ( __lm_xc_sync_at m ) } {}
        : ~ ( Vec u ) pv ( vec_with_cap [u] 32 )
        ( bytes_push_u64_le pv # u64 pos0 ) ( bytes_push_u64_le pv # u64 npos0 ) ( bytes_push_u64_le pv # u64 . m spec_sin ) ( bytes_push_u64_le pv # u64 . . m xc tick )
        ? ( __lm_split m ) {
            : ~ i dp 0
            ~ < dp ( vec_len [LmDev] . m devs ) {
                // (the current device's set is the live fields, not its
                // entry: that one is saved only when another is made current)
                : LmDev dd ( vec_at [LmDev] . m devs dp )
                : b here == dp . m cur_dev
                = prm_up & prm_up ( gk_dbuf_upload_bytes ? here . m kit . dd kit ? here . m prm . dd prm ( slice_from_vec [u] pv ) )
                = dp + dp 1
            }
        } { = prm_up & prm_up ( gk_dbuf_upload_bytes . m kit . m prm ( slice_from_vec [u] pv ) ) }
    } {}
    // (qwen4exp: does a position of this call attend past QSA's budget —
    // more complete blocks than it may pick? Its plan then selects keys.)
    // (the MTP block's attention selects as the main layers' do: it has
    // an indexer of its own)
    = . m q4sp & ( __lm_picks m ) > / + pos0 count . m qkp / . m idx_topk . m qkp
    : ~ i pi -1
    : ~ i k 0
    ~ & ! lpart < k ( vec_len [LmPlan] . m plans ) {
        : LmPlan q ( vec_at [LmPlan] . m plans k )
        ? & & & & == . q count count == . q causal causal == . q mode logits_mode == . q sp . m q4sp | != logits_mode 4 == . q tk . m topk_req { = pi k } {}
        = k + k 1
    }
    : i ssin . m spec_sin
    // (no embeddings on the device: nothing runs — the evaluation fails)
    : ~ b ran emb_ok
    ? ! emb_ok {} ? >= pi 0 {
        // (out of the list while it runs: a host's turn in it changes the
        // model's expert cache; back in at the end, the most recent shape)
        ?? ( vec_remove [LmPlan] . m plans pi ) {
            T q0 → {
                : ~ LmPlan q q0
                = ran ( __lm_plan_run m q prm_up dgpu pos0 npos0 ssin )
                ( vec_push [LmPlan] . m plans q )
            }
            F → { = ran F }
        }
    } {
        : ~ ( Vec GkLaunch ) p ( vec_new [GkLaunch] )
        : ~ b keep T
        ? gok2 { ( lk_prm_on . m prm ) } {}
        : b ok ( __lm_emit m p count pos0 kvlen causal logits_mode keep )
        ? gok2 { ( lk_prm_off ) } {}
        // (a PRM plan with a launch only patching could move — none today —
        // is not kept: a replay could not update it)
        ? & gok2 > ( vec_len [i] . m pl_npos ) 0 { = keep F } {}
        : ( Vec i ) rcut ( mem_replace [( Vec i )] . m pl_cut ( vec_new [i] ) )
        : ( Vec i ) rdev ( mem_replace [( Vec i )] . m pl_cdev ( vec_new [i] ) )
        : ( Vec GkBuf ) rdst ( mem_replace [( Vec GkBuf )] . m pl_cdst ( vec_new [GkBuf] ) )
        : ( Vec GkBuf ) rsrc ( mem_replace [( Vec GkBuf )] . m pl_csrc ( vec_new [GkBuf] ) )
        = ran & & ok prm_up ( __lm_run_cut_m m p rcut rdev rdst rsrc )
        ? & & ok keep ! lpart {
            // the oldest shape makes room
            ? >= ( vec_len [LmPlan] . m plans ) LM_PLANS { : ?LmPlan _old ( vec_remove [LmPlan] . m plans 0 ) } {}
            : ~ ( Vec GpuGraph ) grs ( vec_new [GpuGraph] )
            : ~ i gs 0
            ~ <= gs ( vec_len [i] rcut ) { ( vec_push [GpuGraph] grs ( gpu_graph_none ) ) = gs + gs 1 }
            ( vec_push [LmPlan] . m plans @ LmPlan { p count causal logits_mode ( mem_replace [( Vec i )] . m pl_rope ( vec_new [i] ) )
                ( mem_replace [( Vec i )] . m pl_copy ( vec_new [i] ) ) ( mem_replace [( Vec i )] . m pl_copyw ( vec_new [i] ) )
                ( mem_replace [( Vec i )] . m pl_attn ( vec_new [i] ) ) ( mem_replace [( Vec i )] . m pl_npos ( vec_new [i] ) )
                ( mem_replace [( Vec i )] . m pl_sin ( vec_new [i] ) ) gok2 gok2
                rcut rdev rdst rsrc
                . m pl_dev0 grs . m q4sp ? == logits_mode 4 . m topk_req 0 } )
        } {}
        ( __lm_cut_reset m )
    }

    // (a pending rollback is consumed only by an evaluation that ran: one
    // that failed half way leaves states no later step can trust)
    ? & & eat_sin >= ssin 0 ! ran { ( __lm_fail `nurllama: the device failed in the evaluation that takes back a rejected draft's states` ) } {}
    ? eat_sin { = . m spec_sin -1 } {}
    // (an evaluation that failed part way — a launch, or the copy between a
    // split's devices — hands back no logits: the last ones are stale, and a
    // hybrid model's states went on part way, so its sequence starts again)
    ? | ! ran ( __lm_failing ) {
        ? & . m hybrid < logits_mode 13 { = . m ssm_pos -1 } {}
        ( __lm_fail `nurllama: the device failed in an evaluation (a launch, or the copy between a split's devices)` )
        ^
    } {}

    ? & & == pos0 0 ! lpart < logits_mode 13 { = . m ctx_lost F } {}
    ? & ! lpart < logits_mode 13 { = . m kpos + pos0 count } {}

    // what the mode asks back: the logits (one row or the window), or the
    // window's argmax ids and confidences — count·2 small values instead
    // of count·vocab
    : i _po ? . m prof_on ( __lm_prof_now m ) 0
    ? == logits_mode 1 {
        : b _d ( gk_dbuf_download_host . m kit ( gk_buf_view . m logitsd 0 . m n_vocab ) . m logits_host )
    } {}
    ? == logits_mode 2 {
        : b _d ( gk_dbuf_download_host . m kit ( gk_buf_view . m logitsd 0 * count . m n_vocab ) . m logits_host )
    } {}
    ? & == logits_mode 14 . . m lo on {} ? | == logits_mode 3 >= logits_mode 13 {
        : b _d1 ( gk_dbuf_download_i . m kit . m amid_d . m amid_v )
        // (a greedy step's token, and the draft behind the one it was drafted
        // from — a position of the block's is the main model's one before)
        ? & _d1 | == count 1 >= logits_mode 13 {
            : ( Vec i ) next ( vec_new [i] )
            ? >= logits_mode 13 { ( vec_push [i] next ( _lm_geti ids - + first count 1 ) ) } {}
            ( vec_push [i] next ( vec_at [i] . m amid_v 0 ) )
            ( __lm_ple_soon m next + pos0 count )
        } {}
        : b _d2 ( gk_dbuf_download_host . m kit . m amprob_d . m amprob_h )
        ? . m prof_on { = . m prof_out_ns + . m prof_out_ns - ( __lm_prof_now m ) _po } {}
    } {}
    ? == logits_mode 4 {
        : b _d1 ( gk_dbuf_download_i . m kit ( gk_buf_view . m topk_id_d 0 * count . m topk_req ) . m topk_id_v )
        : b _d2 ( gk_dbuf_download_host . m kit ( gk_buf_view . m topk_val_d 0 * count . m topk_req ) . m topk_val_h )
        ? & _d1 _d2 {
            = . m topk_k . m topk_req
        } {
            = . m topk_k 0
            ( __lm_fail `nurllama: the device failed to return a sampled step's top-k candidates` )
        }
    } {}
}

// After a mode-3 (greedy) window eval: the argmax token id and its
// softmax probability for window row `row`.
@ llm_win_id Llm h i row → i {
    : ~ i r 0
    ( __lm_with h \ inout LlmImpl m → v { = r ?? ( vec_get [i] . m amid_v row ) { T x → x F → 0 } } )
    ^ r
}

@ llm_win_prob Llm h i row → f {
    : ~ f r 0.0
    ( __lm_with h \ inout LlmImpl m → v { = r ( gpu_host_get_f32 . m amprob_h row ) } )
    ^ r
}

// A mode-4 candidate: its token id and raw logit (the f32 widened to f64,
// exactly as llm_logits_row widens it).
: LmCand {
    i id
    f lg
}

// The candidates of window row `row` after a mode-4 eval, gathered under one
// engine hold — a sampler drawing over k of them should not take the lock 2k
// times. Best first, up to the row's last candidate (a row that ran out
// writes id -1, which ends the list here).
@ llm_topk_row Llm h i row → ( Vec LmCand ) {
    : ~ ( Vec LmCand ) out ( vec_new [LmCand] )
    ( __lm_with h \ inout LlmImpl m → v {
        : i k . m topk_k
        ? > k 0 {
            = out ( vec_with_cap [LmCand] k )
            : i base * row k
            : ~ b more T
            : ~ i j 0
            ~ & < j k more {
                : i id ?? ( vec_get [i] . m topk_id_v + base j ) { T x → x F → -1 }
                ? < id 0 { = more F } {
                    ( vec_push [LmCand] out @ LmCand { id ( gpu_host_get_f32 . m topk_val_h + base j ) } )
                    = j + j 1
                }
            }
        } {}
    } )
    ^ out
}

// Did the device flag window row `row` as holding a NaN logit (id -2 in its
// first candidate slot)? The host path samples such a row itself: its
// insertion run keeps NaN candidates in its own order, which the device's
// skip-NaN pick does not reproduce.
@ llm_topk_nan Llm h i row → b {
    : ~ b r F
    ( __lm_with h \ inout LlmImpl m → v {
        : i k . m topk_k
        ? > k 0 {
            : i id0 ?? ( vec_get [i] . m topk_id_v * row k ) { T x → x F → -1 }
            = r == id0 -2
        } {}
    } )
    ^ r
}

// Greedy window eval: run the forward and reduce to (id, prob) per
// position on the device (no full-vocab download).
@ llm_win_greedy Llm h ( Vec i ) ids i first i count i pos0 i kvlen → v {
    ( __lm_with h \ inout LlmImpl m → v { ( __lm_eval_core m ids first count pos0 kvlen F 3 ) } )
}

// Logit `idx` of window row `row` after an all-positions eval
// (llm_eval_win with logits). Row 0 = the window's first position.
@ llm_logit_at Llm h i row i idx → f {
    : ~ f r 0.0
    ( __lm_with h \ inout LlmImpl m → v { = r ( gpu_host_get_f32 . m logits_host + * row . m n_vocab idx ) } )
    ^ r
}

@ llm_mask_id Llm h → i { ^ . ( arc_get [LlmInfo] . h info ) mask_id }

// The ids that end a generation (see LlmImpl.eog).
@ llm_eog_ids Llm h → ( Vec i ) { ^ ( vec_clone [i] . ( arc_get [LlmInfo] . h info ) eog ) }

// True when token `id` ends a generation (see LlmImpl.eog).
@ llm_is_eog Llm h i id → b {
    : LlmInfo inf ( arc_get [LlmInfo] . h info )
    : ~ i k 0
    ~ < k ( vec_len [i] . inf eog ) {
        ? == ( vec_at [i] . inf eog k ) id { ^ T } {}
        = k + k 1
    }
    ^ F
}

@ llm_is_diffusion Llm h → b { ^ . ( arc_get [LlmInfo] . h info ) bidir }

// The logits of window row `row` (0 after a single-token eval), all
// n_vocab of them, copied out with the engine held once — a sampler that
// reads every logit should not take the lock per logit.
@ llm_logits_row Llm h i row → ( Vec f ) {
    : ~ ( Vec f ) out ( vec_new [f] )
    ( __lm_with h \ inout LlmImpl m → v {
        : i nv . m n_vocab
        = out ( vec_zeroed [f] nv )
        : ( Slice f32 ) lg ( gpu_host_f32 . m logits_host )
        : ( Slice f ) o ( slice_from_vec [f] out )
        : ( Slice f32 ) src ( slice_window [f32] lg * row nv nv )
        : ~ i k 0
        ~ < k nv { ( slice_put [f] o k # f ( slice_at [f32] src k ) ) = k + k 1 }
    } )
    ^ out
}

@ llm_logits Llm h → ( Vec f ) { ^ ( llm_logits_row h 0 ) }

// The logits of window row `row` downloaded from the device — a mode-4
// evaluation leaves the row on the device (llm_logits_row reads the host
// buffer, which only modes 1–2 fill) — widened f32 → f64 exactly as
// llm_logits_row widens them. For the host path a NaN row takes.
@ llm_logits_row_dl Llm h i row → ( Vec f ) {
    : ~ ( Vec f ) out ( vec_new [f] )
    ( __lm_with h \ inout LlmImpl m → v {
        : i nv . m n_vocab
        = out ( vec_zeroed [f] nv )
        : GpuHost hb ( gpu_host_alloc * nv 4 )
        : b ok ( gk_dbuf_download_host . m kit ( gk_buf_view . m logitsd * row nv nv ) hb )
        ? ok {
            : ( Slice f32 ) src ( gpu_host_f32 hb )
            : ~ i k 0
            ~ < k nv { ( vec_set [f] out k # f ( slice_at [f32] src k ) ) = k + k 1 }
        } {
            ( __lm_fail `nurllama: the device failed to return a NaN row's logits` )
        }
    } )
    ^ out
}

// The largest chunk a single llm_eval_n call may take.
@ llm_chunk → i { ^ LM_CHUNK }

// Does an evaluation run layer L (lm_L0 ≤ L < lm_L1, lm_L1 < 0 all)?
@ __lm_lrange_has LlmImpl m i L → b { ^ & >= L . m lm_L0 | < . m lm_L1 0 < L . m lm_L1 }

// ── layer-major prefill ─────────────────────────────────────────────
//
// A prompt of several chunks through a model whose routed experts stream
// through the expert cache: chunk after chunk through every layer loads a
// layer's experts again for each chunk once the cache cannot hold every
// layer's (Qwen4-35B-A3B Q8_0 on 24 GB: half of them — a 2500-token prompt
// read 122 GB through the PCIe bus). Layer after layer through every chunk
// loads each layer's experts once for the whole prompt instead: a pass is
// one layer over one chunk (lm_L0 … lm_L1), the residual of every chunk
// kept on the device between the layers (lm_store, count · xw floats). A
// layer's recurrent states, QSA keys and KV rows still see the chunks in
// order, so the result is the chunk-major prefill's. The output, and the
// MTP block's rows when it drafts, follow a chunk at a time.

// The most chunks whose experts run together. (NemoChonk: 512 experts, 10 a
// position; a chunk's picks need 400 tiles of 64 positions and fill a fifth of
// them, eight chunks' need 110 a chunk.)
: i LM_FLOW_GRP 8

// Slots a store of `nc` chunks takes: the chunks go round the blocks (one a
// projection), each block's from a line on.
@ __lm_store_slots LlmImpl m i nc → i {
    : i cb * * 4 LM_CHUNK . m xw
    // (and behind them what a flow needs: __lm_flow_room)
    : i area ? ( __lm_flow_ever m ) + 256 * 4 ( __lm_flow_area m nc ( __lm_flow_grp m nc ) ) 0
    : ~ i r 0
    : ~ i p 0
    ~ < p . m xp_np {
        : i sb ( vec_at [i] . . m xc stride p )
        : i ns / + + + * cb / + nc - . m xp_np 1 . m xp_np area 256 - sb 1 sb
        ? > ns r { = r ns } {}
        = p + p 1
    }
    ^ r
}

// The most slots a pass may borrow: half of those the experts have, and a
// layer's experts twice over left (one layer's are read while the last
// one's are replaced).
@ __lm_store_most LlmImpl m → i {
    : i room ( xc_room . m xc )
    : i a / room 2
    : i b - room * 2 . m n_expert
    ^ ? < a b a b
}

// The positions a layer-major prefill takes at once, in whole chunks: all
// of them when the expert cache can lend their store (each pass more reads
// every layer's experts again), else as many as it can, or as a quarter of
// the device's free memory holds — 0 when not even two chunks fit
// (chunk-major then).
@ __lm_lm_cap inout LlmImpl m i count → i {
    // (streamed matrices of a dense model: the pass saves their copies, and a
    // few chunks take longer to run than those)
    ? . . m ws on {
        : i most * WS_CHUNKS LM_CHUNK
        ^ ? < count most count most
    } {}
    : i most ( __lm_store_most m )
    : ~ i nc / + count - LM_CHUNK 1 LM_CHUNK
    ? > ( __lm_store_slots m nc ) most {
        // (the largest number that fits: slots only grow with it)
        : ~ i lo 0
        : ~ i hi nc
        ~ > - hi lo 1 {
            : i mid / + lo hi 2
            ? > ( __lm_store_slots m mid ) most { = hi mid } { = lo mid }
        }
        = nc lo
    } {}
    : i own ( __lm_store_own m )
    ? > own nc { = nc own } {}
    ? < nc 2 { ^ 0 } {}
    ^ ? < count * nc LM_CHUNK count * nc LM_CHUNK
}

// The chunks a buffer of the device's own holds: a quarter of what is free.
@ __lm_store_own inout LlmImpl m → i { ^ / / ( __lm_mem_free m ) 4 * * 4 LM_CHUNK . m xw }

// The store for `count` positions; F when the device failed.
@ __lm_store_take inout LlmImpl m i count → b {
    ( __lm_store_drop m )
    : i nc / + count - LM_CHUNK 1 LM_CHUNK
    : i r ? . . m xc on ( __lm_store_slots m nc ) 1
    ? & . . m xc on <= r ( __lm_store_most m ) {
        : i n . . m xc slots
        // (what they hold goes to RAM: the level has the room for it, or a
        // later prompt's will)
        ( __lm_ram_size m * . m n_moe . m n_expert r )
        ? ( __lm_xc_lend m - n r n ) {} { ^ F }
        = . . m xc tail r
        ^ T
    } {}
    = . m lm_store ( gk_dbuf_new . m kit * * nc LM_CHUNK . m xw GK_F32 )
    ^ ( gk_buf_ok . m lm_store )
}

// ── memory lent to others ───────────────────────────────────────────────

// Where buffers of need[k] floats go in the cache's last `r` slots: for each
// the block and the float it starts at, two numbers; empty when they do not
// fit. Each goes where most is left.
@ __lm_lend_lay LlmImpl m ( Vec i ) need i r → ( Vec i ) {
    : ( Vec i ) at ( vec_new [i] )
    : ( Vec i ) left ( vec_new [i] )
    : ( Vec i ) out ( vec_new [i] )
    : ~ i p 0
    ~ < p . m xp_np {
        : i a ( __lm_line / + * - . . m xc slots r ( vec_at [i] . . m xc stride p ) 3 4 )
        ( vec_push [i] at a )
        ( vec_push [i] left - ( gk_buf_len ( vec_at [GkBuf] . . m xc pool p ) ) a )
        = p + p 1
    }
    : ~ i k 0
    ~ < k ( vec_len [i] need ) {
        : i nf ( __lm_line ( vec_at [i] need k ) )
        : ~ i q 0
        = p 1
        ~ < p . m xp_np { ? > ( vec_at [i] left p ) ( vec_at [i] left q ) { = q p } {} = p + p 1 }
        ? > nf ( vec_at [i] left q ) { ^ ( vec_new [i] ) } {}
        ( vec_push [i] out q ) ( vec_push [i] out ( vec_at [i] at q ) )
        ( vec_set [i] at q + ( vec_at [i] at q ) nf )
        ( vec_set [i] left q - ( vec_at [i] left q ) nf )
        = k + k 1
    }
    ^ out
}

// The cache's last slots given up for such buffers, as few as hold them, and
// where each is; empty, and nothing given up, when the model streams no
// experts, they cannot spare as much, or the device failed.
@ __lm_lend inout LlmImpl m ( Vec i ) need → ( Vec i ) {
    : ~ ( Vec i ) lay ( vec_new [i] )
    ? | | ! . . m xc on ( __lm_split m ) == 0 ( vec_len [GkBuf] . . m xc pool ) { ^ lay } {}
    : b _s ( gk_sync . m kit )
    ( __lm_store_drop m )
    // (the fewest slots they fit in: from what their bytes ask for)
    : ~ i sum 0
    : ~ i k 0
    ~ < k ( vec_len [i] need ) { = sum + sum * 4 ( vec_at [i] need k ) = k + k 1 }
    : ~ i per 0
    = k 0
    ~ < k . m xp_np { = per + per ( vec_at [i] . . m xc stride k ) = k + k 1 }
    : i most ( __lm_store_most m )
    : ~ i r + / sum per 1
    ~ & == 0 ( vec_len [i] lay ) <= r most {
        = lay ( __lm_lend_lay m need r )
        ? == 0 ( vec_len [i] lay ) { = r + r 1 } {}
    }
    ? == 0 ( vec_len [i] lay ) { ^ lay } {}
    : i n . . m xc slots
    ( __lm_ram_size m * . m n_moe . m n_expert r )
    ? ( __lm_xc_lend m - n r n ) {} { ^ ( vec_new [i] ) }
    = . . m xc tail r
    ? ( _lm_verbose ) {
        : String vm ( string_from `[nurllama] ` )
        ( string_push_int vm r )
        ( string_push_str vm ` expert slots lent: ` )
        ( string_push_int vm / sum 1048576 )
        ( string_push_str vm ` MiB` )
        ( nurl_eprintln ( string_data vm ) )
    } {}
    ^ lay
}

@ __lm_lent LlmImpl m ( Vec i ) need ( Vec i ) lay → ( Vec GkBuf ) {
    : ( Vec GkBuf ) out ( vec_new [GkBuf] )
    : ~ i k 0
    ~ < k ( vec_len [i] need ) {
        ( vec_push [GkBuf] out ( gk_buf_view ( vec_at [GkBuf] . . m xc pool ( vec_at [i] lay * 2 k ) ) ( vec_at [i] lay + * 2 k 1 ) ( vec_at [i] need k ) ) )
        = k + k 1
    }
    ^ out
}

// Device memory for somebody else for a while (a vision tower's work,
// vision.nu): a buffer of need[k] floats for every k, from the end of the
// expert cache, as a prompt's residuals have it — the experts there move into
// colder slots or to RAM. None when the model streams no experts or they
// cannot spare as much. llm_lend_back ends it, and an evaluation would: the
// caller keeps the model to itself between the two.
@ llm_lend Llm h ( Vec i ) need → ( Vec GkBuf ) {
    ? == 0 ( vec_len [i] need ) { ^ ( vec_new [GkBuf] ) } {}
    : ~ ( Vec i ) lay ( vec_new [i] )
    ( __lm_with h \ inout LlmImpl m → v { = lay ( __lm_lend m need ) } )
    ? == 0 ( vec_len [i] lay ) { ^ ( vec_new [GkBuf] ) } {}
    : i _g ( locked_take [i] g_lm_gpu )
    : ( Vec GkBuf ) r ( locked_apply [LlmImpl ( Vec GkBuf )] . h l \ inout LlmImpl m → ( Vec GkBuf ) { ^ ( __lm_lent m need lay ) } )
    ( locked_restore [i] g_lm_gpu 0 )
    ^ r
}

// The buffers are the cache's again.
@ llm_lend_back Llm h sink ( Vec GkBuf ) lent → v {
    ? == 0 ( vec_len [GkBuf] lent ) { ^ } {}
    ( __lm_with h \ inout LlmImpl m → v {
        // (what the borrower launched is over before an expert goes there)
        : b _s ( gk_sync . m kit )
        ( __lm_store_drop m )
    } )
}

@ __lm_store_on LlmImpl m → b { ^ | > . . m xc tail 0 ( gk_buf_ok . m lm_store ) }

@ __lm_store_drop inout LlmImpl m → v {
    ? > . . m xc tail 0 {
        ( xc_return . m xc - . . m xc slots . . m xc tail . . m xc slots )
        = . . m xc tail 0
    } {}
    ? ( gk_buf_ok . m lm_store ) { = . m lm_store ( gk_buf_none GK_F32 ) } {}
}

// The rows of the store's positions c … c + n − 1 (of one chunk).
@ __lm_store_at LlmImpl m i c i n → GkBuf {
    : i xw . m xw
    ? ( gk_buf_ok . m lm_store ) { ^ ( gk_buf_view . m lm_store * c xw * n xw ) } {}
    : i ci / c LM_CHUNK
    : i p % ci . m xp_np
    ^ ( gk_buf_view ( vec_at [GkBuf] . . m xc pool p ) + ( __lm_store_base m p ) * * / ci . m xp_np LM_CHUNK xw * n xw )
}

// Where the lent slots start in block `p`, in floats.
@ __lm_store_base LlmImpl m i p → i {
    ^ ( __lm_line / + * - . . m xc slots . . m xc tail ( vec_at [i] . . m xc stride p ) 3 4 )
}

// Does a prefill of `count` positions go layer-major?
@ __lm_lm_on inout LlmImpl m i count → b {
    ? | | . m mla ( __lm_split m ) ! | . . m xc on . . m ws on { ^ F } {}
    // (NURLLAMA_LAYER_MAJOR=0: chunk after chunk, as any other model)
    ?? ( env_get `NURLLAMA_LAYER_MAJOR` ) { T v → { ? ( nurl_str_eq ( string_data v ) `0` ) { ^ F } {} } F → {} }
    ? <= count LM_CHUNK { ^ F } {}
    ^ > ( __lm_lm_cap m count ) 0
}

// ── a layer's experts for a whole prompt (experts.nu: XcFlow) ───────────

// What goes over the bus at once, and how much of it is under way: enough
// that the bus does not wait for the host, little enough that a batch the
// disk has delivered does not queue long.
: i LM_FLOW_PER 8

: i LM_FLOW_DEPTH 4

// Copies out go in batches of so many.
: i LM_FLOW_SAVE 16

// Experts the file is read for at once — a batch, a buffer each: small, so
// that the first chunk's are not in one that ends with the last chunk's.
: i LM_FLOW_READ 8

// The most chunks whose mixers run before their experts do
// (NURLLAMA_EXPERT_WINDOW: another number).
: i LM_FLOW_WIN 32

// Does this model's prefill load a layer's experts so, where there is room?
// The router reads the residual before the mixer (nemochonk) or what the mixer
// leaves of it (__lm_flow_behind), and the grouped GEMM takes the slots.
@ __lm_flow_ever LlmImpl m → b {
    ? & & & | . . m nc on ( __lm_flow_behind m ) . . m xc on . . m xc batched > . m xp_np 1 {} { ^ F }
    ^ & ( gk_buf_ok . . m xc esld ) ( __lm_xp_sorted m ( __lm_xp_pools m ) )
}

// Does the router read what its layer's mixer leaves (qwen4exp)? The picks are known a window of chunks at a time then, once their mixers
// have run: the window's experts load and run after them, as nemochonk's do
// for the whole pass.
@ __lm_flow_behind LlmImpl m → b { ^ . m q4 }

// … and layer L's?
@ __lm_flow_can LlmImpl m i L → b { ^ & & | > L 0 ( __lm_flow_behind m ) ( __lm_is_moe m L ) > . . . m xc flow grp 0 }

// The chunks that share their rounds in a pass of `nc`: no more than have
// their mixers run before their experts (__lm_flow_win), nor than K, for a
// round has room for a chunk's picks, and one expert's of the whole group — a
// pick a position at most — must fit it.
@ __lm_flow_grp LlmImpl m i nc → i {
    : i k . m n_expert_used
    : i w ( __lm_flow_win m nc )
    : i g ? < w LM_FLOW_GRP w LM_FLOW_GRP
    ^ ? < g k g k
}

// The most chunks whose mixers run before their experts do.
@ __lm_flow_win LlmImpl m i nc → i {
    : i w ( __lm_env_int `NURLLAMA_EXPERT_WINDOW` LM_FLOW_WIN )
    ^ ? | < w 1 > w nc nc w
}

// A flow's buffers for a pass of `nc` chunks, `grp` of them a group, are in
// two pieces: a group's outputs, and all the others. The floats of the larger.
@ __lm_flow_area LlmImpl m i nc i grp → i {
    : i a ( __lm_line * * * grp LM_CHUNK . m n_expert_used . m moe_d )
    : ~ i b 0
    : ( Vec i ) sz ( __lm_flow_sizes m nc grp )
    : ~ i k 0
    ~ < k ( vec_len [i] sz ) { = b + b ( __lm_line ( vec_at [i] sz k ) ) = k + k 1 }
    ^ ? > a b a b
}

// The floats of these others: the experts' input of a window, the picks'
// weights, the picks, the rounds' order, their tables, a short chunk's map,
// the injection weights of a window. The picks are the pass's, or a window's.
@ __lm_flow_sizes LlmImpl m i nc0 i grp → ( Vec i ) {
    : i pk * LM_CHUNK . m n_expert_used
    : ( Vec i ) sz ( vec_new [i] )
    // (whole groups, the last one not full: never less for more chunks, which
    // __lm_lm_cap's search goes by)
    : i w * grp / + ( __lm_flow_win m nc0 ) - grp 1 grp
    : i nc ? ( __lm_flow_behind m ) w nc0
    ( vec_push [i] sz * * w LM_CHUNK . m moe_d )
    ( vec_push [i] sz * nc pk )
    ( vec_push [i] sz * * 2 nc pk )
    ( vec_push [i] sz * * 2 nc pk )
    // (3 numbers an expert and 2 a round; two rounds one after another hold
    // more picks than one has room for, but where those the device had end)
    ( vec_push [i] sz * * 2 / + nc - grp 1 grp + * 3 . m n_expert * 8 + grp 2 )
    ( vec_push [i] sz * 2 pk )
    ( vec_push [i] sz ? ( __lm_flow_behind m ) * * w LM_CHUNK . m hc 0 )
    ^ sz
}

// Room for a flow over the pass's `count` positions: behind the store in the
// slots lent for it, or in buffers of its own — for fewer chunks a group, if
// that is what fits. None: `grp` stays 0.
@ __lm_flow_room inout LlmImpl m i count → v {
    ? ( __lm_flow_ever m ) {} { ^ }
    : i nc / + count - LM_CHUNK 1 LM_CHUNK
    : b lent > . . m xc tail 0
    : ~ i grp ( __lm_flow_grp m nc )
    ~ > grp 0 {
        : i n ( __lm_flow_area m nc grp )
        : ( Vec GkBuf ) mem ( vec_new [GkBuf] )
        : ~ i p 0
        ~ < p 2 {
            ( vec_push [GkBuf] mem ? lent ( gk_buf_view ( vec_at [GkBuf] . . m xc pool p ) ( __lm_line + ( __lm_store_base m p ) * * / + nc - . m xp_np 1 . m xp_np LM_CHUNK . m xw ) n ) ( gk_dbuf_new . m kit n GK_F32 ) )
            = p + p 1
        }
        ? & ( gk_buf_ok ( vec_at [GkBuf] mem 0 ) ) ( gk_buf_ok ( vec_at [GkBuf] mem 1 ) ) {
            ( __lm_flow_carve m mem nc grp )
            ^
        } {}
        = grp ? lent 0 / grp 2
    }
}

@ __lm_flow_carve inout LlmImpl m sink ( Vec GkBuf ) mem i nc i grp → v {
    : ( Vec i ) sz ( __lm_flow_sizes m nc grp )
    : ( Vec i ) at ( vec_new [i] )
    : ~ i a 0
    : ~ i k 0
    ~ < k ( vec_len [i] sz ) { ( vec_push [i] at a ) = a + a ( __lm_line ( vec_at [i] sz k ) ) = k + k 1 }
    : GkBuf b ( mem_dup ( vec_at [GkBuf] mem 1 ) )
    : i pk * LM_CHUNK . m n_expert_used
    = . . . m xc flow down ( gk_buf_view ( vec_at [GkBuf] mem 0 ) 0 * * grp pk . m moe_d )
    = . . . m xc flow lat ( gk_buf_view b 0 ( vec_at [i] sz 0 ) )
    // (whole groups: no more than the window has, or the pass's last not full)
    : i w ( __lm_flow_win m nc )
    = . . . m xc flow win * grp ? < w nc / w grp / + w - grp 1 grp
    = . . . m xc flow wts ( gk_buf_view b ( vec_at [i] at 1 ) ( vec_at [i] sz 1 ) )
    = . . . m xc flow ids ( gk_buf_view_as b * 4 ( vec_at [i] at 2 ) ( vec_at [i] sz 1 ) GK_I64 )
    = . . . m xc flow perm ( gk_buf_view_as b * 4 ( vec_at [i] at 3 ) ( vec_at [i] sz 1 ) GK_I64 )
    = . . . m xc flow tab ( gk_buf_view_as b * 4 ( vec_at [i] at 4 ) / ( vec_at [i] sz 4 ) 2 GK_I64 )
    = . . . m xc flow map ( gk_buf_view_as b * 4 ( vec_at [i] at 5 ) pk GK_I64 )
    ? ( __lm_flow_behind m ) { = . . . m xc flow inj ( gk_buf_view b ( vec_at [i] at 6 ) ( vec_at [i] sz 6 ) ) } {}
    = . . . m xc flow grp grp
    = . . . m xc flow mem mem
}

// Layer L's picks for the pass's `count` positions, read off the residuals in
// the store: launched.
@ __lm_flow_route inout LlmImpl m i L i count → b {
    : GpuKit kit . m kit
    : i ne . m n_embd
    : i nx . m n_expert
    : i K . m n_expert_used
    : GkBuf w ( mem_dup ( vec_at [GkBuf] . . m nc hcw L ) )
    : ~ ( Vec GkLaunch ) p ( vec_new [GkLaunch] )
    : ~ b ok T
    : ~ i c 0
    ~ & ok < c count {
        : i n ? < - count c LM_CHUNK - count c LM_CHUNK
        = ok ( lk_hc_read kit ( __lm_store_at m c n ) w ( __lm_nc_at m NC_READ_M ) ( vec_at [GkBuf] . m moe_pre_norm L ) . m xnd ne . m hc . m eps n p )
        = ok & ok ( __lm_mv m ( vec_at [LmW] . m gate_inp L ) 0 . m xnd 0 . m rlogitsd nx ne n p )
        = ok & ok ( __lm_route_dev m L n p )
        = ok & ok ( lk_copy_i kit . m moe_expid ( gk_buf_view . . . m xc flow ids * c K * n K ) * n K p )
        = ok & ok ( lk_copyat kit . . . m xc flow wts . m moe_wts * c K * n K p )
        = c + c n
    }
    ^ & ok ( lk_run p )
}

// The router behind a chunk's mixer: its picks and their weights, which
// moe_expid and moe_wts are views of the flow's own for (__lm_lm_chunks).
@ __lm_flow_picks inout LlmImpl m inout ( Vec GkLaunch ) p i L i count → b {
    : b ok ( __lm_mv m ( vec_at [LmW] . m gate_inp L ) 0 . m xnd 0 . m rlogitsd . m n_expert . m n_embd count p )
    ^ & ok ( __lm_route_dev m L count p )
}

// For each of the slots `ss`: the place in RAM its expert is to be copied to
// before the slot is written, or -1 — it has a copy, or gets none.
@ __lm_flow_places inout LlmImpl m ( Vec i ) ss → ( Vec i ) {
    : ( Vec i ) sp ( __lm_ram_places m ss F )
    : ( Vec i ) at ( vec_zeroed [i] . . m xc slots )
    : ~ i j 0
    ~ < j ( vec_len [i] sp ) {
        : b _a ( vec_set [i] at ( vec_at [i] sp j ) + 1 ( vec_at [i] sp + j 1 ) )
        = j + j 2
    }
    : ( Vec i ) out ( vec_new [i] )
    = j 0
    ~ < j ( vec_len [i] ss ) { ( vec_push [i] out - ( vec_at [i] at ( vec_at [i] ss j ) ) 1 ) = j + j 1 }
    ^ out
}

// The first `n` transfers out are over. F: one of them failed.
@ __lm_ram_over LlmImpl m i n → b {
    : ~ b ok T
    : ~ i j 0
    ~ & < j n < j ( vec_len [GkXfer] . . . m xc ram wb ) {
        ?? ( vec_get [GkXfer] . . . m xc ram wb j ) { T x → { = ok & ( gk_xfer_wait x ) ok } F → {} }
        = j + j 1
    }
    ^ ok
}

// A flow of layer L's: nothing wanted yet, nothing on its way.
@ __lm_flow_open inout LlmImpl m i L → v {
    ( __lm_ram_join m )
    ( xc_next_pass . m xc )
    = . . . m xc flow on F
    = . . . m xc flow ok T
    = . . . m xc flow L L
    = . . . m xc flow chunk 0
    ( vec_clear [i] . . . m xc flow es ) ( vec_clear [i] . . . m xc flow ss ) ( vec_clear [i] . . . m xc flow sv )
    ( vec_clear [i] . . . m xc flow fe ) ( vec_clear [i] . . . m xc flow fs ) ( vec_clear [i] . . . m xc flow fv )
    = . . . m xc flow sent 0
    = . . . m xc flow got 0
    = . . . m xc flow asked 0
    = . . . m xc flow left 0
    = . . . m xc flow read 0
    ( vec_clear [GpuMark] . . . m xc flow from )
}

// Slots `sl` given to experts `es` from RAM, then `fe` from the file: what the
// slots hold and RAM has not got goes there first, in their order.
@ __lm_flow_slots inout LlmImpl m ( Vec i ) sl ( Vec i ) es ( Vec i ) fe → v {
    : GpuKit kit . m kit
    : i nr ( vec_len [i] es )
    : ~ i j 0
    ~ < j nr { ( xc_ram_wanted . m xc + * . . . m xc flow L . m n_expert ( vec_at [i] es j ) ) = j + j 1 }
    = j 0
    ~ < j ( vec_len [i] sl ) { ( xc_pin . m xc ( vec_at [i] sl j ) ) = j + j 1 }
    : GpuMark from ( gk_mark kit )
    : ( Vec i ) at ( __lm_flow_places m sl )
    : i wb0 ( vec_len [GkXfer] . . . m xc ram wb )
    : ~ ( Vec GkPinCopy ) dns ( vec_new [GkPinCopy] )
    : ~ i nd 0
    = j 0
    ~ < j ( vec_len [i] sl ) {
        : i s ( vec_at [i] sl j )
        : i pl ( vec_at [i] at j )
        ? >= pl 0 {
            ( __lm_ram_out m s pl dns )
            = nd + nd 1
            ? == % nd LM_FLOW_SAVE 0 {
                : ( Vec GkPinCopy ) out ( mem_replace [( Vec GkPinCopy )] dns ( vec_new [GkPinCopy] ) )
                ( vec_push [GkXfer] . . . m xc ram wb ( gk_xfer_after kit from ( vec_new [GkPinCopy] ) out ) )
            } {}
        } {}
        : i over + wb0 / + nd - LM_FLOW_SAVE 1 LM_FLOW_SAVE
        ( vec_push [i] ? < j nr . . . m xc flow ss . . . m xc flow fs s )
        ( vec_push [i] ? < j nr . . . m xc flow sv . . . m xc flow fv over )
        ( xc_vacate . m xc s )
        = j + j 1
    }
    ? != % nd LM_FLOW_SAVE 0 { ( vec_push [GkXfer] . . . m xc ram wb ( gk_xfer_after kit from ( vec_new [GkPinCopy] ) dns ) ) } {}
    ( vec_extend [i] . . . m xc flow es es )
    ( vec_extend [i] . . . m xc flow fe fe )
    ( vec_clear [GpuMark] . . . m xc flow from )
    ( vec_push [GpuMark] . . . m xc flow from from )
}

// Before the mixers of a window of `count` positions run, where the router
// comes behind them: the experts the picks will most likely want, on their way
// from RAM while the mixers leave the bus idle (xc_expected).
@ __lm_flow_early inout LlmImpl m i L i count → v {
    : ( Vec i ) es ( xc_expected . m xc L count )
    : ( Vec i ) vs ( xc_victims . m xc ( vec_len [i] es ) )
    ? == ( vec_len [i] vs ) 0 { ^ } {}
    : b _t ( vec_truncate [i] es ( vec_len [i] vs ) )
    ( __lm_flow_slots m ( xc_clean_first . m xc vs ) es ( vec_new [i] ) )
    = . . m xc early + . . m xc early ( vec_len [i] es )
    ~ ( __lm_flow_send m ( vec_len [i] es ) F ) {}
}

// Layer L's picks — read off the residuals, or left by the window's routers —
// and what they need on its way, but for what is already (__lm_flow_early). F,
// and nothing more was begun: the chunks load their experts one after another,
// as they come.
@ __lm_flow_begin inout LlmImpl m i L i count → b {
    : GpuKit kit . m kit
    : i nx . m n_expert
    : i K . m n_expert_used
    ? | ( __lm_flow_behind m ) ( __lm_flow_route m L count ) {} { ^ F }
    : ( Vec i ) ids ( vec_zeroed [i] * count K )
    ? ( gk_dbuf_download_i kit ( gk_buf_view . . . m xc flow ids 0 * count K ) ids ) {} { ^ F }
    = . . m xc asks + . . m xc asks 1
    // the experts wanted, in the order the chunks come to need them, and how
    // many of them each chunk waits for
    : ( Vec i ) esl ( vec_new [i] )
    : ~ i e 0
    ~ < e nx { ( vec_push [i] esl -1 ) = e + e 1 }
    // (those on their way come first)
    : i ne ( vec_len [i] . . . m xc flow es )
    : ~ i early 0
    = e 0
    ~ < e ne { : b _e ( vec_set [i] esl ( vec_at [i] . . . m xc flow es e ) ( vec_at [i] . . . m xc flow ss e ) ) = e + e 1 }
    : ( Vec i ) es ( vec_new [i] )
    : ( Vec i ) fe ( vec_new [i] )
    : ( Vec i ) need ( vec_new [i] )
    : ( Vec i ) seen ( vec_zeroed [i] nx )
    : ~ i uses 0
    : ~ i c 0
    ~ < c count {
        : i n ? < - count c LM_CHUNK - count c LM_CHUNK
        : ( Vec i ) picks ( vec_zeroed [i] nx )
        : ~ i a * c K
        : i a1 * + c n K
        ~ < a a1 {
            : i x ( vec_at [i] ids a )
            : i had ( vec_at [i] picks x )
            : b _p ( vec_set [i] picks x + had 1 )
            ? == had 0 {
                = uses + uses 1
                ? == ( vec_at [i] seen x ) 0 {
                    : b _s ( vec_set [i] seen x 1 )
                    : i key + * L nx x
                    : i s ( vec_at [i] . . m xc at key )
                    ? >= ( vec_at [i] esl x ) 0 { = early + early 1 } ? >= s 0 {
                        ( _xc_use . m xc s )
                        : b _e ( vec_set [i] esl x s )
                    } { ? >= ( xc_ram_at . m xc key ) 0 { ( vec_push [i] es x ) } { ( vec_push [i] fe x ) } }
                } {}
            } {}
            = a + a 1
        }
        ( vec_push [i] need + ne ( vec_len [i] es ) )
        ( vec_push [i] need ( vec_len [i] fe ) )
        ( xc_count . m xc L picks n )
        = c + c n
    }
    : i nr ( vec_len [i] es )
    : i nf ( vec_len [i] fe )
    // slots for all of them: those with nothing to copy out for the first
    // ones needed, those of the file's — the last to arrive — from the end
    : ( Vec i ) vs ( xc_victims . m xc + nr nf )
    ? < ( vec_len [i] vs ) + nr nf { ^ F } {}
    : ( Vec i ) sl ( xc_clean_first . m xc vs )
    : ~ i j 0
    ~ < j + nr nf {
        : b _e ( vec_set [i] esl ? < j nr ( vec_at [i] es j ) ( vec_at [i] fe - j nr ) ( vec_at [i] sl j ) )
        = j + j 1
    }
    // (the kernels read the slots off these tables: without them, nothing)
    : ( Vec i ) all ( vec_clone [i] . . . m xc flow es )
    ( vec_extend [i] all es )
    ? & ( __lm_flow_plan m ids esl all fe count ) ( gk_dbuf_upload_i kit . . m xc esld esl ) {} { ^ F }
    = . . m xc hits - + . . m xc hits uses + + nr nf early
    ( __lm_flow_slots m sl es fe )
    = . . . m xc flow need need
    = . . . m xc flow on T
    // (a file that is read through the mapping: now, as ever)
    ? & > nf 0 ! ( __lm_xd_can m L ) { ( __lm_flow_mapped m ) } {}
    ~ ( __lm_flow_send m LM_FLOW_DEPTH F ) {}
    ^ T
}

// Something of the layer's failed, `why`: __lm_flow_mend sees to it.
@ __lm_flow_bad inout LlmImpl m i why → v {
    ? . . . m xc flow ok { = . . . m xc flow why why } {}
    = . . . m xc flow ok F
}

// The file's experts, read through the mapping.
@ __lm_flow_mapped inout LlmImpl m → v {
    : i L . . . m xc flow L
    : ( Vec i ) es ( mem_dup . . . m xc flow fe )
    : ( Vec i ) ss ( mem_dup . . . m xc flow fs )
    : i n ( vec_len [i] es )
    ? ( __lm_ram_over m ( vec_len [GkXfer] . . . m xc ram wb ) ) {} { ( __lm_flow_bad m XC_BAD_OUT ) }
    ( __lm_ram_join m )
    ? & . . . m xc flow ok ( __lm_xp_fill m L es ss ) {
        : ~ i j 0
        ~ < j n { ( xc_bind . m xc ( vec_at [i] ss j ) + * L . m n_expert ( vec_at [i] es j ) ) = j + j 1 }
        = . . . m xc flow asked n
        = . . . m xc flow left n
        = . . . m xc flow read n
    } { ( __lm_flow_bad m XC_BAD_LOAD ) }
}

// Something more on its way, if there is room (`depth` batches at most are)
// and it is ready: a batch the disk has delivered, else the next from RAM.
// `wait`: nothing is under way — the disk is waited for. F when nothing was
// sent.
@ __lm_flow_send inout LlmImpl m i depth b wait → b {
    : i L . . . m xc flow L
    ? & . . . m xc flow ok < ( vec_len [GkXfer] . . . m xc flow fx ) depth {} { ^ F }
    // (a buffer a batch, the one on its way over the bus included)
    : i nfe ( vec_len [i] . . . m xc flow fe )
    : i nb ( vec_len [GpuPinned] . . . m xc xd buf )
    ~ & < . . . m xc flow asked nfe < + ( vec_len [XcRead] . . . m xc flow rd ) ( vec_len [XcLand] . . . m xc flow up ) nb {
        : i a0 . . . m xc flow asked
        : ( Vec i ) b ( vec_new [i] )
        ~ & < + a0 ( vec_len [i] b ) nfe < ( vec_len [i] b ) LM_FLOW_READ { ( vec_push [i] b ( vec_at [i] . . . m xc flow fe + a0 ( vec_len [i] b ) ) ) }
        ( vec_push [XcRead] . . . m xc flow rd ( __lm_xd_begin m L b % / a0 LM_FLOW_READ nb ) )
        = . . . m xc flow asked + a0 ( vec_len [i] b )
    }
    ? & > ( vec_len [XcRead] . . . m xc flow rd ) 0 == ( vec_len [XcLand] . . . m xc flow up ) 0 {
        : b over ?? ( vec_get [XcRead] . . . m xc flow rd 0 ) { T r → ( gpu_pinned_read_over . r r ) F → F }
        ? | over & wait == . . . m xc flow sent ( vec_len [i] . . . m xc flow es ) {
            ?? ( vec_remove [XcRead] . . . m xc flow rd 0 ) { T r → { ^ ( __lm_flow_file m r ) } F → {} }
        } {}
    } {}
    : i j0 . . . m xc flow sent
    : i n0 - ( vec_len [i] . . . m xc flow es ) j0
    : i n ? < n0 LM_FLOW_PER n0 LM_FLOW_PER
    ? < n 1 { ^ F } {}
    ? ( __lm_ram_over m ( vec_at [i] . . . m xc flow sv - + j0 n 1 ) ) {} { ( __lm_flow_bad m XC_BAD_OUT ) }
    : ( Vec GkPinCopy ) ups ( vec_new [GkPinCopy] )
    : ~ i j j0
    ~ < j + j0 n {
        ( __lm_ram_pair m ( vec_at [i] . . . m xc flow ss j ) ( xc_ram_at . m xc + * L . m n_expert ( vec_at [i] . . . m xc flow es j ) ) ups )
        = j + j 1
    }
    = . . . m xc flow sent + j0 n
    = . . . m xc ram ins + . . . m xc ram ins n
    = . . m xc load_bytes + . . m xc load_bytes * n . . . m xc ram per
    ( __lm_flow_go m 0 ups n )
    ^ T
}

// `ups` on their way behind mark `k` (n experts from RAM, 0: the file's).
@ __lm_flow_go inout LlmImpl m i k sink ( Vec GkPinCopy ) ups i n → v {
    : GpuMark from ( gpu_mark_share ( vec_at [GpuMark] . . . m xc flow from k ) )
    ( vec_push [GkXfer] . . . m xc flow fx ( gk_xfer_after . m kit from ups ( vec_new [GkPinCopy] ) ) )
    ( vec_push [i] . . . m xc flow fn n )
}

// Batch `r` of the file's, read, on its way: onto the stage, once the repacks
// of the last one are done with it.
@ __lm_flow_file inout LlmImpl m XcRead r → b {
    : i n ( vec_len [i] . r es )
    : i j0 . . . m xc flow left
    ? ( __lm_ram_over m ( vec_at [i] . . . m xc flow fv - + j0 n 1 ) ) {} { ( __lm_flow_bad m XC_BAD_OUT ) }
    : ( Vec i ) ss ( vec_new [i] )
    : ~ i j j0
    ~ < j + j0 n { ( vec_push [i] ss ( vec_at [i] . . . m xc flow fs j ) ) = j + j 1 }
    : ( Vec GkPinCopy ) ups ( vec_new [GkPinCopy] )
    : ~ ( Vec GkLaunch ) rp ( vec_new [GkLaunch] )
    ? & ( __lm_xd_got r ) ( __lm_xd_place m r ss ups rp ) {} {
        ( __lm_flow_bad m XC_BAD_FILE )
        ^ F
    }
    = . . . m xc flow left + j0 n
    ( vec_push [XcLand] . . . m xc flow up @ XcLand { . r L ( mem_dup . r es ) ss rp } )
    ( __lm_flow_go m - ( vec_len [GpuMark] . . . m xc flow from ) 1 ups 0 )
    ^ T
}

// What went first is there: its experts are bound.
@ __lm_flow_land inout LlmImpl m → v {
    : i nx . m n_expert
    : i L . . . m xc flow L
    : i n ?? ( vec_remove [i] . . . m xc flow fn 0 ) { T x → x F → 0 }
    : b ok ?? ( vec_remove [GkXfer] . . . m xc flow fx 0 ) { T x → ( gk_xfer_wait x ) F → F }
    ? ok {} {
        ( __lm_flow_bad m XC_BAD_UP )
        ^
    }
    ? > n 0 {
        : i j0 . . . m xc flow got
        : ~ i j j0
        ~ < j + j0 n {
            ( xc_bind . m xc ( vec_at [i] . . . m xc flow ss j ) + * L nx ( vec_at [i] . . . m xc flow es j ) )
            = j + j 1
        }
        = . . . m xc flow got + j0 n
        ^
    } {}
    ?? ( vec_pop [XcLand] . . . m xc flow up ) {
        T u → {
            ? ( lk_run . u rp ) {} {
                ( __lm_flow_bad m XC_BAD_UP )
                ^
            }
            : b _t ( vec_truncate [GpuMark] . . . m xc flow from 1 )
            ( vec_push [GpuMark] . . . m xc flow from ( gk_mark . m kit ) )
            : i m1 ( vec_len [i] . u es )
            : ~ i j 0
            ~ < j m1 {
                ( xc_bind . m xc ( vec_at [i] . u ss j ) + * L nx ( vec_at [i] . u es j ) )
                = j + j 1
            }
            = . . . m xc flow read + . . . m xc flow read m1
            = . . . m xc xd queued + . . . m xc xd queued m1
        }
        F → { ( __lm_flow_bad m XC_BAD_UP ) }
    }
}

// The first `nr` experts from RAM and `nf` from the file are in their slots
// (F: one could not be loaded), and the ones after them on their way.
@ __lm_flow_until inout LlmImpl m i nr i nf → b {
    : i t0 ( monotonic_ns )
    ~ & . . . m xc flow ok | < . . . m xc flow got nr < . . . m xc flow read nf {
        ~ ( __lm_flow_send m LM_FLOW_DEPTH F ) {}
        ? > ( vec_len [GkXfer] . . . m xc flow fx ) 0 { ( __lm_flow_land m ) } { ? ( __lm_flow_send m LM_FLOW_DEPTH T ) {} { ( __lm_flow_bad m XC_BAD_UP ) } }
    }
    : ~ b ok . . . m xc flow ok
    ? ok { ~ ( __lm_flow_send m LM_FLOW_DEPTH F ) {} } { = ok ( __lm_flow_mend m ) }
    = . . m xc load_ns + . . m xc load_ns - ( monotonic_ns ) t0
    ^ ok
}

// Everything that was sent for is in its slot.
@ __lm_flow_all inout LlmImpl m → b { ^ ( __lm_flow_until m ( vec_len [i] . . . m xc flow es ) ( vec_len [i] . . . m xc flow fe ) ) }

// A copy or a read failed: what is not in its slot is loaded one after
// another, which tells why it cannot be.
@ __lm_flow_mend inout LlmImpl m → b {
    : i L . . . m xc flow L
    : String bm ( string_from `nurllama: layer ` )
    ( string_push_int bm L )
    : i why . . . m xc flow why
    ( string_push_str bm ? == why XC_BAD_OUT `: a copy of an expert to RAM failed` ? == why XC_BAD_FILE `: reading an expert from the file failed` ? == why XC_BAD_LOAD `: loading experts through the file's mapping failed` `: copying an expert to the device failed` )
    ( string_push_str bm ` — the ones still missing are loaded one after another` )
    ( nurl_eprintln ( string_data bm ) )
    ( __lm_flow_quiet m )
    ( __lm_ram_join m )
    : ( Vec i ) es ( vec_new [i] )
    : ( Vec i ) ss ( vec_new [i] )
    : ~ i j . . . m xc flow got
    ~ < j ( vec_len [i] . . . m xc flow es ) {
        ( vec_push [i] es ( vec_at [i] . . . m xc flow es j ) )
        ( vec_push [i] ss ( vec_at [i] . . . m xc flow ss j ) )
        = j + j 1
    }
    = j . . . m xc flow read
    ~ < j ( vec_len [i] . . . m xc flow fe ) {
        ( vec_push [i] es ( vec_at [i] . . . m xc flow fe j ) )
        ( vec_push [i] ss ( vec_at [i] . . . m xc flow fs j ) )
        = j + j 1
    }
    ? ( __lm_xp_fill m L es ss ) {} { ^ F }
    = j 0
    ~ < j ( vec_len [i] es ) { ( xc_bind . m xc ( vec_at [i] ss j ) + * L . m n_expert ( vec_at [i] es j ) ) = j + j 1 }
    = . . . m xc flow got ( vec_len [i] . . . m xc flow es )
    = . . . m xc flow sent . . . m xc flow got
    = . . . m xc flow read ( vec_len [i] . . . m xc flow fe )
    = . . . m xc flow asked . . . m xc flow read
    = . . . m xc flow left . . . m xc flow read
    = . . . m xc flow ok T
    ^ T
}

// Nothing of the layer's is under way any more.
@ __lm_flow_quiet inout LlmImpl m → v {
    ( vec_clear [GkXfer] . . . m xc flow fx )
    ( vec_clear [i] . . . m xc flow fn )
    ( vec_clear [XcRead] . . . m xc flow rd )
    ( vec_clear [XcLand] . . . m xc flow up )
}

// The layer is over, or was given up.
@ __lm_flow_end inout LlmImpl m → v {
    ( __lm_flow_quiet m )
    = . . . m xc flow on F
}

// The rounds of the pass's groups: per group, the experts its chunks picked,
// those the device had first, then the others as they come (`es`, `fe`), in
// rounds of LM_CHUNK · K picks — the room there is for hidden rows; `esl`
// their slots. A chunk too short for the GEMM is in none.
@ __lm_flow_plan inout LlmImpl m ( Vec i ) ids ( Vec i ) esl ( Vec i ) es ( Vec i ) fe i count → b {
    : i nx . m n_expert
    : i K . m n_expert_used
    : i tn ( lk_gemm_experts_tn . m kit )
    : i room * LM_CHUNK K
    : i gp * . . . m xc flow grp LM_CHUNK
    : i tail % count LM_CHUNK
    : i whole ? & > tail 0 < tail ( lk_gemm_min ) - count tail count
    // (when an expert comes: 0 it is there, k + 1 the k-th of `es`, − k − 1
    // of `fe`)
    : ( Vec i ) when ( vec_zeroed [i] nx )
    : ~ i j 0
    ~ < j ( vec_len [i] es ) { : b _a ( vec_set [i] when ( vec_at [i] es j ) + j 1 ) = j + j 1 }
    = j 0
    ~ < j ( vec_len [i] fe ) { : b _a ( vec_set [i] when ( vec_at [i] fe j ) - - 0 j 1 ) = j + j 1 }
    : ( Vec i ) order ( vec_new [i] )
    = j 0
    ~ < j nx { ? & == ( vec_at [i] when j ) 0 >= ( vec_at [i] esl j ) 0 { ( vec_push [i] order j ) } {} = j + j 1 }
    : i here ( vec_len [i] order )
    ( vec_extend [i] order es )
    ( vec_extend [i] order fe )
    : ( Vec i ) perm ( vec_zeroed [i] * whole K )
    : ( Vec i ) tab ( vec_new [i] )
    ( vec_clear [i] . . . m xc flow rnd )
    ( vec_clear [i] . . . m xc flow rnd0 )
    : ~ i g0 0
    ~ < g0 count {
        ( vec_push [i] . . . m xc flow rnd0 / ( vec_len [i] . . . m xc flow rnd ) XC_RND )
        : i a0 * K g0
        : i a1 * K ? < + g0 gp whole + g0 gp whole
        : ( Vec i ) cnt ( vec_zeroed [i] nx )
        : ( Vec i ) next ( vec_zeroed [i] nx )
        : ~ i a a0
        ~ < a a1 {
            : i x ( vec_at [i] ids a )
            : b _c ( vec_set [i] cnt x + ( vec_at [i] cnt x ) 1 )
            = a + a 1
        }
        : ~ i q 0
        : ~ i at a0
        ~ < q ( vec_len [i] order ) {
            : ( Vec i ) seg ( vec_new [i] )
            : ( Vec i ) tof ( vec_new [i] )
            : ( Vec i ) slt ( vec_new [i] )
            : ~ i n 0
            : ~ i tiles 0
            : ~ i nr 0
            : ~ i nf 0
            : ~ b more T
            ~ & more < q ( vec_len [i] order ) {
                : i x ( vec_at [i] order q )
                : i c ( vec_at [i] cnt x )
                // (what is there does not wait for what is not)
                ? & > n 0 | > + n c room == q here { = more F } {
                    ? > c 0 {
                        : i w ( vec_at [i] when x )
                        ( vec_push [i] seg n )
                        ( vec_push [i] tof tiles )
                        ( vec_push [i] slt ( vec_at [i] esl x ) )
                        : b _n ( vec_set [i] next x + at n )
                        = n + n c
                        = tiles + tiles / + c - tn 1 tn
                        ? > w nr { = nr w } {}
                        ? > - 0 w nf { = nf - 0 w } {}
                    } {}
                    = q + q 1
                }
            }
            ? > n 0 {
                ( vec_push [i] seg n )
                ( vec_push [i] tof tiles )
                ( vec_push [i] . . . m xc flow rnd at )
                ( vec_push [i] . . . m xc flow rnd n )
                ( vec_push [i] . . . m xc flow rnd ( vec_len [i] tab ) )
                ( vec_push [i] . . . m xc flow rnd ( vec_len [i] slt ) )
                ( vec_push [i] . . . m xc flow rnd tiles )
                ( vec_push [i] . . . m xc flow rnd nr )
                ( vec_push [i] . . . m xc flow rnd nf )
                ( vec_extend [i] tab seg )
                ( vec_extend [i] tab tof )
                ( vec_extend [i] tab slt )
                = at + at n
            } {}
        }
        // each pick to its expert's segment, in their order
        = a a0
        ~ < a a1 {
            : i x ( vec_at [i] ids a )
            : i t ( vec_at [i] next x )
            : b _p ( vec_set [i] perm t - a a0 )
            : b _n ( vec_set [i] next x + t 1 )
            = a + a 1
        }
        = g0 + g0 gp
    }
    ( vec_push [i] . . . m xc flow rnd0 / ( vec_len [i] . . . m xc flow rnd ) XC_RND )
    ? == whole 0 { ^ T } {}
    : i nt ( vec_len [i] tab )
    ? <= nt ( gk_buf_len . . . m xc flow tab ) {} { ^ F }
    ^ & ( gk_dbuf_upload_i . m kit ( gk_buf_view . . . m xc flow perm 0 * whole K ) perm ) ( gk_dbuf_upload_i . m kit ( gk_buf_view . . . m xc flow tab 0 nt ) tab )
}

// Group g's rounds, each when its experts are in their slots: its picks'
// outputs in `down`.
@ __lm_flow_group inout LlmImpl m i g → b {
    : GpuKit kit . m kit
    : i d . m moe_d
    : i ff . m moe_ff
    : i K . m n_expert_used
    : i grp . . . m xc flow grp
    : i lw . . . m xc flow win
    : GkBuf x ( gk_buf_view . . . m xc flow lat * * % * g grp lw LM_CHUNK d * * grp LM_CHUNK d )
    : ( Vec LmW ) pws ( __lm_xp_pools m )
    : i nw . m xp_np
    : ~ b ok T
    : ~ i r ( vec_at [i] . . . m xc flow rnd0 g )
    : i r1 ( vec_at [i] . . . m xc flow rnd0 + g 1 )
    ~ & ok < r r1 {
        : i q * r XC_RND
        : i n ( vec_at [i] . . . m xc flow rnd + q 1 )
        : i t0 ( vec_at [i] . . . m xc flow rnd + q 2 )
        : i ne ( vec_at [i] . . . m xc flow rnd + q 3 )
        : i tiles ( vec_at [i] . . . m xc flow rnd + q 4 )
        = ok ( __lm_flow_until m ( vec_at [i] . . . m xc flow rnd + q 5 ) ( vec_at [i] . . . m xc flow rnd + q 6 ) )
        : GkBuf perm ( gk_buf_view . . . m xc flow perm ( vec_at [i] . . . m xc flow rnd q ) n )
        : GkBuf seg ( gk_buf_view . . . m xc flow tab t0 + ne 1 )
        : GkBuf tof ( gk_buf_view . . . m xc flow tab + + t0 ne 1 + ne 1 )
        : GkBuf slt ( gk_buf_view . . . m xc flow tab + + t0 * 2 ne 2 ne )
        : ~ ( Vec GkLaunch ) p ( vec_new [GkLaunch] )
        : ~ b acted F
        : ~ i k 0
        ~ < k - nw 1 {
            : LmW w ( vec_at [LmW] pws k )
            : GkBuf y ? & == nw 3 == k 0 ( mem_dup . m moe_gate ) ( mem_dup . m moe_up )
            // (a gateless expert's activation on the way out)
            = acted & == nw 2 ( lk_gemm_experts_rd_act kit . . m nc lim . w w x d y ff perm seg tof slt ff d K tiles ne p )
            ? acted {} { = ok & ok ( lk_gemm_experts_rd kit T . w w x d y ff perm seg tof slt ff d K tiles ne p ) }
            = k + k 1
        }
        ? acted {} { = ok & ok ( __lm_xp_actn m * n ff p ) }
        : LmW wd ( vec_at [LmW] pws - nw 1 )
        = ok & ok ( lk_gemm_experts_rd kit F . wd w ( __lm_xp_hid m ) ff . . . m xc flow down d perm seg tof slt d ff 1 tiles ne p )
        = ok & ok ( lk_run p )
        = . . m xc tiles + . . m xc tiles tiles
        = r + r 1
    }
    ^ ok
}

// Where the experts' input of the chunk being run is kept from its mixer's
// turn, which changes what it is read off, to its experts'.
@ __lm_flow_lat LlmImpl m i count → GkBuf {
    : i d . m moe_d
    ^ ( gk_buf_view . . . m xc flow lat * * % . . . m xc flow chunk . . . m xc flow win LM_CHUNK d * count d )
}

// The chunk's weighted sums of its picks' outputs, onto `dst`: its group's
// rounds have run — or it is too short for them, and its experts run now, a
// matvec a pick.
@ __lm_flow_run inout LlmImpl m inout ( Vec GkLaunch ) p i count GkBuf dst → b {
    : GpuKit kit . m kit
    : i K . m n_expert_used
    : i d . m moe_d
    : i nasn * count K
    : i c . . . m xc flow chunk
    : i a0 * * c LM_CHUNK K
    : GkBuf wts ( gk_buf_view . . . m xc flow wts a0 nasn )
    : b lat . . m nc on
    // (behind its mixer the sum goes onto the shared expert's output, in dst)
    : ~ b ok | ! lat ( lk_zero kit dst * count d p )
    ? >= count ( lk_gemm_min ) {
        : i at * * * % c . . . m xc flow grp LM_CHUNK K d
        ^ & ok ( lk_moe_scatter kit ( gk_buf_view . . . m xc flow down at * nasn d ) wts dst K d count p )
    } {}
    = ok & ok ( __lm_flow_until m ( vec_at [i] . . . m xc flow need * 2 c ) ( vec_at [i] . . . m xc flow need + * 2 c 1 ) )
    : ( Vec LmW ) pws ( __lm_xp_pools m )
    ? lat { = ok & ok ( lk_copyat kit . m tn2d ( __lm_flow_lat m count ) 0 * count d p ) } {}
    = ok & ok ( lk_moe_slotmap kit ( gk_buf_view . . . m xc flow ids a0 nasn ) . . m xc esld 0 . m moe_expid . . . m xc flow map nasn p )
    = ok & ok ( __lm_xp_mlp m pws ( mem_dup . . . m xc flow map ) . m moe_ff nasn p )
    ^ & ok ( lk_moe_scatter kit . m moe_downb wts dst K d count p )
}

// Layer L (or `part` of it: XcFlow) over the pass's positions w0 … w1 − 1,
// chunk after chunk, their residuals changed where they are kept.
@ __lm_lm_chunks inout LlmImpl m ( Vec i ) ids i first i count i pos0 i L i w0 i w1 i part → b {
    = . . . m xc flow part part
    : ~ i c w0
    ~ < c w1 {
        : i n ? < - count c LM_CHUNK - count c LM_CHUNK
        = . m lm_L0 L
        = . m lm_L1 + L 1
        = . . . m xc flow chunk - / c LM_CHUNK . . . m xc flow base
        // (the layer's last chunk lets its streamed matrices go)
        = . . m ws hold < + c n count
        : GkBuf xv ( mem_dup . m xd )
        = . m xd ( __lm_store_at m c n )
        ? >= part 3 { ( __lm_eval_apart m ids + first c n + pos0 c part ) } { ( __lm_eval_core m ids + first c n + pos0 c 0 T 0 ) }
        = . m xd xv
        = . . m ws hold F
        ? ( __lm_failing ) { ^ F } {}
        = c + c n
    }
    ^ T
}

// Part 3 or 4 of a layer over one chunk: what the first leaves for the second
// — the MoE's input, its injection weights, and for the rounds between them the
// picks and their weights — is written where it stays.
@ __lm_eval_apart inout LlmImpl m ( Vec i ) ids i first i n i pos0 i part → v {
    : i K . m n_expert_used
    : i at * % . . . m xc flow chunk . . . m xc flow win LM_CHUNK
    : i a0 * * . . . m xc flow chunk LM_CHUNK K
    : GkBuf xn ( mem_dup . m xnd )
    : GkBuf hi ( mem_dup . . m q4s hcinj )
    : GkBuf ei ( mem_dup . m moe_expid )
    : GkBuf ew ( mem_dup . m moe_wts )
    = . m xnd ( __lm_flow_lat m n )
    = . . m q4s hcinj ( gk_buf_view . . . m xc flow inj * at . m hc * n . m hc )
    ? == part 3 {
        = . m moe_expid ( gk_buf_view . . . m xc flow ids a0 * n K )
        = . m moe_wts ( gk_buf_view . . . m xc flow wts a0 * n K )
    } {}
    ( __lm_eval_core m ids first n pos0 0 T 0 )
    = . m xnd xn
    = . . m q4s hcinj hi
    = . m moe_expid ei
    = . m moe_wts ew
}

// The layers of positions [first, first + count) at pos0…, a pass a
// (layer, chunk), each chunk's residual left in the store. F on a failure.
@ __lm_lm_layers inout LlmImpl m ( Vec i ) ids i first i count i pos0 → b {
    : i xw . m xw
    ? ( __lm_rows_lost m pos0 ) { ^ F } {}
    ? ( __lm_store_take m count ) {} { ^ F }
    // the recurrent states: once for the range, as an evaluation of it all
    ? . m hybrid {
        ? == pos0 0 {
            = . m spec_sin -1
            : ~ ( Vec GkLaunch ) zp ( vec_new [GkLaunch] )
            : ~ b zok T
            : ~ i zl 0
            ~ < zl . m n_layer {
                : GkBuf cs ( vec_at [GkBuf] . m conv_state zl )
                : GkBuf rs ( vec_at [GkBuf] . m rec_state zl )
                ? ( gk_buf_ok cs ) { = zok & zok ( lk_zero ( __lm_lkit m zl ) cs ( gk_buf_len cs ) zp ) } {}
                ? ( gk_buf_ok rs ) { = zok & zok ( lk_zero ( __lm_lkit m zl ) rs ( gk_buf_len rs ) zp ) } {}
                = zl + zl 1
            }
            ? ( gk_buf_ok . m ple_st ) { = zok & zok ( lk_zero ( __lm_lkit m . m ple_L ) . m ple_st ( gk_buf_len . m ple_st ) zp ) } {}
            ? & zok ( lk_run zp ) {} {
                = . m ssm_pos -1
                ^ F
            }
        } {
            ? != pos0 . m ssm_pos { ^ F } {}
            ? ( __lm_sin_apply m ) {} { ^ F }
        }
    } {}
    : ~ b ok T
    : ~ i L 0
    // (the PLE rows of the range: its tokens join the sequence now — each
    // chunk's first pass joins them again, at the same place — and their
    // rows are asked for before the PLE layer reads them)
    ? & . m q4 >= . m ple_L 0 {
        ? ( __lm_ple_rows m ids first count pos0 T F ) { ( __lm_ple_prefetch m pos0 count ) } {}
    } {}
    : i sbase ( llm_stage_done )
    ( __lm_flow_room m count )
    ~ & & ok < L . m n_layer ! ( llm_aborted ) {
        // (the batch's positions, a layer at a time: done as far as its
        // layers have gone)
        ( llm_stage_at + sbase / * count L . m n_layer + L 1 . m n_layer )
        = . . m xc done * L . m n_expert
        : b behind ( __lm_flow_behind m )
        : ~ b flow ( __lm_flow_can m L )
        ? & flow ! behind {
            ( __lm_flow_open m L )
            = flow ( __lm_flow_begin m L count )
        } {}
        // (a window of chunks after another: its mixers, then its experts, a
        // group of chunks at a time)
        : i win ? flow * . . . m xc flow win LM_CHUNK count
        : i gp * . . . m xc flow grp LM_CHUNK
        : ~ i w0 0
        ~ & ok < w0 count {
            : i w1 ? < + w0 win count + w0 win count
            // (picks known a window at a time are numbered from its start)
            : i wb ? & flow behind w0 0
            = . . . m xc flow base / wb LM_CHUNK
            ? & flow behind {
                ( __lm_flow_open m L )
                ( __lm_flow_early m L - w1 w0 )
            } {}
            = ok ( __lm_lm_chunks m ids first count pos0 L w0 w1 ? flow ? behind 3 1 0 )
            // (not begun, its chunks load their experts one after another)
            : b grouped & & ok flow | ! behind ( __lm_flow_begin m L - w1 w0 )
            ? & & ok & flow behind ! grouped { = ok ( __lm_flow_all m ) } {}
            : ~ i g0 w0
            ~ & & ok flow < g0 w1 {
                : i g1 ? < + g0 gp w1 + g0 gp w1
                = ok & | ! grouped ( __lm_flow_group m / - g0 wb gp ) ( __lm_lm_chunks m ids first count pos0 L g0 g1 ? behind 4 2 )
                = g0 g1
            }
            // (what came early and nobody picked is there before its slot is
            // anybody else's)
            ? & flow behind {
                = ok & ok ( __lm_flow_all m )
                ( __lm_flow_end m )
            } {}
            = w0 w1
        }
        ( __lm_flow_end m )
        = L + L 1
    }
    = . . m xc flow ( xc_flow_none )
    // (stopped or failed before the PLE layer, the pass leaves rows unread:
    // the next evaluation at these positions is another prompt's)
    = . . m ple_step waited + . . m ple_step waited . . m ple_rd waited
    = . m ple_rd ( ple_reader0 )
    = . m lm_L0 0
    = . m lm_L1 -1
    ( __lm_ram_join m )
    ( xc_pass_over . m xc )
    // (stopped, the states are of different positions: none)
    : b whole & ok == L . m n_layer
    ? . m hybrid { = . m ssm_pos ? whole + pos0 count -1 } {}
    ? & whole == pos0 0 { = . m ctx_lost F } {}
    ? whole { = . m kpos + pos0 count } {}
    ( llm_stage_at + sbase count 0 0 )
    ^ ok
}

// The output of chunk [first, first + n) at pos0 (its rows at `c` in the
// store): the logits (mode), the MTP block's rows.
@ __lm_lm_tail inout LlmImpl m ( Vec i ) ids i first i n i pos0 i c i mode → v {
    : i xw . m xw
    ? ( gk_dbuf_copy . m kit ( gk_buf_view . m xd 0 * n xw ) ( __lm_store_at m c n ) ) {} {
        ( __lm_fail `nurllama: the device failed in a layer-major prefill` )
        ^
    }
    = . m lm_L0 . m n_layer
    = . m lm_L1 -1
    ( __lm_eval_core m ids first n pos0 0 T mode )
    = . m lm_L0 0
}

// Experts brought from RAM in one go (__lm_xc_refill).
: i LM_REFILL 64

// The slots a prompt's store gave back are empty: experts the prompt used
// come to them from RAM, in batches, before the decode asks for them one by
// one with its kernels waiting.
@ __lm_xc_refill inout LlmImpl m → v {
    ? == . . . m xc ram nmax 0 { ^ } {}
    ( __lm_ram_join m )
    : ( Vec i ) es ( vec_new [i] )
    : ~ i s 0
    ~ < s . . m xc slots {
        ? & < ( vec_at [i] . . m xc key s ) 0 != ( vec_at [i] . . m xc pin s ) XC_LENT { ( vec_push [i] es s ) } {}
        = s + s 1
    }
    : ( Vec i ) ks ( xc_absent . m xc ( vec_len [i] es ) )
    : i n ( vec_len [i] ks )
    : ~ b ok T
    : ~ i j 0
    ~ & ok < j n {
        : i e ? < + j LM_REFILL n + j LM_REFILL n
        : ( Vec GkPinCopy ) ups ( vec_new [GkPinCopy] )
        : ~ i a j
        ~ < a e {
            ( __lm_ram_pair m ( vec_at [i] es a ) ( xc_ram_at . m xc ( vec_at [i] ks a ) ) ups )
            = a + a 1
        }
        : GkXfer x ( gk_xfer . m kit ups ( vec_new [GkPinCopy] ) )
        = ok ( gk_xfer_wait x )
        = a j
        ~ & ok < a e { ( xc_bring . m xc ( vec_at [i] es a ) ( vec_at [i] ks a ) ) = a + a 1 }
        = j e
    }
}

// ids[first .. first+count) at pos0…, layer-major (the store's worth of
// positions at a time); the logits of the last, the MTP block's rows of
// every chunk when it drafts.
@ __lm_prefill_lm Llm h ( Vec i ) ids i first i count i pos0 b fill → b {
    : i pt0 ( monotonic_ns )
    : ~ i cap 0
    : ~ i ld0 0
    : ~ i bus0 0
    : ~ b roomy T
    ( __lm_with h \ inout LlmImpl m → v {
        = . . m ple_step waited 0
        // (a growing context grows for the whole prompt now, not a step at a
        // time part way through)
        = roomy | ( __lm_ctx_ensure m ? < + + pos0 count LM_CTX_HEAD . m n_ctx + + pos0 count LM_CTX_HEAD . m n_ctx ) ( __lm_ctx_ensure m + pos0 count )
        = cap ( __lm_lm_cap m count )
        = ld0 . . m xc loads
        = bus0 . . m ws sent
        ? roomy {} { ( __lm_fail `nurllama: the context is full — the device has no memory for more positions, even with the expert cache at its fewest` ) }
    } )
    ? roomy {} { ^ T } {}
    // (growth took the room a layer-major pass needs: F, the caller goes
    // chunk-major)
    ? < cap 1 { ^ F } {}
    : ~ i off 0
    ~ < off count {
        : i take ? < - count off cap - count off cap
        : ~ b ok T
        ( __lm_with h \ inout LlmImpl m → v {
            = ok ( __lm_lm_layers m ids + first off take + pos0 off )
            // (released here: a failure is raised when this checkout ends)
            ? ok {} { ( __lm_store_drop m ) }
        } )
        // (asked to stop: the rest unread, the store let go)
        ? & ok ( llm_aborted ) {
            ? ( _lm_verbose ) { ( nurl_eprintln `[nurllama] layer-major prefill: stopped` ) } {}
            ( __lm_with h \ inout LlmImpl m → v { ( __lm_store_drop m ) } )
            ^ T
        } {}
        ? ok {} {
            ( __lm_with h \ inout LlmImpl m → v {
                ( __lm_store_drop m )
                ( __lm_fail `nurllama: the device failed in a layer-major prefill` )
            } )
            ^ T
        } {}
        : ~ i c 0
        ~ < c take {
            : i n ? < - take c LM_CHUNK - take c LM_CHUNK
            : b last >= + + off c n count
            ? | fill last {
                ( __lm_with h \ inout LlmImpl m → v {
                    ( __lm_lm_tail m ids + + first off c n + + pos0 off c c ? last 1 0 )
                    ? ( __lm_failing ) { ( __lm_store_drop m ) } {}
                } )
            } {}
            ? fill { ( __lm_mtp_prefill h ids + + first off c n + + pos0 off c ) } {}
            = c + c n
        }
        ( __lm_with h \ inout LlmImpl m → v { ( __lm_store_drop m ) } )
        = off + off take
    }
    ( __lm_with h \ inout LlmImpl m → v { ( __lm_xc_refill m ) } )
    ? ( _lm_verbose ) {
        : ~ i ld1 0
        : ~ i stood 0
        : ~ i bus1 0
        ( __lm_with h \ inout LlmImpl m → v {
            = ld1 . . m xc loads
            = stood . . m ple_step waited
            = bus1 . . m ws sent
        } )
        : String vm ( string_from `[nurllama] layer-major prefill: ` )
        ( string_push_int vm count )
        ( string_push_str vm ` positions, ` )
        ( string_push_int vm cap )
        ( string_push_str vm ` at a time; ` )
        ( string_push_int vm - ld1 ld0 )
        ( string_push_str vm ` experts loaded; ` )
        ? > bus1 bus0 {
            ( string_push_int vm / - bus1 bus0 1024 )
            ( string_push_str vm ` KiB of streamed matrices; ` )
        } {}
        ( string_push_int vm / - ( monotonic_ns ) pt0 1000000 )
        ( string_push_str vm ` ms` )
        ? > stood 0 {
            ( string_push_str vm `, ` )
            ( string_push_int vm / stood 1000000 )
            ( string_push_str vm ` of them waiting for PLE rows` )
        } {}
        ( nurl_eprintln ( string_data vm ) )
    } {}
    ^ T
}

// Prefill: run the whole prompt through the model in chunks, leaving the
// KV cache filled and the logits set for the LAST prompt token — the
// distribution the first generated token is drawn from.
// ids[first .. first+count) at positions pos0.., in prefill chunks — to go on
// from a restored snapshot (llm_snap_restore) rather than from 0.
@ llm_prefill_range Llm h ( Vec i ) ids i first i count i pos0 → v {
    : i from ( __lm_tap_range h count pos0 )
    ( __lm_prefill_range h ids first count pos0 )
    ? >= from 0 {
        ( locked_update [LlmImpl] . h l \ inout LlmImpl m → v { = . m tap_hold F } )
        ? ( llm_aborted ) {} { ( llm_df_feed h - + pos0 count from from ) }
    } {}
}

@ __lm_prefill_range Llm h ( Vec i ) ids i first i count i pos0 → v {
    : b fill ( __lm_mtp_filling h )
    : ~ b lm F
    ( __lm_with h \ inout LlmImpl m → v {
        ( __lm_ram_tend m )
        = lm ( __lm_lm_on m count )
    } )
    ? lm {
        ? ( __lm_prefill_lm h ids first count pos0 fill ) { ^ } {}
    } {}
    : ~ i off 0
    ~ & < off count ! ( llm_aborted ) {
        : i left - count off
        : i take ? < left LM_CHUNK left LM_CHUNK
        ( llm_eval_n h ids + first off take + pos0 off )
        ? fill { ( __lm_mtp_prefill h ids + first off take + pos0 off ) } {}
        = off + off take
        ( llm_stage_at + ( llm_stage_done ) take 0 0 )
    }
}

// Prefill with llm_mtp_fill on: the MTP block's KV for a chunk just
// evaluated — its row r pairs with the token after it, for every row whose
// next token `ids` holds (the last prompt row pairs with the first
// generated token: the decoder's first draft, src/spec.nu).
@ __lm_mtp_prefill Llm h ( Vec i ) ids i at i take i pos0 → v {
    : i nd ? < - - ( vec_len [i] ids ) at 1 take - - ( vec_len [i] ids ) at 1 take
    ? > nd 0 { : i _d ( llm_mtp_draft h ids + at 1 nd pos0 0 ) } {}
}

@ __lm_mtp_filling Llm h → b {
    : ~ b r F
    ( __lm_with h \ inout LlmImpl m → v { = r & . m mtp_fill >= . m mtp_L 0 } )
    ^ r
}

// Keep the MTP block's KV cache filled through prefill (a decoder drafting
// with it — src/spec.nu — needs every position's).
@ llm_mtp_fill Llm h b on → v {
    ( __lm_with h \ inout LlmImpl m → v { = . m mtp_fill on } )
}

// How many positions the last main-model evaluation took (its last h row
// is this − 1).
@ llm_last_count Llm h → i {
    : ~ i r 0
    ( __lm_with h \ inout LlmImpl m → v { = r . m last_count } )
    ^ r
}

// A pending rollback (spec_sin) carried out: the slot copied into the
// states, for a reader that is not a main evaluation.
// F when the copies failed — the slot then stays pending (the states are
// not the accepted prefix's).
// qwen4exp's PLE conv history back to slot `sl` of the last verification
// (T when the model has none).
@ __lm_ple_slot_back inout LlmImpl m i sl inout ( Vec GkLaunch ) p → b {
    ? ( gk_buf_ok . m ple_slots ) {} { ^ T }
    : i hn_ ( gk_buf_len . m ple_st )
    ^ ( lk_copyat ( __lm_lkit m . m ple_L ) . m ple_st ( gk_buf_view . m ple_slots * sl hn_ hn_ ) 0 hn_ p )
}

@ __lm_sin_apply inout LlmImpl m → b {
    ? < . m spec_sin 0 { ^ T } {}
    : i sl . m spec_sin
    : ~ ( Vec GkLaunch ) p ( vec_new [GkLaunch] )
    : ~ b ok T
    : ~ i L 0
    ~ < L . m n_layer {
        : GkBuf cs ( vec_at [GkBuf] . m conv_state L )
        ? ( gk_buf_ok cs ) {
            : i cn ( gk_buf_len cs )
            : GkBuf rs ( vec_at [GkBuf] . m rec_state L )
            : i rn ( gk_buf_len rs )
            = ok & ok ( lk_copyat ( __lm_lkit m L ) cs ( gk_buf_view ( vec_at [GkBuf] . m conv_slots L ) * sl cn cn ) 0 cn p )
            = ok & ok ( lk_copyat ( __lm_lkit m L ) rs ( gk_buf_view ( vec_at [GkBuf] . m rec_slots L ) * sl rn rn ) 0 rn p )
        } {}
        = L + L 1
    }
    = ok & ok ( __lm_ple_slot_back m sl p )
    = ok & ok ( lk_run p )
    ? ok { = . m spec_sin -1 } {}
    ^ ok
}

// A snapshot of the sequence state at the current position: what the KV
// cache holds below it stays (nothing later overwrites a lower row), so only
// the DeltaNet layers' states are copied (a qwen35 27B: ~150 MB). Returns the
// position, -1 when the model keeps no state to copy (any position can be
// gone back to) or the copy failed.
@ llm_snap_save Llm h → i {
    : ~ i r -1
    ( __lm_with h \ inout LlmImpl m → v { = r ( __lm_snap_save m ) } )
    ^ r
}

// The indexers' last raw keys, those of the MTP block's too, to their copy or
// (`back`) from it: the block a sequence goes on in may have begun before the
// snapshot.
@ __lm_qsa_snap LlmImpl m b back inout ( Vec GkLaunch ) p → b {
    : ~ b ok T
    : ~ i L 0
    ~ < L ( vec_len [GkBuf] . m qsnap ) {
        : GkBuf sn ( vec_at [GkBuf] . m qsnap L )
        ? ( gk_buf_ok sn ) {
            : GkBuf ring ( vec_at [GkBuf] . m qraw L )
            : GpuKit kit ? < L . m n_layer ( __lm_lkit m L ) ( __lm_okit m )
            = ok & ok ? back ( lk_copyat kit ring sn 0 ( gk_buf_len sn ) p ) ( lk_copyat kit sn ring 0 ( gk_buf_len ring ) p )
        } {}
        = L + L 1
    }
    ^ ok
}

// ── layers that keep their window's rows ────────────────────────────────

// Its rows, for a window of w: those a chunk reads and writes, and half a
// chunk more, so that a reply's steps move them once in 256 — of a short
// window no more than twice the window, which moves in one piece, but always
// the up to 31 rows before the window that __lm_kfrom keeps: with fewer a
// chunk would find no room, however the rows moved.
@ __lm_kwin_of i w → i {
    : i two + * 2 w LM_CHUNK
    : i one + w / * 3 LM_CHUNK 2
    : i least + + w 32 LM_CHUNK
    : i best ? < one two one two
    ^ ? < best least least best
}

// The rows layer L's cache has for a context of n positions, where the cache
// is compact (kv16).
@ __lm_kv_rows LlmImpl m i L i n → i {
    : i w ( __lm_l_i . m l_window L 0 )
    ^ ? & & . m warp > w 0 < ( __lm_kwin_of . m swa_window ) n ( __lm_kwin_of . m swa_window ) n
}

// The first position whose row a sliding layer keeps for those from pos0 on:
// the window's, or up to 31 before it. (The attention kernels sum their keys
// 32 at a time: so the sums are the same whenever the rows moved.)
@ __lm_kfrom i w i pos0 → i { ^ ? < pos0 w 0 & + - pos0 w 1 -32 }

@ __lm_slides LlmImpl m i L → b { ^ & > . m kwin 0 > ( __lm_l_i . m l_window L 0 ) 0 }

// The position of layer L's first row.
@ __lm_kb LlmImpl m i L → i { ^ ? ( __lm_slides m L ) ( vec_at [i] . m kbase L ) 0 }

// Rows [a, a + n) of a sliding layer's cache: k (which 0) or v.
@ __lm_kv_view LlmImpl m i L i which i a i n → GkBuf {
    : i rw / ( lk_kv_row_bytes . m kvt ( __lm_l_kvd m L ) ) 4
    ^ ( gk_buf_view ? == which 0 ( vec_at [GkBuf] . m kcache L ) ( vec_at [GkBuf] . m vcache L ) * a rw * n rw )
}

// Room for positions pos0 … pos0 + count − 1 in the layers this evaluation
// runs: where a sliding layer's rows have come to their end, those the window
// still reads move to the front, in pieces as long as the way they go: none
// is written over before it has moved. F, and the evaluation fails, for a step back past the rows there
// are — llm_snap_restore is how a sequence goes back.
@ __lm_slide inout LlmImpl m i pos0 i count → b {
    ? > . m kwin 0 {} { ^ T }
    : i hi ? | < . m lm_L1 0 > . m lm_L1 . m n_layer . m n_layer . m lm_L1
    : ~ i L . m lm_L0
    ~ < L hi {
        ? ( __lm_slides m L ) {
            : i w ( __lm_l_i . m l_window L 0 )
            : i from ( __lm_kfrom w pos0 )
            ? == pos0 0 { ( vec_set [i] . m kbase L 0 ) } {}
            : i base ( vec_at [i] . m kbase L )
            ? < from base {
                ( __lm_fail `nurllama: the sequence cannot go back so far — a layer that attends a window keeps its last rows only: start again` )
                ^ F
            } {}
            ? > - + pos0 count base . m kwin {
                : i n - pos0 from
                : GpuKit kit ( __lm_lkit m L )
                : i way - from base
                // (nowhere to go: there is no room for so many positions)
                : ~ b ok > way 0
                : ~ i at 0
                ~ & ok < at n {
                    : i some ? < - n at way - n at way
                    = ok & ( gk_dbuf_copy kit ( __lm_kv_view m L 0 at some ) ( __lm_kv_view m L 0 + at way some ) )
                    ( gk_dbuf_copy kit ( __lm_kv_view m L 1 at some ) ( __lm_kv_view m L 1 + at way some ) )
                    = at + at some
                }
                ? ok {} { ( __lm_fail `nurllama: the device failed moving a sliding window's rows` ) ^ F }
                ( vec_set [i] . m kbase L from )
            } {}
        } {}
        = L + L 1
    }
    ^ T
}

// The rows the sliding layers would read at position `pos`, between the
// device and `ksnap`: `save` or put back, at the front of each cache.
@ __lm_kwin_xfer inout LlmImpl m i pos b save → b {
    : ~ b ok T
    : ~ i L 0
    : ~ i k 0
    ~ & ok < L . m n_layer {
        ? ( __lm_slides m L ) {
            : i w ( __lm_l_i . m l_window L 0 )
            : i from ( __lm_kfrom w pos )
            : i n - pos from
            : i rb ( lk_kv_row_bytes . m kvt ( __lm_l_kvd m L ) )
            ? <= ( vec_len [GpuPinned] . m ksnap ) k { ( vec_push [GpuPinned] . m ksnap ( gk_pinned ( __lm_lkit m L ) * * 2 + w 32 rb ) ) } {}
            : ~ ( Vec GkPinCopy ) cs ( vec_new [GkPinCopy] )
            : i at ? save - from ( vec_at [i] . m kbase L ) 0
            ( vec_push [GkPinCopy] cs @ GkPinCopy { ( __lm_kv_view m L 0 at n ) ( gpu_pinned_share ( vec_at [GpuPinned] . m ksnap k ) ) 0 } )
            ( vec_push [GkPinCopy] cs @ GkPinCopy { ( __lm_kv_view m L 1 at n ) ( gpu_pinned_share ( vec_at [GpuPinned] . m ksnap k ) ) * + w 32 rb } )
            : ( Vec GkPinCopy ) none ( vec_new [GkPinCopy] )
            = ok ( gk_xfer_wait ? save ( gk_xfer ( __lm_lkit m L ) none cs ) ( gk_xfer ( __lm_lkit m L ) cs none ) )
            ? & ok ! save { ( vec_set [i] . m kbase L from ) } {}
            = k + k 1
        } {}
        = L + L 1
    }
    ^ ok
}

@ __lm_snap_save inout LlmImpl m → i {
    ? > . m kwin 0 {
        = . m ksnap_pos -1
        ? & & ! . m ctx_lost > . m kpos 0 ( __lm_kwin_xfer m . m kpos T ) { = . m ksnap_pos . m kpos } {}
        ^ . m ksnap_pos
    } {}
    // (a pending rollback first; a failed one publishes no snapshot, nor
    // does a sequence whose rows a failed growth lost)
    : b sin_ok ( __lm_sin_apply m )
    : ~ i r -1
    ? & & sin_ok . m hybrid ! . m ctx_lost {
        // (no snapshot while it is being written: one that fails or
        // panics part way leaves none, not the last one half replaced)
        = . m snap_pos -1
        : ~ ( Vec GkLaunch ) p ( vec_new [GkLaunch] )
        : ~ b ok T
        : ~ i L 0
        ~ < L . m n_layer {
            : GkBuf cs ( vec_at [GkBuf] . m conv_state L )
            ? ( gk_buf_ok cs ) {
                = ok & ok ( lk_copyat ( __lm_lkit m L ) ( vec_at [GkBuf] . m snap_conv L ) cs 0 ( gk_buf_len cs ) p )
                : GkBuf rs ( vec_at [GkBuf] . m rec_state L )
                = ok & ok ( lk_copyat ( __lm_lkit m L ) ( vec_at [GkBuf] . m snap_rec L ) rs 0 ( gk_buf_len rs ) p )
            } {}
            = L + L 1
        }
        // (and qwen4exp's PLE conv history: state the sequence carries too)
        = ok & ok ( __lm_qsa_snap m F p )
        ? ( gk_buf_ok . m ple_st ) { = ok & ok ( lk_copyat ( __lm_lkit m . m ple_L ) . m ple_snap . m ple_st 0 ( gk_buf_len . m ple_st ) p ) } {}
        = ok & ok ( lk_run p )
        = . m snap_pos ? ok . m ssm_pos -1
        // (and the tokens the PLE hash reads back to, up to the snapshot)
        ? & ok >= . m ple_L 0 {
            = . m snap_tok ( vec_clone [i] . m seq_tok )
            ? > ( vec_len [i] . m snap_tok ) . m snap_pos { ( vec_truncate [i] . m snap_tok . m snap_pos ) } {}
        } {}
        = r . m snap_pos
    } {}
    ^ r
}

// Back to the last snapshot: the states as they were, the sequence at its
// position (returned; -1 when there is none).
@ llm_snap_restore Llm h → i {
    : ~ i r -1
    ( __lm_with h \ inout LlmImpl m → v { = r ( __lm_snap_restore m ) } )
    ^ r
}

@ __lm_snap_restore inout LlmImpl m → i {
    ? > . m kwin 0 {
        ? >= . m ksnap_pos 0 {} { ^ -1 }
        ? ( __lm_kwin_xfer m . m ksnap_pos F ) {} { = . m ksnap_pos -1 }
        ? >= . m ksnap_pos 0 { = . m kpos . m ksnap_pos } {}
        ^ . m ksnap_pos
    } {}
    : ~ i r -1
    ? & . m hybrid >= . m snap_pos 0 {
        : ~ ( Vec GkLaunch ) p ( vec_new [GkLaunch] )
        : ~ b ok T
        : ~ i L 0
        ~ < L . m n_layer {
            : GkBuf cs ( vec_at [GkBuf] . m conv_state L )
            ? ( gk_buf_ok cs ) {
                = ok & ok ( lk_copyat ( __lm_lkit m L ) cs ( vec_at [GkBuf] . m snap_conv L ) 0 ( gk_buf_len cs ) p )
                : GkBuf rs ( vec_at [GkBuf] . m rec_state L )
                = ok & ok ( lk_copyat ( __lm_lkit m L ) rs ( vec_at [GkBuf] . m snap_rec L ) 0 ( gk_buf_len rs ) p )
            } {}
            = L + L 1
        }
        = ok & ok ( __lm_qsa_snap m T p )
        ? ( gk_buf_ok . m ple_st ) { = ok & ok ( lk_copyat ( __lm_lkit m . m ple_L ) . m ple_st . m ple_snap 0 ( gk_buf_len . m ple_st ) p ) } {}
        = ok & ok ( lk_run p )
        // (the snapshot replaces the states: a pending rollback is moot —
        // only once the restore succeeded)
        ? ok {
            = . m ssm_pos . m snap_pos
            = . m spec_sin -1
            ? >= . m ple_L 0 { = . m seq_tok ( vec_clone [i] . m snap_tok ) } {}
            = r . m snap_pos
        } {
            // (states partly restored are no position's: the sequence
            // starts at 0 again)
            = . m ssm_pos -1
        }
    } {}
    ^ r
}

// Is its MTP block a MoE one (qwen4exp's): a verification's every
// position reads experts of its own.
@ llm_mtp_moe Llm h → b {
    : ~ b r F
    ( __lm_with h \ inout LlmImpl m → v { = r & >= . m mtp_L 0 ( __lm_is_moe m . m mtp_L ) } )
    ^ r
}

// Has the model a multi-token-prediction block loaded (qwen35's nextn)?
@ llm_mtp_on Llm h → b {
    : ~ b r F
    ( __lm_with h \ inout LlmImpl m → v { = r >= . m mtp_L 0 } )
    ^ r
}

// A draft from the MTP block: rows ids[first .. first+count) are the tokens
// that FOLLOW the h rows — the main model's last evaluation's rows hoff..
// (hoff ≥ 0; row r pairs with its position's next token), or (hoff < 0,
// count 1) the block's own last output — at MTP positions pos0..; → the
// greedy next token after the last row.
@ llm_mtp_draft Llm h ( Vec i ) ids i first i count i pos0 i hoff → i { ^ ( llm_mtp_draft_c h ids first count pos0 hoff F ) }

// The same with the head cut to the first llm_draft_cut ids (`cut`).
@ llm_mtp_draft_c Llm h ( Vec i ) ids i first i count i pos0 i hoff b cut → i {
    : ~ i r -1
    ( __lm_with h \ inout LlmImpl m → v { = r ( __lm_mtp_draft_c m ids first count pos0 hoff cut ) } )
    ^ r
}

// The logits of the last uncut draft (llm_mtp_draft): the MTP block's
// head over the whole vocabulary, for a check against a reference (the
// `mtplogits` tap, tests/qwen35moe_test.sh).
@ llm_mtp_logits Llm h → ( Vec f ) {
    // (a download that failed leaves logits_host as the last main-model
    // evaluation wrote it: raised, never printed as the block's)
    ( __lm_with h \ inout LlmImpl m → v {
        ? ( gk_dbuf_download_host . m kit ( gk_buf_view . m logitsd 0 . m n_vocab ) . m logits_host ) {} {
            ( __lm_fail `nurllama: the device failed handing back the MTP block's logits` )
        }
    } )
    ^ ( llm_logits_row h 0 )
}

@ __lm_mtp_draft_c inout LlmImpl m ( Vec i ) ids i first i count i pos0 i hoff b cut → i {
    // (an h row: qwen4exp's is its hc streams)
    : i ne ? . m q4 . m xw . m n_embd
    : ~ ( Vec GkLaunch ) cp ( vec_new [GkLaunch] )
    ? >= hoff 0 {
        : b _c ( lk_copyat ( __lm_okit m ) . m mtp_hin ( gk_buf_view . m hn * hoff ne * count ne ) 0 * count ne cp )
    } {
        : b _c2 ( lk_copyat ( __lm_okit m ) . m mtp_hin . m mtp_hout 0 ne cp )
    }
    : b _r ( lk_run cp )
    // (the last of them is what the main model reads next)
    : ( Vec i ) next ( vec_new [i] )
    ( vec_push [i] next ( _lm_geti ids - + first count 1 ) )
    ( __lm_ple_soon m next + pos0 count )
    ( __lm_eval_core m ids first count pos0 0 T ? cut 14 13 )
    : i r ?? ( vec_get [i] . m amid_v 0 ) { T x → x F → -1 }
    ^ r
}

// After a verification of `count` positions from pos0 (llm_eval_argmax)
// accepted only the first keep + 1: the DeltaNet states go back to those
// after position pos0 + keep, out of the slots the step filled. (Rows of
// the KV cache past it are just overwritten later.)
@ llm_spec_rollback Llm h i pos0 i keep i count → b {
    : ~ b r F
    ( __lm_with h \ inout LlmImpl m → v { = r ( __lm_spec_rollback m pos0 keep count ) } )
    ^ r
}

@ __lm_spec_rollback inout LlmImpl m i pos0 i keep i count → b {
    : ~ b ok T
    // (the sequence ends at the last position kept: what a snapshot is of)
    ? & ! . m hybrid < keep - count 1 { = . m kpos + + pos0 keep 1 } {}
    // (where the kernels can start from a slot, the next evaluation does —
    // no 150 MB copy)
    ? & & . m hybrid < keep - count 1 ( __lm_sin_ok m ) {
        = . m spec_sin keep
        = . m ssm_pos + + pos0 keep 1
        ^ T
    } {}
    ? & . m hybrid < keep - count 1 {
        : ~ ( Vec GkLaunch ) p ( vec_new [GkLaunch] )
        : ~ i L 0
        ~ < L . m n_layer {
            : GkBuf cs ( vec_at [GkBuf] . m conv_state L )
            ? ( gk_buf_ok cs ) {
                : i cn ( gk_buf_len cs )
                : GkBuf rs ( vec_at [GkBuf] . m rec_state L )
                : i rn ( gk_buf_len rs )
                = ok & ok ( lk_copyat ( __lm_lkit m L ) cs ( gk_buf_view ( vec_at [GkBuf] . m conv_slots L ) * keep cn cn ) 0 cn p )
                = ok & ok ( lk_copyat ( __lm_lkit m L ) rs ( gk_buf_view ( vec_at [GkBuf] . m rec_slots L ) * keep rn rn ) 0 rn p )
            } {}
            = L + L 1
        }
        = ok & ok ( __lm_ple_slot_back m keep p )
        = ok & ok ( lk_run p )
        ? ok { = . m ssm_pos + + pos0 keep 1 } {}
    } {}
    ^ ok
}

// Evaluate ids[first .. first+count) at pos0.. (count ≤ llm_mtp_max + 1)
// and keep every position's logits (llm_logits_row) — a sampled
// speculative step's verification.
@ llm_eval_rows Llm h ( Vec i ) ids i first i count i pos0 → v {
    ? < count 1 { ( nurl_panic `llm_eval_rows: no positions` ) } {}
    ( __lm_with h \ inout LlmImpl m → v { ( __lm_spec_fits m count ) ( __lm_eval_core m ids first count pos0 0 T 2 ) } )
}

@ llm_mtp_max → i { ^ LM_MTP_MAX }

// (the buffers a step's logits go to hold so many rows)
@ __lm_spec_fits LlmImpl m i count → v {
    ? > count . m spec_rows { ( nurl_panic `nurllama: more positions at once than a speculative step has` ) } {}
}

@ llm_topk_max → i { ^ LM_TOPK_MAX }

// True when the device reduces a row's top-k itself (logits mode 4): the
// CUDA backend. On the CPU backend the logits already live in host memory,
// so the host path avoids no transfer and the serial top-k kernel would
// only add passes — the host path is kept there.
@ llm_topk_on_device Llm h → b {
    : ~ b r F
    ( __lm_with h \ inout LlmImpl m → v { = r . m warp } )
    ^ r
}

// Evaluate ids[first .. first+count) at pos0.. and keep every position's
// greedy next token (llm_win_id row) — a speculative step's verification.
@ llm_eval_argmax Llm h ( Vec i ) ids i first i count i pos0 → v {
    ? < count 1 { ( nurl_panic `llm_eval_argmax: no positions` ) } {}
    ( __lm_with h \ inout LlmImpl m → v { ( __lm_spec_fits m count ) ( __lm_eval_core m ids first count pos0 0 T 3 ) } )
}

// Evaluate ids[first .. first+count) at pos0.. and keep every position's
// top-`topk` (id, logit) pairs on the device (llm_topk_row) — a sampled
// step's candidates without a full-vocabulary download.
@ llm_eval_topk Llm h ( Vec i ) ids i first i count i pos0 i topk → v {
    ? < count 1 { ( nurl_panic `llm_eval_topk: no positions` ) } {}
    ? | < topk 1 > topk LM_TOPK_MAX { ( nurl_panic `llm_eval_topk: 1 … LM_TOPK_MAX candidates` ) } {}
    ( __lm_with h \ inout LlmImpl m → v {
        ( __lm_spec_fits m count )
        = . m topk_req ? < topk . m n_vocab topk . m n_vocab
        ( __lm_eval_core m ids first count pos0 0 T 4 )
    } )
}

// Does the model keep state that only a snapshot can take back (qwen35)?
@ llm_is_recurrent Llm h → b {
    : ~ b r F
    ( __lm_with h \ inout LlmImpl m → v { = r | . m hybrid > . m kwin 0 } )
    ^ r
}

@ llm_prefill Llm h ( Vec i ) ids → v { ( llm_prefill_range h ids 0 ( vec_len [i] ids ) 0 ) }
