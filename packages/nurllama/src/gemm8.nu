// Copyright (c) 2026 The NURL Project Developers
// SPDX-License-Identifier: MIT OR Apache-2.0
// ============================================================
//  gemm8.nu — the int8 tensor-core GEMM (prefill)
//
//  y[pos][row] = Σ_k W[row][k]·x[pos][k] for a chunk of positions, on the
//  int8 tensor cores (gpukit's IMMA16832 / IMMA16816: s8 in, s32
//  accumulate — four times the f16-with-f32-accumulate rate on an RTX 4090).
//
//  x is quantised first (lk_quant_g8): every 32 consecutive values of a
//  position's row share a scale d = max|x| / 127, and XS keeps d·Σq for
//  the K-quants' mins. The weights stay in their GGUF blocks; a block of
//  256 threads takes 128 rows × BN positions (BN 128, or 64 for a short
//  batch) and walks K in tiles of 128: each tile's weight quants go to
//  shared memory as signed bytes, laid out for the MMA's A fragment (the
//  rows g and g + 8 of a 16-row tile side by side, so one 64-bit load is a
//  lane's a0/a1 or a2/a3), with one float scale per 32 (16 for Q6_K) a
//  row; x's bytes go beside them, laid out for B. The next tile's global
//  words are fetched into registers while this tile multiplies. For every
//  32-wide k step and 16 × 8 output tile, one int8 MMA gives the integer
//  dots, and each lands in the f32 accumulator scaled by the row's scale
//  times the position's: Σ_j wscale_j · xscale_j · dot_j. Q4_K / Q5_K's
//  mins (− dmin·m_j · d·Σq_j) are a small product of their own — rows ×
//  4 sub-blocks by 4 × positions a tile — and run on the f16 MMA straight
//  into the accumulator, scaled by 256 each way to stay inside f16.
//  Q6_K's scales are per 16: two k16 MMAs a step.
//
//  Exactness: every integer sum is exact; what differs from the f32
//  reference is x's int8 rounding (relative ~1e-2 of a dot, as llama.cpp's
//  MMQ — whose q8_1 activations this mirrors) and the mins' f16 rounding.
//
//  Types: Q4_K, Q5_K, Q6_K, Q8_0 (the split row layout lk_q8_repack
//  writes). lk_g8_ok says which calls it takes.
// ============================================================
$ `kernels.nu`

// the int8 GEMM on (NURLLAMA_G8=0: the f16 tensor-core GEMM instead)
: ~ i g_lk_g8 1
: ~ i g_lk_g8_done 0

@ __lk_g8_env → v {
    ? != g_lk_g8_done 0 { ^ } {}
    = g_lk_g8_done 1
    ?? ( env_get `NURLLAMA_G8` ) { T gv → { ?? ( string_to_int gv ) { T gn → { = g_lk_g8 gn } F _ → {} } } F → {} }
}

// Can lk_gemm8 take this product? (xq: the quantised x's buffer, viewed as
// bytes — batch·cols of them must fit.)
@ lk_g8_ok b warp LkW w i woff i rows i cols i batch GkBuf xq → b {
    ( _lk_env )
    ( __lk_g8_env )
    ? | | ! warp < g_lk_g8 1 ! ( gk_buf_ok xq ) { ^ F } {}
    : i gt . w gt
    : b kq | | == gt 12 == gt 13 == gt 14
    : b q8 == gt 8
    ? | kq q8 {} { ^ F }
    ? | < batch g_lk_gemm_min < rows 128 { ^ F } {}
    ? > * batch cols * 4 ( gk_buf_len xq ) { ^ F } {}
    // (word loads: Q4_K / Q5_K / Q8_0 rows start 4-aligned; Q6_K's 210-byte
    // blocks are read a half-word pair at a time where they are not)
    ? kq { ^ & == % cols 256 0 == % woff ? == gt 14 2 4 0 } {}
    ^ & == % cols 128 0 == % woff 4 0
}

