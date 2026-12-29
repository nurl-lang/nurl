// Copyright (c) 2026 The NURL Project Developers
// SPDX-License-Identifier: MIT OR Apache-2.0
// ============================================================
//  nckern.nu — NemoChonk's kernels
//
//  What `nemochonk` (Mistral's NemoChonk) computes that no other
//  architecture here does:
//
//    streams   three residual streams a position with constant weights: a
//              block reads one weighted sum of them (lk_hc_read, its
//              RMSNorm with it) and writes back through a mixing matrix
//              (lk_hc_write)
//    GDP       a Gated DeltaProduct, the recurrent mixer: a DeltaNet that
//              decays its state once a position and then applies `r` delta
//              rules, each with a key, a value and a gate of its own
//              (lk_gdp), its output gated and normed a head
//              (lk_gdp_norm)
//    ReLU²     relu(c·tanh(v / c))², the FFNs' and experts' activation
//              (lk_relu2)
//
//  MXFP4, the type its experts come in, is kernels.nu's: any model may
//  have it.
// ============================================================
$ `kernels.nu`

// ── residual streams ────────────────────────────────────────────────
//
// x holds, per position, `hc` rows of n (stream s of position p is row
// p·hc + s, as for qwen4exp). A layer's weights are in one small buffer.

// y[p] = RMSNorm(Σ_s w[woff + s] · x[p, s]) · g, a block's input.
@ lk_hc_read GpuKit kit GkBuf x GkBuf w i woff GkBuf g GkBuf y i n i hc f eps i count inout ( Vec GkLaunch ) plan → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `x` x ) ( gk_call_dev_in c `w` w ) ( gk_call_dev_in c `g` g ) ( gk_call_dev c `y` y )
    ( gk_call_i64 c `woff` woff ) ( gk_call_i64 c `n` n ) ( gk_call_i64 c `hc` hc ) ( gk_call_f64 c `eps` eps ) ( gk_call_i64 c `count` count )
    // CUDA: a block a position, its values fetched by 1024 threads at once
    // and their squares summed by 256
    ? & <= n 4096 != 0 ( nurl_str_eq ( gk_backend kit ) `cuda` ) {
        ^ ( _lk_rec kit c `nl_hc_read_b` `SHARED_F(red, 8);
SHARED_F(vs, 4096);
long long p = bid;
for (long long i = tid; i < n; i += 1024) {
    float v = 0.0f;
    for (long long s = 0; s < hc; s++) { v += LD(w, woff + s) * LD(x, (p * hc + s) * n + i); }
    ST(vs, i, v);
}
SYNC();
float ss = 0.0f;
if (tid < 256) { for (long long i = tid; i < n; i += 256) { float v = LD(vs, i); ss += v * v; } }
for (int off = 16; off > 0; off >>= 1) { ss += SHFL_DOWN(ss, off); }
if (tid < 256 && (tid & 31) == 0) { ST(red, tid >> 5, ss); }
SYNC();
float tot = 0.0f;
for (int k = 0; k < 8; k++) { tot += LD(red, k); }
float inv = rsqrtf(tot / n + (float)eps);
for (long long i = tid; i < n; i += 1024) { ST(y, p * n + i, LD(vs, i) * inv * LD(g, i)); }` count 1024 plan )
    } {}
    ^ ( _lk_ew kit c `nl_hc_read` `if (gid < count) {
    WIN(gr, g, 0, n);
    WIN(yr, y, gid * n, n);
    for (int i = 0; i < LEN(yr); i++) { ST(yr, i, 0.0f); }
    for (long long s = 0; s < hc; s++) {
        WIN(xr, x, (gid * hc + s) * n, n);
        float ws = LD(w, woff + s);
        for (int i = 0; i < LEN(xr) && i < LEN(yr); i++) { ST(yr, i, LD(yr, i) + ws * LD(xr, i)); }
    }
    float ss = 0.0f;
    for (int i = 0; i < LEN(yr); i++) { ss += LD(yr, i) * LD(yr, i); }
    float inv = rsqrtf(ss / n + (float)eps);
    for (int i = 0; i < LEN(yr) && i < LEN(gr); i++) { ST(yr, i, LD(yr, i) * inv * LD(gr, i)); }
}` count plan )
}

// The streams a position can have (lk_hc_write's per-thread array).
: i LK_HC_MAX 8

// x[p, t] ← Σ_s m[t, s] · x[p, s] + w[t] · u[p], a block's output written
// back: the hc × hc matrix m at `moff` of `w`, the output's weights at
// `woff`. A thread takes one element of a position in every stream, so the
// streams are read before any is written.
@ lk_hc_write GpuKit kit GkBuf x GkBuf u GkBuf w i moff i woff i n i hc i count inout ( Vec GkLaunch ) plan → b {
    ? > hc LK_HC_MAX { ^ F } {}
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev c `x` x ) ( gk_call_dev_in c `u` u ) ( gk_call_dev_in c `w` w )
    ( gk_call_i64 c `moff` moff ) ( gk_call_i64 c `woff` woff ) ( gk_call_i64 c `n` n ) ( gk_call_i64 c `hc` hc ) ( gk_call_i64 c `count` count )
    ^ ( _lk_ew kit c `nl_hc_write` `LOCAL_F(v, 8);
if (gid < count * n) {
    long long p = gid / n;
    long long e = gid % n;
    long long x0 = p * hc * n + e;
    float uv = LD(u, gid);
    for (long long s = 0; s < hc; s++) { ST(v, s, LD(x, x0 + s * n)); }
    for (long long t = 0; t < hc; t++) {
        float acc = LD(w, woff + t) * uv;
        for (long long s = 0; s < hc; s++) { acc += LD(w, moff + t * hc + s) * LD(v, s); }
        ST(x, x0 + t * n, acc);
    }
}` * count n plan )
}

