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
//  Types: Q4_K, Q5_K, Q6_K, IQ4_XS (its codebook picked per nibble from
//  two 64-bit constants), Q8_0 (the split row layout lk_q8_repack writes).
//  lk_g8_ok says which calls it takes.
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

// Is the int8 GEMM on? Off with NURLLAMA_G8=0, and with NURLLAMA_TC=0, which
// turns every tensor-core matmul off. (A model allocates its x buffers, and
// quantises x into them, only then.)
@ lk_g8_on → b {
    ( _lk_env )
    ( __lk_g8_env )
    ^ & >= g_lk_g8 1 >= g_lk_tc 1
}

// Can lk_gemm8 take this product? (xq: the quantised x's buffer, viewed as
// bytes — batch·cols of them must fit.)
// (int8 tensor-core MMAs: a device without them — before sm_80 — builds
// them from shuffles, slower than the matvecs it would replace)
@ lk_g8_ok GpuKit kit LkW w i woff i rows i cols i batch GkBuf xq → b {
    ? | | ! ( gk_tensor_cores kit ) ! ( lk_g8_on ) ! ( gk_buf_ok xq ) { ^ F } {}
    : i gt . w gt
    : b kq | | | == gt 12 == gt 13 == gt 14 == gt 23
    : b q8 == gt 8
    : b nl == gt 20
    ? | | kq q8 nl {} { ^ F }
    // (fewer rows than a tile — DeltaNet's 48-row alpha / beta — are one
    // row tile whose K the tail split shares among the SMs)
    ? | < batch g_lk_gemm_min < rows 16 { ^ F } {}
    ? > * batch cols * 4 ( gk_buf_len xq ) { ^ F } {}
    // (word loads: Q4_K / Q5_K / Q8_0 rows start 4-aligned; Q6_K's 210-byte
    // blocks are read as half-words)
    ? kq { ^ & == % cols 256 0 == % woff ? == gt 14 2 4 0 } {}
    // (IQ4_NL's 18-byte blocks of 32: half-words too)
    ? nl { ^ & == % cols 128 0 == % woff 2 0 } {}
    ^ & == % cols 128 0 == % woff 4 0
}

