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
// `x` is the conv's output, C = h·dk·(1 + r) + r·h·dv values a position:
//   [q (h·dk) | k_1 … k_r (h·dk each) | v_1 … v_r (h·dv each)]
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
// CUDA with dk = 128: four threads share a column, each with 32 of its rows
// in registers for the whole batch, the partial sums joined by shuffles. Elsewhere
// a thread a column runs the rules as they are written above.
// `keep`, `sk` and `sfrom` are lk_deltanet's.

// The most rules a position may have (what lk_gdp's text is built for).
: i LK_GDP_MAX 4

@ lk_gdp GpuKit kit GkBuf x GkBuf bt GkBuf al GkBuf dt GkBuf A f dmin GkBuf st GkBuf o i h i dk i dv i r i batch GkBuf sk i keep i sfrom inout ( Vec GkLaunch ) plan → b {
    ? | < r 1 > r LK_GDP_MAX { ^ F } {}
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `x` x ) ( gk_call_dev_in c `bt` bt ) ( gk_call_dev_in c `al` al )
    ( gk_call_dev_in c `dt` dt ) ( gk_call_dev_in c `A` A ) ( gk_call_dev c `st` st ) ( gk_call_dev c `o` o )
    ( gk_call_i64 c `nh` h ) ( gk_call_i64 c `dk` dk ) ( gk_call_i64 c `dv` dv ) ( gk_call_i64 c `nr` r )
    ( gk_call_i64 c `batch` batch ) ( gk_call_f64 c `dmin` dmin )
    ( gk_call_dev c `sk` ? ( gk_buf_ok sk ) sk st ) ( gk_call_i64 c `keep` ? ( gk_buf_ok sk ) keep 0 )
    : String psf ( _lk_psfrom c sk sfrom )
    ? & == dk 128 != 0 ( nurl_str_eq ( gk_backend kit ) `cuda` ) {
        : String nm ( string_from `nl_gdp4_` )
        ( string_push_int nm r )
        ^ ( _lk_rec kit c ( string_data nm ) ( string_data ( string_concat psf ( __lk_gdp_body r ) ) ) ( gk_grid * * h dv 4 128 ) 128 plan )
    } {}
    ^ ( _lk_ew kit c `nl_gdp` ( string_data ( string_concat psf ( string_from `if (gid < nh * dv) {
    long long hd = gid / dv;
    long long j = gid % dv;
    long long C = nh * dk * (1 + nr) + nr * nh * dv;
    long long so = hd * dk * dv + j;
    // (the thread's column of slot sfrom, read before any slot is written)
    if (sfrom >= 0) {
        for (long long i = 0; i < dk; i++) { ST(st, so + i * dv, LD(sk, sfrom * nh * dk * dv + so + i * dv)); }
    }
    for (long long t = 0; t < batch; t++) {
        long long qo = t * C + hd * dk;
        float qq = 0.0f;
        for (long long i = 0; i < dk; i++) { qq += LD(x, qo + i) * LD(x, qo + i); }
        float qs = rsqrtf(qq + 1e-6f) * rsqrtf((float)dk);
        float sp = LD(al, t * nh + hd) + LD(dt, hd);
        sp = sp > 20.0f ? sp : log1pf(expf(sp));
        float g = LD(A, hd) * sp;
        if ((float)dmin < 0.0f && g < (float)dmin) { g = (float)dmin; }
        float decay = expf(g);
        for (long long i = 0; i < dk; i++) { ST(st, so + i * dv, LD(st, so + i * dv) * decay); }
        for (long long u = 0; u < nr; u++) {
            long long ko = qo + nh * dk * (1 + u);
            float kk = 0.0f;
            float kvm = 0.0f;
            for (long long i = 0; i < dk; i++) { kk += LD(x, ko + i) * LD(x, ko + i); kvm += LD(st, so + i * dv) * LD(x, ko + i); }
            float ks = rsqrtf(kk + 1e-6f);
            float beta = 1.0f / (1.0f + expf(-LD(bt, (t * nr + u) * nh + hd)));
            float delta = (LD(x, t * C + nh * dk * (1 + nr) + (u * nh + hd) * dv + j) - kvm * ks) * beta;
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

// lk_gdp's CUDA text for r rules: thread gid is quarter `p` of column gid / 4.
@ __lk_gdp_body i r → String {
    : String o ( string_from `LOCAL_F(sr, 32);
long long col = gid >> 2;
int p = (int)(gid & 3);
bool live = col < nh * dv;
long long cc = live ? col : 0;
long long hd = cc / dv;
long long j = cc % dv;
long long C = nh * dk * (1 + nr) + nr * nh * dv;
long long so = hd * dk * dv + j + (long long)(p * 32) * dv;
// (a thread reads its slot-sfrom column before it writes any slot)
if (sfrom >= 0) {
    for (int i = 0; i < 32; i++) { ST(sr, i, LD(sk, sfrom * nh * dk * dv + so + (long long)i * dv)); }
} else {
    for (int i = 0; i < 32; i++) { ST(sr, i, LD(st, so + (long long)i * dv)); }
}
for (long long t = 0; t < batch; t++) {
    long long qo = t * C + hd * dk + p * 32;
    float qq = 0.0f;
    float sq = 0.0f;
` )
    ( __nc_each o r `    long long ko@ = qo + nh * dk * (1 + @);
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
    for (int m = 1; m < 4; m <<= 1) {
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
    float sp = LD(al, t * nh + hd) + LD(dt, hd);
    sp = sp > 20.0f ? sp : log1pf(expf(sp));
    float gx = LD(A, hd) * sp;
    gx = ((float)dmin < 0.0f && gx < (float)dmin) ? (float)dmin : gx;
    float decay = expf(gx);
    long long vo = t * C + nh * dk * (1 + nr) + hd * dv + j;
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
        ( string_push_str b `    d@ = (LD(x, vo + @ * nh * dv) - d@ * ks@) * ks@ / (1.0f + expf(-LD(bt, (t * nr + @) * nh + hd)));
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
    // CUDA: a warp a row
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