// ── ReLU² ───────────────────────────────────────────────────────────

// g ← relu(lim · tanh(g / lim))², n values in place (lim 0: relu(g)²).
@ lk_relu2 GpuKit kit GkBuf g f lim i n inout ( Vec GkLaunch ) plan → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev c `g` g ) ( gk_call_f64 c `lim` lim ) ( gk_call_i64 c `n` n )
    ^ ( _lk_ew kit c `nl_relu2` `if (gid < n) {
    float l = (float)lim;
    float v = LD(g, gid);
    v = l > 0.0f ? l * tanhf(v / l) : v;
    ST(g, gid, v > 0.0f ? v * v : 0.0f);
}` n plan )
}

// ── the Gated DeltaProduct ──────────────────────────────────────────
//
// `x` is the conv's output, C = hk·dk·(1 + r) + r·h·dv values a position:
//   [q (hk·dk) | k_1 … k_r (hk·dk each) | v_1 … v_r (h·dv each)]
// (hk key heads, each read by h / hk value heads next to each other)
// `bt` the gates' projection, h a delta rule (r·h a position, rule by
// rule), `al` the decay's (h a position), `dt` its bias and `A` its rate
// (negative), h each; `st` the state, h matrices of dk × dv. A position,
// with q and every k L2-normalised and q scaled by 1/√dk:
//   S ← S · exp(max(A · softplus(al + dt), dmin))      (dmin < 0; 0: no bound)
//   S ← S + k_u ⊗ σ(bt_u) · (v_u − Sᵀk_u)              for u = 1 … r in turn
//   o = Sᵀq
// One column j of one head's S is independent of the others. Its r rules in
// turn read a state the rules before them changed by known amounts, so one
// pass over the column gives every sum the position needs. With s the
// column before the position, a_u = decay · Σ s·k_u and G_uw = k_u·k_w:
//   δ_u = σ(bt_u) · (v_u − a_u − Σ_{w<u} G_uw · δ_w)
//   o   = decay · Σ s·q + Σ_u (q·k_u) · δ_u
//   s  ← decay · s + Σ_u k_u · δ_u
// CUDA with dk = 128 or 64: dk / 32 threads share a column, each with 32 of
// its rows in registers for the whole batch, the partial sums joined by
// shuffles. Elsewhere a thread a column runs the rules as they are written
// above.
// `ab`: the values a position of `bt` and `al` where both are parts of one
// projection's rows (0: each has its own).
// `keep`, `sk` and `sfrom` are lk_deltanet's.

// `ws`: room for a chunk's prepared numbers, lk_gdp_ws(r) a position and head
// (none: every position is run as a single one).
@ lk_gdp_ws i r → i { ^ ( __gdp_w r ) }

// The most rules a position may have (what lk_gdp's text is built for).
: i LK_GDP_MAX 4