// x[xoff ..][0 .. n) quantised for lk_gemm8: XQ byte e (signed) — at
// lk_g8_pos(e): in each 32-byte group bytes 4w .. 4w + 3 and 16 + 4w ..
// lie together at 8w, as an IMMA's B fragment takes them — XD[e / 32] the
// group's scale, XS[e / 32] = scale · Σ its bytes.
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
if (e < n) { ST(XQ, ((e >> 5) << 5) | (e & 3) | (((e >> 2) & 3) << 3) | (((e >> 4) & 1) << 2), (unsigned int)(q & 255)); }
if (e < n && (e & 31) == 0) { ST(XD, e >> 5, d); ST(XS, e >> 5, d * (float)sq); }` / + n 127 128 128 plan )
}

// y[yoff + pos·rows + row] = the product, for rows × batch (lk_g8_ok
// first). `fresh`: quantise x now (else XQ / XD / XS already hold it).
//
// Waves: on a device of `nsm` SMs (one block each — the kernel's
// registers allow no more), T tiles run in whole waves, and the last T mod
// nsm tiles would leave most of the device idle for a whole tile's time (a
// 5120-row product on 512 positions is 160 tiles: 1.25 waves, run as 2).
// So those tail tiles are split along K, S = nsm / (T mod nsm) ways — a
// block a split, parts into sk (one tile each, nsm of them at most) — and
// lk_g8_fixup sums each tile's S parts in order into y: the result does
// not depend on timing. (A persistent grid looping over tiles was 10–20 %
// slower a tile: the loop cost the main loop its registers.)
@ lk_gemm8 GpuKit kit LkW w i woff GkBuf x i xoff GkBuf y i yoff i rows i cols i batch GkBuf xq GkBuf xd GkBuf xs b fresh GkBuf sk i nsm b acc inout ( Vec GkLaunch ) plan → b {
    : GkBuf no ( gk_buf_none GK_F32 )
    ^ ( __lk_gemm8 kit w woff x xoff y yoff rows cols batch xq xd xs fresh sk nsm acc no no no no plan )
}

// SwiGLU fused into the up projection: o = silu(g)·(W·x), never written
// as floats — quantised as it is made into oq / od / os, the int8 GEMM's
// x for the down projection (lk_silumul_x8's numbers exactly: g is the
// gate projection's output, position-major as y; rows a multiple of 32).
// A tile's warp holds a 32-row group of a position in eight lanes, four
// values each: three shuffles find its scale. Tail tiles' parts are
// summed, gated and quantised by the fixup.
@ lk_gemm8_glu GpuKit kit LkW w i woff GkBuf x i xoff GkBuf g i rows i cols i batch GkBuf xq GkBuf xd GkBuf xs b fresh GkBuf sk i nsm GkBuf oq GkBuf od GkBuf os inout ( Vec GkLaunch ) plan → b {
    ^ ( __lk_gemm8 kit w woff x xoff g 0 rows cols batch xq xd xs fresh sk nsm F g oq od os plan )
}

// What __lk_g8_body builds its source from: all of its arguments.
@ __lk_g8_tag i gt i bn b tail b acc b glu → String {
    : ~ String o ( string_with_cap 24 )
    ( string_push_int o gt ) ( string_push_char o 46 ) ( string_push_int o bn )
    ( string_push_str o ? tail `.t` `.n` ) ( string_push_str o ? acc `a` `-` ) ( string_push_str o ? glu `g` `-` )
    ^ o
}

@ __lk_gemm8 GpuKit kit LkW w i woff GkBuf x i xoff GkBuf y i yoff i rows i cols i batch GkBuf xq GkBuf xd GkBuf xs b fresh GkBuf sk i nsm b acc GkBuf g GkBuf oq GkBuf od GkBuf os inout ( Vec GkLaunch ) plan → b {
    : b glu ( gk_buf_ok oq )
    ? fresh { ? ( lk_quant_g8 kit x xoff * batch cols xq xd xs plan ) {} { ^ F } } {}
    : i gt . w gt
    : i bn ? > batch 64 128 64
    : i ntile * / + rows 127 128 / + batch - bn 1 bn
    : i nki / cols 128
    : ~ i tr 0
    : ~ i sp 1
    ? > nsm 0 {
        = tr % ntile nsm
        ? > tr 0 { = sp / nsm tr } {}
        ? > sp nki { = sp nki } {}
        ? | < sp 2 > * * * tr sp 128 bn ( gk_buf_len sk ) { = tr 0 = sp 1 } {}
    } {}
    : i ndp - ntile tr
    : String nm ( string_from ? == gt 12 `nl_g8_q4_k_` ? == gt 13 `nl_g8_q5_k_` ? == gt 14 `nl_g8_q6_k_` ? == gt 23 `nl_g8_iq4_xs_` ? == gt 20 `nl_g8_iq4_nl_` `nl_g8_q8_0_` )
    ( string_push_int nm bn )
    ? acc { ( string_push_str nm `a` ) } {}
    ? glu { ( string_push_str nm `g` ) } {}
    ? > ndp 0 {
        : ~ GkCall c ( gk_call_new )
        ( __lk_g8_bind c w xq xd xs y woff yoff rows cols batch glu )
        ? glu {
            ( gk_call_dev_in c `G` g )
            ( gk_call_bytes c `OQ` ( gk_bbuf_of oq 0 * 4 ( gk_buf_len oq ) ) ) ( gk_call_dev c `OD` od ) ( gk_call_dev c `OS` os )
        } {}
        ? ( _lk_rec_tag kit c ( string_data nm ) ( string_data ( __lk_g8_tag gt bn F acc glu ) ) \ → String { ^ ( __lk_g8_body gt bn F acc glu ) } ndp 256 plan ) {} { ^ F }
    } {}
    ? == tr 0 { ^ T } {}
    : ~ GkCall c2 ( gk_call_new )
    ( __lk_g8_bind c2 w xq xd xs y woff yoff rows cols batch glu )
    ( gk_call_dev c2 `P` sk ) ( gk_call_i64 c2 `T0` ndp ) ( gk_call_i64 c2 `S` sp )
    ( string_push_str nm `_t` )
    ? ( _lk_rec_tag kit c2 ( string_data nm ) ( string_data ( __lk_g8_tag gt bn T F F ) ) \ → String { ^ ( __lk_g8_body gt bn T F F ) } * tr sp 256 plan ) {} { ^ F }
    ? glu { ^ ( __lk_g8_fixup_glu kit sk g rows batch bn ndp tr sp oq od os plan ) } {}
    ^ ( lk_g8_fixup kit sk y yoff rows batch bn ndp tr sp acc plan )
}

// (`yin`: y is not written — lk_gemm8_glu, whose y is the G it reads)
@ __lk_g8_bind inout GkCall c LkW w GkBuf xq GkBuf xd GkBuf xs GkBuf y i woff i yoff i rows i cols i batch b yin → v {
    ( gk_call_bytes_in c `W` . w q )
    ( gk_call_bytes_in c `XQ` ( gk_bbuf_of xq 0 * 4 ( gk_buf_len xq ) ) ) ( gk_call_dev_in c `XD` xd ) ( gk_call_dev_in c `XS` xs )
    ? yin { ( gk_call_dev_in c `y` y ) } { ( gk_call_dev c `y` y ) }
    ( gk_call_i64 c `woff` woff ) ( gk_call_i64 c `yoff` yoff )
    ( gk_call_i64 c `rows` rows ) ( gk_call_i64 c `cols` cols ) ( gk_call_i64 c `batch` batch )
}

// The fixup's body (y ← the parts' sum; lk_g8_fixup's `acc`: y + it).
: s G8_FIX `long long nbm = (rows + 127) / 128;
long long te = 128 * BN;
long long jt = gid / te;
long long l = gid % te;
long long tl = T0 + jt;
long long rr = (tl % nbm) * 128 + l % 128;
long long pp = (tl / nbm) * BN + l / 128;
if (jt < NT && rr < rows && pp < batch) {
    float s = 0.0f;
    for (long long q = 0; q < S; q++) { s += LD(P, (jt * S + q) * te + l); }
    ST(y, yoff + pp * rows + rr, s);
}`

// The tail tiles' parts summed into y: tile T0 + jt is parts jt·S ..
// jt·S + S − 1 of sk (position-major, as y), added in that order.
@ lk_g8_fixup GpuKit kit GkBuf sk GkBuf y i yoff i rows i batch i bn i t0 i tr i sp b acc inout ( Vec GkLaunch ) plan → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `P` sk ) ( gk_call_dev c `y` y )
    ( gk_call_i64 c `yoff` yoff ) ( gk_call_i64 c `rows` rows ) ( gk_call_i64 c `batch` batch )
    ( gk_call_i64 c `T0` t0 ) ( gk_call_i64 c `S` sp ) ( gk_call_i64 c `BN` bn ) ( gk_call_i64 c `NT` tr )
    ^ ( _lk_rec_tag kit c ? acc `nl_g8_fixupa` `nl_g8_fixup` ? acc `a` `n` \ → String {
        : String fb ( string_from G8_FIX )
        ^ ? acc ( string_replace fb `ST(y, yoff + pp * rows + rr, s)` `ST(y, yoff + pp * rows + rr, LD(y, yoff + pp * rows + rr) + s)` ) fb
    } / + * * tr 128 bn 255 256 256 plan )
}

// The tail tiles' parts summed, gated by g and quantised (lk_gemm8_glu):
// 32 consecutive threads are a 32-row group of one position, as
// _lk_q8_tail wants them.
@ __lk_g8_fixup_glu GpuKit kit GkBuf sk GkBuf g i rows i batch i bn i t0 i tr i sp GkBuf oq GkBuf od GkBuf os inout ( Vec GkLaunch ) plan → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `P` sk ) ( gk_call_dev_in c `G` g )
    ( gk_call_bytes c `XQ` ( gk_bbuf_of oq 0 * 4 ( gk_buf_len oq ) ) ) ( gk_call_dev c `XD` od ) ( gk_call_dev c `XS` os )
    ( gk_call_i64 c `rows` rows ) ( gk_call_i64 c `batch` batch )
    ( gk_call_i64 c `T0` t0 ) ( gk_call_i64 c `S` sp ) ( gk_call_i64 c `BN` bn ) ( gk_call_i64 c `NT` tr )
    ^ ( _lk_rec_tag kit c `nl_g8_fixupg` `g` \ → String { ^ ( __lk_g8_fixg_body ) } / + * * tr 128 bn 255 256 256 plan )
}

@ __lk_g8_fixg_body → String {
    : ~ String o ( string_from `long long nbm = (rows + 127) / 128;
