// Copyright (c) 2026 The NURL Project Developers
// SPDX-License-Identifier: MIT OR Apache-2.0
// ============================================================
//  fattn_tc.nu — prefill attention on the tensor cores (flash attention)
//
//  A block takes one kv head and 16 positions; its g warps are the g query
//  heads sharing that kv head (GQA; of more than 8, 8 a block), each warp 16
//  rows (positions) of its head. Q stays in registers as f16 MMA fragments (a
//  256-wide head: 16 k-steps), the output in hd / 2 f32 accumulators a lane. The keys go by in
//  tiles of 32: each tile's K is dequantised (q4) or copied (f16) into
//  shared memory as f16 pairs laid out for the B fragment, V transposed
//  the same way; S = Q·Kᵀ is hd / 4 MMA16816s a warp, masked (causal, window),
//  folded into a running max and sum (online softmax, the row's four lanes
//  joined by two shuffles), and P — the S accumulators repacked as f16, the
//  m16n8 output layout being the m16n8k16 A layout two n-tiles at a time —
//  times V is hd / 4 more. lk_fattn's warp-per-position form spent a 27B
//  model's 8192-token prompt 913 ms here (14 TFLOPS of scalar f32).
//
//  Numerics: Q, K, V and P in f16 (K and V are q4 / f16 in the cache
//  already), every product summed in f32.
//
//  The text is put together for a head width (_fa_tc_body), from pieces
//  with places for numbers in them (#0 … #6).
// ============================================================
$ `kernels.nu`

// The block: which kv head, rows and query heads; #0 / #1 words of shared memory, #2 the head width
: s FT_HEAD `SHARED_L(kk, #0);
SHARED_L(vt, #1);
int warp = (int)(tid >> 5);
int lane = (int)(tid & 31);
int g = lane >> 2;
int t4 = lane & 3;
long long ng = nkv;
long long gq = nh / nkv;
long long nqt = (batch + 15) / 16;
long long kh = bid / nqt;
long long qt = bid % nqt;
long long j = warp;
long long kvdim = nkv * #2;
long long ngr = kvdim / 32;
long long pa = qt * 16 + g;
long long pb = pa + 8;
bool la = pa < batch;
bool lb = pb < batch;
long long qa = ((la ? pa : 0) * nh + kh * gq + j) * #2;
long long qb = ((lb ? pb : 0) * nh + kh * gq + j) * #2;
float qs = (float)qscale;
`

// K-step #0 of Q
: s FT_Q `unsigned int q#0_0 = la ? HPACK2(LD(q, qa + #1 + 2 * t4) * qs, LD(q, qa + #2 + 2 * t4) * qs) : 0u;
unsigned int q#0_1 = lb ? HPACK2(LD(q, qb + #1 + 2 * t4) * qs, LD(q, qb + #2 + 2 * t4) * qs) : 0u;
unsigned int q#0_2 = la ? HPACK2(LD(q, qa + #3 + 2 * t4) * qs, LD(q, qa + #4 + 2 * t4) * qs) : 0u;
unsigned int q#0_3 = lb ? HPACK2(LD(q, qb + #3 + 2 * t4) * qs, LD(q, qb + #4 + 2 * t4) * qs) : 0u;
`

// The sums of 8 output dims
: s FT_O `float o#0_0 = 0.0f; float o#0_1 = 0.0f; float o#0_2 = 0.0f; float o#0_3 = 0.0f;
`

// The keys the rows see, and the walk over them
: s FT_KEYS `float ma = -1e30f; float mb = -1e30f; float sa = 0.0f; float sb = 0.0f;
// the rows' visible keys: [lo, hi) — position p sees npos0 + p (causal:
// npos0 counts the row's own key), or all npos0 (not); a window keeps the
// last window of them (HF: key > query - window)
long long pl = qt * 16 + 15 < batch ? qt * 16 + 15 : batch - 1;
long long hiend = causal != 0 ? npos0 + pl : npos0;
long long nha = causal != 0 ? npos0 + pa : npos0;
long long nhb = causal != 0 ? npos0 + pb : npos0;
long long loa = (window > 0 && nha - window > 0) ? nha - window : 0;
long long lob = (window > 0 && nhb - window > 0) ? nhb - window : 0;
long long qt0 = qt * 16;
long long nh0 = causal != 0 ? npos0 + qt0 : npos0;
long long kstart = (window > 0 && nh0 - window > 0) ? nh0 - window : 0;
kstart = (kstart / 32) * 32;
for (long long kt = kstart; kt < hiend; kt += 32) {
    SYNC();
`