@ lk_gdp GpuKit kit GkBuf x GkBuf bt GkBuf al GkBuf dt GkBuf A f dmin GkBuf st GkBuf o GkBuf ws i h i hk i dk i dv i r i batch i ab GkBuf sk i keep i sfrom inout ( Vec GkLaunch ) plan → b {
    ? | | | < r 1 > r LK_GDP_MAX < hk 1 != 0 % h hk { ^ F } {}
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `x` x ) ( gk_call_dev_in c `bt` bt ) ( gk_call_dev_in c `al` al )
    ( gk_call_dev_in c `dt` dt ) ( gk_call_dev_in c `A` A ) ( gk_call_dev c `st` st ) ( gk_call_dev c `o` o )
    ( gk_call_i64 c `nh` h ) ( gk_call_i64 c `hk` hk ) ( gk_call_i64 c `dk` dk ) ( gk_call_i64 c `dv` dv ) ( gk_call_i64 c `nr` r )
    ( gk_call_i64 c `sb` ? > ab 0 ab * r h ) ( gk_call_i64 c `sa` ? > ab 0 ab h )
    ( gk_call_i64 c `batch` batch ) ( gk_call_f64 c `dmin` dmin )
    ( gk_call_dev c `sk` ? ( gk_buf_ok sk ) sk st ) ( gk_call_i64 c `keep` ? ( gk_buf_ok sk ) keep 0 )
    : String psf ( _lk_psfrom c sk sfrom )
    ? & | == dk 128 == dk 64 != 0 ( nurl_str_eq ( gk_backend kit ) `cuda` ) {
        // (a block's columns are read with one key: of a head, or of two that
        // share theirs)
        : b two & == dk 64 | == 0 % dv 64 & == dv 32 == 0 % / h hk 2
        ? & & & & | two & == dk 128 == h hk ( gk_buf_ok ws ) >= batch 8 == 0 % dv 32 == keep 0 {
            : ~ GkCall d ( gk_call_new )
            ( gk_call_dev_in d `x` x ) ( gk_call_dev_in d `bt` bt ) ( gk_call_dev_in d `al` al ) ( gk_call_dev_in d `dt` dt ) ( gk_call_dev_in d `A` A ) ( gk_call_dev d `w` ws )
            ( gk_call_i64 d `nh` h ) ( gk_call_i64 d `hk` hk ) ( gk_call_i64 d `dk` dk ) ( gk_call_i64 d `dv` dv ) ( gk_call_i64 d `nr` r ) ( gk_call_i64 d `sb` ? > ab 0 ab * r h ) ( gk_call_i64 d `sa` ? > ab 0 ab h ) ( gk_call_i64 d `batch` batch ) ( gk_call_f64 d `dmin` dmin )
            : i parts / dk 32
            : String pn ( string_from ? two `nl_gdp_prep2_` `nl_gdp_prep` )
            ( string_push_int pn r )
            ? ( _lk_rec kit d ( string_data pn ) ( string_data ( __lk_gdp_prep r parts ) ) ( gk_grid * parts * batch h 128 ) 128 plan ) {} { ^ F }
            : ~ GkCall e ( gk_call_new )
            ( gk_call_dev_in e `x` x ) ( gk_call_dev_in e `w` ws ) ( gk_call_dev e `st` st ) ( gk_call_dev e `o` o ) ( gk_call_dev e `sk` ? ( gk_buf_ok sk ) sk st )
            ( gk_call_i64 e `nh` h ) ( gk_call_i64 e `hk` hk ) ( gk_call_i64 e `dk` dk ) ( gk_call_i64 e `dv` dv ) ( gk_call_i64 e `nr` r ) ( gk_call_i64 e `batch` batch )
            : String bsf ( _lk_psfrom e sk sfrom )
            : String bn ( string_from ? two `nl_gdp_c` `nl_gdp_b` )
            ( string_push_int bn r )
            ^ ( _lk_rec kit e ( string_data bn ) ( string_data ( string_concat bsf ? two ( __lk_gdp_block2 r ) ( __lk_gdp_block r ) ) ) ? two / * h dv 64 * h / dv 32 128 plan )
        } {}
        : i parts / dk 32
        : String nm ( string_from `nl_gdp` )
        ( string_push_int nm parts )
        ( string_push_char nm 95 )
        ( string_push_int nm r )
        ^ ( _lk_rec kit c ( string_data nm ) ( string_data ( string_concat psf ( __lk_gdp_body r parts ) ) ) ( gk_grid * * h dv parts 128 ) 128 plan )
    } {}
    ^ ( _lk_ew kit c `nl_gdp` ( string_data ( string_concat psf ( string_from `if (gid < nh * dv) {
    long long hd = gid / dv;
    long long j = gid % dv;
    long long C = hk * dk * (1 + nr) + nr * nh * dv;
    long long so = hd * dk * dv + j;
    // (the thread's column of slot sfrom, read before any slot is written)
    if (sfrom >= 0) {
        for (long long i = 0; i < dk; i++) { ST(st, so + i * dv, LD(sk, sfrom * nh * dk * dv + so + i * dv)); }
    }
    for (long long t = 0; t < batch; t++) {
        long long qo = t * C + hd / (nh / hk) * dk;
        float qq = 0.0f;
        for (long long i = 0; i < dk; i++) { qq += LD(x, qo + i) * LD(x, qo + i); }
        float qs = rsqrtf(qq + 1e-6f) * rsqrtf((float)dk);
        float sp = LD(al, t * sa + hd) + LD(dt, hd);
        sp = sp > 20.0f ? sp : log1pf(expf(sp));
        float g = LD(A, hd) * sp;
        if ((float)dmin < 0.0f && g < (float)dmin) { g = (float)dmin; }
        float decay = expf(g);
        for (long long i = 0; i < dk; i++) { ST(st, so + i * dv, LD(st, so + i * dv) * decay); }
        for (long long u = 0; u < nr; u++) {
            long long ko = qo + hk * dk * (1 + u);
            float kk = 0.0f;
            float kvm = 0.0f;
            for (long long i = 0; i < dk; i++) { kk += LD(x, ko + i) * LD(x, ko + i); kvm += LD(st, so + i * dv) * LD(x, ko + i); }
            float ks = rsqrtf(kk + 1e-6f);
            float beta = 1.0f / (1.0f + expf(-LD(bt, t * sb + u * nh + hd)));
            float delta = (LD(x, t * C + hk * dk * (1 + nr) + (u * nh + hd) * dv + j) - kvm * ks) * beta;
            for (long long i = 0; i < dk; i++) { ST(st, so + i * dv, LD(st, so + i * dv) + LD(x, ko + i) * ks * delta); }
        }
        float acc = 0.0f;
        for (long long i = 0; i < dk; i++) { acc += LD(st, so + i * dv) * LD(x, qo + i); }
        ST(o, t * nh * dv + hd * dv + j, acc * qs);
        if (keep != 0 && t < batch - 1) {
            for (long long i = 0; i < dk; i++) { ST(sk, t * nh * dk * dv + so + i * dv, LD(st, so + i * dv)); }
        }
    }
}` ) ) ) * h dv plan )
}

// `what` once for each u < n, `@` the number.
@ __nc_each String o i n s what → v {
    : String src ( string_from what )
    : ~ i u 0
    ~ < u n {
        : String x ( string_new )
        ( string_push_int x u )
        ( string_push_str o ( string_data ( string_replace src `@` ( string_data x ) ) ) )
        = u + u 1
    }
}

// … and for each pair w < u, `@` u and `%` w.
@ __nc_pairs String o i n s what → v {
    : String src ( string_from what )
    : ~ i u 1
    ~ < u n {
        : ~ i w 0
        ~ < w u {
            : String x ( string_new )
            ( string_push_int x u )
            : String y ( string_new )
            ( string_push_int y w )
            ( string_push_str o ( string_data ( string_replace ( string_replace src `@` ( string_data x ) ) `%` ( string_data y ) ) ) )
            = w + w 1
        }
        = u + u 1
    }
}

// ── a chunk of positions (CUDA) ─────────────────────────────────────
//
// Most of what a position costs __lk_gdp_body does not depend on the state:
// the keys' norms and products, the decay, the gates. A chunk's are found
// first, all positions at once (__lk_gdp_prep, W numbers a position and
// head), and the run over the positions (__lk_gdp_block) is left with r + 1
// products of its column and the update. The sums are made as they are
// there, in the same order, and the result is its to the bit. (`a·b + c·d`
// rounds one of the products by itself, and which is the compiler's choice:
// __fmul_rn marks the one it takes there.)

// Where a position's numbers are, of W: qs, the decay, then of each rule its
// key's 1/|k|, q·k and 1 + e^−gate, then G_uw for w < u.
@ __gdp_w i r → i { ^ + + 2 * 3 r / * r - r 1 2 }