long long te = 128 * BN;
long long jt = gid / te;
long long l = gid % te;
long long tl = T0 + jt;
long long rr = (tl % nbm) * 128 + l % 128;
long long pp = (tl / nbm) * BN + l / 128;
bool ok = jt < NT && rr < rows && pp < batch;
float s = 0.0f;
if (ok) { for (long long q = 0; q < S; q++) { s += LD(P, (jt * S + q) * te + l); } }
float v0 = ok ? LD(G, pp * rows + rr) : 0.0f;
float v = ok ? (v0 / (1.0f + expf(-v0))) * s : 0.0f;
long long e = pp * rows + rr;
` )
    ( string_push_str o ( string_data ( _lk_q8_tail `v` `e` `ok` T ) ) )
    ^ o
}

// The GLU epilogue (lk_gemm8_glu): each f gated by G's value at its row and
// position (0 outside the product), then per position column the warp's
// 32 rows — f[0][n][c], f[0][n][c + 2], f[1][n][c], f[1][n][c + 2] in
// lanes g = 0..7 — quantised as _lk_q8_tail does: absmax over the group,
// d = amax / 127, round(v · 127 / amax), XS = d · Σq.
@ __lk_g8_glu_st i bn i nt → String {
    : ~ String o ( string_new )
    : ~ i m 0
    ~ < m 2 {
        : ~ i n 0
        ~ < n nt {
            : ~ i q 0
            ~ < q 4 {
                : ~ String fv ( string_from `f` )
                ( string_push_int fv m ) ( string_push_char fv 95 ) ( string_push_int fv n ) ( string_push_char fv 95 ) ( string_push_int fv q )
                // (G's values all read first, then used: a use right after
                // its read waited for it, and the reads ran one by one)
                ( string_push_str o `float h` ) ( string_append o fv ) ( string_push_str o ` = 0.0f; bool i` ) ( string_append o fv )
                ( string_push_str o ` = false; { long long rr = row0 + wm * 32 + ` ) ( string_push_int o + * m 16 ? >= q 2 8 0 )
                ( string_push_str o ` + g; long long pp = pos0 + wn * ` ) ( string_push_int o / bn 2 ) ( string_push_str o ` + ` ) ( string_push_int o + * n 8 % q 2 )
                ( string_push_str o ` + 2 * t4; i` ) ( string_append o fv ) ( string_push_str o ` = rr < rows && pp < batch; if (i` ) ( string_append o fv )
                ( string_push_str o `) { h` ) ( string_append o fv ) ( string_push_str o ` = LD(G, pp * rows + rr); } }