// x[xoff ..][0 .. n) quantised for lk_gemm8: XQ byte e (signed), XD[e / 32]
// the group's scale, XS[e / 32] = scale · Σ its bytes.
@ lk_quant_g8 GpuKit kit GkBuf x i xoff i n GkBuf xq GkBuf xd GkBuf xs inout ( Vec GkLaunch ) plan → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `x` x ) ( gk_call_bytes c `XQ` ( gk_bbuf_of xq 0 * 4 ( gk_buf_len xq ) ) ) ( gk_call_dev c `XD` xd ) ( gk_call_dev c `XS` xs )
    ( gk_call_i64 c `xoff` xoff ) ( gk_call_i64 c `n` n )
    ^ ( _lk_rec kit c `nl_quant_g8` `long long e = bid * 128 + tid;
float v = e < n ? LD(x, xoff + e) : 0.0f;
float am = fabsf(v);
for (int off = 16; off > 0; off >>= 1) { am = fmaxf(am, SHFL_XOR(am, off)); }
float d = am / 127.0f;
float id = d > 0.0f ? 1.0f / d : 0.0f;
int q = (int)roundf(v * id);
int sq = q;
for (int off = 16; off > 0; off >>= 1) { sq += SHFL_XOR(sq, off); }
if (e < n) { ST(XQ, e, (unsigned int)(q & 255)); }
if (e < n && (e & 31) == 0) { ST(XD, e >> 5, d); ST(XS, e >> 5, d * (float)sq); }` / + n 127 128 128 plan )
}

// y[yoff + pos·rows + row] = the product, for rows × batch (lk_g8_ok
// first). `fresh`: quantise x now (else XQ / XD / XS already hold it).
@ lk_gemm8 GpuKit kit LkW w i woff GkBuf x i xoff GkBuf y i yoff i rows i cols i batch GkBuf xq GkBuf xd GkBuf xs b fresh inout ( Vec GkLaunch ) plan → b {
    ? fresh { ? ( lk_quant_g8 kit x xoff * batch cols xq xd xs plan ) {} { ^ F } } {}
    : i gt . w gt
    : i bn ? > batch 64 128 64
    : ~ GkCall c ( gk_call_new )
    ( gk_call_bytes_in c `W` . w q )
    ( gk_call_bytes_in c `XQ` ( gk_bbuf_of xq 0 * 4 ( gk_buf_len xq ) ) ) ( gk_call_dev_in c `XD` xd ) ( gk_call_dev_in c `XS` xs ) ( gk_call_dev c `y` y )
    ( gk_call_i64 c `woff` woff ) ( gk_call_i64 c `yoff` yoff )
    ( gk_call_i64 c `rows` rows ) ( gk_call_i64 c `cols` cols ) ( gk_call_i64 c `batch` batch )
    : i grid * / + rows 127 128 / + batch - bn 1 bn
    : String nm ( string_from ? == gt 12 `nl_g8_q4_k_` ? == gt 13 `nl_g8_q5_k_` ? == gt 14 `nl_g8_q6_k_` `nl_g8_q8_0_` )
    ( string_push_int nm bn )
    ^ ( _lk_rec kit c ( string_data nm ) ( string_data ( __lk_g8_body gt bn ) ) grid 256 plan )
}

// ── the kernel's source ─────────────────────────────────────────────
//
// Built from templates: `%U` is a per-thread unit's index, `%O` its first
// item (256·unit); the compute's `%M` / `%N` an m / n tile, `%P` / `%R`
// the m tile's first row pair / row, `%C` the n tile's first position,
// `%H` a warp's positions (BN / 2), `%Y` BN·2.

@ __lk_g8_r String t s k i v → String {
    : ~ String n ( string_new )
    ( string_push_int n v )
    ^ ( string_replace t k ( string_data n ) )
}

// One unit's copy of `tmpl` (its %U / %O, and %Y) onto o.
@ __lk_g8_unit inout String o s tmpl i u i bn → v {
    : String a ( __lk_g8_r ( string_from tmpl ) `%U` u )
    : String b2 ( __lk_g8_r a `%O` * 256 u )
    : String c2 ( __lk_g8_r b2 `%Y` * bn 2 )
    ( string_append o c2 )
}