@ __gdp_g i r i u i w → i { ^ + + + 2 * 3 r / * u - u 1 2 w }

// Lanes of a warp by fours (`parts`; by twos for 64 rows): a (position, head),
// 32 of the rows each.
@ __lk_gdp_prep i r i parts → String {
    : String o ( string_from `const int parts = ` )
    ( string_push_int o parts )
    ( string_push_str o `;
int p = (int)(gid % parts);
long long it = gid / parts;
bool live = it < batch * nh;
long long ci = live ? it : 0;
long long t = ci / nh;
long long hd = ci % nh;
long long C = hk * dk * (1 + nr) + nr * nh * dv;
long long qo = t * C + hd / (nh / hk) * dk + p * 32;
float qq = 0.0f;
` )
    ( __nc_each o r `long long ko@ = qo + hk * dk * (1 + @);
float kk@ = 0.0f;
float kq@ = 0.0f;
` )
    ( __nc_pairs o r `float g@_% = 0.0f;
` )
    ( string_push_str o `for (int i = 0; i < 32; i++) {
    float qv = LD(x, qo + i);
    qq += qv * qv;
` )
    ( __nc_each o r `    float kv@ = LD(x, ko@ + i);
    kk@ += kv@ * kv@;
    kq@ += kv@ * qv;
` )
    ( __nc_pairs o r `    g@_% += kv@ * kv%;
` )
    ( string_push_str o `}
for (int m = 1; m < parts; m <<= 1) {
    qq += SHFL_XOR(qq, m);
` )
    ( __nc_each o r `    kk@ += SHFL_XOR(kk@, m);
    kq@ += SHFL_XOR(kq@, m);
` )
    ( __nc_pairs o r `    g@_% += SHFL_XOR(g@_%, m);
` )
    ( string_push_str o `}
if (live && p == 0) {
    long long w0 = it * ` ) ( string_push_int o ( __gdp_w r ) ) ( string_push_str o `;
    float sp = LD(al, t * sa + hd) + LD(dt, hd);
    sp = sp > 20.0f ? sp : log1pf(expf(sp));
    float gx = LD(A, hd) * sp;
    gx = ((float)dmin < 0.0f && gx < (float)dmin) ? (float)dmin : gx;
    ST(w, w0, rsqrtf(qq + 1e-6f) * rsqrtf((float)dk));
    ST(w, w0 + 1, expf(gx));
` )
    ( __nc_each o r `    ST(w, w0 + 2 + 3 * @, rsqrtf(kk@ + 1e-6f));
    ST(w, w0 + 3 + 3 * @, kq@);
    ST(w, w0 + 4 + 3 * @, 1.0f + expf(-LD(bt, t * sb + @ * nh + hd)));
` )
    : ~ i u 1
    ~ < u r {
        : ~ i v 0
        ~ < v u {
            ( string_push_str o `    ST(w, w0 + ` ) ( string_push_int o ( __gdp_g r u v ) ) ( string_push_str o `, g` ) ( string_push_int o u ) ( string_push_str o `_` ) ( string_push_int o v ) ( string_push_str o `);
` )
            = v + v 1
        }
        = u + u 1
    }
    ( string_push_str o `}` )
    ^ o
}