// A tile's K: from f16 rows …
: s FT_K16 `    for (long long task = tid; task < #0; task += bdim) {
        long long key = task >> #1;
        long long gl = task & #2;
        long long t = kt + key;
        bool kv = t < hiend;
        long long eb = 2 * ((kv ? t : 0) * kvdim + kh * #3 + gl * 32);
`

// … and from q4 ones
: s FT_K4 `    for (long long task = tid; task < #0; task += bdim) {
        long long key = task >> #1;
        long long gl = task & #2;
        long long t = kt + key;
        bool kv = t < hiend;
        long long rb = (kv ? t : 0) * rowb;
        long long gi = kh * #3 + gl;
        float d = kv ? F16(LD16(K, rb + 2 * gi)) : 0.0f;
        long long nb = rb + 2 * ngr + 16 * gi;
        unsigned int w0 = LD32(K, nb);
        unsigned int w1 = LD32(K, nb + 4);
        unsigned int w2 = LD32(K, nb + 8);
        unsigned int w3 = LD32(K, nb + 12);
`

: s FT_K16_ST `        ST(kk, key * #0 + (2 * gl + #1) * 4 + #2, kv ? ((long long)LD32(K, eb + #3) | ((long long)LD32(K, eb + #4) << 32)) : 0LL);
`

: s FT_K4_ST `        ST(kk, key * #0 + (2 * gl + #1) * 4 + #2, (long long)HPACK2(d * (float)((int)((w#3 >> #5) & 15u) - 8), d * (float)((int)((w#3 >> #6) & 15u) - 8)) | ((long long)HPACK2(d * (float)((int)((w#4 >> #5) & 15u) - 8), d * (float)((int)((w#4 >> #6) & 15u) - 8)) << 32));
`

: s FT_TILE_END `    }
`

// Its V, transposed: from f16 rows …
: s FT_V16 `    for (long long task = tid; task < #0; task += bdim) {
        long long hf = task & 1;
        long long gl = (task >> 1) & #1;
        long long tt = (task >> #2) & 3;
        long long k2 = task >> #3;
        long long gi = kh * #4 + gl;
        long long t0 = kt + 16 * k2 + 2 * tt;
        bool v0 = t0 < hiend;
        long long e0 = 2 * ((v0 ? t0 : 0) * kvdim + kh * #5 + gl * 32 + 16 * hf);
        long long t1 = kt + 16 * k2 + 2 * tt + 1;
        bool v1 = t1 < hiend;
        long long e1 = 2 * ((v1 ? t1 : 0) * kvdim + kh * #5 + gl * 32 + 16 * hf);
        long long t2 = kt + 16 * k2 + 8 + 2 * tt;
        bool v2 = t2 < hiend;
        long long e2 = 2 * ((v2 ? t2 : 0) * kvdim + kh * #5 + gl * 32 + 16 * hf);
        long long t3 = kt + 16 * k2 + 9 + 2 * tt;
        bool v3 = t3 < hiend;
        long long e3 = 2 * ((v3 ? t3 : 0) * kvdim + kh * #5 + gl * 32 + 16 * hf);
`