` )
                = q + q 1
            }
            = n + n 1
        }
        = m + m 1
    }
    // (a lane's four bytes' places in a 32-aligned group, lk_g8_pos's
    // order: the same in every group, so worked out once)
    ( string_push_str o `long long o0 = ` ) ( string_append o ( lk_g8_pos `g` ) ) ( string_push_str o `;
long long o1 = ` ) ( string_append o ( lk_g8_pos `8 + g` ) ) ( string_push_str o `;
long long o2 = ` ) ( string_append o ( lk_g8_pos `16 + g` ) ) ( string_push_str o `;
long long o3 = ` ) ( string_append o ( lk_g8_pos `24 + g` ) ) ( string_push_str o `;
` )
    = m 0
    ~ < m 2 {
        : ~ i n 0
        ~ < n nt {
            : ~ i q 0
            ~ < q 4 {
                : ~ String fv ( string_from `f` )
                ( string_push_int fv m ) ( string_push_char fv 95 ) ( string_push_int fv n ) ( string_push_char fv 95 ) ( string_push_int fv q )
                ( string_append o fv ) ( string_push_str o ` = i` ) ( string_append o fv ) ( string_push_str o ` ? (h` ) ( string_append o fv )
                ( string_push_str o ` / (1.0f + expf(-h` ) ( string_append o fv ) ( string_push_str o `))) * ` ) ( string_append o fv ) ( string_push_str o ` : 0.0f;
` )
                = q + q 1
            }
            = n + n 1
        }
        = m + m 1
    }
    : ~ i n 0
    ~ < n nt {
        : ~ i c 0
        ~ < c 2 {
            : ~ String fa ( string_from `f0_` ) ( string_push_int fa n ) ( string_push_char fa 95 ) ( string_push_int fa c )
            : ~ String fb ( string_from `f0_` ) ( string_push_int fb n ) ( string_push_char fb 95 ) ( string_push_int fb + c 2 )
            : ~ String fc ( string_from `f1_` ) ( string_push_int fc n ) ( string_push_char fc 95 ) ( string_push_int fc c )
            : ~ String fd ( string_from `f1_` ) ( string_push_int fd n ) ( string_push_char fd 95 ) ( string_push_int fd + c 2 )
            ( string_push_str o `{ float am = fmaxf(fmaxf(fabsf(` ) ( string_append o fa ) ( string_push_str o `), fabsf(` ) ( string_append o fb )
            ( string_push_str o `)), fmaxf(fabsf(` ) ( string_append o fc ) ( string_push_str o `), fabsf(` ) ( string_append o fd ) ( string_push_str o `)));
    am = fmaxf(am, SHFL_XOR(am, 4)); am = fmaxf(am, SHFL_XOR(am, 8)); am = fmaxf(am, SHFL_XOR(am, 16));
    float d8 = am * (1.0f / 127.0f);
    float id8 = am > 0.0f ? 127.0f / am : 0.0f;
    int q0 = (int)roundf(` ) ( string_append o fa ) ( string_push_str o ` * id8); int q1 = (int)roundf(` ) ( string_append o fb )
            ( string_push_str o ` * id8); int q2 = (int)roundf(` ) ( string_append o fc ) ( string_push_str o ` * id8); int q3 = (int)roundf(` ) ( string_append o fd )
            ( string_push_str o ` * id8);
    int sq = q0 + q1 + q2 + q3;
    sq += SHFL_XOR(sq, 4); sq += SHFL_XOR(sq, 8); sq += SHFL_XOR(sq, 16);
    long long pp = pos0 + wn * ` ) ( string_push_int o / bn 2 ) ( string_push_str o ` + ` ) ( string_push_int o + * n 8 c )
            ( string_push_str o ` + 2 * t4;
    long long rb = row0 + wm * 32;
    if (pp < batch && rb < rows) {
        long long e0 = pp * rows + rb;
        ST(OQ, e0 + o0, (unsigned int)(q0 & 255));
        ST(OQ, e0 + o1, (unsigned int)(q1 & 255));
        ST(OQ, e0 + o2, (unsigned int)(q2 & 255));
        ST(OQ, e0 + o3, (unsigned int)(q3 & 255));
        if (g == 0) { ST(OD, e0 >> 5, d8); ST(OS, e0 >> 5, d8 * (float)sq); }
    }
}
` )
            = c + c 1
        }
        = n + n 1
    }
    ^ o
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

// IQ4_XS: item (pair, sub-block, word t) — qs word t of the sub-block
// (bytes 4t .. 4t + 3: low nibbles elements 4t.., high ones 16 + 4t..)
: s G8_WD4 `unsigned int wr%U = 0u; unsigned int wr8%U = 0u;
{
    int it = (int)tid + %O;
    int pr = it >> 4;
    int r = (pr >> 3) * 16 + (pr & 7);
    long long gr = row0 + r < rows ? row0 + r : rows - 1;
    long long gr8 = row0 + r + 8 < rows ? row0 + r + 8 : rows - 1;
    wr%U = (unsigned int)(woff + gr * rowb) + 8u + 16u * (unsigned int)((it >> 2) & 3) + 4u * (unsigned int)(it & 3);
    wr8%U = (unsigned int)(woff + gr8 * rowb) + 8u + 16u * (unsigned int)((it >> 2) & 3) + 4u * (unsigned int)(it & 3);
}
unsigned int pqa%U = 0u; unsigned int pqb%U = 0u;
`

@ __lk_g8_wd inout String o i u i gt → v {
    ? == gt 23 { ( __lk_g8_unit o G8_WD4 u 0 ) ^ } {}
    ? == gt 20 {
        : ~ String t ( string_replace ( string_from G8_WD4 ) `+ 8u + 16u * (unsigned int)((it >> 2) & 3)` `+ 2u + 18u * (unsigned int)((it >> 2) & 3)` )
        ( string_push_str t `unsigned int pqa%Uh = 0u; unsigned int pqb%Uh = 0u;