// A block is 32 columns of one head by four quarters of their rows, a
// thread's 32 values in registers for the whole batch. What a position
// brings — q and the keys, the columns' values, its W numbers — is fetched
// once a block, the next position's while this one is computed.
@ __lk_gdp_block i r → String {
    : i W ( __gdp_w r )
    : i vat * 128 + r 1
    : i wat + vat * 32 r
    : i half * 4 / + + wat W 3 4
    : String o ( string_from `SHARED_F(xs, ` )
    ( string_push_int o * 2 half ) ( string_push_str o `);
int p = (int)(tid & 3);
int col = (int)(tid >> 2);
long long nb = dv / 32;
long long hd = bid / nb;
long long j0 = (bid % nb) * 32;
long long C = nh * dk * (1 + nr) + nr * nh * dv;
long long so = hd * dk * dv + j0 + col + (long long)(p * 32) * dv;
long long vo = nh * dk * (1 + nr) + ((tid >> 5) * nh + hd) * dv + j0 + (tid & 31);
bool hasv = tid < 32 * nr;
bool hasw = tid < ` ) ( string_push_int o W ) ( string_push_str o `;
` )
    : ~ i i 0
    ~ < i 32 {
        ( string_push_str o `float s` ) ( string_push_int o i ) ( string_push_str o ` = sfrom >= 0 ? LD(sk, sfrom * nh * dk * dv + so + ` ) ( string_push_int o i ) ( string_push_str o ` * dv) : LD(st, so + ` ) ( string_push_int o i ) ( string_push_str o ` * dv);
` )
        = i + i 1
    }
    ( __gdp_fetch o r `0` `` `float ` )
    ( __gdp_stage o r vat wat `0` )
    ( string_push_str o `SYNC();
for (long long t = 0; t < batch; t++) {
    int cur = (int)(t & 1) * ` ) ( string_push_int o half ) ( string_push_str o `;
    int nxt = ` ) ( string_push_int o half ) ( string_push_str o ` - cur;
    long long tn = t + 1 < batch ? t + 1 : t;
` )
    ( __gdp_fetch o r `tn` `    ` `` )
    ( string_push_str o `    float sq = 0.0f;
` )
    ( __nc_each o r `    float sk@ = 0.0f;
` )
    = i 0
    ~ < i 32 {
        ( string_push_str o `    {
        float q0; float q1; float q2; float q3;
        LD4(xs, cur + p * 32 + ` ) ( string_push_int o i ) ( string_push_str o `, q0, q1, q2, q3);
` )
        : ~ i e 0
        ~ < e 4 {
            ( string_push_str o `        sq += s` ) ( string_push_int o + i e ) ( string_push_str o ` * q` ) ( string_push_int o e ) ( string_push_str o `;
` )
            = e + e 1
        }
        ( string_push_str o `    }
` )
        : ~ i u 0
        ~ < u r {
            ( __gdp_key o u i )
            = e 0
            ~ < e 4 {
                ( string_push_str o `        sk` ) ( string_push_int o u ) ( string_push_str o ` += s` ) ( string_push_int o + i e ) ( string_push_str o ` * k` ) ( string_push_int o e ) ( string_push_str o `;
` )
                = e + e 1
            }
            ( string_push_str o `    }
` )
            = u + u 1
        }
        = i + i 4
    }
    ( string_push_str o `    for (int m = 1; m < 4; m <<= 1) {
        sq += SHFL_XOR(sq, m);
` )
    ( __nc_each o r `        sk@ += SHFL_XOR(sk@, m);
` )
    ( string_push_str o `    }
    int wc = cur + ` ) ( string_push_int o wat ) ( string_push_str o `;
    float decay = LD(xs, wc + 1);
    float acc = decay * sq;
` )
    : ~ i u 0
    ~ < u r {
        : String b ( string_from `    float d@ = decay * sk@;
` )
        : ~ i v 0
        ~ < v u {
            ( string_push_str b `    d@ += LD(xs, wc + ` ) ( string_push_int b ( __gdp_g r u v ) ) ( string_push_str b `) * d` ) ( string_push_int b v ) ( string_push_str b `;
` )
            = v + v 1
        }
        ( string_push_str b `    float ks@ = LD(xs, wc + 2 + 3 * @);
    d@ = (LD(xs, cur + ` ) ( string_push_int b + vat * 32 u ) ( string_push_str b ` + col) - d@ * ks@) * ks@ / LD(xs, wc + 4 + 3 * @);
    acc += LD(xs, wc + 3 + 3 * @) * d@;
` )
        : String un ( string_new )
        ( string_push_int un u )
        ( string_push_str o ( string_data ( string_replace b `@` ( string_data un ) ) ) )
        = u + u 1
    }
    ( string_push_str o `    if (p == 0) { ST(o, t * nh * dv + hd * dv + j0 + col, acc * LD(xs, wc)); }
` )
    = i 0
    ~ < i 32 {
        = u 0
        ~ < u r {
            ( __gdp_key o u i )
            : ~ i e 0
            ~ < e 4 {
                : String sn ( string_from `s` )
                ( string_push_int sn + i e )
                ? == u 0 {
                    ( string_push_str o `        ` ) ( string_push_str o ( string_data sn ) ) ( string_push_str o ` = ` ) ( string_push_str o ( string_data sn ) ) ( string_push_str o ` * decay + __fmul_rn(k` ) ( string_push_int o e ) ( string_push_str o `, d0);
` )
                } {
                    ( string_push_str o `        ` ) ( string_push_str o ( string_data sn ) ) ( string_push_str o ` += k` ) ( string_push_int o e ) ( string_push_str o ` * d` ) ( string_push_int o u ) ( string_push_str o `;
` )
                }
                = e + e 1
            }
            ( string_push_str o `    }
` )
            = u + u 1
        }
        = i + i 4
    }
    // (that half was read last a position ago, before the SYNC)
    ( __gdp_stage o r vat wat `nxt` )
    ( string_push_str o `    SYNC();
}
` )
    = i 0
    ~ < i 32 {
        ( string_push_str o `ST(st, so + ` ) ( string_push_int o i ) ( string_push_str o ` * dv, s` ) ( string_push_int o i ) ( string_push_str o `);
` )
        = i + i 1
    }
    ^ o
}