// … and from q4 ones
: s FT_V4 `    for (long long task = tid; task < #0; task += bdim) {
        long long hf = task & 1;
        long long gl = (task >> 1) & #1;
        long long tt = (task >> #2) & 3;
        long long k2 = task >> #3;
        long long gi = kh * #4 + gl;
        long long t0 = kt + 16 * k2 + 2 * tt;
        bool v0 = t0 < hiend;
        long long r0 = (v0 ? t0 : 0) * rowb;
        float d0 = v0 ? F16(LD16(V, r0 + 2 * gi)) : 0.0f;
        unsigned int x0a = LD32(V, r0 + 2 * ngr + 16 * gi + 8 * hf);
        unsigned int x0b = LD32(V, r0 + 2 * ngr + 16 * gi + 8 * hf + 4);
        long long t1 = kt + 16 * k2 + 2 * tt + 1;
        bool v1 = t1 < hiend;
        long long r1 = (v1 ? t1 : 0) * rowb;
        float d1 = v1 ? F16(LD16(V, r1 + 2 * gi)) : 0.0f;
        unsigned int x1a = LD32(V, r1 + 2 * ngr + 16 * gi + 8 * hf);
        unsigned int x1b = LD32(V, r1 + 2 * ngr + 16 * gi + 8 * hf + 4);
        long long t2 = kt + 16 * k2 + 8 + 2 * tt;
        bool v2 = t2 < hiend;
        long long r2 = (v2 ? t2 : 0) * rowb;
        float d2 = v2 ? F16(LD16(V, r2 + 2 * gi)) : 0.0f;
        unsigned int x2a = LD32(V, r2 + 2 * ngr + 16 * gi + 8 * hf);
        unsigned int x2b = LD32(V, r2 + 2 * ngr + 16 * gi + 8 * hf + 4);
        long long t3 = kt + 16 * k2 + 9 + 2 * tt;
        bool v3 = t3 < hiend;
        long long r3 = (v3 ? t3 : 0) * rowb;
        float d3 = v3 ? F16(LD16(V, r3 + 2 * gi)) : 0.0f;
        unsigned int x3a = LD32(V, r3 + 2 * ngr + 16 * gi + 8 * hf);
        unsigned int x3b = LD32(V, r3 + 2 * ngr + 16 * gi + 8 * hf + 4);
`

: s FT_V16_ST `        ST(vt, (gl * 32 + 16 * hf + #0) * 12 + k2 * 4 + tt, (long long)HPACK2((v0 ? F16(LD16(V, e0 + #1)) : 0.0f), (v1 ? F16(LD16(V, e1 + #1)) : 0.0f)) | ((long long)HPACK2((v2 ? F16(LD16(V, e2 + #1)) : 0.0f), (v3 ? F16(LD16(V, e3 + #1)) : 0.0f)) << 32));
`

: s FT_V4_ST `        ST(vt, (gl * 32 + 16 * hf + #0) * 12 + k2 * 4 + tt, (long long)HPACK2((v0 ? d0 * (float)((int)((x0@ >> #1) & 15u) - 8) : 0.0f), (v1 ? d1 * (float)((int)((x1@ >> #1) & 15u) - 8) : 0.0f)) | ((long long)HPACK2((v2 ? d2 * (float)((int)((x2@ >> #1) & 15u) - 8) : 0.0f), (v3 ? d3 * (float)((int)((x3@ >> #1) & 15u) - 8) : 0.0f)) << 32));
`

// S = Q·Kᵀ
: s FT_SCORES `    SYNC();
    float s0_0 = 0.0f; float s0_1 = 0.0f; float s0_2 = 0.0f; float s0_3 = 0.0f;
    float s1_0 = 0.0f; float s1_1 = 0.0f; float s1_2 = 0.0f; float s1_3 = 0.0f;
    float s2_0 = 0.0f; float s2_1 = 0.0f; float s2_2 = 0.0f; float s2_3 = 0.0f;
    float s3_0 = 0.0f; float s3_1 = 0.0f; float s3_2 = 0.0f; float s3_3 = 0.0f;
`

: s FT_S `    { long long kb = LD(kk, (#0 + g) * #1 + #2 + t4); MMA16816(q#3_0, q#3_1, q#3_2, q#3_3, kb & 4294967295LL, kb >> 32, s#4_0, s#4_1, s#4_2, s#4_3); }
`