` )
        ( __lk_g8_unit o ( string_data t ) u 0 )
        ^
    } {}
    : b q8 == gt 8
    : ~ String t ( string_from G8_WD )
    = t ( string_replace t `%S` ? q8 `5` `4` )
    = t ( string_replace t `%Q` ? q8 `3` `1` )
    = t ( string_replace t `%A` ? q8 `2u * nb8 + 32u * (unsigned int)wcq%U` `0u` )
    ? == gt 14 { ( string_push_str t `unsigned int pqa%Uh = 0u; unsigned int pqb%Uh = 0u; unsigned int pha%Uh = 0u; unsigned int phb%Uh = 0u;
` ) } {}
    ( __lk_g8_unit o ( string_data t ) u 0 )
}

// A unit's global loads (into its prefetch registers) for the tile at kq.
// The loaded words stay raw: whatever combines or shifts them is done
// where the next tile is stored (__lk_g8_ws), not here. Done here, it
// waits on the load in the middle of the MMA phase, with only two warps a
// scheduler to cover it: Q6_K's half-word joins cost its GEMM ~11%.
@ __lk_g8_wg inout String o i u i gt → v {
    ? == gt 23 {
        ( __lk_g8_unit o `    pqa%U = LD32(W, wr%U + kb + 64u * hh);
    pqb%U = LD32(W, wr8%U + kb + 64u * hh);
` u 0 )
        ^
    } {}
    ? == gt 20 {
        ( __lk_g8_unit o `    pqa%U = LD16(W, wr%U + kb + 72u * hh); pqa%Uh = LD16(W, wr%U + kb + 72u * hh + 2u);
    pqb%U = LD16(W, wr8%U + kb + 72u * hh); pqb%Uh = LD16(W, wr8%U + kb + 72u * hh + 2u);
` u 0 )
        ^
    } {}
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
    pqa%U = LD16(W, wr%U + qo); pqa%Uh = LD16(W, wr%U + qo + 2u);
    pqb%U = LD16(W, wr8%U + qo); pqb%Uh = LD16(W, wr8%U + qo + 2u);
    pha%U = LD16(W, wr%U + ho); pha%Uh = LD16(W, wr%U + ho + 2u);
    phb%U = LD16(W, wr8%U + ho); phb%Uh = LD16(W, wr8%U + ho + 2u);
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
    pha%U = LD32(W, wr%U + kb + 16u);
    phb%U = LD32(W, wr8%U + kb + 16u);
    }
` `    {
    unsigned int c = 2u * hh + (unsigned int)wcq%U;
    pqa%U = LD32(W, wr%U + kb + 16u + 32u * c);
    pqb%U = LD32(W, wr8%U + kb + 16u + 32u * c);
    }
` u 0 )
}

// A unit's shared stores: its words as signed bytes, rows r | r + 8.
// (Q4_K / Q5_K / IQ4_XS: the half-warp whose items' second sub-block
// lands 16 longs on stores its two longs the other way round — the first
// store of the warp then fills all 32 banks once.)
// IQ4_XS's codebook (kernels.nu's __lk_iq4 table) for the eight nibbles
// of word `v`: `lo` the low nibbles' four int8s, `hi` the high ones'. Byte
// selection does it (llama.cpp's get_int_from_table_16): PERM picks by a
// nibble's low 3 bits from each half of the table, again by its top bit
// between the two, and twice more to part even nibbles from odd.
@ __lk_g8_iq4p s v s lo s hi → String {
    : ~ String o ( string_from `    { unsigned int v = ` )
    ( string_push_str o v )
    ( string_push_str o `;
    unsigned int m0 = PERM(PERM(0xBFAD9881u, 0xF6EADDCFu, v), PERM(0x26190D01u, 0x71594535u, v), 0x3210u | ((v & 0x8888u) >> 1));
    unsigned int m1 = PERM(PERM(0xBFAD9881u, 0xF6EADDCFu, v >> 16), PERM(0x26190D01u, 0x71594535u, v >> 16), 0x3210u | (((v >> 16) & 0x8888u) >> 1));
    ` )
    ( string_push_str o lo ) ( string_push_str o ` = PERM(m0, m1, 0x6420u); ` )
    ( string_push_str o hi ) ( string_push_str o ` = PERM(m0, m1, 0x7531u); }
` )
    ^ o
}