// The same for 64 rows: a block is 64 columns by two halves of them — of one
// head, or 32 each of two heads that share their key. What a position brings is
// 64 values of q and of each key, the columns' values, the W numbers of
// either head's; each thread stages every 128th.
@ __lk_gdp_block2 i r → String {
    : i W ( __gdp_w r )
    : i vat * 64 + r 1
    : i wat + vat * 64 r
    : i all + wat * 2 W
    : i half * 4 / + all 3 4
    : i slots / + all 127 128
    : String o ( string_from `SHARED_F(xs, ` )
    ( string_push_int o * 2 half ) ( string_push_str o `);
int p = (int)(tid & 1);
int col = (int)(tid >> 1);
int sub = col >> 5;
long long nb = dv / 32;
long long g0 = bid * 2;
long long hd = (g0 + sub) / nb;
long long j0 = ((g0 + sub) % nb) * 32;
long long key = (g0 / nb) / (nh / hk);
long long C = hk * dk * (1 + nr) + nr * nh * dv;
long long so = hd * dk * dv + j0 + (col & 31) + (long long)(p * 32) * dv;
` )
    // where the thread's k-th value is, of x (kind 0) or w (1); 2: it has none
    : ~ i k 0
    ~ < k slots {
        : String t ( string_from `int s@ = (int)tid + 128 * @;
int kd@ = s@ < WAT ? 0 : s@ < ALL ? 1 : 2;
long long ad@ = 0;
if (s@ < VAT) { ad@ = hk * dk * (s@ >> 6) + key * dk + (s@ & 63); }
else if (s@ < WAT) { long long g = g0 + (((s@ - VAT) >> 5) & 1); ad@ = hk * dk * (1 + nr) + (((s@ - VAT) >> 6) * nh + g / nb) * dv + (g % nb) * 32 + ((s@ - VAT) & 31); }
else if (s@ < ALL) { ad@ = ((g0 + (s@ - WAT) / WN) / nb) * WN + (s@ - WAT) % WN; }
` )
        : String kn ( string_new )
        ( string_push_int kn k )
        ( string_push_str o ( string_data ( string_replace t `@` ( string_data kn ) ) ) )
        = k + k 1
    }
    : ~ i i 0
    ~ < i 32 {
        ( string_push_str o `float s_` ) ( string_push_int o i ) ( string_push_str o ` = sfrom >= 0 ? LD(sk, sfrom * nh * dk * dv + so + ` ) ( string_push_int o i ) ( string_push_str o ` * dv) : LD(st, so + ` ) ( string_push_int o i ) ( string_push_str o ` * dv);
` )
        = i + i 1
    }
    ( __gdp_fetch2 o slots `0` `float ` )
    ( __gdp_stage2 o slots `0` )
    ( string_push_str o `SYNC();
for (long long t = 0; t < batch; t++) {
    int cur = (int)(t & 1) * ` ) ( string_push_int o half ) ( string_push_str o `;
    int nxt = ` ) ( string_push_int o half ) ( string_push_str o ` - cur;
    long long tn = t + 1 < batch ? t + 1 : t;
` )
    ( __gdp_fetch2 o slots `tn` `` )
    ( string_push_str o `    float sq = 0.0f;
` )
    ( __nc_each o r `    float sk@ = 0.0f;
` )
    = i 0
    ~ < i 32 {
        : ~ i u 0
        ~ <= u r {
            ( string_push_str o `    {
        float k0; float k1; float k2; float k3;
        LD4(xs, cur + ` ) ( string_push_int o * 64 u ) ( string_push_str o ` + p * 32 + ` ) ( string_push_int o i ) ( string_push_str o `, k0, k1, k2, k3);
` )
            : ~ i e 0
            ~ < e 4 {
                ( string_push_str o ? == u 0 `        sq` `        sk` )
                ? > u 0 { ( string_push_int o - u 1 ) } {}
                ( string_push_str o ` += s_` ) ( string_push_int o + i e ) ( string_push_str o ` * k` ) ( string_push_int o e ) ( string_push_str o `;
` )
                = e + e 1
            }
            ( string_push_str o `    }
` )
            = u + u 1
        }
        = i + i 4
    }
    ( string_push_str o `    sq += SHFL_XOR(sq, 1);
` )
    ( __nc_each o r `    sk@ += SHFL_XOR(sk@, 1);
` )
    ( string_push_str o `    int wc = cur + WAT + sub * WN;
    float decay = LD(xs, wc + 1);
    float acc = decay * sq;
` )
    : ~ i u 0
    ~ < u r {
        : String b ( string_from `    float d@ = decay * sk@;
` )
        : ~ i v 0
        ~ < v u {
            ( string_push_str b `    d@ += LD(xs, wc + ` ) ( string_push_int b ( __gdp_g r u v ) ) ( string_push_str b `) * d` ) ( string_push_int b v ) ( string_push_str b `;
` )
            = v + v 1
        }
        ( string_push_str b `    float ks@ = LD(xs, wc + 2 + 3 * @);
    d@ = (LD(xs, cur + VAT + 64 * @ + col) - d@ * ks@) * ks@ / LD(xs, wc + 4 + 3 * @);
    acc += LD(xs, wc + 3 + 3 * @) * d@;
` )
        : String un ( string_new )
        ( string_push_int un u )
        ( string_push_str o ( string_data ( string_replace b `@` ( string_data un ) ) ) )
        = u + u 1
    }
    ( string_push_str o `    if (p == 0) { ST(o, t * nh * dv + hd * dv + j0 + (col & 31), acc * LD(xs, wc)); }
` )
    = i 0
    ~ < i 32 {
        = u 0
        ~ < u r {
            ( string_push_str o `    {
        float k0; float k1; float k2; float k3;
        LD4(xs, cur + ` ) ( string_push_int o * 64 + u 1 ) ( string_push_str o ` + p * 32 + ` ) ( string_push_int o i ) ( string_push_str o `, k0, k1, k2, k3);
` )
            : ~ i e 0
            ~ < e 4 {
                : String t ( string_from ? == u 0 `        s_# = s_# * decay + __fmul_rn(k@, d0);
` `        s_# += k@ * d%;
` )
                : String sn ( string_new )
                ( string_push_int sn + i e )
                : String en ( string_new )
                ( string_push_int en e )
                : String un ( string_new )
                ( string_push_int un u )
                ( string_push_str o ( string_data ( string_replace ( string_replace ( string_replace t `#` ( string_data sn ) ) `@` ( string_data en ) ) `%` ( string_data un ) ) ) )
                = e + e 1
            }
            ( string_push_str o `    }
` )
            = u + u 1
        }
        = i + i 4
    }
    ( __gdp_stage2 o slots `nxt` )
    ( string_push_str o `    SYNC();
}
` )
    = i 0
    ~ < i 32 {
        ( string_push_str o `ST(st, so + ` ) ( string_push_int o i ) ( string_push_str o ` * dv, s_` ) ( string_push_int o i ) ( string_push_str o `);
` )
        = i + i 1
    }
    : ~ String done o
    : ( Vec s ) names ( vec_new [s] )
    ( vec_push [s] names `VAT` ) ( vec_push [s] names `WAT` ) ( vec_push [s] names `ALL` ) ( vec_push [s] names `WN` )
    : ( Vec i ) vals ( vec_new [i] )
    ( vec_push [i] vals vat ) ( vec_push [i] vals wat ) ( vec_push [i] vals all ) ( vec_push [i] vals W )
    = k 0
    ~ < k 4 {
        : String v ( string_new )
        ( string_push_int v ( vec_at [i] vals k ) )
        = done ( string_replace done ( vec_at [s] names k ) ( string_data v ) )
        = k + k 1
    }
    ^ done
}

// What the thread stages of position `t`, read into f0 …
@ __gdp_fetch2 String o i slots s t s decl → v {
    : ~ i k 0
    ~ < k slots {
        : String b ( string_from `    #f@ = kd@ == 0 ? LD(x, (%) * C + ad@) : kd@ == 1 ? LD(w, (%) * nh * WN + ad@) : 0.0f;
` )
        : String kn ( string_new )
        ( string_push_int kn k )
        ( string_push_str o ( string_data ( string_replace ( string_replace ( string_replace b `#` decl ) `@` ( string_data kn ) ) `%` t ) ) )
        = k + k 1
    }
}