// The word at byte `e` of W, whose address may be 2 mod 4 (Q6_K blocks).
@ __lk_g8_w32 s e → String {
    : ~ String o ( string_from `(((` )
    ( string_push_str o e ) ( string_push_str o `) & 3u) == 0u ? LD32(W, ` ) ( string_push_str o e )
    ( string_push_str o `) : (LD16(W, ` ) ( string_push_str o e ) ( string_push_str o `) | (LD16(W, (` ) ( string_push_str o e ) ( string_push_str o `) + 2u) << 16)))` )
    ^ o
}

// A weight unit's row pair (rows r and r + 8 of a 16-row tile) and its
// byte bases — the K-quants' (four units; `%S` the items' shift to the pair).
: s G8_WD `unsigned int wr%U = 0u; unsigned int wr8%U = 0u; int wcq%U = 0;
{
    int it = (int)tid + %O;
    int pr = it >> %S;
    int r = (pr >> 3) * 16 + (pr & 7);
    long long gr = row0 + r < rows ? row0 + r : rows - 1;
    long long gr8 = row0 + r + 8 < rows ? row0 + r + 8 : rows - 1;
    wcq%U = (it >> 3) & %Q;
    wr%U = (unsigned int)(woff + gr * rowb) + %A + 4u * (unsigned int)(it & 7);
    wr8%U = (unsigned int)(woff + gr8 * rowb) + %A + 4u * (unsigned int)(it & 7);
}
unsigned int pqa%U = 0u; unsigned int pqb%U = 0u; unsigned int pha%U = 0u; unsigned int phb%U = 0u;
`

@ __lk_g8_wd inout String o i u i gt → v {
    : b q8 == gt 8
    : ~ String t ( string_from G8_WD )
    = t ( string_replace t `%S` ? q8 `5` `4` )
    = t ( string_replace t `%Q` ? q8 `3` `1` )
    = t ( string_replace t `%A` ? q8 `2u * nb8 + 32u * (unsigned int)wcq%U` `0u` )
    ( __lk_g8_unit o ( string_data t ) u 0 )
}

// A unit's global loads (into its prefetch registers) for the tile at kq.
@ __lk_g8_wg inout String o i u i gt → v {
    ? == gt 8 {
        ( __lk_g8_unit o `    pqa%U = LD32(W, wr%U + kq);
    pqb%U = LD32(W, wr8%U + kq);
` u 0 )
        ^
    } {}
    ? == gt 14 {
        : ~ String t ( string_from `    {
    unsigned int qo = kb + 64u * hh + 32u * (unsigned int)wcq%U;
    unsigned int ho = kb + 128u + 32u * hh;
    pqa%U = ` )
        ( string_append t ( __lk_g8_w32 `wr%U + qo` ) ) ( string_push_str t `;
    pqb%U = ` ) ( string_append t ( __lk_g8_w32 `wr8%U + qo` ) ) ( string_push_str t `;
    pha%U = ` ) ( string_append t ( __lk_g8_w32 `wr%U + ho` ) ) ( string_push_str t ` >> (2 * wcq%U);
    phb%U = ` ) ( string_append t ( __lk_g8_w32 `wr8%U + ho` ) ) ( string_push_str t ` >> (2 * wcq%U);
    }
` )
        ( __lk_g8_unit o ( string_data t ) u 0 )
        ^
    } {}
    : b five == gt 13
    ( __lk_g8_unit o ? five `    {
    unsigned int c = 2u * hh + (unsigned int)wcq%U;
    pqa%U = LD32(W, wr%U + kb + 48u + 32u * c);
    pqb%U = LD32(W, wr8%U + kb + 48u + 32u * c);
    pha%U = LD32(W, wr%U + kb + 16u) >> (2u * c);
    phb%U = LD32(W, wr8%U + kb + 16u) >> (2u * c);
    }
` `    {
    unsigned int c = 2u * hh + (unsigned int)wcq%U;
    pqa%U = LD32(W, wr%U + kb + 16u + 32u * c);
    pqb%U = LD32(W, wr8%U + kb + 16u + 32u * c);
    }
` u 0 )
}