// Masked, and folded into the running max and sum
: s FT_SOFT `    { long long key = kt + 0 + 2 * t4 + 0; if (key >= nha || key < loa) { s0_0 = -1e30f; } }
    { long long key = kt + 0 + 2 * t4 + 1; if (key >= nha || key < loa) { s0_1 = -1e30f; } }
    { long long key = kt + 0 + 2 * t4 + 0; if (key >= nhb || key < lob) { s0_2 = -1e30f; } }
    { long long key = kt + 0 + 2 * t4 + 1; if (key >= nhb || key < lob) { s0_3 = -1e30f; } }
    { long long key = kt + 8 + 2 * t4 + 0; if (key >= nha || key < loa) { s1_0 = -1e30f; } }
    { long long key = kt + 8 + 2 * t4 + 1; if (key >= nha || key < loa) { s1_1 = -1e30f; } }
    { long long key = kt + 8 + 2 * t4 + 0; if (key >= nhb || key < lob) { s1_2 = -1e30f; } }
    { long long key = kt + 8 + 2 * t4 + 1; if (key >= nhb || key < lob) { s1_3 = -1e30f; } }
    { long long key = kt + 16 + 2 * t4 + 0; if (key >= nha || key < loa) { s2_0 = -1e30f; } }
    { long long key = kt + 16 + 2 * t4 + 1; if (key >= nha || key < loa) { s2_1 = -1e30f; } }
    { long long key = kt + 16 + 2 * t4 + 0; if (key >= nhb || key < lob) { s2_2 = -1e30f; } }
    { long long key = kt + 16 + 2 * t4 + 1; if (key >= nhb || key < lob) { s2_3 = -1e30f; } }
    { long long key = kt + 24 + 2 * t4 + 0; if (key >= nha || key < loa) { s3_0 = -1e30f; } }
    { long long key = kt + 24 + 2 * t4 + 1; if (key >= nha || key < loa) { s3_1 = -1e30f; } }
    { long long key = kt + 24 + 2 * t4 + 0; if (key >= nhb || key < lob) { s3_2 = -1e30f; } }
    { long long key = kt + 24 + 2 * t4 + 1; if (key >= nhb || key < lob) { s3_3 = -1e30f; } }
    float xa = fmaxf(fmaxf(fmaxf(s0_0, s0_1), fmaxf(s1_0, s1_1)), fmaxf(fmaxf(s2_0, s2_1), fmaxf(s3_0, s3_1)));
    xa = fmaxf(xa, SHFL_XOR(xa, 1));
    xa = fmaxf(xa, SHFL_XOR(xa, 2));
    float na = fmaxf(ma, xa);
    float ca = expf(ma - na);
    ma = na;
    s0_0 = expf(s0_0 - na);
    s0_1 = expf(s0_1 - na);
    s1_0 = expf(s1_0 - na);
    s1_1 = expf(s1_1 - na);
    s2_0 = expf(s2_0 - na);
    s2_1 = expf(s2_1 - na);
    s3_0 = expf(s3_0 - na);
    s3_1 = expf(s3_1 - na);
    float ra = ((s0_0 + s0_1) + (s1_0 + s1_1)) + ((s2_0 + s2_1) + (s3_0 + s3_1));
    ra += SHFL_XOR(ra, 1);
    ra += SHFL_XOR(ra, 2);
    sa = sa * ca + ra;
    float xb = fmaxf(fmaxf(fmaxf(s0_2, s0_3), fmaxf(s1_2, s1_3)), fmaxf(fmaxf(s2_2, s2_3), fmaxf(s3_2, s3_3)));
    xb = fmaxf(xb, SHFL_XOR(xb, 1));
    xb = fmaxf(xb, SHFL_XOR(xb, 2));
    float nb = fmaxf(mb, xb);
    float cb = expf(mb - nb);
    mb = nb;
    s0_2 = expf(s0_2 - nb);
    s0_3 = expf(s0_3 - nb);
    s1_2 = expf(s1_2 - nb);
    s1_3 = expf(s1_3 - nb);
    s2_2 = expf(s2_2 - nb);
    s2_3 = expf(s2_3 - nb);
    s3_2 = expf(s3_2 - nb);
    s3_3 = expf(s3_3 - nb);
    float rb = ((s0_2 + s0_3) + (s1_2 + s1_3)) + ((s2_2 + s2_3) + (s3_2 + s3_3));
    rb += SHFL_XOR(rb, 1);
    rb += SHFL_XOR(rb, 2);
    sb = sb * cb + rb;
`

: s FT_SCALE `    o#0_0 *= ca; o#0_1 *= ca; o#0_2 *= cb; o#0_3 *= cb;
`

// P·V, 16 keys at a time
: s FT_P0 `    unsigned int p0_0 = HPACK2(s0_0, s0_1);
    unsigned int p0_1 = HPACK2(s0_2, s0_3);
    unsigned int p0_2 = HPACK2(s1_0, s1_1);
    unsigned int p0_3 = HPACK2(s1_2, s1_3);
`