// … and from there to the half of xs at `at`.
@ __gdp_stage2 String o i slots s at → v {
    : ~ i k 0
    ~ < k slots {
        : String b ( string_from `    if (kd@ < 2) { ST(xs, % + s@, f@); }
` )
        : String kn ( string_new )
        ( string_push_int kn k )
        ( string_push_str o ( string_data ( string_replace ( string_replace b `@` ( string_data kn ) ) `%` at ) ) )
        = k + k 1
    }
}

// Four values of rule u's key from row i of the thread's quarter on, k0 … k3,
// in a block the caller closes.
@ __gdp_key String o i u i i → v {
    ( string_push_str o `    {
        float k0; float k1; float k2; float k3;
        LD4(xs, cur + ` ) ( string_push_int o * 128 + u 1 ) ( string_push_str o ` + p * 32 + ` ) ( string_push_int o i ) ( string_push_str o `, k0, k1, k2, k3);
` )
}

// The thread's part of what position `t` brings, into f0 … f_r, fv, fw
// (`decl`: they are new).
@ __gdp_fetch String o i r s t s in s decl → v {
    : ~ i u 0
    ~ <= u r {
        ( string_push_str o in ) ( string_push_str o decl ) ( string_push_str o `f` ) ( string_push_int o u )
        ( string_push_str o ` = LD(x, ` ) ( string_push_str o t ) ( string_push_str o ` * C + nh * dk * ` ) ( string_push_int o u ) ( string_push_str o ` + hd * dk + tid);
` )
        = u + u 1
    }
    ( string_push_str o in ) ( string_push_str o decl ) ( string_push_str o `fv = hasv ? LD(x, ` ) ( string_push_str o t ) ( string_push_str o ` * C + vo) : 0.0f;
` )
    ( string_push_str o in ) ( string_push_str o decl ) ( string_push_str o `fw = hasw ? LD(w, (` ) ( string_push_str o t ) ( string_push_str o ` * nh + hd) * ` ) ( string_push_int o ( __gdp_w r ) ) ( string_push_str o ` + tid) : 0.0f;
` )
}

// … and from there to the half of xs at `at`.
@ __gdp_stage String o i r i vat i wat s at → v {
    : ~ i u 0
    ~ <= u r {
        ( string_push_str o `ST(xs, ` ) ( string_push_str o at ) ( string_push_str o ` + ` ) ( string_push_int o * 128 u ) ( string_push_str o ` + tid, f` ) ( string_push_int o u ) ( string_push_str o `);
` )
        = u + u 1
    }
    ( string_push_str o `if (hasv) { ST(xs, ` ) ( string_push_str o at ) ( string_push_str o ` + ` ) ( string_push_int o vat ) ( string_push_str o ` + tid, fv); }
if (hasw) { ST(xs, ` ) ( string_push_str o at ) ( string_push_str o ` + ` ) ( string_push_int o wat ) ( string_push_str o ` + tid, fw); }
` )
}

// lk_gdp's CUDA text for r rules and columns of 32 · `parts` rows: thread gid
// is part `p` of column gid / parts.
@ __lk_gdp_body i r i parts → String {
    : String o ( string_from `LOCAL_F(sr, 32);
const int parts = ` )
    ( string_push_int o parts )
    ( string_push_str o `;
long long col = gid / parts;
int p = (int)(gid % parts);
bool live = col < nh * dv;
long long cc = live ? col : 0;
long long hd = cc / dv;
long long j = cc % dv;
long long C = hk * dk * (1 + nr) + nr * nh * dv;
long long so = hd * dk * dv + j + (long long)(p * 32) * dv;
// (a thread reads its slot-sfrom column before it writes any slot)
if (sfrom >= 0) {
    for (int i = 0; i < 32; i++) { ST(sr, i, LD(sk, sfrom * nh * dk * dv + so + (long long)i * dv)); }
} else {
    for (int i = 0; i < 32; i++) { ST(sr, i, LD(st, so + (long long)i * dv)); }
}
for (long long t = 0; t < batch; t++) {
    long long qo = t * C + hd / (nh / hk) * dk + p * 32;
    float qq = 0.0f;
    float sq = 0.0f;
` )
    ( __nc_each o r `    long long ko@ = qo + hk * dk * (1 + @);
    float kk@ = 0.0f;
    float kq@ = 0.0f;
    float sk@ = 0.0f;
` )
    ( __nc_pairs o r `    float g@_% = 0.0f;
` )
    ( string_push_str o `    for (int i = 0; i < 32; i++) {
        float sv = LD(sr, i);
        float qv = LD(x, qo + i);
        qq += qv * qv;
        sq += sv * qv;
` )
    ( __nc_each o r `        float kv@ = LD(x, ko@ + i);
        kk@ += kv@ * kv@;
        kq@ += kv@ * qv;
        sk@ += sv * kv@;
` )
    ( __nc_pairs o r `        g@_% += kv@ * kv%;
` )
    ( string_push_str o `    }
` )
    ( string_push_str o `    for (int m = 1; m < parts; m <<= 1) {
        qq += SHFL_XOR(qq, m);
        sq += SHFL_XOR(sq, m);
` )
    ( __nc_each o r `        kk@ += SHFL_XOR(kk@, m);
        kq@ += SHFL_XOR(kq@, m);
        sk@ += SHFL_XOR(sk@, m);
` )
    ( __nc_pairs o r `        g@_% += SHFL_XOR(g@_%, m);
` )
    ( string_push_str o `    }
    float qs = rsqrtf(qq + 1e-6f) * rsqrtf((float)dk);
    float sp = LD(al, t * sa + hd) + LD(dt, hd);
    sp = sp > 20.0f ? sp : log1pf(expf(sp));
    float gx = LD(A, hd) * sp;
    gx = ((float)dmin < 0.0f && gx < (float)dmin) ? (float)dmin : gx;
    float decay = expf(gx);
    long long vo = t * C + hk * dk * (1 + nr) + hd * dv + j;
    float acc = decay * sq;
` )
    // (d: δ times its key's 1/|k|, what the state and the later rules take)
    : ~ i u 0
    ~ < u r {
        : String un ( string_new )
        ( string_push_int un u )
        : String b ( string_from `    float ks@ = rsqrtf(kk@ + 1e-6f);
    float d@ = decay * sk@;
` )
        : ~ i w 0
        ~ < w u {
            ( string_push_str b `    d@ += g@_` ) ( string_push_int b w ) ( string_push_str b ` * d` ) ( string_push_int b w ) ( string_push_str b `;
` )
            = w + w 1
        }
        ( string_push_str b `    d@ = (LD(x, vo + @ * nh * dv) - d@ * ks@) * ks@ / (1.0f + expf(-LD(bt, t * sb + @ * nh + hd)));
    acc += kq@ * d@;
` )
        ( string_push_str o ( string_data ( string_replace b `@` ( string_data un ) ) ) )
        = u + u 1
    }
    ( string_push_str o `    for (int i = 0; i < 32; i++) {
        float sv = LD(sr, i) * decay;
` )
    ( __nc_each o r `        sv += LD(x, ko@ + i) * d@;
` )
    ( string_push_str o `        ST(sr, i, sv);
    }
    if (live && p == 0) { ST(o, t * nh * dv + hd * dv + j, acc * qs); }
    if (live && keep != 0 && t < batch - 1) {
        for (int i = 0; i < 32; i++) { ST(sk, t * nh * dk * dv + so + (long long)i * dv, LD(sr, i)); }
    }
}
if (live) {
    for (int i = 0; i < 32; i++) { ST(st, so + (long long)i * dv, LD(sr, i)); }
}` )
    ^ o
}

