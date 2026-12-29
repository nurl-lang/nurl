// packages/nurllama/src/kernels.nu — the LLM decode ops as GPU kernels.
//
// Every kernel is a CHECKED kernel (packages/gpukit): it reaches device memory
// only through LD / ST (and LD16 / LD32 / LD4) over the buffers its launcher
// binds, and every index is checked against that buffer's length. A launcher
// takes the buffers themselves — GkBuf for floats, GkBBuf for a weight's GGUF
// bytes — never their addresses, so a wrong size or offset can give a wrong
// number but never a read or write outside the model's memory: every
// launcher is a plain safe function, and so is the engine that calls them.
// The same kernels run on gpukit's CPU backend.
//
// A launcher RECORDS its launch and appends it to a plan (a Vec GkLaunch);
// the engine records one evaluation's launches and replays them, giving the
// next call only the scalars that changed (its position).
//
// Layout contracts (ggml row-major, ne0 fastest):
//   weight W[out,in]  → W[r*in + c], matvec y[r] = Σc W[r*in+c]·x[c]
//   K/V cache         → cache[t*(n_kv·hd) + kh*hd + d]
//   q/k activations   → x[h*hd + d]
//
// Offsets are scalars, not views: `woff` (bytes of a quantised W, elements
// of an f32 / f16 one), `xoff` and `yoff` (elements) move a launch inside its
// buffers — a MoE expert's rows, the last position's activation — without a
// view whose start would break the alignment the word loads rely on.

$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`
$ `deps/gpu/src/gpu.nu`
$ `deps/gpukit/src/gpukit.nu`
$ `deps/gpukit/src/dev.nu`
$ `stdlib/ext/env.nu`
$ `downkern.nu`
$ `siftkern.nu`

// The type of 4-bit weights laid out by columns (LkW.gt; downkern.nu): no ggml type.
: i LK_MX4_COLS 1039

// f16 packed without loss (pbf.nu).
: i LK_PBF 1041

// A weight tensor on the device, in its GGUF form: `gt` the ggml type and
// `q` its bytes (the quantised blocks — or, for the float types, the f32 /
// f16 elements' bytes), and for the float types the same memory as f32
// (`f`, gt 0) or halves (`h`, gt 1). Q8_0 and MXFP4 are held in the SPLIT row
// layout lk_repack produces.
// An EXL3 weight (gt ≥ LK_EXL3, see exl3.nu): `q` its trellis, `h` its
// input then output sign vectors (suh | svh), `f` its codebook's value
// table and `aux` the scratch its matvec rotates through — both shared by
// every weight of the model that uses them.
: LkW { i gt GkBBuf q GkBuf f GkHBuf h GkBuf aux }

@ lk_w_none → LkW { ^ @ LkW { -1 ( gk_bbuf_none ) ( gk_buf_none GK_F32 ) ( gk_hbuf_none ) ( gk_buf_none GK_F32 ) } }

@ lk_w_ok LkW w → b { ^ >= . w gt 0 }

// Record `body` over `c`, append it to `plan`. F (and why, on stderr — a
// refused kernel is a bug in this file) when it is refused.
@ _lk_rec GpuKit kit inout GkCall c s name s body i nblocks i block inout ( Vec GkLaunch ) plan → b {
    : GkLaunch l ( gk_record_dev kit c name body nblocks block )
    ? ( gk_launch_ok l ) {} {
        ( nurl_eprint `nurllama: kernel ` ) ( nurl_eprint name ) ( nurl_eprint `: ` )
        ( nurl_eprintln ( gk_checked_error c ) )
        ^ F
    }
    ( vec_push [GkLaunch] plan l )
    ^ T
}

// _lk_rec with the body made by `mk` only when the kernel is not known yet:
// `tag` stands for it, and must say everything the body depends on. For the
// launchers that assemble their source — on every launch it cost more than
// the launch (the int8 GEMM: a quarter of a prompt's time).
@ _lk_rec_tag GpuKit kit inout GkCall c s name s tag ( @ String ) mk i nblocks i block inout ( Vec GkLaunch ) plan → b {
    : GkLaunch l ( gk_record_dev_tagged kit c name tag mk nblocks block )
    ? ( gk_launch_ok l ) {} {
        ( nurl_eprint `nurllama: kernel ` ) ( nurl_eprint name ) ( nurl_eprint `: ` )
        ( nurl_eprintln ( gk_checked_error c ) )
        ^ F
    }
    ( vec_push [GkLaunch] plan l )
    ^ T
}

// ── per-replay scalars in device memory ─────────────────────────────
//
// A plan replayed as a CUDA graph cannot have its launches' arguments
// changed; the few that change from replay to replay — the position
// (rope, the KV row written), the attention's key count, a rollback's
// state slot — are read instead from PRM, a small i64 device buffer the
// host writes before each replay: PRM[0] = pos0, PRM[1] = npos0,
// PRM[2] = sfrom. While lk_prm_on is in force, the kernels that take them
// are built that way (their scalar bound under a spare name).
: LkPrm { b on GkBuf buf }

@ __lk_prm0 → ( Locked LkPrm ) { ^ ( locked_new [LkPrm] @ LkPrm { F ( gk_buf_none GK_I64 ) } ) }

: ( Locked LkPrm ) g_lk_prm ( __lk_prm0 )

@ lk_prm_on GkBuf b → v {
    : ~ LkPrm st ( locked_take [LkPrm] g_lk_prm )
    = . st on T
    = . st buf ( gk_buf_view b 0 ( gk_buf_len b ) )
    ( locked_restore [LkPrm] g_lk_prm st )
}

@ lk_prm_off → v {
    : ~ LkPrm st ( locked_take [LkPrm] g_lk_prm )
    = . st on F
    = . st buf ( gk_buf_none GK_I64 )
    ( locked_restore [LkPrm] g_lk_prm st )
}

@ lk_prm_active → b {
    : LkPrm st ( locked_take [LkPrm] g_lk_prm )
    : b r . st on
    ( locked_restore [LkPrm] g_lk_prm st )
    ^ r
}

// Scalar `name` (value v) of call c: bound as is, or — PRM on — read from
// PRM[slot] (times mul) by a line the caller puts first in the body.
@ _lk_pscalar inout GkCall c s name i v i slot i mul → String {
    : ~ LkPrm st ( locked_take [LkPrm] g_lk_prm )
    : b on . st on
    : GkBuf pb ( gk_buf_view . st buf 0 ( gk_buf_len . st buf ) )
    ( locked_restore [LkPrm] g_lk_prm st )
    ? on {} {
        ( gk_call_i64 c name v )
        ^ ( string_new )
    }
    ? < ( __gkc_find_name c `PRM` ) 0 { ( gk_call_dev_in c `PRM` pb ) } {}
    : ~ String o ( string_from `long long ` )
    ( string_push_str o name ) ( string_push_str o ` = LD(PRM, ` ) ( string_push_int o slot ) ( string_push_str o `) * ` ) ( string_push_int o mul ) ( string_push_str o `;
` )
    ^ o
}

@ __gkc_find_name GkCall c s name → i {
    : i n ( vec_len [String] . c names )
    : ~ i k 0
    ~ < k n {
        ? != 0 ( nurl_str_eq ( string_data ( vec_at [String] . c names k ) ) name ) { ^ k } {}
        = k + k 1
    }
    ^ -1
}

// sfrom (lk_ssm_conv / lk_deltanet): from PRM[2] while PRM is on and the
// call has slots; -1 without them.
@ _lk_psfrom inout GkCall c GkBuf sk i sfrom → String {
    ? ( gk_buf_ok sk ) { ^ ( _lk_pscalar c `sfrom` sfrom 2 1 ) } {}
    ( gk_call_i64 c `sfrom` -1 )
    ^ ( string_new )
}

// Replay `plan`, in order. F on a device error.
@ lk_run ( Vec GkLaunch ) plan → b {
    : ~ b r T
    : ~ i j 0
    ~ & r < j ( vec_len [GkLaunch] plan ) {
        = r ( gk_replay ( vec_at [GkLaunch] plan j ) )
        = j + j 1
    }
    ^ r
}

// Give scalar `name` of the plan's launch `at` the value `x`.
@ lk_set inout ( Vec GkLaunch ) plan i at s name i x → b {
    ^ ( vec_apply [GkLaunch b] plan at F \ inout GkLaunch l → b { ^ ( gk_launch_set_i64 l name x ) } )
}

@ __lk_cat3 s a s b s c → String {
    : ~ String o ( string_from a )
    ( string_push_str o b ) ( string_push_str o c )
    ^ o
}

// ── matvec: y[yoff + b·rows + r] = Σc W[r, c] · x[xoff + b·cols + c] ──

// One thread per output: the portable f32 matvec.
@ __lk_mv_body → s {
    ^ `if (gid < rows * batch) {
    long long b = gid / rows;
    long long r = gid % rows;
    long long w0 = woff + r * cols;
    long long x0 = xoff + b * cols;
    float acc = 0.0f;
    for (long long c = 0; c < cols; c++) { acc += LD(W, w0 + c) * LD(x, x0 + c); }
    ST(y, yoff + b * rows + r, acc);
}`
}

// The f16 one: W bound as halves, read exactly as floats.
@ __lk_mv_f16_body → s { ^ ( __lk_mv_body ) }

// One WARP per output row (CUDA): the 32 lanes stride through the row
// together, so each warp's loads are one contiguous span, and a shuffle
// reduction folds the lane partials. `INNER` walks lane's share of row r
// for position b into `acc`.
@ __lk_warp s inner → String {
    ^ ( __lk_cat3 `long long warp = gid >> 5;
long long lane = gid & 31;
long long b = warp / rows;
long long r = warp % rows;
float acc = 0.0f;
if (warp < rows * batch) {
    long long x0 = xoff + b * cols;
` inner `
}
for (int off = 16; off > 0; off >>= 1) { acc += SHFL_DOWN(acc, off); }
if (warp < rows * batch && lane == 0) { ST(y, yoff + b * rows + r, acc); }` )
}

// The word-wide forms with four warps a row (a block of 128): warp `part`
// takes every fourth block of the row, the four sums join in shared memory.
// More loads in flight per row: +3% on a wide matrix, +12% on a long one
// (ffn_down, 68 blocks a row) over a warp a row. `inner` is a __lk_warp body
// whose block loop is rewritten to start at `part` and step 4.
@ __lk_warp4 s inner → String {
    : String body ( string_replace ( string_replace ( string_from inner ) `for (long long blk = 0; blk < nb; blk++)` `for (long long blk = part; blk < nb; blk += 4)` ) `for (long long blk = lane; blk < nb; blk += 32)` `for (long long blk = lane + 32 * part; blk < nb; blk += 128)` )
    ^ ( __lk_cat3 `SHARED_F(red4, 4);
long long part = tid >> 5;
long long lane = tid & 31;
long long b = bid / rows;
long long r = bid % rows;
float acc = 0.0f;
{
    long long x0 = xoff + b * cols;
` ( string_data body ) `
}
for (int off = 16; off > 0; off >>= 1) { acc += SHFL_DOWN(acc, off); }
if (lane == 0) { ST(red4, part, acc); }
SYNC();
if (tid == 0) { ST(y, yoff + b * rows + r, LD(red4, 0) + LD(red4, 1) + LD(red4, 2) + LD(red4, 3)); }` )
}

// The body of a __lk_warp kernel (what __lk_warp wraps), recovered from it.
// (eight products' values are read before the first is added: a lane that read,
// added and read again waited 64 times in a row of 2048)
@ __lk_mv_f32_w → String {
    : ~ String o ( string_from `    long long w0 = woff + r * cols;
    long long c = lane;
    for (; c + 224 < cols; c += 256) {
` )
    : ~ i k 0
    ~ < k 8 {
        : String t ( string_from `        float a@ = LD(W, w0 + c + #);
        float b@ = LD(x, x0 + c + #);
` )
        : ~ String at ( string_new )
        ( string_push_int at * 32 k )
        : ~ String ks ( string_new )
        ( string_push_int ks k )
        ( string_push_str o ( string_data ( string_replace ( string_replace t `@` ( string_data ks ) ) `#` ( string_data at ) ) ) )
        = k + k 1
    }
    ( string_push_str o `        acc += a0 * b0;
        acc += a1 * b1;
        acc += a2 * b2;
        acc += a3 * b3;
        acc += a4 * b4;
        acc += a5 * b5;
        acc += a6 * b6;
        acc += a7 * b7;
    }
    for (; c < cols; c += 32) { acc += LD(W, w0 + c) * LD(x, x0 + c); }` )
    ^ ( __lk_warp ( string_data o ) )
}

// The same for a chunk of positions: a warp takes four rows by eight of
// them. Its lanes stride through the rows as a warp a (row, position) does
// — each of the 32 sums is made of the same products in the same order, so
// the result is that kernel's to the bit — but a weight and an x element are
// each read once for the tile, not once a sum. (The last tile of either kind
// is moved back to lie inside, and writes some sums twice, the same.) At
// least 4 rows and 8 positions.
@ __lk_mv_f32_wt → String {
    : ~ String o ( string_from `long long warp = gid >> 5;
int lane = (int)(gid & 31);
long long nrt = (rows + 3) / 4;
long long r0 = min(4 * (warp % nrt), rows - 4);
long long b0 = min(8 * (warp / nrt), batch - 8);
` )
    : ~ i r 0
    ~ < r 4 {
        : ~ i b 0
        ~ < b 8 { ( __lk_wt_acc o r b `float ` ` = 0.0f; ` ) = b + b 1 }
        ( string_push_str o `
` )
        = r + r 1
    }
    ( string_push_str o `WIN2(ww, W, woff + r0 * cols, 4, cols, cols);
WIN2(xw, x, xoff + b0 * cols, 8, cols, cols);
if (ROWS(ww) == 4 && ROWS(xw) == 8 && COLS(ww) == COLS(xw)) {
    for (int c = lane; c < COLS(ww); c += 32) {
` )
    = r 0
    ~ < r 4 {
        ( string_push_str o `        float w` ) ( string_push_int o r ) ( string_push_str o ` = LD2(ww, ` ) ( string_push_int o r ) ( string_push_str o `, c);
` )
        = r + r 1
    }
    : ~ i b 0
    ~ < b 8 {
        ( string_push_str o `        float x` ) ( string_push_int o b ) ( string_push_str o ` = LD2(xw, ` ) ( string_push_int o b ) ( string_push_str o `, c);
` )
        = b + b 1
    }
    = r 0
    ~ < r 4 {
        ( string_push_str o `        ` )
        = b 0
        ~ < b 8 {
            ( __lk_wt_acc o r b `` ` += w` )
            ( string_push_int o r ) ( string_push_str o ` * x` ) ( string_push_int o b ) ( string_push_str o `; ` )
            = b + b 1
        }
        ( string_push_str o `
` )
        = r + r 1
    }
    ( string_push_str o `    }
}
for (int off = 16; off > 0; off >>= 1) {
` )
    = r 0
    ~ < r 4 {
        = b 0
        ~ < b 8 {
            ( __lk_wt_acc o r b `    ` ` += SHFL_DOWN(` )
            ( __lk_wt_acc o r b `` `, off);
` )
            = b + b 1
        }
        = r + r 1
    }
    ( string_push_str o `}
if (lane == 0) {
` )
    = r 0
    ~ < r 4 {
        = b 0
        ~ < b 8 {
            ( string_push_str o `    ST(y, yoff + (b0 + ` ) ( string_push_int o b ) ( string_push_str o `) * rows + r0 + ` ) ( string_push_int o r )
            ( __lk_wt_acc o r b `, ` `);
` )
            = b + b 1
        }
        = r + r 1
    }
    ( string_push_str o `}` )
    ^ o
}

// The tile's sum of row r and position b, between `pre` and `post`.
@ __lk_wt_acc inout String o i r i b s pre s post → v {
    ( string_push_str o pre ) ( string_push_str o `a` ) ( string_push_int o r ) ( string_push_str o `_` ) ( string_push_int o b ) ( string_push_str o post )
}

// Batch-reuse matvecs: one thread per output ROW, looping over the batch
// positions in register tiles, so each weight element is read from DRAM
// once per 32-position tile instead of once per position. The per-output
// summation order is the scalar kernels', so results are bit-exact.
@ __lk_mv_f32_b → s {
    ^ `LOCAL_F(acc, 32);
if (gid < rows) {
    long long r = gid;
    long long w0 = woff + r * cols;
    for (long long b0 = 0; b0 < batch; b0 += 32) {
        long long bn = batch - b0;
        if (bn > 32) { bn = 32; }
        for (long long t = 0; t < bn; t++) { ST(acc, t, 0.0f); }
        for (long long c = 0; c < cols; c++) {
            float wv = LD(W, w0 + c);
            for (long long t = 0; t < bn; t++) { ST(acc, t, LD(acc, t) + wv * LD(x, xoff + (b0 + t) * cols + c)); }
        }
        for (long long t = 0; t < bn; t++) { ST(y, yoff + (b0 + t) * rows + r, LD(acc, t)); }
    }
}`
}

// ── Q8_0, in the SPLIT row layout (lk_q8_repack) ─────────────────────
//
// A row of nb blocks is [nb f16 scales][nb × 32 int8 quants], nb·34 bytes:
// with an even nb the quant region is 4-byte aligned, so a block is eight
// 32-bit words of quants against eight float4s of x — 16 loads instead of
// 64, and the accumulation keeps the byte-at-a-time left fold, so the
// result is the same bit for bit. Odd nb (tiny test models) reads bytes.

// `sub` += the block's 32 quants (words from byte QB) · x (from XB).
@ __lk_q8_dot s qb s xb → String {
    : ~ String o ( string_from `UNROLL for (int k8 = 0; k8 < 8; k8++) {
                long long qa8 = ` )
    ( string_push_str o qb )
    ( string_push_str o ` + k8 * 4;
                unsigned int qq = ((((qa8) & 3) == 0) ? LD32(W, qa8) : (LD16(W, qa8) | (LD16(W, (qa8) + 2) << 16)));
                float xa = 0.0f;
                float xc = 0.0f;
                float xe = 0.0f;
                float xg = 0.0f;
                LD4(x, ` )
    ( string_push_str o xb )
    ( string_push_str o ` + k8 * 4, xa, xc, xe, xg);
                sub += (float)(signed char)(qq) * xa;
                sub += (float)(signed char)(qq >> 8) * xc;
                sub += (float)(signed char)(qq >> 16) * xe;
                sub += (float)(signed char)(qq >> 24) * xg;
            }` )
    ^ o
}

// The byte form of the same dot, for odd nb.
@ __lk_q8_dotb s qb s xb → String {
    : ~ String o ( string_from `for (int j = 0; j < 32; j++) { sub += (float)(signed char)LD(W, ` )
    ( string_push_str o qb ) ( string_push_str o ` + j) * LD(x, ` ) ( string_push_str o xb ) ( string_push_str o ` + j); }` )
    ^ o
}

// The block loop of one row against one x row: `LANE0`/`STEP` 0/1 for a
// thread's own walk, lane/32 for a warp's.
@ __lk_q8_row s from s step → String {
    : ~ String o ( string_from `    long long nb = cols / 32;
    long long w0 = woff + r * nb * 34;
    long long q0 = w0 + nb * 2;
    if ((nb & 1) == 0) {
        for (long long blk = ` )
    ( string_push_str o from ) ( string_push_str o `; blk < nb; blk += ` ) ( string_push_str o step ) ( string_push_str o `) {
            float d = F16(LD16(W, w0 + blk * 2));
            float sub = 0.0f;
            ` )
    ( string_push_str o ( string_data ( __lk_q8_dot `q0 + blk * 32` `x0 + blk * 32` ) ) )
    ( string_push_str o `
            acc += d * sub;
        }
    } else {
        for (long long blk = ` )
    ( string_push_str o from ) ( string_push_str o `; blk < nb; blk += ` ) ( string_push_str o step ) ( string_push_str o `) {
            float d = F16(LD16(W, w0 + blk * 2));
            float sub = 0.0f;
            ` )
    ( string_push_str o ( string_data ( __lk_q8_dotb `q0 + blk * 32` `x0 + blk * 32` ) ) )
    ( string_push_str o `
            acc += d * sub;
        }
    }` )
    ^ o
}

@ __lk_mv_q8_0 → String {
    ^ ( __lk_cat3 `if (gid < rows * batch) {
    long long b = gid / rows;
    long long r = gid % rows;
    long long x0 = xoff + b * cols;
    float acc = 0.0f;
` ( string_data ( __lk_q8_row `0` `1` ) ) `
    ST(y, yoff + b * rows + r, acc);
}` )
}

@ __lk_mv_q8_0_w → String { ^ ( __lk_warp ( string_data ( __lk_q8_row `lane` `32` ) ) ) }

// q8_0 (the split per-row layout) with a BLOCK of 256 threads a row: each
// thread takes 4-byte words of the row's quants (word w is element 4w of
// block w / 8), the partials joined by shuffles and the block's eight warp
// sums in shared memory. For the short, wide matrices of a decode step —
// a DeltaNet layer's alpha and beta projections are 48 × 5120 — where a
// warp a row leaves most of the GPU idle. x's rows must start 16-byte
// aligned (lk_matvec checks).
@ __lk_mv_q8_0_bk → s {
    ^ `SHARED_F(red, 8);
long long rb = bid;
long long b = rb / rows;
long long r = rb % rows;
long long x0 = xoff + b * cols;
long long nb = cols / 32;
long long w0 = woff + r * nb * 34;
long long q0 = w0 + nb * 2;
long long nw = cols / 4;
float acc = 0.0f;
for (long long w = tid; w < nw; w += 256) {
    float d = F16(LD16(W, w0 + 2 * (w >> 3)));
    unsigned int qw = ((((q0 + 4 * w) & 3) == 0) ? LD32(W, q0 + 4 * w) : (LD16(W, q0 + 4 * w) | (LD16(W, (q0 + 4 * w) + 2) << 16)));
    float xa0;
    float xa1;
    float xa2;
    float xa3;
    LD4(x, x0 + 4 * w, xa0, xa1, xa2, xa3);
    acc += d * ((float)(signed char)(qw & 255u) * xa0 + (float)(signed char)((qw >> 8) & 255u) * xa1 + (float)(signed char)((qw >> 16) & 255u) * xa2 + (float)(signed char)(qw >> 24) * xa3);
}
for (int m = 16; m > 0; m >>= 1) { acc += SHFL_XOR(acc, m); }
if ((tid & 31) == 0) { ST(red, tid >> 5, acc); }
SYNC();
if (tid == 0) {
    float tot = 0.0f;
    for (int u = 0; u < 8; u++) { tot += LD(red, u); }
    ST(y, yoff + b * rows + r, tot);
}`
}

// Two q8_0 matvecs of `rows` rows each over the same x — a DeltaNet
// layer's beta and alpha projections (48 × 5120) — in one launch of the
// block-a-row kernel: y ← W·x, y2 ← W2·x. (CUDA, rows < 2048, few
// positions; two launches of 2.4 µs were most of their cost.)
@ lk_matvec2_q8 GpuKit kit LkW w i woff LkW w2 i woff2 GkBuf x i xoff GkBuf y GkBuf y2 i rows i cols i batch inout ( Vec GkLaunch ) plan → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_bytes_in c `W` . w q ) ( gk_call_bytes_in c `W2` . w2 q )
    ( gk_call_dev_in c `x` x ) ( gk_call_dev c `y` y ) ( gk_call_dev c `y2` y2 )
    ( gk_call_i64 c `rows` rows ) ( gk_call_i64 c `cols` cols ) ( gk_call_i64 c `batch` batch )
    ( gk_call_i64 c `woff` woff ) ( gk_call_i64 c `woff2` woff2 ) ( gk_call_i64 c `xoff` xoff )
    ^ ( _lk_rec kit c `nl_mv2_q8_0_bk` `SHARED_F(red, 8);
long long nrb = rows * batch;
bool two = bid >= nrb;
long long rb = two ? bid - nrb : bid;
long long b = rb / rows;
long long r = rb % rows;
long long x0 = xoff + b * cols;
long long nb = cols / 32;
long long w0 = (two ? woff2 : woff) + r * nb * 34;
long long q0 = w0 + nb * 2;
long long nw = cols / 4;
float acc = 0.0f;
for (long long w = tid; w < nw; w += 256) {
    long long da = w0 + 2 * (w >> 3);
    long long qa = q0 + 4 * w;
    float d = F16(two ? LD16(W2, da) : LD16(W, da));
    unsigned int qw = (qa & 3) == 0 ? (two ? LD32(W2, qa) : LD32(W, qa)) : (two ? (LD16(W2, qa) | (LD16(W2, qa + 2) << 16)) : (LD16(W, qa) | (LD16(W, qa + 2) << 16)));
    float xa0;
    float xa1;
    float xa2;
    float xa3;
    LD4(x, x0 + 4 * w, xa0, xa1, xa2, xa3);
    acc += d * ((float)(signed char)(qw & 255u) * xa0 + (float)(signed char)((qw >> 8) & 255u) * xa1 + (float)(signed char)((qw >> 16) & 255u) * xa2 + (float)(signed char)(qw >> 24) * xa3);
}
for (int m = 16; m > 0; m >>= 1) { acc += SHFL_XOR(acc, m); }
if ((tid & 31) == 0) { ST(red, tid >> 5, acc); }
SYNC();
if (tid == 0) {
    float tot = 0.0f;
    for (int u = 0; u < 8; u++) { tot += LD(red, u); }
    if (two) { ST(y2, b * rows + r, tot); } else { ST(y, b * rows + r, tot); }
}` * 2 * rows batch 256 plan )
}

// q8_0 (split layout) with few rows over many positions — a DeltaNet
// layer's alpha and beta projections (48 × 5120) on a prefill chunk: a
// warp takes 4 positions × 8 rows, each lane a word of each row per step
// (a row's word serves the four positions, a position's x word the eight
// rows), the partials joined by shuffles. The block-a-row kernel took
// 104 µs a chunk: it re-read x for every row.
@ __lk_mv_q8_0_sr → String {
    : ~ String o ( string_from `long long gw = bid * 8 + (tid >> 5);
long long lane = tid & 31;
long long ngr = (rows + 7) / 8;
long long p0 = (gw / ngr) * 4;
long long r0 = (gw % ngr) * 8;
long long nb = cols / 32;
long long rb = nb * 34;
long long nw = cols / 4;
` )
    : ~ i q 0
    ~ < q 4 {
        ( string_push_str o `long long xp` ) ( string_push_int o q ) ( string_push_str o ` = xoff + (p0 + ` ) ( string_push_int o q ) ( string_push_str o ` < batch ? p0 + ` ) ( string_push_int o q ) ( string_push_str o ` : 0) * cols;
` )
        = q + q 1
    }
    : ~ i r 0
    ~ < r 8 {
        ( string_push_str o `long long wb` ) ( string_push_int o r ) ( string_push_str o ` = woff + (r0 + ` ) ( string_push_int o r ) ( string_push_str o ` < rows ? r0 + ` ) ( string_push_int o r ) ( string_push_str o ` : rows - 1) * rb;
` )
        = q 0
        ~ < q 4 { ( string_push_str o `float a` ) ( string_push_int o r ) ( string_push_char o 95 ) ( string_push_int o q ) ( string_push_str o ` = 0.0f;
` ) = q + q 1 }
        = r + r 1
    }
    ( string_push_str o `for (long long w = lane; w < nw; w += 32) {
` )
    = q 0
    ~ < q 4 {
        ( string_push_str o `    float x` ) ( string_push_int o q ) ( string_push_str o `a; float x` ) ( string_push_int o q ) ( string_push_str o `b; float x` ) ( string_push_int o q ) ( string_push_str o `c; float x` ) ( string_push_int o q ) ( string_push_str o `d;
    LD4(x, xp` ) ( string_push_int o q ) ( string_push_str o ` + 4 * w, x` ) ( string_push_int o q ) ( string_push_str o `a, x` ) ( string_push_int o q ) ( string_push_str o `b, x` ) ( string_push_int o q ) ( string_push_str o `c, x` ) ( string_push_int o q ) ( string_push_str o `d);
` )
        = q + q 1
    }
    = r 0
    ~ < r 8 {
        ( string_push_str o `    {
    long long qa = wb` ) ( string_push_int o r ) ( string_push_str o ` + 2 * nb + 4 * w;
    float d = F16(LD16(W, wb` ) ( string_push_int o r ) ( string_push_str o ` + 2 * (w >> 3)));
    unsigned int qw = (((qa & 3) == 0) ? LD32(W, qa) : (LD16(W, qa) | (LD16(W, qa + 2) << 16)));
    float w0 = d * (float)(signed char)(qw & 255u);
    float w1 = d * (float)(signed char)((qw >> 8) & 255u);
    float w2 = d * (float)(signed char)((qw >> 16) & 255u);
    float w3 = d * (float)(signed char)(qw >> 24);
` )
        = q 0
        ~ < q 4 {
            ( string_push_str o `    a` ) ( string_push_int o r ) ( string_push_char o 95 ) ( string_push_int o q ) ( string_push_str o ` += w0 * x` )
            ( string_push_int o q ) ( string_push_str o `a + w1 * x` ) ( string_push_int o q ) ( string_push_str o `b + w2 * x` ) ( string_push_int o q ) ( string_push_str o `c + w3 * x` ) ( string_push_int o q ) ( string_push_str o `d;
` )
            = q + q 1
        }
        ( string_push_str o `    }
` )
        = r + r 1
    }
    ( string_push_str o `}
` )
    = r 0
    ~ < r 8 {
        = q 0
        ~ < q 4 {
            ( string_push_str o `for (int m = 16; m > 0; m >>= 1) { a` ) ( string_push_int o r ) ( string_push_char o 95 ) ( string_push_int o q ) ( string_push_str o ` += SHFL_XOR(a` ) ( string_push_int o r ) ( string_push_char o 95 ) ( string_push_int o q ) ( string_push_str o `, m); }
if (lane == ` ) ( string_push_int o + * r 4 q ) ( string_push_str o ` && r0 + ` ) ( string_push_int o r ) ( string_push_str o ` < rows && p0 + ` ) ( string_push_int o q ) ( string_push_str o ` < batch) { ST(y, yoff + (p0 + ` ) ( string_push_int o q ) ( string_push_str o `) * rows + r0 + ` ) ( string_push_int o r ) ( string_push_str o `, a` ) ( string_push_int o r ) ( string_push_char o 95 ) ( string_push_int o q ) ( string_push_str o `); }
` )
            = q + q 1
        }
        = r + r 1
    }
    ^ o
}

// The host's (CPU backend) single-position q8_0 matvec. Four blocks at a
// time: their 128 products in one loop the host compiler vectorises (no
// sum in it, so the products are the same floats however many it takes at
// once), then four sums, each in its element order, added to the row's
// total in block order — the bits of one element at a time on a backend
// that does not fuse a multiply into an add (the CPU backend; a GPU fuses
// and takes the warp kernels). A host adds one float a cycle on one port
// and converts bytes on the same one, so the element-at-a-time loop is
// bound by that port, not by its loads.
@ __lk_mv_q8_0_h → String {
    ^ ( string_from `LOCAL_F(pr, 128);
if (gid < rows * batch) {
    long long b = gid / rows;
    long long r = gid % rows;
    long long x0 = xoff + b * cols;
    long long nb = cols / 32;
    long long w0 = woff + r * nb * 34;
    long long q0 = w0 + nb * 2;
    float acc = 0.0f;
    long long blk = 0;
    for (; blk + 4 <= nb; blk += 4) {
        WIN(wq, W, q0 + blk * 32, 128);
        WIN(xw, x, x0 + blk * 32, 128);
        if (LEN(wq) == 128 && LEN(xw) == 128) {
            for (int j = 0; j < 128; j++) { ST(pr, j, (float)(signed char)LD(wq, j) * LD(xw, j)); }
        }
        float s0 = 0.0f;
        float s1 = 0.0f;
        float s2 = 0.0f;
        float s3 = 0.0f;
        for (int j = 0; j < 32; j++) {
            s0 += LD(pr, j);
            s1 += LD(pr, 32 + j);
            s2 += LD(pr, 64 + j);
            s3 += LD(pr, 96 + j);
        }
        acc += F16(LD16(W, w0 + blk * 2)) * s0;
        acc += F16(LD16(W, w0 + blk * 2 + 2)) * s1;
        acc += F16(LD16(W, w0 + blk * 2 + 4)) * s2;
        acc += F16(LD16(W, w0 + blk * 2 + 6)) * s3;
    }
    for (; blk < nb; blk++) {
        WIN(we, W, q0 + blk * 32, 32);
        WIN(xe, x, x0 + blk * 32, 32);
        float sv = 0.0f;
        for (int j = 0; j < LEN(we) && j < LEN(xe); j++) { sv += (float)(signed char)LD(we, j) * LD(xe, j); }
        acc += F16(LD16(W, w0 + blk * 2)) * sv;
    }
    ST(y, yoff + b * rows + r, acc);
}` )
}

// The batch-reuse form: a thread per row walks every batch position. The
// host's (the CPU backend): the row's block converted once, then a 2-D
// window — the block's 32 columns down the batch's rows — read position by
// position, each sum in its element order (the bits of the GPU's form). A
// host adds one float a cycle on one port; the compiler vectorises this
// loop ACROSS positions (a sum a lane, every one still in order), which
// needs the 32 products written out: given a loop, it vectorises that loop
// instead (its products, the sum still one at a time).
@ __lk_mv_q8_0_bh → String {
    : ~ String o ( string_from `LOCAL_F(acc, 32);
LOCAL_F(qf, 32);
if (gid < rows) {
    long long r = gid;
    long long nb = cols / 32;
    long long w0 = woff + r * nb * 34;
    long long q0 = w0 + nb * 2;
    for (long long b0 = 0; b0 < batch; b0 += 32) {
        long long bn = batch - b0;
        if (bn > 32) { bn = 32; }
        for (int t = 0; t < 32; t++) { ST(acc, t, 0.0f); }
        for (long long blk = 0; blk < nb; blk++) {
            float d = F16(LD16(W, w0 + blk * 2));
            WIN(wq, W, q0 + blk * 32, 32);
            if (LEN(wq) == 32) {
                for (int j = 0; j < 32; j++) { ST(qf, j, (float)(signed char)LD(wq, j)); }
            }
            WIN2(xb, x, xoff + b0 * cols + blk * 32, bn, cols, 32);
            if (COLS(xb) == 32) {
                for (int t = 0; t < ROWS(xb); t++) {
                    float sub = 0.0f;
` )
    : ~ i c 0
    ~ < c 32 {
        ( string_push_str o `                    sub += LD(qf, ` ) ( string_push_int o c ) ( string_push_str o `) * LD2(xb, t, ` ) ( string_push_int o c ) ( string_push_str o `);
` )
        = c + c 1
    }
    ( string_push_str o `                    ST(acc, t, LD(acc, t) + d * sub);
                }
            }
        }
        for (long long t = 0; t < bn; t++) { ST(y, yoff + (b0 + t) * rows + r, LD(acc, t)); }
    }
}` )
    ^ o
}

// The GPU's: a position at a time, the words and float4s of the warp
// kernels' dot (a GPU overlaps the rows' threads instead).
@ __lk_mv_q8_0_b → String {
    ^ ( string_from `LOCAL_F(acc, 32);
if (gid < rows) {
    long long r = gid;
    long long nb = cols / 32;
    long long w0 = woff + r * nb * 34;
    long long q0 = w0 + nb * 2;
    for (long long b0 = 0; b0 < batch; b0 += 32) {
        long long bn = batch - b0;
        if (bn > 32) { bn = 32; }
        for (long long t = 0; t < bn; t++) { ST(acc, t, 0.0f); }
        if ((nb & 1) == 0) {
            for (long long blk = 0; blk < nb; blk++) {
                float d = F16(LD16(W, w0 + blk * 2));
                for (long long t = 0; t < bn; t++) {
                    float sub = 0.0f;
                    UNROLL for (int k8 = 0; k8 < 8; k8++) {
                unsigned int qq = LD32(W, q0 + blk * 32 + k8 * 4);
                float xa = 0.0f;
                float xc = 0.0f;
                float xe = 0.0f;
                float xg = 0.0f;
                LD4(x, xoff + (b0 + t) * cols + blk * 32 + k8 * 4, xa, xc, xe, xg);
                sub += (float)(signed char)(qq) * xa;
                sub += (float)(signed char)(qq >> 8) * xc;
                sub += (float)(signed char)(qq >> 16) * xe;
                sub += (float)(signed char)(qq >> 24) * xg;
            }
                    ST(acc, t, LD(acc, t) + d * sub);
                }
            }
        } else {
            for (long long blk = 0; blk < nb; blk++) {
                float d = F16(LD16(W, w0 + blk * 2));
                for (long long t = 0; t < bn; t++) {
                    float sub = 0.0f;
                    for (int j = 0; j < 32; j++) { sub += (float)(signed char)LD(W, q0 + blk * 32 + j) * LD(x, xoff + (b0 + t) * cols + blk * 32 + j); }
                    ST(acc, t, LD(acc, t) + d * sub);
                }
            }
        }
        for (long long t = 0; t < bn; t++) { ST(y, yoff + (b0 + t) * rows + r, LD(acc, t)); }
    }
}` )
}

// ── the other quantised formats: dequantise IN the matvec ───────────
//
// The weights stay on the device in their GGUF block form — a Q4_K row is
// 4.5 bits a weight instead of 32 — and each kernel decodes a block into
// registers as it walks the row. Block layouts are ggml's, byte for byte.

// Q4_0: 18-byte blocks of 32 — f16 d, 16 bytes of nibbles.
@ __lk_q4_0_blk → s {
    ^ `            long long bp = w0 + blk * 18;
            float d = F16(LD16(W, bp));
            long long xb = x0 + blk * 32;
            for (int j = 0; j < 16; j++) {
                int q = (int)LD(W, bp + 2 + j);
                acc += d * ((float)((q & 15) - 8)) * LD(x, xb + j);
                acc += d * ((float)((q >> 4) - 8)) * LD(x, xb + j + 16);
            }`
}

@ __lk_mv_q4_0 → String {
    ^ ( __lk_cat3 `if (gid < rows * batch) {
    long long b = gid / rows;
    long long r = gid % rows;
    long long x0 = xoff + b * cols;
    long long nb = cols / 32;
    long long w0 = woff + r * nb * 18;
    float acc = 0.0f;
    for (long long blk = 0; blk < nb; blk++) {
` ( __lk_q4_0_blk ) `
    }
    ST(y, yoff + b * rows + r, acc);
}` )
}

@ __lk_mv_q4_0_w → String {
    ^ ( __lk_warp ( string_data ( __lk_cat3 `    long long nb = cols / 32;
    long long w0 = woff + r * nb * 18;
    for (long long blk = lane; blk < nb; blk += 32) {
` ( __lk_q4_0_blk ) `
    }` ) ) )
}

// Q4_K / Q5_K: a sub-block's 6-bit scale and min, packed into 12 bytes.
@ __lk_k_scales s s → String {
    : ~ String o ( string_from `int sV = 0;
                int mV = 0;
                if (` )
    ( string_push_str o s ) ( string_push_str o ` < 4) { sV = (int)LD(W, sc + ` ) ( string_push_str o s ) ( string_push_str o `) & 63; mV = (int)LD(W, sc + ` ) ( string_push_str o s ) ( string_push_str o ` + 4) & 63; }
                else {
                    sV = ((int)LD(W, sc + ` ) ( string_push_str o s ) ( string_push_str o ` + 4) & 15) | (((int)LD(W, sc + ` ) ( string_push_str o s ) ( string_push_str o ` - 4) >> 6) << 4);
                    mV = ((int)LD(W, sc + ` ) ( string_push_str o s ) ( string_push_str o ` + 4) >> 4) | (((int)LD(W, sc + ` ) ( string_push_str o s ) ( string_push_str o `) >> 6) << 4);
                }` )
    ^ o
}

// The same, read through `kb`, a window over the whole super-block.
@ __lk_k_scales_w s s → String {
    : ~ String o ( string_from `int sV = 0;
                int mV = 0;
                if (` )
    ( string_push_str o s ) ( string_push_str o ` < 4) { sV = (int)LD(kb, 4 + ` ) ( string_push_str o s ) ( string_push_str o `) & 63; mV = (int)LD(kb, 8 + ` ) ( string_push_str o s ) ( string_push_str o `) & 63; }
                else {
                    sV = ((int)LD(kb, 8 + ` ) ( string_push_str o s ) ( string_push_str o `) & 15) | (((int)LD(kb, ` ) ( string_push_str o s ) ( string_push_str o `) >> 6) << 4);
                    mV = ((int)LD(kb, 8 + ` ) ( string_push_str o s ) ( string_push_str o `) >> 4) | (((int)LD(kb, 4 + ` ) ( string_push_str o s ) ( string_push_str o `) >> 6) << 4);
                }` )
    ^ o
}

// Q4_K: 144-byte super-block of 256 — d, dmin (f16), 12 packed 6-bit
// scale/min pairs, 128 nibble bytes. Sub-block s takes its 32 values from
// the low (even s) or high (odd s) nibbles of bytes [s/2*32 …]. Q5_K
// (176 bytes) adds 32 bytes carrying each value's 5th bit.
// Q4_K (five = F) / Q5_K (five = T), one block of the row (w0, x0, blk).
@ __lk_qk_blk b five → String {
    : ~ String o ( string_from `        long long bp = w0 + blk * ` )
    ( string_push_str o ? five `176` `144` )
    ( string_push_str o `;
        float d = F16(LD16(W, bp));
        float dmin = F16(LD16(W, bp + 2));
        long long sc = bp + 4;
        long long qh = bp + 16;
        long long qs = bp + ` )
    ( string_push_str o ? five `48` `16` )
    ( string_push_str o `;
        long long xb = x0 + blk * 256;
        for (int s = 0; s < 8; s++) {
            ` )
    ( string_push_str o ( string_data ( __lk_k_scales `s` ) ) )
    ( string_push_str o `
            float d1 = d * sV;
            float m1 = dmin * mV;
            long long qb = qs + (s / 2) * 32;
            long long xs = xb + s * 32;
            int hi = s & 1;
            float sub = 0.0f;
            float msum = 0.0f;
            for (int l = 0; l < 32; l++) {
                int qv = (int)LD(W, qb + l);
                int q = hi ? (qv >> 4) : (qv & 15);
` )
    ? five {
        ( string_push_str o `                int hbit = ((int)LD(W, qh + l) >> s) & 1;
                sub += (float)(q + (hbit << 4)) * LD(x, xs + l);
` )
    } {
        ( string_push_str o `                sub += (float)q * LD(x, xs + l);
` )
    }
    ( string_push_str o `                msum += LD(x, xs + l);
            }
            acc += d1 * sub - m1 * msum;
        }` )
    ^ o
}

@ __lk_mv_qk_scalar b five → String { ^ ( __lk_mv_blk_scalar 256 ? five 176 144 ( __lk_qk_blk five ) ) }

// The warp walks the row's blocks TOGETHER and the 32 lanes split each
// block's quants: lane l takes byte l of each 32-byte nibble group, so one
// warp load is 32 contiguous bytes and the matching x load 32 contiguous
// floats. Giving each lane its own block — the obvious partition — makes
// every warp load touch 32 separate cache lines.
// The warp form: the warp walks the row's blocks together and lane l takes
// byte l of every 32-byte group (one warp load = 32 contiguous bytes, the
// matching x load 32 contiguous floats). A block is a window — its
// offsets are constants and the lane, so whole-length windows leave no
// check in the block.
@ __lk_mv_qk_warp b five → String {
    : s bs ? five `176` `144`
    : ~ String o ( string_from `    long long nb = cols / 256;
    long long w0 = woff + r * nb * ` )
    ( string_push_str o bs )
    ( string_push_str o `;
    for (long long blk = 0; blk < nb; blk++) {
        long long bp = w0 + blk * ` )
    ( string_push_str o bs )
    ( string_push_str o `;
        float d = F16(LD16(W, bp));
        float dmin = F16(LD16(W, bp + 2));
        WIN(kb, W, bp, ` )
    ( string_push_str o bs )
    ( string_push_str o `);
        WIN(xw, x, x0 + blk * 256, 256);
        if (LEN(kb) == ` )
    ( string_push_str o bs )
    ( string_push_str o ` && LEN(xw) == 256) {
` )
    ? five { ( string_push_str o `        int hbits = (int)LD(kb, 16 + lane);
` ) } {}
    // the eight sub-blocks written out: every offset a constant plus the
    // lane (an offset of two loop counters keeps its check)
    : ~ i j 0
    ~ < j 4 {
        ( string_push_str o `        int q` ) ( string_push_int o j ) ( string_push_str o ` = (int)LD(kb, ` )
        ( string_push_int o + ? five 48 16 * j 32 ) ( string_push_str o ` + lane);
` )
        = j + j 1
    }
    : ~ i sb 0
    ~ < sb 8 {
        : ~ String sn ( string_new )
        ( string_push_int sn sb )
        ( string_push_str o `        {
                ` )
        ( string_push_str o ( string_data ( __lk_k_scales_w ( string_data sn ) ) ) )
        ( string_push_str o `
                float xv = LD(xw, ` ) ( string_push_int o * sb 32 ) ( string_push_str o ` + lane);
                int qq = ` )
        ( string_push_str o `q` ) ( string_push_int o / sb 2 ) ( string_push_str o ? == 1 % sb 2 ` >> 4` ` & 15` )
        ? five { ( string_push_str o ` | (((hbits >> ` ) ( string_push_int o sb ) ( string_push_str o `) & 1) << 4)` ) } {}
        ( string_push_str o `;
                acc += (d * sV) * ((float)qq * xv) - (dmin * mV) * xv;
        }
` )
        = sb + sb 1
    }
    ( string_push_str o `        }
    }` )
    ^ ( __lk_warp ( string_data o ) )
}

// Q6_K: 210-byte super-block of 256 — 128 low-nibble bytes, 64 bytes of
// upper 2 bits, 16 int8 scales, f16 d. Sixteen 16-element groups.
@ __lk_q6_k_blk → s {
    ^ `            long long bp = w0 + blk * 210;
            long long ql = bp;
            long long qh = bp + 128;
            long long sc = bp + 192;
            float d = F16(LD16(W, bp + 208));
            long long xb = x0 + blk * 256;
            for (int n = 0; n < 2; n++) {
                long long ql0 = ql + n * 64;
                long long qh0 = qh + n * 32;
                long long sc0 = sc + n * 8;
                long long xn = xb + n * 128;
                for (int l = 0; l < 32; l++) {
                    int is = l / 16;
                    int h = (int)LD(W, qh0 + l);
                    int b1 = (int)LD(W, ql0 + l);
                    int b2 = (int)LD(W, ql0 + l + 32);
                    int q1 = ((b1 & 15) | ((h & 3) << 4)) - 32;
                    int q2 = ((b2 & 15) | (((h >> 2) & 3) << 4)) - 32;
                    int q3 = ((b1 >> 4) | (((h >> 4) & 3) << 4)) - 32;
                    int q4 = ((b2 >> 4) | (((h >> 6) & 3) << 4)) - 32;
                    acc += d * (float)(signed char)LD(W, sc0 + is) * (float)q1 * LD(x, xn + l);
                    acc += d * (float)(signed char)LD(W, sc0 + is + 2) * (float)q2 * LD(x, xn + l + 32);
                    acc += d * (float)(signed char)LD(W, sc0 + is + 4) * (float)q3 * LD(x, xn + l + 64);
                    acc += d * (float)(signed char)LD(W, sc0 + is + 6) * (float)q4 * LD(x, xn + l + 96);
                }
            }`
}

@ __lk_mv_q6_k → String {
    ^ ( __lk_cat3 `if (gid < rows * batch) {
    long long b = gid / rows;
    long long r = gid % rows;
    long long x0 = xoff + b * cols;
    long long nb = cols / 256;
    long long w0 = woff + r * nb * 210;
    float acc = 0.0f;
    for (long long blk = 0; blk < nb; blk++) {
` ( __lk_q6_k_blk ) `
    }
    ST(y, yoff + b * rows + r, acc);
}` )
}

// The warp form: a lane per block, the block and its 256 x values as
// windows — every offset a constant plus the loop's counter, which bounds
// it, so no check is left in the block. (The block's quarters are written
// out: an offset of two counters, or of a counter's l / 16, keeps its
// check.)
@ __lk_mv_q6_k_w → String {
    ^ ( __lk_warp `    long long nb = cols / 256;
    long long w0 = woff + r * nb * 210;
    for (long long blk = lane; blk < nb; blk += 32) {
        long long bp = w0 + blk * 210;
        float d = F16(LD16(W, bp + 208));
        WIN(kb, W, bp, 210);
        WIN(xw, x, x0 + blk * 256, 256);
        if (LEN(kb) == 210 && LEN(xw) == 256) {
            for (int l = 0; l < 16; l++) {
                int h = (int)LD(kb, 128 + l);
                int b1 = (int)LD(kb, 0 + l);
                int b2 = (int)LD(kb, 32 + l);
                int q1 = ((b1 & 15) | ((h & 3) << 4)) - 32;
                int q2 = ((b2 & 15) | (((h >> 2) & 3) << 4)) - 32;
                int q3 = ((b1 >> 4) | (((h >> 4) & 3) << 4)) - 32;
                int q4 = ((b2 >> 4) | (((h >> 6) & 3) << 4)) - 32;
                acc += d * (float)(signed char)LD(kb, 192) * (float)q1 * LD(xw, 0 + l);
                acc += d * (float)(signed char)LD(kb, 194) * (float)q2 * LD(xw, 32 + l);
                acc += d * (float)(signed char)LD(kb, 196) * (float)q3 * LD(xw, 64 + l);
                acc += d * (float)(signed char)LD(kb, 198) * (float)q4 * LD(xw, 96 + l);
            }
            for (int l = 16; l < 32; l++) {
                int h = (int)LD(kb, 128 + l);
                int b1 = (int)LD(kb, 0 + l);
                int b2 = (int)LD(kb, 32 + l);
                int q1 = ((b1 & 15) | ((h & 3) << 4)) - 32;
                int q2 = ((b2 & 15) | (((h >> 2) & 3) << 4)) - 32;
                int q3 = ((b1 >> 4) | (((h >> 4) & 3) << 4)) - 32;
                int q4 = ((b2 >> 4) | (((h >> 6) & 3) << 4)) - 32;
                acc += d * (float)(signed char)LD(kb, 193) * (float)q1 * LD(xw, 0 + l);
                acc += d * (float)(signed char)LD(kb, 195) * (float)q2 * LD(xw, 32 + l);
                acc += d * (float)(signed char)LD(kb, 197) * (float)q3 * LD(xw, 64 + l);
                acc += d * (float)(signed char)LD(kb, 199) * (float)q4 * LD(xw, 96 + l);
            }
            for (int l = 0; l < 16; l++) {
                int h = (int)LD(kb, 160 + l);
                int b1 = (int)LD(kb, 64 + l);
                int b2 = (int)LD(kb, 96 + l);
                int q1 = ((b1 & 15) | ((h & 3) << 4)) - 32;
                int q2 = ((b2 & 15) | (((h >> 2) & 3) << 4)) - 32;
                int q3 = ((b1 >> 4) | (((h >> 4) & 3) << 4)) - 32;
                int q4 = ((b2 >> 4) | (((h >> 6) & 3) << 4)) - 32;
                acc += d * (float)(signed char)LD(kb, 200) * (float)q1 * LD(xw, 128 + l);
                acc += d * (float)(signed char)LD(kb, 202) * (float)q2 * LD(xw, 160 + l);
                acc += d * (float)(signed char)LD(kb, 204) * (float)q3 * LD(xw, 192 + l);
                acc += d * (float)(signed char)LD(kb, 206) * (float)q4 * LD(xw, 224 + l);
            }
            for (int l = 16; l < 32; l++) {
                int h = (int)LD(kb, 160 + l);
                int b1 = (int)LD(kb, 64 + l);
                int b2 = (int)LD(kb, 96 + l);
                int q1 = ((b1 & 15) | ((h & 3) << 4)) - 32;
                int q2 = ((b2 & 15) | (((h >> 2) & 3) << 4)) - 32;
                int q3 = ((b1 >> 4) | (((h >> 4) & 3) << 4)) - 32;
                int q4 = ((b2 >> 4) | (((h >> 6) & 3) << 4)) - 32;
                acc += d * (float)(signed char)LD(kb, 201) * (float)q1 * LD(xw, 128 + l);
                acc += d * (float)(signed char)LD(kb, 203) * (float)q2 * LD(xw, 160 + l);
                acc += d * (float)(signed char)LD(kb, 205) * (float)q3 * LD(xw, 192 + l);
                acc += d * (float)(signed char)LD(kb, 207) * (float)q4 * LD(xw, 224 + l);
            }
        }
    }` )
}

// Q5_0 (22-byte blocks: f16 d, 32 fifth bits, 16 nibble bytes) and Q5_1
// (24 bytes: d and a min m). The fifth bits are a 32-bit word at an even,
// not always 4-aligned, offset: two 16-bit loads.
@ __lk_mv_q5 b one → String {
    : ~ String o ( string_from `if (gid < rows * batch) {
    long long b = gid / rows;
    long long r = gid % rows;
    long long x0 = xoff + b * cols;
    long long nb = cols / 32;
    long long w0 = woff + r * nb * ` )
    ( string_push_str o ? one `24` `22` )
    ( string_push_str o `;
    float acc = 0.0f;
    for (long long blk = 0; blk < nb; blk++) {
        long long bp = w0 + blk * ` )
    ( string_push_str o ? one `24` `22` )
    ( string_push_str o `;
        float d = F16(LD16(W, bp));
` )
    ? one {
        ( string_push_str o `        float m = F16(LD16(W, bp + 2));
        unsigned int qh = LD16(W, bp + 4) | (LD16(W, bp + 6) << 16);
        long long qs = bp + 8;
` )
    } {
        ( string_push_str o `        unsigned int qh = LD16(W, bp + 2) | (LD16(W, bp + 4) << 16);
        long long qs = bp + 6;
` )
    }
    ( string_push_str o `        long long xb = x0 + blk * 32;
        float sub = 0.0f;
` )
    ? one { ( string_push_str o `        float msum = 0.0f;
` ) } {}
    ( string_push_str o `        for (int j = 0; j < 16; j++) {
            int h0 = ((qh >> j) & 1u) << 4;
            int h1 = ((qh >> (j + 16)) & 1u) << 4;
            int qv = (int)LD(W, qs + j);
` )
    ? one {
        ( string_push_str o `            sub += (float)((qv & 15) | h0) * LD(x, xb + j);
            sub += (float)((qv >> 4) | h1) * LD(x, xb + j + 16);
            msum += LD(x, xb + j) + LD(x, xb + j + 16);
        }
        acc += d * sub + m * msum;
` )
    } {
        ( string_push_str o `            sub += (float)(((qv & 15) | h0) - 16) * LD(x, xb + j);
            sub += (float)(((qv >> 4) | h1) - 16) * LD(x, xb + j + 16);
        }
        acc += d * sub;
` )
    }
    ( string_push_str o `    }
    ST(y, yoff + b * rows + r, acc);
}` )
    ^ o
}

// Warp: 32 lanes, 16 bytes of quants per block — lanes 0..15 take one
// block's bytes, lanes 16..31 the next block's: two blocks per step.
@ __lk_mv_q5_w b one → String {
    : ~ String o ( string_from `    long long nb = cols / 32;
    long long w0 = woff + r * nb * ` )
    ( string_push_str o ? one `24` `22` )
    ( string_push_str o `;
    for (long long blk = lane >> 4; blk < nb; blk += 2) {
        long long bp = w0 + blk * ` )
    ( string_push_str o ? one `24` `22` )
    ( string_push_str o `;
        int j = (int)(lane & 15);
        float d = F16(LD16(W, bp));
` )
    ? one {
        ( string_push_str o `        float m = F16(LD16(W, bp + 2));
        unsigned int qh = LD16(W, bp + 4) | (LD16(W, bp + 6) << 16);
        int q = (int)LD(W, bp + 8 + j);
` )
    } {
        ( string_push_str o `        unsigned int qh = LD16(W, bp + 2) | (LD16(W, bp + 4) << 16);
        int q = (int)LD(W, bp + 6 + j);
` )
    }
    ( string_push_str o `        long long xs = x0 + blk * 32;
        int h0 = ((qh >> j) & 1u) << 4;
        int h1 = ((qh >> (j + 16)) & 1u) << 4;
` )
    ? one {
        ( string_push_str o `        acc += (d * (float)((q & 15) | h0) + m) * LD(x, xs + j);
        acc += (d * (float)((q >> 4) | h1) + m) * LD(x, xs + j + 16);
    }` )
    } {
        ( string_push_str o `        acc += d * (float)(((q & 15) | h0) - 16) * LD(x, xs + j);
        acc += d * (float)(((q >> 4) | h1) - 16) * LD(x, xs + j + 16);
    }` )
    }
    ^ ( __lk_warp ( string_data o ) )
}

// ── IQ4_NL / IQ4_XS / Q3_K ──────────────────────────────────────────
//
// IQ4_NL and IQ4_XS index ggml's non-linear 4-bit codebook (kvalues_iq4nl:
// -127 … 113, denser near zero). The sixteen int8 entries ride in two
// 64-bit constants and a nibble picks its byte — no table in memory.
@ __lk_iq4 s e → String {
    : ~ String o ( string_from `(float)(signed char)((((` )
    ( string_push_str o e ) ( string_push_str o `) & 8) ? 0x7159453526190D01ULL : 0xF6EADDCFBFAD9881ULL) >> (((` )
    ( string_push_str o e ) ( string_push_str o `) & 7) * 8))` )
    ^ o
}

// IQ4_NL: 18-byte blocks of 32 — f16 d, 16 nibble bytes in Q4_0's order
// (low nibbles are elements 0..15). value = d·kv[q].
@ __lk_iq4_nl_blk → String {
    : ~ String o ( string_from `            long long bp = w0 + blk * 18;
            float d = F16(LD16(W, bp));
            long long xb = x0 + blk * 32;
            for (int j = 0; j < 16; j++) {
                int q = (int)LD(W, bp + 2 + j);
                acc += d * ` )
    ( string_push_str o ( string_data ( __lk_iq4 `q & 15` ) ) )
    ( string_push_str o ` * LD(x, xb + j);
                acc += d * ` )
    ( string_push_str o ( string_data ( __lk_iq4 `q >> 4` ) ) )
    ( string_push_str o ` * LD(x, xb + j + 16);
            }` )
    ^ o
}

// IQ4_XS: 136-byte super-block of 256 — f16 d, u16 of high scale bits, 4
// bytes of low scale nibbles, 128 nibble bytes: eight IQ4_NL-shaped
// sub-blocks of 32, sub-block ib under d·(scale − 32).
@ __lk_iq4_xs_blk → String {
    : ~ String o ( string_from `            long long bp = w0 + blk * 136;
            float d = F16(LD16(W, bp));
            int sh = (int)LD16(W, bp + 2);
            long long xb = x0 + blk * 256;
            for (int ib = 0; ib < 8; ib++) {
                int ls = (((int)LD(W, bp + 4 + ib / 2) >> (4 * (ib & 1))) & 15) | (((sh >> (2 * ib)) & 3) << 4);
                float dl = d * (float)(ls - 32);
                for (int j = 0; j < 16; j++) {
                    int q = (int)LD(W, bp + 8 + ib * 16 + j);
                    acc += dl * ` )
    ( string_push_str o ( string_data ( __lk_iq4 `q & 15` ) ) )
    ( string_push_str o ` * LD(x, xb + ib * 32 + j);
                    acc += dl * ` )
    ( string_push_str o ( string_data ( __lk_iq4 `q >> 4` ) ) )
    ( string_push_str o ` * LD(x, xb + ib * 32 + j + 16);
                }
            }` )
    ^ o
}

// Q3_K: 110-byte super-block of 256 — 32 bytes of high-bit mask, 64 bytes
// of 2-bit quants, 12 bytes packing sixteen 6-bit scales, f16 d. Element
// 128·n + 32·j + k (k < 32) is bits 2j..2j+1 of quant byte 32·n + k, minus
// 4 unless bit 4·n + j of mask byte k is set, under scale 8·n + 2·j + k/16;
// scale `is` keeps its low nibble in byte is (is < 8) or the high nibble of
// byte is − 8, and its top two bits at 2·(is/4) of byte 8 + is%4.
@ __lk_q3_k_scale → s {
    ^ `int is = 8 * n + 2 * j + (k >> 4);
                    int lo = is < 8 ? ((int)LD(W, sc + is) & 15) : ((int)LD(W, sc + is - 8) >> 4);
                    int hi = ((int)LD(W, sc + 8 + (is & 3)) >> (2 * (is >> 2))) & 3;`
}

@ __lk_q3_k_blk → String {
    ^ ( __lk_cat3 `            long long bp = w0 + blk * 110;
            long long sc = bp + 96;
            float d = F16(LD16(W, bp + 108));
            long long xb = x0 + blk * 256;
            for (int n = 0; n < 2; n++) {
                for (int j = 0; j < 4; j++) {
                    for (int k = 0; k < 32; k++) {
                    ` ( __lk_q3_k_scale ) `
                    int q = ((int)LD(W, bp + 32 + 32 * n + k) >> (2 * j)) & 3;
                    int m = ((int)LD(W, bp + k) >> (4 * n + j)) & 1;
                    acc += d * (float)((lo | (hi << 4)) - 32) * (float)(m ? q : q - 4) * LD(x, xb + 128 * n + 32 * j + k);
                    }
                }
            }` )
}

// Q2_K: 84-byte super-block of 256 — 16 scale bytes (a 4-bit scale low, a
// 4-bit min high), 64 bytes of 2-bit quants, f16 d, f16 dmin. Group g of 16
// (g = 8·n + 2·j + h) is elements 16·g … 16·g + 15: bits 2j..2j+1 of quant
// bytes 32·n + 16·h + l, under d·(scale g) and dmin·(min g). A group's sums
// Σ q·x and Σ x come first, then acc += (d·sc)·s − (dmin·m)·Σx — the order
// the CPU form (__lk_q2_k_blk_h) adds in too.
@ __lk_q2_k_blk → s {
    ^ `            long long bp = w0 + blk * 84;
            float d = F16(LD16(W, bp + 80));
            float dmin = F16(LD16(W, bp + 82));
            long long xb = x0 + blk * 256;
            for (int g = 0; g < 16; g++) {
                int sc = (int)LD(W, bp + g);
                long long qo = bp + 16 + 32 * (g >> 3) + 16 * (g & 1);
                int sh = 2 * ((g >> 1) & 3);
                float s = 0.0f;
                float m = 0.0f;
                for (int l = 0; l < 16; l++) {
                    float xv = LD(x, xb + 16 * g + l);
                    s += (float)(((int)LD(W, qo + l) >> sh) & 3) * xv;
                    m += xv;
                }
                acc += (d * (float)(sc & 15)) * s - (dmin * (float)(sc >> 4)) * m;
            }`
}

// The CPU backend's: the block and its 256 x values as windows (checked
// once), every product q·x first in a loop the host compiler vectorises
// (pr, 256 floats: LOCAL_F before the kernel's body), then each group's
// two sums.
@ __lk_q2_k_blk_h → s {
    ^ `            long long bp = w0 + blk * 84;
            float d = F16(LD16(W, bp + 80));
            float dmin = F16(LD16(W, bp + 82));
            WIN(kb, W, bp, 84);
            WIN(xw, x, x0 + blk * 256, 256);
            if (LEN(kb) == 84 && LEN(xw) == 256) {
                for (int n = 0; n < 2; n++) {
                    for (int j = 0; j < 4; j++) {
                        for (int l = 0; l < 32; l++) {
                            int q = (int)LD(kb, 16 + 32 * n + l);
                            ST(pr, 128 * n + 32 * j + l, (float)((q >> (2 * j)) & 3) * LD(xw, 128 * n + 32 * j + l));
                        }
                    }
                }
                for (int g = 0; g < 16; g++) {
                    float s = 0.0f;
                    float m = 0.0f;
                    for (int l = 0; l < 16; l++) {
                        s += LD(pr, 16 * g + l);
                        m += LD(xw, 16 * g + l);
                    }
                    int sc = (int)LD(kb, g);
                    acc += (d * (float)(sc & 15)) * s - (dmin * (float)(sc >> 4)) * m;
                }
            }`
}

// Q2_K's warp form, lane k: quant bytes k and 32 + k (16·(k/16) + k%16 of
// each half's run) — four elements from each, one per shift.
@ __lk_mv_q2_k_w → String {
    ^ ( __lk_warp `    long long nb = cols / 256;
    long long w0 = woff + r * nb * 84;
    int k = (int)lane;
    int h = k >> 4;
    for (long long blk = 0; blk < nb; blk++) {
        long long bp = w0 + blk * 84;
        float d = F16(LD16(W, bp + 80));
        float dmin = F16(LD16(W, bp + 82));
        long long xb = x0 + blk * 256;
        for (int n = 0; n < 2; n++) {
            int qb = (int)LD(W, bp + 16 + 32 * n + k);
            for (int j = 0; j < 4; j++) {
                int sc = (int)LD(W, bp + 8 * n + 2 * j + h);
                float xv = LD(x, xb + 128 * n + 32 * j + k);
                acc += (d * (float)(sc & 15)) * ((float)((qb >> (2 * j)) & 3) * xv) - (dmin * (float)(sc >> 4)) * xv;
            }
        }
    }` )
}

// One thread per (position, row): the portable form, and the CPU backend's.
@ __lk_mv_blk_scalar i blk i bsz String body → String { ^ ( __lk_mv_blk_pre `` blk bsz body ) }

// The same with `pre` ahead of the kernel's body (a LOCAL_F a block body
// writes its products to).
@ __lk_mv_blk_pre s pre i blk i bsz String body → String {
    : ~ String o ( string_from pre )
    ( string_push_str o `if (gid < rows * batch) {
    long long b = gid / rows;
    long long r = gid % rows;
    long long x0 = xoff + b * cols;
    long long nb = cols / ` )
    ( string_push_int o blk )
    ( string_push_str o `;
    long long w0 = woff + r * nb * ` )
    ( string_push_int o bsz )
    ( string_push_str o `;
    float acc = 0.0f;
    for (long long blk = 0; blk < nb; blk++) {
` )
    ( string_push_str o ( string_data body ) )
    ( string_push_str o `
    }
    ST(y, yoff + b * rows + r, acc);
}` )
    ^ o
}

// The warp forms. IQ4_NL: lanes 0..15 take one block's bytes, 16..31 the
// next block's, as Q5_0's does. IQ4_XS and Q3_K: the warp walks the row's
// super-blocks together, lane l reading byte l of every 32-byte run, so a
// warp load is 32 contiguous bytes and the x load beside it 32 floats.
@ __lk_mv_iq4_nl_w → String {
    : ~ String o ( string_from `    long long nb = cols / 32;
    long long w0 = woff + r * nb * 18;
    for (long long blk = lane >> 4; blk < nb; blk += 2) {
        long long bp = w0 + blk * 18;
        int j = (int)(lane & 15);
        float d = F16(LD16(W, bp));
        int q = (int)LD(W, bp + 2 + j);
        long long xs = x0 + blk * 32;
        acc += d * ` )
    ( string_push_str o ( string_data ( __lk_iq4 `q & 15` ) ) )
    ( string_push_str o ` * LD(x, xs + j);
        acc += d * ` )
    ( string_push_str o ( string_data ( __lk_iq4 `q >> 4` ) ) )
    ( string_push_str o ` * LD(x, xs + j + 16);
    }` )
    ^ ( __lk_warp ( string_data o ) )
}

// IQ4_XS, lane l: byte l + 32·p of the quants is sub-block 2·p + l/16,
// element j = l % 16 (low nibble) and j + 16 (high).
@ __lk_mv_iq4_xs_w → String {
    : ~ String o ( string_from `    long long nb = cols / 256;
    long long w0 = woff + r * nb * 136;
    int h = (int)(lane >> 4);
    int j = (int)(lane & 15);
    for (long long blk = 0; blk < nb; blk++) {
        long long bp = w0 + blk * 136;
        float d = F16(LD16(W, bp));
        int sh = (int)LD16(W, bp + 2);
        long long xb = x0 + blk * 256;
        for (int p = 0; p < 4; p++) {
            int ib = 2 * p + h;
            int ls = (((int)LD(W, bp + 4 + p) >> (4 * h)) & 15) | (((sh >> (2 * ib)) & 3) << 4);
            float dl = d * (float)(ls - 32);
            int q = (int)LD(W, bp + 8 + 32 * p + lane);
            acc += dl * ` )
    ( string_push_str o ( string_data ( __lk_iq4 `q & 15` ) ) )
    ( string_push_str o ` * LD(x, xb + ib * 32 + j);
            acc += dl * ` )
    ( string_push_str o ( string_data ( __lk_iq4 `q >> 4` ) ) )
    ( string_push_str o ` * LD(x, xb + ib * 32 + j + 16);
        }
    }` )
    ^ ( __lk_warp ( string_data o ) )
}

// Q3_K, lane k: mask byte k, quant bytes k and 32 + k — eight elements
// from each quant byte, one per (n, j).
@ __lk_mv_q3_k_w → String {
    ^ ( __lk_warp ( string_data ( __lk_cat3 `    long long nb = cols / 256;
    long long w0 = woff + r * nb * 110;
    int k = (int)lane;
    for (long long blk = 0; blk < nb; blk++) {
        long long bp = w0 + blk * 110;
        long long sc = bp + 96;
        float d = F16(LD16(W, bp + 108));
        int mk = (int)LD(W, bp + k);
        long long xb = x0 + blk * 256;
        for (int n = 0; n < 2; n++) {
            int qb = (int)LD(W, bp + 32 + 32 * n + k);
            for (int j = 0; j < 4; j++) {
                    ` ( __lk_q3_k_scale ) `
                int q = (qb >> (2 * j)) & 3;
                int m = (mk >> (4 * n + j)) & 1;
                acc += d * (float)((lo | (hi << 4)) - 32) * (float)(m ? q : q - 4) * LD(x, xb + 128 * n + 32 * j + k);
            }
        }
    }` ) ) )
}

// ── word-wide warp matvecs (decode) ─────────────────────────────────
//
// One warp per output row; the warp walks the row's super-blocks together
// and lane l reads WORD l of each block's quants (32 lanes · 4 bytes = one
// coalesced 128-byte load), decodes only the one or two sub-block scales
// its eight values need, and reads its x values as float4s. The byte-wide
// forms above read a byte a lane and decoded every scale in every lane:
// two to five times the memory traffic's worth of instructions.
// `x0` must be a multiple of 4 for LD4: lk_matvec takes these forms only
// when xoff is (rows of x are whole multiples of 256), the byte-wide ones
// otherwise.

// x[i..i+3] into p0..p3 with one LD4 — the word-wide forms run only where
// x's rows start 16-byte aligned (lk_matvec checks), so there is no
// scalar fallback in them: that branch alone cost a tenth of the bandwidth.
@ __lk_x4 s p s idx → String {
    : ~ String o ( string_from `float ` )
    ( string_push_str o p ) ( string_push_str o `0; float ` ) ( string_push_str o p ) ( string_push_str o `1; float ` )
    ( string_push_str o p ) ( string_push_str o `2; float ` ) ( string_push_str o p ) ( string_push_str o `3;
        LD4(x, ` ) ( string_push_str o idx ) ( string_push_str o `, ` )
    ( string_push_str o p ) ( string_push_str o `0, ` ) ( string_push_str o p ) ( string_push_str o `1, ` )
    ( string_push_str o p ) ( string_push_str o `2, ` ) ( string_push_str o p ) ( string_push_str o `3);
` )
    ^ o
}

// Q4_K (five = F) / Q5_K (five = T). Lane l: quant bytes 4l..4l+3 are
// elements p..p+3 (p = 4·(l % 8)) of sub-blocks a = 2·(l / 8) (low
// nibbles) and a + 1 (high nibbles).
@ __lk_mv_qk_w2 b five b four → String {
    : s bs ? five `176` `144`
    : ~ String o ( string_from `    long long nb = cols / 256;
    long long w0 = woff + r * nb * ` )
    ( string_push_str o bs )
    ( string_push_str o `;
    int jg = (int)(lane >> 3);
    int p = (int)((lane & 7) * 4);
    int a = 2 * jg;
    int k = a & 3;
    int sh8 = 8 * (a & 3);
    int sh8b = 8 * ((a + 1) & 3);
    for (long long blk = 0; blk < nb; blk++) {
        long long bp = w0 + blk * ` )
    ( string_push_str o bs )
    ( string_push_str o `;
        unsigned int dm = LD32(W, bp);
        float d = F16(dm & 65535u);
        float dmin = F16(dm >> 16);
        unsigned int s0 = LD32(W, bp + 4);
        unsigned int s1 = LD32(W, bp + 8);
        unsigned int s2 = LD32(W, bp + 12);
        int ba0 = (int)((s0 >> sh8) & 255u);
        int ba1 = (int)((s1 >> sh8) & 255u);
        int ba2 = (int)((s2 >> sh8) & 255u);
        int bb0 = (int)((s0 >> sh8b) & 255u);
        int bb1 = (int)((s1 >> sh8b) & 255u);
        int bb2 = (int)((s2 >> sh8b) & 255u);
        int sca = a < 4 ? (ba0 & 63) : ((ba2 & 15) | ((ba0 >> 6) << 4));
        int mna = a < 4 ? (ba1 & 63) : ((ba2 >> 4) | ((ba1 >> 6) << 4));
        int scb = (a + 1) < 4 ? (bb0 & 63) : ((bb2 & 15) | ((bb0 >> 6) << 4));
        int mnb = (a + 1) < 4 ? (bb1 & 63) : ((bb2 >> 4) | ((bb1 >> 6) << 4));
        unsigned int qw = LD32(W, bp + ` )
    ( string_push_str o ? five `48` `16` )
    ( string_push_str o ` + 4 * lane);
` )
    ? five { ( string_push_str o `        unsigned int hw = LD32(W, bp + 16 + p);
` ) } {}
    ( string_push_str o `        long long xi = x0 + blk * 256 + a * 32 + p;
` )
    ( string_push_str o ( string_data ( __lk_x4 `xa` `xi` ) ) )
    ( string_push_str o ( string_data ( __lk_x4 `xb` `xi + 32` ) ) )
    ( string_push_str o `        float qa0 = (float)((qw & 15u)` )
    ? five { ( string_push_str o ` | (((hw >> a) & 1u) << 4)` ) } {}
    ( string_push_str o `);
        float qa1 = (float)(((qw >> 8) & 15u)` )
    ? five { ( string_push_str o ` | (((hw >> (8 + a)) & 1u) << 4)` ) } {}
    ( string_push_str o `);
        float qa2 = (float)(((qw >> 16) & 15u)` )
    ? five { ( string_push_str o ` | (((hw >> (16 + a)) & 1u) << 4)` ) } {}
    ( string_push_str o `);
        float qa3 = (float)(((qw >> 24) & 15u)` )
    ? five { ( string_push_str o ` | (((hw >> (24 + a)) & 1u) << 4)` ) } {}
    ( string_push_str o `);
        float qb0 = (float)(((qw >> 4) & 15u)` )
    ? five { ( string_push_str o ` | (((hw >> (a + 1)) & 1u) << 4)` ) } {}
    ( string_push_str o `);
        float qb1 = (float)(((qw >> 12) & 15u)` )
    ? five { ( string_push_str o ` | (((hw >> (9 + a)) & 1u) << 4)` ) } {}
    ( string_push_str o `);
        float qb2 = (float)(((qw >> 20) & 15u)` )
    ? five { ( string_push_str o ` | (((hw >> (17 + a)) & 1u) << 4)` ) } {}
    ( string_push_str o `);
        float qb3 = (float)(((qw >> 28) & 15u)` )
    ? five { ( string_push_str o ` | (((hw >> (25 + a)) & 1u) << 4)` ) } {}
    ( string_push_str o `);
        float sa = qa0 * xa0 + qa1 * xa1 + qa2 * xa2 + qa3 * xa3;
        float ma = xa0 + xa1 + xa2 + xa3;
        float sb = qb0 * xb0 + qb1 * xb1 + qb2 * xb2 + qb3 * xb3;
        float mb = xb0 + xb1 + xb2 + xb3;
        acc += d * (float)sca * sa - dmin * (float)mna * ma + d * (float)scb * sb - dmin * (float)mnb * mb;
    }` )
    ? four { ^ ( __lk_warp4 ( string_data o ) ) } {}
    ^ ( __lk_warp ( string_data o ) )
}

// Q6_K: 210-byte super-blocks — 2-byte aligned only, so words are read as
// two halves. Lane l: low-nibble bytes 4l..4l+3 lie in half n = l / 16 at
// offset o = 4·(l % 16); o < 32 holds elements 128n + o.. (low nibbles) and
// 128n + 64 + o.. (high), o ≥ 32 elements 128n + o.. and 128n + 64 + o..,
// with their upper bits at shift 0/4 or 2/6 of qh[32n + o % 32 ..].
@ __lk_mv_q6_k_w2 b four → String {
    : ~ String o ( string_from `    long long nb = cols / 256;
    long long w0 = woff + r * nb * 210;
    int hn = (int)(lane >> 4);
    int of = (int)((lane & 15) * 4);
    int lq = of & 31;
    int up = of >> 5;
    for (long long blk = 0; blk < nb; blk++) {
        long long bp = w0 + blk * 210;
        float d = F16(LD16(W, bp + 208));
        long long qo = bp + 64 * hn + of;
        unsigned int qw = LD16(W, qo) | (LD16(W, qo + 2) << 16);
        long long ho = bp + 128 + 32 * hn + lq;
        unsigned int hw = LD16(W, ho) | (LD16(W, ho + 2) << 16);
        int sh = 2 * up;
        int is = 8 * hn + (lq >> 4) + 2 * up;
        float sl = d * (float)(signed char)LD(W, bp + 192 + is);
        float shh = d * (float)(signed char)LD(W, bp + 192 + is + 4);
        long long xi = x0 + blk * 256 + 128 * hn + of;
` )
    ( string_push_str o ( string_data ( __lk_x4 `xa` `xi` ) ) )
    ( string_push_str o ( string_data ( __lk_x4 `xb` `xi + 64` ) ) )
    ( string_push_str o `        float la0 = (float)((int)((qw & 15u) | (((hw >> sh) & 3u) << 4)) - 32);
        float la1 = (float)((int)(((qw >> 8) & 15u) | (((hw >> (8 + sh)) & 3u) << 4)) - 32);
        float la2 = (float)((int)(((qw >> 16) & 15u) | (((hw >> (16 + sh)) & 3u) << 4)) - 32);
        float la3 = (float)((int)(((qw >> 24) & 15u) | (((hw >> (24 + sh)) & 3u) << 4)) - 32);
        float lb0 = (float)((int)(((qw >> 4) & 15u) | (((hw >> (4 + sh)) & 3u) << 4)) - 32);
        float lb1 = (float)((int)(((qw >> 12) & 15u) | (((hw >> (12 + sh)) & 3u) << 4)) - 32);
        float lb2 = (float)((int)(((qw >> 20) & 15u) | (((hw >> (20 + sh)) & 3u) << 4)) - 32);
        float lb3 = (float)((int)(((qw >> 28) & 15u) | (((hw >> (28 + sh)) & 3u) << 4)) - 32);
        acc += sl * (la0 * xa0 + la1 * xa1 + la2 * xa2 + la3 * xa3) + shh * (lb0 * xb0 + lb1 * xb1 + lb2 * xb2 + lb3 * xb3);
    }` )
    ? four { ^ ( __lk_warp4 ( string_data o ) ) } {}
    ^ ( __lk_warp ( string_data o ) )
}

// IQ4_XS: lane l reads quant word l — sub-block ib = l / 4, elements
// j..j+3 (j = 4·(l % 4)) from the low nibbles and j+16.. from the high.
@ __lk_mv_iq4_xs_w2 b four → String {
    : ~ String o ( string_from `    long long nb = cols / 256;
    long long w0 = woff + r * nb * 136;
    int ib = (int)(lane >> 2);
    int j = (int)((lane & 3) * 4);
    for (long long blk = 0; blk < nb; blk++) {
        long long bp = w0 + blk * 136;
        unsigned int dh = LD32(W, bp);
        unsigned int sl4 = LD32(W, bp + 4);
        float d = F16(dh & 65535u);
        int shi = (int)(dh >> 16);
        int ls = (int)((sl4 >> (8 * (ib >> 1) + 4 * (ib & 1))) & 15u) | (((shi >> (2 * ib)) & 3) << 4);
        float dl = d * (float)(ls - 32);
        unsigned int qw = LD32(W, bp + 8 + 4 * lane);
        long long xi = x0 + blk * 256 + ib * 32 + j;
` )
    ( string_push_str o ( string_data ( __lk_x4 `xa` `xi` ) ) )
    ( string_push_str o ( string_data ( __lk_x4 `xb` `xi + 16` ) ) )
    ( string_push_str o `        float sa = ` )
    ( string_push_str o ( string_data ( __lk_iq4 `qw & 15u` ) ) ) ( string_push_str o ` * xa0 + ` )
    ( string_push_str o ( string_data ( __lk_iq4 `(qw >> 8) & 15u` ) ) ) ( string_push_str o ` * xa1 + ` )
    ( string_push_str o ( string_data ( __lk_iq4 `(qw >> 16) & 15u` ) ) ) ( string_push_str o ` * xa2 + ` )
    ( string_push_str o ( string_data ( __lk_iq4 `(qw >> 24) & 15u` ) ) ) ( string_push_str o ` * xa3;
        float sb = ` )
    ( string_push_str o ( string_data ( __lk_iq4 `(qw >> 4) & 15u` ) ) ) ( string_push_str o ` * xb0 + ` )
    ( string_push_str o ( string_data ( __lk_iq4 `(qw >> 12) & 15u` ) ) ) ( string_push_str o ` * xb1 + ` )
    ( string_push_str o ( string_data ( __lk_iq4 `(qw >> 20) & 15u` ) ) ) ( string_push_str o ` * xb2 + ` )
    ( string_push_str o ( string_data ( __lk_iq4 `(qw >> 28) & 15u` ) ) ) ( string_push_str o ` * xb3;
        acc += dl * (sa + sb);
    }` )
    ? four { ^ ( __lk_warp4 ( string_data o ) ) } {}
    ^ ( __lk_warp ( string_data o ) )
}

// IQ4_NL, a lane a block: its 16 quant bytes as eight 16-bit loads (the
// 18-byte blocks are only 2-byte aligned), its 32 x values as float4s —
// one warp step reads 32 consecutive blocks.
@ __lk_mv_iq4_nl_w2 b four → String {
    : ~ String o ( string_from `    long long nb = cols / 32;
    long long w0 = woff + r * nb * 18;
    for (long long blk = lane; blk < nb; blk += 32) {
        long long bp = w0 + blk * 18;
        float d = F16(LD16(W, bp));
        long long xb = x0 + blk * 32;
        float sum = 0.0f;
        for (int h = 0; h < 4; h++) {
            unsigned int qw = LD16(W, bp + 2 + 4 * h) | (LD16(W, bp + 4 + 4 * h) << 16);
` )
    ( string_push_str o ( string_data ( __lk_x4 `xa` `xb + 4 * h` ) ) )
    ( string_push_str o ( string_data ( __lk_x4 `xc` `xb + 16 + 4 * h` ) ) )
    ( string_push_str o `            sum += ` )
    ( string_push_str o ( string_data ( __lk_iq4 `qw & 15u` ) ) ) ( string_push_str o ` * xa0 + ` )
    ( string_push_str o ( string_data ( __lk_iq4 `(qw >> 8) & 15u` ) ) ) ( string_push_str o ` * xa1 + ` )
    ( string_push_str o ( string_data ( __lk_iq4 `(qw >> 16) & 15u` ) ) ) ( string_push_str o ` * xa2 + ` )
    ( string_push_str o ( string_data ( __lk_iq4 `(qw >> 24) & 15u` ) ) ) ( string_push_str o ` * xa3 + ` )
    ( string_push_str o ( string_data ( __lk_iq4 `(qw >> 4) & 15u` ) ) ) ( string_push_str o ` * xc0 + ` )
    ( string_push_str o ( string_data ( __lk_iq4 `(qw >> 12) & 15u` ) ) ) ( string_push_str o ` * xc1 + ` )
    ( string_push_str o ( string_data ( __lk_iq4 `(qw >> 20) & 15u` ) ) ) ( string_push_str o ` * xc2 + ` )
    ( string_push_str o ( string_data ( __lk_iq4 `(qw >> 28) & 15u` ) ) ) ( string_push_str o ` * xc3;
        }
        acc += d * sum;
    }` )
    ? four { ^ ( __lk_warp4 ( string_data o ) ) } {}
    ^ ( __lk_warp ( string_data o ) )
}

// the fewest keys a flash-attention split takes (NURLLAMA_FA_SPAN)
: ~ i g_lk_fa_span 16

// the batched matvecs' butterfly reduction (NURLLAMA_BFLY=0 off)
: ~ i g_lk_bfly 1

// positions a tensor-core GEMM block takes (64 or 128; NURLLAMA_GEMM_N)
: ~ i g_lk_gemm_n 64

// the integer batched matvecs (lk_matvec_x8; NURLLAMA_X8=0 off) up to
// g_lk_x8_max positions
: ~ i g_lk_x8 1
: ~ i g_lk_x8_max 8
: ~ i g_lk_x8_min 1

// flash attention's splits: this many warps over (position, kv head)
// pairs (NURLLAMA_FA_WORK)
: ~ i g_lk_fa_work 4096

// rows a batched-matvec block takes (__lk_bt; NURLLAMA_BT_ROWS; 0: by the
// position count)
: ~ i g_lk_bt_rows 0

// Positions from which a chunk takes the tensor-core GEMM (below it, the
// batched matvecs). A variable so a test can run the GEMM at any batch.
: ~ i g_lk_gemm_min 9

// The tensor-core matmuls (CUDA): the f16 prefill GEMM, the skinny
// matvecs of 5..8 positions, the flash attention of fattn_tc.nu (f16
// products) and the int8 prefill GEMM of gemm8.nu. NURLLAMA_TC=0: none of
// them. With NURLLAMA_X8=0 and NURLLAMA_KV=f32 too, every product is in
// f32, what a float reference checks (tests/qwen3_test.sh, infer_test.sh).
: ~ i g_lk_tc 1

// The NURLLAMA_* tuning knobs, read once (before the first kernel is built
// — a plan records what they chose).
: ~ i g_lk_env_done 0

@ _lk_env → v {
    ? != g_lk_env_done 0 { ^ } {}
    = g_lk_env_done 1
    ?? ( env_get `NURLLAMA_BFLY` ) { T xv → { ?? ( string_to_int xv ) { T xn → { = g_lk_bfly xn } F _ → {} } } F → {} }
    ?? ( env_get `NURLLAMA_X8` ) { T xv → { ?? ( string_to_int xv ) { T xn → { = g_lk_x8 xn } F _ → {} } } F → {} }
    ?? ( env_get `NURLLAMA_TC` ) { T tv → { ?? ( string_to_int tv ) { T tn → { = g_lk_tc tn } F _ → {} } } F → {} }
    ?? ( env_get `NURLLAMA_X8_MIN` ) { T xv → { ?? ( string_to_int xv ) { T xn → { = g_lk_x8_min xn } F _ → {} } } F → {} }
    ?? ( env_get `NURLLAMA_X8_MAX` ) { T xv → { ?? ( string_to_int xv ) { T xn → { = g_lk_x8_max xn } F _ → {} } } F → {} }
    ?? ( env_get `NURLLAMA_FA_WORK` ) { T fv → { ?? ( string_to_int fv ) { T fn → { = g_lk_fa_work fn } F _ → {} } } F → {} }
    ?? ( env_get `NURLLAMA_FA_SPAN` ) { T fv → { ?? ( string_to_int fv ) { T fn → { = g_lk_fa_span fn } F _ → {} } } F → {} }
    ?? ( env_get `NURLLAMA_BT_ROWS` ) { T bv → { ?? ( string_to_int bv ) { T bn → { = g_lk_bt_rows bn } F _ → {} } } F → {} }
    // (64 or 128 — the tile widths the fragment loads cover)
    ?? ( env_get `NURLLAMA_GEMM_N` ) { T gv → { ?? ( string_to_int gv ) { T gn → { ? | == gn 64 == gn 128 { = g_lk_gemm_n gn } {} } F _ → {} } } F → {} }
    ?? ( env_get `NURLLAMA_GEMM_MIN` ) { T gv → { ?? ( string_to_int gv ) { T gn → { = g_lk_gemm_min gn } F _ → {} } } F → {} }
}

// (an override is held to what the reduction takes: R·nb ≤ 32 sums)
@ __lk_bt_cap i r i nb → i {
    : i mx / 32 ? > nb 0 nb 1
    ^ ? > r mx mx ? < r 1 1 r
}

@ _lk_bt_r i nb → i { ^ ? > g_lk_bt_rows 0 ( __lk_bt_cap g_lk_bt_rows nb ) ? == nb 1 1 ? == nb 2 2 4 }

// The integer forms': one position takes two rows a block too (the x loads
// shared; a row a block is 3 % slower there).
@ __lk_bq_r i nb → i { ^ ? > g_lk_bt_rows 0 ( __lk_bt_cap g_lk_bt_rows nb ) ? <= nb 2 2 4 }

// ── batched word-wide matvecs (prefill chunks, verification) ────────
//
// A warp takes one row and `nb` positions: it dequantises its lane's eight
// weights of a block ONCE — w0..w3 at x offset `xa`, w4..w7 at `xb` — and
// multiplies them into each position's x, so a block of weights is read
// once for nb positions (the forms above read it once per position).
// Batches past nb take several warps a row; they are adjacent (position
// group fastest), so a row's later groups find its weights in L2. `wdeq`
// may use `bp` (the block) and the lane setup in `pre`.
// The R·nb per-lane sums of a batched matvec warp, reduced across the
// warp and stored to red4 (slot part·R·nb + r·nb + k). A transposing
// butterfly: at each xor step a lane keeps half its values — the upper
// half when its lane bit is set — and adds the partner's copy of them, so
// N values take N − 1 shuffles (padded to a power of two) where reducing
// each alone took 5·N; the last steps reduce the single value left. Lane
// l then holds value (l >> (5 − log2 N)).
@ __lk_bt_reduce inout String o i R i nb → v {
    : i nv * R nb
    : ~ i np 1
    : ~ i lg 0
    ~ < np nv { = np * np 2 = lg + lg 1 }
    : ~ i i0 0
    ~ < i0 np {
        ( string_push_str o `float t0_` ) ( string_push_int o i0 ) ( string_push_str o ` = ` )
        ? < i0 nv {
            ( string_push_str o `acc` ) ( string_push_int o / i0 nb ) ( string_push_str o `_` ) ( string_push_int o % i0 nb )
        } { ( string_push_str o `0.0f` ) }
        ( string_push_str o `;
` )
        = i0 + i0 1
    }
    : ~ i n np
    : ~ i st 0
    : ~ i mk 16
    ~ > n 1 {
        : i h / n 2
        : ~ i j 0
        ~ < j h {
            ( string_push_str o `float t` ) ( string_push_int o + st 1 ) ( string_push_str o `_` ) ( string_push_int o j )
            ( string_push_str o ` = ((lane & ` ) ( string_push_int o mk ) ( string_push_str o `) ? t` ) ( string_push_int o st ) ( string_push_str o `_` ) ( string_push_int o + j h )
            ( string_push_str o ` : t` ) ( string_push_int o st ) ( string_push_str o `_` ) ( string_push_int o j )
            ( string_push_str o `) + SHFL_XOR(((lane & ` ) ( string_push_int o mk ) ( string_push_str o `) ? t` ) ( string_push_int o st ) ( string_push_str o `_` ) ( string_push_int o j )
            ( string_push_str o ` : t` ) ( string_push_int o st ) ( string_push_str o `_` ) ( string_push_int o + j h ) ( string_push_str o `), ` ) ( string_push_int o mk ) ( string_push_str o `);
` )
            = j + j 1
        }
        = n h
        = st + st 1
        = mk / mk 2
    }
    ( string_push_str o `float tv = t` ) ( string_push_int o st ) ( string_push_str o `_0;
` )
    ~ > mk 0 {
        ( string_push_str o `tv += SHFL_XOR(tv, ` ) ( string_push_int o mk ) ( string_push_str o `);
` )
        = mk / mk 2
    }
    : i sh - 5 lg
    ( string_push_str o `{
    int vi = (int)(lane >> ` ) ( string_push_int o sh ) ( string_push_str o `);
    if ((lane & ` ) ( string_push_int o - ( __lk_pow2 sh ) 1 ) ( string_push_str o `) == 0 && vi < ` ) ( string_push_int o nv ) ( string_push_str o `) { ST(red4, part * ` ) ( string_push_int o nv ) ( string_push_str o ` + vi, tv); }
}
` )
}

@ __lk_pow2 i e → i {
    : ~ i r 1
    : ~ i k 0
    ~ < k e { = r * r 2 = k + k 1 }
    ^ r
}

// How _lk_bt's text puts away a row's product `tot` (row rq, position b0 +
// kq): what a caller has something else in place of.
: s LK_BT_STORE `{ ST(y, yoff + (b0 + kq) * rows + rq, tot); }`

@ _lk_bt i nb i blk i bs s pre s xa s xb s wdeq → String {
    // a block of four warps takes g_lk_bt_rows rows × a position group:
    // warp `part` every fourth block of the rows (more loads in flight, as
    // the one-position forms); its x loads serve every row of the block —
    // at a few positions the x reads, not the weights, fill the L1 — and
    // the four warps' sums join in shared memory
    : i R ( _lk_bt_r nb )
    : ~ String o ( string_from `SHARED_F(red4, ` )
    ( string_push_int o * * 4 nb R ) ( string_push_str o `);
long long part = tid >> 5;
long long lane = tid & 31;
long long ng = (batch + ` )
    ( string_push_int o - nb 1 ) ( string_push_str o `) / ` ) ( string_push_int o nb ) ( string_push_str o `;
long long rb = (bid / ng) * ` ) ( string_push_int o R ) ( string_push_str o `;
long long b0 = (bid % ng) * ` ) ( string_push_int o nb ) ( string_push_str o `;
long long nblk = cols / ` ) ( string_push_int o blk ) ( string_push_str o `;
` )
    : ~ i r 0
    ~ < r R {
        ( string_push_str o `long long wr` ) ( string_push_int o r ) ( string_push_str o ` = woff + (rb + ` ) ( string_push_int o r )
        ( string_push_str o ` < rows ? rb + ` ) ( string_push_int o r ) ( string_push_str o ` : rows - 1) * nblk * ` ) ( string_push_int o bs ) ( string_push_str o `;
` )
        = r + r 1
    }
    : ~ i k 0
    ~ < k nb {
        = r 0
        ~ < r R {
            ( string_push_str o `float acc` ) ( string_push_int o r ) ( string_push_str o `_` ) ( string_push_int o k ) ( string_push_str o ` = 0.0f;
` )
            = r + r 1
        }
        ( string_push_str o `long long xr` ) ( string_push_int o k ) ( string_push_str o ` = xoff + (b0 + ` ) ( string_push_int o k )
        ( string_push_str o ` < batch ? b0 + ` ) ( string_push_int o k ) ( string_push_str o ` : batch - 1) * cols;
` )
        = k + k 1
    }
    ( string_push_str o pre )
    ( string_push_str o `for (long long blkk = part; blkk < nblk; blkk += 4) {
    long long xa = ` ) ( string_push_str o xa ) ( string_push_str o `;
    long long xb = ` ) ( string_push_str o xb ) ( string_push_str o `;
` )
    = k 0
    ~ < k nb {
        : String ks ( string_new )
        ( string_push_int ks k )
        : s kk ( string_data ks )
        ( string_push_str o `    float a` ) ( string_push_str o kk ) ( string_push_str o `_0; float a` ) ( string_push_str o kk ) ( string_push_str o `_1; float a` ) ( string_push_str o kk ) ( string_push_str o `_2; float a` ) ( string_push_str o kk ) ( string_push_str o `_3;
    float c` ) ( string_push_str o kk ) ( string_push_str o `_0; float c` ) ( string_push_str o kk ) ( string_push_str o `_1; float c` ) ( string_push_str o kk ) ( string_push_str o `_2; float c` ) ( string_push_str o kk ) ( string_push_str o `_3;
    LD4(x, xr` ) ( string_push_str o kk ) ( string_push_str o ` + xa, a` ) ( string_push_str o kk ) ( string_push_str o `_0, a` ) ( string_push_str o kk ) ( string_push_str o `_1, a` ) ( string_push_str o kk ) ( string_push_str o `_2, a` ) ( string_push_str o kk ) ( string_push_str o `_3);
    LD4(x, xr` ) ( string_push_str o kk ) ( string_push_str o ` + xb, c` ) ( string_push_str o kk ) ( string_push_str o `_0, c` ) ( string_push_str o kk ) ( string_push_str o `_1, c` ) ( string_push_str o kk ) ( string_push_str o `_2, c` ) ( string_push_str o kk ) ( string_push_str o `_3);
` )
        = k + k 1
    }
    = r 0
    ~ < r R {
        ( string_push_str o `    {
    long long w0 = wr` ) ( string_push_int o r ) ( string_push_str o `;
    long long bp = w0 + blkk * ` ) ( string_push_int o bs ) ( string_push_str o `;
    {
` )
        ( string_push_str o wdeq )
        = k 0
        ~ < k nb {
            : String ks2 ( string_new )
            ( string_push_int ks2 k )
            : s k2 ( string_data ks2 )
            ( string_push_str o `    acc` ) ( string_push_int o r ) ( string_push_str o `_` ) ( string_push_str o k2 ) ( string_push_str o ` += w0 * a` ) ( string_push_str o k2 ) ( string_push_str o `_0 + w1 * a` ) ( string_push_str o k2 ) ( string_push_str o `_1 + w2 * a` ) ( string_push_str o k2 ) ( string_push_str o `_2 + w3 * a` ) ( string_push_str o k2 )
            ( string_push_str o `_3 + w4 * c` ) ( string_push_str o k2 ) ( string_push_str o `_0 + w5 * c` ) ( string_push_str o k2 ) ( string_push_str o `_1 + w6 * c` ) ( string_push_str o k2 ) ( string_push_str o `_2 + w7 * c` ) ( string_push_str o k2 ) ( string_push_str o `_3;
` )
            = k + k 1
        }
        ( string_push_str o `    }
    }
` )
        = r + r 1
    }
    ( string_push_str o `}
` )
    // the sums: slot (part, r, k)
    ? > g_lk_bfly 0 { ( __lk_bt_reduce o R nb ) } {
        = r 0
        ~ < r R {
            = k 0
            ~ < k nb {
                : i slot + * r nb k
                ( string_push_str o `for (int off = 16; off > 0; off >>= 1) { acc` ) ( string_push_int o r ) ( string_push_str o `_` ) ( string_push_int o k ) ( string_push_str o ` += SHFL_DOWN(acc` ) ( string_push_int o r ) ( string_push_str o `_` ) ( string_push_int o k ) ( string_push_str o `, off); }
if (lane == 0) { ST(red4, part * ` ) ( string_push_int o * R nb ) ( string_push_str o ` + ` ) ( string_push_int o slot ) ( string_push_str o `, acc` ) ( string_push_int o r ) ( string_push_str o `_` ) ( string_push_int o k ) ( string_push_str o `); }
` )
                = k + k 1
            }
            = r + r 1
        }
    }
    : i ns * R nb
    ( string_push_str o `SYNC();
if (tid < ` ) ( string_push_int o ns ) ( string_push_str o `) {
    long long kq = tid % ` ) ( string_push_int o nb ) ( string_push_str o `;
    long long rq = rb + tid / ` ) ( string_push_int o nb ) ( string_push_str o `;
    float tot = LD(red4, tid) + LD(red4, ` ) ( string_push_int o ns ) ( string_push_str o ` + tid) + LD(red4, ` ) ( string_push_int o * 2 ns ) ( string_push_str o ` + tid) + LD(red4, ` ) ( string_push_int o * 3 ns ) ( string_push_str o ` + tid);
    if (b0 + kq < batch && rq < rows) ` ) ( string_push_str o LK_BT_STORE ) ( string_push_str o `
}` )
    ^ o
}

// Q4_K / Q5_K: the lane's eight weights, d·sc·q − dmin·m.
@ __lk_bt_qk b five i nb → String {
    : ~ String w ( string_from `    unsigned int dm = LD32(W, bp);
    unsigned int s0 = LD32(W, bp + 4);
    unsigned int s1 = LD32(W, bp + 8);
    unsigned int s2 = LD32(W, bp + 12);
    unsigned int qw = LD32(W, bp + ` )
    ( string_push_str w ? five `48` `16` )
    ( string_push_str w ` + 4 * lane);
` )
    ? five { ( string_push_str w `    unsigned int hw = LD32(W, bp + 16 + p);
` ) } {}
    ( string_push_str w `    float d = F16(dm & 65535u);
    float dmin = F16(dm >> 16);
    int ba0 = (int)((s0 >> sh8) & 255u);
    int ba1 = (int)((s1 >> sh8) & 255u);
    int ba2 = (int)((s2 >> sh8) & 255u);
    int bb0 = (int)((s0 >> sh8b) & 255u);
    int bb1 = (int)((s1 >> sh8b) & 255u);
    int bb2 = (int)((s2 >> sh8b) & 255u);
    float da = d * (float)(a < 4 ? (ba0 & 63) : ((ba2 & 15) | ((ba0 >> 6) << 4)));
    float ma = dmin * (float)(a < 4 ? (ba1 & 63) : ((ba2 >> 4) | ((ba1 >> 6) << 4)));
    float db = d * (float)(a < 3 ? (bb0 & 63) : ((bb2 & 15) | ((bb0 >> 6) << 4)));
    float mb = dmin * (float)(a < 3 ? (bb1 & 63) : ((bb2 >> 4) | ((bb1 >> 6) << 4)));
` )
    : s h0 ? five ` | (((hw >> a) & 1u) << 4)` ``
    : s h1 ? five ` | (((hw >> (8 + a)) & 1u) << 4)` ``
    : s h2 ? five ` | (((hw >> (16 + a)) & 1u) << 4)` ``
    : s h3 ? five ` | (((hw >> (24 + a)) & 1u) << 4)` ``
    : s g0 ? five ` | (((hw >> (a + 1)) & 1u) << 4)` ``
    : s g1 ? five ` | (((hw >> (9 + a)) & 1u) << 4)` ``
    : s g2 ? five ` | (((hw >> (17 + a)) & 1u) << 4)` ``
    : s g3 ? five ` | (((hw >> (25 + a)) & 1u) << 4)` ``
    ( string_push_str w `    float w0 = da * (float)((qw & 15u)` ) ( string_push_str w h0 ) ( string_push_str w `) - ma;
    float w1 = da * (float)(((qw >> 8) & 15u)` ) ( string_push_str w h1 ) ( string_push_str w `) - ma;
    float w2 = da * (float)(((qw >> 16) & 15u)` ) ( string_push_str w h2 ) ( string_push_str w `) - ma;
    float w3 = da * (float)(((qw >> 24) & 15u)` ) ( string_push_str w h3 ) ( string_push_str w `) - ma;
    float w4 = db * (float)(((qw >> 4) & 15u)` ) ( string_push_str w g0 ) ( string_push_str w `) - mb;
    float w5 = db * (float)(((qw >> 12) & 15u)` ) ( string_push_str w g1 ) ( string_push_str w `) - mb;
    float w6 = db * (float)(((qw >> 20) & 15u)` ) ( string_push_str w g2 ) ( string_push_str w `) - mb;
    float w7 = db * (float)(((qw >> 28) & 15u)` ) ( string_push_str w g3 ) ( string_push_str w `) - mb;
` )
    ^ ( _lk_bt nb 256 ? five 176 144 `int jg = (int)(lane >> 3);
int p = (int)((lane & 7) * 4);
int a = 2 * jg;
int sh8 = 8 * (a & 3);
int sh8b = 8 * ((a + 1) & 3);
` `blkk * 256 + a * 32 + p` `blkk * 256 + a * 32 + 32 + p` ( string_data w ) )
}

@ __lk_bt_q6k i nb → String {
    ^ ( _lk_bt nb 256 210 `int hn = (int)(lane >> 4);
int of = (int)((lane & 15) * 4);
int lq = of & 31;
int up = of >> 5;
int sh = 2 * up;
int is = 8 * hn + (lq >> 4) + 2 * up;
` `blkk * 256 + 128 * hn + of` `blkk * 256 + 128 * hn + of + 64` `    long long qo = bp + 64 * hn + of;
    unsigned int qw = LD16(W, qo) | (LD16(W, qo + 2) << 16);
    long long ho = bp + 128 + 32 * hn + lq;
    unsigned int hw = LD16(W, ho) | (LD16(W, ho + 2) << 16);
    float d = F16(LD16(W, bp + 208));
    float sl = d * (float)(signed char)LD(W, bp + 192 + is);
    float shh = d * (float)(signed char)LD(W, bp + 192 + is + 4);
    float w0 = sl * (float)((int)((qw & 15u) | (((hw >> sh) & 3u) << 4)) - 32);
    float w1 = sl * (float)((int)(((qw >> 8) & 15u) | (((hw >> (8 + sh)) & 3u) << 4)) - 32);
    float w2 = sl * (float)((int)(((qw >> 16) & 15u) | (((hw >> (16 + sh)) & 3u) << 4)) - 32);
    float w3 = sl * (float)((int)(((qw >> 24) & 15u) | (((hw >> (24 + sh)) & 3u) << 4)) - 32);
    float w4 = shh * (float)((int)(((qw >> 4) & 15u) | (((hw >> (4 + sh)) & 3u) << 4)) - 32);
    float w5 = shh * (float)((int)(((qw >> 12) & 15u) | (((hw >> (12 + sh)) & 3u) << 4)) - 32);
    float w6 = shh * (float)((int)(((qw >> 20) & 15u) | (((hw >> (20 + sh)) & 3u) << 4)) - 32);
    float w7 = shh * (float)((int)(((qw >> 28) & 15u) | (((hw >> (28 + sh)) & 3u) << 4)) - 32);
` )
}

// Q3_K (110-byte blocks: only 2-aligned, so 16-bit loads): lane l takes
// half h = l/16, shift group j = (l/4)%4 and bytes p = 8·(l%4).. of the
// half's 32 — elements 128h + 32j + p .. +7 under the one scale
// 8h + 2j + p/16 (see __lk_q3_k_scale for the bit layout).
@ __lk_bt_q3k i nb → String {
    ^ ( _lk_bt nb 256 110 `int h3 = (int)(lane >> 4);
int j3 = (int)((lane >> 2) & 3);
int p3 = (int)((lane & 3) * 8);
int is3 = 8 * h3 + 2 * j3 + (p3 >> 4);
int hb3 = 4 * h3 + j3;
` `blkk * 256 + 128 * h3 + 32 * j3 + p3` `blkk * 256 + 128 * h3 + 32 * j3 + p3 + 4` `    long long qo = bp + 32 + 32 * h3 + p3;
    unsigned int qa = LD16(W, qo) | (LD16(W, qo + 2) << 16);
    unsigned int qc = LD16(W, qo + 4) | (LD16(W, qo + 6) << 16);
    unsigned int ma = LD16(W, bp + p3) | (LD16(W, bp + p3 + 2) << 16);
    unsigned int mc = LD16(W, bp + p3 + 4) | (LD16(W, bp + p3 + 6) << 16);
    long long sl = bp + 96 + (is3 < 8 ? is3 : is3 - 8);
    int lo = (int)((LD16(W, sl & ~1LL) >> (8 * (sl & 1))) & 255u);
    lo = is3 < 8 ? (lo & 15) : (lo >> 4);
    long long shb = bp + 104 + (is3 & 3);
    int hi = (int)(((LD16(W, shb & ~1LL) >> (8 * (shb & 1))) >> (2 * (is3 >> 2))) & 3u);
    float dl = F16(LD16(W, bp + 108)) * (float)((lo | (hi << 4)) - 32);
    float w0 = dl * (float)((int)((qa >> (2 * j3)) & 3u) - (((ma >> hb3) & 1u) ? 0 : 4));
    float w1 = dl * (float)((int)((qa >> (8 + 2 * j3)) & 3u) - (((ma >> (8 + hb3)) & 1u) ? 0 : 4));
    float w2 = dl * (float)((int)((qa >> (16 + 2 * j3)) & 3u) - (((ma >> (16 + hb3)) & 1u) ? 0 : 4));
    float w3 = dl * (float)((int)((qa >> (24 + 2 * j3)) & 3u) - (((ma >> (24 + hb3)) & 1u) ? 0 : 4));
    float w4 = dl * (float)((int)((qc >> (2 * j3)) & 3u) - (((mc >> hb3) & 1u) ? 0 : 4));
    float w5 = dl * (float)((int)((qc >> (8 + 2 * j3)) & 3u) - (((mc >> (8 + hb3)) & 1u) ? 0 : 4));
    float w6 = dl * (float)((int)((qc >> (16 + 2 * j3)) & 3u) - (((mc >> (16 + hb3)) & 1u) ? 0 : 4));
    float w7 = dl * (float)((int)((qc >> (24 + 2 * j3)) & 3u) - (((mc >> (24 + hb3)) & 1u) ? 0 : 4));
` )
}

// IQ4_NL: a 256-element group is eight 18-byte blocks; lane l takes block
// l/4, quant bytes 4·(l%4).. (2-byte aligned: two halves).
@ __lk_bt_iq4nl i nb → String {
    : ~ String w ( string_from `    long long ob = bp + 18 * (lane >> 2);
    float dl = F16(LD16(W, ob));
    unsigned int qw = LD16(W, ob + 2 + 4 * (lane & 3)) | (LD16(W, ob + 4 + 4 * (lane & 3)) << 16);
` )
    ( string_push_str w `    float w0 = dl * ` ) ( string_push_str w ( string_data ( __lk_iq4 `qw & 15u` ) ) )
    ( string_push_str w `;
    float w1 = dl * ` ) ( string_push_str w ( string_data ( __lk_iq4 `(qw >> 8) & 15u` ) ) )
    ( string_push_str w `;
    float w2 = dl * ` ) ( string_push_str w ( string_data ( __lk_iq4 `(qw >> 16) & 15u` ) ) )
    ( string_push_str w `;
    float w3 = dl * ` ) ( string_push_str w ( string_data ( __lk_iq4 `(qw >> 24) & 15u` ) ) )
    ( string_push_str w `;
    float w4 = dl * ` ) ( string_push_str w ( string_data ( __lk_iq4 `(qw >> 4) & 15u` ) ) )
    ( string_push_str w `;
    float w5 = dl * ` ) ( string_push_str w ( string_data ( __lk_iq4 `(qw >> 12) & 15u` ) ) )
    ( string_push_str w `;
    float w6 = dl * ` ) ( string_push_str w ( string_data ( __lk_iq4 `(qw >> 20) & 15u` ) ) )
    ( string_push_str w `;
    float w7 = dl * ` ) ( string_push_str w ( string_data ( __lk_iq4 `(qw >> 28) & 15u` ) ) )
    ( string_push_str w `;
` )
    ^ ( _lk_bt nb 256 144 `` `blkk * 256 + 32 * (lane >> 2) + 4 * (lane & 3)` `blkk * 256 + 32 * (lane >> 2) + 4 * (lane & 3) + 16` ( string_data w ) )
}

// q8_0 in the split row layout: w0 is the row (its scales, then its
// quants); lane l takes block 8·g + l/4 of 256-group g, bytes 8·(l%4)..
@ __lk_bt_q8 i nb → String {
    ^ ( _lk_bt nb 256 272 `long long nbq = cols / 32;
` `blkk * 256 + 32 * (lane >> 2) + 8 * (lane & 3)` `blkk * 256 + 32 * (lane >> 2) + 8 * (lane & 3) + 4` `    long long qb = blkk * 8 + (lane >> 2);
    float dq = F16(LD16(W, w0 + 2 * qb));
    long long qo8 = w0 + 2 * nbq + 32 * qb + 8 * (lane & 3);
    unsigned int qa = ((((qo8) & 3) == 0) ? LD32(W, qo8) : (LD16(W, qo8) | (LD16(W, (qo8) + 2) << 16)));
    unsigned int qc = ((((qo8 + 4) & 3) == 0) ? LD32(W, qo8 + 4) : (LD16(W, qo8 + 4) | (LD16(W, (qo8 + 4) + 2) << 16)));
    float w0 = dq * (float)(signed char)(qa & 255u);
    float w1 = dq * (float)(signed char)((qa >> 8) & 255u);
    float w2 = dq * (float)(signed char)((qa >> 16) & 255u);
    float w3 = dq * (float)(signed char)(qa >> 24);
    float w4 = dq * (float)(signed char)(qc & 255u);
    float w5 = dq * (float)(signed char)((qc >> 8) & 255u);
    float w6 = dq * (float)(signed char)((qc >> 16) & 255u);
    float w7 = dq * (float)(signed char)(qc >> 24);
` )
}

@ __lk_bt_iq4xs i nb → String {
    : ~ String w ( string_from `    unsigned int dh = LD32(W, bp);
    unsigned int sl4 = LD32(W, bp + 4);
    unsigned int qw = LD32(W, bp + 8 + 4 * lane);
    int shi = (int)(dh >> 16);
    int ls = (int)((sl4 >> (8 * (ib >> 1) + 4 * (ib & 1))) & 15u) | (((shi >> (2 * ib)) & 3) << 4);
    float dl = F16(dh & 65535u) * (float)(ls - 32);
` )
    ( string_push_str w `    float w0 = dl * ` ) ( string_push_str w ( string_data ( __lk_iq4 `qw & 15u` ) ) )
    ( string_push_str w `;
    float w1 = dl * ` ) ( string_push_str w ( string_data ( __lk_iq4 `(qw >> 8) & 15u` ) ) )
    ( string_push_str w `;
    float w2 = dl * ` ) ( string_push_str w ( string_data ( __lk_iq4 `(qw >> 16) & 15u` ) ) )
    ( string_push_str w `;
    float w3 = dl * ` ) ( string_push_str w ( string_data ( __lk_iq4 `(qw >> 24) & 15u` ) ) )
    ( string_push_str w `;
    float w4 = dl * ` ) ( string_push_str w ( string_data ( __lk_iq4 `(qw >> 4) & 15u` ) ) )
    ( string_push_str w `;
    float w5 = dl * ` ) ( string_push_str w ( string_data ( __lk_iq4 `(qw >> 12) & 15u` ) ) )
    ( string_push_str w `;
    float w6 = dl * ` ) ( string_push_str w ( string_data ( __lk_iq4 `(qw >> 20) & 15u` ) ) )
    ( string_push_str w `;
    float w7 = dl * ` ) ( string_push_str w ( string_data ( __lk_iq4 `(qw >> 28) & 15u` ) ) )
    ( string_push_str w `;
` )
    ^ ( _lk_bt nb 256 136 `int ib = (int)(lane >> 2);
int j = (int)((lane & 3) * 4);
` `blkk * 256 + ib * 32 + j` `blkk * 256 + ib * 32 + j + 16` ( string_data w ) )
}

// ── integer batched matvecs (verification steps) ────────────────────
//
// As __lk_bt, but x comes quantised to int8 in 32-element groups
// (lk_quant_x8: byte e = round(x_e / d), XD[e/32] = d = max|x| / 127) and a
// lane's eight weights stay integers — two words of four int8 (runs a and
// b, under float scales fa and fb, minus mins mna / mnb times the run's x
// sum for the K-quants that have them) — so a weight·x product is a
// quarter of a DP4A. Eight x values are two words, not eight floats: at a
// few positions that is what bounded __lk_bt (the x reads and the
// registers holding them). `wq` declares wa, wb (unsigned) and fa, fb, mna,
// mnb (float) for the row block at bp.
// (`P`: warps a block — 4; 8 for long rows, where a warp's run of blocks
// is long. `acc`: the matvec adds into y — y ← y + W·x, a residual stream
// updated by its out-projection — rather than writing it.)
@ __lk_bq i P b acc i nb i blk i bs s pre s xa s xb s wld s wq b mins → String {
    : i R ( __lk_bq_r nb )
    : ~ String o ( string_from `SHARED_F(red4, ` )
    ( string_push_int o * * P nb R ) ( string_push_str o `);
long long part = tid >> 5;
long long lane = tid & 31;
long long ng = (batch + ` )
    ( string_push_int o - nb 1 ) ( string_push_str o `) / ` ) ( string_push_int o nb ) ( string_push_str o `;
long long rb = (bid / ng) * ` ) ( string_push_int o R ) ( string_push_str o `;
long long b0 = (bid % ng) * ` ) ( string_push_int o nb ) ( string_push_str o `;
long long nblk = cols / ` ) ( string_push_int o blk ) ( string_push_str o `;
long long ngx = cols / 32;
` )
    : ~ i r 0
    ~ < r R {
        ( string_push_str o `long long wr` ) ( string_push_int o r ) ( string_push_str o ` = woff + (rb + ` ) ( string_push_int o r )
        ( string_push_str o ` < rows ? rb + ` ) ( string_push_int o r ) ( string_push_str o ` : rows - 1) * nblk * ` ) ( string_push_int o bs ) ( string_push_str o `;
` )
        = r + r 1
    }
    : ~ i k 0
    ~ < k nb {
        = r 0
        ~ < r R {
            ( string_push_str o `float acc` ) ( string_push_int o r ) ( string_push_str o `_` ) ( string_push_int o k ) ( string_push_str o ` = 0.0f;
` )
            = r + r 1
        }
        ( string_push_str o `long long xp` ) ( string_push_int o k ) ( string_push_str o ` = b0 + ` ) ( string_push_int o k )
        ( string_push_str o ` < batch ? b0 + ` ) ( string_push_int o k ) ( string_push_str o ` : batch - 1;
` )
        = k + k 1
    }
    ( string_push_str o pre )
    ( string_push_str o `for (long long blkk = part; blkk < nblk; blkk += ` ) ( string_push_int o P ) ( string_push_str o `) {
    long long xa = ` ) ( string_push_str o xa ) ( string_push_str o `;
    long long xb = ` ) ( string_push_str o xb ) ( string_push_str o `;
` )
    // every row's weight words first (in program order, so the loads of
    // all R rows are in flight together), then x, then the arithmetic
    = r 0
    ~ < r R {
        : String rs ( string_new )
        ( string_push_int rs r )
        ( string_push_str o `    long long bp` ) ( string_push_str o ( string_data rs ) ) ( string_push_str o ` = wr` ) ( string_push_str o ( string_data rs ) ) ( string_push_str o ` + blkk * ` ) ( string_push_int o bs ) ( string_push_str o `;
` )
        : String lw ( string_replace ( string_from wld ) `#` ( string_data rs ) )
        ( string_push_str o ( string_data lw ) )
        = r + r 1
    }
    = k 0
    ~ < k nb {
        : String ks ( string_new )
        ( string_push_int ks k )
        : s kk ( string_data ks )
        ( string_push_str o `    unsigned int qa` ) ( string_push_str o kk ) ( string_push_str o ` = LD32(XQ, xp` ) ( string_push_str o kk ) ( string_push_str o ` * cols + xa);
    unsigned int qb` ) ( string_push_str o kk ) ( string_push_str o ` = LD32(XQ, xp` ) ( string_push_str o kk ) ( string_push_str o ` * cols + xb);
    float xda` ) ( string_push_str o kk ) ( string_push_str o ` = LD(XD, xp` ) ( string_push_str o kk ) ( string_push_str o ` * ngx + (xa >> 5));
    float xdb` ) ( string_push_str o kk ) ( string_push_str o ` = LD(XD, xp` ) ( string_push_str o kk ) ( string_push_str o ` * ngx + (xb >> 5));
` )
        ? mins {
            ( string_push_str o `    float xsa` ) ( string_push_str o kk ) ( string_push_str o ` = xda` ) ( string_push_str o kk ) ( string_push_str o ` * (float)DP4A(16843009u, qa` ) ( string_push_str o kk ) ( string_push_str o `, 0);
    float xsb` ) ( string_push_str o kk ) ( string_push_str o ` = xdb` ) ( string_push_str o kk ) ( string_push_str o ` * (float)DP4A(16843009u, qb` ) ( string_push_str o kk ) ( string_push_str o `, 0);
` )
        } {}
        = k + k 1
    }
    = r 0
    ~ < r R {
        : String rs2 ( string_new )
        ( string_push_int rs2 r )
        ( string_push_str o `    {
    {
` )
        : String cw ( string_replace ( string_from wq ) `#` ( string_data rs2 ) )
        ( string_push_str o ( string_data cw ) )
        = k 0
        ~ < k nb {
            : String ks2 ( string_new )
            ( string_push_int ks2 k )
            : s k2 ( string_data ks2 )
            ( string_push_str o `    acc` ) ( string_push_int o r ) ( string_push_str o `_` ) ( string_push_str o k2 )
            ( string_push_str o ` += fa * xda` ) ( string_push_str o k2 ) ( string_push_str o ` * (float)DP4A(wa, qa` ) ( string_push_str o k2 ) ( string_push_str o `, 0) + fb * xdb` ) ( string_push_str o k2 ) ( string_push_str o ` * (float)DP4A(wb, qb` ) ( string_push_str o k2 ) ( string_push_str o `, 0)` )
            ? mins { ( string_push_str o ` - mna * xsa` ) ( string_push_str o k2 ) ( string_push_str o ` - mnb * xsb` ) ( string_push_str o k2 ) } {}
            ( string_push_str o `;
` )
            = k + k 1
        }
        ( string_push_str o `    }
    }
` )
        = r + r 1
    }
    ( string_push_str o `}
` )
    ? > g_lk_bfly 0 { ( __lk_bt_reduce o R nb ) } {
        = r 0
        ~ < r R {
            = k 0
            ~ < k nb {
                : i slot + * r nb k
                ( string_push_str o `for (int off = 16; off > 0; off >>= 1) { acc` ) ( string_push_int o r ) ( string_push_str o `_` ) ( string_push_int o k ) ( string_push_str o ` += SHFL_DOWN(acc` ) ( string_push_int o r ) ( string_push_str o `_` ) ( string_push_int o k ) ( string_push_str o `, off); }
if (lane == 0) { ST(red4, part * ` ) ( string_push_int o * R nb ) ( string_push_str o ` + ` ) ( string_push_int o slot ) ( string_push_str o `, acc` ) ( string_push_int o r ) ( string_push_str o `_` ) ( string_push_int o k ) ( string_push_str o `); }
` )
                = k + k 1
            }
            = r + r 1
        }
    }
    : i ns * R nb
    ( string_push_str o `SYNC();
if (tid < ` ) ( string_push_int o ns ) ( string_push_str o `) {
    long long kq = tid % ` ) ( string_push_int o nb ) ( string_push_str o `;
    long long rq = rb + tid / ` ) ( string_push_int o nb ) ( string_push_str o `;
    float tot = LD(red4, tid)` )
    : ~ i pp 1
    ~ < pp P { ( string_push_str o ` + LD(red4, ` ) ( string_push_int o * pp ns ) ( string_push_str o ` + tid)` ) = pp + pp 1 }
    ( string_push_str o `;
    if (b0 + kq < batch && rq < rows) { ` )
    ? acc { ( string_push_str o `long long yi = yoff + (b0 + kq) * rows + rq; ST(y, yi, LD(y, yi) + tot);` ) } { ( string_push_str o `ST(y, yoff + (b0 + kq) * rows + rq, tot);` ) }
    ( string_push_str o ` }
}` )
    ^ o
}

// Q4_K / Q5_K: the lane's runs are sub-blocks a and a + 1 (as __lk_bt_qk).
@ __lk_bq_qk i P b acc b five i nb → String {
    : ~ String ld ( string_from `    unsigned int dm# = LD32(W, bp#);
    unsigned int s0# = LD32(W, bp# + 4);
    unsigned int s1# = LD32(W, bp# + 8);
    unsigned int s2# = LD32(W, bp# + 12);
    unsigned int qw# = LD32(W, bp# + ` )
    ( string_push_str ld ? five `48` `16` )
    ( string_push_str ld ` + 4 * lane);
` )
    ? five { ( string_push_str ld `    unsigned int hw# = LD32(W, bp# + 16 + p);
` ) } {}
    : ~ String w ( string_from `    float d = F16(dm# & 65535u);
    float dmin = F16(dm# >> 16);
    int ba0 = (int)((s0# >> sh8) & 255u);
    int ba1 = (int)((s1# >> sh8) & 255u);
    int ba2 = (int)((s2# >> sh8) & 255u);
    int bb0 = (int)((s0# >> sh8b) & 255u);
    int bb1 = (int)((s1# >> sh8b) & 255u);
    int bb2 = (int)((s2# >> sh8b) & 255u);
    float fa = d * (float)(a < 4 ? (ba0 & 63) : ((ba2 & 15) | ((ba0 >> 6) << 4)));
    float mna = dmin * (float)(a < 4 ? (ba1 & 63) : ((ba2 >> 4) | ((ba1 >> 6) << 4)));
    float fb = d * (float)(a < 3 ? (bb0 & 63) : ((bb2 & 15) | ((bb0 >> 6) << 4)));
    float mnb = dmin * (float)(a < 3 ? (bb1 & 63) : ((bb2 >> 4) | ((bb1 >> 6) << 4)));
    unsigned int wa = qw# & 252645135u;
    unsigned int wb = (qw# >> 4) & 252645135u;
` )
    ? five {
        ( string_push_str w `    wa = wa | (((hw# >> a) & 16843009u) << 4);
    wb = wb | (((hw# >> (a + 1)) & 16843009u) << 4);
` )
    } {}
    ^ ( __lk_bq P acc nb 256 ? five 176 144 `int jg = (int)(lane >> 3);
int p = (int)((lane & 7) * 4);
int a = 2 * jg;
int sh8 = 8 * (a & 3);
int sh8b = 8 * ((a + 1) & 3);
` `blkk * 256 + a * 32 + p` `blkk * 256 + a * 32 + 32 + p` ( string_data ld ) ( string_data w ) T )
}

// Q6_K: six-bit q − 32 as int8, per byte without borrows: (v | 0x80) − 32,
// then the top bit flipped back.
@ __lk_bq_q6k i P b acc i nb → String {
    ^ ( __lk_bq P acc nb 256 210 `int hn = (int)(lane >> 4);
int of = (int)((lane & 15) * 4);
int lq = of & 31;
int up = of >> 5;
int sh = 2 * up;
int is = 8 * hn + (lq >> 4) + 2 * up;
` `blkk * 256 + 128 * hn + of` `blkk * 256 + 128 * hn + of + 64` `    unsigned int qw# = LD16(W, bp# + 64 * hn + of) | (LD16(W, bp# + 64 * hn + of + 2) << 16);
    unsigned int hw# = LD16(W, bp# + 128 + 32 * hn + lq) | (LD16(W, bp# + 128 + 32 * hn + lq + 2) << 16);
    unsigned int dw# = LD16(W, bp# + 208);
    unsigned int sa# = LD(W, bp# + 192 + is);
    unsigned int sb# = LD(W, bp# + 192 + is + 4);
` `    float d = F16(dw#);
    float fa = d * (float)(signed char)sa#;
    float fb = d * (float)(signed char)sb#;
    unsigned int va = (qw# & 252645135u) | (((hw# >> sh) & 50529027u) << 4);
    unsigned int vb = ((qw# >> 4) & 252645135u) | (((hw# >> (4 + sh)) & 50529027u) << 4);
    unsigned int wa = ((va | 2155905152u) - 538976288u) ^ 2155905152u;
    unsigned int wb = ((vb | 2155905152u) - 538976288u) ^ 2155905152u;
` F )
}

// Q8_0 (the split row layout: the row's f16 scales, then its quants): a
// "superblock" is 256 elements — eight blocks — so lane l takes elements
// 4l .. 4l + 3 and 128 + 4l .. of it; its quants are int8 already.
@ __lk_bq_q8 i P b acc i nb → String {
    ^ ( __lk_bq P acc nb 256 272 `int qh8 = (int)(lane >> 3);
` `blkk * 256 + 4 * lane` `blkk * 256 + 128 + 4 * lane` `    unsigned int qwa# = LD32(W, wr# + 2 * ngx + blkk * 256 + 4 * lane);
    unsigned int qwb# = LD32(W, wr# + 2 * ngx + blkk * 256 + 128 + 4 * lane);
    unsigned int dwa# = LD16(W, wr# + 2 * (blkk * 8 + qh8));
    unsigned int dwb# = LD16(W, wr# + 2 * (blkk * 8 + 4 + qh8));
` `    float fa = F16(dwa#);
    float fb = F16(dwb#);
    unsigned int wa = qwa#;
    unsigned int wb = qwb#;
` F )
}

// IQ4_XS: the codebook's int8 values, four nibbles to a word.
@ __lk_iq4b s e → String {
    : ~ String o ( string_from `((unsigned int)((((` )
    ( string_push_str o e ) ( string_push_str o `) & 8u) ? 0x7159453526190D01ULL : 0xF6EADDCFBFAD9881ULL) >> (((` )
    ( string_push_str o e ) ( string_push_str o `) & 7u) * 8)) & 255u)` )
    ^ o
}

@ __lk_bq_iq4xs i P b acc i nb → String {
    : ~ String w ( string_from `    unsigned int qw = qw#;
    int shi = (int)(dh# >> 16);
    int ls = (int)((sl4# >> (8 * (ib >> 1) + 4 * (ib & 1))) & 15u) | (((shi >> (2 * ib)) & 3) << 4);
    float fa = F16(dh# & 65535u) * (float)(ls - 32);
    float fb = fa;
    unsigned int wa = ` )
    ( string_push_str w ( string_data ( __lk_iq4b `qw` ) ) ) ( string_push_str w ` | (` )
    ( string_push_str w ( string_data ( __lk_iq4b `qw >> 8` ) ) ) ( string_push_str w ` << 8) | (` )
    ( string_push_str w ( string_data ( __lk_iq4b `qw >> 16` ) ) ) ( string_push_str w ` << 16) | (` )
    ( string_push_str w ( string_data ( __lk_iq4b `qw >> 24` ) ) ) ( string_push_str w ` << 24);
    unsigned int wb = ` )
    ( string_push_str w ( string_data ( __lk_iq4b `qw >> 4` ) ) ) ( string_push_str w ` | (` )
    ( string_push_str w ( string_data ( __lk_iq4b `qw >> 12` ) ) ) ( string_push_str w ` << 8) | (` )
    ( string_push_str w ( string_data ( __lk_iq4b `qw >> 20` ) ) ) ( string_push_str w ` << 16) | (` )
    ( string_push_str w ( string_data ( __lk_iq4b `qw >> 28` ) ) ) ( string_push_str w ` << 24);
` )
    ^ ( __lk_bq P acc nb 256 136 `int ib = (int)(lane >> 2);
int j = (int)((lane & 3) * 4);
` `blkk * 256 + ib * 32 + j` `blkk * 256 + ib * 32 + j + 16` `    unsigned int dh# = LD32(W, bp#);
    unsigned int sl4# = LD32(W, bp# + 4);
    unsigned int qw# = LD32(W, bp# + 8 + 4 * lane);
` ( string_data w ) F )
}

// x (batch rows of n / batch, contiguous from xoff) to int8 in groups of
// 32 for __lk_bq: XQ byte e, XD[e / 32] its group's scale.
@ lk_quant_x8 GpuKit kit GkBuf x i xoff i n GkBuf xq GkBuf xd inout ( Vec GkLaunch ) plan → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `x` x ) ( gk_call_bytes c `XQ` ( gk_bbuf_of xq 0 * 4 ( gk_buf_len xq ) ) ) ( gk_call_dev c `XD` xd )
    ( gk_call_i64 c `xoff` xoff ) ( gk_call_i64 c `n` n )
    ^ ( _lk_rec kit c `nl_quant_x8` `long long e = bid * 128 + tid;
float v = e < n ? LD(x, xoff + e) : 0.0f;
float am = fabsf(v);
for (int off = 16; off > 0; off >>= 1) { am = fmaxf(am, SHFL_XOR(am, off)); }
float d = am * (1.0f / 127.0f);
float id = am > 0.0f ? 127.0f / am : 0.0f;
int q = (int)roundf(v * id);
if (e < n) { ST(XQ, e, (unsigned int)(q & 255)); }
if (e < n && (e & 31) == 0) { ST(XD, e >> 5, d); }` / + n 127 128 128 plan )
}

// Can a producer quantise x of this shape for lk_matvec_x8 as it writes it
// (lk_rmsnorm_x8, lk_silumul_x8)? (The weights' type is the matvec's
// business: one that cannot read int8 reads the f32 x, written anyway.)
@ lk_x8_shape_ok GpuKit kit b warp i cols i batch GkBuf xq → b {
    ( _lk_env )
    ? | | ! warp ! ( gk_buf_ok xq ) < g_lk_x8 1 { ^ F } {}
    ^ & & & >= batch g_lk_x8_min <= batch g_lk_x8_max == % cols 256 0 <= * batch cols * 4 ( gk_buf_len xq )
}

// Where lk_gemm8's x holds element e (an expression over the C text e).
@ lk_g8_pos s e → String {
    : ~ String o ( string_from `((((` )
    ( string_push_str o e ) ( string_push_str o `) >> 5) << 5) | ((` ) ( string_push_str o e ) ( string_push_str o `) & 3) | ((((` )
    ( string_push_str o e ) ( string_push_str o `) >> 2) & 3) << 3) | ((((` ) ( string_push_str o e ) ( string_push_str o `) >> 4) & 1) << 2))` )
    ^ o
}

// The int8 quantisation of value `v` at element `e` (of a position-major
// [batch][cols] x), as lk_quant_x8 does it: the 32 lanes of a warp hold one
// group (e consecutive across the warp, the group 32-aligned) — so it is
// cut into a cooperative body in block-uniform flow, `ok` masking the
// stores of lanes past the end.
@ _lk_q8_tail s v s e s ok b sums → String {
    : ~ String o ( string_from `    {
    float am = fabsf(` )
    ( string_push_str o v ) ( string_push_str o `);
    for (int m8 = 16; m8 > 0; m8 >>= 1) { am = fmaxf(am, SHFL_XOR(am, m8)); }
    float d8 = am * (1.0f / 127.0f);
    float id8 = am > 0.0f ? 127.0f / am : 0.0f;
    int q8 = (int)roundf(` ) ( string_push_str o v ) ( string_push_str o ` * id8);
    if (` ) ( string_push_str o ok ) ( string_push_str o `) { ST(XQ, ` ) ( string_push_str o ? sums ( string_data ( lk_g8_pos e ) ) e ) ( string_push_str o `, (unsigned int)(q8 & 255)); }
    if (` ) ( string_push_str o ok ) ( string_push_str o ` && ((` ) ( string_push_str o e ) ( string_push_str o `) & 31) == 0) { ST(XD, (` ) ( string_push_str o e ) ( string_push_str o `) >> 5, d8); }
` )
    // (`sums`: XS ← d·Σq of the group too, XQ in lk_g8_pos order —
    // lk_gemm8's x, as lk_quant_g8 writes it)
    ? sums {
        ( string_push_str o `    int sq8 = q8;
    for (int m8 = 16; m8 > 0; m8 >>= 1) { sq8 += SHFL_XOR(sq8, m8); }
    if (` ) ( string_push_str o ok ) ( string_push_str o ` && ((` ) ( string_push_str o e ) ( string_push_str o `) & 31) == 0) { ST(XS, (` ) ( string_push_str o e ) ( string_push_str o `) >> 5, d8 * (float)sq8); }
` )
    } {}
    ( string_push_str o `    }
` )
    ^ o
}

// x ← x + t (the residual), then y ← RMSNorm(x)·w, in one launch (n >
// 2048, CUDA; rows of n, contiguous) — and, `q8`, y quantised for
// lk_matvec_x8 as lk_rmsnorm_x8 leaves it.
@ lk_add_rmsnorm GpuKit kit GkBuf x GkBuf t GkBuf w GkBuf y i n f eps i batch b q8 GkBuf xq GkBuf xd GkBuf xsm inout ( Vec GkLaunch ) plan → b {
    : b sums & q8 ( gk_buf_ok xsm )
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev c `x` x ) ( gk_call_dev_in c `t` t ) ( gk_call_dev_in c `w` w ) ( gk_call_dev c `y` y )
    ? q8 { ( gk_call_bytes c `XQ` ( gk_bbuf_of xq 0 * 4 ( gk_buf_len xq ) ) ) ( gk_call_dev c `XD` xd ) } {}
    ? sums { ( gk_call_dev c `XS` xsm ) } {}
    ( gk_call_i64 c `n` n ) ( gk_call_f64 c `eps` eps ) ( gk_call_i64 c `batch` batch )
    // (each thread's n / 1024 values stay in registers between the sum
    // and the scaling: x is read once, not twice)
    : i nit / + n 1023 1024
    : ~ String o ( string_from `SHARED_F(red, 32);
long long row = bid;
float ss = 0.0f;
` )
    : ~ i it 0
    ~ < it nit {
        ( string_push_str o `long long i` ) ( string_push_int o it ) ( string_push_str o ` = ` ) ( string_push_int o * it 1024 ) ( string_push_str o ` + tid;
float v` ) ( string_push_int o it ) ( string_push_str o ` = i` ) ( string_push_int o it ) ( string_push_str o ` < n ? LD(x, row * n + i` ) ( string_push_int o it ) ( string_push_str o `) + LD(t, row * n + i` ) ( string_push_int o it ) ( string_push_str o `) : 0.0f;
if (i` ) ( string_push_int o it ) ( string_push_str o ` < n) { ST(x, row * n + i` ) ( string_push_int o it ) ( string_push_str o `, v` ) ( string_push_int o it ) ( string_push_str o `); }
ss += v` ) ( string_push_int o it ) ( string_push_str o ` * v` ) ( string_push_int o it ) ( string_push_str o `;
` )
        = it + it 1
    }
    ( string_push_str o `for (int m = 16; m > 0; m >>= 1) { ss += SHFL_XOR(ss, m); }
if ((tid & 31) == 0) { ST(red, tid >> 5, ss); }
SYNC();
float tot = LD(red, tid & 31);
for (int m = 16; m > 0; m >>= 1) { tot += SHFL_XOR(tot, m); }
float inv = rsqrtf(tot / n + (float)eps);
` )
    = it 0
    ~ < it nit {
        ( string_push_str o `{
    long long i = i` ) ( string_push_int o it ) ( string_push_str o `;
    bool ok = i < n;
    float v = ok ? v` ) ( string_push_int o it ) ( string_push_str o ` * inv * LD(w, i) : 0.0f;
    if (ok) { ST(y, row * n + i, v); }
` )
        ? q8 { ( string_push_str o ( string_data ( _lk_q8_tail `v` `row * n + i` `ok` sums ) ) ) } {}
        ( string_push_str o `}
` )
        = it + it 1
    }
    ^ ( _lk_rec kit c ? sums `nl_add_rmsnorm8s` ? q8 `nl_add_rmsnorm8` `nl_add_rmsnorm` ( string_data o ) batch 1024 plan )
}

// lk_rmsnorm_s's long-row form (n > 2048, CUDA) that also leaves y
// quantised for lk_matvec_x8 (XQ / XD: position-major, cols = n).
@ lk_rmsnorm_x8 GpuKit kit GkBuf x i xs GkBuf w GkBuf y i ys i n f eps i batch GkBuf xq GkBuf xd GkBuf xsm inout ( Vec GkLaunch ) plan → b {
    : b sums ( gk_buf_ok xsm )
    ? & & ! sums <= batch 8 == % n 256 0 { ^ ( __lk_rmsnorm_x8_sl kit x xs w y ys n eps batch xq xd plan ) } {}
    : ~ GkCall c ( gk_call_new )
    ? sums { ( gk_call_dev c `XS` xsm ) } {}
    ( gk_call_dev_in c `x` x ) ( gk_call_dev_in c `w` w ) ( gk_call_dev c `y` y )
    ( gk_call_bytes c `XQ` ( gk_bbuf_of xq 0 * 4 ( gk_buf_len xq ) ) ) ( gk_call_dev c `XD` xd )
    ( gk_call_i64 c `n` n ) ( gk_call_f64 c `eps` eps ) ( gk_call_i64 c `batch` batch )
    ( gk_call_i64 c `xs` xs ) ( gk_call_i64 c `ys` ys )
    : ~ String o ( string_from `SHARED_F(red, 32);
long long row = bid;
float ss = 0.0f;
for (long long j = tid; j < n; j += 1024) { float v = LD(x, row * xs + j); ss += v * v; }
for (int m = 16; m > 0; m >>= 1) { ss += SHFL_XOR(ss, m); }
if ((tid & 31) == 0) { ST(red, tid >> 5, ss); }
SYNC();
float tot = LD(red, tid & 31);
for (int m = 16; m > 0; m >>= 1) { tot += SHFL_XOR(tot, m); }
float inv = rsqrtf(tot / n + (float)eps);
long long nit = (n + 1023) / 1024;
for (long long it = 0; it < nit; it++) {
    long long i = it * 1024 + tid;
    bool ok = i < n;
    float v = ok ? LD(x, row * xs + i) * inv * LD(w, i) : 0.0f;
    if (ok) { ST(y, row * ys + i, v); }
` )
    ( string_push_str o ( string_data ( _lk_q8_tail `v` `row * n + i` `ok` sums ) ) )
    ( string_push_str o `}` )
    ^ ( _lk_rec kit c ? sums `nl_rmsnorm_k8s` `nl_rmsnorm_k8` ( string_data o ) batch 1024 plan )
}

// lk_rmsnorm_x8 for a few rows: a row is n / 256 blocks, each summing the
// whole row's squares (from L2: x is not written) and scaling its own 256
// values — one block a row ran its quantisation tail on a single SM,
// 5.2 µs a 5120 row against 1.8.
@ __lk_rmsnorm_x8_sl GpuKit kit GkBuf x i xs GkBuf w GkBuf y i ys i n f eps i batch GkBuf xq GkBuf xd inout ( Vec GkLaunch ) plan → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `x` x ) ( gk_call_dev_in c `w` w ) ( gk_call_dev c `y` y )
    ( gk_call_bytes c `XQ` ( gk_bbuf_of xq 0 * 4 ( gk_buf_len xq ) ) ) ( gk_call_dev c `XD` xd )
    ( gk_call_i64 c `n` n ) ( gk_call_f64 c `eps` eps ) ( gk_call_i64 c `batch` batch )
    ( gk_call_i64 c `xs` xs ) ( gk_call_i64 c `ys` ys )
    : i ns / n 256
    : ~ String o ( string_from `SHARED_F(red, 8);
long long ns = n / 256;
long long row = bid / ns;
long long i = (bid % ns) * 256 + tid;
float ss = 0.0f;
for (long long j = tid; j < n; j += 256) { float u = LD(x, row * xs + j); ss += u * u; }
for (int m = 16; m > 0; m >>= 1) { ss += SHFL_XOR(ss, m); }
if ((tid & 31) == 0) { ST(red, tid >> 5, ss); }
float xv = LD(x, row * xs + i);
float wv = LD(w, i);
SYNC();
float tot = LD(red, tid & 7);
for (int m = 4; m > 0; m >>= 1) { tot += SHFL_XOR(tot, m); }
float inv = rsqrtf(tot / n + (float)eps);
bool ok = true;
float v = xv * inv * wv;
ST(y, row * ys + i, v);
` )
    ( string_push_str o ( string_data ( _lk_q8_tail `v` `row * n + i` `ok` F ) ) )
    ^ ( _lk_rec kit c `nl_rmsnorm_k8sl` ( string_data o ) * batch ns 256 plan )
}

// lk_silumul that also leaves g quantised for lk_matvec_x8 (g: position-
// major rows of cols; n = batch · cols).
// (`wg` F: the quantised x is all its reader takes — g is not written)
@ lk_silumul_x8 GpuKit kit GkBuf g GkBuf u i n GkBuf xq GkBuf xd GkBuf xsm b wg inout ( Vec GkLaunch ) plan → b {
    : b sums ( gk_buf_ok xsm )
    : ~ GkCall c ( gk_call_new )
    ? sums { ( gk_call_dev c `XS` xsm ) } {}
    ( gk_call_dev c `g` g ) ( gk_call_dev_in c `u` u ) ( gk_call_i64 c `n` n )
    ( gk_call_bytes c `XQ` ( gk_bbuf_of xq 0 * 4 ( gk_buf_len xq ) ) ) ( gk_call_dev c `XD` xd )
    : ~ String o ( string_from `long long e = bid * 256 + tid;
bool ok = e < n;
float v0 = ok ? LD(g, e) : 0.0f;
float v = ok ? (v0 / (1.0f + expf(-v0))) * LD(u, e) : 0.0f;
` )
    ? wg { ( string_push_str o `if (ok) { ST(g, e, v); }
` ) } {}
    ( string_push_str o ( string_data ( _lk_q8_tail `v` `e` `ok` sums ) ) )
    ^ ( _lk_rec kit c ? sums ? wg `nl_silumul8s` `nl_silumul8q` `nl_silumul8` ( string_data o ) / + n 255 256 256 plan )
}

// Can lk_matvec_x8 take this matvec (else lk_matvec)?
@ lk_x8_ok GpuKit kit b warp LkW w i xoff i cols i batch GkBuf xq → b {
    ( _lk_env )
    ? | | ! warp ! ( gk_buf_ok xq ) < g_lk_x8 1 { ^ F } {}
    : i gt . w gt
    ? | | | | == gt 12 == gt 13 == gt 14 == gt 23 == gt 8 {} { ^ F }
    ^ & & & & >= batch g_lk_x8_min <= batch g_lk_x8_max == % cols 256 0 == % xoff 4 0 <= * batch cols * 4 ( gk_buf_len xq )
}

// The integer batched matvec over x quantised beforehand (`fresh`: quantise
// it now) — lk_x8_ok first.
@ lk_matvec_x8 GpuKit kit LkW w i woff GkBuf x i xoff GkBuf y i yoff i rows i cols i batch GkBuf xq GkBuf xd b fresh inout ( Vec GkLaunch ) plan → b {
    ^ ( __lk_matvec_x8 kit w woff x xoff y yoff rows cols batch xq xd fresh F plan )
}

@ __lk_matvec_x8 GpuKit kit LkW w i woff GkBuf x i xoff GkBuf y i yoff i rows i cols i batch GkBuf xq GkBuf xd b fresh b acc inout ( Vec GkLaunch ) plan → b {
    ? fresh { ? ( lk_quant_x8 kit x xoff * batch cols xq xd plan ) {} { ^ F } } {}
    : i gt . w gt
    : ~ GkCall c ( gk_call_new )
    ( gk_call_bytes_in c `W` . w q )
    ( gk_call_bytes_in c `XQ` ( gk_bbuf_of xq 0 * 4 ( gk_buf_len xq ) ) ) ( gk_call_dev_in c `XD` xd ) ( gk_call_dev c `y` y )
    ( gk_call_i64 c `woff` woff ) ( gk_call_i64 c `yoff` yoff )
    ( gk_call_i64 c `rows` rows ) ( gk_call_i64 c `cols` cols ) ( gk_call_i64 c `batch` batch )
    : i nbt ? > batch 8 8 batch
    : i ngr / + batch - nbt 1 nbt
    : i btr ( __lk_bq_r nbt )
    : i wgb * / + rows - btr 1 btr ngr
    // (a row of 64+ superblocks: eight warps share it — 828 -> 888 GB/s on
    // a 27B model's 5120 × 17408 down projection; one of fewer than four has
    // no work for four)
    : i P ? >= cols 16384 8 ? < cols 1024 / cols 256 4
    : i bthr * 32 P
    : String bn ( string_from ? == gt 12 `nl_bq_q4_k_` ? == gt 13 `nl_bq_q5_k_` ? == gt 14 `nl_bq_q6_k_` ? == gt 8 `nl_bq_q8_0_` `nl_bq_iq4_xs_` )
    ? != P 4 { ( string_push_str bn `w` ) ( string_push_int bn P ) ( string_push_str bn `_` ) } {}
    ? acc { ( string_push_str bn `a_` ) } {}
    ( string_push_int bn nbt ) ( string_push_str bn `r` ) ( string_push_int bn btr )
    ? == gt 12 { ^ ( _lk_rec kit c ( string_data bn ) ( string_data ( __lk_bq_qk P acc F nbt ) ) wgb bthr plan ) } {}
    ? == gt 13 { ^ ( _lk_rec kit c ( string_data bn ) ( string_data ( __lk_bq_qk P acc T nbt ) ) wgb bthr plan ) } {}
    ? == gt 14 { ^ ( _lk_rec kit c ( string_data bn ) ( string_data ( __lk_bq_q6k P acc nbt ) ) wgb bthr plan ) } {}
    ? == gt 8 { ^ ( _lk_rec kit c ( string_data bn ) ( string_data ( __lk_bq_q8 P acc nbt ) ) wgb bthr plan ) } {}
    ^ ( _lk_rec kit c ( string_data bn ) ( string_data ( __lk_bq_iq4xs P acc nbt ) ) wgb bthr plan )
}

// y ← y + W·x (lk_matvec_x8's integer kernels, adding into y).
@ lk_matvec_x8_acc GpuKit kit LkW w i woff GkBuf x i xoff GkBuf y i yoff i rows i cols i batch GkBuf xq GkBuf xd b fresh inout ( Vec GkLaunch ) plan → b {
    ^ ( __lk_matvec_x8 kit w woff x xoff y yoff rows cols batch xq xd fresh T plan )
}

// ── tensor-core GEMM (prefill) ──────────────────────────────────────
//
// y[pos][row] = Σ_k W[row][k]·x[pos][k] for a chunk of positions, on the
// tensor cores (MMA16816: f16 in, f32 accumulate). A block of 256 threads
// takes 128 weight rows × 64 positions; per step of 32 k (one K-quant
// sub-block) every thread dequantises 16 weights (row tid/2, half tid%2 of
// the sub-block) and two words of x into shared memory, as f16 pairs packed
// the way the MMA fragments take them, then each of the eight warps — 4
// along the rows, 2 along the positions — runs 2 × 4 MMA tiles twice, with
// one 64-bit shared load per fragment pair (rows 12 words apart: no bank
// conflicts). `dq` writes v0..v15 for row `drow`'s block at `bp`,
// sub-block `sb`, half `dhf`.
// Where __lk_gemm's text has all its sums and has stored none: what a caller
// puts here (__lk_gemm_act) is done to them first.
: s LK_GEMM_SUMS `{ }
`

// `gen` with ReLU² (lk_relu2, `lim` its clamp) on every sum before it is
// stored: the products up of a gateless expert, whose activation read and
// wrote them all once more.
@ __lk_gemm_act String gen → String {
    : ~ String o ( string_from `{
    float l = (float)lim;
` )
    : i n * 8 / g_lk_gemm_n 16
    : ~ i k 0
    ~ < k n {
        : String ks ( string_new )
        ( string_push_int ks k )
        ( string_push_str o ( string_data ( string_replace ( string_from `    c@ = l > 0.0f ? l * tanhf(c@ / l) : c@;
    c@ = c@ > 0.0f ? c@ * c@ : 0.0f;
` ) `@` ( string_data ks ) ) ) )
        = k + k 1
    }
    ( string_push_str o `}
` )
    ^ ( string_replace gen LK_GEMM_SUMS ( string_data o ) )
}

// (for a file that decodes its own way: `dq` as here, defining v0 … v15)
@ _lk_gemm i bs i blkel s dq → String { ^ ( __lk_gemm bs blkel dq ) }

@ __lk_gemm i bs i blkel s dq → String {
    : i PN g_lk_gemm_n
    : i NT / PN 16
    : ~ String o ( string_from `SHARED_L(ws, 1536);
SHARED_L(xs, ` )
    ( string_push_int o * PN 12 ) ( string_push_str o `);
long long nbm = (rows + 127) / 128;
long long bm = bid % nbm;
long long bn = bid / nbm;
long long row0 = bm * 128;
long long pos0 = bn * ` ) ( string_push_int o PN ) ( string_push_str o `;
int warp = (int)(tid >> 5);
int lane = (int)(tid & 31);
int g = lane >> 2;
int t4 = lane & 3;
int wm = warp >> 1;
int wn = warp & 1;
int drow = (int)(tid >> 1);
int dhf = (int)(tid & 1);
long long grow = row0 + drow < rows ? row0 + drow : rows - 1;
long long nblk = cols / ` )
    ( string_push_int o blkel )
    ( string_push_str o `;
long long rbase = woff + grow * nblk * ` )
    ( string_push_int o bs )
    ( string_push_str o `;
int xp = (int)(tid / ` ) ( string_push_int o / 256 PN ) ( string_push_str o `);
int xw0 = (int)(tid % ` ) ( string_push_int o / 256 PN ) ( string_push_str o `);
long long gpos = pos0 + xp;
bool xlive = gpos < batch;
long long xrow = xoff + (xlive ? gpos : 0) * cols;
` )
    : ~ i q 0
    ~ < q * 8 NT { ( string_push_str o `float c` ) ( string_push_int o q ) ( string_push_str o ` = 0.0f;
` ) = q + q 1 }
    ( string_push_str o `for (long long kk = 0; kk < cols; kk += 32) {
    long long blk = kk / ` )
    ( string_push_int o blkel )
    ( string_push_str o `;
    int sb = (int)((kk >> 5) & 7);
    long long bp = rbase + blk * ` )
    ( string_push_int o bs )
    ( string_push_str o `;
` )
    ( string_push_str o dq )
    // word t of a 16-k chunk holds k = 2t, 2t+1, 2t+8, 2t+9 — one 64-bit
    // load is a fragment's (k, k+1) and (k+8, k+9) registers
    ( string_push_str o `    int wo = drow * 12 + 4 * dhf;
    ST(ws, wo, (long long)HPACK2(v0, v1) | ((long long)HPACK2(v8, v9) << 32));
    ST(ws, wo + 1, (long long)HPACK2(v2, v3) | ((long long)HPACK2(v10, v11) << 32));
    ST(ws, wo + 2, (long long)HPACK2(v4, v5) | ((long long)HPACK2(v12, v13) << 32));
    ST(ws, wo + 3, (long long)HPACK2(v6, v7) | ((long long)HPACK2(v14, v15) << 32));
    for (int xc = 0; xc < ` ) ( string_push_int o / * PN 8 256 ) ( string_push_str o `; xc++) {
        int xq = xw0 * ` ) ( string_push_int o / * PN 8 256 ) ( string_push_str o ` + xc;
        int ch = xq >> 2;
        int xw = xq & 3;
        float y0 = 0.0f; float y1 = 0.0f; float y2 = 0.0f; float y3 = 0.0f;
        if (xlive) {
            long long xi = xrow + kk + 16 * ch + 2 * xw;
            y0 = LD(x, xi); y1 = LD(x, xi + 1); y2 = LD(x, xi + 8); y3 = LD(x, xi + 9);
        }
        ST(xs, xp * 12 + 4 * ch + xw, (long long)HPACK2(y0, y1) | ((long long)HPACK2(y2, y3) << 32));
    }
    SYNC();
` )
    : ~ i ks 0
    ~ < ks 2 {
        ( string_push_str o `    {
` )
        : ~ i mt 0
        ~ < mt 2 {
            ( string_push_str o `    long long la` ) ( string_push_int o mt ) ( string_push_str o ` = LD(ws, (wm * 32 + ` ) ( string_push_int o * mt 16 ) ( string_push_str o ` + g) * 12 + ` ) ( string_push_int o * ks 4 ) ( string_push_str o ` + t4);
    long long lb` ) ( string_push_int o mt ) ( string_push_str o ` = LD(ws, (wm * 32 + ` ) ( string_push_int o + * mt 16 8 ) ( string_push_str o ` + g) * 12 + ` ) ( string_push_int o * ks 4 ) ( string_push_str o ` + t4);
` )
            = mt + mt 1
        }
        : ~ i nt 0
        ~ < nt NT {
            ( string_push_str o `    {
    long long lx = LD(xs, (wn * ` ) ( string_push_int o / PN 2 ) ( string_push_str o ` + ` ) ( string_push_int o * nt 8 ) ( string_push_str o ` + g) * 12 + ` ) ( string_push_int o * ks 4 ) ( string_push_str o ` + t4);
` )
            = mt 0
            ~ < mt 2 {
                : i cb * 4 + * mt NT nt
                ( string_push_str o `    MMA16816(la` ) ( string_push_int o mt ) ( string_push_str o ` & 4294967295LL, lb` ) ( string_push_int o mt ) ( string_push_str o ` & 4294967295LL, la` ) ( string_push_int o mt ) ( string_push_str o ` >> 32, lb` ) ( string_push_int o mt )
                ( string_push_str o ` >> 32, lx & 4294967295LL, lx >> 32, c` ) ( string_push_int o cb ) ( string_push_str o `, c` ) ( string_push_int o + cb 1 ) ( string_push_str o `, c` ) ( string_push_int o + cb 2 ) ( string_push_str o `, c` ) ( string_push_int o + cb 3 ) ( string_push_str o `);
` )
                = mt + mt 1
            }
            ( string_push_str o `    }
` )
            = nt + nt 1
        }
        ( string_push_str o `    }
` )
        = ks + ks 1
    }
    ( string_push_str o `    SYNC();
}
` )
    ( string_push_str o LK_GEMM_SUMS )
    // the stores: c[(mt·4 + nt)·4 + q] is row wm·32 + mt·16 + g (+8 for q ≥ 2),
    // position wn·32 + nt·8 + 2·t4 (+1 for odd q)
    : ~ i mt2 0
    ~ < mt2 2 {
        : ~ i nt2 0
        ~ < nt2 NT {
            : ~ i qq 0
            ~ < qq 4 {
                : i cb2 + * 4 + * mt2 NT nt2 qq
                ( string_push_str o `{
    long long rr = row0 + wm * 32 + ` ) ( string_push_int o + * mt2 16 ? >= qq 2 8 0 ) ( string_push_str o ` + g;
    long long pp = pos0 + wn * ` ) ( string_push_int o / PN 2 ) ( string_push_str o ` + ` ) ( string_push_int o + * nt2 8 % qq 2 ) ( string_push_str o ` + 2 * t4;
    if (rr < rows && pp < batch) { ST(y, yoff + pp * rows + rr, c` ) ( string_push_int o cb2 ) ( string_push_str o `); }
}
` )
                = qq + qq 1
            }
            = nt2 + nt2 1
        }
        = mt2 + mt2 1
    }
    ^ o
}

// IQ4_NL: a 32-element block is the k step; its 16 quant bytes as halves
// (the 18-byte blocks are 2-byte aligned), low nibbles for half 0.
@ __lk_gemm_dq_iq4nl → String {
    : ~ String o ( string_from `    float dsc = F16(LD16(W, bp));
    int nsh = 4 * dhf;
` )
    : ~ i w 0
    ~ < w 4 {
        ( string_push_str o `    unsigned int q` ) ( string_push_int o w ) ( string_push_str o ` = (LD16(W, bp + ` ) ( string_push_int o + 2 * w 4 ) ( string_push_str o `) | (LD16(W, bp + ` ) ( string_push_int o + 4 * w 4 ) ( string_push_str o `) << 16)) >> nsh;
` )
        = w + w 1
    }
    : ~ i e 0
    ~ < e 16 {
        : String ex ( string_from `(q` )
        ( string_push_int ex / e 4 ) ( string_push_str ex ` >> ` ) ( string_push_int ex * 8 % e 4 ) ( string_push_str ex `) & 15u` )
        ( string_push_str o `    float v` ) ( string_push_int o e ) ( string_push_str o ` = dsc * ` ) ( string_push_str o ( string_data ( __lk_iq4 ( string_data ex ) ) ) ) ( string_push_str o `;
` )
        = e + e 1
    }
    ^ o
}

// Q8_0 in the split row layout: the row's scales, then its quants.
@ __lk_gemm_dq_q8 → String {
    : ~ String o ( string_from `    float dsc = F16(LD16(W, rbase + 2 * blk));
    long long qo = rbase + 2 * nblk + 32 * blk + 16 * dhf;
` )
    : ~ i w 0
    ~ < w 4 {
        ( string_push_str o `    unsigned int q` ) ( string_push_int o w ) ( string_push_str o ` = (((qo & 3) == 0) ? LD32(W, qo + ` ) ( string_push_int o * w 4 )
        ( string_push_str o `) : (LD16(W, qo + ` ) ( string_push_int o * w 4 ) ( string_push_str o `) | (LD16(W, qo + ` ) ( string_push_int o + * w 4 2 ) ( string_push_str o `) << 16)));
` )
        = w + w 1
    }
    : ~ i e 0
    ~ < e 16 {
        ( string_push_str o `    float v` ) ( string_push_int o e ) ( string_push_str o ` = dsc * (float)(signed char)((q` ) ( string_push_int o / e 4 ) ( string_push_str o ` >> ` ) ( string_push_int o * 8 % e 4 ) ( string_push_str o `) & 255u);
` )
        = e + e 1
    }
    ^ o
}

// Q3_K: sub-block sb is elements 32·sb + k of half n = sb / 4, its 2-bit
// quants at shift 2·(sb % 4) of quant bytes 32n + k, the mask bit
// 4n + sb % 4 of mask byte k, scale 8n + 2·(sb % 4) + k / 16.
@ __lk_gemm_dq_q3k → String {
    : ~ String o ( string_from `    int n3 = sb >> 2;
    int j3 = sb & 3;
    long long sc = bp + 96;
    int is = 8 * n3 + 2 * j3 + dhf;
    int lo = is < 8 ? ((int)LD(W, sc + is) & 15) : ((int)LD(W, sc + is - 8) >> 4);
    int hi = ((int)LD(W, sc + 8 + (is & 3)) >> (2 * (is >> 2))) & 3;
    float dsc = F16(LD16(W, bp + 108)) * (float)((lo | (hi << 4)) - 32);
    long long qo = bp + 32 + 32 * n3 + 16 * dhf;
    long long mo = bp + 16 * dhf;
    int qsh = 2 * j3;
    int msh = 4 * n3 + j3;
` )
    : ~ i w 0
    ~ < w 4 {
        ( string_push_str o `    unsigned int q` ) ( string_push_int o w ) ( string_push_str o ` = (LD16(W, qo + ` ) ( string_push_int o * w 4 ) ( string_push_str o `) | (LD16(W, qo + ` ) ( string_push_int o + * w 4 2 ) ( string_push_str o `) << 16)) >> qsh;
    unsigned int m` ) ( string_push_int o w ) ( string_push_str o ` = (LD16(W, mo + ` ) ( string_push_int o * w 4 ) ( string_push_str o `) | (LD16(W, mo + ` ) ( string_push_int o + * w 4 2 ) ( string_push_str o `) << 16)) >> msh;
` )
        = w + w 1
    }
    : ~ i e 0
    ~ < e 16 {
        : i wi / e 4
        : i bi * 8 % e 4
        ( string_push_str o `    float v` ) ( string_push_int o e ) ( string_push_str o ` = dsc * (float)((int)((q` ) ( string_push_int o wi ) ( string_push_str o ` >> ` ) ( string_push_int o bi ) ( string_push_str o `) & 3u) - (((m` ) ( string_push_int o wi ) ( string_push_str o ` >> ` ) ( string_push_int o bi ) ( string_push_str o `) & 1u) != 0u ? 0 : 4));
` )
        = e + e 1
    }
    ^ o
}

// The 16 weights of each format's sub-block half, as v0..v15.
@ __lk_gemm_dq_qk b five → String {
    : ~ String o ( string_from `    unsigned int dm = LD32(W, bp);
    float d = F16(dm & 65535u);
    float dmin = F16(dm >> 16);
    unsigned int s0 = LD32(W, bp + 4);
    unsigned int s1 = LD32(W, bp + 8);
    unsigned int s2 = LD32(W, bp + 12);
    int sh8 = 8 * (sb & 3);
    int b0x = (int)((s0 >> sh8) & 255u);
    int b1x = (int)((s1 >> sh8) & 255u);
    int b2x = (int)((s2 >> sh8) & 255u);
    float dsc = d * (float)(sb < 4 ? (b0x & 63) : ((b2x & 15) | ((b0x >> 6) << 4)));
    float dmn = dmin * (float)(sb < 4 ? (b1x & 63) : ((b2x >> 4) | ((b1x >> 6) << 4)));
    long long qo = bp + ` )
    ( string_push_str o ? five `48` `16` )
    ( string_push_str o ` + 32 * (sb >> 1) + 16 * dhf;
    int nsh = 4 * (sb & 1);
` )
    : ~ i w 0
    ~ < w 4 {
        ( string_push_str o `    unsigned int q` ) ( string_push_int o w ) ( string_push_str o ` = LD32(W, qo + ` ) ( string_push_int o * w 4 ) ( string_push_str o `) >> nsh;
` )
        ? five { ( string_push_str o `    unsigned int h` ) ( string_push_int o w ) ( string_push_str o ` = LD32(W, bp + 16 + 16 * dhf + ` ) ( string_push_int o * w 4 ) ( string_push_str o `) >> sb;
` ) } {}
        = w + w 1
    }
    : ~ i e 0
    ~ < e 16 {
        : i wi / e 4
        : i bi * 8 % e 4
        ( string_push_str o `    float v` ) ( string_push_int o e ) ( string_push_str o ` = dsc * (float)(((q` ) ( string_push_int o wi ) ( string_push_str o ` >> ` ) ( string_push_int o bi ) ( string_push_str o `) & 15u)` )
        ? five { ( string_push_str o ` | (((h` ) ( string_push_int o wi ) ( string_push_str o ` >> ` ) ( string_push_int o bi ) ( string_push_str o `) & 1u) << 4)` ) } {}
        ( string_push_str o `) - dmn;
` )
        = e + e 1
    }
    ^ o
}

@ __lk_gemm_dq_q6k → String {
    : ~ String o ( string_from `    int hn6 = sb >> 2;
    int grp = sb & 3;
    float d6 = F16(LD16(W, bp + 208));
    float dsc = d6 * (float)(signed char)LD(W, bp + 192 + 8 * hn6 + dhf + 2 * grp);
    long long qo = bp + 64 * hn6 + 32 * (grp & 1) + 16 * dhf;
    long long ho = bp + 128 + 32 * hn6 + 16 * dhf;
    int nsh = 4 * (grp >> 1);
    int hsh = 2 * grp;
` )
    : ~ i w 0
    ~ < w 4 {
        ( string_push_str o `    unsigned int q` ) ( string_push_int o w ) ( string_push_str o ` = (LD16(W, qo + ` ) ( string_push_int o * w 4 ) ( string_push_str o `) | (LD16(W, qo + ` ) ( string_push_int o + * w 4 2 ) ( string_push_str o `) << 16)) >> nsh;
    unsigned int h` ) ( string_push_int o w ) ( string_push_str o ` = (LD16(W, ho + ` ) ( string_push_int o * w 4 ) ( string_push_str o `) | (LD16(W, ho + ` ) ( string_push_int o + * w 4 2 ) ( string_push_str o `) << 16)) >> hsh;
` )
        = w + w 1
    }
    : ~ i e 0
    ~ < e 16 {
        : i wi / e 4
        : i bi * 8 % e 4
        ( string_push_str o `    float v` ) ( string_push_int o e ) ( string_push_str o ` = dsc * (float)((int)(((q` ) ( string_push_int o wi ) ( string_push_str o ` >> ` ) ( string_push_int o bi ) ( string_push_str o `) & 15u) | (((h` ) ( string_push_int o wi ) ( string_push_str o ` >> ` ) ( string_push_int o bi ) ( string_push_str o `) & 3u) << 4)) - 32);
` )
        = e + e 1
    }
    ^ o
}

@ __lk_gemm_dq_iq4xs → String {
    : ~ String o ( string_from `    unsigned int dh = LD32(W, bp);
    unsigned int sl4 = LD32(W, bp + 4);
    int shi = (int)(dh >> 16);
    int ls = (int)((sl4 >> (8 * (sb >> 1) + 4 * (sb & 1))) & 15u) | (((shi >> (2 * sb)) & 3) << 4);
    float dsc = F16(dh & 65535u) * (float)(ls - 32);
    long long qo = bp + 8 + 16 * sb;
    int nsh = 4 * dhf;
` )
    : ~ i w 0
    ~ < w 4 {
        ( string_push_str o `    unsigned int q` ) ( string_push_int o w ) ( string_push_str o ` = LD32(W, qo + ` ) ( string_push_int o * w 4 ) ( string_push_str o `) >> nsh;
` )
        = w + w 1
    }
    : ~ i e 0
    ~ < e 16 {
        : String ex ( string_from `(q` )
        ( string_push_int ex / e 4 ) ( string_push_str ex ` >> ` ) ( string_push_int ex * 8 % e 4 ) ( string_push_str ex `) & 15u` )
        ( string_push_str o `    float v` ) ( string_push_int o e ) ( string_push_str o ` = dsc * ` ) ( string_push_str o ( string_data ( __lk_iq4 ( string_data ex ) ) ) ) ( string_push_str o `;
` )
        = e + e 1
    }
    ^ o
}

// ── skinny tensor-core matvecs (2..8 positions) ─────────────────────
//
// For a few positions — a speculative decoder's verification step — a warp
// takes 16 weight rows × 8 positions on the tensor cores, its fragments
// straight from registers. The sum over k does not care how k is ordered,
// as long as the weights and x agree, so lane (g, t) takes k = 4t..4t+3 of
// each 16-k chunk where the MMA's own order would put 2t, 2t+1, 2t+8, 2t+9:
// four consecutive weights of rows g and g+8 (one 32-bit load each) and
// four consecutive x of position g (one LD4). A row past the end reads the
// last row; a position past the batch reads position 0 — neither is stored.
// `wq` dequantises w0..w3 of row `rr` for chunk `c` of block `bp` (`kl`:
// 4t, the chunk-relative k).
@ __lk_tcmv i blkel i bs s wq → String {
    : ~ String o ( string_from `SHARED_F(red, 1024);
int wv = (int)(tid >> 5);
int lane = (int)(tid & 31);
int g = lane >> 2;
int t4 = lane & 3;
long long nrt = (rows + 15) / 16;
long long r0 = (bid % nrt) * 16;
long long p0 = (bid / nrt) * 8;
long long nblk = cols / ` )
    ( string_push_int o blkel )
    ( string_push_str o `;
long long ra = r0 + g < rows ? r0 + g : rows - 1;
long long rb2 = r0 + g + 8 < rows ? r0 + g + 8 : rows - 1;
long long wa = woff + ra * nblk * ` ) ( string_push_int o bs ) ( string_push_str o `;
long long wb = woff + rb2 * nblk * ` ) ( string_push_int o bs ) ( string_push_str o `;
long long xp = p0 + g < batch ? p0 + g : 0;
long long xrow = xoff + xp * cols;
int kl = 4 * t4;
float c0 = 0.0f;
float c1 = 0.0f;
float c2 = 0.0f;
float c3 = 0.0f;
long long nit = (cols + 127) / 128;
for (long long it = 0; it < nit; it++) {
    // (the same count of steps for every warp — the MMA needs the whole
    // block in step; a warp whose chunk is past the row multiplies zeros)
    long long kq = it * 128 + 16 * wv;
    bool kin = kq < cols;
    long long kk = kin ? kq : 0;
    long long blk = kk / ` ) ( string_push_int o blkel ) ( string_push_str o `;
    int c = (int)((kk % ` ) ( string_push_int o blkel ) ( string_push_str o `) >> 4);
    float x0 = 0.0f; float x1 = 0.0f; float x2 = 0.0f; float x3 = 0.0f;
    if (kin) { LD4(x, xrow + kk + kl, x0, x1, x2, x3); }
    unsigned int bb0 = HPACK2(x0, x1);
    unsigned int bb1 = HPACK2(x2, x3);
    unsigned int aa0;
    unsigned int aa1;
    unsigned int aa2;
    unsigned int aa3;
    {
        long long bp = wa + blk * ` ) ( string_push_int o bs ) ( string_push_str o `;
        long long rbase = wa;
` )
    ( string_push_str o wq )
    ( string_push_str o `        aa0 = HPACK2(w0, w1);
        aa2 = HPACK2(w2, w3);
    }
    {
        long long bp = wb + blk * ` ) ( string_push_int o bs ) ( string_push_str o `;
        long long rbase = wb;
` )
    ( string_push_str o wq )
    ( string_push_str o `        aa1 = HPACK2(w0, w1);
        aa3 = HPACK2(w2, w3);
    }
    MMA16816(aa0, aa1, aa2, aa3, bb0, bb1, c0, c1, c2, c3);
}
// the eight warps' partial sums, joined: thread (lane, q) adds column q of
// lane's four outputs over the warps
ST(red, (wv * 32 + lane) * 4, c0);
ST(red, (wv * 32 + lane) * 4 + 1, c1);
ST(red, (wv * 32 + lane) * 4 + 2, c2);
ST(red, (wv * 32 + lane) * 4 + 3, c3);
SYNC();
if (tid < 128) {
    int ln = (int)(tid >> 2);
    int q = (int)(tid & 3);
    float tot = 0.0f;
    for (int w = 0; w < 8; w++) { tot += LD(red, (w * 32 + ln) * 4 + q); }
    long long rg = r0 + (ln >> 2) + (q >= 2 ? 8 : 0);
    long long pa = p0 + 2 * (ln & 3) + (q & 1);
    if (rg < rows && pa < batch) { ST(y, yoff + pa * rows + rg, tot); }
}` )
    ^ o
}

// The formats' four weights: chunk c of the block, k = 16c + kl .. +3.
@ __lk_tcw_qk b five → String {
    : ~ String o ( string_from `        int sb = c >> 1;
        int l = 16 * (c & 1) + kl;
        unsigned int dm = LD32(W, bp);
        int sh8 = 8 * (sb & 3);
        int b0x = (int)((LD32(W, bp + 4) >> sh8) & 255u);
        int b1x = (int)((LD32(W, bp + 8) >> sh8) & 255u);
        int b2x = (int)((LD32(W, bp + 12) >> sh8) & 255u);
        float dsc = F16(dm & 65535u) * (float)(sb < 4 ? (b0x & 63) : ((b2x & 15) | ((b0x >> 6) << 4)));
        float dmn = F16(dm >> 16) * (float)(sb < 4 ? (b1x & 63) : ((b2x >> 4) | ((b1x >> 6) << 4)));
        unsigned int q = LD32(W, bp + ` )
    ( string_push_str o ? five `48` `16` )
    ( string_push_str o ` + 32 * (sb >> 1) + l) >> (4 * (sb & 1));
` )
    ? five {
        ( string_push_str o `        unsigned int h = LD32(W, bp + 16 + l) >> sb;
        float w0 = dsc * (float)((q & 15u) | ((h & 1u) << 4)) - dmn;
        float w1 = dsc * (float)(((q >> 8) & 15u) | (((h >> 8) & 1u) << 4)) - dmn;
        float w2 = dsc * (float)(((q >> 16) & 15u) | (((h >> 16) & 1u) << 4)) - dmn;
        float w3 = dsc * (float)(((q >> 24) & 15u) | (((h >> 24) & 1u) << 4)) - dmn;
` )
    } {
        ( string_push_str o `        float w0 = dsc * (float)(q & 15u) - dmn;
        float w1 = dsc * (float)((q >> 8) & 15u) - dmn;
        float w2 = dsc * (float)((q >> 16) & 15u) - dmn;
        float w3 = dsc * (float)((q >> 24) & 15u) - dmn;
` )
    }
    ^ o
}

@ __lk_tcw_q6k → s {
    ^ `        int hn6 = c >> 3;
        int grp = (c & 7) >> 1;
        int l = 16 * (c & 1) + kl;
        float dsc = F16(LD16(W, bp + 208)) * (float)(signed char)LD(W, bp + 192 + 8 * hn6 + (c & 1) + 2 * grp);
        long long qo = bp + 64 * hn6 + 32 * (grp & 1) + l;
        unsigned int q = (LD16(W, qo) | (LD16(W, qo + 2) << 16)) >> (4 * (grp >> 1));
        long long ho = bp + 128 + 32 * hn6 + l;
        unsigned int h = (LD16(W, ho) | (LD16(W, ho + 2) << 16)) >> (2 * grp);
        float w0 = dsc * (float)((int)((q & 15u) | ((h & 3u) << 4)) - 32);
        float w1 = dsc * (float)((int)(((q >> 8) & 15u) | (((h >> 8) & 3u) << 4)) - 32);
        float w2 = dsc * (float)((int)(((q >> 16) & 15u) | (((h >> 16) & 3u) << 4)) - 32);
        float w3 = dsc * (float)((int)(((q >> 24) & 15u) | (((h >> 24) & 3u) << 4)) - 32);
`
}

@ __lk_tcw_iq4xs → String {
    : ~ String o ( string_from `        int ib = c >> 1;
        int j = 16 * (c & 1) + kl;
        unsigned int dh = LD32(W, bp);
        int shi = (int)(dh >> 16);
        int ls = (int)((LD32(W, bp + 4) >> (8 * (ib >> 1) + 4 * (ib & 1))) & 15u) | (((shi >> (2 * ib)) & 3) << 4);
        float dsc = F16(dh & 65535u) * (float)(ls - 32);
        unsigned int q = LD32(W, bp + 8 + 16 * ib + (j & 15)) >> (4 * (j >> 4));
` )
    ( string_push_str o `        float w0 = dsc * ` ) ( string_push_str o ( string_data ( __lk_iq4 `q & 15u` ) ) )
    ( string_push_str o `;
        float w1 = dsc * ` ) ( string_push_str o ( string_data ( __lk_iq4 `(q >> 8) & 15u` ) ) )
    ( string_push_str o `;
        float w2 = dsc * ` ) ( string_push_str o ( string_data ( __lk_iq4 `(q >> 16) & 15u` ) ) )
    ( string_push_str o `;
        float w3 = dsc * ` ) ( string_push_str o ( string_data ( __lk_iq4 `(q >> 24) & 15u` ) ) )
    ( string_push_str o `;
` )
    ^ o
}

@ __lk_tcw_iq4nl → String {
    : ~ String o ( string_from `        int j = 16 * (c & 1) + kl;
        float dsc = F16(LD16(W, bp));
        long long qo = bp + 2 + (j & 15);
        unsigned int q = (LD16(W, qo) | (LD16(W, qo + 2) << 16)) >> (4 * (j >> 4));
` )
    ( string_push_str o `        float w0 = dsc * ` ) ( string_push_str o ( string_data ( __lk_iq4 `q & 15u` ) ) )
    ( string_push_str o `;
        float w1 = dsc * ` ) ( string_push_str o ( string_data ( __lk_iq4 `(q >> 8) & 15u` ) ) )
    ( string_push_str o `;
        float w2 = dsc * ` ) ( string_push_str o ( string_data ( __lk_iq4 `(q >> 16) & 15u` ) ) )
    ( string_push_str o `;
        float w3 = dsc * ` ) ( string_push_str o ( string_data ( __lk_iq4 `(q >> 24) & 15u` ) ) )
    ( string_push_str o `;
` )
    ^ o
}

// q8_0 in the split row layout (scales, then quants): `rbase` is the row.
@ __lk_tcw_q8 → s {
    ^ `        float dsc = F16(LD16(W, rbase + 2 * blk));
        long long qo8 = rbase + 2 * nblk + 32 * blk + 16 * (c & 1) + kl;
        unsigned int q = ((((qo8) & 3) == 0) ? LD32(W, qo8) : (LD16(W, qo8) | (LD16(W, (qo8) + 2) << 16)));
        float w0 = dsc * (float)(signed char)(q & 255u);
        float w1 = dsc * (float)(signed char)((q >> 8) & 255u);
        float w2 = dsc * (float)(signed char)((q >> 16) & 255u);
        float w3 = dsc * (float)(signed char)(q >> 24);
`
}

// ── EXL3 (exllamav3's trellis quantisation) ─────────────────────────
//
// An EXL3 linear (in k, out n) is W = diag(suh) · H · Ŵ · H · diag(svh): Ŵ
// the k×n trellis-coded weight, H the 128×128 Sylvester Hadamard / sqrt(128)
// applied per 128-block, suh / svh sign-and-scale vectors. So
//   y = H(x ⊙ suh) · Ŵ, then H(·) ⊙ svh
// three launches: the input rotation, the trellis matvec, the output
// rotation, through the weight's scratch (`aux`: batch·k rotated inputs,
// then batch·n pre-rotation outputs).
//
// Ŵ is stored in 16×16 tiles, tile (tk, tn) at index tk·(n/16) + tn, each a
// RING of 256 positions over 128·k2 bits (k2 = twice the bits per weight:
// 2K, or 2K+1 for a half-integer rate, whose positions alternate K and K+1
// bits). Position t's 16-bit state is the ring's bits
// [S(t) − 16, S(t)), S(t) = ((t+1)·k2) >> 1, read MSB first and wrapping —
// the ring as 32-bit little-endian words, bit 0 the MSB of word 0. A
// state's value is its codebook's (the `f` table, 65536 entries: exl3.nu
// computes them exactly). Position t holds tile element (r, c) in the
// tensor-core fragment order: t = ((c mod 8)·4 + (r mod 8)/2)·8 + j,
// j = (r & 1) | (r ≥ 8)·2 | (c ≥ 8)·4.
// The format: exllamav3's tests/testlib/trellis.py, which
// tests/exl3_test.sh checks these kernels against.

// gt = LK_EXL3 + 100·codebook + k2 (codebook 0 3INST, 1 MCG, 2 MUL1)
: i LK_EXL3 1000

@ lk_exl3_k2 i gt → i { ^ % - gt LK_EXL3 100 }

// The state of Ŵ's element (kk, nn): `w` its value from table `lut`.
@ __lk_exl3_state → s {
    ^ `long long words = 4 * k2;
        long long pos = ((nn % 8) * 4 + (r % 8) / 2) * 8 + ((r & 1) | ((r >= 8) ? 2 : 0) | ((nn % 16 >= 8) ? 4 : 0));
        long long b1 = (((pos + 1) * k2) >> 1) + 128 * k2;
        long long i0 = ((b1 - 16) / 32) % words;
        long long i1 = ((b1 - 1) / 32) % words;
        long long sh = ((b1 - 1) / 32 + 1) * 32 - b1;
        unsigned long long hiw = (unsigned long long) LD32(T, tb + i0 * 4);
        unsigned long long low = (unsigned long long) LD32(T, tb + i1 * 4);
        long long st = (long long) ((((hiw << 32) | low) >> sh) & 0xffffull);
        float w = LD(lut, st);`
}

// The 128-block Sylvester Hadamard over rows of n (a multiple of 128),
// H[a, b] = (−1)^popcount(a & b) / sqrt(128):
//   y[yoff + b·ys + i] = (post ? s[soff + i] : 1) · Σj H[i mod 128, j] ·
//                        (pre ? s[soff + blk·128 + j] : 1) · x[xoff + b·xs + blk·128 + j]
// for i < ylim, blk = i / 128. x's rows are xs wide — an element at or past
// xs reads as 0 (an input narrower than the weight's padded width); y's are
// ys wide, and only the first ylim outputs are written (a padded output
// dropped).
@ lk_exl3_had GpuKit kit GkBuf x i xoff i xs GkBuf y i yoff i ys i ylim GkHBuf sgn i soff i pre i post i n i batch inout ( Vec GkLaunch ) plan → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `x` x ) ( gk_call_dev c `y` y ) ( gk_call_half_in c `S` sgn )
    ( gk_call_i64 c `xoff` xoff ) ( gk_call_i64 c `yoff` yoff ) ( gk_call_i64 c `soff` soff )
    ( gk_call_i64 c `xs` xs ) ( gk_call_i64 c `ys` ys ) ( gk_call_i64 c `ylim` ylim )
    ( gk_call_i64 c `pre` pre ) ( gk_call_i64 c `post` post ) ( gk_call_i64 c `n` n ) ( gk_call_i64 c `batch` batch )
    ^ ( _lk_ew kit c `nl_exl3_had` `if (gid < ylim * batch) {
    long long b = gid / ylim;
    long long i = gid % ylim;
    long long blk = i / 128;
    long long r = i % 128;
    long long x0 = xoff + b * xs;
    float acc = 0.0f;
    for (long long j = 0; j < 128; j++) {
        long long p = r & j;
        p ^= p >> 4;
        p ^= p >> 2;
        p ^= p >> 1;
        long long xi = blk * 128 + j;
        float v = xi < xs ? LD(x, x0 + xi) : 0.0f;
        if (pre != 0) { v *= LD(S, soff + xi); }
        acc += (p & 1) ? -v : v;
    }
    acc *= 0.08838834764831845f;
    if (post != 0) { acc *= LD(S, soff + i); }
    ST(y, yoff + b * ys + i, acc);
}` * ylim batch plan )
}

// The trellis matvec: out[ooff + b·n + nn] = Σkk Ŵ[kk, nn] · xh[b·k + kk], a
// thread per output column decoding each weight once for the whole batch
// (≤ 64 positions).
@ lk_exl3_mv GpuKit kit LkW w GkBuf xh GkBuf out i ooff i k i n i batch inout ( Vec GkLaunch ) plan → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_bytes_in c `T` . w q ) ( gk_call_dev_in c `lut` . w f ) ( gk_call_dev_in c `xh` xh ) ( gk_call_dev c `out` out )
    ( gk_call_i64 c `ooff` ooff ) ( gk_call_i64 c `k` k ) ( gk_call_i64 c `n` n ) ( gk_call_i64 c `batch` batch )
    ( gk_call_i64 c `k2` ( lk_exl3_k2 . w gt ) )
    : ~ String body ( string_from `LOCAL_F(acc, 64);
if (gid < n) {
    long long nn = gid;
    long long tiles_n = n / 16;
    for (long long b = 0; b < batch; b++) { ST(acc, b, 0.0f); }
    for (long long tk = 0; tk < k / 16; tk++) {
        long long tb = (tk * tiles_n + nn / 16) * 16 * k2;
        for (long long r = 0; r < 16; r++) {
        ` )
    ( string_push_str body ( __lk_exl3_state ) )
    ( string_push_str body `
            long long kk = tk * 16 + r;
            for (long long b = 0; b < batch; b++) { ST(acc, b, LD(acc, b) + w * LD(xh, b * k + kk)); }
        }
    }
    for (long long b = 0; b < batch; b++) { ST(out, ooff + b * n + nn, LD(acc, b)); }
}` )
    ^ ( _lk_ew kit c `nl_exl3_mv` ( string_data body ) n plan )
}

// Ŵ itself, k×n row-major f32 — what the tests compare with exllamav3's
// reference dequantisation, value for value.
@ lk_exl3_dequant GpuKit kit LkW w GkBuf out i k i n inout ( Vec GkLaunch ) plan → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_bytes_in c `T` . w q ) ( gk_call_dev_in c `lut` . w f ) ( gk_call_dev c `out` out )
    ( gk_call_i64 c `k` k ) ( gk_call_i64 c `n` n ) ( gk_call_i64 c `k2` ( lk_exl3_k2 . w gt ) )
    : ~ String body ( string_from `if (gid < k * n) {
    long long kk = gid / n;
    long long nn = gid % n;
    long long r = kk % 16;
    long long tb = ((kk / 16) * (n / 16) + nn / 16) * 16 * k2;
    ` )
    ( string_push_str body ( __lk_exl3_state ) )
    ( string_push_str body `
    ST(out, gid, w);
}` )
    ^ ( _lk_ew kit c `nl_exl3_dequant` ( string_data body ) * k n plan )
}

// The width an EXL3 linear stores a dimension at: exllamav3 pads both to
// a multiple of the 128-wide Hadamard block (GLM's kv_a_proj: 576 outputs,
// stored as 640). Its padded weight rows are zero.
@ lk_exl3_pad i d → i { ^ * / + d 127 128 128 }

// x (batch × cols) through an EXL3 weight into y (batch × rows): the three
// launches above, over the weight's padded widths — the input zero-extended
// to them, the padded outputs not written. A row range inside the weight
// (woff) has no meaning for EXL3 — the output rotation mixes its rows — and
// is refused.
@ __lk_exl3_matvec GpuKit kit LkW w i woff GkBuf x i xoff GkBuf y i yoff i rows i cols i batch inout ( Vec GkLaunch ) plan → b {
    ? | != woff 0 > batch 64 { ^ F } {}
    : i kp ( lk_exl3_pad cols )
    : i np ( lk_exl3_pad rows )
    // the scratch as two disjoint views: the rotated inputs, the outputs
    // before their rotation (a kernel may not read and write one buffer)
    : GkBuf xh ( gk_buf_view . w aux 0 * batch kp )
    : GkBuf yh ( gk_buf_view . w aux * batch kp * batch np )
    : ~ b ok ( lk_exl3_had kit x xoff cols xh 0 kp kp . w h 0 1 0 kp batch plan )
    = ok & ok ( lk_exl3_mv kit w xh yh 0 kp np batch plan )
    = ok & ok ( lk_exl3_had kit yh 0 np y yoff rows rows . w h kp 0 1 np batch plan )
    ^ ok
}

@ lk_set_gemm_min i n → v { = g_lk_gemm_min n }

// BF16 weights (Qwen4's hyper-connection mixers and indexer projections):
// kept as stored, half the bytes of their f32 expansion. A prefill chunk
// (CUDA): the SIMT GEMM, each row's 32-element "block" its 64 bytes
// (__lk_gemm_dq_bf16); a few positions: a warp a (row, position); the CPU
// backend: the half matvec. The kernels read W through LD, which decodes
// bf16 for a half binding made with `bf`. (Not the tensor-core GEMM, even
// where the device has one: it packs the weights as f16, whose range ends
// at 65504 — a finite bf16 weight past it would turn infinite. The SIMT
// form keeps them f32, slower than the MMAs but on tensors a small part of
// a chunk's work beside its quantised projections and experts; an MMA
// would need bf16 x too, coarser than f16.)
@ __lk_matvec_bf16 GpuKit kit b warp LkW w i woff GkBuf x i xoff GkBuf y i yoff i rows i cols i batch GkBuf sk i nsm inout ( Vec GkLaunch ) plan → b {
    : b gemm & & & & & warp >= g_lk_tc 1 >= batch g_lk_gemm_min >= rows 128 == % xoff 4 0 == % cols 32 0
    : ~ GkCall c ( gk_call_new )
    ? gemm { ( gk_call_bytes_in c `W` . w q ) } { ( gk_call_half_in c `W` . w h ) }
    ( gk_call_dev_in c `x` x ) ( gk_call_dev c `y` y )
    ( gk_call_i64 c `rows` rows ) ( gk_call_i64 c `cols` cols ) ( gk_call_i64 c `batch` batch )
    ( gk_call_i64 c `woff` ? gemm woff / woff 2 ) ( gk_call_i64 c `xoff` xoff ) ( gk_call_i64 c `yoff` yoff )
    ? gemm {
        ^ ( _lk_gemm_rec kit c `nl_sgemm_bf16` ( __lk_sgemm g_lk_gemm_n 64 32 ( string_data ( __lk_gemm_dq_bf16 ) ) ) y yoff rows cols batch 32 sk nsm plan )
    } {}
    // (a long row — the mixers' down-inject, 8192 wide and a few hundred
    // rows — a block of 256 a (row, position): a warp a row left too few
    // warps, each walking 256 steps of latency)
    ? & warp >= cols 2048 {
        ^ ( _lk_rec kit c `nl_mv_bf16_b` `SHARED_F(red, 8);
long long r = bid % rows;
long long b = bid / rows;
long long w0 = woff + r * cols;
long long x0 = xoff + b * cols;
float acc = 0.0f;
for (long long c = tid; c < cols; c += 256) { acc += LD(W, w0 + c) * LD(x, x0 + c); }
for (int off = 16; off > 0; off >>= 1) { acc += SHFL_DOWN(acc, off); }
if ((tid & 31) == 0) { ST(red, tid >> 5, acc); }
SYNC();
if (tid == 0) {
    float s = 0.0f;
    for (int k = 0; k < 8; k++) { s += LD(red, k); }
    ST(y, yoff + b * rows + r, s);
}` * rows batch 256 plan )
    } {}
    ? warp { ^ ( _lk_rec kit c `nl_mv_bf16_w` ( string_data ( __lk_mv_f32_w ) ) ( gk_grid * * rows batch 32 128 ) 128 plan ) } {}
    ^ ( _lk_rec kit c `nl_mv_bf16_h` ( __lk_mv_f16_h ) ( gk_grid * rows batch 64 ) 64 plan )
}

// The GEMM's tile of a BF16 row: elements 16·dhf … 16·dhf + 15 of the
// 32-element block at bp, 2 bytes each.
@ __lk_gemm_dq_bf16 → String {
    : ~ String o ( string_from `    long long qo = bp + 32 * dhf;
` )
    : ~ i e 0
    ~ < e 16 {
        ( string_push_str o `    float v` ) ( string_push_int o e ) ( string_push_str o ` = BF16(LD16(W, qo + ` ) ( string_push_int o * e 2 ) ( string_push_str o `));
` )
        = e + e 1
    }
    ^ o
}

// The matvec dispatch: `w.gt` is the ggml type of W. F when the type has
// no device kernel (the caller then falls back — correctness first).
// `warp` = the CUDA warp shapes; without it, the portable kernels.
@ lk_matvec GpuKit kit b warp LkW w i woff GkBuf x i xoff GkBuf y i yoff i rows i cols i batch inout ( Vec GkLaunch ) plan → b {
    ^ ( lk_matvec_sk kit warp w woff x xoff y yoff rows cols batch ( gk_buf_none GK_F32 ) 0 plan )
}

// lk_matvec with a scratch for a prefill GEMM's K splits: `sk` (f32, the
// int8 GEMM's parts — the same stream, never in use at once), on a device
// of `nsm` SMs (_lk_gemm_rec).
@ lk_matvec_sk GpuKit kit b warp LkW w i woff GkBuf x i xoff GkBuf y i yoff i rows i cols i batch GkBuf sk i nsm inout ( Vec GkLaunch ) plan → b {
    ( _lk_env )
    : i gt . w gt
    ? == gt LK_PBF { ^ & == woff 0 ( lk_matvec_pbf kit w x xoff y yoff rows cols batch sk nsm plan ) } {}
    ? >= gt LK_EXL3 { ^ ( __lk_exl3_matvec kit w woff x xoff y yoff rows cols batch plan ) } {}
    ? == gt 30 { ^ ( __lk_matvec_bf16 kit warp w woff x xoff y yoff rows cols batch sk nsm plan ) } {}
    // the skinny tensor-core matvecs only where the device has tensor
    // cores: before sm_80 their MMAs are shuffles (a prefill chunk's GEMM
    // has a SIMT form there: _lk_gemm_for)
    : b tc & warp ( gk_tensor_cores kit )
    : ~ i which -1
    ? == gt 0 { = which 0 } {}
    ? == gt 1 { = which 5 } {}
    ? == gt 2 { = which 1 } {}
    ? == gt 8 { = which 2 } {}
    ? == gt 12 { = which 3 } {}
    ? == gt 14 { = which 4 } {}
    ? == gt 6 { = which 6 } {}
    ? == gt 7 { = which 7 } {}
    ? == gt 13 { = which 8 } {}
    ? == gt 11 { = which 9 } {}
    ? == gt 20 { = which 10 } {}
    ? == gt 23 { = which 11 } {}
    ? == gt 10 { = which 12 } {}
    ? == gt 39 { = which 13 } {}
    ? < which 0 { ^ F } {}
    : ~ GkCall c ( gk_call_new )
    ? == which 0 { ( gk_call_dev_in c `W` . w f ) } ? == which 5 { ( gk_call_half_in c `W` . w h ) } { ( gk_call_bytes_in c `W` . w q ) }
    ( gk_call_dev_in c `x` x ) ( gk_call_dev c `y` y )
    ( gk_call_i64 c `rows` rows ) ( gk_call_i64 c `cols` cols ) ( gk_call_i64 c `batch` batch )
    ( gk_call_i64 c `woff` woff ) ( gk_call_i64 c `xoff` xoff ) ( gk_call_i64 c `yoff` yoff )
    // Batch >= 4 routing for f32 / Q8_0, from measurement at the llada2
    // shapes (RTX 4090):
    //   157184×2048: batch-reuse 4.4 ms vs warp-per-row 32 ms — a huge
    //     weight matrix busts L2, so re-reading it per position is the
    //     whole cost, and `rows` threads is already full occupancy.
    //   2048×2048 / 512×2048: warp-per-row wins — the weights FIT in L2.
    //   2048×512: cols/32 = 16 blocks < 32 lanes starves the warp
    //     kernels (110 us) — the plain scalar kernel wins (45 us).
    // The CPU backend always takes the batch-reuse kernel: the row stays
    // in cache across the batch.
    ? & >= batch 4 | == which 0 == which 2 {
        // (a q8_0 chunk the tensor-core GEMM takes goes there: at 512
        // positions a 17408-row FFN weight took 64 ms here, ~3 ms there;
        // the same test as that GEMM's, below)
        : b gemm_q8 & & & & & & == which 2 warp >= g_lk_tc 1 >= batch g_lk_gemm_min >= rows 128 == % xoff 4 0 == % cols 32 0
        // (up to 8 positions the batched warp forms read a row once for
        // all of them: a speculative step's 4-position output projection,
        // 248320 × 5120, took 3.2 ms here and ~1.6 there)
        : b use_b & ! gemm_q8 | ! warp & >= rows 16384 > batch 8
        : b use_sp & warp < cols 1024
        ? use_b {
            ? == which 0 {
                ? warp { ^ ( _lk_rec kit c `nl_mv_f32_b` ( __lk_mv_f32_b ) ( gk_grid rows 64 ) 64 plan ) } {}
                ^ ( _lk_rec kit c `nl_mv_f32_bh` ( __lk_mv_f32_bh ) ( gk_grid rows 64 ) 64 plan )
            } {}
            ? warp { ^ ( _lk_rec kit c `nl_mv_q8_0_b` ( string_data ( __lk_mv_q8_0_b ) ) ( gk_grid rows 64 ) 64 plan ) } {}
            ^ ( _lk_rec kit c `nl_mv_q8_0_bh` ( string_data ( __lk_mv_q8_0_bh ) ) ( gk_grid rows 64 ) 64 plan )
        } {}
        ? use_sp {
            ? == which 0 { ^ ( _lk_rec kit c `nl_mv` ( __lk_mv_body ) ( gk_grid * rows batch 64 ) 64 plan ) } {}
            ^ ( _lk_rec kit c `nl_mv_q8_0` ( string_data ( __lk_mv_q8_0 ) ) ( gk_grid * rows batch 64 ) 64 plan )
        } {}
    } {}
    // a prefill chunk: the tensor-core GEMM (CUDA)
    // (from 128 rows: below one tile, a few blocks on a long K run alone —
    // qwen35's 48-row beta / alpha took 136 µs a chunk as one block)
    ? & & & & & & warp >= g_lk_tc 1 >= batch g_lk_gemm_min >= rows 128 == % xoff 4 0 == % cols 32 0 | | | | == which 13 == which 10 == which 2 == which 9 & == % cols 256 0 | | | == which 3 == which 8 == which 4 == which 11 {
        ? == which 13 { ^ ( _lk_gemm_rec kit c `nl_gemm_mxfp4` ( _lk_gemm_for kit 17 32 ( string_data ( __lk_gemm_dq_mx4 ) ) ) y yoff rows cols batch 32 sk nsm plan ) } {}
        : i ggrid * / + rows 127 128 / + batch - g_lk_gemm_n 1 g_lk_gemm_n
        ? == which 10 { ^ ( _lk_gemm_rec kit c `nl_gemm_iq4_nl` ( _lk_gemm_for kit 18 32 ( string_data ( __lk_gemm_dq_iq4nl ) ) ) y yoff rows cols batch 32 sk nsm plan ) } {}
        ? == which 2 { ^ ( _lk_gemm_rec kit c `nl_gemm_q8_0` ( _lk_gemm_for kit 34 32 ( string_data ( __lk_gemm_dq_q8 ) ) ) y yoff rows cols batch 32 sk nsm plan ) } {}
        ? == which 9 { ^ ( _lk_gemm_rec kit c `nl_gemm_q3_k` ( _lk_gemm_for kit 110 256 ( string_data ( __lk_gemm_dq_q3k ) ) ) y yoff rows cols batch 256 sk nsm plan ) } {}
        ? == which 3 { ^ ( _lk_gemm_rec kit c `nl_gemm_q4_k` ( _lk_gemm_for kit 144 256 ( string_data ( __lk_gemm_dq_qk F ) ) ) y yoff rows cols batch 256 sk nsm plan ) } {}
        ? == which 8 { ^ ( _lk_gemm_rec kit c `nl_gemm_q5_k` ( _lk_gemm_for kit 176 256 ( string_data ( __lk_gemm_dq_qk T ) ) ) y yoff rows cols batch 256 sk nsm plan ) } {}
        ? == which 4 { ^ ( _lk_gemm_rec kit c `nl_gemm_q6_k` ( _lk_gemm_for kit 210 256 ( string_data ( __lk_gemm_dq_q6k ) ) ) y yoff rows cols batch 256 sk nsm plan ) } {}
        ^ ( _lk_gemm_rec kit c `nl_gemm_iq4_xs` ( _lk_gemm_for kit 136 256 ( string_data ( __lk_gemm_dq_iq4xs ) ) ) y yoff rows cols batch 256 sk nsm plan )
    } {}
    // 5..8 positions: the skinny tensor-core matvecs (CUDA) — flat in the
    // batch (45 ms a 27B step at 5..8), where the batched word-wide forms
    // below grow 5 ms a position (39 ms at 4)
    ? & & & & & & tc >= g_lk_tc 1 > batch 4 <= batch 8 == % xoff 4 0 == % cols 32 0 | | == which 2 == which 10 & == % cols 256 0 | | | == which 3 == which 8 == which 4 == which 11 {
        : i tg * / + rows 15 16 / + batch 7 8
        ? == which 3 { ^ ( _lk_rec kit c `nl_tc_q4_k` ( string_data ( __lk_tcmv 256 144 ( string_data ( __lk_tcw_qk F ) ) ) ) tg 256 plan ) } {}
        ? == which 8 { ^ ( _lk_rec kit c `nl_tc_q5_k` ( string_data ( __lk_tcmv 256 176 ( string_data ( __lk_tcw_qk T ) ) ) ) tg 256 plan ) } {}
        ? == which 4 { ^ ( _lk_rec kit c `nl_tc_q6_k` ( string_data ( __lk_tcmv 256 210 ( __lk_tcw_q6k ) ) ) tg 256 plan ) } {}
        ? == which 11 { ^ ( _lk_rec kit c `nl_tc_iq4_xs` ( string_data ( __lk_tcmv 256 136 ( string_data ( __lk_tcw_iq4xs ) ) ) ) tg 256 plan ) } {}
        ? == which 10 { ^ ( _lk_rec kit c `nl_tc_iq4_nl` ( string_data ( __lk_tcmv 32 18 ( string_data ( __lk_tcw_iq4nl ) ) ) ) tg 256 plan ) } {}
        ^ ( _lk_rec kit c `nl_tc_q8_0` ( string_data ( __lk_tcmv 32 34 ( __lk_tcw_q8 ) ) ) tg 256 plan )
    } {}
    // several positions: the batched word-wide forms (CUDA), up to 8
    // positions a warp
    ? & & & & warp | > batch 1 == which 9 == % xoff 4 0 == % cols 256 0 | | | | | | == which 9 == which 3 == which 8 == which 4 == which 11 == which 10 & == which 2 >= rows 2048 {
        : i nbt ? > batch 8 8 batch
        : i ngr / + batch - nbt 1 nbt
        : i btr ( _lk_bt_r nbt )
        : i wgb * / + rows - btr 1 btr ngr
        : String bn ( string_from ? == which 9 `nl_bt4_q3_k_` ? == which 3 `nl_bt4_q4_k_` ? == which 8 `nl_bt4_q5_k_` ? == which 4 `nl_bt4_q6_k_` ? == which 10 `nl_bt4_iq4_nl_` ? == which 2 `nl_bt4_q8_0_` `nl_bt4_iq4_xs_` )
        ( string_push_int bn nbt )
        ( string_push_str bn `r` ) ( string_push_int bn btr )
        ? == which 10 { ^ ( _lk_rec kit c ( string_data bn ) ( string_data ( __lk_bt_iq4nl nbt ) ) wgb 128 plan ) } {}
        ? == which 9 { ^ ( _lk_rec kit c ( string_data bn ) ( string_data ( __lk_bt_q3k nbt ) ) wgb 128 plan ) } {}
        ? == which 2 { ^ ( _lk_rec kit c ( string_data bn ) ( string_data ( __lk_bt_q8 nbt ) ) wgb 128 plan ) } {}
        ? == which 3 { ^ ( _lk_rec kit c ( string_data bn ) ( string_data ( __lk_bt_qk F nbt ) ) wgb 128 plan ) } {}
        ? == which 8 { ^ ( _lk_rec kit c ( string_data bn ) ( string_data ( __lk_bt_qk T nbt ) ) wgb 128 plan ) } {}
        ? == which 4 { ^ ( _lk_rec kit c ( string_data bn ) ( string_data ( __lk_bt_q6k nbt ) ) wgb 128 plan ) } {}
        ^ ( _lk_rec kit c ( string_data bn ) ( string_data ( __lk_bt_iq4xs nbt ) ) wgb 128 plan )
    } {}
    // q8_0, at most 64 rows over many positions: a warp a position (CUDA)
    ? & & & & & warp == which 2 <= rows 64 >= batch 16 == % xoff 4 0 == % cols 4 0 {
        ^ ( _lk_rec kit c `nl_mv_q8_0_sr` ( string_data ( __lk_mv_q8_0_sr ) ) / + * / + batch 3 4 / + rows 7 8 7 8 256 plan )
    } {}
    // q8_0, a few rows: a block a row (CUDA)
    ? & & & warp == which 2 < rows 2048 == % xoff 4 0 {
        ^ ( _lk_rec kit c `nl_mv_q8_0_bk` ( __lk_mv_q8_0_bk ) * rows batch 256 plan )
    } {}
    // warp-per-row variants (CUDA): every type but f16
    ? & warp != which 5 {
        // 128 threads = 4 warps per block, one row each
        : i wg ( gk_grid * * rows batch 32 128 )
        ? & & & == which 0 >= batch 8 >= rows 4 == % cols 32 0 { ^ ( _lk_rec kit c `nl_mv_f32_wt` ( string_data ( __lk_mv_f32_wt ) ) ( gk_grid * 32 * / + rows 3 4 / + batch 7 8 256 ) 256 plan ) } {}
        ? == which 0 { ^ ( _lk_rec kit c `nl_mv_f32_w` ( string_data ( __lk_mv_f32_w ) ) wg 128 plan ) } {}
        ? == which 1 { ^ ( _lk_rec kit c `nl_mv_q4_0_w` ( string_data ( __lk_mv_q4_0_w ) ) wg 128 plan ) } {}
        ? == which 2 { ^ ( _lk_rec kit c `nl_mv_q8_0_w` ( string_data ( __lk_mv_q8_0_w ) ) wg 128 plan ) } {}
        : b al == % xoff 4 0
        // one position: four warps a row (a block each); more: a warp a
        // (row, position)
        : b w4 == batch 1
        : i wgr ? w4 rows wg
        : i wbs ? w4 128 128
        ? & al == which 3 { ^ ( _lk_rec kit c ? w4 `nl_mv_q4_k_w4` `nl_mv_q4_k_w3` ( string_data ( __lk_mv_qk_w2 F w4 ) ) wgr wbs plan ) } {}
        ? & al == which 4 { ^ ( _lk_rec kit c ? w4 `nl_mv_q6_k_w4` `nl_mv_q6_k_w3` ( string_data ( __lk_mv_q6_k_w2 w4 ) ) wgr wbs plan ) } {}
        ? == which 3 { ^ ( _lk_rec kit c `nl_mv_q4_k_w` ( string_data ( __lk_mv_qk_warp F ) ) wg 128 plan ) } {}
        ? == which 4 { ^ ( _lk_rec kit c `nl_mv_q6_k_w` ( string_data ( __lk_mv_q6_k_w ) ) wg 128 plan ) } {}
        ? == which 6 { ^ ( _lk_rec kit c `nl_mv_q5_0_w` ( string_data ( __lk_mv_q5_w F ) ) wg 128 plan ) } {}
        ? == which 7 { ^ ( _lk_rec kit c `nl_mv_q5_1_w` ( string_data ( __lk_mv_q5_w T ) ) wg 128 plan ) } {}
        ? == which 9 { ^ ( _lk_rec kit c `nl_mv_q3_k_w` ( string_data ( __lk_mv_q3_k_w ) ) wg 128 plan ) } {}
        ? == which 12 { ^ ( _lk_rec kit c `nl_mv_q2_k_w` ( string_data ( __lk_mv_q2_k_w ) ) wg 128 plan ) } {}
        ? == which 13 { ^ ( _lk_rec kit c `nl_mv_mxfp4_w` ( string_data ( __lk_mv_mx4_w ) ) wg 128 plan ) } {}
        ? & al == which 10 { ^ ( _lk_rec kit c ? w4 `nl_mv_iq4_nl_w4` `nl_mv_iq4_nl_w2` ( string_data ( __lk_mv_iq4_nl_w2 w4 ) ) wgr wbs plan ) } {}
        ? == which 10 { ^ ( _lk_rec kit c `nl_mv_iq4_nl_w` ( string_data ( __lk_mv_iq4_nl_w ) ) wg 128 plan ) } {}
        ? & al == which 11 { ^ ( _lk_rec kit c ? w4 `nl_mv_iq4_xs_w4` `nl_mv_iq4_xs_w3` ( string_data ( __lk_mv_iq4_xs_w2 w4 ) ) wgr wbs plan ) } {}
        ? == which 11 { ^ ( _lk_rec kit c `nl_mv_iq4_xs_w` ( string_data ( __lk_mv_iq4_xs_w ) ) wg 128 plan ) } {}
        ? al { ^ ( _lk_rec kit c ? w4 `nl_mv_q5_k_w4` `nl_mv_q5_k_w3` ( string_data ( __lk_mv_qk_w2 T w4 ) ) wgr wbs plan ) } {}
        ^ ( _lk_rec kit c `nl_mv_q5_k_w` ( string_data ( __lk_mv_qk_warp T ) ) wg 128 plan )
    } {}
    ? == which 0 { ^ ( _lk_rec kit c `nl_mv_h` ( __lk_mv_h ) ( gk_grid * rows batch 64 ) 64 plan ) } {}
    : i grid ( gk_grid * rows batch 64 )
    ? == which 1 { ^ ( _lk_rec kit c `nl_mv_q4_0_h` ( string_data ( __lk_mv_q4_0_h ) ) grid 64 plan ) } {}
    // (here only the CPU backend — a GPU took a warp kernel above — but f16)
    ? == which 5 {
        ? warp { ^ ( _lk_rec kit c `nl_mv_f16` ( __lk_mv_f16_body ) grid 64 plan ) } {}
        ^ ( _lk_rec kit c `nl_mv_f16_h` ( __lk_mv_f16_h ) grid 64 plan )
    } {}
    ? == which 2 { ^ ( _lk_rec kit c `nl_mv_q8_0_h` ( string_data ( __lk_mv_q8_0_h ) ) grid 64 plan ) } {}
    ? == which 13 { ^ ( _lk_rec kit c `nl_mv_mxfp4` ( string_data ( __lk_mv_mx4 ) ) grid 64 plan ) } {}
    ? == which 3 { ^ ( _lk_rec kit c `nl_mv_q4_k_h` ( __lk_mv_q4_k_h ) grid 64 plan ) } {}
    ? == which 4 { ^ ( _lk_rec kit c `nl_mv_q6_k_h` ( __lk_mv_q6_k_h ) grid 64 plan ) } {}
    ? == which 6 { ^ ( _lk_rec kit c `nl_mv_q5_0_h` ( __lk_mv_q5_0_h ) grid 64 plan ) } {}
    ? == which 7 { ^ ( _lk_rec kit c `nl_mv_q5_1_h` ( __lk_mv_q5_1_h ) grid 64 plan ) } {}
    ? == which 9 { ^ ( _lk_rec kit c `nl_mv_q3_k` ( string_data ( __lk_mv_blk_scalar 256 110 ( __lk_q3_k_blk ) ) ) grid 64 plan ) } {}
    ? == which 10 { ^ ( _lk_rec kit c `nl_mv_iq4_nl` ( string_data ( __lk_mv_blk_scalar 32 18 ( __lk_iq4_nl_blk ) ) ) grid 64 plan ) } {}
    ? == which 11 { ^ ( _lk_rec kit c `nl_mv_iq4_xs` ( string_data ( __lk_mv_blk_scalar 256 136 ( __lk_iq4_xs_blk ) ) ) grid 64 plan ) } {}
    ? == which 12 { ^ ( _lk_rec kit c `nl_mv_q2_k_h` ( string_data ( __lk_mv_blk_pre `LOCAL_F(pr, 256);
` 256 84 ( string_from ( __lk_q2_k_blk_h ) ) ) ) grid 64 plan ) } {}
    ^ ( _lk_rec kit c `nl_mv_q5_k_h` ( __lk_mv_q5_k_h ) grid 64 plan )
}

// ── the CPU backend's matvecs ───────────────────────────────────────
//
// The host runs a kernel's threads one after another, adds one float a
// cycle on one port and converts integers on the same one, so the forms a
// GPU wants leave it waiting on its adder. These keep every sum in the
// order the GPU forms add in (the same bits), but compute the products —
// dequantised value times x — in loops the host compiler vectorises (no
// sum in them), through windows checked once a block, and run the sums of
// independent blocks side by side where the format sums a block on its
// own (q5_0 / q5_1 / the K-quants).

// f32 weights.
@ __lk_mv_h → s {
    ^ `LOCAL_F(pr, 64);
if (gid < rows * batch) {
    long long b = gid / rows;
    long long r = gid % rows;
    long long w0 = woff + r * cols;
    long long x0 = xoff + b * cols;
    float acc = 0.0f;
    long long c = 0;
    for (; c + 64 <= cols; c += 64) {
        WIN(wc, W, w0 + c, 64);
        WIN(xc, x, x0 + c, 64);
        if (LEN(wc) == 64 && LEN(xc) == 64) {
            for (int j = 0; j < 64; j++) { ST(pr, j, LD(wc, j) * LD(xc, j)); }
        }
        for (int j = 0; j < 64; j++) { acc += LD(pr, j); }
    }
    for (; c < cols; c++) { acc += LD(W, w0 + c) * LD(x, x0 + c); }
    ST(y, yoff + b * rows + r, acc);
}`
}

// f16 weights: the host converts a half with branches (no vector form), so
// splitting the products from the sum only adds work — one loop, its
// checks folded by the windows.
@ __lk_mv_f16_h → s {
    ^ `if (gid < rows * batch) {
    long long b = gid / rows;
    long long r = gid % rows;
    long long w0 = woff + r * cols;
    long long x0 = xoff + b * cols;
    WIN(wr, W, w0, cols);
    WIN(xr, x, x0, cols);
    float acc = 0.0f;
    for (int c = 0; c < LEN(wr) && c < LEN(xr); c++) { acc += LD(wr, c) * LD(xr, c); }
    ST(y, yoff + b * rows + r, acc);
}`
}

// Q4_0's CPU block body (pr: 32 floats).
@ __lk_q4_0_blk_h → s {
    ^ `        long long bp = w0 + blk * 18;
        float d = F16(LD16(W, bp));
        WIN(qw, W, bp + 2, 16);
        WIN(xw, x, x0 + blk * 32, 32);
        if (LEN(qw) == 16 && LEN(xw) == 32) {
            for (int j = 0; j < 16; j++) {
                int q = (int)LD(qw, j);
                ST(pr, 2 * j, d * (float)((q & 15) - 8) * LD(xw, j));
                ST(pr, 2 * j + 1, d * (float)((q >> 4) - 8) * LD(xw, j + 16));
            }
        }
        for (int k = 0; k < 32; k++) { acc += LD(pr, k); }`
}

@ __lk_mv_q4_0_h → String { ^ ( __lk_mv_blk_pre `LOCAL_F(pr, 32);
` 32 18 ( string_from ( __lk_q4_0_blk_h ) ) ) }

@ __lk_mv_q5_0_h → s {
    ^ `LOCAL_F(pr, 128);
if (gid < rows * batch) {
    long long b = gid / rows;
    long long r = gid % rows;
    long long x0 = xoff + b * cols;
    long long nb = cols / 32;
    long long w0 = woff + r * nb * 22;
    float acc = 0.0f;
    long long blk = 0;
    for (; blk + 4 <= nb; blk += 4) {
        long long bp0 = w0 + (blk + 0) * 22;
        float d0 = F16(LD16(W, bp0));
        unsigned int qh0 = LD16(W, bp0 + 2) | (LD16(W, bp0 + 4) << 16);
        WIN(qw0, W, bp0 + 6, 16);
        WIN(xw0, x, x0 + (blk + 0) * 32, 32);
        long long bp1 = w0 + (blk + 1) * 22;
        float d1 = F16(LD16(W, bp1));
        unsigned int qh1 = LD16(W, bp1 + 2) | (LD16(W, bp1 + 4) << 16);
        WIN(qw1, W, bp1 + 6, 16);
        WIN(xw1, x, x0 + (blk + 1) * 32, 32);
        long long bp2 = w0 + (blk + 2) * 22;
        float d2 = F16(LD16(W, bp2));
        unsigned int qh2 = LD16(W, bp2 + 2) | (LD16(W, bp2 + 4) << 16);
        WIN(qw2, W, bp2 + 6, 16);
        WIN(xw2, x, x0 + (blk + 2) * 32, 32);
        long long bp3 = w0 + (blk + 3) * 22;
        float d3 = F16(LD16(W, bp3));
        unsigned int qh3 = LD16(W, bp3 + 2) | (LD16(W, bp3 + 4) << 16);
        WIN(qw3, W, bp3 + 6, 16);
        WIN(xw3, x, x0 + (blk + 3) * 32, 32);
        if (LEN(qw0) == 16 && LEN(xw0) == 32 && LEN(qw1) == 16 && LEN(xw1) == 32 && LEN(qw2) == 16 && LEN(xw2) == 32 && LEN(qw3) == 16 && LEN(xw3) == 32) {
            for (int j = 0; j < 16; j++) {
                int q = (int)LD(qw0, j);
                int h0 = (int)((qh0 >> j) & 1u) << 4;
                int h1 = (int)((qh0 >> (j + 16)) & 1u) << 4;
                ST(pr, 0 + 2 * j, (float)(((q & 15) | h0) - 16) * LD(xw0, j));
                ST(pr, 0 + 2 * j + 1, (float)(((q >> 4) | h1) - 16) * LD(xw0, j + 16));
            }
            for (int j = 0; j < 16; j++) {
                int q = (int)LD(qw1, j);
                int h0 = (int)((qh1 >> j) & 1u) << 4;
                int h1 = (int)((qh1 >> (j + 16)) & 1u) << 4;
                ST(pr, 32 + 2 * j, (float)(((q & 15) | h0) - 16) * LD(xw1, j));
                ST(pr, 32 + 2 * j + 1, (float)(((q >> 4) | h1) - 16) * LD(xw1, j + 16));
            }
            for (int j = 0; j < 16; j++) {
                int q = (int)LD(qw2, j);
                int h0 = (int)((qh2 >> j) & 1u) << 4;
                int h1 = (int)((qh2 >> (j + 16)) & 1u) << 4;
                ST(pr, 64 + 2 * j, (float)(((q & 15) | h0) - 16) * LD(xw2, j));
                ST(pr, 64 + 2 * j + 1, (float)(((q >> 4) | h1) - 16) * LD(xw2, j + 16));
            }
            for (int j = 0; j < 16; j++) {
                int q = (int)LD(qw3, j);
                int h0 = (int)((qh3 >> j) & 1u) << 4;
                int h1 = (int)((qh3 >> (j + 16)) & 1u) << 4;
                ST(pr, 96 + 2 * j, (float)(((q & 15) | h0) - 16) * LD(xw3, j));
                ST(pr, 96 + 2 * j + 1, (float)(((q >> 4) | h1) - 16) * LD(xw3, j + 16));
            }
        }
        float s0 = 0.0f;
        float s1 = 0.0f;
        float s2 = 0.0f;
        float s3 = 0.0f;
        for (int k = 0; k < 32; k++) {
            s0 += LD(pr, 0 + k);
            s1 += LD(pr, 32 + k);
            s2 += LD(pr, 64 + k);
            s3 += LD(pr, 96 + k);
        }
        acc += d0 * s0;
        acc += d1 * s1;
        acc += d2 * s2;
        acc += d3 * s3;
    }
    for (; blk < nb; blk++) {
        long long bp0 = w0 + (blk + 0) * 22;
        float d0 = F16(LD16(W, bp0));
        unsigned int qh0 = LD16(W, bp0 + 2) | (LD16(W, bp0 + 4) << 16);
        WIN(qt0, W, bp0 + 6, 16);
        WIN(xt0, x, x0 + (blk + 0) * 32, 32);
        if (LEN(qt0) == 16 && LEN(xt0) == 32) {
            for (int j = 0; j < 16; j++) {
                int q = (int)LD(qt0, j);
                int h0 = (int)((qh0 >> j) & 1u) << 4;
                int h1 = (int)((qh0 >> (j + 16)) & 1u) << 4;
                ST(pr, 0 + 2 * j, (float)(((q & 15) | h0) - 16) * LD(xt0, j));
                ST(pr, 0 + 2 * j + 1, (float)(((q >> 4) | h1) - 16) * LD(xt0, j + 16));
            }
        }
        float s0 = 0.0f;
        for (int k = 0; k < 32; k++) {
            s0 += LD(pr, 0 + k);
        }
        acc += d0 * s0;
    }
    ST(y, yoff + b * rows + r, acc);
}`
}

@ __lk_mv_q5_1_h → s {
    ^ `LOCAL_F(pr, 128);
LOCAL_F(px, 64);
if (gid < rows * batch) {
    long long b = gid / rows;
    long long r = gid % rows;
    long long x0 = xoff + b * cols;
    long long nb = cols / 32;
    long long w0 = woff + r * nb * 24;
    float acc = 0.0f;
    long long blk = 0;
    for (; blk + 4 <= nb; blk += 4) {
        long long bp0 = w0 + (blk + 0) * 24;
        float d0 = F16(LD16(W, bp0));
        float m0 = F16(LD16(W, bp0 + 2));
        unsigned int qh0 = LD16(W, bp0 + 4) | (LD16(W, bp0 + 6) << 16);
        WIN(qw0, W, bp0 + 8, 16);
        WIN(xw0, x, x0 + (blk + 0) * 32, 32);
        long long bp1 = w0 + (blk + 1) * 24;
        float d1 = F16(LD16(W, bp1));
        float m1 = F16(LD16(W, bp1 + 2));
        unsigned int qh1 = LD16(W, bp1 + 4) | (LD16(W, bp1 + 6) << 16);
        WIN(qw1, W, bp1 + 8, 16);
        WIN(xw1, x, x0 + (blk + 1) * 32, 32);
        long long bp2 = w0 + (blk + 2) * 24;
        float d2 = F16(LD16(W, bp2));
        float m2 = F16(LD16(W, bp2 + 2));
        unsigned int qh2 = LD16(W, bp2 + 4) | (LD16(W, bp2 + 6) << 16);
        WIN(qw2, W, bp2 + 8, 16);
        WIN(xw2, x, x0 + (blk + 2) * 32, 32);
        long long bp3 = w0 + (blk + 3) * 24;
        float d3 = F16(LD16(W, bp3));
        float m3 = F16(LD16(W, bp3 + 2));
        unsigned int qh3 = LD16(W, bp3 + 4) | (LD16(W, bp3 + 6) << 16);
        WIN(qw3, W, bp3 + 8, 16);
        WIN(xw3, x, x0 + (blk + 3) * 32, 32);
        if (LEN(qw0) == 16 && LEN(xw0) == 32 && LEN(qw1) == 16 && LEN(xw1) == 32 && LEN(qw2) == 16 && LEN(xw2) == 32 && LEN(qw3) == 16 && LEN(xw3) == 32) {
            for (int j = 0; j < 16; j++) {
                int q = (int)LD(qw0, j);
                int h0 = (int)((qh0 >> j) & 1u) << 4;
                int h1 = (int)((qh0 >> (j + 16)) & 1u) << 4;
                ST(pr, 0 + 2 * j, (float)((q & 15) | h0) * LD(xw0, j));
                ST(pr, 0 + 2 * j + 1, (float)((q >> 4) | h1) * LD(xw0, j + 16));
                ST(px, 0 + j, LD(xw0, j) + LD(xw0, j + 16));
            }
            for (int j = 0; j < 16; j++) {
                int q = (int)LD(qw1, j);
                int h0 = (int)((qh1 >> j) & 1u) << 4;
                int h1 = (int)((qh1 >> (j + 16)) & 1u) << 4;
                ST(pr, 32 + 2 * j, (float)((q & 15) | h0) * LD(xw1, j));
                ST(pr, 32 + 2 * j + 1, (float)((q >> 4) | h1) * LD(xw1, j + 16));
                ST(px, 16 + j, LD(xw1, j) + LD(xw1, j + 16));
            }
            for (int j = 0; j < 16; j++) {
                int q = (int)LD(qw2, j);
                int h0 = (int)((qh2 >> j) & 1u) << 4;
                int h1 = (int)((qh2 >> (j + 16)) & 1u) << 4;
                ST(pr, 64 + 2 * j, (float)((q & 15) | h0) * LD(xw2, j));
                ST(pr, 64 + 2 * j + 1, (float)((q >> 4) | h1) * LD(xw2, j + 16));
                ST(px, 32 + j, LD(xw2, j) + LD(xw2, j + 16));
            }
            for (int j = 0; j < 16; j++) {
                int q = (int)LD(qw3, j);
                int h0 = (int)((qh3 >> j) & 1u) << 4;
                int h1 = (int)((qh3 >> (j + 16)) & 1u) << 4;
                ST(pr, 96 + 2 * j, (float)((q & 15) | h0) * LD(xw3, j));
                ST(pr, 96 + 2 * j + 1, (float)((q >> 4) | h1) * LD(xw3, j + 16));
                ST(px, 48 + j, LD(xw3, j) + LD(xw3, j + 16));
            }
        }
        float s0 = 0.0f;
        float ms0 = 0.0f;
        float s1 = 0.0f;
        float ms1 = 0.0f;
        float s2 = 0.0f;
        float ms2 = 0.0f;
        float s3 = 0.0f;
        float ms3 = 0.0f;
        for (int k = 0; k < 32; k++) {
            s0 += LD(pr, 0 + k);
            s1 += LD(pr, 32 + k);
            s2 += LD(pr, 64 + k);
            s3 += LD(pr, 96 + k);
        }
        for (int j = 0; j < 16; j++) {
            ms0 += LD(px, 0 + j);
            ms1 += LD(px, 16 + j);
            ms2 += LD(px, 32 + j);
            ms3 += LD(px, 48 + j);
        }
        acc += d0 * s0 + m0 * ms0;
        acc += d1 * s1 + m1 * ms1;
        acc += d2 * s2 + m2 * ms2;
        acc += d3 * s3 + m3 * ms3;
    }
    for (; blk < nb; blk++) {
        long long bp0 = w0 + (blk + 0) * 24;
        float d0 = F16(LD16(W, bp0));
        float m0 = F16(LD16(W, bp0 + 2));
        unsigned int qh0 = LD16(W, bp0 + 4) | (LD16(W, bp0 + 6) << 16);
        WIN(qt0, W, bp0 + 8, 16);
        WIN(xt0, x, x0 + (blk + 0) * 32, 32);
        if (LEN(qt0) == 16 && LEN(xt0) == 32) {
            for (int j = 0; j < 16; j++) {
                int q = (int)LD(qt0, j);
                int h0 = (int)((qh0 >> j) & 1u) << 4;
                int h1 = (int)((qh0 >> (j + 16)) & 1u) << 4;
                ST(pr, 0 + 2 * j, (float)((q & 15) | h0) * LD(xt0, j));
                ST(pr, 0 + 2 * j + 1, (float)((q >> 4) | h1) * LD(xt0, j + 16));
                ST(px, 0 + j, LD(xt0, j) + LD(xt0, j + 16));
            }
        }
        float s0 = 0.0f;
        float ms0 = 0.0f;
        for (int k = 0; k < 32; k++) {
            s0 += LD(pr, 0 + k);
        }
        for (int j = 0; j < 16; j++) {
            ms0 += LD(px, 0 + j);
        }
        acc += d0 * s0 + m0 * ms0;
    }
    ST(y, yoff + b * rows + r, acc);
}`
}

@ __lk_mv_q4_k_h → s {
    ^ `LOCAL_F(pr, 256);
if (gid < rows * batch) {
    long long b = gid / rows;
    long long r = gid % rows;
    long long x0 = xoff + b * cols;
    long long nb = cols / 256;
    long long w0 = woff + r * nb * 144;
    float acc = 0.0f;
    for (long long blk = 0; blk < nb; blk++) {
        long long bp = w0 + blk * 144;
        float d = F16(LD16(W, bp));
        float dmin = F16(LD16(W, bp + 2));
        WIN(kb, W, bp, 144);
        WIN(xw, x, x0 + blk * 256, 256);
        if (LEN(kb) == 144 && LEN(xw) == 256) {
            int sV0 = (int)LD(kb, 4) & 63;
            int mV0 = (int)LD(kb, 8) & 63;
            int sV1 = (int)LD(kb, 5) & 63;
            int mV1 = (int)LD(kb, 9) & 63;
            int sV2 = (int)LD(kb, 6) & 63;
            int mV2 = (int)LD(kb, 10) & 63;
            int sV3 = (int)LD(kb, 7) & 63;
            int mV3 = (int)LD(kb, 11) & 63;
            int sV4 = ((int)LD(kb, 12) & 15) | (((int)LD(kb, 4) >> 6) << 4);
            int mV4 = ((int)LD(kb, 12) >> 4) | (((int)LD(kb, 8) >> 6) << 4);
            int sV5 = ((int)LD(kb, 13) & 15) | (((int)LD(kb, 5) >> 6) << 4);
            int mV5 = ((int)LD(kb, 13) >> 4) | (((int)LD(kb, 9) >> 6) << 4);
            int sV6 = ((int)LD(kb, 14) & 15) | (((int)LD(kb, 6) >> 6) << 4);
            int mV6 = ((int)LD(kb, 14) >> 4) | (((int)LD(kb, 10) >> 6) << 4);
            int sV7 = ((int)LD(kb, 15) & 15) | (((int)LD(kb, 7) >> 6) << 4);
            int mV7 = ((int)LD(kb, 15) >> 4) | (((int)LD(kb, 11) >> 6) << 4);
            for (int l = 0; l < 32; l++) {
                int q = (int)LD(kb, 16 + l);
                ST(pr, 0 + l, (float)(q & 15) * LD(xw, 0 + l));
            }
            for (int l = 0; l < 32; l++) {
                int q = (int)LD(kb, 16 + l);
                ST(pr, 32 + l, (float)(q >> 4) * LD(xw, 32 + l));
            }
            for (int l = 0; l < 32; l++) {
                int q = (int)LD(kb, 48 + l);
                ST(pr, 64 + l, (float)(q & 15) * LD(xw, 64 + l));
            }
            for (int l = 0; l < 32; l++) {
                int q = (int)LD(kb, 48 + l);
                ST(pr, 96 + l, (float)(q >> 4) * LD(xw, 96 + l));
            }
            for (int l = 0; l < 32; l++) {
                int q = (int)LD(kb, 80 + l);
                ST(pr, 128 + l, (float)(q & 15) * LD(xw, 128 + l));
            }
            for (int l = 0; l < 32; l++) {
                int q = (int)LD(kb, 80 + l);
                ST(pr, 160 + l, (float)(q >> 4) * LD(xw, 160 + l));
            }
            for (int l = 0; l < 32; l++) {
                int q = (int)LD(kb, 112 + l);
                ST(pr, 192 + l, (float)(q & 15) * LD(xw, 192 + l));
            }
            for (int l = 0; l < 32; l++) {
                int q = (int)LD(kb, 112 + l);
                ST(pr, 224 + l, (float)(q >> 4) * LD(xw, 224 + l));
            }
            float s0 = 0.0f;
            float m0 = 0.0f;
            float s1 = 0.0f;
            float m1 = 0.0f;
            float s2 = 0.0f;
            float m2 = 0.0f;
            float s3 = 0.0f;
            float m3 = 0.0f;
            float s4 = 0.0f;
            float m4 = 0.0f;
            float s5 = 0.0f;
            float m5 = 0.0f;
            float s6 = 0.0f;
            float m6 = 0.0f;
            float s7 = 0.0f;
            float m7 = 0.0f;
            for (int l = 0; l < 32; l++) {
                s0 += LD(pr, 0 + l);
                m0 += LD(xw, 0 + l);
                s1 += LD(pr, 32 + l);
                m1 += LD(xw, 32 + l);
                s2 += LD(pr, 64 + l);
                m2 += LD(xw, 64 + l);
                s3 += LD(pr, 96 + l);
                m3 += LD(xw, 96 + l);
                s4 += LD(pr, 128 + l);
                m4 += LD(xw, 128 + l);
                s5 += LD(pr, 160 + l);
                m5 += LD(xw, 160 + l);
                s6 += LD(pr, 192 + l);
                m6 += LD(xw, 192 + l);
                s7 += LD(pr, 224 + l);
                m7 += LD(xw, 224 + l);
            }
            acc += (d * sV0) * s0 - (dmin * mV0) * m0;
            acc += (d * sV1) * s1 - (dmin * mV1) * m1;
            acc += (d * sV2) * s2 - (dmin * mV2) * m2;
            acc += (d * sV3) * s3 - (dmin * mV3) * m3;
            acc += (d * sV4) * s4 - (dmin * mV4) * m4;
            acc += (d * sV5) * s5 - (dmin * mV5) * m5;
            acc += (d * sV6) * s6 - (dmin * mV6) * m6;
            acc += (d * sV7) * s7 - (dmin * mV7) * m7;
        }
    }
    ST(y, yoff + b * rows + r, acc);
}`
}

@ __lk_mv_q5_k_h → s {
    ^ `LOCAL_F(pr, 256);
if (gid < rows * batch) {
    long long b = gid / rows;
    long long r = gid % rows;
    long long x0 = xoff + b * cols;
    long long nb = cols / 256;
    long long w0 = woff + r * nb * 176;
    float acc = 0.0f;
    for (long long blk = 0; blk < nb; blk++) {
        long long bp = w0 + blk * 176;
        float d = F16(LD16(W, bp));
        float dmin = F16(LD16(W, bp + 2));
        WIN(kb, W, bp, 176);
        WIN(xw, x, x0 + blk * 256, 256);
        if (LEN(kb) == 176 && LEN(xw) == 256) {
            int sV0 = (int)LD(kb, 4) & 63;
            int mV0 = (int)LD(kb, 8) & 63;
            int sV1 = (int)LD(kb, 5) & 63;
            int mV1 = (int)LD(kb, 9) & 63;
            int sV2 = (int)LD(kb, 6) & 63;
            int mV2 = (int)LD(kb, 10) & 63;
            int sV3 = (int)LD(kb, 7) & 63;
            int mV3 = (int)LD(kb, 11) & 63;
            int sV4 = ((int)LD(kb, 12) & 15) | (((int)LD(kb, 4) >> 6) << 4);
            int mV4 = ((int)LD(kb, 12) >> 4) | (((int)LD(kb, 8) >> 6) << 4);
            int sV5 = ((int)LD(kb, 13) & 15) | (((int)LD(kb, 5) >> 6) << 4);
            int mV5 = ((int)LD(kb, 13) >> 4) | (((int)LD(kb, 9) >> 6) << 4);
            int sV6 = ((int)LD(kb, 14) & 15) | (((int)LD(kb, 6) >> 6) << 4);
            int mV6 = ((int)LD(kb, 14) >> 4) | (((int)LD(kb, 10) >> 6) << 4);
            int sV7 = ((int)LD(kb, 15) & 15) | (((int)LD(kb, 7) >> 6) << 4);
            int mV7 = ((int)LD(kb, 15) >> 4) | (((int)LD(kb, 11) >> 6) << 4);
            for (int l = 0; l < 32; l++) {
                int q = (int)LD(kb, 48 + l);
                int hb = ((int)LD(kb, 16 + l) >> 0) & 1;
                ST(pr, 0 + l, (float)((q & 15) + (hb << 4)) * LD(xw, 0 + l));
            }
            for (int l = 0; l < 32; l++) {
                int q = (int)LD(kb, 48 + l);
                int hb = ((int)LD(kb, 16 + l) >> 1) & 1;
                ST(pr, 32 + l, (float)((q >> 4) + (hb << 4)) * LD(xw, 32 + l));
            }
            for (int l = 0; l < 32; l++) {
                int q = (int)LD(kb, 80 + l);
                int hb = ((int)LD(kb, 16 + l) >> 2) & 1;
                ST(pr, 64 + l, (float)((q & 15) + (hb << 4)) * LD(xw, 64 + l));
            }
            for (int l = 0; l < 32; l++) {
                int q = (int)LD(kb, 80 + l);
                int hb = ((int)LD(kb, 16 + l) >> 3) & 1;
                ST(pr, 96 + l, (float)((q >> 4) + (hb << 4)) * LD(xw, 96 + l));
            }
            for (int l = 0; l < 32; l++) {
                int q = (int)LD(kb, 112 + l);
                int hb = ((int)LD(kb, 16 + l) >> 4) & 1;
                ST(pr, 128 + l, (float)((q & 15) + (hb << 4)) * LD(xw, 128 + l));
            }
            for (int l = 0; l < 32; l++) {
                int q = (int)LD(kb, 112 + l);
                int hb = ((int)LD(kb, 16 + l) >> 5) & 1;
                ST(pr, 160 + l, (float)((q >> 4) + (hb << 4)) * LD(xw, 160 + l));
            }
            for (int l = 0; l < 32; l++) {
                int q = (int)LD(kb, 144 + l);
                int hb = ((int)LD(kb, 16 + l) >> 6) & 1;
                ST(pr, 192 + l, (float)((q & 15) + (hb << 4)) * LD(xw, 192 + l));
            }
            for (int l = 0; l < 32; l++) {
                int q = (int)LD(kb, 144 + l);
                int hb = ((int)LD(kb, 16 + l) >> 7) & 1;
                ST(pr, 224 + l, (float)((q >> 4) + (hb << 4)) * LD(xw, 224 + l));
            }
            float s0 = 0.0f;
            float m0 = 0.0f;
            float s1 = 0.0f;
            float m1 = 0.0f;
            float s2 = 0.0f;
            float m2 = 0.0f;
            float s3 = 0.0f;
            float m3 = 0.0f;
            float s4 = 0.0f;
            float m4 = 0.0f;
            float s5 = 0.0f;
            float m5 = 0.0f;
            float s6 = 0.0f;
            float m6 = 0.0f;
            float s7 = 0.0f;
            float m7 = 0.0f;
            for (int l = 0; l < 32; l++) {
                s0 += LD(pr, 0 + l);
                m0 += LD(xw, 0 + l);
                s1 += LD(pr, 32 + l);
                m1 += LD(xw, 32 + l);
                s2 += LD(pr, 64 + l);
                m2 += LD(xw, 64 + l);
                s3 += LD(pr, 96 + l);
                m3 += LD(xw, 96 + l);
                s4 += LD(pr, 128 + l);
                m4 += LD(xw, 128 + l);
                s5 += LD(pr, 160 + l);
                m5 += LD(xw, 160 + l);
                s6 += LD(pr, 192 + l);
                m6 += LD(xw, 192 + l);
                s7 += LD(pr, 224 + l);
                m7 += LD(xw, 224 + l);
            }
            acc += (d * sV0) * s0 - (dmin * mV0) * m0;
            acc += (d * sV1) * s1 - (dmin * mV1) * m1;
            acc += (d * sV2) * s2 - (dmin * mV2) * m2;
            acc += (d * sV3) * s3 - (dmin * mV3) * m3;
            acc += (d * sV4) * s4 - (dmin * mV4) * m4;
            acc += (d * sV5) * s5 - (dmin * mV5) * m5;
            acc += (d * sV6) * s6 - (dmin * mV6) * m6;
            acc += (d * sV7) * s7 - (dmin * mV7) * m7;
        }
    }
    ST(y, yoff + b * rows + r, acc);
}`
}

@ __lk_mv_q6_k_h → s {
    ^ `LOCAL_F(pr, 256);
if (gid < rows * batch) {
    long long b = gid / rows;
    long long r = gid % rows;
    long long x0 = xoff + b * cols;
    long long nb = cols / 256;
    long long w0 = woff + r * nb * 210;
    float acc = 0.0f;
    for (long long blk = 0; blk < nb; blk++) {
        long long bp = w0 + blk * 210;
        float d = F16(LD16(W, bp + 208));
        WIN(kb, W, bp, 210);
        WIN(xw, x, x0 + blk * 256, 256);
        if (LEN(kb) == 210 && LEN(xw) == 256) {
            for (int l = 0; l < 16; l++) {
                int h = (int)LD(kb, 128 + l);
                int b1 = (int)LD(kb, 0 + l);
                int b2 = (int)LD(kb, 32 + l);
                int q1 = ((b1 & 15) | ((h & 3) << 4)) - 32;
                int q2 = ((b2 & 15) | (((h >> 2) & 3) << 4)) - 32;
                int q3 = ((b1 >> 4) | (((h >> 4) & 3) << 4)) - 32;
                int q4 = ((b2 >> 4) | (((h >> 6) & 3) << 4)) - 32;
                ST(pr, 0 + l * 4 + 0, d * (float)(signed char)LD(kb, 192) * (float)q1 * LD(xw, 0 + l));
                ST(pr, 0 + l * 4 + 1, d * (float)(signed char)LD(kb, 194) * (float)q2 * LD(xw, 32 + l));
                ST(pr, 0 + l * 4 + 2, d * (float)(signed char)LD(kb, 196) * (float)q3 * LD(xw, 64 + l));
                ST(pr, 0 + l * 4 + 3, d * (float)(signed char)LD(kb, 198) * (float)q4 * LD(xw, 96 + l));
            }
            for (int l = 16; l < 32; l++) {
                int h = (int)LD(kb, 128 + l);
                int b1 = (int)LD(kb, 0 + l);
                int b2 = (int)LD(kb, 32 + l);
                int q1 = ((b1 & 15) | ((h & 3) << 4)) - 32;
                int q2 = ((b2 & 15) | (((h >> 2) & 3) << 4)) - 32;
                int q3 = ((b1 >> 4) | (((h >> 4) & 3) << 4)) - 32;
                int q4 = ((b2 >> 4) | (((h >> 6) & 3) << 4)) - 32;
                ST(pr, 0 + l * 4 + 0, d * (float)(signed char)LD(kb, 193) * (float)q1 * LD(xw, 0 + l));
                ST(pr, 0 + l * 4 + 1, d * (float)(signed char)LD(kb, 195) * (float)q2 * LD(xw, 32 + l));
                ST(pr, 0 + l * 4 + 2, d * (float)(signed char)LD(kb, 197) * (float)q3 * LD(xw, 64 + l));
                ST(pr, 0 + l * 4 + 3, d * (float)(signed char)LD(kb, 199) * (float)q4 * LD(xw, 96 + l));
            }
            for (int l = 0; l < 16; l++) {
                int h = (int)LD(kb, 160 + l);
                int b1 = (int)LD(kb, 64 + l);
                int b2 = (int)LD(kb, 96 + l);
                int q1 = ((b1 & 15) | ((h & 3) << 4)) - 32;
                int q2 = ((b2 & 15) | (((h >> 2) & 3) << 4)) - 32;
                int q3 = ((b1 >> 4) | (((h >> 4) & 3) << 4)) - 32;
                int q4 = ((b2 >> 4) | (((h >> 6) & 3) << 4)) - 32;
                ST(pr, 128 + l * 4 + 0, d * (float)(signed char)LD(kb, 200) * (float)q1 * LD(xw, 128 + l));
                ST(pr, 128 + l * 4 + 1, d * (float)(signed char)LD(kb, 202) * (float)q2 * LD(xw, 160 + l));
                ST(pr, 128 + l * 4 + 2, d * (float)(signed char)LD(kb, 204) * (float)q3 * LD(xw, 192 + l));
                ST(pr, 128 + l * 4 + 3, d * (float)(signed char)LD(kb, 206) * (float)q4 * LD(xw, 224 + l));
            }
            for (int l = 16; l < 32; l++) {
                int h = (int)LD(kb, 160 + l);
                int b1 = (int)LD(kb, 64 + l);
                int b2 = (int)LD(kb, 96 + l);
                int q1 = ((b1 & 15) | ((h & 3) << 4)) - 32;
                int q2 = ((b2 & 15) | (((h >> 2) & 3) << 4)) - 32;
                int q3 = ((b1 >> 4) | (((h >> 4) & 3) << 4)) - 32;
                int q4 = ((b2 >> 4) | (((h >> 6) & 3) << 4)) - 32;
                ST(pr, 128 + l * 4 + 0, d * (float)(signed char)LD(kb, 201) * (float)q1 * LD(xw, 128 + l));
                ST(pr, 128 + l * 4 + 1, d * (float)(signed char)LD(kb, 203) * (float)q2 * LD(xw, 160 + l));
                ST(pr, 128 + l * 4 + 2, d * (float)(signed char)LD(kb, 205) * (float)q3 * LD(xw, 192 + l));
                ST(pr, 128 + l * 4 + 3, d * (float)(signed char)LD(kb, 207) * (float)q4 * LD(xw, 224 + l));
            }
        }
        for (int k = 0; k < 256; k++) { acc += LD(pr, k); }
    }
    ST(y, yoff + b * rows + r, acc);
}`
}

// The batch form for f32 weights, shaped as __lk_mv_q8_0_bh: a 2-D window
// over 32 columns of the batch's rows, the 32 products and adds written
// out, so the host compiler vectorises across positions.
@ __lk_mv_f32_bh → s {
    ^ `LOCAL_F(acc, 32);
LOCAL_F(wf, 32);
if (gid < rows) {
    long long r = gid;
    long long w0 = woff + r * cols;
    for (long long b0 = 0; b0 < batch; b0 += 32) {
        long long bn = batch - b0;
        if (bn > 32) { bn = 32; }
        for (int t = 0; t < 32; t++) { ST(acc, t, 0.0f); }
        long long c0 = 0;
        for (; c0 + 32 <= cols; c0 += 32) {
            WIN(ww, W, w0 + c0, 32);
            if (LEN(ww) == 32) {
                for (int j = 0; j < 32; j++) { ST(wf, j, LD(ww, j)); }
            }
            WIN2(xb, x, xoff + b0 * cols + c0, bn, cols, 32);
            if (COLS(xb) == 32) {
                for (int t = 0; t < ROWS(xb); t++) {
                    float a = LD(acc, t);
                    a += LD(wf, 0) * LD2(xb, t, 0);
                    a += LD(wf, 1) * LD2(xb, t, 1);
                    a += LD(wf, 2) * LD2(xb, t, 2);
                    a += LD(wf, 3) * LD2(xb, t, 3);
                    a += LD(wf, 4) * LD2(xb, t, 4);
                    a += LD(wf, 5) * LD2(xb, t, 5);
                    a += LD(wf, 6) * LD2(xb, t, 6);
                    a += LD(wf, 7) * LD2(xb, t, 7);
                    a += LD(wf, 8) * LD2(xb, t, 8);
                    a += LD(wf, 9) * LD2(xb, t, 9);
                    a += LD(wf, 10) * LD2(xb, t, 10);
                    a += LD(wf, 11) * LD2(xb, t, 11);
                    a += LD(wf, 12) * LD2(xb, t, 12);
                    a += LD(wf, 13) * LD2(xb, t, 13);
                    a += LD(wf, 14) * LD2(xb, t, 14);
                    a += LD(wf, 15) * LD2(xb, t, 15);
                    a += LD(wf, 16) * LD2(xb, t, 16);
                    a += LD(wf, 17) * LD2(xb, t, 17);
                    a += LD(wf, 18) * LD2(xb, t, 18);
                    a += LD(wf, 19) * LD2(xb, t, 19);
                    a += LD(wf, 20) * LD2(xb, t, 20);
                    a += LD(wf, 21) * LD2(xb, t, 21);
                    a += LD(wf, 22) * LD2(xb, t, 22);
                    a += LD(wf, 23) * LD2(xb, t, 23);
                    a += LD(wf, 24) * LD2(xb, t, 24);
                    a += LD(wf, 25) * LD2(xb, t, 25);
                    a += LD(wf, 26) * LD2(xb, t, 26);
                    a += LD(wf, 27) * LD2(xb, t, 27);
                    a += LD(wf, 28) * LD2(xb, t, 28);
                    a += LD(wf, 29) * LD2(xb, t, 29);
                    a += LD(wf, 30) * LD2(xb, t, 30);
                    a += LD(wf, 31) * LD2(xb, t, 31);
                    ST(acc, t, a);
                }
            }
        }
        for (; c0 < cols; c0++) {
            float wv = LD(W, w0 + c0);
            for (long long t = 0; t < bn; t++) { ST(acc, t, LD(acc, t) + wv * LD(x, xoff + (b0 + t) * cols + c0)); }
        }
        for (long long t = 0; t < bn; t++) { ST(y, yoff + (b0 + t) * rows + r, LD(acc, t)); }
    }
}`
}

// ── MXFP4, in the split row layout (lk_repack) ───────────────────────
//
// A row of nb blocks is [nb exponents][nb × 16 nibble bytes], nb·17 bytes: with
// nb a multiple of 4 (cols a multiple of 128) the nibbles are 4-byte aligned.
// Byte k of a block holds elements k (low nibble) and k + 16 (high); a
// nibble is a sign over an E2M1 float, and an element's value is twice
// that float — an integer 0 1 2 3 4 6 8 12 — times 2^(e − 128).

// The eight nibbles of word `v` as signed bytes: `lo` the low nibbles'
// four, `hi` the high ones'. Byte selection does it: PERM picks by a
// nibble's low 3 bits from the positive half of the table and from the
// negative one, then by its top bit between the two, and twice more to
// part low nibbles from high.
@ _lk_mx4_nib s v s lo s hi → String {
    : ~ String o ( string_from `    { unsigned int nv = ` )
    ( string_push_str o v )
    ( string_push_str o `;
    unsigned int n0 = PERM(PERM(0x03020100u, 0x0C080604u, nv & 0x7777u), PERM(0xFDFEFF00u, 0xF4F8FAFCu, nv & 0x7777u), 0x3210u | ((nv & 0x8888u) >> 1));
    unsigned int n1 = PERM(PERM(0x03020100u, 0x0C080604u, (nv >> 16) & 0x7777u), PERM(0xFDFEFF00u, 0xF4F8FAFCu, (nv >> 16) & 0x7777u), 0x3210u | (((nv >> 16) & 0x8888u) >> 1));
    ` )
    ( string_push_str o lo ) ( string_push_str o ` = PERM(n0, n1, 0x6420u); ` )
    ( string_push_str o hi ) ( string_push_str o ` = PERM(n0, n1, 0x7531u); }
` )
    ^ o
}

// A block's scale from its exponent byte `e`: 2^(e − 128), its bits a
// bfloat16's (the two smallest exponents are subnormal).
@ _lk_mx4_scale s e → String {
    ^ ( string_replace ( string_from `BF16((E) < 2u ? 32u << (E) : ((E) - 1u) << 7)` ) `E` e )
}

// One warp a row (CUDA): lane l takes every 32nd word of the row's
// nibbles, eight elements each.
@ __lk_mv_mx4_w → String {
    : ~ String o ( string_from `    long long nb = cols / 32;
    long long w0 = woff + r * nb * 17;
    long long q0 = w0 + nb;
    for (long long w = lane; w < nb * 4; w += 32) {
        long long qa = q0 + 4 * w;
        unsigned int v = (qa & 3) == 0 ? LD32(W, qa) : (LD(W, qa) | (LD(W, qa + 1) << 8) | (LD(W, qa + 2) << 16) | (LD(W, qa + 3) << 24));
        unsigned int e = LD(W, w0 + (w >> 2));
        float d = ` )
    ( string_push_str o ( string_data ( _lk_mx4_scale `e` ) ) )
    ( string_push_str o `;
        long long xi = x0 + 32 * (w >> 2) + 4 * (w & 3);
        unsigned int lo = 0u;
        unsigned int hi = 0u;
` )
    ( string_push_str o ( string_data ( _lk_mx4_nib `v` `lo` `hi` ) ) )
    ( string_push_str o `        float sub = 0.0f;
        for (int k = 0; k < 4; k++) {
            sub += (float)(signed char)((lo >> (8 * k)) & 255u) * LD(x, xi + k);
            sub += (float)(signed char)((hi >> (8 * k)) & 255u) * LD(x, xi + 16 + k);
        }
        acc += d * sub;
    }` )
    ^ ( __lk_warp ( string_data o ) )
}

// The block loop of one row for a thread of its own (row r, its x from x0).
@ __lk_mx4_row → String {
    : ~ String o ( string_from `    long long nb = cols / 32;
    long long w0 = woff + r * nb * 17;
    for (long long blk = 0; blk < nb; blk++) {
        unsigned int e = LD(W, w0 + blk);
        float d = ` )
    ( string_push_str o ( string_data ( _lk_mx4_scale `e` ) ) )
    ( string_push_str o `;
        WIN(qw, W, w0 + nb + 16 * blk, 16);
        WIN(xw, x, x0 + 32 * blk, 32);
        float sub = 0.0f;
        for (int k = 0; k < LEN(qw); k++) {
            int q = (int)LD(qw, k);
            int a = q & 7;
            int b = (q >> 4) & 7;
            a = a < 4 ? a : (2 + (a & 1)) << ((a >> 1) - 1);
            b = b < 4 ? b : (2 + (b & 1)) << ((b >> 1) - 1);
            sub += (float)((q & 8) != 0 ? -a : a) * LD(xw, k);
            sub += (float)((q & 128) != 0 ? -b : b) * LD(xw, k + 16);
        }
        acc += d * sub;
    }` )
    ^ o
}

// The dense matvec a thread an output (the portable form).
@ __lk_mv_mx4 → String {
    ^ ( __lk_cat3 `if (gid < rows * batch) {
    long long b = gid / rows;
    long long r = gid % rows;
    long long x0 = xoff + b * cols;
    float acc = 0.0f;
` ( string_data ( __lk_mx4_row ) ) `
    ST(y, yoff + b * rows + r, acc);
}` )
}

// The GEMM's tile of an MXFP4 row: elements 16·dhf … 16·dhf + 15 of its
// block `blk`.
@ __lk_gemm_dq_mx4 → String {
    : ~ String o ( string_from `    unsigned int ex = LD(W, rbase + blk);
    float dsc = ` )
    ( string_push_str o ( string_data ( _lk_mx4_scale `ex` ) ) )
    ( string_push_str o `;
    long long qo = rbase + nblk + 16 * blk;
` )
    : ~ i w 0
    ~ < w 4 {
        : String ws ( string_new )
        ( string_push_int ws w )
        : String t ( string_from `    unsigned int q@ = 0u;
    {
        unsigned int lo = 0u;
        unsigned int hi = 0u;
        unsigned int v = ((qo & 3) == 0) ? LD32(W, qo + 4 * @) : (LD(W, qo + 4 * @) | (LD(W, qo + 4 * @ + 1) << 8) | (LD(W, qo + 4 * @ + 2) << 16) | (LD(W, qo + 4 * @ + 3) << 24));
` )
        ( string_push_str t ( string_data ( _lk_mx4_nib `v` `lo` `hi` ) ) )
        ( string_push_str t `        q@ = dhf != 0 ? hi : lo;
    }
` )
        ( string_push_str o ( string_data ( string_replace t `@` ( string_data ws ) ) ) )
        = w + w 1
    }
    : ~ i e 0
    ~ < e 16 {
        ( string_push_str o `    float v` ) ( string_push_int o e ) ( string_push_str o ` = dsc * (float)(signed char)((q` ) ( string_push_int o / e 4 ) ( string_push_str o ` >> ` ) ( string_push_int o * 8 % e 4 ) ( string_push_str o `) & 255u);
` )
        = e + e 1
    }
    ^ o
}

// ── Batched Mixture-of-Experts matvecs ──────────────────────────────
//
// The MoE FFN used to launch one batch-1 matvec per (position, expert) —
// 32 positions × 8 experts × 3 projections × 19 layers ≈ 24 000 tiny
// kernels per forward, each too small to use the GPU, with the CPU pegged
// issuing them. These do the whole layer's expert work in ONE launch per
// projection: output row `a` (an assignment; there are n_assign = count·K)
// uses expert `expid[a]`'s weights and reads its input from row `a / xk` of
// x — xk = K for the gate/up projections (whose input is the per-POSITION
// activation) and 1 for the down projection (the per-ASSIGNMENT hidden).
// The 3D expert tensor is expert-major: expert e's row r is weight row
// (e·rows + r). No atomics, no shared memory. An assignment whose expert
// id is negative is skipped — its rows are left as they were — so a layer
// can run its assignments in rounds, a round's experts in the streamed
// expert cache's slots (model.nu, "routed experts streamed").

// The row an assignment's thread computes: expert `expid[a]`'s row rr of a
// stack whose experts are `rstride` rows apart, `woff` (elements for f32,
// bytes otherwise) into W — a fused [gate | up] stack (gemma4) is two
// views of one tensor, rows = ff of rstride = 2·ff, the up view `woff`
// one ff's rows in.
@ __lk_exp_head s pre → String {
    : ~ String o ( string_from pre )
    ( string_push_str o `if (gid < rows * n_assign && LD(expid, gid / rows) >= 0) {
    long long a = gid / rows;
    long long rr = gid % rows;
    long long r = LD(expid, a) * rstride + rr;
    long long x0 = (a / xk) * xs;
    float acc = 0.0f;
` )
    ^ o
}

@ __lk_mv_exp_f32 → String {
    ^ ( __lk_cat3 ( string_data ( __lk_exp_head `` ) ) `    long long w0 = woff + r * cols;
    for (long long c = 0; c < cols; c++) { acc += LD(W, w0 + c) * LD(x, x0 + c); }
    ST(y, a * ys + rr, acc);
}` `` )
}

// (The word-wide block loop LD4s x from x0 = (a / xk) · xs: an xs that is
// not a multiple of 4 puts x0 off the float4 LD4 reads, so it takes the
// byte loop — xs is uniform, the test costs no divergence.)
@ __lk_mv_exp_q8_0 → String {
    ^ ( __lk_cat3 ( string_data ( __lk_exp_head `` ) ) ( string_data ( string_replace ( __lk_q8_row `0` `1` ) `if ((nb & 1) == 0) {` `if ((nb & 1) == 0 && (xs & 3) == 0) {` ) ) `
    ST(y, a * ys + rr, acc);
}` )
}

// A block format's: its per-block body (the one its matvec walks), `pre`
// ahead of the kernel (the CPU bodies' product buffer).
@ __lk_mv_exp_blk s pre i blk i bsz String body → String {
    : ~ String o ( __lk_exp_head pre )
    ( string_push_str o `    long long nb = cols / ` ) ( string_push_int o blk )
    ( string_push_str o `;
    long long w0 = woff + r * nb * ` ) ( string_push_int o bsz )
    ( string_push_str o `;
    for (long long blk = 0; blk < nb; blk++) {
` )
    ( string_push_str o ( string_data body ) )
    ( string_push_str o `
    }
    ST(y, a * ys + rr, acc);
}` )
    ^ o
}

// True when the batched-expert matvec has a kernel for weight type `gt` on
// this backend: F32, Q8_0 and MXFP4 everywhere; on the CPU backend every block
// format with a matvec body too (Q4_0, the K-quants, IQ4_NL / IQ4_XS) — a
// GPU keeps those on the per-position loop in model.nu, whose warp
// kernels its measurements favour.
//
// CUDA takes the K-quants and the IQ4s too (Qwen4's Q4_K / Q6_K expert
// stacks): through the warp-per-row matvec bodies the dense matvecs use,
// a warp a (row, assignment) (__lk_warp_exp) — the per-position loop would
// have the host route every layer and launch a matvec a (position, expert).
@ lk_experts_supported GpuKit kit i gt → b {
    ? | | == gt 0 == gt 8 == gt 39 { ^ T } {}
    ? == 0 ( nurl_str_eq ( gk_backend kit ) `cpu` ) {
        ^ & != 0 ( nurl_str_eq ( gk_backend kit ) `cuda` ) | | | | == gt 12 == gt 13 == gt 14 == gt 20 == gt 23
    } {}
    ^ | | | == gt 2 == gt 10 | == gt 11 == gt 12 | | == gt 13 == gt 14 | == gt 20 == gt 23
}

// The (rows × assignments) a batched q8_0 expert matvec runs a warp each
// up to (a decode step's: 2048 rows × 8); a longer batch fills the GPU a
// thread a row.
: i LK_EXP_WARP_MAX 32768

// The q8_0 warp body for the batched-expert matvec: x read word-wide only
// when every position's x0 = (assignment / xk) · xs is 16-byte aligned.
@ __lk_mv_exp_q8_0_wb → String {
    ^ ( string_replace ( __lk_mv_q8_0_w ) `if ((nb & 1) == 0) {` `if ((nb & 1) == 0 && (xs & 3) == 0) {` )
}

// A __lk_warp matvec kernel as a batched-expert one: warp w takes row
// w % rows of assignment w / rows — the row of its expert's matrix
// (expid · rstride + row), the x of its position (assignment / xk) — and
// skips an assignment of no expert (-1). The body is the dense kernel's,
// untouched.
@ __lk_warp_exp String kern → String {
    : String h ( string_replace kern `long long warp = gid >> 5;
long long lane = gid & 31;
long long b = warp / rows;
long long r = warp % rows;
float acc = 0.0f;
if (warp < rows * batch) {
    long long x0 = xoff + b * cols;` `long long warp = gid >> 5;
long long lane = gid & 31;
long long asg = warp / rows;
long long rr = warp % rows;
long long ex = warp < rows * n_assign ? LD(expid, asg) : -1;
long long r = (ex < 0 ? 0 : ex) * rstride + rr;
float acc = 0.0f;
if (ex >= 0) {
    long long x0 = (asg / xk) * xs;` )
    ^ ( string_replace h `if (warp < rows * batch && lane == 0) { ST(y, yoff + b * rows + r, acc); }` `if (ex >= 0 && lane == 0) { ST(y, asg * ys + rr, acc); }` )
}

// One batched matvec over all n_assign expert assignments. F when `gt` has
// no batched kernel (caller falls back). (Two "better" shapes were measured
// SLOWER for a chunk and stay deleted there: warp-per-row — the shuffle
// beats the coalescing at these short rows — and expert-grouped tiles; a
// chunk is not weight-bandwidth-bound. A decode step's few assignments are:
// q8_0 takes a warp a row there, below.)
// `xs` / `ys` are the row strides of x and y: a MoE's activations are
// packed (xs = cols, ys = rows), while MLA's per-head matrices read and
// write rows of a wider per-head layout (the [nope | rope] query, the
// [latent | rope] attention output) in place.
@ lk_matvec_experts GpuKit kit LkW w GkBuf x i xs GkBuf y i ys GkBuf expid i rows i cols i xk i n_assign inout ( Vec GkLaunch ) plan → b {
    ^ ( lk_matvec_experts_r kit w 0 x xs y ys expid rows rows cols xk n_assign plan )
}

// The same over a stack whose experts are `rstride` rows apart, starting
// `boff` bytes into W: a view of part of each expert (see __lk_exp_head).
@ lk_matvec_experts_r GpuKit kit LkW w i boff GkBuf x i xs GkBuf y i ys GkBuf expid i rows i rstride i cols i xk i n_assign inout ( Vec GkLaunch ) plan → b {
    : i gt . w gt
    // (a down projection by columns: whole experts, a row an assignment)
    ? == gt LK_MX4_COLS { ^ & & & & == boff 0 == rstride rows == xs cols == ys rows & == xk 1 ( lk_down_cols kit . w q x y expid rows cols n_assign plan ) } {}
    ? ( lk_experts_supported kit gt ) {} { ^ F }
    : ~ GkCall c ( gk_call_new )
    ? == gt 0 { ( gk_call_dev_in c `W` . w f ) } { ( gk_call_bytes_in c `W` . w q ) }
    ( gk_call_dev_in c `x` x ) ( gk_call_dev c `y` y ) ( gk_call_dev_in c `expid` expid )
    ( gk_call_i64 c `rows` rows ) ( gk_call_i64 c `cols` cols ) ( gk_call_i64 c `xk` xk ) ( gk_call_i64 c `n_assign` n_assign )
    ( gk_call_i64 c `xs` xs ) ( gk_call_i64 c `ys` ys )
    ( gk_call_i64 c `rstride` rstride ) ( gk_call_i64 c `woff` ? == gt 0 / boff 4 boff )
    : i grid ( gk_grid * rows n_assign 64 )
    // CUDA, a K-quant or IQ4 stack: a warp a (row, assignment)
    ? & != 0 ( nurl_str_eq ( gk_backend kit ) `cuda` ) | | | | == gt 12 == gt 13 == gt 14 == gt 20 == gt 23 {
        : i wg ( gk_grid * * rows n_assign 32 128 )
        // The word-wide bodies LD4 x from x0 = (asg / xk) · xs, and LD4
        // reads the float4 at index >> 2: only an xs that is a multiple of 4
        // keeps every position's x0 on one (lk_matvec's `al` gate). Any
        // other xs takes the byte-wide warp bodies, as lk_matvec does.
        ? != % xs 4 0 {
            ? | == gt 12 == gt 13 { ^ ( _lk_rec kit c ? == gt 13 `nl_mv_exp_q5_k_wb` `nl_mv_exp_q4_k_wb` ( string_data ( __lk_warp_exp ( __lk_mv_qk_warp == gt 13 ) ) ) wg 128 plan ) } {}
            ? == gt 14 { ^ ( _lk_rec kit c `nl_mv_exp_q6_k_wb` ( string_data ( __lk_warp_exp ( __lk_mv_q6_k_w ) ) ) wg 128 plan ) } {}
            ? == gt 20 { ^ ( _lk_rec kit c `nl_mv_exp_iq4_nl_wb` ( string_data ( __lk_warp_exp ( __lk_mv_iq4_nl_w ) ) ) wg 128 plan ) } {}
            ^ ( _lk_rec kit c `nl_mv_exp_iq4_xs_wb` ( string_data ( __lk_warp_exp ( __lk_mv_iq4_xs_w ) ) ) wg 128 plan )
        } {}
        ? == gt 12 { ^ ( _lk_rec kit c `nl_mv_exp_q4_k_w` ( string_data ( __lk_warp_exp ( __lk_mv_qk_w2 F F ) ) ) wg 128 plan ) } {}
        ? == gt 13 { ^ ( _lk_rec kit c `nl_mv_exp_q5_k_w` ( string_data ( __lk_warp_exp ( __lk_mv_qk_w2 T F ) ) ) wg 128 plan ) } {}
        ? == gt 14 { ^ ( _lk_rec kit c `nl_mv_exp_q6_k_w` ( string_data ( __lk_warp_exp ( __lk_mv_q6_k_w2 F ) ) ) wg 128 plan ) } {}
        ? == gt 20 { ^ ( _lk_rec kit c `nl_mv_exp_iq4_nl_w` ( string_data ( __lk_warp_exp ( __lk_mv_iq4_nl_w2 F ) ) ) wg 128 plan ) } {}
        ^ ( _lk_rec kit c `nl_mv_exp_iq4_xs_w` ( string_data ( __lk_warp_exp ( __lk_mv_iq4_xs_w2 F ) ) ) wg 128 plan )
    } {}
    ? == gt 0 { ^ ( _lk_rec kit c `nl_mv_exp_f32` ( string_data ( __lk_mv_exp_f32 ) ) grid 64 plan ) } {}
    ? == gt 39 {
        ? != 0 ( nurl_str_eq ( gk_backend kit ) `cuda` ) { ^ ( _lk_rec kit c `nl_mv_exp_mxfp4_w` ( string_data ( __lk_warp_exp ( __lk_mv_mx4_w ) ) ) ( gk_grid * * rows n_assign 32 128 ) 128 plan ) } {}
        ^ ( _lk_rec kit c `nl_mv_exp_mxfp4` ( string_data ( __lk_cat3 ( string_data ( __lk_exp_head `` ) ) ( string_data ( __lk_mx4_row ) ) `
    ST(y, a * ys + rr, acc);
}` ) ) grid 64 plan )
    } {}
    // q8_0 on CUDA, a short batch (a decode step's eight assignments): a
    // warp a (row, assignment). A thread a row leaves the GPU nearly idle
    // there — 4096 threads walking 2 KB rows one block after another (85 µs
    // a launch on an RTX 4090 for 9 MB; 18 µs a warp a row) — where a long
    // batch fills it. A row of fewer than 32 blocks (a down projection's
    // 512 columns) would idle half of each warp: it stays a thread a row
    // (24 µs against 34 µs).
    ? & & == gt 8 >= cols 1024 & != 0 ( nurl_str_eq ( gk_backend kit ) `cuda` ) <= * rows n_assign LK_EXP_WARP_MAX {
        : i wg8 ( gk_grid * * rows n_assign 32 128 )
        ^ ( _lk_rec kit c `nl_mv_exp_q8_0_w` ( string_data ( __lk_warp_exp ( __lk_mv_exp_q8_0_wb ) ) ) wg8 128 plan )
    } {}
    ? == gt 8 { ^ ( _lk_rec kit c `nl_mv_exp_q8_0` ( string_data ( __lk_mv_exp_q8_0 ) ) grid 64 plan ) } {}
    ? == gt 2 { ^ ( _lk_rec kit c `nl_mv_exp_q4_0` ( string_data ( __lk_mv_exp_blk `LOCAL_F(pr, 32);
` 32 18 ( string_from ( __lk_q4_0_blk_h ) ) ) ) grid 64 plan ) } {}
    ? == gt 10 { ^ ( _lk_rec kit c `nl_mv_exp_q2_k` ( string_data ( __lk_mv_exp_blk `LOCAL_F(pr, 256);
` 256 84 ( string_from ( __lk_q2_k_blk_h ) ) ) ) grid 64 plan ) } {}
    ? == gt 11 { ^ ( _lk_rec kit c `nl_mv_exp_q3_k` ( string_data ( __lk_mv_exp_blk `` 256 110 ( __lk_q3_k_blk ) ) ) grid 64 plan ) } {}
    ? == gt 12 { ^ ( _lk_rec kit c `nl_mv_exp_q4_k` ( string_data ( __lk_mv_exp_blk `` 256 144 ( __lk_qk_blk F ) ) ) grid 64 plan ) } {}
    ? == gt 13 { ^ ( _lk_rec kit c `nl_mv_exp_q5_k` ( string_data ( __lk_mv_exp_blk `` 256 176 ( __lk_qk_blk T ) ) ) grid 64 plan ) } {}
    ? == gt 14 { ^ ( _lk_rec kit c `nl_mv_exp_q6_k` ( string_data ( __lk_mv_exp_blk `` 256 210 ( string_from ( __lk_q6_k_blk ) ) ) ) grid 64 plan ) } {}
    ? == gt 20 { ^ ( _lk_rec kit c `nl_mv_exp_iq4_nl` ( string_data ( __lk_mv_exp_blk `` 32 18 ( __lk_iq4_nl_blk ) ) ) grid 64 plan ) } {}
    ^ ( _lk_rec kit c `nl_mv_exp_iq4_xs` ( string_data ( __lk_mv_exp_blk `` 256 136 ( __lk_iq4_xs_blk ) ) ) grid 64 plan )
}

// A decode step's experts in q8_0, in two launches instead of four: the same
// sums as the kernels above, each added up in their order. CUDA, rows of whole
// 4-byte words (an even number of blocks), x rows a multiple of 4 floats.
@ __lk_exp_q8_ok GpuKit kit LkW w i cols i n → b {
    ^ & & & & == . w gt 8 != 0 ( nurl_str_eq ( gk_backend kit ) `cuda` ) == 0 % cols 64 <= n LK_EXP_WARP_MAX > cols 0
}

// Gate and up at once: y ← silu(G·x) · (U·x), for assignment a the expert
// expid[a]'s rows of both and x row a / xk. A warp a row, a lane a block, as
// nl_mv_exp_q8_0_w; it reads both matrices beside one x. F: not of a shape it
// takes.
@ lk_experts_glu GpuKit kit LkW g i goff LkW u i uoff GkBuf x GkBuf y GkBuf expid i rows i rstride i cols i xk i n_assign inout ( Vec GkLaunch ) plan → b {
    ? & & ( __lk_exp_q8_ok kit g cols * rows n_assign ) ( __lk_exp_q8_ok kit u cols * rows n_assign ) >= cols 1024 {} { ^ F }
    : ~ GkCall c ( gk_call_new )
    ( gk_call_bytes_in c `W` . g q ) ( gk_call_bytes_in c `U` . u q ) ( gk_call_dev_in c `x` x ) ( gk_call_dev c `y` y ) ( gk_call_dev_in c `expid` expid )
    ( gk_call_i64 c `rows` rows ) ( gk_call_i64 c `cols` cols ) ( gk_call_i64 c `xk` xk ) ( gk_call_i64 c `n_assign` n_assign )
    ( gk_call_i64 c `rstride` rstride ) ( gk_call_i64 c `woff` goff ) ( gk_call_i64 c `uoff` uoff )
    : String dot ( __lk_q8_dot `q0 + blk * 32` `x0 + blk * 32` )
    : String dou ( string_replace ( string_replace ( string_replace ( __lk_q8_dot `v0 + blk * 32` `x0 + blk * 32` ) `(W,` `(U,` ) `sub +=` `suc +=` ) `k8` `m8` )
    : ~ String o ( string_from `long long warp = gid >> 5;
long long lane = gid & 31;
long long asg = warp / rows;
long long rr = warp % rows;
long long ex = warp < rows * n_assign ? LD(expid, asg) : -1;
long long r = (ex < 0 ? 0 : ex) * rstride + rr;
float acc = 0.0f;
float bcc = 0.0f;
if (ex >= 0) {
    long long x0 = (asg / xk) * cols;
    long long nb = cols / 32;
    long long w0 = woff + r * nb * 34;
    long long q0 = w0 + nb * 2;
    long long u0 = uoff + r * nb * 34;
    long long v0 = u0 + nb * 2;
    for (long long blk = lane; blk < nb; blk += 32) {
        float d = F16(LD16(W, w0 + blk * 2));
        float e = F16(LD16(U, u0 + blk * 2));
        float sub = 0.0f;
        float suc = 0.0f;
        { ` )
    ( string_push_str o ( string_data dot ) )
    ( string_push_str o ` }
        { ` )
    ( string_push_str o ( string_data dou ) )
    ( string_push_str o ` }
        acc += d * sub;
        bcc += e * suc;
    }
}
for (int off = 16; off > 0; off >>= 1) { acc += SHFL_DOWN(acc, off); bcc += SHFL_DOWN(bcc, off); }
if (ex >= 0 && lane == 0) { ST(y, asg * rows + rr, (acc / (1.0f + expf(-acc))) * bcc); }` )
    ^ ( _lk_rec kit c `nl_exp_glu_q8` ( string_data o ) ( gk_grid * * rows n_assign 32 128 ) 128 plan )
}

// The passes a warp of lk_experts_down makes: more rows a warp have more loads
// under way at once, fewer have more warps.
: i LK_DOWN_PASS 8

// Down: y ← D·h, whole experts, h a row an assignment. A thread a row walks its
// blocks one after another and waits for each; here a warp takes 32 blocks at a
// time, of 32 / nb rows, and leaves their sums in shared memory, where a thread
// a row adds up its own in their order. F: not of a shape it takes (rows of 32
// blocks and more go a warp a row: lk_matvec_experts).
@ lk_experts_down GpuKit kit LkW w GkBuf h GkBuf y GkBuf expid i rows i cols i n_assign inout ( Vec GkLaunch ) plan → b {
    : i nb / cols 32
    ? & & ( __lk_exp_q8_ok kit w cols / * rows n_assign 4 ) < nb 32 == 0 % 32 nb {} { ^ F }
    : ~ GkCall c ( gk_call_new )
    ( gk_call_bytes_in c `W` . w q ) ( gk_call_dev_in c `x` h ) ( gk_call_dev c `y` y ) ( gk_call_dev_in c `expid` expid )
    ( gk_call_i64 c `rows` rows ) ( gk_call_i64 c `cols` cols ) ( gk_call_i64 c `n_assign` n_assign )
    ( gk_call_i64 c `np` LK_DOWN_PASS )
    : ~ String o ( string_from `SHARED_F(sv, 1024);
SHARED_F(dv, 1024);
long long nb = cols / 32;
long long rp = 32 / nb;
long long rb = 4 * np * rp;
long long lane = tid & 31;
long long r1 = bid * rb;
for (long long ps = 0; ps < np && ps < 8; ps++) {
    long long q = ((tid >> 5) * np + ps) * rp + lane / nb;
    long long blk = lane % nb;
    long long asg = (r1 + q) / rows;
    long long ex = asg < n_assign ? LD(expid, asg) : -1;
    float sub = 0.0f;
    float d = 0.0f;
    if (ex >= 0) {
        long long w0 = (ex * rows + (r1 + q) % rows) * nb * 34;
        long long q0 = w0 + nb * 2;
        long long x0 = asg * cols;
        d = F16(LD16(W, w0 + blk * 2));
        ` )
    ( string_push_str o ( string_data ( __lk_q8_dot `q0 + blk * 32` `x0 + blk * 32` ) ) )
    ( string_push_str o `
    }
    ST(sv, q * nb + blk, sub);
    ST(dv, q * nb + blk, d);
}
SYNC();
for (long long q = tid; q < rb; q += 128) {
    long long asg = (r1 + q) / rows;
    if (asg < n_assign && LD(expid, asg) >= 0) {
        float acc = 0.0f;
        for (long long blk = 0; blk < nb; blk++) { acc += LD(dv, q * nb + blk) * LD(sv, q * nb + blk); }
        ST(y, asg * rows + (r1 + q) % rows, acc);
    }
}` )
    : i rb * * 4 LK_DOWN_PASS / 32 nb
    ^ ( _lk_rec kit c `nl_exp_down_q8` ( string_data o ) / + * rows n_assign - rb 1 rb 128 plan )
}

// On-device MoE router: one thread per position. The gating scores —
// sigmoid (gating 0: llada2, glm-dsa) or a softmax over the experts
// (gating 1: gemma4, qwen4exp, qwen35moe) —, the selection-only expert
// bias (all layers' biases in `bias`, this layer's at `boff`), the
// group-limited top-k (the best `topk_group` groups by their top-2 biased
// sums, then the best `n_used` experts inside them), and the assignment
// table — expid[pos·n_used + j] and its weight (the UNBIASED score,
// normalised, scaled, and times the expert's own scale: `escale` at
// `boff`, all ones but gemma4's) — written straight to the device.
// Per-thread arrays bound n_expert ≤ 256, n_group ≤ 64, n_used ≤ 32 (the
// LLaDA2 shapes: 256 / 8 / 8).
@ __lk_moe_route → s {
    ^ `LOCAL_F(sc, 256);
LOCAL_F(bs, 256);
LOCAL_L(allowed, 256);
LOCAL_F(gsc, 64);
LOCAL_L(gkeep, 64);
LOCAL_L(chosen, 32);
if (gid < count) {
    long long lg = gid * n_expert;
    float lmax = -1e30f;
    float lsum = 0.0f;
    if (gating == 1) {
        for (long long e = 0; e < n_expert; e++) { float v = LD(logits, lg + e); if (v > lmax) { lmax = v; } }
        for (long long e = 0; e < n_expert; e++) { lsum += expf(LD(logits, lg + e) - lmax); }
    }
    for (long long e = 0; e < n_expert; e++) {
        float s = (gating == 1) ? expf(LD(logits, lg + e) - lmax) / lsum : 1.0f / (1.0f + expf(-LD(logits, lg + e)));
        ST(sc, e, s);
        ST(bs, e, s + LD(bias, boff + e));
    }
    long long per = (n_group > 0) ? n_expert / n_group : n_expert;
    if (n_group > 1) {
        for (long long g = 0; g < n_group; g++) {
            float m1 = -1e30f;
            float m2 = -1e30f;
            for (long long k = 0; k < per; k++) {
                float v = LD(bs, g * per + k);
                if (v > m1) { m2 = m1; m1 = v; } else { if (v > m2) { m2 = v; } }
            }
            ST(gsc, g, m1 + m2);
        }
        for (long long g = 0; g < n_group; g++) { ST(gkeep, g, 0); }
        for (long long r = 0; r < topk_group; r++) {
            long long best = -1;
            float bv = -1e30f;
            for (long long g = 0; g < n_group; g++) {
                if (LD(gkeep, g) == 0 && LD(gsc, g) > bv) { bv = LD(gsc, g); best = g; }
            }
            if (best >= 0) { ST(gkeep, best, 1); }
        }
        for (long long e = 0; e < n_expert; e++) { ST(allowed, e, LD(gkeep, e / per)); }
    } else {
        for (long long e = 0; e < n_expert; e++) { ST(allowed, e, 1); }
    }
    for (long long r = 0; r < n_used; r++) {
        long long best = -1;
        float bv = -1e30f;
        for (long long e = 0; e < n_expert; e++) {
            if (LD(allowed, e) != 0) {
                long long taken = 0;
                for (long long t = 0; t < r; t++) { if (LD(chosen, t) == e) { taken = 1; } }
                if (taken == 0 && LD(bs, e) > bv) { bv = LD(bs, e); best = e; }
            }
        }
        ST(chosen, r, best);
    }
    float wsum = 0.0f;
    for (long long r = 0; r < n_used; r++) { if (LD(chosen, r) >= 0) { wsum += LD(sc, LD(chosen, r)); } }
    for (long long r = 0; r < n_used; r++) {
        long long e = LD(chosen, r);
        float w = (e >= 0) ? LD(sc, e) : 0.0f;
        if (norm != 0) { w = w / (wsum + 1e-20f); }
        w *= (float)scale;
        if (e >= 0) { w *= LD(escale, boff + e); }
        ST(expid, gid * n_used + r, (e >= 0) ? e : 0);
        ST(wts, gid * n_used + r, w);
    }
}`
}

// The same router for more than 256 experts: the scores take the place of
// the logits, row for row (the router is their last reader), so any number
// fits; the per-thread arrays bound n_group ≤ 64 and n_used ≤ 32
// (lk_moe_route refuses more).
@ __lk_moe_route_ip → s {
    ^ `LOCAL_F(gsc, 64);
LOCAL_L(gkeep, 64);
LOCAL_L(chosen, 32);
if (gid < count) {
    long long lg = gid * n_expert;
    float lmax = -1e30f;
    float lsum = 0.0f;
    if (gating == 1) {
        for (long long e = 0; e < n_expert; e++) { float v = LD(logits, lg + e); if (v > lmax) { lmax = v; } }
        for (long long e = 0; e < n_expert; e++) { lsum += expf(LD(logits, lg + e) - lmax); }
    }
    for (long long e = 0; e < n_expert; e++) {
        float l = LD(logits, lg + e);
        float s = (gating == 1) ? expf(l - lmax) / lsum : 1.0f / (1.0f + expf(-l));
        ST(logits, lg + e, s);
    }
    long long per = (n_group > 0) ? n_expert / n_group : n_expert;
    if (n_group > 1) {
        for (long long g = 0; g < n_group; g++) {
            float m1 = -1e30f;
            float m2 = -1e30f;
            for (long long k = 0; k < per; k++) {
                float v = LD(logits, lg + g * per + k) + LD(bias, boff + g * per + k);
                if (v > m1) { m2 = m1; m1 = v; } else { if (v > m2) { m2 = v; } }
            }
            ST(gsc, g, m1 + m2);
        }
        for (long long g = 0; g < n_group; g++) { ST(gkeep, g, 0); }
        for (long long r = 0; r < topk_group; r++) {
            long long best = -1;
            float bv = -1e30f;
            for (long long g = 0; g < n_group; g++) {
                if (LD(gkeep, g) == 0 && LD(gsc, g) > bv) { bv = LD(gsc, g); best = g; }
            }
            if (best >= 0) { ST(gkeep, best, 1); }
        }
    }
    for (long long r = 0; r < n_used; r++) {
        long long best = -1;
        float bv = -1e30f;
        // (group by group, the kept ones — no division an expert; the
        // experts still in ascending order, so of equal scores the first)
        long long ng = (n_group > 1) ? n_group : 1;
        long long pg = (n_group > 1) ? per : n_expert;
        for (long long g = 0; g < ng; g++) {
            if (n_group <= 1 || LD(gkeep, g) != 0) {
                for (long long k = 0; k < pg; k++) {
                    long long e = g * pg + k;
                    long long taken = 0;
                    for (long long t = 0; t < r; t++) { if (LD(chosen, t) == e) { taken = 1; } }
                    float b = LD(logits, lg + e) + LD(bias, boff + e);
                    if (taken == 0 && b > bv) { bv = b; best = e; }
                }
            }
        }
        ST(chosen, r, best);
    }
    float wsum = 0.0f;
    for (long long r = 0; r < n_used; r++) { if (LD(chosen, r) >= 0) { wsum += LD(logits, lg + LD(chosen, r)); } }
    for (long long r = 0; r < n_used; r++) {
        long long e = LD(chosen, r);
        float w = (e >= 0) ? LD(logits, lg + e) : 0.0f;
        if (norm != 0) { w = w / (wsum + 1e-20f); }
        w *= (float)scale;
        if (e >= 0) { w *= LD(escale, boff + e); }
        ST(expid, gid * n_used + r, (e >= 0) ? e : 0);
        ST(wts, gid * n_used + r, w);
    }
}`
}

@ lk_moe_route GpuKit kit GkBuf logits GkBuf bias GkBuf escale i boff GkBuf expid GkBuf wts i gating i n_expert i n_group i topk_group i n_used f scale i norm i count inout ( Vec GkLaunch ) plan → b {
    // (the routers' per-thread and shared arrays: 64 groups, 32 picks)
    ? | > n_group 64 > n_used 32 {
        ( nurl_eprintln `nurllama: the MoE router takes at most 64 expert groups and 32 experts a token` )
        ^ F
    } {}
    // (every form but the serial one past 256 experts only reads the
    // logits; that one writes its scores over them)
    : b batched & & != 0 ( nurl_str_eq ( gk_backend kit ) `cuda` ) <= n_group 1 <= n_used 32
    : ~ GkCall c ( gk_call_new )
    ? | batched <= n_expert 256 { ( gk_call_dev_in c `logits` logits ) } { ( gk_call_dev c `logits` logits ) }
    ( gk_call_dev_in c `bias` bias ) ( gk_call_dev_in c `escale` escale ) ( gk_call_dev c `expid` expid ) ( gk_call_dev c `wts` wts )
    ( gk_call_i64 c `gating` gating )
    ( gk_call_i64 c `boff` boff ) ( gk_call_i64 c `n_expert` n_expert ) ( gk_call_i64 c `n_group` n_group ) ( gk_call_i64 c `topk_group` topk_group )
    ( gk_call_i64 c `n_used` n_used ) ( gk_call_f64 c `scale` scale ) ( gk_call_i64 c `norm` norm ) ( gk_call_i64 c `count` count )
    // CUDA, no expert groups: a thread an expert, each round's best found a
    // warp at a time by shuffles and then among the warps' — two barriers a
    // round, not sixteen: a fraction of the time of the forms below, their
    // choice and their weights to the bit. A softmax's sum is added up in the
    // order the form below halves its 256 in.
    ? & batched | & == gating 0 <= n_expert 1024 & == gating 1 <= n_expert 256 {
        : b soft == gating 1
        : i nt ? soft 256 ? <= n_expert 128 128 ? <= n_expert 256 256 ? <= n_expert 512 512 1024
        : String nm ( string_from ? soft `nl_moe_route_x` `nl_moe_route_s` )
        ( string_push_int nm nt )
        : s score ? soft `if (e < n_expert) { sco = LD(logits, p * n_expert + e); }
float mx = e < n_expert ? sco : -1e30f;
for (int m = 16; m > 0; m >>= 1) { mx = fmaxf(mx, SHFL_XOR(mx, m)); }
if ((tid & 31) == 0) { ST(rv, tid >> 5, mx); }
SYNC();
mx = LD(rv, 0);
for (int w = 1; w < 8; w++) { mx = fmaxf(mx, LD(rv, w)); }
float ex = e < n_expert ? expf(sco - mx) : 0.0f;
ST(sm, tid, ex);
SYNC();
float su = 0.0f;
if (tid < 32) {
    su = ((LD(sm, tid) + LD(sm, tid + 128)) + (LD(sm, tid + 64) + LD(sm, tid + 192)))
        + ((LD(sm, tid + 32) + LD(sm, tid + 160)) + (LD(sm, tid + 96) + LD(sm, tid + 224)));
}
for (int m = 16; m > 0; m >>= 1) { su += SHFL_XOR(su, m); }
if (tid == 0) { ST(rv, 0, su); }
SYNC();
su = LD(rv, 0);
SYNC();
if (e < n_expert) {
    sco = ex / su;
` `if (e < n_expert) {
    sco = 1.0f / (1.0f + expf(-LD(logits, p * n_expert + e)));
`
        : String body ( string_replace ( string_from `SHARED_F(rv, 32);
SHARED_F(ri, 32);
SHARED_F(cs, 32);
SHARED_L(ci, 32);
long long p = bid;
int e = (int)tid;
int nw = (int)((n_expert + 31) / 32);
float sco = 0.0f;
float b = -3e38f;
@SCORE    b = sco + LD(bias, boff + e);
    if (!(b == b)) { b = -3e38f; }
}
for (int r = 0; r < n_used; r++) {
    float a = b;
    float ai = (float)e;
    for (int m = 16; m > 0; m >>= 1) {
        float oa = SHFL_XOR(a, m);
        float oi = SHFL_XOR(ai, m);
        if (oa > a || (oa == a && oi < ai)) { a = oa; ai = oi; }
    }
    if ((tid & 31) == 0) { ST(rv, tid >> 5, a); ST(ri, tid >> 5, ai); }
    SYNC();
    float ba = -2e38f;
    float bi = -1.0f;
    for (int w = 0; w < nw; w++) { if (LD(rv, w) > ba) { ba = LD(rv, w); bi = LD(ri, w); } }
    if (bi < 0.0f) { if (tid == 0) { ST(ci, r, -1); ST(cs, r, 0.0f); } }
    else if (e == (int)bi) { ST(ci, r, e); ST(cs, r, sco); b = -3e38f; }
    SYNC();
}
if (tid < n_used) {
    float wsum = 0.0f;
    for (int q = 0; q < n_used; q++) { if (LD(ci, q) >= 0) { wsum += LD(cs, q); } }
    long long ce = LD(ci, tid);
    float w = LD(cs, tid);
    if (norm != 0) { w = w / (wsum + 1e-20f); }
    w *= (float)scale;
    if (ce >= 0) { w *= LD(escale, boff + ce); }
    ST(expid, p * n_used + tid, (ce >= 0) ? ce : 0);
    ST(wts, p * n_used + tid, w);
}` ) `@SCORE` score )
        : String text ( string_from ? soft `SHARED_F(sm, 256);
` `` )
        ( string_push_str text ( string_data body ) )
        ^ ( _lk_rec kit c ( string_data nm ) ( string_data text ) count nt plan )
    } {}
    // CUDA, no expert groups, 256 experts at most: a block a position and
    // a thread an expert (one thread walking 256 experts n_used times took
    // 470 µs a layer — most of Qwen4-35B-A3B's decode step). The same
    // choice as the serial form: the n_used best biased scores, of equal
    // ones the lowest index; the weights normalised in the order chosen.
    ? & batched <= n_expert 256 {
        ^ ( _lk_rec kit c `nl_moe_route_b` `SHARED_F(sc, 256);
SHARED_F(bs, 256);
SHARED_F(rv, 256);
SHARED_L(ri, 256);
SHARED_L(taken, 256);
SHARED_L(chosen, 32);
long long p = bid;
int e = (int)tid;
bool live = e < n_expert;
long long lg = p * n_expert;
float v = live ? LD(logits, lg + e) : -1e30f;
// (the softmax's max and sum: formed whatever the gating, a uniform
// sequence of barriers; the sigmoid gating ignores them)
ST(rv, e, v);
SYNC();
for (int s = 128; s > 0; s >>= 1) { if (e < s) { ST(rv, e, fmaxf(LD(rv, e), LD(rv, e + s))); } SYNC(); }
float mx = LD(rv, 0);
SYNC();
ST(rv, e, live ? expf(v - mx) : 0.0f);
SYNC();
for (int s = 128; s > 0; s >>= 1) { if (e < s) { ST(rv, e, LD(rv, e) + LD(rv, e + s)); } SYNC(); }
float sum = LD(rv, 0);
SYNC();
float sco = gating == 1 ? expf(v - mx) / sum : 1.0f / (1.0f + expf(-v));
ST(sc, e, live ? sco : 0.0f);
ST(bs, e, live ? sco + LD(bias, boff + e) : -1e30f);
ST(taken, e, live ? 0 : 1);
SYNC();
for (long long r = 0; r < n_used; r++) {
    ST(rv, e, LD(taken, e) == 0 ? LD(bs, e) : -3e38f);
    ST(ri, e, e);
    SYNC();
    for (int s = 128; s > 0; s >>= 1) {
        if (e < s) {
            float a1 = LD(rv, e);
            float a2 = LD(rv, e + s);
            long long i1 = LD(ri, e);
            long long i2 = LD(ri, e + s);
            if (a2 > a1 || (a2 == a1 && i2 < i1)) { ST(rv, e, a2); ST(ri, e, i2); }
        }
        SYNC();
    }
    long long best = LD(rv, 0) > -2e38f ? LD(ri, 0) : -1;
    if (e == 0) { ST(chosen, r, best); }
    if (best >= 0 && e == best) { ST(taken, e, 1); }
    SYNC();
}
// (q, not r: a name the whole block keeps in step stays one — the barrier
// checker reads names, not scopes)
if (e == 0) {
    float wsum = 0.0f;
    for (long long q = 0; q < n_used; q++) { if (LD(chosen, q) >= 0) { wsum += LD(sc, LD(chosen, q)); } }
    for (long long q = 0; q < n_used; q++) {
        long long ce = LD(chosen, q);
        float w = (ce >= 0) ? LD(sc, ce) : 0.0f;
        if (norm != 0) { w = w / (wsum + 1e-20f); }
        w *= (float)scale;
        if (ce >= 0) { w *= LD(escale, boff + ce); }
        ST(expid, p * n_used + q, (ce >= 0) ? ce : 0);
        ST(wts, p * n_used + q, w);
    }
}` count 256 plan )
    } {}
    // CUDA, no expert groups, more experts: the same choice, each of the
    // 256 threads taking every 256th expert, its scores formed as it goes
    // (a launch ~20 % slower than the form above: only where that one
    // cannot go)
    ? batched {
        ^ ( _lk_rec kit c `nl_moe_route_bt` `SHARED_F(rv, 256);
SHARED_L(ri, 256);
SHARED_L(chosen, 32);
long long p = bid;
int t = (int)tid;
long long lg = p * n_expert;
// (the softmax's max and sum: formed whatever the gating, a uniform
// sequence of barriers; the sigmoid gating ignores them)
float mxl = -1e30f;
for (long long e = t; e < n_expert; e += 256) { mxl = fmaxf(mxl, LD(logits, lg + e)); }
ST(rv, t, mxl);
SYNC();
for (int s = 128; s > 0; s >>= 1) { if (t < s) { ST(rv, t, fmaxf(LD(rv, t), LD(rv, t + s))); } SYNC(); }
float mx = LD(rv, 0);
SYNC();
float sml = 0.0f;
for (long long e = t; e < n_expert; e += 256) { sml += expf(LD(logits, lg + e) - mx); }
ST(rv, t, sml);
SYNC();
for (int s = 128; s > 0; s >>= 1) { if (t < s) { ST(rv, t, LD(rv, t) + LD(rv, t + s)); } SYNC(); }
float sum = LD(rv, 0);
SYNC();
for (long long r = 0; r < n_used; r++) {
    // this thread's best untaken expert (ascending: of equal ones the
    // first), then the block's
    float bv = -3e38f;
    long long bi = -1;
    for (long long e = t; e < n_expert; e += 256) {
        long long tk = 0;
        for (long long q = 0; q < r; q++) { if (LD(chosen, q) == e) { tk = 1; } }
        float v = LD(logits, lg + e);
        float b = (gating == 1 ? expf(v - mx) / sum : 1.0f / (1.0f + expf(-v))) + LD(bias, boff + e);
        if (tk == 0 && b > bv) { bv = b; bi = e; }
    }
    ST(rv, t, bv);
    ST(ri, t, bi);
    SYNC();
    for (int s = 128; s > 0; s >>= 1) {
        if (t < s) {
            float a1 = LD(rv, t);
            float a2 = LD(rv, t + s);
            long long i1 = LD(ri, t);
            long long i2 = LD(ri, t + s);
            if (a2 > a1 || (a2 == a1 && i2 >= 0 && (i1 < 0 || i2 < i1))) { ST(rv, t, a2); ST(ri, t, i2); }
        }
        SYNC();
    }
    long long best = LD(rv, 0) > -2e38f ? LD(ri, 0) : -1;
    if (t == 0) { ST(chosen, r, best); }
    SYNC();
}
if (t == 0) {
    float wsum = 0.0f;
    for (long long q = 0; q < n_used; q++) {
        long long ce = LD(chosen, q);
        if (ce >= 0) { float v = LD(logits, lg + ce); wsum += gating == 1 ? expf(v - mx) / sum : 1.0f / (1.0f + expf(-v)); }
    }
    for (long long q = 0; q < n_used; q++) {
        long long ce = LD(chosen, q);
        float v = (ce >= 0) ? LD(logits, lg + ce) : 0.0f;
        float w = (ce >= 0) ? (gating == 1 ? expf(v - mx) / sum : 1.0f / (1.0f + expf(-v))) : 0.0f;
        if (norm != 0) { w = w / (wsum + 1e-20f); }
        w *= (float)scale;
        if (ce >= 0) { w *= LD(escale, boff + ce); }
        ST(expid, p * n_used + q, (ce >= 0) ? ce : 0);
        ST(wts, p * n_used + q, w);
    }
}` count 256 plan )
    } {}
    ? <= n_expert 256 { ^ ( _lk_rec kit c `nl_moe_route` ( __lk_moe_route ) ( gk_grid count 64 ) 64 plan ) } {}
    ^ ( _lk_rec kit c `nl_moe_route_ip` ( __lk_moe_route_ip ) ( gk_grid count 64 ) 64 plan )
}

// Scatter-accumulate the experts' down-projections onto the residual:
// out[pos·dim + d] += Σ_j wts[pos·K+j] · down[(pos·K+j)·dim + d]. One thread
// per (pos, dim); a position's K assignments are contiguous, so no atomics.
@ lk_moe_scatter GpuKit kit GkBuf down GkBuf wts GkBuf out i K i dim i count inout ( Vec GkLaunch ) plan → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `down` down ) ( gk_call_dev_in c `wts` wts ) ( gk_call_dev c `out` out )
    ( gk_call_i64 c `K` K ) ( gk_call_i64 c `dim` dim ) ( gk_call_i64 c `count` count )
    ^ ( _lk_rec kit c `nl_moe_scatter` `if (gid < count * dim) {
    long long pos = gid / dim;
    long long d = gid % dim;
    float acc = 0.0f;
    for (long long j = 0; j < K; j++) {
        long long a = pos * K + j;
        acc += LD(wts, a) * LD(down, a * dim + d);
    }
    ST(out, pos * dim + d, LD(out, pos * dim + d) + acc);
}` ( gk_grid * count dim 64 ) 64 plan )
}

// The same where some outputs are a second card's: assignment a's is row
// far[a] of `yh` when that is no less than 0 (shelf.nu).
@ lk_moe_scatter_far GpuKit kit GkBuf down GkBuf yh GkBuf far GkBuf wts GkBuf out i K i dim i count inout ( Vec GkLaunch ) plan → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `down` down ) ( gk_call_dev_in c `yh` yh ) ( gk_call_dev_in c `far` far ) ( gk_call_dev_in c `wts` wts ) ( gk_call_dev c `out` out )
    ( gk_call_i64 c `K` K ) ( gk_call_i64 c `dim` dim ) ( gk_call_i64 c `count` count )
    ^ ( _lk_rec kit c `nl_moe_scatter_far` `if (gid < count * dim) {
    long long pos = gid / dim;
    long long d = gid % dim;
    float acc = 0.0f;
    for (long long j = 0; j < K; j++) {
        long long a = pos * K + j;
        long long r = LD(far, a);
        acc += LD(wts, a) * (r < 0 ? LD(down, a * dim + d) : LD(yh, r * dim + d));
    }
    ST(out, pos * dim + d, LD(out, pos * dim + d) + acc);
}` ( gk_grid * count dim 64 ) 64 plan )
}

// ── routed experts through the expert cache, on the device ─────────
//
// A decode step's (a few positions') assignments mapped to the cache's
// slots, so the step replays as graphs: slot[a] = at[boff + expid[a]] — the
// slot holding the expert, -1 when it is not on the device — and ids[a] =
// expid[a]. All three are the host's memory (gk_pinned_buf): it keeps `at`,
// reads the answer once the kernel is over, and puts the slots of what it
// loaded in place of the -1s (model.nu: __lm_xc_step). A thread an
// assignment: each is a read over the bus.
@ lk_moe_slotmap GpuKit kit GkBuf expid GkBuf at i boff GkBuf ids GkBuf slot i nasn inout ( Vec GkLaunch ) plan → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `expid` expid ) ( gk_call_dev_in c `at` at ) ( gk_call_dev c `ids` ids ) ( gk_call_dev c `slot` slot )
    ( gk_call_i64 c `boff` boff ) ( gk_call_i64 c `nasn` nasn )
    ^ ( _lk_rec kit c `nl_moe_slotmap` `if (gid < nasn) {
    long long e = LD(expid, gid);
    ST(ids, gid, e);
    ST(slot, gid, LD(at, boff + e));
}` ( gk_grid nasn 32 ) 32 plan )
}

// … and the experts' input, `nx` values of `x`, into `xh`, memory a second card
// reads (shelf.nu).
@ lk_moe_slotmap_x GpuKit kit GkBuf expid GkBuf at i boff GkBuf ids GkBuf slot i nasn GkBuf x GkBuf xh i nx inout ( Vec GkLaunch ) plan → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `expid` expid ) ( gk_call_dev_in c `at` at ) ( gk_call_dev c `ids` ids ) ( gk_call_dev c `slot` slot )
    ( gk_call_dev_in c `x` x ) ( gk_call_dev c `xh` xh )
    ( gk_call_i64 c `boff` boff ) ( gk_call_i64 c `nasn` nasn ) ( gk_call_i64 c `nx` nx )
    ^ ( _lk_rec kit c `nl_moe_slotmap_x` `if (gid < nasn) {
    long long e = LD(expid, gid);
    ST(ids, gid, e);
    ST(slot, gid, LD(at, boff + e));
}
if (gid < nx) { ST(xh, gid, LD(x, gid)); }` ( gk_grid ? > nasn nx nasn nx 32 ) 32 plan )
}

// What a second card is asked: for assignment j < n the expert `q[j]` and its
// row q[qn + j] of `xh`, both to the card.
@ lk_shelf_in GpuKit kit GkBuf xh GkBuf q GkBuf x GkBuf ex i d i qn i n inout ( Vec GkLaunch ) plan → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `xh` xh ) ( gk_call_dev_in c `q` q ) ( gk_call_dev c `x` x ) ( gk_call_dev c `ex` ex )
    ( gk_call_i64 c `d` d ) ( gk_call_i64 c `qn` qn ) ( gk_call_i64 c `n` n )
    ^ ( _lk_rec kit c `nl_shelf_in` `if (gid < n * d) { ST(x, gid, LD(xh, LD(q, qn + gid / d) * d + gid % d)); }
if (gid < n) { ST(ex, gid, LD(q, gid)); }` ( gk_grid * n d 64 ) 64 plan )
}

// … and where each one's down projection is (`down`, a value an expert as `at`
// has: downkern.nu), into `dslot`.
@ lk_moe_slotmap_d GpuKit kit GkBuf expid GkBuf at GkBuf down i boff GkBuf ids GkBuf slot GkBuf dslot i nasn inout ( Vec GkLaunch ) plan → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `expid` expid ) ( gk_call_dev_in c `at` at ) ( gk_call_dev_in c `down` down ) ( gk_call_dev c `ids` ids )
    ( gk_call_dev c `slot` slot ) ( gk_call_dev c `dslot` dslot ) ( gk_call_i64 c `boff` boff ) ( gk_call_i64 c `nasn` nasn )
    ^ ( _lk_rec kit c `nl_moe_slotmap_d` `if (gid < nasn) {
    long long e = LD(expid, gid);
    ST(ids, gid, e);
    ST(slot, gid, LD(at, boff + e));
    ST(dslot, gid, LD(down, boff + e));
}` ( gk_grid nasn 32 ) 32 plan )
}

// y ← x, n integers (either side may be the host's memory).
@ lk_copy_i GpuKit kit GkBuf x GkBuf y i n inout ( Vec GkLaunch ) plan → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `x` x ) ( gk_call_dev c `y` y ) ( gk_call_i64 c `n` n )
    ^ ( _lk_rec kit c `nl_copy_i` `if (gid < n) { ST(y, gid, LD(x, gid)); }` ( gk_grid n 32 ) 32 plan )
}

// ── Greedy argmax + confidence, on device ──────────────────────────
//
// One position per thread (portable) or per warp (CUDA): the argmax token
// id and its softmax probability (1 / Σ exp(logit − max)), so only count·2
// small values come back instead of count·vocab. `out_id` is an i64 buffer.
// The lowest-index tie-break reproduces the serial first-max argmax.
@ lk_argmax_conf GpuKit kit b warp GkBuf logits GkBuf out_id GkBuf out_prob i vocab i count inout ( Vec GkLaunch ) plan → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `logits` logits ) ( gk_call_dev c `out_id` out_id ) ( gk_call_dev c `out_prob` out_prob )
    ( gk_call_i64 c `vocab` vocab ) ( gk_call_i64 c `count` count )
    ? warp {
        // a block of 1024 a row, one pass: each thread keeps its running
        // max, the index of its first max and Σ exp(logit − max) rescaled
        // as the max grows (online softmax); warps then the block fold the
        // triples. (A warp a row, two passes: ~850 µs over a 248k vocabulary.)
        ^ ( _lk_rec kit c `nl_argmax_conf_b` `SHARED_F(smx, 32);
SHARED_F(ssum, 32);
SHARED_L(sarg, 32);
long long row = bid;
long long lane = tid & 31;
long long wv = tid >> 5;
long long lg = row * vocab;
float mx = -1e30f;
float sum = 0.0f;
long long arg = 2147483647;
for (long long v = tid; v < vocab; v += 1024) {
    float xv = LD(logits, lg + v);
    if (xv > mx) { sum = sum * expf(mx - xv) + 1.0f; mx = xv; arg = v; } else { sum += expf(xv - mx); }
}
for (int off = 16; off > 0; off >>= 1) {
    float omx = SHFL_XOR(mx, off);
    float osum = SHFL_XOR(sum, off);
    long long oarg = SHFL_XOR(arg, off);
    float nm = omx > mx ? omx : mx;
    sum = sum * expf(mx - nm) + osum * expf(omx - nm);
    if (omx > mx || (omx == mx && oarg < arg)) { arg = oarg; }
    mx = nm;
}
if (lane == 0) { ST(smx, wv, mx); ST(ssum, wv, sum); ST(sarg, wv, arg); }
SYNC();
if (wv == 0) {
    mx = LD(smx, lane);
    sum = LD(ssum, lane);
    arg = LD(sarg, lane);
}
for (int off = 16; off > 0; off >>= 1) {
    float omx = SHFL_XOR(mx, off);
    float osum = SHFL_XOR(sum, off);
    long long oarg = SHFL_XOR(arg, off);
    float nm = omx > mx ? omx : mx;
    sum = sum * expf(mx - nm) + osum * expf(omx - nm);
    if (omx > mx || (omx == mx && oarg < arg)) { arg = oarg; }
    mx = nm;
}
if (tid == 0) {
    ST(out_id, row, (arg == 2147483647) ? 0 : arg);
    ST(out_prob, row, 1.0f / sum);
}` count 1024 plan )
    } {}
    ^ ( _lk_rec kit c `nl_argmax_conf` `if (gid < count) {
    long long lg = gid * vocab;
    float mx = -1e30f;
    long long arg = 0;
    for (long long v = 0; v < vocab; v++) {
        float xv = LD(logits, lg + v);
        if (xv > mx) { mx = xv; arg = v; }
    }
    float sum = 0.0f;
    for (long long v = 0; v < vocab; v++) { sum += expf(LD(logits, lg + v) - mx); }
    ST(out_id, gid, arg);
    ST(out_prob, gid, 1.0f / sum);
}` ( gk_grid count 64 ) 64 plan )
}

// Top-k over each row's logits, on the device: `k` (id, logit) pairs a row,
// best first — equal logits in id order — so the pairs are exactly the
// candidates the host's insertion run would keep (sample.nu's top-k), without
// downloading count·vocab floats. After p picks the picked set is the top-p
// by (logit desc, id asc), so the next pick is the best logit strictly after
// the last picked one in that order: a threshold filter, no exclusion list.
// `out_id` / `out_val` hold count·k pairs, row-major; a row that runs out of
// candidates writes id -1 from that pick on. A row holding a NaN logit writes
// id -2 in its first slot instead: the host's insertion run keeps NaN
// candidates in its own order, which this skip-NaN pick does not reproduce,
// so the host samples such a row itself (llm_topk_nan, spec.nu's branches).
@ lk_topk GpuKit kit b warp GkBuf logits GkBuf out_id GkBuf out_val i vocab i count i k inout ( Vec GkLaunch ) plan → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `logits` logits ) ( gk_call_dev c `out_id` out_id ) ( gk_call_dev c `out_val` out_val )
    ( gk_call_i64 c `vocab` vocab ) ( gk_call_i64 c `count` count ) ( gk_call_i64 c `k` k )
    ? warp {
        // a block of 1024 a row: each thread keeps its best candidate over
        // its strided share (arg -1: none yet), the warps then the block fold
        // the (logit, id) pairs; the block's best is written out and becomes
        // the next pick's threshold, broadcast through shared memory.
        ^ ( _lk_rec kit c `nl_topk_b` `SHARED_F(smx, 32);
SHARED_L(sarg, 32);
SHARED_L(snan, 32);
SHARED_F(slastv, 1);
SHARED_L(slastid, 1);
long long row = bid;
long long lane = tid & 31;
long long wv = tid >> 5;
long long lg = row * vocab;
float lastv = 0.0f;
long long lastid = -1;
int saw = 0;
for (long long pick = 0; pick < k; pick++) {
    float mx = 0.0f;
    long long arg = -1;
    for (long long v = tid; v < vocab; v += 1024) {
        float xv = LD(logits, lg + v);
        if (isnan(xv)) { saw = 1; } else {
            if (pick == 0 || (lastid >= 0 && (xv < lastv || (xv == lastv && v > lastid)))) {
                if (arg < 0 || xv > mx || (xv == mx && v < arg)) {
                    mx = xv;
                    arg = v;
                }
            }
        }
    }
    for (int off = 16; off > 0; off >>= 1) {
        float omx = SHFL_XOR(mx, off);
        long long oarg = SHFL_XOR(arg, off);
        int osaw = SHFL_XOR(saw, off);
        if (oarg >= 0 && (arg < 0 || omx > mx || (omx == mx && oarg < arg))) {
            mx = omx;
            arg = oarg;
        }
        saw |= osaw;
    }
    if (lane == 0) {
        ST(smx, wv, mx);
        ST(sarg, wv, arg);
        ST(snan, wv, saw);
    }
    SYNC();
    if (wv == 0) {
        mx = LD(smx, lane);
        arg = LD(sarg, lane);
        saw = (int)LD(snan, lane);
    }
    for (int off = 16; off > 0; off >>= 1) {
        float omx = SHFL_XOR(mx, off);
        long long oarg = SHFL_XOR(arg, off);
        int osaw = SHFL_XOR(saw, off);
        if (oarg >= 0 && (arg < 0 || omx > mx || (omx == mx && oarg < arg))) {
            mx = omx;
            arg = oarg;
        }
        saw |= osaw;
    }
    if (tid == 0) {
        ST(out_id, row * k + pick, (pick == 0 && saw) ? -2 : arg);
        ST(out_val, row * k + pick, mx);
        ST(slastv, 0, mx);
        ST(slastid, 0, arg);
    }
    SYNC();
    lastv = LD(slastv, 0);
    lastid = LD(slastid, 0);
}` count 1024 plan )
    } {
        // a thread a row (the CPU backend): the same threshold walk, serially.
        ^ ( _lk_rec kit c `nl_topk` `if (gid < count) {
    long long lg = gid * vocab;
    float lastv = 0.0f;
    long long lastid = -1;
    int saw = 0;
    for (long long pick = 0; pick < k; pick++) {
        float mx = 0.0f;
        long long arg = -1;
        for (long long v = 0; v < vocab; v++) {
            float xv = LD(logits, lg + v);
            if (isnan(xv)) { saw = 1; } else {
                if (pick == 0 || (lastid >= 0 && (xv < lastv || (xv == lastv && v > lastid)))) {
                    if (arg < 0 || xv > mx || (xv == mx && v < arg)) {
                        mx = xv;
                        arg = v;
                    }
                }
            }
        }
        ST(out_id, gid * k + pick, (pick == 0 && saw) ? -2 : arg);
        ST(out_val, gid * k + pick, mx);
        lastv = mx;
        lastid = arg;
    }
}` ( gk_grid count 64 ) 64 plan )
    }
}

// ── norms, rotations, attention ─────────────────────────────────────

// RMSNorm: a block of 256 threads per row on a GPU — each thread sums the
// squares of every 256th element, then a shared-memory tree folds the 256
// partials. The CPU backend runs threads one after another, so there a
// thread takes a whole row and forms the same 256 partials and the same
// tree in the same order — the same bits on both. (A thread per element,
// each recomputing its row's whole sum, was O(n²) a row: 56 µs for one
// 5120-wide norm, a tenth of a 27B model's decode step.) gemma's RMSNorm
// is documented as `x * inv * (1 + w)`, but the GGUF converter folds that
// +1 into the stored weights, so this is the plain form for every
// architecture. `y` must not be `x`.
@ lk_rmsnorm GpuKit kit GkBuf x GkBuf w GkBuf y i n f eps i batch inout ( Vec GkLaunch ) plan → b {
    ^ ( lk_rmsnorm_s kit x n w y n n eps batch plan )
}

// The same over rows that sit `xs` floats apart in x and `ys` apart in y:
// MLA norms the first kv_lora_rank values of each [latent | k_rope] row.
@ lk_rmsnorm_s GpuKit kit GkBuf x i xs GkBuf w GkBuf y i ys i n f eps i batch inout ( Vec GkLaunch ) plan → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `x` x ) ( gk_call_dev_in c `w` w ) ( gk_call_dev c `y` y )
    ( gk_call_i64 c `n` n ) ( gk_call_f64 c `eps` eps ) ( gk_call_i64 c `batch` batch )
    ( gk_call_i64 c `xs` xs ) ( gk_call_i64 c `ys` ys )
    ? != 0 ( nurl_str_eq ( gk_backend kit ) `cpu` ) {
        ^ ( _lk_rec kit c `nl_rmsnorm_r2` `LOCAL_F(pt, 256);
if (gid < batch) {
    for (int t = 0; t < 256; t++) {
        float ss = 0.0f;
        for (long long j = t; j < n; j += 256) { float v = LD(x, gid * xs + j); ss += v * v; }
        ST(pt, t, ss);
    }
    for (int s = 128; s > 0; s >>= 1) {
        for (int t = 0; t < s; t++) { ST(pt, t, LD(pt, t) + LD(pt, t + s)); }
    }
    float inv = rsqrtf(LD(pt, 0) / n + (float)eps);
    for (long long i = 0; i < n; i++) { ST(y, gid * ys + i, LD(x, gid * xs + i) * inv * LD(w, i)); }
}` ( gk_grid batch 64 ) 64 plan )
    } {}
    // a long row (a hidden state): 1024 threads, the sum by warp shuffles
    // and one round through shared memory — two barriers, not eight
    ? > n 2048 {
        ^ ( _lk_rec kit c `nl_rmsnorm_k` `SHARED_F(red, 32);
long long row = bid;
float ss = 0.0f;
for (long long j = tid; j < n; j += 1024) { float v = LD(x, row * xs + j); ss += v * v; }
for (int m = 16; m > 0; m >>= 1) { ss += SHFL_XOR(ss, m); }
if ((tid & 31) == 0) { ST(red, tid >> 5, ss); }
SYNC();
float tot = LD(red, tid & 31);
for (int m = 16; m > 0; m >>= 1) { tot += SHFL_XOR(tot, m); }
float inv = rsqrtf(tot / n + (float)eps);
for (long long i = tid; i < n; i += 1024) { ST(y, row * ys + i, LD(x, row * xs + i) * inv * LD(w, i)); }` batch 1024 plan )
    } {}
    ^ ( _lk_rec kit c `nl_rmsnorm_b` `SHARED_F(red, 256);
long long row = bid;
float ss = 0.0f;
for (long long j = tid; j < n; j += 256) { float v = LD(x, row * xs + j); ss += v * v; }
ST(red, tid, ss);
SYNC();
for (int s = 128; s > 0; s >>= 1) {
    if (tid < s) { ST(red, tid, LD(red, tid) + LD(red, tid + s)); }
    SYNC();
}
float inv = rsqrtf(LD(red, 0) / n + (float)eps);
for (long long i = tid; i < n; i += 256) { ST(y, row * ys + i, LD(x, row * xs + i) * inv * LD(w, i)); }` batch 256 plan )
}

// LayerNorm with weight and bias, one row of n per batch element: the DSA
// indexer's norms, a vision tower's. The mean and the variance are sums from
// the first element to the last. On CUDA a block of 256 threads takes a row:
// all read it into shared memory, one adds it up there — each sum waits for
// the last, but not for global memory — and all write it: the same bits as a
// thread a row, which is what the CPU backend and a longer row get.
: i LN_ROW_MAX 4096

@ lk_layernorm GpuKit kit GkBuf x GkBuf w GkBuf bias GkBuf y i n f eps i batch inout ( Vec GkLaunch ) plan → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `x` x ) ( gk_call_dev_in c `w` w ) ( gk_call_dev_in c `bias` bias ) ( gk_call_dev c `y` y )
    ( gk_call_i64 c `n` n ) ( gk_call_f64 c `eps` eps ) ( gk_call_i64 c `batch` batch )
    ? & & != 0 ( nurl_str_eq ( gk_backend kit ) `cuda` ) > n 64 <= n LN_ROW_MAX {
        ^ ( _lk_rec kit c `nl_layernorm_b` `SHARED_F(xs, 4096);
SHARED_F(ms, 2);
WIN(xr, x, bid * n, n);
WIN(wr, w, 0, n);
WIN(br, bias, 0, n);
WIN(yr, y, bid * n, n);
for (int i = (int)tid; i < LEN(xr); i += 256) { ST(xs, i, LD(xr, i)); }
SYNC();
if (tid == 0) {
    float mean = 0.0f;
    for (int j = 0; j < LEN(xr); j++) { mean += LD(xs, j); }
    mean = mean / n;
    float var = 0.0f;
    for (int j = 0; j < LEN(xr); j++) { float d = LD(xs, j) - mean; var += d * d; }
    ST(ms, 0, mean);
    ST(ms, 1, rsqrtf(var / n + (float)eps));
}
SYNC();
float mean = LD(ms, 0);
float inv = LD(ms, 1);
for (int i = (int)tid; i < LEN(xr) && i < LEN(wr) && i < LEN(br) && i < LEN(yr); i += 256) {
    ST(yr, i, (LD(xs, i) - mean) * inv * LD(wr, i) + LD(br, i));
}` batch 256 plan )
    } {}
    ^ ( _lk_rec kit c `nl_layernorm` `if (gid < batch) {
    WIN(xr, x, gid * n, n);
    WIN(wr, w, 0, n);
    WIN(br, bias, 0, n);
    WIN(yr, y, gid * n, n);
    float mean = 0.0f;
    for (int j = 0; j < LEN(xr); j++) { mean += LD(xr, j); }
    mean = mean / n;
    float var = 0.0f;
    for (int j = 0; j < LEN(xr); j++) { float d = LD(xr, j) - mean; var += d * d; }
    float inv = rsqrtf(var / n + (float)eps);
    for (int i = 0; i < LEN(xr) && i < LEN(wr) && i < LEN(br) && i < LEN(yr); i++) {
        ST(yr, i, (LD(xr, i) - mean) * inv * LD(wr, i) + LD(br, i));
    }
}` ( gk_grid batch 64 ) 64 plan )
}

// Rotary embedding of `rd` dims of every head, starting `roff` dims into
// the head, at position pos0+b for batch element b. style 0 = ggml NORM
// (llama: adjacent pairs 2j, 2j+1), 1 = NEOX (qwen2, phi, …: the halves j,
// j + rd/2). Feeding a model the wrong one still runs and still produces
// fluent-looking garbage, which is why the architecture selects it rather
// than a heuristic. `roff` is 0 everywhere but MLA, whose rotary part sits
// after the latent in a [latent | rope] head.
@ lk_rope GpuKit kit GkBuf x i nh i hd i roff i rd i pos0 f base i style i batch inout ( Vec GkLaunch ) plan → b {
    ^ ( lk_rope_ff kit x nh hd roff rd pos0 base style ( gk_buf_none GK_F32 ) batch plan )
}

// The same with per-pair frequency factors `ff` (rd / 2 floats, when it is
// a buffer): pair j turns at θ = pos·base^(−2j/rd) / ff[j] — llama3's
// rope_freqs, and gemma4's proportional RoPE, whose full-attention layers
// rotate only the first quarter of the pairs (the rest have a factor of
// 1e30: θ ≈ 0, the pair passes through).
@ lk_rope_ff GpuKit kit GkBuf x i nh i hd i roff i rd i pos0 f base i style GkBuf ff i batch inout ( Vec GkLaunch ) plan → b {
    : b use_ff ( gk_buf_ok ff )
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev c `x` x )
    ? use_ff { ( gk_call_dev_in c `ff` ff ) } {}
    ( gk_call_i64 c `nh` nh ) ( gk_call_i64 c `hd` hd ) ( gk_call_i64 c `rd` rd )
    : String ppos ( _lk_pscalar c `pos0` pos0 0 1 )
    ( gk_call_f64 c `base` base ) ( gk_call_i64 c `batch` batch ) ( gk_call_i64 c `roff` roff )
    : i total * * nh / rd 2 batch
    : s pair ? == style 1 `long long v0 = base0 + h * hd + roff + j;
    long long v1 = v0 + pairs;` `long long v0 = base0 + h * hd + roff + 2 * j;
    long long v1 = v0 + 1;`
    : ~ String body ( string_from `long long pairs = rd / 2;
if (gid < nh * pairs * batch) {
    long long b = gid / (nh * pairs);
    long long p = gid % (nh * pairs);
    long long base0 = b * nh * hd;
    long long pos = pos0 + b;
    long long h = p / pairs;
    long long j = p % pairs;
    float theta = pos * powf((float)base, -2.0f * j / rd)` )
    ? use_ff { ( string_push_str body ` / LD(ff, j)` ) } {}
    ( string_push_str body `;
    float cs = cosf(theta);
    float sn = sinf(theta);
    ` )
    ( string_push_str body pair )
    ( string_push_str body `
    float a0 = LD(x, v0);
    float a1 = LD(x, v1);
    ST(x, v0, a0 * cs - a1 * sn);
    ST(x, v1, a0 * sn + a1 * cs);
}` )
    : String pb2 ( string_concat ppos body )
    ^ ( _lk_rec kit c ? use_ff ? == style 1 `nl_rope_neox_ff` `nl_rope_ff` ? == style 1 `nl_rope_neox` `nl_rope` ( string_data pb2 ) ( gk_grid total 256 ) 256 plan )
}

// M-RoPE (Qwen-VL's interleaved form), NEOX pairs: batch element b is
// cache row pos0 + b, whose three rotary positions (time, row, column) are
// rt[3·(pos0 + b) …]; pair j turns with the row's when j % 3 is 1 and
// j < 3·s1, the column's when j % 3 is 2 and j < 3·s2, else the time's —
// ggml's IMROPE sectors (s0 + s1 + s2 = rd / 2). For text the three are
// one number and this is lk_rope's NEOX rotation, float for float.
@ lk_rope_mt GpuKit kit GkBuf x i nh i hd i rd i pos0 f base GkBuf rt i s0 i s1 i s2 i batch inout ( Vec GkLaunch ) plan → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev c `x` x ) ( gk_call_dev_in c `rt` rt )
    ( gk_call_i64 c `nh` nh ) ( gk_call_i64 c `hd` hd ) ( gk_call_i64 c `rd` rd )
    : String ppos ( _lk_pscalar c `pos0` pos0 0 1 )
    ( gk_call_f64 c `base` base ) ( gk_call_i64 c `batch` batch )
    ( gk_call_i64 c `s0` s0 ) ( gk_call_i64 c `s1` s1 ) ( gk_call_i64 c `s2` s2 )
    : i total * * nh / rd 2 batch
    : String body ( string_from `long long pairs = rd / 2;
if (gid < nh * pairs * batch) {
    long long b = gid / (nh * pairs);
    long long p = gid % (nh * pairs);
    long long h = p / pairs;
    long long j = p % pairs;
    long long sector = j % (s0 + s1 + s2);
    long long sec = 0;
    if (sector % 3 == 1 && sector < 3 * s1) { sec = 1; }
    if (sector % 3 == 2 && sector < 3 * s2) { sec = 2; }
    float pos = LD(rt, (pos0 + b) * 3 + sec);
    float theta = pos * powf((float)base, -2.0f * j / rd);
    float cs = cosf(theta);
    float sn = sinf(theta);
    long long v0 = b * nh * hd + h * hd + j;
    long long v1 = v0 + pairs;
    float a0 = LD(x, v0);
    float a1 = LD(x, v1);
    ST(x, v0, a0 * cs - a1 * sn);
    ST(x, v1, a0 * sn + a1 * cs);
}` )
    : String pb2 ( string_concat ppos body )
    ^ ( _lk_rec kit c `nl_rope_mt` ( string_data pb2 ) ( gk_grid total 256 ) 256 plan )
}

// Attention, two passes: one thread per (position, head, cache row) for the
// raw score, then the softmax over the row's scores and the value-weighted
// sum, a thread per (position, head, head-dim). `coop` (a backend whose
// block barrier is cheap — a GPU): a block per (position, head) shares
// the weights through shared memory; otherwise every thread walks its own
// row (the CPU backend runs a barrier's threads as fibers).
// `qscale` is the query scale (1/sqrt(head_dim) for llama; gemma states its
// own). `window` > 0 is a sliding window: a query attends its last
// `window` keys, its own among them — HF's key > query − window (gemma3 on
// five layers of six). `causal` 1:
// batch element b attends its own window, npos0 + b cache rows
// (autoregressive decode); 0: every element attends the same npos0 rows
// (block diffusion). GQA: query head h reads kv head h/(nh/nkv). Appends two
// launches; npos0 is a scalar of both (lk_set).
// `use_sel` 1: a key is attended only where sel[b·maxpos + t] is nonzero —
// DeepSeek sparse attention's top-k selection (lk_dsa_select), the same
// rows for every head. An unselected key's score is -1e30, so its weight
// is exactly 0. With use_sel 0, `sel` is never read.
@ lk_attn GpuKit kit b coop GkBuf q GkBuf kc GkBuf vc GkBuf out GkBuf sc GkBuf sel i use_sel i nh i nkv i hd i npos0 i batch i maxpos f qscale i window i causal inout ( Vec GkLaunch ) plan → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `q` q ) ( gk_call_dev_in c `K` kc ) ( gk_call_dev c `scores` sc ) ( gk_call_dev_in c `sel` sel )
    ( gk_call_i64 c `nh` nh ) ( gk_call_i64 c `nkv` nkv ) ( gk_call_i64 c `hd` hd ) ( gk_call_i64 c `npos0` npos0 )
    ( gk_call_i64 c `batch` batch ) ( gk_call_i64 c `maxpos` maxpos ) ( gk_call_f64 c `qscale` qscale )
    ( gk_call_i64 c `window` window ) ( gk_call_i64 c `causal` causal ) ( gk_call_i64 c `use_sel` use_sel )
    // (the CPU backend: a thread per (position, head) walks its cache rows
    // — the same dots, without a thread and its index arithmetic per row)
    : b sc_ok ? coop T ( _lk_rec kit c `nl_attn_sc_r` `if (gid < nh * batch) {
    long long h = gid % nh;
    long long b = gid / nh;
    long long npos = causal != 0 ? npos0 + b : npos0;
    long long lo = (window > 0 && npos - window > 0) ? (npos - window) : 0;
    long long hi = npos < maxpos ? npos : maxpos;
    long long kvdim = nkv * hd;
    long long kh = h / (nh / nkv);
    WIN(qr, q, b * nh * hd + h * hd, hd);
    WIN(sr, scores, gid * maxpos + lo, hi - lo);
    for (int u = 0; u < LEN(sr); u++) {
        WIN(kr, K, (lo + u) * kvdim + kh * hd, hd);
        float d = 0.0f;
        for (int j = 0; j < LEN(qr) && j < LEN(kr); j++) { d += LD(qr, j) * LD(kr, j); }
        if (use_sel != 0 && LD(sel, b * maxpos + lo + u) == 0.0f) { ST(sr, u, -1e30f); } else { ST(sr, u, d * (float)qscale); }
    }
}` ( gk_grid * nh batch 64 ) 64 plan )
    ? sc_ok {} { ^ F }
    : b sc2 ? coop ( _lk_rec kit c `nl_attn_sc` `long long total = nh * batch * maxpos;
if (gid < total) {
    long long t = gid % maxpos;
    long long hb = gid / maxpos;
    long long h = hb % nh;
    long long b = hb / nh;
    long long npos = causal != 0 ? npos0 + b : npos0;
    long long lo = (window > 0 && npos - window > 0) ? (npos - window) : 0;
    if (t < npos && t >= lo) {
        long long kvdim = nkv * hd;
        long long kh = h / (nh / nkv);
        WIN(qr, q, b * nh * hd + h * hd, hd);
        WIN(kr, K, t * kvdim + kh * hd, hd);
        float d = 0.0f;
        for (int j = 0; j < LEN(qr) && j < LEN(kr); j++) { d += LD(qr, j) * LD(kr, j); }
        if (use_sel != 0 && LD(sel, b * maxpos + t) == 0.0f) { d = -1e30f; } else { d = d * (float)qscale; }
        ST(scores, hb * maxpos + t, d);
    }
}` ( gk_grid * * nh batch maxpos 256 ) 256 plan ) T
    ? sc2 {} { ^ F }
    : ~ GkCall c2 ( gk_call_new )
    ( gk_call_dev_in c2 `V` vc ) ( gk_call_dev_in c2 `scores` sc ) ( gk_call_dev c2 `out` out )
    ( gk_call_i64 c2 `nh` nh ) ( gk_call_i64 c2 `nkv` nkv ) ( gk_call_i64 c2 `hd` hd ) ( gk_call_i64 c2 `npos0` npos0 )
    ( gk_call_i64 c2 `batch` batch ) ( gk_call_i64 c2 `maxpos` maxpos ) ( gk_call_i64 c2 `window` window ) ( gk_call_i64 c2 `causal` causal )
    ? coop {} {
        ^ ( _lk_rec kit c2 `nl_attn_out_t` `if (gid < nh * batch * hd) {
    long long d = gid % hd;
    long long hb = gid / hd;
    long long h = hb % nh;
    long long b = hb / nh;
    long long npos = causal != 0 ? npos0 + b : npos0;
    long long lo = (window > 0 && npos - window > 0) ? (npos - window) : 0;
    long long kvdim = nkv * hd;
    long long kh = h / (nh / nkv);
    WIN(sr, scores, hb * maxpos + lo, npos - lo);
    WINS(vc, V, lo * kvdim + kh * hd + d, npos - lo, kvdim);
    float mx = -1e30f;
    for (int t = 0; t < LEN(sr); t++) { if (LD(sr, t) > mx) { mx = LD(sr, t); } }
    float sum = 0.0f;
    float acc = 0.0f;
    for (int t = 0; t < LEN(sr) && t < LEN(vc); t++) {
        float p = expf(LD(sr, t) - mx);
        sum += p;
        acc += p * LD(vc, t);
    }
    ST(out, b * nh * hd + h * hd + d, acc / sum);
}` ( gk_grid * * nh batch hd 256 ) 256 plan )
    }
    // One block of hd threads per (element, head), a thread per head dim:
    // the block's max through shared memory (a max is exact, so in any
    // order), then each weight computed once into a shared tile and summed
    // by every thread in position order — the bits of one thread looping
    // over every position, without each of hd threads recomputing every
    // weight.
    ^ ( _lk_rec kit c2 `nl_attn_out` `SHARED_F(pw, 256);
SHARED_F(red, 1024);
long long h = bid % nh;
long long b = bid / nh;
long long npos = causal != 0 ? npos0 + b : npos0;
long long lo = (window > 0 && npos - window > 0) ? (npos - window) : 0;
long long kvdim = nkv * hd;
long long kh = h / (nh / nkv);
long long s0 = bid * maxpos;
float pm = -1e30f;
for (long long t = lo + tid; t < npos; t += bdim) { float sv = LD(scores, s0 + t); if (sv > pm) { pm = sv; } }
ST(red, tid, pm);
SYNC();
float mx = -1e30f;
for (int u = 0; u < bdim; u++) { if (LD(red, u) > mx) { mx = LD(red, u); } }
float sum = 0.0f;
float acc = 0.0f;
for (long long t0 = lo; t0 < npos; t0 += 256) {
    SYNC();
    for (long long u = tid; u < 256; u += bdim) {
        if (t0 + u < npos) { ST(pw, u, expf(LD(scores, s0 + t0 + u) - mx)); }
    }
    SYNC();
    WINS(vt, V, t0 * kvdim + kh * hd + tid, npos - t0 < 256 ? npos - t0 : 256, kvdim);
    for (int u = 0; u < LEN(vt); u++) {
        float p = LD(pw, u);
        sum += p;
        acc += p * LD(vt, u);
    }
}
ST(out, b * nh * hd + h * hd + tid, acc / sum);` * nh batch hd plan )
}

// ── flash attention over an f16 KV cache (CUDA) ─────────────────────
//
// The cache holds each row as f16 pairs in a byte buffer (`kv` bytes =
// 2 · elements); lk_kv_put16 writes `n` f32 values from `src` at element
// `off` (lk_copyat's contract, so a recorded decode step moves it the same
// way).
// (`offw`: off = position · offw — what PRM's position is scaled by)
@ lk_kv_put16 GpuKit kit GkBuf cache GkBuf src i off i offw i n inout ( Vec GkLaunch ) plan → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_bytes c `K` ( gk_bbuf_of cache 0 * 4 ( gk_buf_len cache ) ) ) ( gk_call_dev_in c `src` src )
    : String poff ( _lk_pscalar c `off` off 0 offw )
    ( gk_call_i64 c `n` n )
    : ~ String kb ( string_from `if (gid < n / 2) {
    unsigned int h = HPACK2(LD(src, 2 * gid), LD(src, 2 * gid + 1));
    long long bo = 2 * (off + 2 * gid);
    ST(K, bo, h & 255u);
    ST(K, bo + 1, (h >> 8) & 255u);
    ST(K, bo + 2, (h >> 16) & 255u);
    ST(K, bo + 3, h >> 24);
}` )
    : String kb2 ( string_concat poff kb )
    ^ ( _lk_ew kit c `nl_kv_put16` ( string_data kb2 ) / + n 1 2 plan )
}

// Bytes a cache row of `kvdim` elements takes: f16 pairs (kvt 16); or per
// 32-element group an f16 scale — all of a row's scales first — then its
// quants, 8 bits (kvt 8, q8_0's symmetric code) or 4 (kvt 4, q4: element
// 2i in the low nibble of byte i, value d·(q − 8)). The quants start
// 4-byte aligned, so a lane's eight dims are one or two words.
@ lk_kv_row_bytes i kvt i kvdim → i {
    ? == kvt 8 { ^ + * 2 / kvdim 32 kvdim } {}
    ? == kvt 4 { ^ + * 2 / kvdim 32 / kvdim 2 } {}
    ^ * 2 kvdim
}

// lk_kv_put16's twin for the quantised rows: a thread per 32-element group
// of the n values at element `off` (whole rows of kvdim).
@ lk_kv_putq GpuKit kit i kvt GkBuf cache GkBuf src i off i n i kvdim inout ( Vec GkLaunch ) plan → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_bytes c `K` ( gk_bbuf_of cache 0 * 4 ( gk_buf_len cache ) ) ) ( gk_call_dev_in c `src` src )
    : String poff ( _lk_pscalar c `off` off 0 kvdim )
    ( gk_call_i64 c `n` n ) ( gk_call_i64 c `kvdim` kvdim )
    ( gk_call_i64 c `rowb` ( lk_kv_row_bytes kvt kvdim ) )
    : ~ String o ( string_from `if (gid < n / 32) {
    long long ng = kvdim / 32;
    long long r = gid / ng;
    long long gi = gid % ng;
    long long e0 = gid * 32;
    float amax = 0.0f;
    for (int u = 0; u < 32; u++) { amax = fmaxf(amax, fabsf(LD(src, e0 + u))); }
    long long rb = (off / kvdim + r) * rowb;
` )
    ? == kvt 8 {
        ( string_push_str o `    float d = amax / 127.0f;
    float id = d > 0.0f ? 1.0f / d : 0.0f;
    unsigned int hb = HPACK2(d, 0.0f);
    ST(K, rb + 2 * gi, hb & 255u);
    ST(K, rb + 2 * gi + 1, (hb >> 8) & 255u);
    long long qb = rb + 2 * ng + 32 * gi;
    for (int u = 0; u < 32; u++) {
        int qv = (int)roundf(LD(src, e0 + u) * id);
        qv = qv > 127 ? 127 : (qv < -127 ? -127 : qv);
        ST(K, qb + u, (unsigned int)(qv & 255));
    }
}` )
    } {
        ( string_push_str o `    float d = amax / 7.0f;
    float id = d > 0.0f ? 1.0f / d : 0.0f;
    unsigned int hb = HPACK2(d, 0.0f);
    ST(K, rb + 2 * gi, hb & 255u);
    ST(K, rb + 2 * gi + 1, (hb >> 8) & 255u);
    long long qb = rb + 2 * ng + 16 * gi;
    for (int u = 0; u < 16; u++) {
        int q0 = (int)roundf(LD(src, e0 + 2 * u) * id) + 8;
        int q1 = (int)roundf(LD(src, e0 + 2 * u + 1) * id) + 8;
        q0 = q0 > 15 ? 15 : (q0 < 0 ? 0 : q0);
        q1 = q1 > 15 ? 15 : (q1 < 0 ? 0 : q1);
        ST(K, qb + u, (unsigned int)(q0 | (q1 << 4)));
    }
}` )
    }
    : String o2 ( string_concat poff o )
    ^ ( _lk_ew kit c ? == kvt 8 `nl_kv_putq8` `nl_kv_putq4` ( string_data o2 ) / n 32 plan )
}

// Splits of the key range a (position, kv head) takes: enough warps to fill
// the GPU whatever the batch — a decode step's one position spreads its
// keys over 256 warps a kv head, a prefill chunk's 64 over 16.
@ lk_fattn_splits i batch i nkv → i {
    ( _lk_env )
    : i w * batch nkv
    : ~ i s / g_lk_fa_work ? > w 0 w 1
    ? < s 1 { = s 1 } {}
    ? > s 256 { = s 256 } {}
    ^ s
}

// The warps a KV head's query heads are shared out to: one, unless they are
// more than a lane's registers hold — each keeps hd / 32 dims of its query
// and of its sum — then one for every four (NemoChonk's 16 heads over one
// KV head).
@ __lk_fa_groups i nh i nkv → i {
    : i g / nh nkv
    ^ ? & > g 8 == 0 % g 4 / g 4 1
}

// Do `batch` positions go through the keys together? A few that attend all
// before them (a verification of drafts) read nearly the same rows: once for
// all of them, as many more query heads of a warp, while its registers hold
// them.
@ __lk_fa_shared i batch i nh i nkv i hd → b {
    : i heads * batch / nh nkv
    ^ & & & > batch 1 <= batch 4 == ( __lk_fa_groups nh nkv ) 1 & <= heads 12 <= * heads / hd 32 64
}

// The partial buffer lk_fattn needs, in floats.
@ lk_fattn_part_len i batch i nh i nkv i hd → i {
    : i apart * * * batch nh ( lk_fattn_splits batch * nkv ( __lk_fa_groups nh nkv ) ) + hd 2
    : i shared ? ( __lk_fa_shared batch nh nkv hd ) * * * batch nh ( lk_fattn_splits 1 nkv ) + hd 2 0
    ^ ? > shared apart shared apart
}

// Attention as lk_attn computes it (causal / window / GQA, query scale),
// without the score matrix: a warp (a block of 32) per (position, kv head,
// split of the keys) runs an online softmax over its keys for all g = nh /
// nkv query heads that share the kv head — each lane holds hd / 32 of the
// head dims — and writes (max, sum, unnormalised output); a second launch
// joins the splits. Both launches take `npos0` (lk_set moves it).
@ lk_fattn GpuKit kit i kvt GkBuf q GkBuf kc GkBuf vc GkBuf out GkBuf part i nh i nkv i hd i npos0 i batch f qscale i window i causal inout ( Vec GkLaunch ) plan → b {
    ^ ( __lk_fattn_x kit kvt q kc vc out part nh nkv hd npos0 batch qscale window causal ( gk_buf_none GK_F32 ) 0 plan )
}

// lk_fattn over a per-position key list (Qwen4's QSA): row b of `idx`
// (lmax + 1 floats, lk_qsa_select) holds its count and then the keys
// position b attends — or a count of 0, and the position attends every
// earlier one as lk_fattn does (causal: npos0 + b keys).
@ lk_fattn_sel GpuKit kit i kvt GkBuf q GkBuf kc GkBuf vc GkBuf out GkBuf part i nh i nkv i hd i npos0 i batch f qscale GkBuf idx i lmax inout ( Vec GkLaunch ) plan → b {
    ^ ( __lk_fattn_x kit kvt q kc vc out part nh nkv hd npos0 batch qscale 0 1 idx lmax plan )
}

// Before the turn of a head of position b of several that go together.
@ __lk_fa_turn i b → String {
    : String o ( string_from `    TURN` )
    ( string_push_int o b )
    ( string_push_str o ` ` )
    ^ o
}

// The text up to the end of its loop over the keys, for `batch` positions that
// go together: the splits are of all the keys any of them attends; the loop
// runs over those that all do, and once more over the last few, where each
// position has its turn at the keys before it.
@ __lk_fa_twice String o i batch → String {
    : i at ( nurl_str_find ( string_data o ) `for (long long t = t0; t < t1; t++) {` )
    : ~ String head ( string_replace ( string_substr o 0 at ) `npos = causal != 0 ? npos0 + b : npos0;` `npos = npos0 + batch - 1;` )
    : ~ String all ( string_replace ( string_substr o at - ( string_len o ) at ) `t < t1;` `t < t1 && t < npos0;` )
    : ~ String last ( string_replace ( string_substr o at - ( string_len o ) at ) `long long t = t0;` `long long t = t0 > npos0 ? t0 : npos0;` )
    : ~ i k 0
    ~ < k batch {
        : String turn ( __lk_fa_turn k )
        : String when ( string_from `    if (t < npos0 + ` )
        ( string_push_int when k )
        ( string_push_str when `) ` )
        = all ( string_replace all ( string_data turn ) `    ` )
        = last ( string_replace last ( string_data turn ) ( string_data when ) )
        = k + k 1
    }
    ( string_push_str head ( string_data all ) )
    ( string_push_str head ( string_data last ) )
    ^ head
}

@ __lk_fattn_x GpuKit kit i kvt GkBuf q GkBuf kc GkBuf vc GkBuf out GkBuf part i nh i nkv i hd i npos0 i batch f qscale i window i causal GkBuf idx i lmax inout ( Vec GkLaunch ) plan → b {
    : b sel ( gk_buf_ok idx )
    // (a warp's query heads: a KV head's, or every hg-th part of them)
    : i hg ( __lk_fa_groups nh nkv )
    : i g1 / nh * nkv hg
    // (positions that go together: g1 query heads of each in a warp)
    : b tog & & & ! sel == window 0 != causal 0 ( __lk_fa_shared batch nh nkv hd )
    : i g ? tog * g1 batch g1
    : i dpl / hd 32
    ? | | != * * g1 nkv hg nh != * dpl 32 hd != % dpl 2 0 { ^ F } {}
    // the quantised rows: a lane's dims inside one 32-element group
    ? & != kvt 16 | != % 32 dpl 0 < dpl 4 { ^ F } {}
    : i ns ( lk_fattn_splits ? tog 1 batch * nkv hg )
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `q` q )
    ( gk_call_bytes_in c `K` ( gk_bbuf_of kc 0 * 4 ( gk_buf_len kc ) ) ) ( gk_call_bytes_in c `V` ( gk_bbuf_of vc 0 * 4 ( gk_buf_len vc ) ) )
    ( gk_call_dev c `part` part )
    ( gk_call_i64 c `nh` nh ) ( gk_call_i64 c `nkv` nkv ) ( gk_call_i64 c `hd` hd )
    : String pnp ( _lk_pscalar c `npos0` npos0 1 1 )
    ( gk_call_i64 c `batch` batch ) ( gk_call_f64 c `qscale` qscale ) ( gk_call_i64 c `window` window )
    ( gk_call_i64 c `causal` causal ) ( gk_call_i64 c `nsplit` ns ) ( gk_call_i64 c `minspan` g_lk_fa_span )
    ( gk_call_i64 c `rowb` ( lk_kv_row_bytes kvt * nkv hd ) )
    ? sel { ( gk_call_dev_in c `IDX` idx ) ( gk_call_i64 c `lmax` lmax ) } {}
    : ~ String o ( string_from `long long w = bid;
int lane = (int)tid;
long long s = w % nsplit;
long long bk = w / nsplit;
long long kh = bk % (nkv * HG);
long long kvh = kh / HG;
long long b = bk / (nkv * HG);
long long npos = causal != 0 ? npos0 + b : npos0;
long long lo = (window > 0 && npos - window > 0) ? (npos - window) : 0;
long long span = (npos - lo + nsplit - 1) / nsplit;
span = span < minspan ? minspan : span;
long long t0 = lo + s * span;
long long t1 = t0 + span < npos ? t0 + span : npos;
long long kvdim = nkv * hd;
long long d0 = lane * ` )
    ( string_push_int o dpl ) ( string_push_str o `;
float qs = (float)qscale;
// (a split past the keys does nothing: the join reads only the used ones —
// at a short context most of them, whose q loads and partial stores were
// most of the kernel)
if (t0 < t1) {
` )
    : ~ i j 0
    ~ < j g {
        : ~ i e 0
        ~ < e dpl {
            ( string_push_str o `float q` ) ( string_push_int o j ) ( string_push_str o `_` ) ( string_push_int o e )
            ( string_push_str o ` = LD(q, (b * nh + kh * ` ) ( string_push_int o g1 ) ( string_push_str o ` + ` ) ( string_push_int o + * nh / j g1 % j g1 ) ( string_push_str o `) * hd + d0 + ` ) ( string_push_int o e ) ( string_push_str o `) * qs;
float a` ) ( string_push_int o j ) ( string_push_str o `_` ) ( string_push_int o e ) ( string_push_str o ` = 0.0f;
` )
            = e + e 1
        }
        ( string_push_str o `float m` ) ( string_push_int o j ) ( string_push_str o ` = -1e30f;
float l` ) ( string_push_int o j ) ( string_push_str o ` = 0.0f;
` )
        = j + j 1
    }
    ? == kvt 16 {
        ( string_push_str o `for (long long t = t0; t < t1; t++) {
    long long kb = 2 * (t * kvdim + kvh * hd + d0);
` )
        : ~ i wq 0
        ~ < wq / dpl 2 {
            ( string_push_str o `    unsigned int kw` ) ( string_push_int o wq ) ( string_push_str o ` = LD32(K, kb + ` ) ( string_push_int o * wq 4 ) ( string_push_str o `);
    unsigned int vw` ) ( string_push_int o wq ) ( string_push_str o ` = LD32(V, kb + ` ) ( string_push_int o * wq 4 ) ( string_push_str o `);
    float k` ) ( string_push_int o * wq 2 ) ( string_push_str o ` = F16(kw` ) ( string_push_int o wq ) ( string_push_str o ` & 65535u);
    float k` ) ( string_push_int o + * wq 2 1 ) ( string_push_str o ` = F16(kw` ) ( string_push_int o wq ) ( string_push_str o ` >> 16);
    float v` ) ( string_push_int o * wq 2 ) ( string_push_str o ` = F16(vw` ) ( string_push_int o wq ) ( string_push_str o ` & 65535u);
    float v` ) ( string_push_int o + * wq 2 1 ) ( string_push_str o ` = F16(vw` ) ( string_push_int o wq ) ( string_push_str o ` >> 16);
` )
            = wq + wq 1
        }
    } {
        // group gi of the row (scale at 2·gi), the lane's dims at offset
        // `go` inside it
        ( string_push_str o `long long gi = (kvh * hd + d0) / 32;
long long go = (kvh * hd + d0) % 32;
long long ngr = kvdim / 32;
for (long long t = t0; t < t1; t++) {
    long long rb = t * rowb;
    float kd = F16(LD16(K, rb + 2 * gi));
    float vd = F16(LD16(V, rb + 2 * gi));
` )
        ? == kvt 8 {
            : ~ i wq 0
            ~ < wq / dpl 4 {
                ( string_push_str o `    unsigned int kw` ) ( string_push_int o wq ) ( string_push_str o ` = LD32(K, rb + 2 * ngr + 32 * gi + go + ` ) ( string_push_int o * wq 4 ) ( string_push_str o `);
    unsigned int vw` ) ( string_push_int o wq ) ( string_push_str o ` = LD32(V, rb + 2 * ngr + 32 * gi + go + ` ) ( string_push_int o * wq 4 ) ( string_push_str o `);
` )
                : ~ i bq 0
                ~ < bq 4 {
                    : i e + * wq 4 bq
                    ( string_push_str o `    float k` ) ( string_push_int o e ) ( string_push_str o ` = kd * (float)(signed char)((kw` ) ( string_push_int o wq ) ( string_push_str o ` >> ` ) ( string_push_int o * bq 8 ) ( string_push_str o `) & 255u);
    float v` ) ( string_push_int o e ) ( string_push_str o ` = vd * (float)(signed char)((vw` ) ( string_push_int o wq ) ( string_push_str o ` >> ` ) ( string_push_int o * bq 8 ) ( string_push_str o `) & 255u);
` )
                    = bq + bq 1
                }
                = wq + wq 1
            }
        } {
            // q4: eight dims are four bytes, one word (four dims: a half;
            // sixteen — a 512-wide head — two words)
            ? == dpl 4 {
                ( string_push_str o `    unsigned int kw0 = LD16(K, rb + 2 * ngr + 16 * gi + go / 2);
    unsigned int vw0 = LD16(V, rb + 2 * ngr + 16 * gi + go / 2);
` )
            } {
                : ~ i wq 0
                ~ < wq / dpl 8 {
                    ( string_push_str o `    unsigned int kw` ) ( string_push_int o wq ) ( string_push_str o ` = LD32(K, rb + 2 * ngr + 16 * gi + go / 2 + ` ) ( string_push_int o * 4 wq ) ( string_push_str o `);
    unsigned int vw` ) ( string_push_int o wq ) ( string_push_str o ` = LD32(V, rb + 2 * ngr + 16 * gi + go / 2 + ` ) ( string_push_int o * 4 wq ) ( string_push_str o `);
` )
                    = wq + wq 1
                }
            }
            : ~ i e 0
            ~ < e dpl {
                ( string_push_str o `    float k` ) ( string_push_int o e ) ( string_push_str o ` = kd * (float)((int)((kw` ) ( string_push_int o / e 8 ) ( string_push_str o ` >> ` ) ( string_push_int o * % e 8 4 ) ( string_push_str o `) & 15u) - 8);
    float v` ) ( string_push_int o e ) ( string_push_str o ` = vd * (float)((int)((vw` ) ( string_push_int o / e 8 ) ( string_push_str o ` >> ` ) ( string_push_int o * % e 8 4 ) ( string_push_str o `) & 15u) - 8);
` )
                = e + e 1
            }
        }
    }
    = j 0
    ~ < j g {
        : String js ( string_new ) ( string_push_int js j )
        : s jj ( string_data js )
        ( string_push_str o ? tog ( string_data ( __lk_fa_turn / j g1 ) ) `    ` )
        ( string_push_str o `{
    float sc = ` )
        : ~ i e 0
        ~ < e dpl {
            ? > e 0 { ( string_push_str o ` + ` ) } {}
            ( string_push_str o `q` ) ( string_push_str o jj ) ( string_push_str o `_` ) ( string_push_int o e ) ( string_push_str o ` * k` ) ( string_push_int o e )
            = e + e 1
        }
        ( string_push_str o `;
    for (int mk = 16; mk > 0; mk >>= 1) { sc += SHFL_XOR(sc, mk); }
    float mn = fmaxf(m` ) ( string_push_str o jj ) ( string_push_str o `, sc);
    float cf = expf(m` ) ( string_push_str o jj ) ( string_push_str o ` - mn);
    float pe = expf(sc - mn);
    l` ) ( string_push_str o jj ) ( string_push_str o ` = l` ) ( string_push_str o jj ) ( string_push_str o ` * cf + pe;
    m` ) ( string_push_str o jj ) ( string_push_str o ` = mn;
` )
        = e 0
        ~ < e dpl {
            ( string_push_str o `    a` ) ( string_push_str o jj ) ( string_push_str o `_` ) ( string_push_int o e ) ( string_push_str o ` = a` ) ( string_push_str o jj ) ( string_push_str o `_` ) ( string_push_int o e )
            ( string_push_str o ` * cf + pe * v` ) ( string_push_int o e ) ( string_push_str o `;
` )
            = e + e 1
        }
        ( string_push_str o `    }
` )
        = j + j 1
    }
    ( string_push_str o `}
` )
    ? tog { = o ( __lk_fa_twice o batch ) } {}
    = j 0
    ~ < j g {
        ( string_push_str o `{
    long long pb = ((b * nh + kh * ` ) ( string_push_int o g1 ) ( string_push_str o ` + ` ) ( string_push_int o + * nh / j g1 % j g1 ) ( string_push_str o `) * nsplit + s) * (hd + 2);
    if (lane == 0) { ST(part, pb, m` ) ( string_push_int o j ) ( string_push_str o `); ST(part, pb + 1, l` ) ( string_push_int o j ) ( string_push_str o `); }
` )
        : ~ i e 0
        ~ < e dpl {
            ( string_push_str o `    ST(part, pb + 2 + d0 + ` ) ( string_push_int o e ) ( string_push_str o `, a` ) ( string_push_int o j ) ( string_push_str o `_` ) ( string_push_int o e ) ( string_push_str o `);
` )
            = e + e 1
        }
        ( string_push_str o `}
` )
        = j + j 1
    }
    ( string_push_str o `}` )
    : String nm ( string_from `nl_fattn_g` )
    ( string_push_int nm g1 )
    ? tog { ( string_push_str nm `x` ) ( string_push_int nm batch ) } {}
    ( string_push_str nm ? > hg 1 `h` `` ) ( string_push_str nm `_d` ) ( string_push_int nm dpl ) ( string_push_str nm `_kv` ) ( string_push_int nm kvt )
    // (the key list: the splits divide the list, and the loop reads each
    // key's position from it)
    ? sel {
        = o ( string_replace o `long long span = (npos - lo + nsplit - 1) / nsplit;
span = span < minspan ? minspan : span;
long long t0 = lo + s * span;
long long t1 = t0 + span < npos ? t0 + span : npos;` `long long cnt = (long long)LD(IDX, b * (lmax + 1));
long long nk = cnt > 0 ? cnt : npos - lo;
long long span = (nk + nsplit - 1) / nsplit;
span = span < minspan ? minspan : span;
long long t0 = s * span;
long long t1 = t0 + span < nk ? t0 + span : nk;` )
        = o ( string_replace o `for (long long t = t0; t < t1; t++) {` `for (long long u = t0; u < t1; u++) {
    long long t = cnt > 0 ? (long long)LD(IDX, b * (lmax + 1) + 1 + u) : lo + u;` )
        ( string_push_str nm `_sel` )
    } {}
    : String hgs ( string_new )
    ( string_push_int hgs hg )
    : String op ( string_concat pnp ( string_replace o `HG` ( string_data hgs ) ) )
    ? ( _lk_rec kit c ( string_data nm ) ( string_data op ) * * * ? tog 1 batch nkv hg ns 32 plan ) {} { ^ F }
    // join the splits: a thread per (position, head, dim)
    : ~ GkCall c2 ( gk_call_new )
    ( gk_call_dev_in c2 `part` part ) ( gk_call_dev c2 `out` out )
    ( gk_call_i64 c2 `nh` nh ) ( gk_call_i64 c2 `hd` hd ) ( gk_call_i64 c2 `batch` batch ) ( gk_call_i64 c2 `nsplit` ns )
    : String pnp2 ( _lk_pscalar c2 `npos0` npos0 1 1 )
    ( gk_call_i64 c2 `causal` causal ) ( gk_call_i64 c2 `window` window ) ( gk_call_i64 c2 `minspan` g_lk_fa_span )
    ? sel { ( gk_call_dev_in c2 `IDX` idx ) ( gk_call_i64 c2 `lmax` lmax ) } {}
    // (CUDA: a block a head. What the splits weigh is the same for all its
    // values: worked out once, in shared memory; and each value is read four
    // splits ahead of its sum, which is added up in the splits' order)
    ? & & & sel != 0 ( nurl_str_eq ( gk_backend kit ) `cuda` ) <= hd 256 <= ns 512 {
        ^ ( _lk_rec kit c2 `nl_fattn_join_sb` ( string_data ( string_concat pnp2 ( string_from `SHARED_F(ms, 512);
SHARED_F(ls, 512);
long long d = tid;
long long bh = bid;
long long b = bh / nh;
long long base = bh * nsplit * (hd + 2);
long long npos = causal != 0 ? npos0 + b : npos0;
long long lo = (window > 0 && npos - window > 0) ? (npos - window) : 0;
long long cnt = (long long)LD(IDX, b * (lmax + 1));
long long nk = cnt > 0 ? cnt : npos - lo;
long long span = (nk + nsplit - 1) / nsplit;
span = span < minspan ? minspan : span;
long long used = (nk + span - 1) / span;
used = used < 1 ? 1 : (used > nsplit ? nsplit : used);
for (long long s = tid; s < used; s += 256) {
    ST(ms, s, LD(part, base + s * (hd + 2)));
    ST(ls, s, LD(part, base + s * (hd + 2) + 1));
}
SYNC();
if (d < hd) {
    float mx = -1e30f;
    for (long long s = 0; s < used; s++) { mx = fmaxf(mx, LD(ms, s)); }
    float sum = 0.0f;
    float acc = 0.0f;
    for (long long s = 0; s < used; s += 4) {
        float p0 = LD(part, base + s * (hd + 2) + 2 + d);
        float p1 = s + 1 < used ? LD(part, base + (s + 1) * (hd + 2) + 2 + d) : 0.0f;
        float p2 = s + 2 < used ? LD(part, base + (s + 2) * (hd + 2) + 2 + d) : 0.0f;
        float p3 = s + 3 < used ? LD(part, base + (s + 3) * (hd + 2) + 2 + d) : 0.0f;
        for (int q = 0; q < 4 && s + q < used; q++) {
            float p = q == 0 ? p0 : (q == 1 ? p1 : (q == 2 ? p2 : p3));
            float e = LD(ls, s + q) > 0.0f ? expf(LD(ms, s + q) - mx) : 0.0f;
            sum += LD(ls, s + q) * e;
            acc += p * e;
        }
    }
    ST(out, bh * hd + d, sum > 0.0f ? acc / sum : 0.0f);
}` ) ) ) * batch nh 256 plan )
    } {}
    ? sel {
        ^ ( _lk_ew kit c2 `nl_fattn_join_sel` ( string_data ( string_concat pnp2 ( string_from `if (gid < batch * nh * hd) {
    long long d = gid % hd;
    long long bh = gid / hd;
    long long b = bh / nh;
    long long base = bh * nsplit * (hd + 2);
    long long npos = causal != 0 ? npos0 + b : npos0;
    long long lo = (window > 0 && npos - window > 0) ? (npos - window) : 0;
    long long cnt = (long long)LD(IDX, b * (lmax + 1));
    long long nk = cnt > 0 ? cnt : npos - lo;
    long long span = (nk + nsplit - 1) / nsplit;
    span = span < minspan ? minspan : span;
    long long used = (nk + span - 1) / span;
    used = used < 1 ? 1 : (used > nsplit ? nsplit : used);
    float mx = -1e30f;
    for (long long s = 0; s < used; s++) { mx = fmaxf(mx, LD(part, base + s * (hd + 2))); }
    float sum = 0.0f;
    float acc = 0.0f;
    for (long long s = 0; s < used; s++) {
        long long ps = base + s * (hd + 2);
        float e = LD(part, ps + 1) > 0.0f ? expf(LD(part, ps) - mx) : 0.0f;
        sum += LD(part, ps + 1) * e;
        acc += LD(part, ps + 2 + d) * e;
    }
    ST(out, gid, sum > 0.0f ? acc / sum : 0.0f);
}` ) ) ) * * batch nh hd plan )
    } {}
    : String joined ( string_from `if (gid < batch * nh * hd) {
    long long d = gid % hd;
    long long bh = gid / hd;
    long long b = bh / nh;
    long long base = bh * nsplit * (hd + 2);
    // only the splits that held keys (each at least 64 of them)
    long long npos = causal != 0 ? npos0 + b : npos0;
    long long lo = (window > 0 && npos - window > 0) ? (npos - window) : 0;
    long long span = (npos - lo + nsplit - 1) / nsplit;
    span = span < minspan ? minspan : span;
    long long used = (npos - lo + span - 1) / span;
    used = used < 1 ? 1 : (used > nsplit ? nsplit : used);
    float mx = -1e30f;
    for (long long s = 0; s < used; s++) { mx = fmaxf(mx, LD(part, base + s * (hd + 2))); }
    float sum = 0.0f;
    float acc = 0.0f;
    for (long long s = 0; s < used; s++) {
        long long ps = base + s * (hd + 2);
        float e = LD(part, ps + 1) > 0.0f ? expf(LD(part, ps) - mx) : 0.0f;
        sum += LD(part, ps + 1) * e;
        acc += LD(part, ps + 2 + d) * e;
    }
    ST(out, gid, sum > 0.0f ? acc / sum : 0.0f);
}` )
    ^ ( _lk_ew kit c2 ? tog `nl_fattn_join_x` `nl_fattn_join` ( string_data ( string_concat pnp2 ? tog ( string_replace joined `npos = causal != 0 ? npos0 + b : npos0;` `npos = npos0 + batch - 1;` ) joined ) ) * * batch nh hd plan )
}

// ── elementwise ─────────────────────────────────────────────────────

@ _lk_ew GpuKit kit inout GkCall c s name s body i n inout ( Vec GkLaunch ) plan → b {
    ^ ( _lk_rec kit c name body ( gk_grid n 256 ) 256 plan )
}

// y ← y + a·x — a routed expert's weighted down-projection onto the
// residual (yoff / xoff: the position's rows).
@ lk_axpy GpuKit kit GkBuf y i yoff GkBuf x i xoff f a i n inout ( Vec GkLaunch ) plan → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev c `y` y ) ( gk_call_dev_in c `x` x ) ( gk_call_i64 c `yoff` yoff ) ( gk_call_i64 c `xoff` xoff )
    ( gk_call_f64 c `a` a ) ( gk_call_i64 c `n` n )
    ^ ( _lk_ew kit c `nl_axpy` `if (gid < n) { ST(y, yoff + gid, LD(y, yoff + gid) + (float)a * LD(x, xoff + gid)); }` n plan )
}

// SwiGLU gate: g = silu(g) · u, in place on g.
@ lk_silumul GpuKit kit GkBuf g GkBuf u i n inout ( Vec GkLaunch ) plan → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev c `g` g ) ( gk_call_dev_in c `u` u ) ( gk_call_i64 c `n` n )
    ^ ( _lk_ew kit c `nl_silumul` `if (gid < n) { float v = LD(g, gid); ST(g, gid, (v / (1.0f + expf(-v))) * LD(u, gid)); }` n plan )
}

// GeGLU — gemma's FFN gate. The tanh approximation is what gemma was
// trained with (gelu_pytorch_tanh), so the exact erf form would be the
// wrong function here, not a more accurate one.
@ lk_gelumul GpuKit kit GkBuf g GkBuf u i n inout ( Vec GkLaunch ) plan → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev c `g` g ) ( gk_call_dev_in c `u` u ) ( gk_call_i64 c `n` n )
    ^ ( _lk_ew kit c `nl_gelumul` `if (gid < n) {
    float v = LD(g, gid);
    float cc = 0.7978845608028654f * (v + 0.044715f * v * v * v);
    ST(g, gid, (0.5f * v * (1.0f + tanhf(cc))) * LD(u, gid));
}` n plan )
}

// x ← x · s (gemma scales the embedding row by sqrt(n_embd)).
@ lk_scale GpuKit kit GkBuf x f s i n inout ( Vec GkLaunch ) plan → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev c `x` x ) ( gk_call_f64 c `s` s ) ( gk_call_i64 c `n` n )
    ^ ( _lk_ew kit c `nl_scale` `if (gid < n) { ST(x, gid, LD(x, gid) * (float)s); }` n plan )
}

// x ← cap · tanh(x / cap): gemma's final-logit soft-capping.
@ lk_softcap GpuKit kit GkBuf x f cap i n inout ( Vec GkLaunch ) plan → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev c `x` x ) ( gk_call_f64 c `cap` cap ) ( gk_call_i64 c `n` n )
    ^ ( _lk_ew kit c `nl_softcap` `if (gid < n) { ST(x, gid, (float)cap * tanhf(LD(x, gid) / (float)cap)); }` n plan )
}

// Residual add, in place: a += b.
@ lk_addv GpuKit kit GkBuf a GkBuf b i n inout ( Vec GkLaunch ) plan → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev c `a` a ) ( gk_call_dev_in c `b` b ) ( gk_call_i64 c `n` n )
    ^ ( _lk_ew kit c `nl_addv` `if (gid < n) { ST(a, gid, LD(a, gid) + LD(b, gid)); }` n plan )
}

// Broadcast add: every row of a batch gets the same vector (a bias).
@ lk_addrow GpuKit kit GkBuf a GkBuf v i n i batch inout ( Vec GkLaunch ) plan → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev c `a` a ) ( gk_call_dev_in c `v` v ) ( gk_call_i64 c `n` n ) ( gk_call_i64 c `batch` batch )
    ^ ( _lk_ew kit c `nl_addrow` `if (gid < n * batch) { ST(a, gid, LD(a, gid) + LD(v, gid % n)); }` * n batch plan )
}

// Element copy into an offset — appends k/v rows into the cache (`off`
// moves with the position: lk_set).
@ lk_copyat GpuKit kit GkBuf dst GkBuf src i off i n inout ( Vec GkLaunch ) plan → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev c `dst` dst ) ( gk_call_dev_in c `src` src ) ( gk_call_i64 c `off` off ) ( gk_call_i64 c `n` n )
    ^ ( _lk_ew kit c `nl_copyat` `if (gid < n) { ST(dst, off + gid, LD(src, gid)); }` n plan )
}

// Strided block copy: `rows` rows of `width` floats, row r from
// src[soff + r·ss …] to dst[doff + r·ds …] — moving one part of a per-head
// layout into another (MLA's query rope part into the [latent | rope] query).
@ lk_copy2d GpuKit kit GkBuf dst i doff i ds GkBuf src i soff i ss i width i rows inout ( Vec GkLaunch ) plan → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev c `dst` dst ) ( gk_call_dev_in c `src` src )
    ( gk_call_i64 c `doff` doff ) ( gk_call_i64 c `ds` ds ) ( gk_call_i64 c `soff` soff ) ( gk_call_i64 c `ss` ss )
    ( gk_call_i64 c `width` width ) ( gk_call_i64 c `rows` rows )
    ^ ( _lk_ew kit c `nl_copy2d` `if (gid < width * rows) {
    long long r = gid / width;
    long long j = gid % width;
    ST(dst, doff + r * ds + j, LD(src, soff + r * ss + j));
}` * width rows plan )
}

// ── DeepSeek sparse attention (DSA): the lightning indexer ──────────
//
// For batch element b, which attends npos = npos0 + b keys (npos0 is the
// first element's count, pos0 + 1, as for lk_attn), and key t < npos, the
// index score is
//   Σ_h w[b, h] · relu(q[b, h] · k[t]) · scale
// over the indexer's nhi heads of dhi dims (q, k already rotated; w the
// per-head weights; scale = 1/sqrt(dhi·nhi) — relu commutes with a
// positive scale). The selection keeps the `topk` best-scoring keys of each
// position; while npos ≤ topk that is every key, so neither kernel does any
// work then (the score is not even formed). Both take npos0 (lk_set).

@ lk_dsa_score GpuKit kit GkBuf iq GkBuf ik GkBuf iw GkBuf isc i nhi i dhi f scale i npos0 i batch i maxpos i topk inout ( Vec GkLaunch ) plan → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `iq` iq ) ( gk_call_dev_in c `ik` ik ) ( gk_call_dev_in c `iw` iw ) ( gk_call_dev c `isc` isc )
    ( gk_call_i64 c `nhi` nhi ) ( gk_call_i64 c `dhi` dhi ) ( gk_call_f64 c `scale` scale ) ( gk_call_i64 c `npos0` npos0 )
    ( gk_call_i64 c `batch` batch ) ( gk_call_i64 c `maxpos` maxpos ) ( gk_call_i64 c `topk` topk )
    ^ ( _lk_ew kit c `nl_dsa_score` `if (gid < batch * maxpos) {
    long long b = gid / maxpos;
    long long t = gid % maxpos;
    long long npos = npos0 + b;
    if (npos > topk && t < npos) {
        WIN(kr, ik, t * dhi, dhi);
        float s = 0.0f;
        for (long long h = 0; h < nhi; h++) {
            WIN(qr, iq, (b * nhi + h) * dhi, dhi);
            float d = 0.0f;
            for (int j = 0; j < LEN(qr) && j < LEN(kr); j++) { d += LD(qr, j) * LD(kr, j); }
            s += LD(iw, b * nhi + h) * (d > 0.0f ? d : 0.0f);
        }
        ST(isc, gid, s * (float)scale);
    }
}` * batch maxpos plan )
}

// sel[b·maxpos + t] = 1 for the keys position b attends, 0 otherwise: every
// t < npos while npos ≤ topk, else the topk best scores — key t is in when
// fewer than topk keys beat it (a higher score, or an equal one at a lower
// index, so exactly topk are kept).
//
// Linear in the keys, not npos² (agora #522: a thread per (position, key)
// counting every key that beats it was the whole of a long prefill's
// indexer). `coop` (CUDA): a block per position. The block finds the topk-th best score exactly, by
// halving the range of the scores' order-preserving keys (FKEY) 33 times,
// each step one count of the keys above the midpoint, shared out over the
// block's threads: 33·npos loads a position, in npos/256 a thread. Then a
// thread per contiguous run of keys writes them: a score above that
// threshold is in, and of the scores equal to it the first ones by index
// (each run counts its equal ones, and the runs before it say how many of
// the remaining places are taken). Otherwise (the CPU backend, where a
// block's barriers cost more than its sharing saves) a thread per position
// finds the threshold by quickselect in the position's own `sel` row, used
// as scratch: a median-of-three pivot and a three-way partition, so equal
// scores, however many, cost one pass; then one pass writes the row.
@ lk_dsa_select GpuKit kit b coop GkBuf isc GkBuf sel i npos0 i batch i maxpos i topk inout ( Vec GkLaunch ) plan → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `isc` isc ) ( gk_call_dev c `sel` sel )
    ( gk_call_i64 c `npos0` npos0 ) ( gk_call_i64 c `batch` batch ) ( gk_call_i64 c `maxpos` maxpos ) ( gk_call_i64 c `topk` topk )
    ? ! coop { ^ ( _lk_ew kit c `nl_dsa_select_q` `if (gid < batch) {
    long long npos = npos0 + gid < maxpos ? npos0 + gid : maxpos;
    WIN(sr, isc, gid * maxpos, npos);
    WIN(out, sel, gid * maxpos, maxpos);
    if (npos <= topk) {
        for (int t = 0; t < LEN(out); t++) { ST(out, t, t < npos ? 1.0f : 0.0f); }
    } else {
        for (int t = 0; t < LEN(sr); t++) { ST(out, t, LD(sr, t)); }
        long long lo = 0;
        long long hi = npos - 1;
        long long k = topk - 1;
        float thr = 0.0f;
        int found = 0;
        while (found == 0) {
            if (lo >= hi) {
                thr = LD(out, lo);
                found = 1;
            } else {
                float a = LD(out, lo);
                float m = LD(out, lo + (hi - lo) / 2);
                float z = LD(out, hi);
                float p = a > m ? (m > z ? m : (a > z ? z : a)) : (a > z ? a : (m > z ? z : m));
                long long lt = lo;
                long long i = lo;
                long long gt = hi;
                while (i <= gt) {
                    float v = LD(out, i);
                    if (v > p) {
                        ST(out, i, LD(out, lt));
                        ST(out, lt, v);
                        lt++;
                        i++;
                    } else if (v < p) {
                        ST(out, i, LD(out, gt));
                        ST(out, gt, v);
                        gt--;
                    } else {
                        i++;
                    }
                }
                if (k < lt) {
                    hi = lt - 1;
                } else if (k > gt) {
                    lo = gt + 1;
                } else {
                    thr = p;
                    found = 1;
                }
            }
        }
        long long more = 0;
        for (int t = 0; t < LEN(sr); t++) { if (LD(sr, t) > thr) { more++; } }
        long long left = topk - more;
        for (int t = 0; t < LEN(out); t++) {
            float keep = 0.0f;
            if (t < npos) {
                float st = LD(sr, t);
                if (st > thr) {
                    keep = 1.0f;
                } else if (st == thr && left > 0) {
                    keep = 1.0f;
                    left--;
                }
            }
            ST(out, t, keep);
        }
    }
}` batch plan ) } {}
    ^ ( _lk_rec kit c `nl_dsa_select` `SHARED_L(red, 256);
long long npos = npos0 + bid < maxpos ? npos0 + bid : maxpos;
WIN(sr, isc, bid * maxpos, npos);
WIN(out, sel, bid * maxpos, maxpos);
if (npos <= topk) {
    for (long long t = tid; t < LEN(out); t += bdim) { ST(out, t, t < npos ? 1.0f : 0.0f); }
} else {
    long long lo = -2147483649LL;
    long long hi = 2147483647LL;
    for (int it = 0; it < 33; it++) {
        long long mid = lo + (hi - lo) / 2;
        long long cnt = 0;
        for (long long t = tid; t < LEN(sr); t += bdim) { if (FKEY(LD(sr, t)) > mid) { cnt++; } }
        ST(red, tid, cnt);
        SYNC();
        long long tot = 0;
        for (int u = 0; u < bdim; u++) { tot += LD(red, u); }
        SYNC();
        if (tot >= topk) { lo = mid; } else { hi = mid; }
    }
    long long chunk = (npos + bdim - 1) / bdim;
    long long t0 = tid * chunk;
    long long t1 = t0 + chunk < npos ? t0 + chunk : npos;
    long long more = 0;
    long long eq = 0;
    for (long long t = t0; t < t1; t++) {
        long long kt = FKEY(LD(sr, t));
        if (kt > hi) { more++; } else if (kt == hi) { eq++; }
    }
    ST(red, tid, more);
    SYNC();
    long long above = 0;
    for (int u = 0; u < bdim; u++) { above += LD(red, u); }
    SYNC();
    ST(red, tid, eq);
    SYNC();
    long long before = 0;
    for (int u = 0; u < tid; u++) { before += LD(red, u); }
    long long left = topk - above - before;
    for (long long t = t0; t < t1; t++) {
        long long kt = FKEY(LD(sr, t));
        float keep = 0.0f;
        if (kt > hi) {
            keep = 1.0f;
        } else if (kt == hi && left > 0) {
            keep = 1.0f;
            left--;
        }
        ST(out, t, keep);
    }
    for (long long t = npos + tid; t < LEN(out); t += bdim) { ST(out, t, 0.0f); }
}` batch 256 plan )
}

// ── qwen35: Gated DeltaNet and gated attention ──────────────────────

// Zero n elements (a recurrent state at the start of a sequence).
@ lk_zero GpuKit kit GkBuf x i n inout ( Vec GkLaunch ) plan → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev c `x` x ) ( gk_call_i64 c `n` n )
    ^ ( _lk_ew kit c `nl_zero` `if (gid < n) { ST(x, gid, 0.0f); }` n plan )
}

// The causal depthwise convolution of a DeltaNet layer, then SiLU. `x` holds
// `batch` positions of C channels; `w` the K taps of every channel, oldest
// input first (w[c*K + j]); `st` the K−1 inputs before this batch, oldest
// first (st[j*C + c]), carried from call to call. A thread per channel walks
// the batch in order, so position t sees exactly the K−1 inputs before it —
// across a chunk boundary and across calls alike.
// `keep` 1 (a speculative step's verification): the state after each
// position but the last also lands in slot t of `sk` (K−1 rows of C a slot),
// so the step can be taken back to any of them (lk_spec_rollback).
@ lk_ssm_conv GpuKit kit GkBuf x GkBuf w GkBuf st GkBuf y i C i K i batch GkBuf sk i keep i sfrom inout ( Vec GkLaunch ) plan → b {
    // a prefill chunk: a thread per (position, channel), then the state
    // (the last K − 1 inputs) in a second launch — a thread walking 512
    // positions in order, shifting its state each, took 270 µs a layer
    // (the chunk must hold the whole new state: batch ≥ K − 1)
    ? & & & > batch 8 >= batch - K 1 < sfrom 0 | ! ( gk_buf_ok sk ) == keep 0 {
        : ~ GkCall c1 ( gk_call_new )
        ( gk_call_dev_in c1 `x` x ) ( gk_call_dev_in c1 `w` w ) ( gk_call_dev_in c1 `st` st ) ( gk_call_dev c1 `y` y )
        ( gk_call_i64 c1 `C` C ) ( gk_call_i64 c1 `K` K ) ( gk_call_i64 c1 `batch` batch )
        ? ( _lk_ew kit c1 `nl_ssm_conv_p` `if (gid < batch * C) {
    long long t = gid / C;
    long long ch = gid % C;
    float acc = 0.0f;
    for (long long j = 0; j < K; j++) {
        long long s = t - (K - 1) + j;
        float xin = s >= 0 ? LD(x, s * C + ch) : LD(st, (s + K - 1) * C + ch);
        acc += LD(w, ch * K + j) * xin;
    }
    ST(y, t * C + ch, acc / (1.0f + expf(-acc)));
}` * batch C plan ) {} { ^ F }
        : ~ GkCall c2 ( gk_call_new )
        ( gk_call_dev_in c2 `x` x ) ( gk_call_dev c2 `st` st ) ( gk_call_i64 c2 `C` C ) ( gk_call_i64 c2 `K` K ) ( gk_call_i64 c2 `batch` batch )
        ^ ( _lk_ew kit c2 `nl_ssm_conv_st` `if (gid < C) {
    long long ch = gid;
    // (batch > K - 1: the new state is all inputs of this chunk)
    for (long long j = 0; j < K - 1; j++) { ST(st, j * C + ch, LD(x, (batch - (K - 1) + j) * C + ch)); }
}` C plan )
    } {}
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `x` x ) ( gk_call_dev_in c `w` w ) ( gk_call_dev c `st` st ) ( gk_call_dev c `y` y )
    ( gk_call_i64 c `C` C ) ( gk_call_i64 c `K` K ) ( gk_call_i64 c `batch` batch )
    ( gk_call_dev c `sk` ? ( gk_buf_ok sk ) sk st ) ( gk_call_i64 c `keep` ? ( gk_buf_ok sk ) keep 0 )
    : String psf ( _lk_psfrom c sk sfrom )
    ^ ( _lk_ew kit c `nl_ssm_conv` ( string_data ( string_concat psf ( string_from `if (gid < C) {
    long long ch = gid;
    // (sfrom >= 0: the state starts from slot sfrom, as lk_deltanet's)
    if (sfrom >= 0) {
        for (long long j = 0; j < K - 1; j++) { ST(st, j * C + ch, LD(sk, sfrom * (K - 1) * C + j * C + ch)); }
    }
    for (long long t = 0; t < batch; t++) {
        float xin = LD(x, t * C + ch);
        float acc = LD(w, ch * K + (K - 1)) * xin;
        for (long long j = 0; j < K - 1; j++) { acc += LD(w, ch * K + j) * LD(st, j * C + ch); }
        for (long long j = 0; j < K - 2; j++) { ST(st, j * C + ch, LD(st, (j + 1) * C + ch)); }
        ST(st, (K - 2) * C + ch, xin);
        ST(y, t * C + ch, acc / (1.0f + expf(-acc)));
        if (keep != 0 && t < batch - 1) {
            for (long long j = 0; j < K - 1; j++) { ST(sk, t * (K - 1) * C + j * C + ch, LD(st, j * C + ch)); }
        }
    }
}` ) ) ) C plan )
}

// Embedding rows dequantised on the device: R holds `count` rows of the
// token table as the GGUF stores them (rq bytes a row: Q8_0, Q4_K, Q5_K,
// Q6_K or F16 blocks), y[row·ne + e] gets element e — the host only copies
// each token's raw row out of the mapping (4.2 KB for a Q6_K 5120-wide
// row, against 20 KB of f32 it dequantised itself: 33 ms of host time
// before a 512-position chunk could start).
@ lk_embd_ok i gt → b { ^ | | | | == gt 8 == gt 12 == gt 13 == gt 14 == gt 1 }

@ lk_embd_dequant GpuKit kit GkBuf rq_buf i gt i rq i ne i count GkBuf y inout ( Vec GkLaunch ) plan → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_bytes_in c `R` ( gk_bbuf_of rq_buf 0 * 4 ( gk_buf_len rq_buf ) ) ) ( gk_call_dev c `y` y )
    ( gk_call_i64 c `rq` rq ) ( gk_call_i64 c `ne` ne ) ( gk_call_i64 c `n` * count ne )
    : ~ String o ( string_from `if (gid < n) {
    long long r = gid / ne;
    long long e = gid % ne;
    long long rb = r * rq;
` )
    ? == gt 1 { ( string_push_str o `    float v = F16(LD16(R, rb + 2 * e));
` ) } {}
    ? == gt 8 { ( string_push_str o `    long long bp = rb + (e >> 5) * 34;
    float v = F16(LD16(R, bp)) * (float)(signed char)LD(R, bp + 2 + (e & 31));
` ) } {}
    ? | == gt 12 == gt 13 {
        ( string_push_str o `    long long bp = rb + (e >> 8) * ` ) ( string_push_str o ? == gt 13 `176` `144` ) ( string_push_str o `;
    int k = (int)(e & 255);
    int j = k >> 5;
    int l = k & 31;
    unsigned int dm = LD32(R, bp);
    int sc = j < 4 ? ((int)LD(R, bp + 4 + j) & 63) : (((int)LD(R, bp + 8 + j) & 15) | (((int)LD(R, bp + j) >> 6) << 4));
    int mn = j < 4 ? ((int)LD(R, bp + 8 + j) & 63) : (((int)LD(R, bp + 8 + j) >> 4) | (((int)LD(R, bp + 4 + j) >> 6) << 4));
    int q = ((int)LD(R, bp + ` ) ( string_push_str o ? == gt 13 `48` `16` ) ( string_push_str o ` + 32 * (j >> 1) + l) >> (4 * (j & 1))) & 15;
` )
        ? == gt 13 { ( string_push_str o `    q = q | ((((int)LD(R, bp + 16 + l) >> j) & 1) << 4);
` ) } {}
        ( string_push_str o `    float v = F16(dm & 65535u) * (float)(sc * q) - F16(dm >> 16) * (float)mn;
` )
    } {}
    ? == gt 14 { ( string_push_str o `    long long bp = rb + (e >> 8) * 210;
    int k = (int)(e & 255);
    int hn = k >> 7;
    int kk = k & 127;
    int sl = kk >> 5;
    int l = kk & 31;
    int q = (((int)LD(R, bp + 64 * hn + 32 * (sl & 1) + l) >> (4 * (sl >> 1))) & 15) | ((((int)LD(R, bp + 128 + 32 * hn + l) >> (2 * sl)) & 3) << 4);
    float v = F16(LD16(R, bp + 208)) * (float)(signed char)LD(R, bp + 192 + 8 * hn + (l >> 4) + 2 * sl) * (float)(q - 32);
` ) } {}
    ( string_push_str o `    ST(y, gid, v);
}` )
    : String nm ( string_from `nl_embd_` )
    ( string_push_int nm gt )
    ^ ( _lk_rec kit c ( string_data nm ) ( string_data o ) / + * count ne 255 256 256 plan )
}

// The gated delta rule's per-position work that does not wait for the
// state (CUDA, dk = 128): a warp a (position, key head) L2-normalises its
// q and k IN PLACE in x — q also scaled by 1/sqrt(dk) — and for each value
// head h on that key head (h ≡ kh mod nk) writes sc[(t·nv + h)·4 ..] =
// (σ(beta), exp(A·softplus(alpha + dt)), k̂·q̂). lk_deltanet with `sc`
// then runs only the state-dependent recurrence.
@ lk_deltanet_prep GpuKit kit GkBuf x GkBuf bt GkBuf al GkBuf dt GkBuf A GkBuf sc i nk i nv i dk i dv i batch inout ( Vec GkLaunch ) plan → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev c `x` x ) ( gk_call_dev_in c `bt` bt ) ( gk_call_dev_in c `al` al )
    ( gk_call_dev_in c `dt` dt ) ( gk_call_dev_in c `A` A ) ( gk_call_dev c `sc` sc )
    ( gk_call_i64 c `nk` nk ) ( gk_call_i64 c `nv` nv ) ( gk_call_i64 c `dk` dk ) ( gk_call_i64 c `dv` dv )
    ( gk_call_i64 c `batch` batch )
    ^ ( _lk_rec kit c `nl_dn_prep` `long long w = gid >> 5;
long long lane = gid & 31;
long long tw = w / nk;
long long kh = w % nk;
bool live = tw < batch;
long long t = live ? tw : 0;
long long C = 2 * nk * dk + nv * dv;
long long qo = t * C + kh * dk + lane * 4;
long long ko = qo + nk * dk;
float q0; float q1; float q2; float q3;
float k0; float k1; float k2; float k3;
LD4(x, qo, q0, q1, q2, q3);
LD4(x, ko, k0, k1, k2, k3);
float qq = q0 * q0 + q1 * q1 + q2 * q2 + q3 * q3;
float kk = k0 * k0 + k1 * k1 + k2 * k2 + k3 * k3;
float kq = k0 * q0 + k1 * q1 + k2 * q2 + k3 * q3;
for (int m = 16; m > 0; m >>= 1) {
    qq += SHFL_XOR(qq, m);
    kk += SHFL_XOR(kk, m);
    kq += SHFL_XOR(kq, m);
}
float qs = rsqrtf(qq + 1e-6f) * rsqrtf((float)dk);
float ks = rsqrtf(kk + 1e-6f);
if (live) {
    ST(x, qo, q0 * qs); ST(x, qo + 1, q1 * qs); ST(x, qo + 2, q2 * qs); ST(x, qo + 3, q3 * qs);
    ST(x, ko, k0 * ks); ST(x, ko + 1, k1 * ks); ST(x, ko + 2, k2 * ks); ST(x, ko + 3, k3 * ks);
}
long long h = kh + nk * lane;
if (live && lane < nv / nk) {
    float beta = 1.0f / (1.0f + expf(-LD(bt, t * nv + h)));
    float sp = LD(al, t * nv + h) + LD(dt, h);
    sp = sp > 20.0f ? sp : log1pf(expf(sp));
    ST(sc, (t * nv + h) * 4, beta);
    ST(sc, (t * nv + h) * 4 + 1, expf(LD(A, h) * sp));
    ST(sc, (t * nv + h) * 4 + 2, kq * qs * ks);
}` / + * * batch nk 32 127 128 128 plan )
}

// The gated delta rule over `batch` positions. `x` is the conv output, per
// position [q (nk·dk) | k (nk·dk) | v (nv·dv)]; `bt` / `al` the beta and
// alpha projections (nv per position); `dt` the time-step bias and `A` the
// decay rate (stored as −exp(A_log)), nv each; `st` the recurrent state,
// nv matrices of dk×dv (st[h*dk*dv + i*dv + j]), carried from call to call.
// Value head h reads key head h % nk: the GGUF's value heads are in ggml's
// tiled order. The HF checkpoint keeps the r = nv/nk value heads of one key
// head together (h·r … h·r+r−1, repeat_interleave); llama.cpp's converter
// moves HF head h to (h % r)·nk + h / r in every per-value-head tensor —
// checked on Qwen3.5-4B (r = 2) for A, dt, beta, alpha, z, the v rows and
// conv channels, and the output projection's columns. With r = 1
// (Qwen3.5-0.8B) both orders are the same. Per position, with q and k
// L2-normalised and q scaled by 1/sqrt(dk):
//   S ← S·exp(A·softplus(al + dt));  S ← S + k ⊗ σ(bt)·(v − Sᵀk);  o = Sᵀq
// A thread owns one column j of one head's S and walks the batch in order;
// every column reads the same k and q, so each thread forms their norms.
// On CUDA with dk = 128 four threads share a column, each holding its 32
// rows of S in registers for the whole batch: S is read once and written
// once a call, and one pass over k and q forms every sum the step needs —
// with S the state before the step,
//   kvm = decay·ks·Σ Sᵢkᵢ,  o = qs·(decay·Σ Sᵢqᵢ + δ·ks·Σ kᵢqᵢ)
// — the four partials joined by warp shuffles. (The thread-per-column form
// below walks the column three times a position: 54 µs a layer of a 27B
// model's decode step, against 9 for this one.)
// `sfrom` ≥ 0 (lk_deltanet_sin_ok): the state starts from slot sfrom of `sk`
// rather than `st` — a rejected draft's state taken back without a copy.
@ lk_deltanet_sin_ok GpuKit kit i dk → b { ^ & == dk 128 != 0 ( nurl_str_eq ( gk_backend kit ) `cuda` ) }

// With `sc` (lk_deltanet_prep ran: q and k normalised in x, the
// per-position scalars in sc) on CUDA, dk = 128: sixteen threads share a
// column, each 8 rows of S in registers; a step is two 8-long dots joined
// by four shuffle rounds and the 8-row update — the norms, gates and
// exponentials are off the sequential path.
@ lk_deltanet GpuKit kit GkBuf x GkBuf bt GkBuf al GkBuf dt GkBuf A GkBuf st GkBuf o i nk i nv i dk i dv i batch GkBuf sk i keep i sfrom GkBuf sc inout ( Vec GkLaunch ) plan → b {
    : ~ GkCall c ( gk_call_new )
    ? & & == dk 128 != 0 ( nurl_str_eq ( gk_backend kit ) `cuda` ) ( gk_buf_ok sc ) {
        ( gk_call_dev_in c `x` x ) ( gk_call_dev_in c `sc` sc ) ( gk_call_dev c `st` st ) ( gk_call_dev c `o` o )
        ( gk_call_i64 c `nk` nk ) ( gk_call_i64 c `nv` nv ) ( gk_call_i64 c `dk` dk ) ( gk_call_i64 c `dv` dv )
        ( gk_call_i64 c `batch` batch )
        ( gk_call_dev c `sk` ? ( gk_buf_ok sk ) sk st ) ( gk_call_i64 c `keep` ? ( gk_buf_ok sk ) keep 0 )
        : String psf8 ( _lk_psfrom c sk sfrom )
        // (a prefill chunk's form — lk_deltanet_prep ran, no per-position
        // states kept: a block of 128 threads takes 16 columns of one
        // head, eight threads a column, 16 rows each. Every column reads
        // the whole of q and k each step, so a block stages 8 steps of
        // them — and of v and the gates — in shared memory at a time, the
        // next 8 fetched while these run; the slices padded to 20 floats a
        // thread's 16 so a step's 16-byte reads hit distinct banks. A step
        // is shared reads, two 16-long dots, three shuffle rounds and the
        // update — no barrier, nothing from global memory on its path.
        // 16 columns, not 32: 384 blocks are three to every SM of 128,
        // where 192 of 32 left half the SMs one block and half two)
        : String b16 ( string_from `SHARED_F(qk, 5120);
SHARED_F(vs, 256);
SHARED_F(gs, 64);
long long ncg = (dv + 15) / 16;
long long h = bid / ncg;
int cg = (int)(bid % ncg);
int p = (int)(tid & 7);
int jc = (int)(tid >> 3);
int hh = (int)(h < nv ? h : nv - 1);
int kh = hh % (int)nk;
int C = (int)(2 * nk * dk + nv * dv);
long long sb = sfrom >= 0 ? sfrom * nv * dk * dv : 0;
int j0 = cg * 16 + jc + 0;
bool live0 = h < nv && j0 < dv;
int so0 = hh * (int)(dk * dv) + (j0 < dv ? j0 : (int)dv - 1) + p * 16 * (int)dv;
int oo0 = hh * (int)dv + (j0 < dv ? j0 : (int)dv - 1);
float s0_0 = sfrom >= 0 ? LD(sk, sb + so0 + 0 * dv) : LD(st, so0 + 0 * dv);
float s0_1 = sfrom >= 0 ? LD(sk, sb + so0 + 1 * dv) : LD(st, so0 + 1 * dv);
float s0_2 = sfrom >= 0 ? LD(sk, sb + so0 + 2 * dv) : LD(st, so0 + 2 * dv);
float s0_3 = sfrom >= 0 ? LD(sk, sb + so0 + 3 * dv) : LD(st, so0 + 3 * dv);
float s0_4 = sfrom >= 0 ? LD(sk, sb + so0 + 4 * dv) : LD(st, so0 + 4 * dv);
float s0_5 = sfrom >= 0 ? LD(sk, sb + so0 + 5 * dv) : LD(st, so0 + 5 * dv);
float s0_6 = sfrom >= 0 ? LD(sk, sb + so0 + 6 * dv) : LD(st, so0 + 6 * dv);
float s0_7 = sfrom >= 0 ? LD(sk, sb + so0 + 7 * dv) : LD(st, so0 + 7 * dv);
float s0_8 = sfrom >= 0 ? LD(sk, sb + so0 + 8 * dv) : LD(st, so0 + 8 * dv);
float s0_9 = sfrom >= 0 ? LD(sk, sb + so0 + 9 * dv) : LD(st, so0 + 9 * dv);
float s0_10 = sfrom >= 0 ? LD(sk, sb + so0 + 10 * dv) : LD(st, so0 + 10 * dv);
float s0_11 = sfrom >= 0 ? LD(sk, sb + so0 + 11 * dv) : LD(st, so0 + 11 * dv);
float s0_12 = sfrom >= 0 ? LD(sk, sb + so0 + 12 * dv) : LD(st, so0 + 12 * dv);
float s0_13 = sfrom >= 0 ? LD(sk, sb + so0 + 13 * dv) : LD(st, so0 + 13 * dv);
float s0_14 = sfrom >= 0 ? LD(sk, sb + so0 + 14 * dv) : LD(st, so0 + 14 * dv);
float s0_15 = sfrom >= 0 ? LD(sk, sb + so0 + 15 * dv) : LD(st, so0 + 15 * dv);
int nb = (int)batch;
int nch = (nb + 7) / 8;
int nvd = (int)(nv * dv);
int gq0 = 0; int sq0 = 0;
{
    int it = (int)tid + 0;
    int w = it & 63;
    gq0 = (it >> 6) * C + (w < 32 ? kh * (int)dk + 4 * w : (int)(nk * dk) + kh * (int)dk + 4 * (w - 32));
    sq0 = (it >> 6) * 320 + (w < 32 ? 0 : 160) + ((w & 31) >> 2) * 20 + 4 * (w & 3);
}
float r0a = 0.0f; float r0b = 0.0f; float r0c = 0.0f; float r0d = 0.0f;
int gq1 = 0; int sq1 = 0;
{
    int it = (int)tid + 128;
    int w = it & 63;
    gq1 = (it >> 6) * C + (w < 32 ? kh * (int)dk + 4 * w : (int)(nk * dk) + kh * (int)dk + 4 * (w - 32));
    sq1 = (it >> 6) * 320 + (w < 32 ? 0 : 160) + ((w & 31) >> 2) * 20 + 4 * (w & 3);
}
float r1a = 0.0f; float r1b = 0.0f; float r1c = 0.0f; float r1d = 0.0f;
int gq2 = 0; int sq2 = 0;
{
    int it = (int)tid + 256;
    int w = it & 63;
    gq2 = (it >> 6) * C + (w < 32 ? kh * (int)dk + 4 * w : (int)(nk * dk) + kh * (int)dk + 4 * (w - 32));
    sq2 = (it >> 6) * 320 + (w < 32 ? 0 : 160) + ((w & 31) >> 2) * 20 + 4 * (w & 3);
}
float r2a = 0.0f; float r2b = 0.0f; float r2c = 0.0f; float r2d = 0.0f;
int gq3 = 0; int sq3 = 0;
{
    int it = (int)tid + 384;
    int w = it & 63;
    gq3 = (it >> 6) * C + (w < 32 ? kh * (int)dk + 4 * w : (int)(nk * dk) + kh * (int)dk + 4 * (w - 32));
    sq3 = (it >> 6) * 320 + (w < 32 ? 0 : 160) + ((w & 31) >> 2) * 20 + 4 * (w & 3);
}
float r3a = 0.0f; float r3b = 0.0f; float r3c = 0.0f; float r3d = 0.0f;
int gv0 = (((int)tid + 0) / 16) * C + (int)(2 * nk * dk) + hh * (int)dv + cg * 16 + (((int)tid + 0) % 16);
float rv0 = 0.0f;
int gg = ((int)tid / 3) * (int)nv * 4 + hh * 4 + (int)tid % 3;
float rg = 0.0f;
    {
    int t0 = (0) * 8;
    if (t0 + (((int)tid + 0) >> 6) < nb) { LD4(x, gq0 + t0 * C, r0a, r0b, r0c, r0d); }
    if (t0 + (((int)tid + 128) >> 6) < nb) { LD4(x, gq1 + t0 * C, r1a, r1b, r1c, r1d); }
    if (t0 + (((int)tid + 256) >> 6) < nb) { LD4(x, gq2 + t0 * C, r2a, r2b, r2c, r2d); }
    if (t0 + (((int)tid + 384) >> 6) < nb) { LD4(x, gq3 + t0 * C, r3a, r3b, r3c, r3d); }
    if (t0 + (((int)tid + 0) / 16) < nb) { rv0 = LD(x, gv0 + t0 * C); }
    if (tid < 24 && t0 + (int)tid / 3 < nb) { rg = LD(sc, gg + t0 * (int)nv * 4); }
    }
    {
    int bq = (0) * 2560;
    int bv = (0) * 128;
    int bg = (0) * 32;
    ST(qk, bq + sq0, r0a); ST(qk, bq + sq0 + 1, r0b); ST(qk, bq + sq0 + 2, r0c); ST(qk, bq + sq0 + 3, r0d);
    ST(qk, bq + sq1, r1a); ST(qk, bq + sq1 + 1, r1b); ST(qk, bq + sq1 + 2, r1c); ST(qk, bq + sq1 + 3, r1d);
    ST(qk, bq + sq2, r2a); ST(qk, bq + sq2 + 1, r2b); ST(qk, bq + sq2 + 2, r2c); ST(qk, bq + sq2 + 3, r2d);
    ST(qk, bq + sq3, r3a); ST(qk, bq + sq3 + 1, r3b); ST(qk, bq + sq3 + 2, r3c); ST(qk, bq + sq3 + 3, r3d);
ST(vs, bv + (int)tid + 0, rv0);
    if (tid < 24) { ST(gs, bg + ((int)tid / 3) * 4 + (int)tid % 3, rg); }
    }
    {
    int t0 = (1) * 8;
    if (t0 + (((int)tid + 0) >> 6) < nb) { LD4(x, gq0 + t0 * C, r0a, r0b, r0c, r0d); }
    if (t0 + (((int)tid + 128) >> 6) < nb) { LD4(x, gq1 + t0 * C, r1a, r1b, r1c, r1d); }
    if (t0 + (((int)tid + 256) >> 6) < nb) { LD4(x, gq2 + t0 * C, r2a, r2b, r2c, r2d); }
    if (t0 + (((int)tid + 384) >> 6) < nb) { LD4(x, gq3 + t0 * C, r3a, r3b, r3c, r3d); }
    if (t0 + (((int)tid + 0) / 16) < nb) { rv0 = LD(x, gv0 + t0 * C); }
    if (tid < 24 && t0 + (int)tid / 3 < nb) { rg = LD(sc, gg + t0 * (int)nv * 4); }
    }
SYNC();
for (int ch = 0; ch < nch; ch++) {
    int bq = (ch & 1) * 2560;
    int bv = (ch & 1) * 128;
    int bg = (ch & 1) * 32;
    for (int st8 = 0; st8 < 8; st8++) {
        if (ch * 8 + st8 < nb) {
            int sl = bq + st8 * 320 + p * 20;
            float q0, q1, q2, q3, q4, q5, q6, q7, q8, q9, q10, q11, q12, q13, q14, q15;
            float k0, k1, k2, k3, k4, k5, k6, k7, k8, k9, k10, k11, k12, k13, k14, k15;
            LD4(qk, sl + 0, q0, q1, q2, q3);
            LD4(qk, sl + 4, q4, q5, q6, q7);
            LD4(qk, sl + 8, q8, q9, q10, q11);
            LD4(qk, sl + 12, q12, q13, q14, q15);
            LD4(qk, sl + 160 + 0, k0, k1, k2, k3);
            LD4(qk, sl + 160 + 4, k4, k5, k6, k7);
            LD4(qk, sl + 160 + 8, k8, k9, k10, k11);
            LD4(qk, sl + 160 + 12, k12, k13, k14, k15);
            float a1_0 = ((s0_0 * k0 + s0_1 * k1 + s0_2 * k2 + s0_3 * k3) + (s0_4 * k4 + s0_5 * k5 + s0_6 * k6 + s0_7 * k7)) + ((s0_8 * k8 + s0_9 * k9 + s0_10 * k10 + s0_11 * k11) + (s0_12 * k12 + s0_13 * k13 + s0_14 * k14 + s0_15 * k15));
            float a2_0 = ((s0_0 * q0 + s0_1 * q1 + s0_2 * q2 + s0_3 * q3) + (s0_4 * q4 + s0_5 * q5 + s0_6 * q6 + s0_7 * q7)) + ((s0_8 * q8 + s0_9 * q9 + s0_10 * q10 + s0_11 * q11) + (s0_12 * q12 + s0_13 * q13 + s0_14 * q14 + s0_15 * q15));
            for (int m = 1; m < 8; m <<= 1) {
                a1_0 += SHFL_XOR(a1_0, m);
                a2_0 += SHFL_XOR(a2_0, m);
            }
            float beta = LD(gs, bg + st8 * 4);
            float decay = LD(gs, bg + st8 * 4 + 1);
            float kq = LD(gs, bg + st8 * 4 + 2);
            float delta0 = (LD(vs, bv + st8 * 16 + jc + 0) - decay * a1_0) * beta;
            if (live0 && p == 0) { ST(o, oo0, decay * a2_0 + delta0 * kq); }
            oo0 += nvd;
            s0_0 = s0_0 * decay + k0 * delta0;
            s0_1 = s0_1 * decay + k1 * delta0;
            s0_2 = s0_2 * decay + k2 * delta0;
            s0_3 = s0_3 * decay + k3 * delta0;
            s0_4 = s0_4 * decay + k4 * delta0;
            s0_5 = s0_5 * decay + k5 * delta0;
            s0_6 = s0_6 * decay + k6 * delta0;
            s0_7 = s0_7 * decay + k7 * delta0;
            s0_8 = s0_8 * decay + k8 * delta0;
            s0_9 = s0_9 * decay + k9 * delta0;
            s0_10 = s0_10 * decay + k10 * delta0;
            s0_11 = s0_11 * decay + k11 * delta0;
            s0_12 = s0_12 * decay + k12 * delta0;
            s0_13 = s0_13 * decay + k13 * delta0;
            s0_14 = s0_14 * decay + k14 * delta0;
            s0_15 = s0_15 * decay + k15 * delta0;
        }
    }
    // (chunk ch + 1, fetched during this one, into the buffer chunk ch − 1
    // used; chunk ch + 2 fetched now)
    {
    int bq = ((ch + 1) & 1) * 2560;
    int bv = ((ch + 1) & 1) * 128;
    int bg = ((ch + 1) & 1) * 32;
    ST(qk, bq + sq0, r0a); ST(qk, bq + sq0 + 1, r0b); ST(qk, bq + sq0 + 2, r0c); ST(qk, bq + sq0 + 3, r0d);
    ST(qk, bq + sq1, r1a); ST(qk, bq + sq1 + 1, r1b); ST(qk, bq + sq1 + 2, r1c); ST(qk, bq + sq1 + 3, r1d);
    ST(qk, bq + sq2, r2a); ST(qk, bq + sq2 + 1, r2b); ST(qk, bq + sq2 + 2, r2c); ST(qk, bq + sq2 + 3, r2d);
    ST(qk, bq + sq3, r3a); ST(qk, bq + sq3 + 1, r3b); ST(qk, bq + sq3 + 2, r3c); ST(qk, bq + sq3 + 3, r3d);
ST(vs, bv + (int)tid + 0, rv0);
    if (tid < 24) { ST(gs, bg + ((int)tid / 3) * 4 + (int)tid % 3, rg); }
    }
    {
    int t0 = (ch + 2) * 8;
    if (t0 + (((int)tid + 0) >> 6) < nb) { LD4(x, gq0 + t0 * C, r0a, r0b, r0c, r0d); }
    if (t0 + (((int)tid + 128) >> 6) < nb) { LD4(x, gq1 + t0 * C, r1a, r1b, r1c, r1d); }
    if (t0 + (((int)tid + 256) >> 6) < nb) { LD4(x, gq2 + t0 * C, r2a, r2b, r2c, r2d); }
    if (t0 + (((int)tid + 384) >> 6) < nb) { LD4(x, gq3 + t0 * C, r3a, r3b, r3c, r3d); }
    if (t0 + (((int)tid + 0) / 16) < nb) { rv0 = LD(x, gv0 + t0 * C); }
    if (tid < 24 && t0 + (int)tid / 3 < nb) { rg = LD(sc, gg + t0 * (int)nv * 4); }
    }
    SYNC();
}
if (live0) {
    ST(st, so0 + 0 * dv, s0_0);
    ST(st, so0 + 1 * dv, s0_1);
    ST(st, so0 + 2 * dv, s0_2);
    ST(st, so0 + 3 * dv, s0_3);
    ST(st, so0 + 4 * dv, s0_4);
    ST(st, so0 + 5 * dv, s0_5);
    ST(st, so0 + 6 * dv, s0_6);
    ST(st, so0 + 7 * dv, s0_7);
    ST(st, so0 + 8 * dv, s0_8);
    ST(st, so0 + 9 * dv, s0_9);
    ST(st, so0 + 10 * dv, s0_10);
    ST(st, so0 + 11 * dv, s0_11);
    ST(st, so0 + 12 * dv, s0_12);
    ST(st, so0 + 13 * dv, s0_13);
    ST(st, so0 + 14 * dv, s0_14);
    ST(st, so0 + 15 * dv, s0_15);
}` )
        : String b16p ( string_concat psf8 b16 )
        ^ ( _lk_rec kit c `nl_deltanet8` ( string_data b16p ) * nv / + dv 15 16 128 plan )
    } {}
    ( gk_call_dev_in c `x` x ) ( gk_call_dev_in c `bt` bt ) ( gk_call_dev_in c `al` al )
    ( gk_call_dev_in c `dt` dt ) ( gk_call_dev_in c `A` A ) ( gk_call_dev c `st` st ) ( gk_call_dev c `o` o )
    ( gk_call_i64 c `nk` nk ) ( gk_call_i64 c `nv` nv ) ( gk_call_i64 c `dk` dk ) ( gk_call_i64 c `dv` dv )
    ( gk_call_i64 c `batch` batch )
    ? & == dk 128 != 0 ( nurl_str_eq ( gk_backend kit ) `cuda` ) {
        // (`keep`: the state after each position but the last into slot t
        // of `sk`, as lk_ssm_conv does)
        ( gk_call_dev c `sk` ? ( gk_buf_ok sk ) sk st ) ( gk_call_i64 c `keep` ? ( gk_buf_ok sk ) keep 0 )
        : String psf ( _lk_psfrom c sk sfrom )
        ^ ( _lk_rec kit c `nl_deltanet4` ( string_data ( string_concat psf ( string_from `LOCAL_F(sr, 32);
long long col = gid >> 2;
int p = (int)(gid & 3);
bool live = col < nv * dv;
long long cc = live ? col : 0;
long long h = cc / dv;
long long j = cc % dv;
long long kh = h % nk;
long long C = 2 * nk * dk + nv * dv;
long long so = h * dk * dv + j + (long long)(p * 32) * dv;
// (a thread reads its slot-sfrom column before it writes any slot)
if (sfrom >= 0) {
    for (int u = 0; u < 32; u++) { ST(sr, u, LD(sk, sfrom * nv * dk * dv + so + (long long)u * dv)); }
} else {
    for (int u = 0; u < 32; u++) { ST(sr, u, LD(st, so + (long long)u * dv)); }
}
for (long long t = 0; t < batch; t++) {
    long long qo = t * C + kh * dk + p * 32;
    long long ko = t * C + nk * dk + kh * dk + p * 32;
    float qq = 0.0f;
    float kk = 0.0f;
    float kq = 0.0f;
    float a1 = 0.0f;
    float a2 = 0.0f;
    for (int u = 0; u < 32; u++) {
        float qv = LD(x, qo + u);
        float kv0 = LD(x, ko + u);
        float sv = LD(sr, u);
        qq += qv * qv;
        kk += kv0 * kv0;
        kq += kv0 * qv;
        a1 += sv * kv0;
        a2 += sv * qv;
    }
    for (int m = 1; m < 4; m <<= 1) {
        qq += SHFL_XOR(qq, m);
        kk += SHFL_XOR(kk, m);
        kq += SHFL_XOR(kq, m);
        a1 += SHFL_XOR(a1, m);
        a2 += SHFL_XOR(a2, m);
    }
    float qs = rsqrtf(qq + 1e-6f) * rsqrtf((float)dk);
    float ks = rsqrtf(kk + 1e-6f);
    float beta = 1.0f / (1.0f + expf(-LD(bt, t * nv + h)));
    float sp = LD(al, t * nv + h) + LD(dt, h);
    sp = sp > 20.0f ? sp : log1pf(expf(sp));
    float decay = expf(LD(A, h) * sp);
    float delta = (LD(x, t * C + 2 * nk * dk + h * dv + j) - decay * ks * a1) * beta;
    float acc = qs * (decay * a2 + delta * ks * kq);
    for (int u = 0; u < 32; u++) { ST(sr, u, LD(sr, u) * decay + LD(x, ko + u) * ks * delta); }
    if (live && p == 0) { ST(o, t * nv * dv + h * dv + j, acc); }
    if (live && keep != 0 && t < batch - 1) {
        for (int u = 0; u < 32; u++) { ST(sk, t * nv * dk * dv + so + (long long)u * dv, LD(sr, u)); }
    }
}
if (live) {
    for (int u = 0; u < 32; u++) { ST(st, so + (long long)u * dv, LD(sr, u)); }
}` ) ) ) ( gk_grid * * nv dv 4 128 ) 128 plan )
    } {}
    // (the thread-per-column form takes `sk`, `keep` and `sfrom` as the
    // CUDA forms do: a decode plan's replay patches `sfrom` into every
    // recurrence launch it lists (pl_sin), whichever backend recorded it.
    // Without the parameter the patch failed and the CPU backend's replayed
    // decode ran on a stale plan: AGORA-1147.)
    ( gk_call_dev c `sk` ? ( gk_buf_ok sk ) sk st ) ( gk_call_i64 c `keep` ? ( gk_buf_ok sk ) keep 0 )
    : String psf ( _lk_psfrom c sk sfrom )
    ^ ( _lk_ew kit c `nl_deltanet` ( string_data ( string_concat psf ( string_from `if (gid < nv * dv) {
    long long h = gid / dv;
    long long j = gid % dv;
    long long kh = h % nk;
    long long C = 2 * nk * dk + nv * dv;
    long long so = h * dk * dv + j;
    // (the thread's column of slot sfrom, read before any slot is written)
    if (sfrom >= 0) {
        for (long long i = 0; i < dk; i++) { ST(st, so + i * dv, LD(sk, sfrom * nv * dk * dv + so + i * dv)); }
    }
    for (long long t = 0; t < batch; t++) {
        long long qo = t * C + kh * dk;
        long long ko = t * C + nk * dk + kh * dk;
        float qq = 0.0f;
        float kk = 0.0f;
        for (long long i = 0; i < dk; i++) {
            float qv = LD(x, qo + i);
            float kv0 = LD(x, ko + i);
            qq += qv * qv;
            kk += kv0 * kv0;
        }
        float qs = rsqrtf(qq + 1e-6f) * rsqrtf((float)dk);
        float ks = rsqrtf(kk + 1e-6f);
        float beta = 1.0f / (1.0f + expf(-LD(bt, t * nv + h)));
        float sp = LD(al, t * nv + h) + LD(dt, h);
        sp = sp > 20.0f ? sp : log1pf(expf(sp));
        float decay = expf(LD(A, h) * sp);
        float kvm = 0.0f;
        for (long long i = 0; i < dk; i++) {
            float s = LD(st, so + i * dv) * decay;
            ST(st, so + i * dv, s);
            kvm += s * LD(x, ko + i) * ks;
        }
        float delta = (LD(x, t * C + 2 * nk * dk + h * dv + j) - kvm) * beta;
        float acc = 0.0f;
        for (long long i = 0; i < dk; i++) {
            float s = LD(st, so + i * dv) + LD(x, ko + i) * ks * delta;
            ST(st, so + i * dv, s);
            acc += s * LD(x, qo + i) * qs;
        }
        ST(o, t * nv * dv + h * dv + j, acc);
        if (keep != 0 && t < batch - 1) {
            for (long long i = 0; i < dk; i++) { ST(sk, t * nv * dk * dv + so + i * dv, LD(st, so + i * dv)); }
        }
    }
}` ) ) ) * nv dv plan )
}

// A DeltaNet head's output norm, gated: y = RMSNorm(x)·w · silu(z), per row
// of n (rows = positions · value heads). A thread per row. `y` must not be `x`.
@ lk_gnorm GpuKit kit GkBuf x GkBuf z GkBuf w GkBuf y i n f eps i rows inout ( Vec GkLaunch ) plan → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `x` x ) ( gk_call_dev_in c `z` z ) ( gk_call_dev_in c `w` w ) ( gk_call_dev c `y` y )
    ( gk_call_i64 c `n` n ) ( gk_call_f64 c `eps` eps ) ( gk_call_i64 c `rows` rows )
    // CUDA: a warp a row, the lanes striding it, the sum by shuffles (a
    // thread a row left 48 threads to norm a decode step's heads)
    ? != 0 ( nurl_str_eq ( gk_backend kit ) `cuda` ) {
        ^ ( _lk_rec kit c `nl_gnorm_w` `long long warp = gid >> 5;
long long lane = gid & 31;
bool live = warp < rows;
long long row = live ? warp : 0;
float ss = 0.0f;
for (long long i = lane; i < n; i += 32) { float v = LD(x, row * n + i); ss += v * v; }
for (int m = 16; m > 0; m >>= 1) { ss += SHFL_XOR(ss, m); }
float inv = rsqrtf(ss / n + (float)eps);
if (live) {
    for (long long i = lane; i < n; i += 32) {
        float g = LD(z, row * n + i);
        ST(y, row * n + i, LD(x, row * n + i) * inv * LD(w, i) * (g / (1.0f + expf(-g))));
    }
}` ( gk_grid * rows 32 128 ) 128 plan )
    } {}
    ^ ( _lk_ew kit c `nl_gnorm` `if (gid < rows) {
    WIN(xr, x, gid * n, n);
    WIN(zr, z, gid * n, n);
    WIN(wr, w, 0, n);
    WIN(yr, y, gid * n, n);
    float ss = 0.0f;
    for (int j = 0; j < LEN(xr); j++) { ss += LD(xr, j) * LD(xr, j); }
    float inv = rsqrtf(ss / n + (float)eps);
    for (int i = 0; i < LEN(xr) && i < LEN(zr) && i < LEN(wr) && i < LEN(yr); i++) {
        float g = LD(zr, i);
        ST(yr, i, LD(xr, i) * inv * LD(wr, i) * (g / (1.0f + expf(-g))));
    }
}` rows plan )
}

// lk_gnorm — `sig`: lk_gnorm_sig — (CUDA, n a multiple of 32) that also leaves y quantised for
// lk_matvec_x8 (rows · n contiguous: a warp's 32 lanes hold one group).
@ lk_gnorm_x8 GpuKit kit GkBuf x GkBuf z GkBuf w GkBuf y i n f eps i rows b sig GkBuf xq GkBuf xd inout ( Vec GkLaunch ) plan → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `x` x ) ( gk_call_dev_in c `z` z ) ( gk_call_dev_in c `w` w ) ( gk_call_dev c `y` y )
    ( gk_call_bytes c `XQ` ( gk_bbuf_of xq 0 * 4 ( gk_buf_len xq ) ) ) ( gk_call_dev c `XD` xd )
    ( gk_call_i64 c `n` n ) ( gk_call_f64 c `eps` eps ) ( gk_call_i64 c `rows` rows )
    : ~ String o ( string_from `long long warp = gid >> 5;
long long lane = gid & 31;
bool live = warp < rows;
long long row = live ? warp : 0;
float ss = 0.0f;
for (long long i = lane; i < n; i += 32) { float u = LD(x, row * n + i); ss += u * u; }
for (int m = 16; m > 0; m >>= 1) { ss += SHFL_XOR(ss, m); }
float inv = rsqrtf(ss / n + (float)eps);
for (long long k = 0; k < n; k += 32) {
    long long i = k + lane;
    ` )
    ( string_push_str o ? sig `float v = live ? LD(x, row * n + i) * inv * LD(w, i) / (1.0f + expf(-LD(z, row * n + i))) : 0.0f;` `float g = LD(z, row * n + i);
    float v = live ? LD(x, row * n + i) * inv * LD(w, i) * (g / (1.0f + expf(-g))) : 0.0f;` )
    ( string_push_str o `
    if (live) { ST(y, row * n + i, v); }
` )
    ( string_push_str o ( string_data ( _lk_q8_tail `v` `row * n + i` `live` F ) ) )
    ( string_push_str o `}` )
    ^ ( _lk_rec kit c ? sig `nl_gnorm_sw8` `nl_gnorm_w8` ( string_data o ) ( gk_grid * rows 32 128 ) 128 plan )
}

// lk_sigmul (n a multiple of 32) that also leaves a quantised for
// lk_matvec_x8.
@ lk_sigmul_x8 GpuKit kit GkBuf a GkBuf g i n GkBuf xq GkBuf xd inout ( Vec GkLaunch ) plan → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev c `a` a ) ( gk_call_dev_in c `g` g ) ( gk_call_i64 c `n` n )
    ( gk_call_bytes c `XQ` ( gk_bbuf_of xq 0 * 4 ( gk_buf_len xq ) ) ) ( gk_call_dev c `XD` xd )
    : ~ String o ( string_from `long long e = bid * 256 + tid;
bool ok = e < n;
float v = ok ? LD(a, e) / (1.0f + expf(-LD(g, e))) : 0.0f;
if (ok) { ST(a, e, v); }
` )
    ( string_push_str o ( string_data ( _lk_q8_tail `v` `e` `ok` F ) ) )
    ^ ( _lk_rec kit c `nl_sigmul8` ( string_data o ) / + n 255 256 256 plan )
}

// A gated attention layer's query projection holds, per position and head,
// [q (hd) | gate (hd)]: split it into q and the gate, each nh·hd per position.
@ lk_qgate_split GpuKit kit GkBuf src GkBuf q GkBuf g i nh i hd i batch inout ( Vec GkLaunch ) plan → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `src` src ) ( gk_call_dev c `q` q ) ( gk_call_dev c `g` g )
    ( gk_call_i64 c `nh` nh ) ( gk_call_i64 c `hd` hd ) ( gk_call_i64 c `batch` batch )
    ^ ( _lk_ew kit c `nl_qgate_split` `if (gid < batch * nh * hd) {
    long long d = gid % hd;
    long long th = gid / hd;
    ST(q, gid, LD(src, th * 2 * hd + d));
    ST(g, gid, LD(src, th * 2 * hd + hd + d));
}` * * batch nh hd plan )
}

// a ← a · sigmoid(g): the attention output through its gate.
@ lk_sigmul GpuKit kit GkBuf a GkBuf g i n inout ( Vec GkLaunch ) plan → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev c `a` a ) ( gk_call_dev_in c `g` g ) ( gk_call_i64 c `n` n )
    ^ ( _lk_ew kit c `nl_sigmul` `if (gid < n) { ST(a, gid, LD(a, gid) / (1.0f + expf(-LD(g, gid)))); }` n plan )
}

// Repack an uploaded q8_0 tensor from ggml's interleaved 34-byte blocks
// ([d q0..q31] [d q0..q31] …) into the split per-row layout [d0 … d_{nb-1}]
// [q-block0 … q-block_{nb-1}], same nb·34-byte row stride. With an even nb
// the quant region is 4-byte aligned, which is what lets the matvecs read
// words and float4s instead of bytes (their limit is load-instruction
// count, not bandwidth). One thread per block, run once at model load.
@ lk_q8_repack GpuKit kit GkBBuf src GkBBuf dst i nb i nblk inout ( Vec GkLaunch ) plan → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_bytes_in c `src` src ) ( gk_call_bytes c `dst` dst ) ( gk_call_i64 c `nb` nb ) ( gk_call_i64 c `nblk` nblk )
    // The CPU backend: a thread per row, the row's blocks and their two
    // destinations as 2-D windows (a block a row of each) — no check per
    // byte, and no per-thread cost per 34 bytes.
    ? != 0 ( nurl_str_eq ( gk_backend kit ) `cpu` ) {
        ^ ( _lk_rec kit c `nl_q8_repack_r` `if (gid < nblk / nb) {
    long long drow = gid * nb * 34;
    WIN2(sb, src, gid * nb * 34, nb, 34, 34);
    WIN2(dd, dst, drow, nb, 2, 2);
    WIN2(dq, dst, drow + nb * 2, nb, 32, 32);
    if (COLS(sb) == 34 && COLS(dd) == 2 && COLS(dq) == 32) {
        for (int b = 0; b < ROWS(sb) && b < ROWS(dd) && b < ROWS(dq); b++) {
            ST2(dd, b, 0, LD2(sb, b, 0));
            ST2(dd, b, 1, LD2(sb, b, 1));
            for (int j = 0; j < 32; j++) { ST2(dq, b, j, LD2(sb, b, 2 + j)); }
        }
    }
}` ( gk_grid / nblk nb 64 ) 64 plan )
    } {}
    // (the block and its two destinations as windows: a copy with no check
    // per byte)
    ^ ( _lk_rec kit c `nl_q8_repack` `if (gid < nblk) {
    long long row = gid / nb;
    long long blk = gid - row * nb;
    long long drow = row * nb * 34;
    WIN(sb, src, gid * 34, 34);
    WIN(dd, dst, drow + blk * 2, 2);
    WIN(dq, dst, drow + nb * 2 + blk * 32, 32);
    if (LEN(sb) == 34 && LEN(dd) == 2 && LEN(dq) == 32) {
        ST(dd, 0, LD(sb, 0));
        ST(dd, 1, LD(sb, 1));
        for (int j = 0; j < 32; j++) { ST(dq, j, LD(sb, 2 + j)); }
    }
}` ( gk_grid nblk 256 ) 256 plan )
}

// lk_q8_repack for MXFP4: ggml's 17-byte blocks ([e n0..n15] …) into rows
// of [e0 … e_{nb-1}] [n-block0 … n-block_{nb-1}], the same nb·17 bytes a row.
@ lk_mx4_repack GpuKit kit GkBBuf src GkBBuf dst i nb i nblk inout ( Vec GkLaunch ) plan → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_bytes_in c `src` src ) ( gk_call_bytes c `dst` dst ) ( gk_call_i64 c `nb` nb ) ( gk_call_i64 c `nblk` nblk )
    ^ ( _lk_rec kit c `nl_mx4_repack` `if (gid < nblk) {
    long long row = gid / nb;
    long long blk = gid - row * nb;
    long long drow = row * nb * 17;
    WIN(sb, src, gid * 17, 17);
    WIN(dq, dst, drow + nb + blk * 16, 16);
    if (LEN(sb) == 17 && LEN(dq) == 16) {
        ST(dst, drow + blk, LD(sb, 0));
        for (int j = 0; j < 16; j++) { ST(dq, j, LD(sb, 1 + j)); }
    }
}` ( gk_grid nblk 256 ) 256 plan )
}

// Is a GGUF type held on the device in the split row layout, its rows
// repacked there from ggml's blocks (rows of whole blocks only)?
@ lk_repacked i gt → b { ^ | == gt 8 == gt 39 }

// `nblk` blocks of such a type, rows of `nb`, from src into dst.
@ lk_repack GpuKit kit i gt GkBBuf src GkBBuf dst i nb i nblk inout ( Vec GkLaunch ) plan → b {
    ? == gt 39 { ^ ( lk_mx4_repack kit src dst nb nblk plan ) } {}
    ? == gt LK_MX4_COLS { ^ ( lk_cols_repack kit src dst / nblk nb * 32 nb 1 plan ) } {}
    ^ ( lk_q8_repack kit src dst nb nblk plan )
}

// ── qwen4exp: hyper-connections, PLE, QSA ───────────────────────────
//
// Qwen4 keeps `hc` residual streams per position (count · hc · n rows of
// floats, stream s of position p at row p·hc + s) in place of one, and
// every block reads a MIX of them and writes back into all of them:
//   x̂     = the streams, each RMS-normed with its own gains (lk_rmsnorm_g)
//   [lo | inj] = W_down_inject · x̂ / hc            (one matvec, hc·n wide)
//   gate  = W_up · silu(lo)                          (lk_hc_act splits them)
//   in    = mean over s of x̂_s · sigmoid(gate_s)    (lk_hc_pre)
//   x_s  += out · 2·sigmoid(inj_s)                   (lk_hc_post)

// RMSNorm of `rows` rows of n, row r scaled by gains w[(r % g)·n …]: a
// stream's own gains (g = hc). CUDA: a warp a row; elsewhere a thread a
// row. `y` must not be `x`.
@ lk_rmsnorm_g GpuKit kit GkBuf x GkBuf w GkBuf y i n i g f eps i rows inout ( Vec GkLaunch ) plan → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `x` x ) ( gk_call_dev_in c `w` w ) ( gk_call_dev c `y` y )
    ( gk_call_i64 c `n` n ) ( gk_call_i64 c `g` g ) ( gk_call_f64 c `eps` eps ) ( gk_call_i64 c `rows` rows )
    // (a long row: a block of 256 a row — a warp a row left Qwen4's four
    // streams a position four warps, latency-bound)
    ? & != 0 ( nurl_str_eq ( gk_backend kit ) `cuda` ) >= n 1024 {
        ^ ( _lk_rec kit c `nl_rmsnorm_gb` `SHARED_F(red, 8);
long long row = bid;
float ss = 0.0f;
for (long long i = tid; i < n; i += 256) { float v = LD(x, row * n + i); ss += v * v; }
for (int off = 16; off > 0; off >>= 1) { ss += SHFL_DOWN(ss, off); }
if ((tid & 31) == 0) { ST(red, tid >> 5, ss); }
SYNC();
float tot = 0.0f;
for (int k = 0; k < 8; k++) { tot += LD(red, k); }
float inv = rsqrtf(tot / n + (float)eps);
long long wo = (row % g) * n;
for (long long i = tid; i < n; i += 256) { ST(y, row * n + i, LD(x, row * n + i) * inv * LD(w, wo + i)); }` rows 256 plan )
    } {}
    ? != 0 ( nurl_str_eq ( gk_backend kit ) `cuda` ) {
        ^ ( _lk_rec kit c `nl_rmsnorm_gw` `long long warp = gid >> 5;
long long lane = gid & 31;
bool live = warp < rows;
long long row = live ? warp : 0;
float ss = 0.0f;
for (long long i = lane; i < n; i += 32) { float v = LD(x, row * n + i); ss += v * v; }
for (int m = 16; m > 0; m >>= 1) { ss += SHFL_XOR(ss, m); }
float inv = rsqrtf(ss / n + (float)eps);
long long wo = (row % g) * n;
if (live) {
    for (long long i = lane; i < n; i += 32) { ST(y, row * n + i, LD(x, row * n + i) * inv * LD(w, wo + i)); }
}` ( gk_grid * rows 32 128 ) 128 plan )
    } {}
    ^ ( _lk_ew kit c `nl_rmsnorm_g` `if (gid < rows) {
    WIN(xr, x, gid * n, n);
    WIN(wr, w, (gid % g) * n, n);
    WIN(yr, y, gid * n, n);
    float ss = 0.0f;
    for (int j = 0; j < LEN(xr); j++) { ss += LD(xr, j) * LD(xr, j); }
    float inv = rsqrtf(ss / n + (float)eps);
    for (int i = 0; i < LEN(xr) && i < LEN(wr) && i < LEN(yr); i++) { ST(yr, i, LD(xr, i) * inv * LD(wr, i)); }
}` rows plan )
}

// [lo | inj] rows of lr + ni (the down-inject projection; ni = hc, or 0 for
// the output mixer, which injects nothing) → lo = silu(v/hc) (count · lr)
// and inj = v/hc (count · ni).
@ lk_hc_act GpuKit kit GkBuf li GkBuf lo GkBuf inj i lr i ni i hc i count inout ( Vec GkLaunch ) plan → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `li` li ) ( gk_call_dev c `lo` lo ) ( gk_call_dev c `inj` inj )
    ( gk_call_i64 c `lr` lr ) ( gk_call_i64 c `ni` ni ) ( gk_call_i64 c `hc` hc ) ( gk_call_i64 c `count` count )
    ^ ( _lk_ew kit c `nl_hc_act` `if (gid < count * (lr + ni)) {
    long long p = gid / (lr + ni);
    long long j = gid % (lr + ni);
    float v = LD(li, gid) / (float)hc;
    if (j < lr) { ST(lo, p * lr + j, v / (1.0f + expf(-v))); } else { ST(inj, p * ni + j - lr, v); }
}` * count + lr ni plan )
}

// The block's input: out[p, c] = mean over the hc streams of
// x̂[p, s, c] · sigmoid(gate[p, s, c]).
@ lk_hc_pre GpuKit kit GkBuf xn GkBuf gate GkBuf out i n i hc i count inout ( Vec GkLaunch ) plan → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `xn` xn ) ( gk_call_dev_in c `gate` gate ) ( gk_call_dev c `out` out )
    ( gk_call_i64 c `n` n ) ( gk_call_i64 c `hc` hc ) ( gk_call_i64 c `count` count )
    ^ ( _lk_ew kit c `nl_hc_pre` `if (gid < count * n) {
    long long p = gid / n;
    long long e = gid % n;
    float s = 0.0f;
    for (long long k = 0; k < hc; k++) {
        long long i = (p * hc + k) * n + e;
        s += LD(xn, i) / (1.0f + expf(-LD(gate, i)));
    }
    ST(out, gid, s / (float)hc);
}` * count n plan )
}

// Every stream takes the block's output, weighted: x[p, s, c] +=
// out[p, c] · 2·sigmoid(inj[p, s]).
@ lk_hc_post GpuKit kit GkBuf x GkBuf o GkBuf inj i n i hc i count inout ( Vec GkLaunch ) plan → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev c `x` x ) ( gk_call_dev_in c `o` o ) ( gk_call_dev_in c `inj` inj )
    ( gk_call_i64 c `n` n ) ( gk_call_i64 c `hc` hc ) ( gk_call_i64 c `count` count )
    ^ ( _lk_ew kit c `nl_hc_post` `if (gid < count * hc * n) {
    long long ps = gid / n;
    long long p = ps / hc;
    float w = 2.0f / (1.0f + expf(-LD(inj, ps)));
    ST(x, gid, LD(x, gid) + LD(o, p * n + gid % n) * w);
}` * * count hc n plan )
}

// The same three — a stream's norm (rows of n ≥ 1024, `g` gains), a mixer's
// activation (lr a multiple of 256) and its read — where what they write is
// the x of an int8 matvec next: they leave it quantised too, as the producers
// beside lk_rmsnorm_x8 do (`xsm`: for lk_gemm8). CUDA; the same values, and
// lk_quant_x8's. A step has 240 of them: a launch of 1 µs saved each.
//
// (lk_quant_g8 forms its scale by other divisions than lk_quant_x8, which can
// tip a value to the next integer: for lk_gemm8, its own)
@ __lk_x8_tail s v s e s ok b sums → String {
    : String t ( _lk_q8_tail v e ok sums )
    ? sums {} { ^ t }
    ^ ( string_replace ( string_replace t `am * (1.0f / 127.0f)` `am / 127.0f` ) `am > 0.0f ? 127.0f / am : 0.0f` `d8 > 0.0f ? 1.0f / d8 : 0.0f` )
}

@ __lk_x8_out inout GkCall c GkBuf xq GkBuf xd GkBuf xsm → v {
    ( gk_call_bytes c `XQ` ( gk_bbuf_of xq 0 * 4 ( gk_buf_len xq ) ) ) ( gk_call_dev c `XD` xd )
    ? ( gk_buf_ok xsm ) { ( gk_call_dev c `XS` xsm ) } {}
}

// (a row is n / 256 blocks, each adding up the whole row's squares and scaling
// its own 256: a block a row took 4.9 µs where the norm and lk_quant_x8 took 3.1)
@ lk_rmsnorm_g_x8 GpuKit kit GkBuf x GkBuf w GkBuf y i n i g f eps i rows GkBuf xq GkBuf xd GkBuf xsm inout ( Vec GkLaunch ) plan → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `x` x ) ( gk_call_dev_in c `w` w ) ( gk_call_dev c `y` y )
    ( gk_call_i64 c `n` n ) ( gk_call_i64 c `g` g ) ( gk_call_f64 c `eps` eps ) ( gk_call_i64 c `rows` rows )
    ( __lk_x8_out c xq xd xsm )
    : b sums ( gk_buf_ok xsm )
    : ~ String o ( string_from `SHARED_F(red, 8);
long long ns = (n + 255) / 256;
long long row = bid / ns;
long long i0 = (bid % ns) * 256 + tid;
bool ok = i0 < n;
long long wo = (row % g) * n;
float xv = ok ? LD(x, row * n + i0) : 0.0f;
float wv = ok ? LD(w, wo + i0) : 0.0f;
float ss = 0.0f;
for (long long i = tid; i < n; i += 256) { float v = LD(x, row * n + i); ss += v * v; }
for (int off = 16; off > 0; off >>= 1) { ss += SHFL_DOWN(ss, off); }
if ((tid & 31) == 0) { ST(red, tid >> 5, ss); }
SYNC();
float tot = 0.0f;
for (int k = 0; k < 8; k++) { tot += LD(red, k); }
float inv = rsqrtf(tot / n + (float)eps);
float v = xv * inv * wv;
if (ok) { ST(y, row * n + i0, v); }
` )
    ( string_push_str o ( string_data ( __lk_x8_tail `v` `row * n + i0` `ok` sums ) ) )
    ^ ( _lk_rec kit c ? sums `nl_rmsnorm_gb8s` `nl_rmsnorm_gb8` ( string_data o ) * rows / + n 255 256 256 plan )
}

@ lk_hc_act_x8 GpuKit kit GkBuf li GkBuf lo GkBuf inj i lr i ni i hc i count GkBuf xq GkBuf xd GkBuf xsm inout ( Vec GkLaunch ) plan → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `li` li ) ( gk_call_dev c `lo` lo ) ( gk_call_dev c `inj` inj )
    ( gk_call_i64 c `lr` lr ) ( gk_call_i64 c `ni` ni ) ( gk_call_i64 c `hc` hc ) ( gk_call_i64 c `count` count )
    ( __lk_x8_out c xq xd xsm )
    : b sums ( gk_buf_ok xsm )
    : ~ String o ( string_from `long long ns = lr / 256;
long long p = bid / ns;
long long j = (bid % ns) * 256 + tid;
bool ok = p < count;
float v = ok ? LD(li, p * (lr + ni) + j) / (float)hc : 0.0f;
v = v / (1.0f + expf(-v));
if (ok) { ST(lo, p * lr + j, v); }
if (ok && j < ni) { ST(inj, p * ni + j, LD(li, p * (lr + ni) + lr + j) / (float)hc); }
` )
    ( string_push_str o ( string_data ( __lk_x8_tail `v` `p * lr + j` `ok` sums ) ) )
    ^ ( _lk_rec kit c ? sums `nl_hc_act8s` `nl_hc_act8` ( string_data o ) * count / lr 256 256 plan )
}

@ lk_hc_pre_x8 GpuKit kit GkBuf xn GkBuf gate GkBuf out i n i hc i count GkBuf xq GkBuf xd GkBuf xsm inout ( Vec GkLaunch ) plan → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `xn` xn ) ( gk_call_dev_in c `gate` gate ) ( gk_call_dev c `out` out )
    ( gk_call_i64 c `n` n ) ( gk_call_i64 c `hc` hc ) ( gk_call_i64 c `count` count )
    ( __lk_x8_out c xq xd xsm )
    : b sums ( gk_buf_ok xsm )
    : ~ String o ( string_from `long long q = bid * 256 + tid;
bool ok = q < count * n;
long long p = q / n;
long long e = q % n;
float s = 0.0f;
if (ok) {
    for (long long k = 0; k < hc; k++) {
        long long i = (p * hc + k) * n + e;
        s += LD(xn, i) / (1.0f + expf(-LD(gate, i)));
    }
}
float v = s / (float)hc;
if (ok) { ST(out, q, v); }
` )
    ( string_push_str o ( string_data ( __lk_x8_tail `v` `q` `ok` sums ) ) )
    ^ ( _lk_rec kit c ? sums `nl_hc_pre8s` `nl_hc_pre8` ( string_data o ) / + * count n 255 256 256 plan )
}

// The streams start as hc copies of the token's embedding row.
@ lk_hc_init GpuKit kit GkBuf e GkBuf x i n i hc i count inout ( Vec GkLaunch ) plan → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `e` e ) ( gk_call_dev c `x` x )
    ( gk_call_i64 c `n` n ) ( gk_call_i64 c `hc` hc ) ( gk_call_i64 c `count` count )
    ^ ( _lk_ew kit c `nl_hc_init` `if (gid < count * hc * n) { ST(x, gid, LD(e, (gid / (hc * n)) * n + gid % n)); }` * * count hc n plan )
}

// y[p, :] ← y[p, :] · sigmoid(s[p]): the shared expert through its gate.
@ lk_rowsig GpuKit kit GkBuf y GkBuf s i n i count inout ( Vec GkLaunch ) plan → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev c `y` y ) ( gk_call_dev_in c `s` s ) ( gk_call_i64 c `n` n ) ( gk_call_i64 c `count` count )
    ^ ( _lk_ew kit c `nl_rowsig` `if (gid < count * n) { ST(y, gid, LD(y, gid) / (1.0f + expf(-LD(s, gid / n)))); }` * count n plan )
}

// A Gated DeltaNet head's output norm with a SIGMOID gate (Qwen4: the one
// numerical difference from Qwen3.5's, whose gate is silu — lk_gnorm):
// y = RMSNorm(x)·w · sigmoid(z), per row of n. `y` must not be `x`.
@ lk_gnorm_sig GpuKit kit GkBuf x GkBuf z GkBuf w GkBuf y i n f eps i rows inout ( Vec GkLaunch ) plan → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `x` x ) ( gk_call_dev_in c `z` z ) ( gk_call_dev_in c `w` w ) ( gk_call_dev c `y` y )
    ( gk_call_i64 c `n` n ) ( gk_call_f64 c `eps` eps ) ( gk_call_i64 c `rows` rows )
    ? != 0 ( nurl_str_eq ( gk_backend kit ) `cuda` ) {
        ^ ( _lk_rec kit c `nl_gnorm_sw` `long long warp = gid >> 5;
long long lane = gid & 31;
bool live = warp < rows;
long long row = live ? warp : 0;
float ss = 0.0f;
for (long long i = lane; i < n; i += 32) { float v = LD(x, row * n + i); ss += v * v; }
for (int m = 16; m > 0; m >>= 1) { ss += SHFL_XOR(ss, m); }
float inv = rsqrtf(ss / n + (float)eps);
if (live) {
    for (long long i = lane; i < n; i += 32) {
        ST(y, row * n + i, LD(x, row * n + i) * inv * LD(w, i) / (1.0f + expf(-LD(z, row * n + i))));
    }
}` ( gk_grid * rows 32 128 ) 128 plan )
    } {}
    ^ ( _lk_ew kit c `nl_gnorm_s` `if (gid < rows) {
    WIN(xr, x, gid * n, n);
    WIN(zr, z, gid * n, n);
    WIN(wr, w, 0, n);
    WIN(yr, y, gid * n, n);
    float ss = 0.0f;
    for (int j = 0; j < LEN(xr); j++) { ss += LD(xr, j) * LD(xr, j); }
    float inv = rsqrtf(ss / n + (float)eps);
    for (int i = 0; i < LEN(xr) && i < LEN(zr) && i < LEN(wr) && i < LEN(yr); i++) {
        ST(yr, i, LD(xr, i) * inv * LD(wr, i) / (1.0f + expf(-LD(zr, i))));
    }
}` rows plan )
}

// PLE's stream gate: for each (position, stream) the dot of the normed key
// and the normed stream over n, scaled by 1/√n, through a signed square
// root and a sigmoid, scales the token's value into that stream:
//   out[p, s, :] = sigmoid(sgn(d)·√max(|d|, 1e-6)) · v[p, :]
// CUDA: a warp a (position, stream); elsewhere a thread.
@ lk_ple_gate GpuKit kit GkBuf kn GkBuf qn GkBuf v GkBuf out i n i hc i count inout ( Vec GkLaunch ) plan → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `kn` kn ) ( gk_call_dev_in c `qn` qn ) ( gk_call_dev_in c `v` v ) ( gk_call_dev c `out` out )
    ( gk_call_i64 c `n` n ) ( gk_call_i64 c `hc` hc ) ( gk_call_i64 c `count` count )
    ? != 0 ( nurl_str_eq ( gk_backend kit ) `cuda` ) {
        ^ ( _lk_rec kit c `nl_ple_gate_w` `long long warp = gid >> 5;
long long lane = gid & 31;
bool live = warp < count * hc;
long long ps = live ? warp : 0;
long long p = ps / hc;
float d = 0.0f;
for (long long i = lane; i < n; i += 32) { d += LD(kn, ps * n + i) * LD(qn, ps * n + i); }
for (int m = 16; m > 0; m >>= 1) { d += SHFL_XOR(d, m); }
d = d / sqrtf((float)n);
float a = sqrtf(fmaxf(fabsf(d), 1e-6f));
float gs = d > 0.0f ? a : (d < 0.0f ? -a : 0.0f);
float g = 1.0f / (1.0f + expf(-gs));
if (live) {
    for (long long i = lane; i < n; i += 32) { ST(out, ps * n + i, g * LD(v, p * n + i)); }
}` ( gk_grid * * count hc 32 128 ) 128 plan )
    } {}
    ^ ( _lk_ew kit c `nl_ple_gate` `if (gid < count * hc) {
    long long p = gid / hc;
    float d = 0.0f;
    for (long long i = 0; i < n; i++) { d += LD(kn, gid * n + i) * LD(qn, gid * n + i); }
    d = d / sqrtf((float)n);
    float a = sqrtf(fmaxf(fabsf(d), 1e-6f));
    float gs = d > 0.0f ? a : (d < 0.0f ? -a : 0.0f);
    float g = 1.0f / (1.0f + expf(-gs));
    for (long long i = 0; i < n; i++) { ST(out, gid * n + i, g * LD(v, p * n + i)); }
}` * count hc plan )
}

// PLE's causal depthwise convolution over C channels, K taps DILATED by D
// (the n-gram size), then SiLU, added with the gated value onto the streams:
//   x[t, c] += gv[t, c] + silu(Σ_j w[c·K + j] · in(t − (K−1−j)·D, c))
// where in() reads xin (the normed gated value) for this batch and the
// state `st` — the H = (K−1)·D inputs before it, oldest first (st[r·C + c])
// — for the positions before, carried from call to call. A thread per
// channel walks the batch in order. `keep` 1 (a verification): the state
// after each position but the last also lands in slot t of `sk` (H rows of
// C a slot); `sfrom` >= 0: the state starts from slot sfrom.
@ lk_ple_conv GpuKit kit GkBuf xin GkBuf gv GkBuf w GkBuf st GkBuf x i C i K i D i batch GkBuf sk i keep i sfrom inout ( Vec GkLaunch ) plan → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `xin` xin ) ( gk_call_dev_in c `gv` gv ) ( gk_call_dev_in c `w` w ) ( gk_call_dev c `st` st ) ( gk_call_dev c `x` x )
    ( gk_call_i64 c `C` C ) ( gk_call_i64 c `K` K ) ( gk_call_i64 c `D` D ) ( gk_call_i64 c `batch` batch )
    ( gk_call_dev c `sk` ? ( gk_buf_ok sk ) sk st ) ( gk_call_i64 c `keep` ? ( gk_buf_ok sk ) keep 0 )
    : String psf ( _lk_psfrom c sk sfrom )
    ^ ( _lk_ew kit c `nl_ple_conv` ( string_data ( string_concat psf ( string_from `if (gid < C) {
    long long ch = gid;
    long long H = (K - 1) * D;
    if (sfrom >= 0) {
        for (long long r = 0; r < H; r++) { ST(st, r * C + ch, LD(sk, sfrom * H * C + r * C + ch)); }
    }
    for (long long t = 0; t < batch; t++) {
        float xv = LD(xin, t * C + ch);
        float acc = LD(w, ch * K + (K - 1)) * xv;
        for (long long j = 0; j < K - 1; j++) { acc += LD(w, ch * K + j) * LD(st, (H - (K - 1 - j) * D) * C + ch); }
        for (long long r = 0; r < H - 1; r++) { ST(st, r * C + ch, LD(st, (r + 1) * C + ch)); }
        ST(st, (H - 1) * C + ch, xv);
        ST(x, t * C + ch, LD(x, t * C + ch) + LD(gv, t * C + ch) + acc / (1.0f + expf(-acc)));
        if (keep != 0 && t < batch - 1) {
            for (long long r = 0; r < H; r++) { ST(sk, t * H * C + r * C + ch, LD(st, r * C + ch)); }
        }
    }
}` ) ) ) C plan )
}

// The rows of the ring that keeps the last raw indexer keys (lk_qsa_pool) of
// blocks of kp: nobody reads one once its block is pooled, so all it has to
// reach over is an unfinished block and the positions a verification may take
// back, QSA_BACK at most.
: i QSA_BACK 12

@ lk_qsa_ring i kp → i { ^ + kp QSA_BACK }

// QSA's pooled keys: every block of kp positions that this batch
// (positions pos0 .. pos0 + batch − 1) completes gets the mean of its raw
// indexer keys (`fresh`: one hd-row a position of the batch; those before it
// in `raw`, position p in row p mod lk_qsa_ring), RMS-normed with gains w and
// rotated (NEOX, the first rd dims) to the position of its first member —
// into pool row b. A thread a block. Takes pos0 (lk_set / PRM).
// `rt` (a buffer: M-RoPE, lk_rope_mt's table and sectors s0 s1 s2) turns
// a pooled key by its block's first row's three positions, as llama.cpp
// does; otherwise by that row's index.
@ lk_qsa_pool GpuKit kit GkBuf raw GkBuf fresh GkBuf w GkBuf pool i hd i kp i rd f base f eps i pos0 GkBuf rt i s0 i s1 i s2 i batch inout ( Vec GkLaunch ) plan → b {
    : ~ GkCall c ( gk_call_new )
    : b mt ( gk_buf_ok rt )
    ( gk_call_dev_in c `raw` raw ) ( gk_call_dev_in c `fresh` fresh ) ( gk_call_dev_in c `w` w ) ( gk_call_i64 c `ring` ( lk_qsa_ring kp ) ) ( gk_call_dev c `pool` pool )
    ? mt { ( gk_call_dev_in c `rt` rt ) ( gk_call_i64 c `s0` s0 ) ( gk_call_i64 c `s1` s1 ) ( gk_call_i64 c `s2` s2 ) } {}
    ( gk_call_i64 c `hd` hd ) ( gk_call_i64 c `kp` kp ) ( gk_call_i64 c `rd` rd ) ( gk_call_f64 c `base` base ) ( gk_call_f64 c `eps` eps )
    : String ppos ( _lk_pscalar c `pos0` pos0 0 1 )
    ( gk_call_i64 c `batch` batch )
    : s posl ? mt `long long sector = j % (s0 + s1 + s2);
            long long sec = 0;
            if (sector % 3 == 1 && sector < 3 * s1) { sec = 1; }
            if (sector % 3 == 2 && sector < 3 * s2) { sec = 2; }
            float pos = LD(rt, b * kp * 3 + sec);` `float pos = (float)(b * kp);`
    : ~ String body ( string_from `if (gid < batch / kp + 1) {
    long long b = pos0 / kp + gid;
    long long last = b * kp + kp - 1;
    if (last >= pos0 && last <= pos0 + batch - 1) {
        float ss = 0.0f;
        for (long long i = 0; i < hd; i++) {
            float v = 0.0f;
            for (long long j = 0; j < kp; j++) {
                long long p = b * kp + j;
                v += p < pos0 ? LD(raw, (p % ring) * hd + i) : LD(fresh, (p - pos0) * hd + i);
            }
            v = v / (float)kp;
            ST(pool, b * hd + i, v);
            ss += v * v;
        }
        float inv = rsqrtf(ss / hd + (float)eps);
        for (long long i = 0; i < hd; i++) { ST(pool, b * hd + i, LD(pool, b * hd + i) * inv * LD(w, i)); }
        long long pairs = rd / 2;
        for (long long j = 0; j < pairs; j++) {
            ` )
    ( string_push_str body posl )
    ( string_push_str body `
            float th = pos * powf((float)base, -2.0f * j / rd);
            float cs = cosf(th);
            float sn = sinf(th);
            float a0 = LD(pool, b * hd + j);
            float a1 = LD(pool, b * hd + j + pairs);
            ST(pool, b * hd + j, a0 * cs - a1 * sn);
            ST(pool, b * hd + j + pairs, a0 * sn + a1 * cs);
        }
    }
}` )
    // CUDA: a thread a value, the norm's sum added up by one, in its order
    ? & <= hd 256 != 0 ( nurl_str_eq ( gk_backend kit ) `cuda` ) {
        : ~ String fast ( string_from `SHARED_F(vs, 256);
SHARED_F(iv, 1);
long long b = pos0 / kp + bid;
long long last = b * kp + kp - 1;
bool live = bid < batch / kp + 1 && last >= pos0 && last <= pos0 + batch - 1;
if (live && tid < hd) {
    float v = 0.0f;
    for (long long j = 0; j < kp; j++) {
        long long p = b * kp + j;
        v += p < pos0 ? LD(raw, (p % ring) * hd + tid) : LD(fresh, (p - pos0) * hd + tid);
    }
    ST(vs, tid, v / (float)kp);
}
SYNC();
if (live && tid == 0) {
    float ss = 0.0f;
    for (long long i = 0; i < hd; i++) { float v = LD(vs, i); ss += v * v; }
    ST(iv, 0, rsqrtf(ss / hd + (float)eps));
}
SYNC();
if (live && tid < hd) {
    float inv = LD(iv, 0);
    long long pairs = rd / 2;
    if (tid < 2 * pairs) {
        long long j = tid < pairs ? tid : tid - pairs;
        ` )
        ( string_push_str fast posl )
        ( string_push_str fast `
        float th = pos * powf((float)base, -2.0f * j / rd);
        float cs = cosf(th);
        float sn = sinf(th);
        float a0 = LD(vs, j) * inv * LD(w, j);
        float a1 = LD(vs, j + pairs) * inv * LD(w, j + pairs);
        ST(pool, b * hd + tid, tid < pairs ? a0 * cs - a1 * sn : a0 * sn + a1 * cs);
    } else { ST(pool, b * hd + tid, LD(vs, tid) * inv * LD(w, tid)); }
}` )
        ^ ( _lk_rec kit c ? mt `nl_qsa_pool_w_mt` `nl_qsa_pool_w` ( string_data ( string_concat ppos fast ) ) + / batch kp 1 ? <= hd 128 128 256 plan )
    } {}
    ^ ( _lk_rec kit c ? mt `nl_qsa_pool_mt` `nl_qsa_pool` ( string_data ( string_concat ppos body ) ) ( gk_grid + / batch kp 1 256 ) 256 plan )
}

// The batch's last raw keys into the ring, once its blocks are pooled. Takes
// pos0, as lk_qsa_pool does.
@ lk_qsa_keep GpuKit kit GkBuf raw GkBuf fresh i hd i kp i pos0 i batch inout ( Vec GkLaunch ) plan → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev c `raw` raw ) ( gk_call_dev_in c `fresh` fresh )
    : i ring ( lk_qsa_ring kp )
    ( gk_call_i64 c `hd` hd ) ( gk_call_i64 c `ring` ring )
    : i n ? < batch ring batch ring
    ( gk_call_i64 c `n` n ) ( gk_call_i64 c `from` - batch n )
    : String ppos ( _lk_pscalar c `pos0` pos0 0 1 )
    ^ ( _lk_ew kit c `nl_qsa_keep` ( string_data ( string_concat ppos ( string_from `if (gid < n * hd) {
    long long r = from + gid / hd;
    ST(raw, ((pos0 + r) % ring) * hd + gid % hd, LD(fresh, r * hd + gid % hd));
}` ) ) ) * n hd plan )
}

// The pooled keys one block of a chunk's scores walks (nl_qsa_score_t).
: i QSA_RUN 256

// The blocks a chunk's scores are at least split into, by positions where there
// are not so many runs: enough for every unit of the device to have some.
: i QSA_BLOCKS 512
// … and how many positions and keys a thread of it scores at once.
: i QSA_TP 2
: i QSA_TK 2

// QSA's block scores, for the positions past their budget: position b
// (pos0 + b) sees its ncb = (pos + 1) / kp complete blocks, and while ncb
// ≤ topkb it attends every earlier position (nothing to score); past it
// block k < ncb scores Σ_h relu(q[b, h] · pool[k]) / √dhi over the nhi
// indexer heads (q, pool normed and rotated). A thread a (position, block)
// on the CPU backend; on CUDA a 256-thread block a (position, 256-block
// tile) with the position's queries in shared memory (nl_qsa_score_w) — or,
// for a prompt's chunk, eight positions at once (nl_qsa_score_t), the same
// scores bit for bit.
@ lk_qsa_score GpuKit kit GkBuf iq GkBuf pool GkBuf isc i nhi i dhi i kp i topkb i pos0 i batch i maxblk inout ( Vec GkLaunch ) plan → b {
    ^ ( lk_qsa_score_w kit iq ( gk_buf_none GK_F32 ) pool isc nhi dhi kp topkb pos0 0 batch maxblk plan )
}

// … for positions b0 … b0 + batch − 1 of a chunk at pos0, their scores in
// rows 0 … of isc (a long context's rows come a part of the chunk at a time:
// a chunk's are gigabytes); and with `wts`, a weight a (position, head):
//   Σ_h wts[b, h] · relu(q[b, h] · pool[k]) / √(dhi·nhi)
// With blocks of one position that is DeepSeek sparse attention's lightning
// indexer (NemoChonk's attention).
@ lk_qsa_score_w GpuKit kit GkBuf iq GkBuf wts GkBuf pool GkBuf isc i nhi i dhi i kp i topkb i pos0 i b0 i batch i maxblk inout ( Vec GkLaunch ) plan → b {
    : ~ GkCall c ( gk_call_new )
    : b wd ( gk_buf_ok wts )
    ? wd { ( gk_call_dev_in c `iw` wts ) } {}
    ( gk_call_i64 c `b0` b0 )
    ( gk_call_dev_in c `iq` iq ) ( gk_call_dev_in c `pool` pool ) ( gk_call_dev c `isc` isc )
    ( gk_call_i64 c `nhi` nhi ) ( gk_call_i64 c `dhi` dhi ) ( gk_call_i64 c `kp` kp ) ( gk_call_i64 c `topkb` topkb )
    : String ppos ( _lk_pscalar c `pos0` pos0 0 1 )
    ( gk_call_i64 c `batch` batch ) ( gk_call_i64 c `maxblk` maxblk )
    : ~ String serial ( string_concat ppos ( string_from `if (gid < batch * maxblk) {
    long long b = gid / maxblk;
    long long k = gid % maxblk;
    long long ncb = (pos0 + b0 + b + 1) / kp;
    if (ncb > topkb && k < ncb) {
        WIN(kr, pool, k * dhi, dhi);
        float s = 0.0f;
        for (long long h = 0; h < nhi; h++) {
            WIN(qr, iq, ((b0 + b) * nhi + h) * dhi, dhi);
            float d = 0.0f;
            for (int j = 0; j < LEN(qr) && j < LEN(kr); j++) { d += LD(qr, j) * LD(kr, j); }
            s += WTS(d > 0.0f ? d : 0.0f);
        }
        ST(isc, gid, s / sqrtf((float)DEN));
    }
}` ) )
    // (the weight of head h, and what the sum is scaled by)
    : s wtx `LD(iw, (b0 + b) * nhi + h) * (`
    : s den ? wd `dhi * nhi` `dhi`
    = serial ( string_replace ( string_replace serial `WTS(` ? wd wtx `(` ) `DEN` den )
    : b cuda != 0 ( nurl_str_eq ( gk_backend kit ) `cuda` )
    ? & cuda ( __lk_qsa_tiles nhi dhi batch ) {
        : ~ String tag ( string_new )
        ( string_push_int tag nhi ) ( string_push_char tag ? wd 119 46 ) ( string_push_int tag dhi ) ( string_push_str tag ( string_data ppos ) )
        // (a run of keys is read once for as many positions as a block takes:
        // all of them, where the runs alone keep the device busy)
        : i runs / + maxblk - QSA_RUN 1 QSA_RUN
        : i groups / + batch 7 8
        : i parts / + QSA_BLOCKS - runs 1 runs
        : i gper ? >= parts groups 1 / + groups - parts 1 parts
        ( gk_call_i64 c `gper` gper )
        ^ ( _lk_rec_tag kit c `nl_qsa_score_t` ( string_data tag ) \ → String { ^ ( string_concat ppos ( __lk_qsa_tile_body nhi dhi wd ) ) }
        * / + groups - gper 1 gper runs / 512 * QSA_TP QSA_TK plan )
    } {}
    ? & cuda <= * nhi dhi 4096 {
        // CUDA, and the indexer shape fits the shared cap: one 256-thread
        // block per position and 8 blocks k, 8 warps a block, each warp one
        // k. The position's nhi·dhi queries load into shared memory once a
        // block; within a warp the lanes stride through the pool row
        // coalesced (lane j reads elements j, j+32, j+64, …) and fold their
        // partials with SHFL_DOWN — the shuffle sits OUTSIDE the
        // thread-dependent guard (the checker requires every if/for/while
        // around a shuffle to decide the same for the whole block), so
        // inactive warps shuffle zeros. The per-lane dependency chain is
        // dhi/32 long instead of dhi, and the global loads are one
        // contiguous span a warp instead of one element a thread.
        : i wpb 8
        : i nblocks / + maxblk - wpb 1 wpb
        ^ ( _lk_rec kit c `nl_qsa_score_w` ( string_data ( string_concat ppos ( string_replace ( string_replace ( string_from `SHARED_F(qs, 4096);
long long wpb = 8;
long long nblocks = (maxblk + wpb - 1) / wpb;
long long b = bid / nblocks;
long long kb = (bid % nblocks) * wpb;
long long ncb = (pos0 + b0 + b + 1) / kp;
long long nq = nhi * dhi;
for (long long i = tid; i < nq && i < 4096; i += 256) { ST(qs, i, LD(iq, (b0 + b) * nq + i)); }
SYNC();
long long w = tid >> 5;
long long lane = tid & 31;
long long k = kb + w;
bool active = ncb > topkb && k < ncb;
float s = 0.0f;
for (long long h = 0; h < nhi; h++) {
    float d = 0.0f;
    if (active) {
        for (long long j = lane; j < dhi && h * dhi + j < 4096; j += 32) { d += LD(qs, h * dhi + j) * LD(pool, k * dhi + j); }
    }
    for (int off = 16; off > 0; off >>= 1) { d += SHFL_DOWN(d, off); }
    if (active && lane == 0) { s += WTS(d > 0.0f ? d : 0.0f); }
}
if (active && lane == 0) { ST(isc, b * maxblk + k, s / sqrtf((float)DEN)); }
` ) `WTS(` ? wd wtx `(` ) `DEN` den ) ) ) * batch nblocks 256 plan )
    } {
        // the CPU backend, and indexer shapes past the shared cap, keep the
        // serial body
        ^ ( _lk_ew kit c `nl_qsa_score` ( string_data serial ) * batch maxblk plan )
    }
}

// A chunk's scores as a product. Position by position every score reads its
// pooled key from global memory: a chunk of 512 at 64k positions reads 8 MB
// of keys 512 times over. Here a block takes QSA_RUN keys, 64 of them at a
// time in shared memory, and as many positions as keep the device busy, eight
// at a time beside them; a thread two positions and two keys. The threads of a
// warp read 32 keys at once: the k-th one's row is turned by 4 · k elements, so
// that they meet eight of the memory's banks instead of one.
// Do 8 positions' queries and 64 keys fit a block's shared memory, and is the
// chunk worth a tile?
@ __lk_qsa_tiles i nhi i dhi i batch → b {
    ^ & & >= batch 16 <= * nhi dhi 512 & == 0 % dhi 32 <= dhi 128
}

// nl_qsa_score_w sums a dot product in 32 lanes — lane l the elements l,
// l + 32, … — and folds the lanes with shuffles 16, 8, 4, 2, 1 apart. The
// same sum, of the same roundings, for one thread: a lane after the other in
// the order the folds' tree is walked depth first (the lane's five bits
// reversed: 0 16 8 24 4 …), with one partial sum a level of the tree. In
// shared memory a row lies in that order, a lane's elements side by side. A
// thread does so for QSA_TP positions and QSA_TK keys at once, every head.
@ __lk_qsa_tile_body i nhi i dhi b wd → String {
    : i nt / dhi 32
    : i nth / 512 * QSA_TP QSA_TK
    : ~ String o ( string_from `SHARED_F(qs, 4096);
SHARED_F(ks, 8192);
long long runs = (maxblk + 255) / 256;
long long bofs = b0;
long long bt0 = (bid / runs) * gper * 8;
long long k0 = (bid % runs) * 256;
long long bt1 = bt0 + gper * 8 < batch ? bt0 + gper * 8 : batch;
long long most = (pos0 + bofs + bt1) / kp;
if (bt0 < bt1 && most > topkb && k0 < most) {
    int pa = QTP * (int)(tid / (64 / QTK));
    int ca = (int)(tid % (64 / QTK));
    int turn = (4 * ca) IN_ROW;
    float scale = sqrtf((float)DEN);
    for (int run = 0; run < 4; run++) {
        long long kt = k0 + run * 64;
        if (kt < most) {
            for (int i = (int)tid; i < 64 * DHI; i += NTID) {
                int j = i % DHI;
                int l = ((j & 1) << 4) | ((j & 2) << 2) | (j & 4) | ((j & 8) >> 2) | ((j & 16) >> 4);
                ST(ks, i - j + ((l * (DHI / 32) + (j >> 5) + 4 * ((i / DHI) & (64 / QTK - 1))) IN_ROW), LD(pool, kt * DHI + i));
            }
        for (long long bt = bt0; bt < bt1; bt += 8) {
            for (int i = (int)tid; i < 8 * NQ; i += NTID) {
                int j = i % DHI;
                int l = ((j & 1) << 4) | ((j & 2) << 2) | (j & 4) | ((j & 8) >> 2) | ((j & 16) >> 4);
                ST(qs, i - j + l * (DHI / 32) + (j >> 5), LD(iq, (bofs + bt) * NQ + i));
            }
            SYNC();
` )
    // x: the lane at hand, y1 … y5: the sums that wait, a level each
    : ~ i p 0
    ~ < p QSA_TP {
        : ~ i k 0
        ~ < k QSA_TK {
            : ~ i h 0
            ~ < h nhi {
                ( string_push_str o `            float ` )
                : ~ i l 0
                ~ < l 6 {
                    ( string_push_str o ? == l 0 `x` `y` ) ( string_push_int o l ) ( __lk_qsa_pair o p k h )
                    ( string_push_str o ? < l 5 `, ` `;\n` )
                    = l + l 1
                }
                = h + h 1
            }
            = k + k 1
        }
        = p + p 1
    }
    : ~ i n 0
    ~ < n 32 {
        ( string_push_str o `            {\n` )
        : ~ i k 0
        ~ < k QSA_TK { ( __lk_qsa_lane o `ks` `a` k `(ca + (64 / QTK) * ` k `) * DHI + ((turn + ` * n nt nt ) = k + k 1 }
        = p 0
        ~ < p QSA_TP {
            : ~ i h 0
            ~ < h nhi {
                ( __lk_qsa_lane o `qs` `q` + * p nhi h `(pa + ` p `) * NQ + ` + * h dhi * n nt nt )
                = k 0
                ~ < k QSA_TK {
                    : String nm ( string_new )
                    ( __lk_qsa_pair nm p k h )
                    ( string_push_str o `            x0` ) ( string_push_str o ( string_data nm ) ) ( string_push_str o ` = 0.0f;` )
                    : ~ i t 0
                    ~ < t nt {
                        ( string_push_str o ` x0` ) ( string_push_str o ( string_data nm ) )
                        ( string_push_str o ` += q` ) ( string_push_int o + * p nhi h ) ( string_push_char o 95 ) ( string_push_int o t )
                        ( string_push_str o ` * a` ) ( string_push_int o k ) ( string_push_char o 95 ) ( string_push_int o t ) ( string_push_char o 59 )
                        = t + t 1
                    }
                    // (up the tree as far as this lane completes it)
                    : ~ i l 0
                    ~ & < l 5 == & >> n l 1 1 {
                        = l + l 1
                        ( string_push_str o ` x0` ) ( string_push_str o ( string_data nm ) ) ( string_push_str o ` = y` ) ( string_push_int o l ) ( string_push_str o ( string_data nm ) )
                        ( string_push_str o ` + x0` ) ( string_push_str o ( string_data nm ) ) ( string_push_char o 59 )
                    }
                    ? < l 5 {
                        ( string_push_str o ` y` ) ( string_push_int o + l 1 ) ( string_push_str o ( string_data nm ) )
                        ( string_push_str o ` = x0` ) ( string_push_str o ( string_data nm ) ) ( string_push_char o 59 )
                    } {}
                    ( string_push_char o 10 )
                    = k + k 1
                }
                = h + h 1
            }
            = p + p 1
        }
        ( string_push_str o `            }\n` )
        = n + n 1
    }
    = p 0
    ~ < p QSA_TP {
        : ~ i k 0
        ~ < k QSA_TK {
            ( string_push_str o `            {
                long long p = bt + pa + ` ) ( string_push_int o p ) ( string_push_str o `;
                long long k = kt + ca + (64 / QTK) * ` ) ( string_push_int o k ) ( string_push_str o `;
                long long ncb = (pos0 + bofs + p + 1) / kp;
                float s = 0.0f;
               ` )
            : ~ i h 0
            ~ < h nhi {
                : String nm ( string_from `x0` )
                ( __lk_qsa_pair nm p k h )
                ( string_push_str o ` s += ` )
                ? wd { ( string_push_str o `LD(iw, (bofs + p) * NHI + ` ) ( string_push_int o h ) ( string_push_str o `) * ` ) } {}
                ( string_push_str o `(` ) ( string_push_str o ( string_data nm ) ) ( string_push_str o ` > 0.0f ? ` ) ( string_push_str o ( string_data nm ) ) ( string_push_str o ` : 0.0f);` )
                = h + h 1
            }
            ( string_push_str o `
                if (p < batch && ncb > topkb && k < ncb) { ST(isc, p * maxblk + k, s / scale); }
            }
` )
            = k + k 1
        }
        = p + p 1
    }
    ( string_push_str o `            SYNC();
        }
        }
    }
}
` )
    : String tp ( string_new )
    ( string_push_int tp QSA_TP )
    : String tk ( string_new )
    ( string_push_int tk QSA_TK )
    : String th ( string_new )
    ( string_push_int th nth )
    : String dh ( string_new )
    ( string_push_int dh dhi )
    : String nq ( string_new )
    ( string_push_int nq * nhi dhi )
    : String nh ( string_new )
    ( string_push_int nh nhi )
    // (where a turned row begins again: a mask will do for a power of two)
    = o ( string_replace o `IN_ROW` ? == 0 & dhi - dhi 1 `& (DHI - 1)` `% DHI` )
    = o ( string_replace ( string_replace o `DEN` ? wd `NQ` `DHI` ) `NHI` ( string_data nh ) )
    = o ( string_replace ( string_replace o `DHI` ( string_data dh ) ) `NQ` ( string_data nq ) )
    ^ ( string_replace ( string_replace ( string_replace o `QTP` ( string_data tp ) ) `QTK` ( string_data tk ) ) `NTID` ( string_data th ) )
}

// _<position><key><head>, a pair's part of its variables' names
@ __lk_qsa_pair String o i p i k i h → v {
    ( string_push_char o 95 ) ( string_push_int o p ) ( string_push_char o 95 ) ( string_push_int o k ) ( string_push_char o 95 ) ( string_push_int o h )
}

// A lane's elements out of shared `arr`: <v><idx>_0 … from `pre` n `mid` off on.
@ __lk_qsa_lane String o s arr s v i idx s pre i n s mid i off i nt → v {
    ( string_push_str o `            float ` )
    : ~ i t 0
    ~ < t nt { ( string_push_str o v ) ( string_push_int o idx ) ( string_push_char o 95 ) ( string_push_int o t ) ( string_push_str o ? < + t 1 nt `, ` `; ` ) = t + t 1 }
    = t 0
    ~ < t ? == nt 4 1 nt {
        ( string_push_str o ? == nt 4 `LD4(` `` )
        ? == nt 4 {} { ( string_push_str o v ) ( string_push_int o idx ) ( string_push_char o 95 ) ( string_push_int o t ) ( string_push_str o ` = LD(` ) }
        ( string_push_str o arr ) ( string_push_str o `, ` ) ( string_push_str o pre ) ( string_push_int o n ) ( string_push_str o mid ) ( string_push_int o + off t )
        ? != 0 ( nurl_str_eq arr `ks` ) { ( string_push_str o `) IN_ROW)` ) } {}
        ? == nt 4 {
            : ~ i e 0
            ~ < e 4 { ( string_push_str o `, ` ) ( string_push_str o v ) ( string_push_int o idx ) ( string_push_char o 95 ) ( string_push_int o e ) = e + e 1 }
        } {}
        ( string_push_str o `); ` )
        = t + t 1
    }
    ( string_push_char o 10 )
}

// The longest row the block selection counts (__lk_qsa_sel_body): a warp's
// keys by their part of the range in 16 bits. Of 256 threads each reads every
// 256th group of four, so 511 groups a thread, 65 408 keys a warp: one group
// more and a warp of equal keys counts 0, and one in the part above. (512
// threads take twice as many, and counting each half of a warp by itself
// twice as many again: a window of 1 048 576 positions, one a block.)
: i QSA_SEL_MAX 523264

// QSA's selection: for position b the keys it attends, as a row of
// `lmax + 1` floats in `idx` — idx[0] the count, 0 when the position is
// within its budget (it attends every earlier position: the dense path),
// else the tokens of its topkb best-scoring blocks (as HF picks them: the
// topkb largest scores; of equal ones the first by index) followed by its
// incomplete tail ncb·kp … pos. `scr` is a row of maxblk floats a position
// (quickselect's scratch). For the f32 cache (`mask` 1) the selection is
// written as `sel` instead: sel[b·maxpos + t] 1 for an attended key, 0
// not (lk_attn's use_sel). A thread a position on the CPU backend and for
// the f32 cache's mask; on CUDA with a quantised cache a 256-thread block a
// position (nl_qsa_select_w below), which picks the same set without any
// serial pass over global memory.
@ lk_qsa_select GpuKit kit GkBuf isc GkBuf scr GkBuf idx GkBuf sel i mask i kp i topkb i lmax i pos0 i batch i maxblk i maxpos inout ( Vec GkLaunch ) plan → b {
    ^ ( lk_qsa_select_b kit isc scr idx sel mask kp topkb lmax pos0 0 batch maxblk maxpos plan )
}

// … for positions b0 … b0 + batch − 1 of a chunk at pos0 (lk_qsa_score_w):
// their scores are rows 0 … of isc, their keys go to rows b0 … of idx (and
// of sel).
@ lk_qsa_select_b GpuKit kit GkBuf isc GkBuf scr GkBuf idx GkBuf sel i mask i kp i topkb i lmax i pos0 i b0 i batch i maxblk i maxpos inout ( Vec GkLaunch ) plan → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_i64 c `b0` b0 )
    ( gk_call_dev_in c `isc` isc ) ( gk_call_dev c `scr` scr ) ( gk_call_dev c `idx` idx ) ( gk_call_dev c `sel` sel )
    ( gk_call_i64 c `mask` mask ) ( gk_call_i64 c `kp` kp ) ( gk_call_i64 c `topkb` topkb ) ( gk_call_i64 c `lmax` lmax )
    : String ppos ( _lk_pscalar c `pos0` pos0 0 1 )
    ( gk_call_i64 c `batch` batch ) ( gk_call_i64 c `maxblk` maxblk ) ( gk_call_i64 c `maxpos` maxpos )
    : String sel_serial ( string_concat ppos ( string_from `if (gid < batch) {
    long long pos = pos0 + b0 + gid;
    long long ncb = (pos + 1) / kp;
    long long ib = (b0 + gid) * (lmax + 1);
    if (ncb <= topkb) {
        if (mask != 0) {
            for (long long t = 0; t < maxpos; t++) { ST(sel, (b0 + gid) * maxpos + t, t <= pos ? 1.0f : 0.0f); }
        } else {
            ST(idx, ib, 0.0f);
        }
    } else {
        WIN(sr, isc, gid * maxblk, ncb);
        WIN(out, scr, gid * maxblk, ncb);
        for (int t = 0; t < LEN(sr); t++) { ST(out, t, LD(sr, t)); }
        long long lo = 0;
        long long hi = ncb - 1;
        long long kk = topkb - 1;
        float thr = 0.0f;
        int found = 0;
        while (found == 0) {
            if (lo >= hi) {
                thr = LD(out, lo);
                found = 1;
            } else {
                float a = LD(out, lo);
                float m = LD(out, lo + (hi - lo) / 2);
                float z = LD(out, hi);
                float p = a > m ? (m > z ? m : (a > z ? z : a)) : (a > z ? a : (m > z ? z : m));
                long long lt = lo;
                long long i = lo;
                long long gt = hi;
                while (i <= gt) {
                    float v = LD(out, i);
                    if (v > p) {
                        ST(out, i, LD(out, lt));
                        ST(out, lt, v);
                        lt++;
                        i++;
                    } else if (v < p) {
                        ST(out, i, LD(out, gt));
                        ST(out, gt, v);
                        gt--;
                    } else {
                        i++;
                    }
                }
                if (kk < lt) {
                    hi = lt - 1;
                } else if (kk > gt) {
                    lo = gt + 1;
                } else {
                    thr = p;
                    found = 1;
                }
            }
        }
        long long more = 0;
        for (int t = 0; t < LEN(sr); t++) { if (LD(sr, t) > thr) { more++; } }
        long long left = topkb - more;
        long long n = 0;
        if (mask != 0) {
            for (long long t = 0; t < maxpos; t++) { ST(sel, (b0 + gid) * maxpos + t, 0.0f); }
        }
        for (int k = 0; k < LEN(sr); k++) {
            float sk = LD(sr, k);
            int keep = 0;
            if (sk > thr) { keep = 1; } else if (sk == thr && left > 0) { keep = 1; left--; }
            if (keep != 0) {
                for (long long j = 0; j < kp; j++) {
                    long long t = (long long)k * kp + j;
                    if (mask != 0) { ST(sel, (b0 + gid) * maxpos + t, 1.0f); } else { ST(idx, ib + 1 + n, (float)t); }
                    n++;
                }
            }
        }
        for (long long t = ncb * kp; t <= pos; t++) {
            if (mask != 0) { ST(sel, (b0 + gid) * maxpos + t, 1.0f); } else { ST(idx, ib + 1 + n, (float)t); }
            n++;
        }
        if (mask == 0) { ST(idx, ib, (float)n); }
    }
}` ) )
    : b fours & & == 0 % maxblk 4 == 0 % . isc dptr 16 == 0 % . scr dptr 16
    ? | | | != 0 ( nurl_str_eq ( gk_backend kit ) `cpu` ) != mask 0 ! fours > maxblk * 4 QSA_SEL_MAX {
        // the CPU backend and the f32 cache's sel mask keep the serial walk
        // (and rows that cannot be read four scores at a time — the caller
        // makes them so, __lm_qsa_blocks — or are longer than the counts
        // hold)
        ^ ( _lk_ew kit c `nl_qsa_select` ( string_data sel_serial ) batch plan )
    } {
        // CUDA with a quantised cache: a 256-thread block a position. The
        // kept set is exactly the serial walk's — the topkb largest scores,
        // of equal ones the first by index — found without any serial pass
        // over global memory (__lk_qsa_sel_body). A step's position has the
        // device to itself: over a long row a block of 512 threads hides
        // more of memory's latency. A chunk's blocks hide each other's.
        // (… and one of 512 counts rows twice as long)
        : i nt ? | > maxblk QSA_SEL_MAX & < batch 16 > maxblk 32768 512 256
        : b halves > maxblk * 2 QSA_SEL_MAX
        // (a long row: picked from the few its sample leaves, siftkern.nu; what
        // follows is for the positions that did not work out)
        : b sifted ( lk_sel_sift kit isc scr idx kp topkb lmax pos0 b0 batch maxblk plan )
        : ~ String tag ( string_new )
        ( string_push_int tag nt ) ( string_push_char tag ? halves 104 46 ) ( string_push_str tag ? sifted `s` `` ) ( string_push_int tag kp ) ( string_push_str tag ( string_data ppos ) )
        ^ ( _lk_rec_tag kit c `nl_qsa_select_w` ( string_data tag ) \ → String { ^ ( string_concat ppos ? sifted ( string_replace ( __lk_qsa_sel_body nt kp halves ) `if (ncb <= topkb) {` ( string_data ( string_concat ( string_concat ( string_from `if (` ) ( string_from ( lk_sel_done ) ) ) ( string_from `) {
} else if (ncb <= topkb) {` ) ) ) ) ( __lk_qsa_sel_body nt kp halves ) ) } batch nt plan )
    }
}

// A position's selection by a block of `nt` threads. The topkb-th largest key
// ks: each pass counts the keys in sixteen parts of the range it is known to
// lie in and keeps one part, eight passes for 32 bits. The fourth pass writes
// each thread's keys still in the range to scr, and the later ones read only
// those — none once a part's lower bound cuts off exactly topkb (done). Then
// a warp takes a run of blocks, 512 at a time in order, and gives each kept
// one its place: those over ks before it, and the equal ones as far as they
// are needed. The incomplete tail comes after them. A thread reads sixteen
// keys at a time, as four aligned groups: what a block waits for is memory's
// latency, and it has few warps to fill the wait with.
@ __lk_qsa_sel_body i nt i kp b halves → String {
    : i nw / nt 32
    // (the words of counts a warp leaves: four, or four of each half — its even
    // lanes and its odd ones, which the last fold would add)
    : i cw ? halves 8 4
    : ~ String o ( string_from `SHARED_L(red, ` )
    ( string_push_int o + * cw nw 16 )
    ( string_push_str o `);
long long b = bid;
long long pos = pos0 + b0 + b;
int ncb = (int)((pos + 1) / KP);
long long ib = (b0 + b) * (lmax + 1);
if (ncb <= topkb) {
    if (tid == 0) { ST(idx, ib, 0.0f); }
} else {
    int lane = (int)(tid & 31);
    int wv = (int)(tid >> 5);
    long long base = b * maxblk;
    long long own = base + 4 * tid;
    int first = 4 * (int)tid;
    int n = ncb > first ? (ncb - first + GSTEP - 1) / GSTEP : 0;
    int m = 0;
    unsigned int lo = 0;
    long long above = 0;
    int done = 0;
    for (int pass = 0; pass < 8; pass++) {
        int shift = 28 - 4 * pass;
        long long w0 = 0;
        long long w1 = 0;
        long long w2 = 0;
        long long w3 = 0;
        if (done == 0 && pass < 3) {
` )
    ( __lk_qsa_sel_scan o nt 0 )
    ( string_push_str o `        }
        if (done == 0 && pass == 3) {
` )
    ( __lk_qsa_sel_scan o nt 1 )
    ( string_push_str o `        }
        if (done == 0 && pass > 3) {
            int had = m;
            m = 0;
` )
    ( __lk_qsa_sel_scan o nt 2 )
    ( string_push_str o `        }
        for (int off = 16; off > FOLD; off >>= 1) {
            w0 += SHFL_XOR(w0, off);
            w1 += SHFL_XOR(w1, off);
            w2 += SHFL_XOR(w2, off);
            w3 += SHFL_XOR(w3, off);
        }
        int cword = lane / (CW / 4);
        if (lane < CW) { ST(red, wv * CW + lane, cword < 2 ? (cword == 0 ? w0 : w1) : (cword == 2 ? w2 : w3)); }
        SYNC();
        if (tid < 16) {
            long long all = 0;
            for (int w = 0; w < NW * (CW / 4); w++) { all += (LD(red, WORD) >> ((tid & 3) * 16)) & 65535; }
            ST(red, NW * CW + tid, all);
        }
        SYNC();
        if (done == 0) {
            unsigned int part = 0;
            int found = 0;
            for (int d = 15; d >= 0; d--) {
                long long nd = LD(red, NW * CW + d);
                if (found == 0) {
                    if (above + nd >= topkb) {
                        found = 1;
                        part = (unsigned int)d;
                        done = above + nd == topkb ? 1 : 0;
                    } else {
                        above += nd;
                    }
                }
            }
            lo += part << shift;
        }
        SYNC();
    }
    long long ks = (long long)lo - 2147483648 - (done != 0 ? 1 : 0);
    long long need = done != 0 ? 0 : topkb - above;
    int rows = (ncb + NW * 512 - 1) / (NW * 512);
    int k0 = wv * rows * 512 + lane * 16;
    long long g = 0;
    long long e = 0;
    for (int i = 0; i < rows; i++) {
` )
    ( __lk_qsa_sel_row o )
    ( string_push_str o `        g += cnt & 65535;
        e += cnt >> 16;
    }
    for (int off = 16; off > 0; off >>= 1) { g += SHFL_XOR(g, off); e += SHFL_XOR(e, off); }
    if (lane == 0) { ST(red, wv, g); ST(red, NW + wv, e); }
    SYNC();
    g = 0;
    e = 0;
    for (int w = 0; w < NW; w++) {
        if (w < wv) { g += LD(red, w); e += LD(red, NW + w); }
    }
    for (int i = 0; i < rows; i++) {
` )
    ( __lk_qsa_sel_row o )
    ( string_push_str o `        int before = 0;
        int all = cnt;
        for (int off = 1; off < 32; off <<= 1) {
            int o = SHFL_XOR(all, off);
            before += (lane & off) != 0 ? o : 0;
            all += o;
        }
        long long eb = e + (before >> 16);
        long long to = ib + 1 + (g + (before & 65535) + (eb < need ? eb : need)) * KP;
        while (em != 0 && eb < need) {
            int low = em & (0 - em);
            gm |= low;
            em ^= low;
            eb++;
        }
        while (gm != 0) {
            int low = gm & (0 - gm);
            int tok = (k + (int)(FKEY((float)low) >> 23) - 127) * KP;
            for (int t = 0; t < KP; t++) { ST(idx, to + t, (float)(tok + t)); }
            to += KP;
            gm ^= low;
        }
        g += all & 65535;
        e += all >> 16;
    }
    long long tail0 = (long long)ncb * KP;
    for (long long t = tail0 + tid; t <= pos; t += NTH) {
        ST(idx, ib + 1 + topkb * KP + (t - tail0), (float)t);
    }
    if (tid == 0) { ST(idx, ib, (float)(topkb * KP + (pos - tail0 + 1))); }
}` )
    : ~ i v 0
    ~ < v 4 {
        : String x ( string_new )
        ( string_push_int x ? == v 0 nt ? == v 1 * 4 nt ? == v 2 nw kp )
        = o ( string_replace o ? == v 0 `NTH` ? == v 1 `GSTEP` ? == v 2 `NW` `KP` ( string_data x ) )
        = v + v 1
    }
    // (word tid / 4 of warp w; of a half: warp w / 2's, lanes 2 · word and the next)
    = o ( string_replace ( string_replace o `FOLD` ? halves `1` `0` ) `WORD` ? halves `(w >> 1) * 8 + 2 * (tid >> 2) + (w & 1)` `w * 4 + (tid >> 2)` )
    ^ ( string_replace o `CW` ? halves `8` `4` )
}

// A pass over a thread's keys, counted into w0 … w3 by their part of the
// range: all of them out of isc (kind 0), the same with those in the range
// written to scr (1), or the ones written before, four at a time (2). The
// counts gather in bytes, 240 keys at most, then in 16 bits.
@ __lk_qsa_sel_scan String o i nt i kind → v {
    : i per ? == kind 2 1 4
    : String head ( string_from `            for (int j0 = 0; j0 < NG; j0 += 60) {
                int j1 = j0 + 60 < NG ? j0 + 60 : NG;
                unsigned int c0 = 0;
                unsigned int c1 = 0;
                unsigned int c2 = 0;
                unsigned int c3 = 0;
                for (int j = j0; j < j1; j += PER) {
                    long long at = own + (long long)GSTEP * j;
` )
    ( string_push_str o ( string_data ( string_replace ( string_replace head `NG` ? == kind 2 `(had + 3) / 4` `n` ) `PER` ? == kind 2 `1` `4` ) ) )
    ? == kind 2 {} { ( string_push_str o `                    int k = first + GSTEP * j;\n` ) }
    : ~ i g 0
    ~ < g per {
        ( string_push_str o `                    float ` )
        : ~ i e 0
        ~ < e 4 { ( string_push_str o ? > e 0 `, x` `x` ) ( string_push_int o + * 4 g e ) = e + e 1 }
        ( string_push_str o `;\n                    LD4(` ) ( string_push_str o ? == kind 2 `scr` `isc` ) ( string_push_str o `, at + ` ) ( string_push_int o * * 4 nt g )
        = e 0
        ~ < e 4 { ( string_push_str o `, x` ) ( string_push_int o + * 4 g e ) = e + e 1 }
        ( string_push_str o `);\n` )
        = g + g 1
    }
    : ~ i x 0
    ~ < x * 4 per {
        : String n ( string_new )
        ( string_push_int n x )
        : String off ( string_new )
        ( string_push_int off + * * 4 nt / x 4 % x 4 )
        : String one ( string_replace ( string_from `                    unsigned int d@ = IN ? ((unsigned int)(FKEY(x@) + 2147483648) - lo) >> shift : 16;
                    unsigned int o@ = d@ < 16 ? (unsigned int)1 << ((d@ & 3) * 8) : 0;
                    c0 += d@ < 4 ? o@ : 0; c1 += d@ >> 2 == 1 ? o@ : 0; c2 += d@ >> 2 == 2 ? o@ : 0; c3 += d@ >> 2 == 3 ? o@ : 0;
` ) `IN` ? == kind 2 `4 * j + @ < had` `k + OFF < ncb` )
        ( string_push_str o ( string_data ( string_replace ( string_replace one `OFF` ( string_data off ) ) `@` ( string_data n ) ) ) )
        ? == kind 0 {} {
            ( string_push_str o ( string_data ( string_replace ( string_from `                    if (d@ < 16) { ST(scr, own + (long long)GSTEP * (m >> 2) + (m & 3), x@); m++; }\n` ) `@` ( string_data n ) ) ) )
        }
        = x + x 1
    }
    ( string_push_str o `                }
` )
    : ~ i q 0
    ~ < q 4 {
        : String n ( string_new )
        ( string_push_int n q )
        ( string_push_str o ( string_data ( string_replace ( string_from `                w@ += (long long)(c@ & 255) | ((long long)((c@ >> 8) & 255) << 16) | ((long long)((c@ >> 16) & 255) << 32) | ((long long)(c@ >> 24) << 48);\n` ) `@` ( string_data n ) ) ) )
        = q + q 1
    }
    ( string_push_str o `            }\n` )
}

// A lane's sixteen blocks of a row, from block k on: a bit for each over ks
// in gm, for each equal to it in em; cnt how many of each.
@ __lk_qsa_sel_row String o → v {
    ( string_push_str o `        int k = k0 + i * 512;
        long long at = base + k;
        int gm = 0;
        int em = 0;
` )
    ( __lk_qsa_x16 o `        float x@;\n` )
    ( __lk_qsa_ld16 o )
    ( __lk_qsa_x16 o `        long long y@ = k + @ < ncb ? FKEY(x@) : -4294967296;
        gm |= y@ > ks ? 1 << @ : 0;
        em |= y@ == ks ? 1 << @ : 0;
` )
    ( string_push_str o `        int pg = gm - ((gm >> 1) & 21845);
        int pe = em - ((em >> 1) & 21845);
        pg = (pg & 13107) + ((pg >> 2) & 13107);
        pe = (pe & 13107) + ((pe >> 2) & 13107);
        pg = (pg + (pg >> 4)) & 3855;
        pe = (pe + (pe >> 4)) & 3855;
        int cnt = ((pg + (pg >> 8)) & 31) | (((pe + (pe >> 8)) & 31) << 16);
` )
}

// `what` sixteen times, `@` the number of the time.
@ __lk_qsa_x16 String o s what → v {
    : String src ( string_from what )
    : ~ i k 0
    ~ < k 16 {
        : String n ( string_new )
        ( string_push_int n k )
        ( string_push_str o ( string_data ( string_replace src `@` ( string_data n ) ) ) )
        = k + k 1
    }
}

// x0 … x15: the scores from element `at` on.
@ __lk_qsa_ld16 String o → v {
    : ~ i g 0
    ~ < g 16 {
        ( string_push_str o `        LD4(isc, at + ` ) ( string_push_int o g )
        : ~ i e 0
        ~ < e 4 { ( string_push_str o `, x` ) ( string_push_int o + g e ) = e + e 1 }
        ( string_push_str o `);\n` )
        = g + g 4
    }
}

// lk_copyat at element off = position · offw, the position a scalar a
// recorded step moves — patched (`off`, as lk_copyat's) or, recorded with
// PRM on, read from PRM (QSA's raw indexer keys into their cache).
@ lk_copyat_pos GpuKit kit GkBuf dst GkBuf src i off i offw i n inout ( Vec GkLaunch ) plan → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev c `dst` dst ) ( gk_call_dev_in c `src` src ) ( gk_call_i64 c `n` n )
    : String poff ( _lk_pscalar c `off` off 0 offw )
    ^ ( _lk_ew kit c `nl_copyat_pos` ( string_data ( string_concat poff ( string_from `if (gid < n) { ST(dst, off + gid, LD(src, gid)); }` ) ) ) n plan )
}

// ── a MoE prefill chunk: the experts' rows as GEMMs ──────────────────
//
// A chunk's routed assignments (expid: count · K of them) gathered by
// expert, so each expert's matrix is read once a tile for every position
// routed to it rather than once a (position, expert) matvec: perm holds
// the assignments in expert order (each expert's in assignment order),
// seg[e] where expert e's start (seg[n_expert] the total), toff[e] the
// GEMM tiles before expert e's (tn assignments a tile). Two launches: a
// thread an assignment counts those that come before its own — the order is
// by (expert, assignment), one number each (exact in f32: below 2^24) — which
// is its place; then a thread an expert finds the first place that is its
// own. No atomics, the same order every time. At most LK_MOE_SORT_MAX
// assignments and 512 experts (lk_moe_sort_ok).
: i LK_MOE_SORT_MAX 8192

@ lk_moe_sort_ok i nasn i n_expert → b { ^ & <= nasn LK_MOE_SORT_MAX <= n_expert 512 }

@ lk_moe_sort GpuKit kit GkBuf expid GkBuf perm GkBuf seg GkBuf toff i nasn i n_expert i tn inout ( Vec GkLaunch ) plan → b {
    ? ( lk_moe_sort_ok nasn n_expert ) {} { ^ F }
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `expid` expid ) ( gk_call_dev c `perm` perm ) ( gk_call_i64 c `nasn` nasn )
    ? ( _lk_rec kit c `nl_moe_rank` `SHARED_F(key, 8192);
for (long long a = tid; a < nasn; a += 256) { ST(key, a, (float)(LD(expid, a) * 8192 + a)); }
SYNC();
long long me = bid * 256 + tid;
if (me < nasn) {
    float mine = LD(key, me);
    WIN(all, key, 0, nasn);
    int before = 0;
    for (int a = 0; a < LEN(all); a++) { before += LD(all, a) < mine ? 1 : 0; }
    ST(perm, before, me);
}` / + nasn 255 256 256 plan ) {} { ^ F }
    : ~ GkCall d ( gk_call_new )
    ( gk_call_dev_in d `expid` expid ) ( gk_call_dev_in d `perm` perm ) ( gk_call_dev d `seg` seg ) ( gk_call_dev d `toff` toff )
    ( gk_call_i64 d `nasn` nasn ) ( gk_call_i64 d `n_expert` n_expert ) ( gk_call_i64 d `tn` tn )
    ^ ( _lk_rec kit d `nl_moe_segs` `SHARED_F(st, 513);
SHARED_F(tt, 513);
long long lo = 0;
long long hi = tid < n_expert ? nasn : 0;
while (lo < hi) {
    long long mid = (lo + hi) >> 1;
    if (LD(expid, LD(perm, mid)) < tid) { lo = mid + 1; } else { hi = mid; }
}
if (tid < n_expert) { ST(st, tid, (float)lo); }
if (tid == 0) { ST(st, n_expert, (float)nasn); }
SYNC();
long long n = 0;
if (tid < n_expert) {
    n = (long long)LD(st, tid + 1) - lo;
    ST(tt, tid, (float)((n + tn - 1) / tn));
}
SYNC();
if (tid == 0) {
    float t = 0.0f;
    for (int q = 0; q < n_expert; q++) {
        float k = LD(tt, q);
        ST(tt, q, t);
        t += k;
    }
    ST(tt, n_expert, t);
}
SYNC();
if (tid < n_expert) { ST(seg, tid, lo); ST(toff, tid, (long long)LD(tt, tid)); }
if (tid == 0) { ST(seg, n_expert, nasn); ST(toff, n_expert, (long long)LD(tt, n_expert)); }` 1 512 plan )
}

// The tensor-core GEMM (__lk_gemm) over the experts' segments: block
// (bm, tile) takes 128 rows of the expert whose segment holds that tile
// (toff), and tn of its assignments (perm) — x row (assignment / xk) · gxs,
// output row assignment · gys (the GEMM's own `xs` is its x tile). `gen` is a __lk_gemm kernel; its row, position
// and store lines are rewritten, its weight decoding stays.
@ __lk_gemm_grouped String gen → String { ^ ( __lk_gemm_grouped_sl gen F ) }

// … `sl`: the experts' weights are in the expert cache's slots — expert
// gex's rows are slot XSLOT[gex]'s (model.nu: the streamed experts).
@ __lk_gemm_grouped_sl String gen b sl → String {
    : ~ String o ( string_replace gen `long long bn = bid / nbm;
long long row0 = bm * 128;` `long long tg = bid / nbm;
long long glo = 0;
long long ghi = n_expert;
while (ghi - glo > 1) { long long gmid = (glo + ghi) >> 1; if (LD(XTOFF, gmid) <= tg) { glo = gmid; } else { ghi = gmid; } }
long long gex = (LD(XTOFF, glo) <= tg && tg < LD(XTOFF, glo + 1)) ? glo : -1;
long long seg0 = gex >= 0 ? LD(XSEG, gex) : 0;
long long segn = gex >= 0 ? LD(XSEG, gex + 1) - seg0 : 0;
long long bn = gex >= 0 ? tg - LD(XTOFF, gex) : 0;
long long row0 = bm * 128;` )
    = o ( string_replace o `long long grow = row0 + drow < rows ? row0 + drow : rows - 1;` ? sl `long long grow = (gex >= 0 ? LD(XSLOT, gex) : 0) * rstride + (row0 + drow < rows ? row0 + drow : rows - 1);` `long long grow = (gex >= 0 ? gex : 0) * rstride + (row0 + drow < rows ? row0 + drow : rows - 1);` )
    = o ( string_replace o `bool xlive = gpos < batch;
long long xrow = xoff + (xlive ? gpos : 0) * cols;` `bool xlive = gpos < segn;
long long xrow = ((xlive ? LD(XPERM, seg0 + gpos) : 0) / xk) * gxs;` )
    // a tile past the last segment (the grid counts each expert a partial
    // tile it may not have) skips the K loop — no decoding, no products:
    // gex is the block's, so every thread leaves it alike and the loop's
    // SYNCs stay convergent; its stores find segn 0
    = o ( string_replace o `for (long long kk = 0; kk < cols; kk += 32) {` `for (long long kk = 0; gex >= 0 && kk < cols; kk += 32) {` )
    ^ ( string_replace o `if (rr < rows && pp < batch) { ST(y, yoff + pp * rows + rr, ` `if (rr < rows && pp < segn) { ST(y, LD(XPERM, seg0 + pp) * gys + rr, ` )
}

// The same over slots with one side in the order of the places (an
// assignment's index in XPERM) instead of the assignments': the outputs
// (`out`), or the inputs. Between the two projections of an expert its hidden
// rows then need only the places of a round (lk_gemm_experts_rd).
@ __lk_gemm_placed String gen b out → String {
    : String o ( __lk_gemm_grouped_sl gen T )
    ? out { ^ ( string_replace o `ST(y, LD(XPERM, seg0 + pp) * gys + rr, ` `ST(y, (seg0 + pp) * gys + rr, ` ) } {}
    ^ ( string_replace o `long long xrow = ((xlive ? LD(XPERM, seg0 + gpos) : 0) / xk) * gxs;` `long long xrow = (xlive ? seg0 + gpos : 0) * gxs;` )
}

// lk_matvec_experts_r for a chunk, as GEMMs over the experts' segments
// (lk_moe_sort's perm / seg / toff). F when the type has no GEMM (the
// caller keeps the warp form).
@ lk_gemm_experts GpuKit kit LkW w i boff GkBuf x i xs GkBuf y i ys GkBuf perm GkBuf seg GkBuf toff i rows i rstride i cols i xk i n_assign i n_expert inout ( Vec GkLaunch ) plan → b {
    ^ ( lk_gemm_experts_sl kit w boff x xs y ys perm seg toff ( gk_buf_none GK_I64 ) rows rstride cols xk n_assign n_expert plan )
}

// Does lk_gemm_experts(_sl) take weights of type gt, `cols` wide, on this
// kit?
@ lk_gemm_experts_ok GpuKit kit i gt i cols → b {
    ? != 0 ( nurl_str_eq ( gk_backend kit ) `cuda` ) {} { ^ F }
    ? | | | == gt 8 == gt 20 == gt 39 == gt LK_MX4_COLS { ^ == 0 % cols 32 } {}
    ^ & | | | == gt 12 == gt 13 == gt 14 == gt 23 == 0 % cols 256
}

// The forms of the grouped GEMM: the experts' own stack, slots, a round's
// projection up and down.
: i LK_GEXP_OWN 0

: i LK_GEXP_SLOTS 1

: i LK_GEXP_UP 2

: i LK_GEXP_DOWN 3

// … over the expert cache's slots: `xslot` (i64, n_expert) names the slot
// of each expert, its rows at slot · rstride of `w` (the slots' stack). No
// slot table (gk_buf_none): the experts' own stack.
@ lk_gemm_experts_sl GpuKit kit LkW w i boff GkBuf x i xs GkBuf y i ys GkBuf perm GkBuf seg GkBuf toff GkBuf xslot i rows i rstride i cols i xk i n_assign i n_expert inout ( Vec GkLaunch ) plan → b {
    : i tn ( lk_gemm_experts_tn kit )
    ^ ( __lk_gemm_experts kit w boff x xs y ys perm seg toff xslot rows rstride cols xk + / + n_assign - tn 1 tn n_expert n_expert ? ( gk_buf_ok xslot ) LK_GEXP_SLOTS LK_GEXP_OWN plan )
}

// One projection of a round: `n_expert` of the experts, the k-th in slot
// xslot[k], its assignments perm[seg[k] … seg[k + 1]) and its tiles from
// toff[k] on, `tiles` in all. An assignment has two numbers: its own (perm's
// value: the position it belongs to times xk, and its row among the outputs
// of all rounds) and its place in the round (perm's index: its hidden row).
// The projection up reads the first and writes the second (`up`), the one
// down reads the second and writes the first.
// … the projection up with its ReLU² (lk_relu2's, `lim`). F with nothing
// recorded where the sums are not the tensor cores'.
@ lk_gemm_experts_rd_act GpuKit kit f lim LkW w GkBuf x i xs GkBuf y i ys GkBuf perm GkBuf seg GkBuf toff GkBuf xslot i rows i cols i xk i tiles i n_expert inout ( Vec GkLaunch ) plan → b {
    ? ( __lk_gexp_tc kit ) {} { ^ F }
    ^ ( __lk_gemm_experts_act kit w 0 x xs y ys perm seg toff xslot rows rows cols xk tiles n_expert LK_GEXP_UP @ ?f { T lim } plan )
}

@ lk_gemm_experts_rd GpuKit kit b up LkW w GkBuf x i xs GkBuf y i ys GkBuf perm GkBuf seg GkBuf toff GkBuf xslot i rows i cols i xk i tiles i n_expert inout ( Vec GkLaunch ) plan → b {
    ^ ( __lk_gemm_experts kit w 0 x xs y ys perm seg toff xslot rows rows cols xk tiles n_expert ? up LK_GEXP_UP LK_GEXP_DOWN plan )
}

@ __lk_gemm_experts GpuKit kit LkW w i boff GkBuf x i xs GkBuf y i ys GkBuf perm GkBuf seg GkBuf toff GkBuf xslot i rows i rstride i cols i xk i tiles i n_expert i form inout ( Vec GkLaunch ) plan → b {
    ^ ( __lk_gemm_experts_act kit w boff x xs y ys perm seg toff xslot rows rstride cols xk tiles n_expert form @ ?f { F } plan )
}

@ __lk_gemm_experts_act GpuKit kit LkW w i boff GkBuf x i xs GkBuf y i ys GkBuf perm GkBuf seg GkBuf toff GkBuf xslot i rows i rstride i cols i xk i tiles i n_expert i form ? f act inout ( Vec GkLaunch ) plan → b {
    ( _lk_env )
    : i gt . w gt
    ? ( lk_gemm_experts_ok kit gt cols ) {} { ^ F }
    : ~ GkCall c ( gk_call_new )
    ( gk_call_bytes_in c `W` . w q )
    ( gk_call_dev_in c `x` x ) ( gk_call_dev c `y` y )
    ( gk_call_dev_in c `XPERM` perm ) ( gk_call_dev_in c `XSEG` seg ) ( gk_call_dev_in c `XTOFF` toff )
    ? == form LK_GEXP_OWN {} { ( gk_call_dev_in c `XSLOT` xslot ) }
    ( gk_call_i64 c `rows` rows ) ( gk_call_i64 c `cols` cols ) ( gk_call_i64 c `xk` xk ) ( gk_call_i64 c `n_expert` n_expert )
    ( gk_call_i64 c `gxs` xs ) ( gk_call_i64 c `gys` ys ) ( gk_call_i64 c `rstride` rstride ) ( gk_call_i64 c `woff` boff )
    : ~ String name ( string_from ? == form LK_GEXP_OWN `nl_gemm_exp_` ? == form LK_GEXP_SLOTS `nl_gemm_exps_` ? == form LK_GEXP_UP `nl_gemm_expu_` `nl_gemm_expd_` )
    ( string_push_str name ? == gt 39 `mxfp4` ? == gt LK_MX4_COLS `mxfp4c` ? == gt 8 `q8_0` ? == gt 12 `q4_k` ? == gt 13 `q5_k` ? == gt 14 `q6_k` ? == gt 20 `iq4_nl` `iq4_xs` )
    : String gen ? == gt 39 ( __lk_gemm_xfor kit 17 32 ( string_data ( __lk_gemm_dq_mx4 ) ) )
    ? == gt LK_MX4_COLS ( _lk_gemm_cols )
    ? == gt 8 ( __lk_gemm_xfor kit 34 32 ( string_data ( __lk_gemm_dq_q8 ) ) )
    ? == gt 12 ( __lk_gemm_xfor kit 144 256 ( string_data ( __lk_gemm_dq_qk F ) ) )
    ? == gt 13 ( __lk_gemm_xfor kit 176 256 ( string_data ( __lk_gemm_dq_qk T ) ) )
    ? == gt 14 ( __lk_gemm_xfor kit 210 256 ( string_data ( __lk_gemm_dq_q6k ) ) )
    ? == gt 20 ( __lk_gemm_xfor kit 18 32 ( string_data ( __lk_gemm_dq_iq4nl ) ) )
    ( __lk_gemm_xfor kit 136 256 ( string_data ( __lk_gemm_dq_iq4xs ) ) )
    : ~ String text ? >= form LK_GEXP_UP ( __lk_gemm_placed gen == form LK_GEXP_UP ) ( __lk_gemm_grouped_sl gen == form LK_GEXP_SLOTS )
    ?? act {
        T lim → {
            ( gk_call_f64 c `lim` lim )
            ( string_push_str name `_act` )
            = text ( __lk_gemm_act text )
        }
        F → {}
    }
    ^ ( _lk_rec kit c ( string_data name ) ( string_data text ) * / + rows 127 128 tiles 256 plan )
}

// The batch from which a matvec becomes a GEMM (NURLLAMA_GEMM_MIN).
@ lk_gemm_min → i {
    ( _lk_env )
    ^ g_lk_gemm_min
}

// ── SIMT GEMM (prefill without tensor cores) ────────────────────────
//
// __lk_gemm's tiling — a block of 256 threads, 128 weight rows × PN
// positions, a step of 32 k, the same `dq` decoding row tid/2's half tid%2
// — with plain f32 FMAs for a device whose MMAs would be shuffles (before
// sm_80: a GTX 970). Both tiles go to shared memory as floats, 33 apart (no
// bank conflicts); thread (ty, tx) of a 16 × 16 grid sums rows ty + 16·i
// (i < 8) by positions tx + 16·j (j < PN/16). Its position, store and row
// lines are __lk_gemm's, so __lk_gemm_grouped rewrites it the same way.
@ __lk_sgemm i PN i bs i blkel s dq → String {
    : i NJ / PN 16
    : ~ String o ( string_from `SHARED_F(ws, 4224);
SHARED_F(xs, ` )
    ( string_push_int o * PN 33 ) ( string_push_str o `);
long long nbm = (rows + 127) / 128;
long long bm = bid % nbm;
long long bn = bid / nbm;
long long row0 = bm * 128;
long long pos0 = bn * ` ) ( string_push_int o PN ) ( string_push_str o `;
int ty = (int)(tid >> 4);
int tx = (int)(tid & 15);
int drow = (int)(tid >> 1);
int dhf = (int)(tid & 1);
long long grow = row0 + drow < rows ? row0 + drow : rows - 1;
long long nblk = cols / ` ) ( string_push_int o blkel ) ( string_push_str o `;
long long rbase = woff + grow * nblk * ` ) ( string_push_int o bs ) ( string_push_str o `;
` )
    : ~ i q 0
    ~ < q * 8 NJ { ( string_push_str o `float c` ) ( string_push_int o q ) ( string_push_str o ` = 0.0f;
` ) = q + q 1 }
    ( string_push_str o `for (long long kk = 0; kk < cols; kk += 32) {
    long long blk = kk / ` ) ( string_push_int o blkel ) ( string_push_str o `;
    int sb = (int)((kk >> 5) & 7);
    long long bp = rbase + blk * ` ) ( string_push_int o bs ) ( string_push_str o `;
` )
    ( string_push_str o dq )
    : ~ i e 0
    ~ < e 16 {
        ( string_push_str o `    ST(ws, drow * 33 + 16 * dhf + ` ) ( string_push_int o e ) ( string_push_str o `, v` ) ( string_push_int o e ) ( string_push_str o `);
` )
        = e + e 1
    }
    ( string_push_str o `    for (int xq = (int)tid; xq < ` ) ( string_push_int o * PN 32 ) ( string_push_str o `; xq += 256) {
        int xp = xq >> 5;
        int kq = xq & 31;
        long long gpos = pos0 + xp;
bool xlive = gpos < batch;
long long xrow = xoff + (xlive ? gpos : 0) * cols;
        ST(xs, xp * 33 + kq, xlive ? LD(x, xrow + kk + kq) : 0.0f);
    }
    SYNC();
    for (int k = 0; k < 32; k++) {
` )
    : ~ i i 0
    ~ < i 8 {
        ( string_push_str o `        float a` ) ( string_push_int o i ) ( string_push_str o ` = LD(ws, (ty + ` ) ( string_push_int o * 16 i ) ( string_push_str o `) * 33 + k);
` )
        = i + i 1
    }
    : ~ i j 0
    ~ < j NJ {
        ( string_push_str o `        float b` ) ( string_push_int o j ) ( string_push_str o ` = LD(xs, (tx + ` ) ( string_push_int o * 16 j ) ( string_push_str o `) * 33 + k);
` )
        = j + j 1
    }
    = i 0
    ~ < i 8 {
        = j 0
        ~ < j NJ {
            ( string_push_str o `        c` ) ( string_push_int o + * i NJ j ) ( string_push_str o ` += a` ) ( string_push_int o i ) ( string_push_str o ` * b` ) ( string_push_int o j ) ( string_push_str o `;
` )
            = j + j 1
        }
        = i + i 1
    }
    ( string_push_str o `    }
    SYNC();
}
` )
    = i 0
    ~ < i 8 {
        = j 0
        ~ < j NJ {
            ( string_push_str o `{
    long long rr = row0 + ty + ` ) ( string_push_int o * 16 i ) ( string_push_str o `;
    long long pp = pos0 + tx + ` ) ( string_push_int o * 16 j ) ( string_push_str o `;
    if (rr < rows && pp < batch) { ST(y, yoff + pp * rows + rr, c` ) ( string_push_int o + * i NJ j ) ( string_push_str o `); }
}
` )
            = j + j 1
        }
        = i + i 1
    }
    ^ o
}

// The prefill GEMM for this device: the tensor cores' (__lk_gemm) where it
// has them, else the SIMT form.
@ _lk_gemm_for GpuKit kit i bs i blkel s dq → String {
    ? ( gk_tensor_cores kit ) { ^ ( __lk_gemm bs blkel dq ) } {}
    ^ ( __lk_sgemm g_lk_gemm_n bs blkel dq )
}

// The positions a grouped experts' GEMM tile takes (lk_moe_sort's tn): a
// prefill chunk routes ~count·K / n_expert positions to an expert — 16 for
// Qwen4's 512 × 8 over 256 — and a tile's columns past its expert's share
// are work for nothing. The tensor cores' tile is fixed (g_lk_gemm_n); the
// SIMT form's, whose every column is FMAs, is 16.
@ lk_gemm_experts_tn GpuKit kit → i {
    ? ( __lk_gexp_tc kit ) { ^ g_lk_gemm_n } {}
    ^ 16
}

// Does the grouped experts' GEMM take the tensor cores? Where the device
// has them and NURLLAMA_TC does not turn them off (g_lk_tc, as the dense
// GEMMs gate). One predicate for the tile (lk_gemm_experts_tn, which the
// sort lays the segments out by) and the kernel (__lk_gemm_xfor), so the
// two cannot disagree; NURLLAMA_TC=0 takes the f32 SIMT form.
@ _lk_gexp_tc GpuKit kit → b { ^ ( __lk_gexp_tc kit ) }

@ __lk_gexp_tc GpuKit kit → b {
    ( _lk_env )
    ^ & ( gk_tensor_cores kit ) >= g_lk_tc 1
}

// The grouped experts' GEMM text for this device (_lk_gemm_for, at
// lk_gemm_experts_tn's tile).
@ __lk_gemm_xfor GpuKit kit i bs i blkel s dq → String {
    ? ( __lk_gexp_tc kit ) { ^ ( __lk_gemm bs blkel dq ) } {}
    ^ ( __lk_sgemm 16 bs blkel dq )
}

// Record a prefill GEMM (__lk_gemm / __lk_sgemm text `body`, K blocks of
// `blkel`). A product of few tiles — a long K over few rows, as Qwen4's
// 260-row, 8192-wide mixer down-projection: 12 tiles on a 128-SM device,
// each walking 256 steps — is split along K S ways, a block a (tile,
// split), each split's sums into its own slice of `sk`; a second kernel
// adds the S slices in order into y, so the result does not depend on
// timing. Without a scratch (or with tiles enough) one launch writes y.
@ _lk_gemm_rec GpuKit kit inout GkCall c s name String body GkBuf y i yoff i rows i cols i batch i blkel GkBuf sk i nsm inout ( Vec GkLaunch ) plan → b {
    : i PN g_lk_gemm_n
    : i ntile * / + rows 127 128 / + batch - PN 1 PN
    : i nkb / cols blkel
    : ~ i S 1
    ? & & > nsm 0 ( gk_buf_ok sk ) <= * 2 ntile nsm {
        = S / nsm ntile
        // (a split at least 512 k: 16 steps amortise its prologue)
        : i minb ? > blkel 512 1 / 512 blkel
        ? > S / nkb minb { = S / nkb minb } {}
        ? > S 16 { = S 16 } {}
        : i per * batch rows
        ? > * S per ( gk_buf_len sk ) { = S / ( gk_buf_len sk ) per } {}
    } {}
    ? < S 2 { ^ ( _lk_rec kit c name ( string_data body ) ntile 256 plan ) } {}
    : ~ String sb ( string_replace body `long long nbm = (rows + 127) / 128;
long long bm = bid % nbm;
long long bn = bid / nbm;` `long long nbm = (rows + 127) / 128;
long long ntl = nbm * ((batch + PN_ - 1) / PN_);
long long ks = bid / ntl;
long long bm = (bid % ntl) % nbm;
long long bn = (bid % ntl) / nbm;
long long kb0 = ((cols / BLKEL_) * ks / SPL) * BLKEL_;
long long kb1 = ((cols / BLKEL_) * (ks + 1) / SPL) * BLKEL_;` )
    = sb ( string_replace sb `for (long long kk = 0; kk < cols; kk += 32) {` `for (long long kk = kb0; kk < kb1; kk += 32) {` )
    = sb ( string_replace sb `if (rr < rows && pp < batch) { ST(y, yoff + pp * rows + rr, ` `if (rr < rows && pp < batch) { ST(P, (ks * batch + pp) * rows + rr, ` )
    : ~ String pn ( string_from `` ) ( string_push_int pn PN )
    : ~ String bl ( string_from `` ) ( string_push_int bl blkel )
    = sb ( string_replace sb `PN_` ( string_data pn ) )
    = sb ( string_replace sb `BLKEL_` ( string_data bl ) )
    // (the generated text is ours: a rewrite that found nothing is a bug
    // here — keep the one-launch form rather than run a wrong split)
    ? | | ( string_eq sb body ) ! ( string_contains sb `kb1; kk += 32` ) ! ( string_contains sb `ST(P, (ks` ) {
        ^ ( _lk_rec kit c name ( string_data body ) ntile 256 plan )
    } {}
    ( gk_call_dev c `P` sk ) ( gk_call_i64 c `SPL` S )
    : ~ String nm ( string_from name ) ( string_push_str nm `_sk` )
    ? ( _lk_rec kit c ( string_data nm ) ( string_data sb ) * ntile S 256 plan ) {} { ^ F }
    : ~ GkCall cj ( gk_call_new )
    ( gk_call_dev_in cj `P` sk ) ( gk_call_dev cj `y` y )
    ( gk_call_i64 cj `n` * rows batch ) ( gk_call_i64 cj `yoff` yoff ) ( gk_call_i64 cj `SPL` S )
    ^ ( _lk_rec kit cj `nl_gemm_join` `if (gid < n) {
    float s = 0.0f;
    for (long long k = 0; k < SPL; k++) { s += LD(P, k * n + gid); }
    ST(y, yoff + gid, s);
}` ( gk_grid * rows batch 256 ) 256 plan )
}

// (behind the switches it reads)
$ `pbf.nu`