@ __lk_g8_ws inout String o i u i gt → v {
    ? | == gt 23 == gt 20 {
        : b nl == gt 20
        : ~ String t ( string_from `    {
    int it = (int)tid + %O;
    int o = (it >> 4) * 36 + 8 * ((it >> 2) & 3) + (it & 3);
    int sw = (it >> 3) & 1;
    unsigned int al = 0u; unsigned int ah = 0u; unsigned int bl = 0u; unsigned int bh = 0u;
` )
        ( string_append t ( __lk_g8_iq4p ? nl `(pqa%U | (pqa%Uh << 16))` `pqa%U` `al` `ah` ) ) ( string_append t ( __lk_g8_iq4p ? nl `(pqb%U | (pqb%Uh << 16))` `pqb%U` `bl` `bh` ) )
        ( string_push_str t `    long long lo = (long long)al | ((long long)bl << 32);
    long long hi = (long long)ah | ((long long)bh << 32);
    ST(wq, o + 4 * sw, sw == 0 ? lo : hi);
    ST(wq, o + 4 - 4 * sw, sw == 0 ? hi : lo);
    }
` )
        ( __lk_g8_unit o ( string_data t ) u 0 )
        ^
    } {}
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
    unsigned int qa = pqa%U | (pqa%Uh << 16);
    unsigned int qb = pqb%U | (pqb%Uh << 16);
    unsigned int ha = (pha%U | (pha%Uh << 16)) >> (2 * wcq%U);
    unsigned int hb = (phb%U | (phb%Uh << 16)) >> (2 * wcq%U);
    unsigned int la = ((qa & 252645135u) | ((ha & 50529027u) << 4)) ^ 538976288u;
    unsigned int lb = ((qb & 252645135u) | ((hb & 50529027u) << 4)) ^ 538976288u;
    unsigned int ua = (((qa >> 4) & 252645135u) | (((ha >> 4) & 50529027u) << 4)) ^ 538976288u;
    unsigned int ub = (((qb >> 4) & 252645135u) | (((hb >> 4) & 50529027u) << 4)) ^ 538976288u;
    ST(wq, o, (long long)(la | (la & 538976288u) * 6u) | ((long long)(lb | (lb & 538976288u) * 6u) << 32));
    ST(wq, o + 16, (long long)(ua | (ua & 538976288u) * 6u) | ((long long)(ub | (ub & 538976288u) * 6u) << 32));
    }
` u 0 )
        ^
    } {}
    : b five == gt 13
    ( __lk_g8_unit o ? five `    {
    int it = (int)tid + %O;
    int sw = (it >> 3) & 1;
    int o = (it >> 4) * 36 + 16 * sw + (it & 7);
    unsigned int c = 2u * (unsigned int)((kk >> 7) & 1) + (unsigned int)wcq%U;
    unsigned int ha = pha%U >> (2u * c);
    unsigned int hb = phb%U >> (2u * c);
    long long lo = (long long)((pqa%U & 252645135u) | ((ha & 16843009u) << 4)) | ((long long)((pqb%U & 252645135u) | ((hb & 16843009u) << 4)) << 32);
    long long hi = (long long)(((pqa%U >> 4) & 252645135u) | (((ha >> 1) & 16843009u) << 4)) | ((long long)(((pqb%U >> 4) & 252645135u) | (((hb >> 1) & 16843009u) << 4)) << 32);
    ST(wq, o + 8 * sw, sw == 0 ? lo : hi);
    ST(wq, o + 8 - 8 * sw, sw == 0 ? hi : lo);
    }