: s FT_V `    { long long vb = LD(vt, (#0 + g) * 12 + #1 + t4); MMA16816(p#2_0, p#2_1, p#2_2, p#2_3, vb & 4294967295LL, vb >> 32, o#3_0, o#3_1, o#3_2, o#3_3); }
`

: s FT_P1 `    unsigned int p1_0 = HPACK2(s2_0, s2_1);
    unsigned int p1_1 = HPACK2(s2_2, s2_3);
    unsigned int p1_2 = HPACK2(s3_0, s3_1);
    unsigned int p1_3 = HPACK2(s3_2, s3_3);
`

// The output
: s FT_SUMS `}
float ia = sa > 0.0f ? 1.0f / sa : 0.0f;
float ib = sb > 0.0f ? 1.0f / sb : 0.0f;
long long oa = ((la ? pa : 0) * nh + kh * gq + j) * #0;
long long ob = ((lb ? pb : 0) * nh + kh * gq + j) * #0;
`

: s FT_OUT `if (la) { ST(out, oa + #0 + 2 * t4, o#1_0 * ia); ST(out, oa + #0 + 2 * t4 + 1, o#1_1 * ia); }
if (lb) { ST(out, ob + #0 + 2 * t4, o#1_2 * ib); ST(out, ob + #0 + 2 * t4 + 1, o#1_3 * ib); }
`