// A unit's shared stores: its words as signed bytes, rows r | r + 8.
@ __lk_g8_ws inout String o i u i gt → v {
    ? == gt 8 {
        ( __lk_g8_unit o `    ST(wq, (((int)tid + %O) >> 5) * 36 + (((int)tid + %O) & 31), (long long)pqa%U | ((long long)pqb%U << 32));
` u 0 )
        ^
    } {}
    ? == gt 14 {
        // 6-bit quants − 32: bit 5 flipped is the value's 6-bit two's
        // complement; its sign bit times 6 fills bits 6 and 7
        ( __lk_g8_unit o `    {
    int it = (int)tid + %O;
    int o = (it >> 4) * 36 + 8 * ((it >> 3) & 1) + (it & 7);
    unsigned int la = ((pqa%U & 252645135u) | ((pha%U & 50529027u) << 4)) ^ 538976288u;
    unsigned int lb = ((pqb%U & 252645135u) | ((phb%U & 50529027u) << 4)) ^ 538976288u;
    unsigned int ua = (((pqa%U >> 4) & 252645135u) | (((pha%U >> 4) & 50529027u) << 4)) ^ 538976288u;
    unsigned int ub = (((pqb%U >> 4) & 252645135u) | (((phb%U >> 4) & 50529027u) << 4)) ^ 538976288u;
    ST(wq, o, (long long)(la | (la & 538976288u) * 6u) | ((long long)(lb | (lb & 538976288u) * 6u) << 32));
    ST(wq, o + 16, (long long)(ua | (ua & 538976288u) * 6u) | ((long long)(ub | (ub & 538976288u) * 6u) << 32));
    }
` u 0 )
        ^
    } {}
    : b five == gt 13
    ( __lk_g8_unit o ? five `    {
    int it = (int)tid + %O;
    int o = (it >> 4) * 36 + 16 * ((it >> 3) & 1) + (it & 7);
    ST(wq, o, (long long)((pqa%U & 252645135u) | ((pha%U & 16843009u) << 4)) | ((long long)((pqb%U & 252645135u) | ((phb%U & 16843009u) << 4)) << 32));
    ST(wq, o + 8, (long long)(((pqa%U >> 4) & 252645135u) | (((pha%U >> 1) & 16843009u) << 4)) | ((long long)(((pqb%U >> 4) & 252645135u) | (((phb%U >> 1) & 16843009u) << 4)) << 32));
    }
` `    {
    int it = (int)tid + %O;
    int o = (it >> 4) * 36 + 16 * ((it >> 3) & 1) + (it & 7);
    ST(wq, o, (long long)(pqa%U & 252645135u) | ((long long)(pqb%U & 252645135u) << 32));
    ST(wq, o + 8, (long long)((pqa%U >> 4) & 252645135u) | ((long long)((pqb%U >> 4) & 252645135u) << 32));
    }
` u 0 )
}

// The weight scales: declarations, loads, stores (per type).
@ __lk_g8_sd inout String o i gt → v {
    ? == gt 8 {
        : ~ i u 0
        ~ < u 2 {
            ( __lk_g8_unit o `unsigned int sr%U = 0u;
{
    int e = (int)tid + %O;
    long long gr = row0 + (e >> 2) < rows ? row0 + (e >> 2) : rows - 1;
    sr%U = (unsigned int)(woff + gr * rowb) + 2u * (unsigned int)(e & 3);
}
unsigned int pd8%U = 0u;
` u 0 )
            = u + u 1
        }
        ^
    } {}
    ( string_push_str o `unsigned int sr = 0u;
{
    int r = (int)tid >> 1;
    long long gr = row0 + r < rows ? row0 + r : rows - 1;
    sr = (unsigned int)(woff + gr * rowb);
}
unsigned int pdm = 0u; unsigned int ps0 = 0u; unsigned int ps1 = 0u; unsigned int ps2 = 0u;
` )
}