// The Gated DeltaProduct's output: y = RMSNorm(x · silu(z)) · g, normed a
// head (rows of n; `rows` = positions · heads), the gains g one for every
// element of a position (nh heads of n). `y` must not be `x`.
@ lk_gdp_norm GpuKit kit GkBuf x GkBuf z GkBuf g GkBuf y i n i nh f eps i rows inout ( Vec GkLaunch ) plan → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `x` x ) ( gk_call_dev_in c `z` z ) ( gk_call_dev_in c `g` g ) ( gk_call_dev c `y` y )
    ( gk_call_i64 c `n` n ) ( gk_call_i64 c `nh` nh ) ( gk_call_f64 c `eps` eps ) ( gk_call_i64 c `rows` rows )
    // CUDA: a warp a row, or four of a long one
    ? & != 0 ( nurl_str_eq ( gk_backend kit ) `cuda` ) >= n 256 {
        ^ ( _lk_rec kit c `nl_gdp_norm_4w` `SHARED_F(red, 4);
long long row = bid;
float ss = 0.0f;
for (long long i = tid; i < n; i += 128) {
    float zv = LD(z, row * n + i);
    float v = LD(x, row * n + i) * (zv / (1.0f + expf(-zv)));
    ss += v * v;
}
for (int m = 16; m > 0; m >>= 1) { ss += SHFL_XOR(ss, m); }
if ((tid & 31) == 0) { ST(red, tid >> 5, ss); }
SYNC();
float inv = rsqrtf((LD(red, 0) + LD(red, 1) + LD(red, 2) + LD(red, 3)) / n + (float)eps);
long long go = (row % nh) * n;
for (long long i = tid; i < n; i += 128) {
    float zv = LD(z, row * n + i);
    ST(y, row * n + i, LD(x, row * n + i) * (zv / (1.0f + expf(-zv))) * inv * LD(g, go + i));
}` rows 128 plan )
    } {}
    ? != 0 ( nurl_str_eq ( gk_backend kit ) `cuda` ) {
        ^ ( _lk_rec kit c `nl_gdp_norm_w` `long long warp = gid >> 5;
long long lane = gid & 31;
bool live = warp < rows;
long long row = live ? warp : 0;
float ss = 0.0f;
for (long long i = lane; i < n; i += 32) {
    float zv = LD(z, row * n + i);
    float v = LD(x, row * n + i) * (zv / (1.0f + expf(-zv)));
    ss += v * v;
}
for (int m = 16; m > 0; m >>= 1) { ss += SHFL_XOR(ss, m); }
float inv = rsqrtf(ss / n + (float)eps);
long long go = (row % nh) * n;
if (live) {
    for (long long i = lane; i < n; i += 32) {
        float zv = LD(z, row * n + i);
        ST(y, row * n + i, LD(x, row * n + i) * (zv / (1.0f + expf(-zv))) * inv * LD(g, go + i));
    }
}` ( gk_grid * rows 32 128 ) 128 plan )
    } {}
    ^ ( _lk_ew kit c `nl_gdp_norm` `if (gid < rows) {
    WIN(xr, x, gid * n, n);
    WIN(zr, z, gid * n, n);
    WIN(gr, g, (gid % nh) * n, n);
    WIN(yr, y, gid * n, n);
    float ss = 0.0f;
    for (int i = 0; i < LEN(xr) && i < LEN(zr) && i < LEN(yr); i++) {
        float zv = LD(zr, i);
        float v = LD(xr, i) * (zv / (1.0f + expf(-zv)));
        ST(yr, i, v);
        ss += v * v;
    }
    float inv = rsqrtf(ss / n + (float)eps);
    for (int i = 0; i < LEN(yr) && i < LEN(gr); i++) { ST(yr, i, LD(yr, i) * inv * LD(gr, i)); }
}` rows plan )
}