` `    {
    int it = (int)tid + %O;
    int sw = (it >> 3) & 1;
    int o = (it >> 4) * 36 + 16 * sw + (it & 7);
    long long lo = (long long)(pqa%U & 252645135u) | ((long long)(pqb%U & 252645135u) << 32);
    long long hi = (long long)((pqa%U >> 4) & 252645135u) | ((long long)((pqb%U >> 4) & 252645135u) << 32);
    ST(wq, o + 8 * sw, sw == 0 ? lo : hi);
    ST(wq, o + 8 - 8 * sw, sw == 0 ? hi : lo);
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
    // (IQ4_NL: blocks 2t and 2t + 1 of the tile's four, an f16 d each)
    ? == gt 20 {
        ( string_push_str o `    pdm = LD16(W, sr + kb + 72u * hh + 36u * (unsigned int)(tid & 1));
    ps0 = LD16(W, sr + kb + 72u * hh + 36u * (unsigned int)(tid & 1) + 18u);
` )
        ^
    } {}
    ? == gt 23 {
        ( string_push_str o `    pdm = LD32(W, sr + kb);
    ps0 = LD32(W, sr + kb + 4u);
` )
        ^
    } {}
    ? == gt 8 {
        ( string_push_str o `    pd80 = LD16(W, sr0 + (kq >> 4));
    pd81 = LD16(W, sr1 + (kq >> 4));
` )
        ^
    } {}
    ? == gt 14 {
        ( string_push_str o `    ps0 = LD16(W, sr + kb + 192u + 8u * hh + 4u * (unsigned int)(tid & 1));
    ps1 = LD16(W, sr + kb + 194u + 8u * hh + 4u * (unsigned int)(tid & 1));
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
    ? == gt 20 {
        ( string_push_str o `    {
    int r = (int)tid >> 1;
    int t = (int)tid & 1;
    ST(wsc, r * 4 + 2 * t, F16(pdm));
    ST(wsc, r * 4 + 2 * t + 1, F16(ps0));
    }
` )
        ^
    } {}
    ? == gt 23 {
        ( string_push_str o `    {
    int r = (int)tid >> 1;
    int t = (int)tid & 1;
    float d = F16(pdm & 65535u);
    unsigned int sh = pdm >> 16;
    int ib0 = hh4 + 2 * t;
    int ib1 = ib0 + 1;
    int ls0 = (int)((ps0 >> (8 * (ib0 >> 1) + 4 * (ib0 & 1))) & 15u) | (int)(((sh >> (2 * ib0)) & 3u) << 4);
    int ls1 = (int)((ps0 >> (8 * (ib1 >> 1) + 4 * (ib1 & 1))) & 15u) | (int)(((sh >> (2 * ib1)) & 3u) << 4);
    ST(wsc, r * 4 + 2 * t, d * (float)(ls0 - 32));
    ST(wsc, r * 4 + 2 * t + 1, d * (float)(ls1 - 32));
    }
` )
        ^
    } {}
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
    unsigned int s0 = ps0 | (ps1 << 16);
    ST(wsc, r * 8 + 4 * t, d * (float)(signed char)(s0 & 255u));
    ST(wsc, r * 8 + 4 * t + 1, d * (float)(signed char)((s0 >> 8) & 255u));
    ST(wsc, r * 8 + 4 * t + 2, d * (float)(signed char)((s0 >> 16) & 255u));
    ST(wsc, r * 8 + 4 * t + 3, d * (float)(signed char)(s0 >> 24));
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

// x's units: 8 items (position, 16-byte chunk) a position — x lies in
// each 32-byte group as the B fragments take it (lk_quant_g8: bytes 4w ..
// 4w + 3 and 16 + 4w .. at 8w), so a tile row is a plain copy, one LDQ an
// item — then the scales of (position, sub-block pair). (A position past
// the batch reads position 0: only its own, unstored, outputs see it. The
// two halves of an item are stored in the order its parity with the
// position's says: rows 20 longs apart then fill disjoint banks.)
: s G8_XD `unsigned int xb%U = 0u;
{
    int it = (int)tid + %O;
    long long gp = pos0 + (it >> 3);
    xb%U = (unsigned int)((gp < batch ? gp : 0) * cols) + 16u * (unsigned int)(it & 7);
}
unsigned int pxa%U = 0u; unsigned int pxb%U = 0u; unsigned int pxc%U = 0u; unsigned int pxd%U = 0u;
`
: s G8_XG `    LDQ(XQ, xb%U + kq, pxa%U, pxb%U, pxc%U, pxd%U);
`
: s G8_XS `    {
    int it = (int)tid + %O;
    int xo = (it >> 3) * 20 + 2 * (it & 7);
    int xs = ((it >> 3) + it) & 1;
    long long xl = (long long)pxa%U | ((long long)pxb%U << 32);
    long long xh = (long long)pxc%U | ((long long)pxd%U << 32);
    ST(xq, xo + xs, xs == 0 ? xl : xh);
    ST(xq, xo + 1 - xs, xs == 0 ? xh : xl);
    }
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
    ( string_push_str o ? | == gt 12 == gt 20 `144u` ? == gt 13 `176u` ? == gt 14 `210u` ? == gt 23 `136u` `0u` )
    ( string_push_str o `;
    unsigned int hh = (kq >> 7) & 1u;
` )
    : i nwu ? == gt 8 8 4
    : ~ i u 0
    ~ < u nwu { ( __lk_g8_wg o u gt ) = u + u 1 }
    ( __lk_g8_sg o gt )
    = u 0
    ~ < u / bn 32 { ( __lk_g8_unit o G8_XG u bn ) = u + u 1 }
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
        f%M_%N_0 += ((float)c0 * wa%M + (float)e0 * wc%M) * d0;
        f%M_%N_1 += ((float)c1 * wa%M + (float)e1 * wc%M) * d1;
        f%M_%N_2 += ((float)c2 * wb%M + (float)e2 * we%M) * d0;
        f%M_%N_3 += ((float)c3 * wb%M + (float)e3 * we%M) * d1;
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

@ __lk_g8_body i gt i bn b tail b acc b glu → String {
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
    // (tail: block bid is split sp of tail tile jt — the k steps
    // [sp·nki/S, (sp+1)·nki/S) of tile T0 + jt; else the whole of tile bid)
    ( string_push_str o `long long nbm = (rows + 127) / 128;
long long nki = cols / 128;
` )
    ? tail {
        ( string_push_str o `long long jt = bid / S;
long long sp = bid % S;
long long tl = T0 + jt;
long long k0 = (sp * nki) / S;
long long k1 = ((sp + 1) * nki) / S;
` )
    } {
        ( string_push_str o `long long tl = bid;
long long k0 = 0;
long long k1 = nki;
` )
    }
    ( string_push_str o `long long bm = tl % nbm;
long long bn = tl / nbm;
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
    } ? == gt 20 {
        ( string_push_str o `unsigned int rowb = (unsigned int)(cols / 32) * 18u;
` )
    } {
        ( string_push_str o `unsigned int rowb = (unsigned int)(cols / 256) * ` )
        ( string_push_str o ? == gt 12 `144u;
` ? == gt 13 `176u;
` ? == gt 23 `136u;
` `210u;
` )
    }
    : i nwu ? == gt 8 8 4
    : ~ i u 0
    ~ < u nwu { ( __lk_g8_wd o u gt ) = u + u 1 }
    ( __lk_g8_sd o gt )
    = u 0
    ~ < u / bn 32 { ( __lk_g8_unit o G8_XD u bn ) = u + u 1 }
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
    ( __lk_g8_load o gt bn `k0 * 128` mins )
    ( string_push_str o `for (long long kk = k0 * 128; kk < k1 * 128; kk += 128) {
{
    int hh4 = (int)((kk >> 5) & 4);
` )
    = u 0
    ~ < u nwu { ( __lk_g8_ws o u gt ) = u + u 1 }
    ( __lk_g8_ss o gt )
    = u 0
    ~ < u / bn 32 { ( __lk_g8_unit o G8_XS u bn ) = u + u 1 }
    ( __lk_g8_unit o G8_DS 0 bn )
    ? mins { ( __lk_g8_unit o G8_MS 0 bn ) } {}
    ( string_push_str o `    }
}
    SYNC();
    if (kk + 128 < k1 * 128) {
` )
    ( __lk_g8_load o gt bn `kk + 128` mins )
    ( string_push_str o `    }
    UNROLL for (int sl = 0; sl < 4; sl++) {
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
    ? glu { ( string_append o ( __lk_g8_glu_st bn nt ) ) ^ o } {}
    // the stores: f[m][n][q] is row wm·32 + 16m + g (+8 for q ≥ 2),
    // position wn·BN/2 + 8n + 2·t4 (+1 for odd q) — into y, or for a tail
    // split into its part of P (lk_g8_fixup sums them). (`acc`: y's old
    // values are all read into f first, then stored: a read after a store
    // to the same y waits for it, which serialised the 64 reads)
    ? acc {
        = m 0
        ~ < m 2 {
            = n 0
            ~ < n nt {
                : ~ i q 0
                ~ < q 4 {
                    ( string_push_str o `{ long long lr = wm * 32 + ` ) ( string_push_int o + * m 16 ? >= q 2 8 0 )
                    ( string_push_str o ` + g; long long lp = wn * ` ) ( string_push_int o / bn 2 ) ( string_push_str o ` + ` ) ( string_push_int o + * n 8 % q 2 )
                    ( string_push_str o ` + 2 * t4; long long rr = row0 + lr; long long pp = pos0 + lp; if (rr < rows && pp < batch) { f` )
                    ( string_push_int o m ) ( string_push_char o 95 ) ( string_push_int o n ) ( string_push_char o 95 ) ( string_push_int o q )
                    ( string_push_str o ` += LD(y, yoff + pp * rows + rr); } }
` )
                    = q + q 1
                }
                = n + n 1
            }
            = m + m 1
        }
    } {}
    = m 0
    ~ < m 2 {
        = n 0
        ~ < n nt {
            : ~ i q 0
            ~ < q 4 {
                : String fv ( string_from `f` )
                ( string_push_int fv m ) ( string_push_char fv 95 ) ( string_push_int fv n ) ( string_push_char fv 95 ) ( string_push_int fv q )
                ( string_push_str o `{ long long lr = wm * 32 + ` ) ( string_push_int o + * m 16 ? >= q 2 8 0 )
                ( string_push_str o ` + g; long long lp = wn * ` ) ( string_push_int o / bn 2 ) ( string_push_str o ` + ` ) ( string_push_int o + * n 8 % q 2 )
                ? tail {
                    ( string_push_str o ` + 2 * t4; ST(P, bid * ` ) ( string_push_int o * 128 bn ) ( string_push_str o ` + lp * 128 + lr, ` )
                    ( string_append o fv ) ( string_push_str o `); }
` )
                } {
                    ( string_push_str o ` + 2 * t4; long long rr = row0 + lr; long long pp = pos0 + lp; if (rr < rows && pp < batch) { ST(y, yoff + pp * rows + rr, ` )
                    ( string_append o fv ) ( string_push_str o `); } }
` )
                }
                = q + q 1
            }
            = n + n 1
        }
        = m + m 1
    }
    ^ o
}