@ __lk_g8_sg inout String o i gt → v {
    ? == gt 8 {
        ( string_push_str o `    pd80 = LD16(W, sr0 + (kq >> 4));
    pd81 = LD16(W, sr1 + (kq >> 4));
` )
        ^
    } {}
    ? == gt 14 {
        ( string_push_str o `    ps0 = ` ) ( string_append o ( __lk_g8_w32 `sr + kb + 192u + 8u * hh + 4u * (unsigned int)(tid & 1)` ) )
        ( string_push_str o `;
    pdm = LD16(W, sr + kb + 208u);
` )
        ^
    } {}
    ( string_push_str o `    pdm = LD32(W, sr + kb);
    ps0 = LD32(W, sr + kb + 4u);
    ps1 = LD32(W, sr + kb + 8u);
    ps2 = LD32(W, sr + kb + 12u);
` )
}

@ __lk_g8_ss inout String o i gt → v {
    ? == gt 8 {
        ( string_push_str o `    ST(wsc, (int)tid, F16(pd80));
    ST(wsc, (int)tid + 256, F16(pd81));
` )
        ^
    } {}
    ? == gt 14 {
        ( string_push_str o `    {
    int r = (int)tid >> 1;
    int t = (int)tid & 1;
    float d = F16(pdm);
    ST(wsc, r * 8 + 4 * t, d * (float)(signed char)(ps0 & 255u));
    ST(wsc, r * 8 + 4 * t + 1, d * (float)(signed char)((ps0 >> 8) & 255u));
    ST(wsc, r * 8 + 4 * t + 2, d * (float)(signed char)((ps0 >> 16) & 255u));
    ST(wsc, r * 8 + 4 * t + 3, d * (float)(signed char)(ps0 >> 24));
    }
` )
        ^
    } {}
    // Q4_K / Q5_K: the 6-bit scales and mins of sub-blocks hh4 + 2t, +1
    ( string_push_str o `    {
    int r = (int)tid >> 1;
    int t = (int)tid & 1;
    float d = F16(pdm & 65535u);
    float dmin = F16(pdm >> 16);
    int sb0 = hh4 + 2 * t;
    int sh0 = 8 * (sb0 & 3);
    int sh1 = sh0 + 8;
    int a0 = (int)((ps0 >> sh0) & 255u); int b0 = (int)((ps1 >> sh0) & 255u); int c0 = (int)((ps2 >> sh0) & 255u);
    int a1 = (int)((ps0 >> sh1) & 255u); int b1 = (int)((ps1 >> sh1) & 255u); int c1 = (int)((ps2 >> sh1) & 255u);
    bool lo = sb0 < 4;
    ST(wsc, r * 4 + 2 * t, d * (float)(lo ? (a0 & 63) : ((c0 & 15) | ((a0 >> 6) << 4))));
    ST(wsc, r * 4 + 2 * t + 1, d * (float)(lo ? (a1 & 63) : ((c1 & 15) | ((a1 >> 6) << 4))));
    float m0 = dmin * (float)(lo ? (b0 & 63) : ((c0 >> 4) | ((b0 >> 6) << 4)));
    float m1 = dmin * (float)(lo ? (b1 & 63) : ((c1 >> 4) | ((b1 >> 6) << 4)));
    ST(wmh, (int)tid, (long long)HPACK2(-256.0f * m0, -256.0f * m1));
    }
` )
}