// Piece `t` with its numbers in place, `c` (a character's code) where it
// says @.
@ __fa_say String o s t [i at i c → v {
    : ( Slice u ) tv ( slice_of_str t )
    : i n ( slice_len [u] tv )
    : ~ i k 0
    ~ < k n {
        : i ch ( slice_byte tv k )
        ? & == ch 35 < + k 1 n {
            : i w - ( slice_byte tv + k 1 ) 48
            ( string_push_int o . at w )
            = k + k 1
        } { ( string_push_char o ? == ch 64 c ch ) }
        = k + k 1
    }
}

// The kernel for heads of `hd` (64, 128 or 256) over q4 or f16 rows; `split`:
// the query heads of a kv head are shared out to so many blocks.
@ _fa_tc_body i kvt i hd i split → String {
    : b q4 == kvt 4
    : i g / hd 32  // the 32-element groups of a head …
    : i sh ? == g 8 3 ? == g 4 2 1  // … and their bits
    : i row + / hd 4 4  // a key's words in kk
    : ~ String o ( string_new )
    ( __fa_say o FT_HEAD [i | * row 32 * hd 12 hd] 0 )
    ? > split 1 {
        = o ( string_replace ( string_replace o `long long kh = bid / nqt;` `long long kh = bid / nqt / split;` ) `long long j = warp;` `long long j = warp + nh / nkv / split * (bid / nqt % split);` )
    } {}
    : ~ i k 0
    ~ < k / hd 16 {
        : i d * 16 k
        ( __fa_say o FT_Q [i | k d + d 1 + d 8 + d 9] 0 )
        = k + k 1
    }
    = k 0
    ~ < k / hd 8 { ( __fa_say o FT_O [i | k] 0 ) = k + k 1 }
    ( string_push_str o FT_KEYS )
    ( __fa_say o ? q4 FT_K4 FT_K16 [i | hd sh - g 1 ? q4 g hd] 0 )
    = k 0
    ~ < k 8 {
        : i a / k 4
        : i b4 % k 4
        ? q4 { ( __fa_say o FT_K4_ST [i | row a b4 * 2 a + * 2 a 1 * 8 b4 + * 8 b4 4] 0 ) }
        { ( __fa_say o FT_K16_ST [i | row a b4 * 4 + * 8 a b4 + * 4 + * 8 a b4 16] 0 ) }
        = k + k 1
    }
    ( string_push_str o FT_TILE_END )
    ( __fa_say o ? q4 FT_V4 FT_V16 [i | / hd 2 - g 1 + sh 1 + sh 3 g hd] 0 )
    = k 0
    ~ < k 16 {
        ? q4 { ( __fa_say o FT_V4_ST [i | k * 4 % k 8] ? < k 8 97 98 ) } { ( __fa_say o FT_V16_ST [i | k * 2 k] 0 ) }
        = k + k 1
    }
    ( string_push_str o FT_TILE_END )
    ( string_push_str o FT_SCORES )
    = k 0
    ~ < k / hd 4 { ( __fa_say o FT_S [i | * 8 % k 4 row * 4 / k 4 / k 4 % k 4] 0 ) = k + k 1 }
    ( string_push_str o FT_SOFT )
    = k 0
    ~ < k / hd 8 { ( __fa_say o FT_SCALE [i | k] 0 ) = k + k 1 }
    : ~ i p 0
    ~ < p 2 {
        ( string_push_str o ? == p 0 FT_P0 FT_P1 )
        = k 0
        ~ < k / hd 8 { ( __fa_say o FT_V [i | * 8 k * 4 p p k] 0 ) = k + k 1 }
        = p + p 1
    }
    ( __fa_say o FT_SUMS [i | hd] 0 )
    = k 0
    ~ < k / hd 8 { ( __fa_say o FT_OUT [i | * 8 k k] 0 ) = k + k 1 }
    ^ o
}

// The blocks a kv head's `g` query heads take, as many heads in each: 8 at
// most (more warps' registers than that a device does not have). 0 when they
// do not divide so: 11, 13, 17 …
@ __fa_tc_split i g → i {
    : ~ i s 1
    ~ <= s g {
        ? & == % g s 0 <= / g s 8 { ^ s } {}
        = s + s 1
    }
    ^ 0
}

// Can lk_fattn_tc take this attention? (CUDA, heads of 128 or 256
// over q4 or f16 rows, of 64 over f16, a prefill chunk; NURLLAMA_FA_TC=0 or NURLLAMA_TC=0
// keeps lk_fattn)
@ lk_fattn_tc_ok GpuKit kit i kvt i nh i nkv i hd i batch → b {
    // (the tensor cores: before sm_80 the MMAs are shuffles, slower than
    // the plain kernel)
    ( _lk_env )
    ? | ! ( gk_tensor_cores kit ) < g_lk_tc 1 { ^ F } {}
    ?? ( env_get `NURLLAMA_FA_TC` ) { T v → { ? != 0 ( nurl_str_eq ( string_data v ) `0` ) { ^ F } {} } F → {} }
    ? | & != hd 128 != hd 256 & != kvt 4 != kvt 16 { ? & == hd 64 == kvt 16 {} { ^ F } } {}
    ? | < batch 16 != % nh nkv 0 { ^ F } {}
    : i g / nh nkv
    ^ & >= g 1 > ( __fa_tc_split g ) 0
}

@ lk_fattn_tc GpuKit kit i kvt GkBuf q GkBuf kc GkBuf vc GkBuf out i nh i nkv i hd i npos0 i batch f qscale i window i causal inout ( Vec GkLaunch ) plan → b {
    : i split ( __fa_tc_split / nh nkv )
    : i g / / nh nkv split
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `q` q )
    ( gk_call_bytes_in c `K` ( gk_bbuf_of kc 0 * 4 ( gk_buf_len kc ) ) ) ( gk_call_bytes_in c `V` ( gk_bbuf_of vc 0 * 4 ( gk_buf_len vc ) ) )
    ( gk_call_dev c `out` out )
    ( gk_call_i64 c `nh` nh ) ( gk_call_i64 c `nkv` nkv )
    : String pnp ( _lk_pscalar c `npos0` npos0 1 1 )
    ( gk_call_i64 c `batch` batch ) ( gk_call_f64 c `qscale` qscale ) ( gk_call_i64 c `window` window )
    ( gk_call_i64 c `causal` causal ) ( gk_call_i64 c `rowb` ( lk_kv_row_bytes kvt * nkv hd ) )
    ? > split 1 { ( gk_call_i64 c `split` split ) } {}
    : i grid * * nkv split / + batch 15 16
    : ~ String tag ( string_new )
    ( string_push_int tag hd ) ( string_push_char tag ? > split 1 115 46 ) ( string_push_str tag ( string_data pnp ) )
    ^ ( _lk_rec_tag kit c ? == kvt 4 `nl_fattn_tc_q4` `nl_fattn_tc_f16` ( string_data tag ) \ → String { ^ ( string_concat pnp ( _fa_tc_body kvt hd split ) ) } grid * 32 g plan )
}