// x's units: 16 items (position, sub-block, word pair) a position, then
// the scales of (position, sub-block pair).
: s G8_XD `unsigned int xb%U = 0u; bool xk%U = false;
{
    int it = (int)tid + %O;
    long long gp = pos0 + (it >> 4);
    xk%U = gp < batch;
    xb%U = (unsigned int)((xk%U ? gp : 0) * cols) + 32u * (unsigned int)((it >> 2) & 3) + 4u * (unsigned int)(it & 3);
}
unsigned int pxa%U = 0u; unsigned int pxb%U = 0u;
`
: s G8_XG `    pxa%U = xk%U ? LD32(XQ, xb%U + kq) : 0u;
    pxb%U = xk%U ? LD32(XQ, xb%U + kq + 16u) : 0u;
`
: s G8_XS `    ST(xq, (((int)tid + %O) >> 4) * 20 + (((int)tid + %O) & 15), (long long)pxa%U | ((long long)pxb%U << 32));
`
: s G8_DD `unsigned int db%U = 0u; bool dk%U = false;
{
    int e = (int)tid + %O;
    long long gp = pos0 + (e >> 1);
    dk%U = gp < batch && e < %Y;
    db%U = (unsigned int)((dk%U ? gp : 0) * (cols / 32)) + 2u * (unsigned int)(e & 1);
}
float pd0%U = 0.0f; float pd1%U = 0.0f; float pm0%U = 0.0f; float pm1%U = 0.0f;
`
: s G8_DG `    pd0%U = dk%U ? LD(XD, db%U + (kq >> 5)) : 0.0f;
    pd1%U = dk%U ? LD(XD, db%U + (kq >> 5) + 1u) : 0.0f;
`
: s G8_MG `    pm0%U = dk%U ? LD(XS, db%U + (kq >> 5)) : 0.0f;
    pm1%U = dk%U ? LD(XS, db%U + (kq >> 5) + 1u) : 0.0f;
`
: s G8_DS `    if ((int)tid + %O < %Y) {
    int e = (int)tid + %O;
    ST(xsd, (e >> 1) * 4 + 2 * (e & 1), pd0%U);
    ST(xsd, (e >> 1) * 4 + 2 * (e & 1) + 1, pd1%U);
`
: s G8_MS `    ST(xsh, e, (long long)HPACK2(pm0%U * 0.00390625f, pm1%U * 0.00390625f));
`

// One tile's global loads into the prefetch registers (k = `k`).
@ __lk_g8_load inout String o i gt i bn s k b mins → v {
    ( string_push_str o `{
    unsigned int kq = (unsigned int)(` ) ( string_push_str o k ) ( string_push_str o `);
    unsigned int kb = (kq >> 8) * ` )
    ( string_push_str o ? == gt 12 `144u` ? == gt 13 `176u` ? == gt 14 `210u` `0u` )
    ( string_push_str o `;
    unsigned int hh = (kq >> 7) & 1u;
` )
    : i nwu ? == gt 8 8 4
    : ~ i u 0
    ~ < u nwu { ( __lk_g8_wg o u gt ) = u + u 1 }
    ( __lk_g8_sg o gt )
    = u 0
    ~ < u / bn 16 { ( __lk_g8_unit o G8_XG u bn ) = u + u 1 }
    ( __lk_g8_unit o G8_DG 0 bn )
    ? mins { ( __lk_g8_unit o G8_MG 0 bn ) } {}
    ( string_push_str o `}
` )
}

// The compute of one tile: 4 k32 steps of IMMAs (Q6_K: k16 pairs) into
// the f accumulators, then the mins' f16 MMA.
: s G8_CA `        long long la%M = LD(wq, (wm * 16 + %P + g) * 36 + sl * 8 + t4);
        long long lb%M = LD(wq, (wm * 16 + %P + g) * 36 + sl * 8 + 4 + t4);
`
: s G8_CW `        float wa%M = LD(wsc, (wm * 32 + %R + g) * 4 + sl);
        float wb%M = LD(wsc, (wm * 32 + %R + 8 + g) * 4 + sl);
`
: s G8_CW6 `        float wa%M = LD(wsc, (wm * 32 + %R + g) * 8 + 2 * sl);
        float wb%M = LD(wsc, (wm * 32 + %R + 8 + g) * 8 + 2 * sl);
        float wc%M = LD(wsc, (wm * 32 + %R + g) * 8 + 2 * sl + 1);
        float we%M = LD(wsc, (wm * 32 + %R + 8 + g) * 8 + 2 * sl + 1);
`
: s G8_CX `        {
        long long lx = LD(xq, (wn * %H + %C + g) * 20 + sl * 4 + t4);
        float d0 = LD(xsd, (wn * %H + %C + 2 * t4) * 4 + sl);
        float d1 = LD(xsd, (wn * %H + %C + 2 * t4 + 1) * 4 + sl);
`
: s G8_CM `        {
        int c0 = 0; int c1 = 0; int c2 = 0; int c3 = 0;
        IMMA16832(la%M & 4294967295LL, la%M >> 32, lb%M & 4294967295LL, lb%M >> 32, lx & 4294967295LL, lx >> 32, c0, c1, c2, c3);
        f%M_%N_0 += (float)c0 * (wa%M * d0);
        f%M_%N_1 += (float)c1 * (wa%M * d1);
        f%M_%N_2 += (float)c2 * (wb%M * d0);
        f%M_%N_3 += (float)c3 * (wb%M * d1);
        }
`
: s G8_CM6 `        {
        int c0 = 0; int c1 = 0; int c2 = 0; int c3 = 0;
        int e0 = 0; int e1 = 0; int e2 = 0; int e3 = 0;
        IMMA16816(la%M & 4294967295LL, la%M >> 32, lx & 4294967295LL, c0, c1, c2, c3);
        IMMA16816(lb%M & 4294967295LL, lb%M >> 32, lx >> 32, e0, e1, e2, e3);
        f%M_%N_0 += (float)c0 * (wa%M * d0) + (float)e0 * (wc%M * d0);
        f%M_%N_1 += (float)c1 * (wa%M * d1) + (float)e1 * (wc%M * d1);
        f%M_%N_2 += (float)c2 * (wb%M * d0) + (float)e2 * (we%M * d0);
        f%M_%N_3 += (float)c3 * (wb%M * d1) + (float)e3 * (we%M * d1);
        }
`
: s G8_HA `    long long hma%M = t4 < 2 ? LD(wmh, (wm * 32 + %R + g) * 2 + t4) : 0LL;
    long long hmb%M = t4 < 2 ? LD(wmh, (wm * 32 + %R + 8 + g) * 2 + t4) : 0LL;
`
: s G8_HX `    long long hx%N = t4 < 2 ? LD(xsh, (wn * %H + %C + g) * 2 + t4) : 0LL;
`
: s G8_HM `    MMA16816(hma%M, hmb%M, 0, 0, hx%N, 0, f%M_%N_0, f%M_%N_1, f%M_%N_2, f%M_%N_3);
`

// tmpl with an (m, n) tile's numbers in
@ __lk_g8_mn inout String o s tmpl i m i n i bn → v {
    : String a ( __lk_g8_r ( string_from tmpl ) `%M` m )
    : String b2 ( __lk_g8_r a `%N` n )
    : String c2 ( __lk_g8_r b2 `%P` * m 8 )
    : String d2 ( __lk_g8_r c2 `%R` * m 16 )
    : String e2 ( __lk_g8_r d2 `%C` * n 8 )
    : String f2 ( __lk_g8_r e2 `%H` / bn 2 )
    ( string_append o f2 )
}

@ __lk_g8_body i gt i bn → String {
    : b mins | == gt 12 == gt 13
    : b k16 == gt 14
    : i nt / bn 16
    : ~ String o ( string_from `SHARED_L(wq, 2304);
SHARED_L(xq, ` )
    ( string_push_int o * bn 20 ) ( string_push_str o `);
SHARED_F(wsc, ` ) ( string_push_int o ? k16 1024 512 ) ( string_push_str o `);
SHARED_F(xsd, ` ) ( string_push_int o * bn 4 ) ( string_push_str o `);
` )
    ? mins {
        ( string_push_str o `SHARED_L(wmh, 256);
SHARED_L(xsh, ` ) ( string_push_int o * bn 2 ) ( string_push_str o `);
` )
    } {}
    ( string_push_str o `long long nbm = (rows + 127) / 128;
long long bm = bid % nbm;
long long bn = bid / nbm;
long long row0 = bm * 128;
long long pos0 = bn * ` ) ( string_push_int o bn ) ( string_push_str o `;
int warp = (int)(tid >> 5);
int lane = (int)(tid & 31);
int g = lane >> 2;
int t4 = lane & 3;
int wm = warp >> 1;
int wn = warp & 1;
` )
    ? == gt 8 {
        ( string_push_str o `unsigned int nb8 = (unsigned int)(cols / 32);
unsigned int rowb = nb8 * 34u;
` )
    } {
        ( string_push_str o `unsigned int rowb = (unsigned int)(cols / 256) * ` )
        ( string_push_str o ? == gt 12 `144u;
` ? == gt 13 `176u;
` `210u;
` )
    }
    : i nwu ? == gt 8 8 4
    : ~ i u 0
    ~ < u nwu { ( __lk_g8_wd o u gt ) = u + u 1 }
    ( __lk_g8_sd o gt )
    = u 0
    ~ < u nt { ( __lk_g8_unit o G8_XD u bn ) = u + u 1 }
    ( __lk_g8_unit o G8_DD 0 bn )
    : ~ i m 0
    : ~ i n 0
    ~ < m 2 {
        = n 0
        ~ < n nt {
            ( __lk_g8_mn o `float f%M_%N_0 = 0.0f; float f%M_%N_1 = 0.0f; float f%M_%N_2 = 0.0f; float f%M_%N_3 = 0.0f;
` m n bn )
            = n + n 1
        }
        = m + m 1
    }
    ( __lk_g8_load o gt bn `0` mins )
    ( string_push_str o `for (long long kk = 0; kk < cols; kk += 128) {
{
    int hh4 = (int)((kk >> 5) & 4);
` )
    = u 0
    ~ < u nwu { ( __lk_g8_ws o u gt ) = u + u 1 }
    ( __lk_g8_ss o gt )
    = u 0
    ~ < u nt { ( __lk_g8_unit o G8_XS u bn ) = u + u 1 }
    ( __lk_g8_unit o G8_DS 0 bn )
    ? mins { ( __lk_g8_unit o G8_MS 0 bn ) } {}
    ( string_push_str o `    }
}
    SYNC();
    if (kk + 128 < cols) {
` )
    ( __lk_g8_load o gt bn `kk + 128` mins )
    ( string_push_str o `    }
    for (int sl = 0; sl < 4; sl++) {
` )
    = m 0
    ~ < m 2 {
        ( __lk_g8_mn o G8_CA m 0 bn )
        ( __lk_g8_mn o ? k16 G8_CW6 G8_CW m 0 bn )
        = m + m 1
    }
    = n 0
    ~ < n nt {
        ( __lk_g8_mn o G8_CX 0 n bn )
        = m 0
        ~ < m 2 { ( __lk_g8_mn o ? k16 G8_CM6 G8_CM m n bn ) = m + m 1 }
        ( string_push_str o `        }
` )
        = n + n 1
    }
    ( string_push_str o `    }
` )
    ? mins {
        = m 0
        ~ < m 2 { ( __lk_g8_mn o G8_HA m 0 bn ) = m + m 1 }
        = n 0
        ~ < n nt {
            ( __lk_g8_mn o G8_HX 0 n bn )
            = m 0
            ~ < m 2 { ( __lk_g8_mn o G8_HM m n bn ) = m + m 1 }
            = n + n 1
        }
    } {}
    ( string_push_str o `    SYNC();
}
` )
    // the stores: f[m][n][q] is row wm·32 + 16m + g (+8 for q ≥ 2),
    // position wn·BN/2 + 8n + 2·t4 (+1 for odd q)
    = m 0
    ~ < m 2 {
        = n 0
        ~ < n nt {
            : ~ i q 0
            ~ < q 4 {
                ( string_push_str o `{ long long rr = row0 + wm * 32 + ` ) ( string_push_int o + * m 16 ? >= q 2 8 0 )
                ( string_push_str o ` + g; long long pp = pos0 + wn * ` ) ( string_push_int o / bn 2 ) ( string_push_str o ` + ` ) ( string_push_int o + * n 8 % q 2 )
                ( string_push_str o ` + 2 * t4; if (rr < rows && pp < batch) { ST(y, yoff + pp * rows + rr, f` )
                ( string_push_int o m ) ( string_push_char o 95 ) ( string_push_int o n ) ( string_push_char o 95 ) ( string_push_int o q )
                ( string_push_str o `); } }
` )
                = q + q 1
            }
            = n + n 1
        }
        = m + m 1
    }
    ^ o
}
