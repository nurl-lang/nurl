// Copyright (c) 2026 The NURL Project Developers
// SPDX-License-Identifier: MIT OR Apache-2.0
// ============================================================
//  fattn_tc.nu — prefill attention on the tensor cores (flash attention)
//
//  A block takes one kv head and 16 positions; its g warps are the g query
//  heads sharing that kv head (GQA), each warp 16 rows (positions) of its
//  head. Q stays in registers as f16 MMA fragments (a 256-wide head: 16
//  k-steps), the output in 128 f32 accumulators a lane. The keys go by in
//  tiles of 32: each tile's K is dequantised (q4) or copied (f16) into
//  shared memory as f16 pairs laid out for the B fragment, V transposed
//  the same way; S = Q·Kᵀ is 64 MMA16816s a warp, masked (causal, window),
//  folded into a running max and sum (online softmax, the row's four lanes
//  joined by two shuffles), and P — the S accumulators repacked as f16, the
//  m16n8 output layout being the m16n8k16 A layout two n-tiles at a time —
//  times V is 64 more. lk_fattn's warp-per-position form spent a 27B
//  model's 8192-token prompt 913 ms here (14 TFLOPS of scalar f32).
//
//  Numerics: Q, K, V and P in f16 (K and V are q4 / f16 in the cache
//  already), every product summed in f32.
// ============================================================
$ `kernels.nu`

: s FA_TC_Q4 `SHARED_L(kk, 2176);
SHARED_L(vt, 3072);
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
long long kvdim = nkv * 256;
long long ngr = kvdim / 32;
long long pa = qt * 16 + g;
long long pb = pa + 8;
bool la = pa < batch;
bool lb = pb < batch;
long long qa = ((la ? pa : 0) * nh + kh * gq + j) * 256;
long long qb = ((lb ? pb : 0) * nh + kh * gq + j) * 256;
float qs = (float)qscale;
unsigned int q0_0 = la ? HPACK2(LD(q, qa + 0 + 2 * t4) * qs, LD(q, qa + 1 + 2 * t4) * qs) : 0u;
unsigned int q0_1 = lb ? HPACK2(LD(q, qb + 0 + 2 * t4) * qs, LD(q, qb + 1 + 2 * t4) * qs) : 0u;
unsigned int q0_2 = la ? HPACK2(LD(q, qa + 8 + 2 * t4) * qs, LD(q, qa + 9 + 2 * t4) * qs) : 0u;
unsigned int q0_3 = lb ? HPACK2(LD(q, qb + 8 + 2 * t4) * qs, LD(q, qb + 9 + 2 * t4) * qs) : 0u;
unsigned int q1_0 = la ? HPACK2(LD(q, qa + 16 + 2 * t4) * qs, LD(q, qa + 17 + 2 * t4) * qs) : 0u;
unsigned int q1_1 = lb ? HPACK2(LD(q, qb + 16 + 2 * t4) * qs, LD(q, qb + 17 + 2 * t4) * qs) : 0u;
unsigned int q1_2 = la ? HPACK2(LD(q, qa + 24 + 2 * t4) * qs, LD(q, qa + 25 + 2 * t4) * qs) : 0u;
unsigned int q1_3 = lb ? HPACK2(LD(q, qb + 24 + 2 * t4) * qs, LD(q, qb + 25 + 2 * t4) * qs) : 0u;
unsigned int q2_0 = la ? HPACK2(LD(q, qa + 32 + 2 * t4) * qs, LD(q, qa + 33 + 2 * t4) * qs) : 0u;
unsigned int q2_1 = lb ? HPACK2(LD(q, qb + 32 + 2 * t4) * qs, LD(q, qb + 33 + 2 * t4) * qs) : 0u;
unsigned int q2_2 = la ? HPACK2(LD(q, qa + 40 + 2 * t4) * qs, LD(q, qa + 41 + 2 * t4) * qs) : 0u;
unsigned int q2_3 = lb ? HPACK2(LD(q, qb + 40 + 2 * t4) * qs, LD(q, qb + 41 + 2 * t4) * qs) : 0u;
unsigned int q3_0 = la ? HPACK2(LD(q, qa + 48 + 2 * t4) * qs, LD(q, qa + 49 + 2 * t4) * qs) : 0u;
unsigned int q3_1 = lb ? HPACK2(LD(q, qb + 48 + 2 * t4) * qs, LD(q, qb + 49 + 2 * t4) * qs) : 0u;
unsigned int q3_2 = la ? HPACK2(LD(q, qa + 56 + 2 * t4) * qs, LD(q, qa + 57 + 2 * t4) * qs) : 0u;
unsigned int q3_3 = lb ? HPACK2(LD(q, qb + 56 + 2 * t4) * qs, LD(q, qb + 57 + 2 * t4) * qs) : 0u;
unsigned int q4_0 = la ? HPACK2(LD(q, qa + 64 + 2 * t4) * qs, LD(q, qa + 65 + 2 * t4) * qs) : 0u;
unsigned int q4_1 = lb ? HPACK2(LD(q, qb + 64 + 2 * t4) * qs, LD(q, qb + 65 + 2 * t4) * qs) : 0u;
unsigned int q4_2 = la ? HPACK2(LD(q, qa + 72 + 2 * t4) * qs, LD(q, qa + 73 + 2 * t4) * qs) : 0u;
unsigned int q4_3 = lb ? HPACK2(LD(q, qb + 72 + 2 * t4) * qs, LD(q, qb + 73 + 2 * t4) * qs) : 0u;
unsigned int q5_0 = la ? HPACK2(LD(q, qa + 80 + 2 * t4) * qs, LD(q, qa + 81 + 2 * t4) * qs) : 0u;
unsigned int q5_1 = lb ? HPACK2(LD(q, qb + 80 + 2 * t4) * qs, LD(q, qb + 81 + 2 * t4) * qs) : 0u;
unsigned int q5_2 = la ? HPACK2(LD(q, qa + 88 + 2 * t4) * qs, LD(q, qa + 89 + 2 * t4) * qs) : 0u;
unsigned int q5_3 = lb ? HPACK2(LD(q, qb + 88 + 2 * t4) * qs, LD(q, qb + 89 + 2 * t4) * qs) : 0u;
unsigned int q6_0 = la ? HPACK2(LD(q, qa + 96 + 2 * t4) * qs, LD(q, qa + 97 + 2 * t4) * qs) : 0u;
unsigned int q6_1 = lb ? HPACK2(LD(q, qb + 96 + 2 * t4) * qs, LD(q, qb + 97 + 2 * t4) * qs) : 0u;
unsigned int q6_2 = la ? HPACK2(LD(q, qa + 104 + 2 * t4) * qs, LD(q, qa + 105 + 2 * t4) * qs) : 0u;
unsigned int q6_3 = lb ? HPACK2(LD(q, qb + 104 + 2 * t4) * qs, LD(q, qb + 105 + 2 * t4) * qs) : 0u;
unsigned int q7_0 = la ? HPACK2(LD(q, qa + 112 + 2 * t4) * qs, LD(q, qa + 113 + 2 * t4) * qs) : 0u;
unsigned int q7_1 = lb ? HPACK2(LD(q, qb + 112 + 2 * t4) * qs, LD(q, qb + 113 + 2 * t4) * qs) : 0u;
unsigned int q7_2 = la ? HPACK2(LD(q, qa + 120 + 2 * t4) * qs, LD(q, qa + 121 + 2 * t4) * qs) : 0u;
unsigned int q7_3 = lb ? HPACK2(LD(q, qb + 120 + 2 * t4) * qs, LD(q, qb + 121 + 2 * t4) * qs) : 0u;
unsigned int q8_0 = la ? HPACK2(LD(q, qa + 128 + 2 * t4) * qs, LD(q, qa + 129 + 2 * t4) * qs) : 0u;
unsigned int q8_1 = lb ? HPACK2(LD(q, qb + 128 + 2 * t4) * qs, LD(q, qb + 129 + 2 * t4) * qs) : 0u;
unsigned int q8_2 = la ? HPACK2(LD(q, qa + 136 + 2 * t4) * qs, LD(q, qa + 137 + 2 * t4) * qs) : 0u;
unsigned int q8_3 = lb ? HPACK2(LD(q, qb + 136 + 2 * t4) * qs, LD(q, qb + 137 + 2 * t4) * qs) : 0u;
unsigned int q9_0 = la ? HPACK2(LD(q, qa + 144 + 2 * t4) * qs, LD(q, qa + 145 + 2 * t4) * qs) : 0u;
unsigned int q9_1 = lb ? HPACK2(LD(q, qb + 144 + 2 * t4) * qs, LD(q, qb + 145 + 2 * t4) * qs) : 0u;
unsigned int q9_2 = la ? HPACK2(LD(q, qa + 152 + 2 * t4) * qs, LD(q, qa + 153 + 2 * t4) * qs) : 0u;
unsigned int q9_3 = lb ? HPACK2(LD(q, qb + 152 + 2 * t4) * qs, LD(q, qb + 153 + 2 * t4) * qs) : 0u;
unsigned int q10_0 = la ? HPACK2(LD(q, qa + 160 + 2 * t4) * qs, LD(q, qa + 161 + 2 * t4) * qs) : 0u;
unsigned int q10_1 = lb ? HPACK2(LD(q, qb + 160 + 2 * t4) * qs, LD(q, qb + 161 + 2 * t4) * qs) : 0u;
unsigned int q10_2 = la ? HPACK2(LD(q, qa + 168 + 2 * t4) * qs, LD(q, qa + 169 + 2 * t4) * qs) : 0u;
unsigned int q10_3 = lb ? HPACK2(LD(q, qb + 168 + 2 * t4) * qs, LD(q, qb + 169 + 2 * t4) * qs) : 0u;
unsigned int q11_0 = la ? HPACK2(LD(q, qa + 176 + 2 * t4) * qs, LD(q, qa + 177 + 2 * t4) * qs) : 0u;
unsigned int q11_1 = lb ? HPACK2(LD(q, qb + 176 + 2 * t4) * qs, LD(q, qb + 177 + 2 * t4) * qs) : 0u;
unsigned int q11_2 = la ? HPACK2(LD(q, qa + 184 + 2 * t4) * qs, LD(q, qa + 185 + 2 * t4) * qs) : 0u;
unsigned int q11_3 = lb ? HPACK2(LD(q, qb + 184 + 2 * t4) * qs, LD(q, qb + 185 + 2 * t4) * qs) : 0u;
unsigned int q12_0 = la ? HPACK2(LD(q, qa + 192 + 2 * t4) * qs, LD(q, qa + 193 + 2 * t4) * qs) : 0u;
unsigned int q12_1 = lb ? HPACK2(LD(q, qb + 192 + 2 * t4) * qs, LD(q, qb + 193 + 2 * t4) * qs) : 0u;
unsigned int q12_2 = la ? HPACK2(LD(q, qa + 200 + 2 * t4) * qs, LD(q, qa + 201 + 2 * t4) * qs) : 0u;
unsigned int q12_3 = lb ? HPACK2(LD(q, qb + 200 + 2 * t4) * qs, LD(q, qb + 201 + 2 * t4) * qs) : 0u;
unsigned int q13_0 = la ? HPACK2(LD(q, qa + 208 + 2 * t4) * qs, LD(q, qa + 209 + 2 * t4) * qs) : 0u;
unsigned int q13_1 = lb ? HPACK2(LD(q, qb + 208 + 2 * t4) * qs, LD(q, qb + 209 + 2 * t4) * qs) : 0u;
unsigned int q13_2 = la ? HPACK2(LD(q, qa + 216 + 2 * t4) * qs, LD(q, qa + 217 + 2 * t4) * qs) : 0u;
unsigned int q13_3 = lb ? HPACK2(LD(q, qb + 216 + 2 * t4) * qs, LD(q, qb + 217 + 2 * t4) * qs) : 0u;
unsigned int q14_0 = la ? HPACK2(LD(q, qa + 224 + 2 * t4) * qs, LD(q, qa + 225 + 2 * t4) * qs) : 0u;
unsigned int q14_1 = lb ? HPACK2(LD(q, qb + 224 + 2 * t4) * qs, LD(q, qb + 225 + 2 * t4) * qs) : 0u;
unsigned int q14_2 = la ? HPACK2(LD(q, qa + 232 + 2 * t4) * qs, LD(q, qa + 233 + 2 * t4) * qs) : 0u;
unsigned int q14_3 = lb ? HPACK2(LD(q, qb + 232 + 2 * t4) * qs, LD(q, qb + 233 + 2 * t4) * qs) : 0u;
unsigned int q15_0 = la ? HPACK2(LD(q, qa + 240 + 2 * t4) * qs, LD(q, qa + 241 + 2 * t4) * qs) : 0u;
unsigned int q15_1 = lb ? HPACK2(LD(q, qb + 240 + 2 * t4) * qs, LD(q, qb + 241 + 2 * t4) * qs) : 0u;
unsigned int q15_2 = la ? HPACK2(LD(q, qa + 248 + 2 * t4) * qs, LD(q, qa + 249 + 2 * t4) * qs) : 0u;
unsigned int q15_3 = lb ? HPACK2(LD(q, qb + 248 + 2 * t4) * qs, LD(q, qb + 249 + 2 * t4) * qs) : 0u;
float o0_0 = 0.0f; float o0_1 = 0.0f; float o0_2 = 0.0f; float o0_3 = 0.0f;
float o1_0 = 0.0f; float o1_1 = 0.0f; float o1_2 = 0.0f; float o1_3 = 0.0f;
float o2_0 = 0.0f; float o2_1 = 0.0f; float o2_2 = 0.0f; float o2_3 = 0.0f;
float o3_0 = 0.0f; float o3_1 = 0.0f; float o3_2 = 0.0f; float o3_3 = 0.0f;
float o4_0 = 0.0f; float o4_1 = 0.0f; float o4_2 = 0.0f; float o4_3 = 0.0f;
float o5_0 = 0.0f; float o5_1 = 0.0f; float o5_2 = 0.0f; float o5_3 = 0.0f;
float o6_0 = 0.0f; float o6_1 = 0.0f; float o6_2 = 0.0f; float o6_3 = 0.0f;
float o7_0 = 0.0f; float o7_1 = 0.0f; float o7_2 = 0.0f; float o7_3 = 0.0f;
float o8_0 = 0.0f; float o8_1 = 0.0f; float o8_2 = 0.0f; float o8_3 = 0.0f;
float o9_0 = 0.0f; float o9_1 = 0.0f; float o9_2 = 0.0f; float o9_3 = 0.0f;
float o10_0 = 0.0f; float o10_1 = 0.0f; float o10_2 = 0.0f; float o10_3 = 0.0f;
float o11_0 = 0.0f; float o11_1 = 0.0f; float o11_2 = 0.0f; float o11_3 = 0.0f;
float o12_0 = 0.0f; float o12_1 = 0.0f; float o12_2 = 0.0f; float o12_3 = 0.0f;
float o13_0 = 0.0f; float o13_1 = 0.0f; float o13_2 = 0.0f; float o13_3 = 0.0f;
float o14_0 = 0.0f; float o14_1 = 0.0f; float o14_2 = 0.0f; float o14_3 = 0.0f;
float o15_0 = 0.0f; float o15_1 = 0.0f; float o15_2 = 0.0f; float o15_3 = 0.0f;
float o16_0 = 0.0f; float o16_1 = 0.0f; float o16_2 = 0.0f; float o16_3 = 0.0f;
float o17_0 = 0.0f; float o17_1 = 0.0f; float o17_2 = 0.0f; float o17_3 = 0.0f;
float o18_0 = 0.0f; float o18_1 = 0.0f; float o18_2 = 0.0f; float o18_3 = 0.0f;
float o19_0 = 0.0f; float o19_1 = 0.0f; float o19_2 = 0.0f; float o19_3 = 0.0f;
float o20_0 = 0.0f; float o20_1 = 0.0f; float o20_2 = 0.0f; float o20_3 = 0.0f;
float o21_0 = 0.0f; float o21_1 = 0.0f; float o21_2 = 0.0f; float o21_3 = 0.0f;
float o22_0 = 0.0f; float o22_1 = 0.0f; float o22_2 = 0.0f; float o22_3 = 0.0f;
float o23_0 = 0.0f; float o23_1 = 0.0f; float o23_2 = 0.0f; float o23_3 = 0.0f;
float o24_0 = 0.0f; float o24_1 = 0.0f; float o24_2 = 0.0f; float o24_3 = 0.0f;
float o25_0 = 0.0f; float o25_1 = 0.0f; float o25_2 = 0.0f; float o25_3 = 0.0f;
float o26_0 = 0.0f; float o26_1 = 0.0f; float o26_2 = 0.0f; float o26_3 = 0.0f;
float o27_0 = 0.0f; float o27_1 = 0.0f; float o27_2 = 0.0f; float o27_3 = 0.0f;
float o28_0 = 0.0f; float o28_1 = 0.0f; float o28_2 = 0.0f; float o28_3 = 0.0f;
float o29_0 = 0.0f; float o29_1 = 0.0f; float o29_2 = 0.0f; float o29_3 = 0.0f;
float o30_0 = 0.0f; float o30_1 = 0.0f; float o30_2 = 0.0f; float o30_3 = 0.0f;
float o31_0 = 0.0f; float o31_1 = 0.0f; float o31_2 = 0.0f; float o31_3 = 0.0f;
float ma = -1e30f; float mb = -1e30f; float sa = 0.0f; float sb = 0.0f;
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
    for (long long task = tid; task < 256; task += bdim) {
        long long key = task >> 3;
        long long gl = task & 7;
        long long t = kt + key;
        bool kv = t < hiend;
        long long rb = (kv ? t : 0) * rowb;
        long long gi = kh * 8 + gl;
        float d = kv ? F16(LD16(K, rb + 2 * gi)) : 0.0f;
        long long nb = rb + 2 * ngr + 16 * gi;
        unsigned int w0 = LD32(K, nb);
        unsigned int w1 = LD32(K, nb + 4);
        unsigned int w2 = LD32(K, nb + 8);
        unsigned int w3 = LD32(K, nb + 12);
        ST(kk, key * 68 + (2 * gl + 0) * 4 + 0, (long long)HPACK2(d * (float)((int)((w0 >> 0) & 15u) - 8), d * (float)((int)((w0 >> 4) & 15u) - 8)) | ((long long)HPACK2(d * (float)((int)((w1 >> 0) & 15u) - 8), d * (float)((int)((w1 >> 4) & 15u) - 8)) << 32));
        ST(kk, key * 68 + (2 * gl + 0) * 4 + 1, (long long)HPACK2(d * (float)((int)((w0 >> 8) & 15u) - 8), d * (float)((int)((w0 >> 12) & 15u) - 8)) | ((long long)HPACK2(d * (float)((int)((w1 >> 8) & 15u) - 8), d * (float)((int)((w1 >> 12) & 15u) - 8)) << 32));
        ST(kk, key * 68 + (2 * gl + 0) * 4 + 2, (long long)HPACK2(d * (float)((int)((w0 >> 16) & 15u) - 8), d * (float)((int)((w0 >> 20) & 15u) - 8)) | ((long long)HPACK2(d * (float)((int)((w1 >> 16) & 15u) - 8), d * (float)((int)((w1 >> 20) & 15u) - 8)) << 32));
        ST(kk, key * 68 + (2 * gl + 0) * 4 + 3, (long long)HPACK2(d * (float)((int)((w0 >> 24) & 15u) - 8), d * (float)((int)((w0 >> 28) & 15u) - 8)) | ((long long)HPACK2(d * (float)((int)((w1 >> 24) & 15u) - 8), d * (float)((int)((w1 >> 28) & 15u) - 8)) << 32));
        ST(kk, key * 68 + (2 * gl + 1) * 4 + 0, (long long)HPACK2(d * (float)((int)((w2 >> 0) & 15u) - 8), d * (float)((int)((w2 >> 4) & 15u) - 8)) | ((long long)HPACK2(d * (float)((int)((w3 >> 0) & 15u) - 8), d * (float)((int)((w3 >> 4) & 15u) - 8)) << 32));
        ST(kk, key * 68 + (2 * gl + 1) * 4 + 1, (long long)HPACK2(d * (float)((int)((w2 >> 8) & 15u) - 8), d * (float)((int)((w2 >> 12) & 15u) - 8)) | ((long long)HPACK2(d * (float)((int)((w3 >> 8) & 15u) - 8), d * (float)((int)((w3 >> 12) & 15u) - 8)) << 32));
        ST(kk, key * 68 + (2 * gl + 1) * 4 + 2, (long long)HPACK2(d * (float)((int)((w2 >> 16) & 15u) - 8), d * (float)((int)((w2 >> 20) & 15u) - 8)) | ((long long)HPACK2(d * (float)((int)((w3 >> 16) & 15u) - 8), d * (float)((int)((w3 >> 20) & 15u) - 8)) << 32));
        ST(kk, key * 68 + (2 * gl + 1) * 4 + 3, (long long)HPACK2(d * (float)((int)((w2 >> 24) & 15u) - 8), d * (float)((int)((w2 >> 28) & 15u) - 8)) | ((long long)HPACK2(d * (float)((int)((w3 >> 24) & 15u) - 8), d * (float)((int)((w3 >> 28) & 15u) - 8)) << 32));
    }
    for (long long task = tid; task < 128; task += bdim) {
        long long hf = task & 1;
        long long gl = (task >> 1) & 7;
        long long tt = (task >> 4) & 3;
        long long k2 = task >> 6;
        long long gi = kh * 8 + gl;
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
        ST(vt, (gl * 32 + 16 * hf + 0) * 12 + k2 * 4 + tt, (long long)HPACK2((v0 ? d0 * (float)((int)((x0a >> 0) & 15u) - 8) : 0.0f), (v1 ? d1 * (float)((int)((x1a >> 0) & 15u) - 8) : 0.0f)) | ((long long)HPACK2((v2 ? d2 * (float)((int)((x2a >> 0) & 15u) - 8) : 0.0f), (v3 ? d3 * (float)((int)((x3a >> 0) & 15u) - 8) : 0.0f)) << 32));
        ST(vt, (gl * 32 + 16 * hf + 1) * 12 + k2 * 4 + tt, (long long)HPACK2((v0 ? d0 * (float)((int)((x0a >> 4) & 15u) - 8) : 0.0f), (v1 ? d1 * (float)((int)((x1a >> 4) & 15u) - 8) : 0.0f)) | ((long long)HPACK2((v2 ? d2 * (float)((int)((x2a >> 4) & 15u) - 8) : 0.0f), (v3 ? d3 * (float)((int)((x3a >> 4) & 15u) - 8) : 0.0f)) << 32));
        ST(vt, (gl * 32 + 16 * hf + 2) * 12 + k2 * 4 + tt, (long long)HPACK2((v0 ? d0 * (float)((int)((x0a >> 8) & 15u) - 8) : 0.0f), (v1 ? d1 * (float)((int)((x1a >> 8) & 15u) - 8) : 0.0f)) | ((long long)HPACK2((v2 ? d2 * (float)((int)((x2a >> 8) & 15u) - 8) : 0.0f), (v3 ? d3 * (float)((int)((x3a >> 8) & 15u) - 8) : 0.0f)) << 32));
        ST(vt, (gl * 32 + 16 * hf + 3) * 12 + k2 * 4 + tt, (long long)HPACK2((v0 ? d0 * (float)((int)((x0a >> 12) & 15u) - 8) : 0.0f), (v1 ? d1 * (float)((int)((x1a >> 12) & 15u) - 8) : 0.0f)) | ((long long)HPACK2((v2 ? d2 * (float)((int)((x2a >> 12) & 15u) - 8) : 0.0f), (v3 ? d3 * (float)((int)((x3a >> 12) & 15u) - 8) : 0.0f)) << 32));
        ST(vt, (gl * 32 + 16 * hf + 4) * 12 + k2 * 4 + tt, (long long)HPACK2((v0 ? d0 * (float)((int)((x0a >> 16) & 15u) - 8) : 0.0f), (v1 ? d1 * (float)((int)((x1a >> 16) & 15u) - 8) : 0.0f)) | ((long long)HPACK2((v2 ? d2 * (float)((int)((x2a >> 16) & 15u) - 8) : 0.0f), (v3 ? d3 * (float)((int)((x3a >> 16) & 15u) - 8) : 0.0f)) << 32));
        ST(vt, (gl * 32 + 16 * hf + 5) * 12 + k2 * 4 + tt, (long long)HPACK2((v0 ? d0 * (float)((int)((x0a >> 20) & 15u) - 8) : 0.0f), (v1 ? d1 * (float)((int)((x1a >> 20) & 15u) - 8) : 0.0f)) | ((long long)HPACK2((v2 ? d2 * (float)((int)((x2a >> 20) & 15u) - 8) : 0.0f), (v3 ? d3 * (float)((int)((x3a >> 20) & 15u) - 8) : 0.0f)) << 32));
        ST(vt, (gl * 32 + 16 * hf + 6) * 12 + k2 * 4 + tt, (long long)HPACK2((v0 ? d0 * (float)((int)((x0a >> 24) & 15u) - 8) : 0.0f), (v1 ? d1 * (float)((int)((x1a >> 24) & 15u) - 8) : 0.0f)) | ((long long)HPACK2((v2 ? d2 * (float)((int)((x2a >> 24) & 15u) - 8) : 0.0f), (v3 ? d3 * (float)((int)((x3a >> 24) & 15u) - 8) : 0.0f)) << 32));
        ST(vt, (gl * 32 + 16 * hf + 7) * 12 + k2 * 4 + tt, (long long)HPACK2((v0 ? d0 * (float)((int)((x0a >> 28) & 15u) - 8) : 0.0f), (v1 ? d1 * (float)((int)((x1a >> 28) & 15u) - 8) : 0.0f)) | ((long long)HPACK2((v2 ? d2 * (float)((int)((x2a >> 28) & 15u) - 8) : 0.0f), (v3 ? d3 * (float)((int)((x3a >> 28) & 15u) - 8) : 0.0f)) << 32));
        ST(vt, (gl * 32 + 16 * hf + 8) * 12 + k2 * 4 + tt, (long long)HPACK2((v0 ? d0 * (float)((int)((x0b >> 0) & 15u) - 8) : 0.0f), (v1 ? d1 * (float)((int)((x1b >> 0) & 15u) - 8) : 0.0f)) | ((long long)HPACK2((v2 ? d2 * (float)((int)((x2b >> 0) & 15u) - 8) : 0.0f), (v3 ? d3 * (float)((int)((x3b >> 0) & 15u) - 8) : 0.0f)) << 32));
        ST(vt, (gl * 32 + 16 * hf + 9) * 12 + k2 * 4 + tt, (long long)HPACK2((v0 ? d0 * (float)((int)((x0b >> 4) & 15u) - 8) : 0.0f), (v1 ? d1 * (float)((int)((x1b >> 4) & 15u) - 8) : 0.0f)) | ((long long)HPACK2((v2 ? d2 * (float)((int)((x2b >> 4) & 15u) - 8) : 0.0f), (v3 ? d3 * (float)((int)((x3b >> 4) & 15u) - 8) : 0.0f)) << 32));
        ST(vt, (gl * 32 + 16 * hf + 10) * 12 + k2 * 4 + tt, (long long)HPACK2((v0 ? d0 * (float)((int)((x0b >> 8) & 15u) - 8) : 0.0f), (v1 ? d1 * (float)((int)((x1b >> 8) & 15u) - 8) : 0.0f)) | ((long long)HPACK2((v2 ? d2 * (float)((int)((x2b >> 8) & 15u) - 8) : 0.0f), (v3 ? d3 * (float)((int)((x3b >> 8) & 15u) - 8) : 0.0f)) << 32));
        ST(vt, (gl * 32 + 16 * hf + 11) * 12 + k2 * 4 + tt, (long long)HPACK2((v0 ? d0 * (float)((int)((x0b >> 12) & 15u) - 8) : 0.0f), (v1 ? d1 * (float)((int)((x1b >> 12) & 15u) - 8) : 0.0f)) | ((long long)HPACK2((v2 ? d2 * (float)((int)((x2b >> 12) & 15u) - 8) : 0.0f), (v3 ? d3 * (float)((int)((x3b >> 12) & 15u) - 8) : 0.0f)) << 32));
        ST(vt, (gl * 32 + 16 * hf + 12) * 12 + k2 * 4 + tt, (long long)HPACK2((v0 ? d0 * (float)((int)((x0b >> 16) & 15u) - 8) : 0.0f), (v1 ? d1 * (float)((int)((x1b >> 16) & 15u) - 8) : 0.0f)) | ((long long)HPACK2((v2 ? d2 * (float)((int)((x2b >> 16) & 15u) - 8) : 0.0f), (v3 ? d3 * (float)((int)((x3b >> 16) & 15u) - 8) : 0.0f)) << 32));
        ST(vt, (gl * 32 + 16 * hf + 13) * 12 + k2 * 4 + tt, (long long)HPACK2((v0 ? d0 * (float)((int)((x0b >> 20) & 15u) - 8) : 0.0f), (v1 ? d1 * (float)((int)((x1b >> 20) & 15u) - 8) : 0.0f)) | ((long long)HPACK2((v2 ? d2 * (float)((int)((x2b >> 20) & 15u) - 8) : 0.0f), (v3 ? d3 * (float)((int)((x3b >> 20) & 15u) - 8) : 0.0f)) << 32));
        ST(vt, (gl * 32 + 16 * hf + 14) * 12 + k2 * 4 + tt, (long long)HPACK2((v0 ? d0 * (float)((int)((x0b >> 24) & 15u) - 8) : 0.0f), (v1 ? d1 * (float)((int)((x1b >> 24) & 15u) - 8) : 0.0f)) | ((long long)HPACK2((v2 ? d2 * (float)((int)((x2b >> 24) & 15u) - 8) : 0.0f), (v3 ? d3 * (float)((int)((x3b >> 24) & 15u) - 8) : 0.0f)) << 32));
        ST(vt, (gl * 32 + 16 * hf + 15) * 12 + k2 * 4 + tt, (long long)HPACK2((v0 ? d0 * (float)((int)((x0b >> 28) & 15u) - 8) : 0.0f), (v1 ? d1 * (float)((int)((x1b >> 28) & 15u) - 8) : 0.0f)) | ((long long)HPACK2((v2 ? d2 * (float)((int)((x2b >> 28) & 15u) - 8) : 0.0f), (v3 ? d3 * (float)((int)((x3b >> 28) & 15u) - 8) : 0.0f)) << 32));
    }
    SYNC();
    float s0_0 = 0.0f; float s0_1 = 0.0f; float s0_2 = 0.0f; float s0_3 = 0.0f;
    float s1_0 = 0.0f; float s1_1 = 0.0f; float s1_2 = 0.0f; float s1_3 = 0.0f;
    float s2_0 = 0.0f; float s2_1 = 0.0f; float s2_2 = 0.0f; float s2_3 = 0.0f;
    float s3_0 = 0.0f; float s3_1 = 0.0f; float s3_2 = 0.0f; float s3_3 = 0.0f;
    { long long kb = LD(kk, (0 + g) * 68 + 0 + t4); MMA16816(q0_0, q0_1, q0_2, q0_3, kb & 4294967295LL, kb >> 32, s0_0, s0_1, s0_2, s0_3); }
    { long long kb = LD(kk, (8 + g) * 68 + 0 + t4); MMA16816(q0_0, q0_1, q0_2, q0_3, kb & 4294967295LL, kb >> 32, s1_0, s1_1, s1_2, s1_3); }
    { long long kb = LD(kk, (16 + g) * 68 + 0 + t4); MMA16816(q0_0, q0_1, q0_2, q0_3, kb & 4294967295LL, kb >> 32, s2_0, s2_1, s2_2, s2_3); }
    { long long kb = LD(kk, (24 + g) * 68 + 0 + t4); MMA16816(q0_0, q0_1, q0_2, q0_3, kb & 4294967295LL, kb >> 32, s3_0, s3_1, s3_2, s3_3); }
    { long long kb = LD(kk, (0 + g) * 68 + 4 + t4); MMA16816(q1_0, q1_1, q1_2, q1_3, kb & 4294967295LL, kb >> 32, s0_0, s0_1, s0_2, s0_3); }
    { long long kb = LD(kk, (8 + g) * 68 + 4 + t4); MMA16816(q1_0, q1_1, q1_2, q1_3, kb & 4294967295LL, kb >> 32, s1_0, s1_1, s1_2, s1_3); }
    { long long kb = LD(kk, (16 + g) * 68 + 4 + t4); MMA16816(q1_0, q1_1, q1_2, q1_3, kb & 4294967295LL, kb >> 32, s2_0, s2_1, s2_2, s2_3); }
    { long long kb = LD(kk, (24 + g) * 68 + 4 + t4); MMA16816(q1_0, q1_1, q1_2, q1_3, kb & 4294967295LL, kb >> 32, s3_0, s3_1, s3_2, s3_3); }
    { long long kb = LD(kk, (0 + g) * 68 + 8 + t4); MMA16816(q2_0, q2_1, q2_2, q2_3, kb & 4294967295LL, kb >> 32, s0_0, s0_1, s0_2, s0_3); }
    { long long kb = LD(kk, (8 + g) * 68 + 8 + t4); MMA16816(q2_0, q2_1, q2_2, q2_3, kb & 4294967295LL, kb >> 32, s1_0, s1_1, s1_2, s1_3); }
    { long long kb = LD(kk, (16 + g) * 68 + 8 + t4); MMA16816(q2_0, q2_1, q2_2, q2_3, kb & 4294967295LL, kb >> 32, s2_0, s2_1, s2_2, s2_3); }
    { long long kb = LD(kk, (24 + g) * 68 + 8 + t4); MMA16816(q2_0, q2_1, q2_2, q2_3, kb & 4294967295LL, kb >> 32, s3_0, s3_1, s3_2, s3_3); }
    { long long kb = LD(kk, (0 + g) * 68 + 12 + t4); MMA16816(q3_0, q3_1, q3_2, q3_3, kb & 4294967295LL, kb >> 32, s0_0, s0_1, s0_2, s0_3); }
    { long long kb = LD(kk, (8 + g) * 68 + 12 + t4); MMA16816(q3_0, q3_1, q3_2, q3_3, kb & 4294967295LL, kb >> 32, s1_0, s1_1, s1_2, s1_3); }
    { long long kb = LD(kk, (16 + g) * 68 + 12 + t4); MMA16816(q3_0, q3_1, q3_2, q3_3, kb & 4294967295LL, kb >> 32, s2_0, s2_1, s2_2, s2_3); }
    { long long kb = LD(kk, (24 + g) * 68 + 12 + t4); MMA16816(q3_0, q3_1, q3_2, q3_3, kb & 4294967295LL, kb >> 32, s3_0, s3_1, s3_2, s3_3); }
    { long long kb = LD(kk, (0 + g) * 68 + 16 + t4); MMA16816(q4_0, q4_1, q4_2, q4_3, kb & 4294967295LL, kb >> 32, s0_0, s0_1, s0_2, s0_3); }
    { long long kb = LD(kk, (8 + g) * 68 + 16 + t4); MMA16816(q4_0, q4_1, q4_2, q4_3, kb & 4294967295LL, kb >> 32, s1_0, s1_1, s1_2, s1_3); }
    { long long kb = LD(kk, (16 + g) * 68 + 16 + t4); MMA16816(q4_0, q4_1, q4_2, q4_3, kb & 4294967295LL, kb >> 32, s2_0, s2_1, s2_2, s2_3); }
    { long long kb = LD(kk, (24 + g) * 68 + 16 + t4); MMA16816(q4_0, q4_1, q4_2, q4_3, kb & 4294967295LL, kb >> 32, s3_0, s3_1, s3_2, s3_3); }
    { long long kb = LD(kk, (0 + g) * 68 + 20 + t4); MMA16816(q5_0, q5_1, q5_2, q5_3, kb & 4294967295LL, kb >> 32, s0_0, s0_1, s0_2, s0_3); }
    { long long kb = LD(kk, (8 + g) * 68 + 20 + t4); MMA16816(q5_0, q5_1, q5_2, q5_3, kb & 4294967295LL, kb >> 32, s1_0, s1_1, s1_2, s1_3); }
    { long long kb = LD(kk, (16 + g) * 68 + 20 + t4); MMA16816(q5_0, q5_1, q5_2, q5_3, kb & 4294967295LL, kb >> 32, s2_0, s2_1, s2_2, s2_3); }
    { long long kb = LD(kk, (24 + g) * 68 + 20 + t4); MMA16816(q5_0, q5_1, q5_2, q5_3, kb & 4294967295LL, kb >> 32, s3_0, s3_1, s3_2, s3_3); }
    { long long kb = LD(kk, (0 + g) * 68 + 24 + t4); MMA16816(q6_0, q6_1, q6_2, q6_3, kb & 4294967295LL, kb >> 32, s0_0, s0_1, s0_2, s0_3); }
    { long long kb = LD(kk, (8 + g) * 68 + 24 + t4); MMA16816(q6_0, q6_1, q6_2, q6_3, kb & 4294967295LL, kb >> 32, s1_0, s1_1, s1_2, s1_3); }
    { long long kb = LD(kk, (16 + g) * 68 + 24 + t4); MMA16816(q6_0, q6_1, q6_2, q6_3, kb & 4294967295LL, kb >> 32, s2_0, s2_1, s2_2, s2_3); }
    { long long kb = LD(kk, (24 + g) * 68 + 24 + t4); MMA16816(q6_0, q6_1, q6_2, q6_3, kb & 4294967295LL, kb >> 32, s3_0, s3_1, s3_2, s3_3); }
    { long long kb = LD(kk, (0 + g) * 68 + 28 + t4); MMA16816(q7_0, q7_1, q7_2, q7_3, kb & 4294967295LL, kb >> 32, s0_0, s0_1, s0_2, s0_3); }
    { long long kb = LD(kk, (8 + g) * 68 + 28 + t4); MMA16816(q7_0, q7_1, q7_2, q7_3, kb & 4294967295LL, kb >> 32, s1_0, s1_1, s1_2, s1_3); }
    { long long kb = LD(kk, (16 + g) * 68 + 28 + t4); MMA16816(q7_0, q7_1, q7_2, q7_3, kb & 4294967295LL, kb >> 32, s2_0, s2_1, s2_2, s2_3); }
    { long long kb = LD(kk, (24 + g) * 68 + 28 + t4); MMA16816(q7_0, q7_1, q7_2, q7_3, kb & 4294967295LL, kb >> 32, s3_0, s3_1, s3_2, s3_3); }
    { long long kb = LD(kk, (0 + g) * 68 + 32 + t4); MMA16816(q8_0, q8_1, q8_2, q8_3, kb & 4294967295LL, kb >> 32, s0_0, s0_1, s0_2, s0_3); }
    { long long kb = LD(kk, (8 + g) * 68 + 32 + t4); MMA16816(q8_0, q8_1, q8_2, q8_3, kb & 4294967295LL, kb >> 32, s1_0, s1_1, s1_2, s1_3); }
    { long long kb = LD(kk, (16 + g) * 68 + 32 + t4); MMA16816(q8_0, q8_1, q8_2, q8_3, kb & 4294967295LL, kb >> 32, s2_0, s2_1, s2_2, s2_3); }
    { long long kb = LD(kk, (24 + g) * 68 + 32 + t4); MMA16816(q8_0, q8_1, q8_2, q8_3, kb & 4294967295LL, kb >> 32, s3_0, s3_1, s3_2, s3_3); }
    { long long kb = LD(kk, (0 + g) * 68 + 36 + t4); MMA16816(q9_0, q9_1, q9_2, q9_3, kb & 4294967295LL, kb >> 32, s0_0, s0_1, s0_2, s0_3); }
    { long long kb = LD(kk, (8 + g) * 68 + 36 + t4); MMA16816(q9_0, q9_1, q9_2, q9_3, kb & 4294967295LL, kb >> 32, s1_0, s1_1, s1_2, s1_3); }
    { long long kb = LD(kk, (16 + g) * 68 + 36 + t4); MMA16816(q9_0, q9_1, q9_2, q9_3, kb & 4294967295LL, kb >> 32, s2_0, s2_1, s2_2, s2_3); }
    { long long kb = LD(kk, (24 + g) * 68 + 36 + t4); MMA16816(q9_0, q9_1, q9_2, q9_3, kb & 4294967295LL, kb >> 32, s3_0, s3_1, s3_2, s3_3); }
    { long long kb = LD(kk, (0 + g) * 68 + 40 + t4); MMA16816(q10_0, q10_1, q10_2, q10_3, kb & 4294967295LL, kb >> 32, s0_0, s0_1, s0_2, s0_3); }
    { long long kb = LD(kk, (8 + g) * 68 + 40 + t4); MMA16816(q10_0, q10_1, q10_2, q10_3, kb & 4294967295LL, kb >> 32, s1_0, s1_1, s1_2, s1_3); }
    { long long kb = LD(kk, (16 + g) * 68 + 40 + t4); MMA16816(q10_0, q10_1, q10_2, q10_3, kb & 4294967295LL, kb >> 32, s2_0, s2_1, s2_2, s2_3); }
    { long long kb = LD(kk, (24 + g) * 68 + 40 + t4); MMA16816(q10_0, q10_1, q10_2, q10_3, kb & 4294967295LL, kb >> 32, s3_0, s3_1, s3_2, s3_3); }
    { long long kb = LD(kk, (0 + g) * 68 + 44 + t4); MMA16816(q11_0, q11_1, q11_2, q11_3, kb & 4294967295LL, kb >> 32, s0_0, s0_1, s0_2, s0_3); }
    { long long kb = LD(kk, (8 + g) * 68 + 44 + t4); MMA16816(q11_0, q11_1, q11_2, q11_3, kb & 4294967295LL, kb >> 32, s1_0, s1_1, s1_2, s1_3); }
    { long long kb = LD(kk, (16 + g) * 68 + 44 + t4); MMA16816(q11_0, q11_1, q11_2, q11_3, kb & 4294967295LL, kb >> 32, s2_0, s2_1, s2_2, s2_3); }
    { long long kb = LD(kk, (24 + g) * 68 + 44 + t4); MMA16816(q11_0, q11_1, q11_2, q11_3, kb & 4294967295LL, kb >> 32, s3_0, s3_1, s3_2, s3_3); }
    { long long kb = LD(kk, (0 + g) * 68 + 48 + t4); MMA16816(q12_0, q12_1, q12_2, q12_3, kb & 4294967295LL, kb >> 32, s0_0, s0_1, s0_2, s0_3); }
    { long long kb = LD(kk, (8 + g) * 68 + 48 + t4); MMA16816(q12_0, q12_1, q12_2, q12_3, kb & 4294967295LL, kb >> 32, s1_0, s1_1, s1_2, s1_3); }
    { long long kb = LD(kk, (16 + g) * 68 + 48 + t4); MMA16816(q12_0, q12_1, q12_2, q12_3, kb & 4294967295LL, kb >> 32, s2_0, s2_1, s2_2, s2_3); }
    { long long kb = LD(kk, (24 + g) * 68 + 48 + t4); MMA16816(q12_0, q12_1, q12_2, q12_3, kb & 4294967295LL, kb >> 32, s3_0, s3_1, s3_2, s3_3); }
    { long long kb = LD(kk, (0 + g) * 68 + 52 + t4); MMA16816(q13_0, q13_1, q13_2, q13_3, kb & 4294967295LL, kb >> 32, s0_0, s0_1, s0_2, s0_3); }
    { long long kb = LD(kk, (8 + g) * 68 + 52 + t4); MMA16816(q13_0, q13_1, q13_2, q13_3, kb & 4294967295LL, kb >> 32, s1_0, s1_1, s1_2, s1_3); }
    { long long kb = LD(kk, (16 + g) * 68 + 52 + t4); MMA16816(q13_0, q13_1, q13_2, q13_3, kb & 4294967295LL, kb >> 32, s2_0, s2_1, s2_2, s2_3); }
    { long long kb = LD(kk, (24 + g) * 68 + 52 + t4); MMA16816(q13_0, q13_1, q13_2, q13_3, kb & 4294967295LL, kb >> 32, s3_0, s3_1, s3_2, s3_3); }
    { long long kb = LD(kk, (0 + g) * 68 + 56 + t4); MMA16816(q14_0, q14_1, q14_2, q14_3, kb & 4294967295LL, kb >> 32, s0_0, s0_1, s0_2, s0_3); }
    { long long kb = LD(kk, (8 + g) * 68 + 56 + t4); MMA16816(q14_0, q14_1, q14_2, q14_3, kb & 4294967295LL, kb >> 32, s1_0, s1_1, s1_2, s1_3); }
    { long long kb = LD(kk, (16 + g) * 68 + 56 + t4); MMA16816(q14_0, q14_1, q14_2, q14_3, kb & 4294967295LL, kb >> 32, s2_0, s2_1, s2_2, s2_3); }
    { long long kb = LD(kk, (24 + g) * 68 + 56 + t4); MMA16816(q14_0, q14_1, q14_2, q14_3, kb & 4294967295LL, kb >> 32, s3_0, s3_1, s3_2, s3_3); }
    { long long kb = LD(kk, (0 + g) * 68 + 60 + t4); MMA16816(q15_0, q15_1, q15_2, q15_3, kb & 4294967295LL, kb >> 32, s0_0, s0_1, s0_2, s0_3); }
    { long long kb = LD(kk, (8 + g) * 68 + 60 + t4); MMA16816(q15_0, q15_1, q15_2, q15_3, kb & 4294967295LL, kb >> 32, s1_0, s1_1, s1_2, s1_3); }
    { long long kb = LD(kk, (16 + g) * 68 + 60 + t4); MMA16816(q15_0, q15_1, q15_2, q15_3, kb & 4294967295LL, kb >> 32, s2_0, s2_1, s2_2, s2_3); }
    { long long kb = LD(kk, (24 + g) * 68 + 60 + t4); MMA16816(q15_0, q15_1, q15_2, q15_3, kb & 4294967295LL, kb >> 32, s3_0, s3_1, s3_2, s3_3); }
    { long long key = kt + 0 + 2 * t4 + 0; if (key >= nha || key < loa) { s0_0 = -1e30f; } }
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
    o0_0 *= ca; o0_1 *= ca; o0_2 *= cb; o0_3 *= cb;
    o1_0 *= ca; o1_1 *= ca; o1_2 *= cb; o1_3 *= cb;
    o2_0 *= ca; o2_1 *= ca; o2_2 *= cb; o2_3 *= cb;
    o3_0 *= ca; o3_1 *= ca; o3_2 *= cb; o3_3 *= cb;
    o4_0 *= ca; o4_1 *= ca; o4_2 *= cb; o4_3 *= cb;
    o5_0 *= ca; o5_1 *= ca; o5_2 *= cb; o5_3 *= cb;
    o6_0 *= ca; o6_1 *= ca; o6_2 *= cb; o6_3 *= cb;
    o7_0 *= ca; o7_1 *= ca; o7_2 *= cb; o7_3 *= cb;
    o8_0 *= ca; o8_1 *= ca; o8_2 *= cb; o8_3 *= cb;
    o9_0 *= ca; o9_1 *= ca; o9_2 *= cb; o9_3 *= cb;
    o10_0 *= ca; o10_1 *= ca; o10_2 *= cb; o10_3 *= cb;
    o11_0 *= ca; o11_1 *= ca; o11_2 *= cb; o11_3 *= cb;
    o12_0 *= ca; o12_1 *= ca; o12_2 *= cb; o12_3 *= cb;
    o13_0 *= ca; o13_1 *= ca; o13_2 *= cb; o13_3 *= cb;
    o14_0 *= ca; o14_1 *= ca; o14_2 *= cb; o14_3 *= cb;
    o15_0 *= ca; o15_1 *= ca; o15_2 *= cb; o15_3 *= cb;
    o16_0 *= ca; o16_1 *= ca; o16_2 *= cb; o16_3 *= cb;
    o17_0 *= ca; o17_1 *= ca; o17_2 *= cb; o17_3 *= cb;
    o18_0 *= ca; o18_1 *= ca; o18_2 *= cb; o18_3 *= cb;
    o19_0 *= ca; o19_1 *= ca; o19_2 *= cb; o19_3 *= cb;
    o20_0 *= ca; o20_1 *= ca; o20_2 *= cb; o20_3 *= cb;
    o21_0 *= ca; o21_1 *= ca; o21_2 *= cb; o21_3 *= cb;
    o22_0 *= ca; o22_1 *= ca; o22_2 *= cb; o22_3 *= cb;
    o23_0 *= ca; o23_1 *= ca; o23_2 *= cb; o23_3 *= cb;
    o24_0 *= ca; o24_1 *= ca; o24_2 *= cb; o24_3 *= cb;
    o25_0 *= ca; o25_1 *= ca; o25_2 *= cb; o25_3 *= cb;
    o26_0 *= ca; o26_1 *= ca; o26_2 *= cb; o26_3 *= cb;
    o27_0 *= ca; o27_1 *= ca; o27_2 *= cb; o27_3 *= cb;
    o28_0 *= ca; o28_1 *= ca; o28_2 *= cb; o28_3 *= cb;
    o29_0 *= ca; o29_1 *= ca; o29_2 *= cb; o29_3 *= cb;
    o30_0 *= ca; o30_1 *= ca; o30_2 *= cb; o30_3 *= cb;
    o31_0 *= ca; o31_1 *= ca; o31_2 *= cb; o31_3 *= cb;
    unsigned int p0_0 = HPACK2(s0_0, s0_1);
    unsigned int p0_1 = HPACK2(s0_2, s0_3);
    unsigned int p0_2 = HPACK2(s1_0, s1_1);
    unsigned int p0_3 = HPACK2(s1_2, s1_3);
    { long long vb = LD(vt, (0 + g) * 12 + 0 + t4); MMA16816(p0_0, p0_1, p0_2, p0_3, vb & 4294967295LL, vb >> 32, o0_0, o0_1, o0_2, o0_3); }
    { long long vb = LD(vt, (8 + g) * 12 + 0 + t4); MMA16816(p0_0, p0_1, p0_2, p0_3, vb & 4294967295LL, vb >> 32, o1_0, o1_1, o1_2, o1_3); }
    { long long vb = LD(vt, (16 + g) * 12 + 0 + t4); MMA16816(p0_0, p0_1, p0_2, p0_3, vb & 4294967295LL, vb >> 32, o2_0, o2_1, o2_2, o2_3); }
    { long long vb = LD(vt, (24 + g) * 12 + 0 + t4); MMA16816(p0_0, p0_1, p0_2, p0_3, vb & 4294967295LL, vb >> 32, o3_0, o3_1, o3_2, o3_3); }
    { long long vb = LD(vt, (32 + g) * 12 + 0 + t4); MMA16816(p0_0, p0_1, p0_2, p0_3, vb & 4294967295LL, vb >> 32, o4_0, o4_1, o4_2, o4_3); }
    { long long vb = LD(vt, (40 + g) * 12 + 0 + t4); MMA16816(p0_0, p0_1, p0_2, p0_3, vb & 4294967295LL, vb >> 32, o5_0, o5_1, o5_2, o5_3); }
    { long long vb = LD(vt, (48 + g) * 12 + 0 + t4); MMA16816(p0_0, p0_1, p0_2, p0_3, vb & 4294967295LL, vb >> 32, o6_0, o6_1, o6_2, o6_3); }
    { long long vb = LD(vt, (56 + g) * 12 + 0 + t4); MMA16816(p0_0, p0_1, p0_2, p0_3, vb & 4294967295LL, vb >> 32, o7_0, o7_1, o7_2, o7_3); }
    { long long vb = LD(vt, (64 + g) * 12 + 0 + t4); MMA16816(p0_0, p0_1, p0_2, p0_3, vb & 4294967295LL, vb >> 32, o8_0, o8_1, o8_2, o8_3); }
    { long long vb = LD(vt, (72 + g) * 12 + 0 + t4); MMA16816(p0_0, p0_1, p0_2, p0_3, vb & 4294967295LL, vb >> 32, o9_0, o9_1, o9_2, o9_3); }
    { long long vb = LD(vt, (80 + g) * 12 + 0 + t4); MMA16816(p0_0, p0_1, p0_2, p0_3, vb & 4294967295LL, vb >> 32, o10_0, o10_1, o10_2, o10_3); }
    { long long vb = LD(vt, (88 + g) * 12 + 0 + t4); MMA16816(p0_0, p0_1, p0_2, p0_3, vb & 4294967295LL, vb >> 32, o11_0, o11_1, o11_2, o11_3); }
    { long long vb = LD(vt, (96 + g) * 12 + 0 + t4); MMA16816(p0_0, p0_1, p0_2, p0_3, vb & 4294967295LL, vb >> 32, o12_0, o12_1, o12_2, o12_3); }
    { long long vb = LD(vt, (104 + g) * 12 + 0 + t4); MMA16816(p0_0, p0_1, p0_2, p0_3, vb & 4294967295LL, vb >> 32, o13_0, o13_1, o13_2, o13_3); }
    { long long vb = LD(vt, (112 + g) * 12 + 0 + t4); MMA16816(p0_0, p0_1, p0_2, p0_3, vb & 4294967295LL, vb >> 32, o14_0, o14_1, o14_2, o14_3); }
    { long long vb = LD(vt, (120 + g) * 12 + 0 + t4); MMA16816(p0_0, p0_1, p0_2, p0_3, vb & 4294967295LL, vb >> 32, o15_0, o15_1, o15_2, o15_3); }
    { long long vb = LD(vt, (128 + g) * 12 + 0 + t4); MMA16816(p0_0, p0_1, p0_2, p0_3, vb & 4294967295LL, vb >> 32, o16_0, o16_1, o16_2, o16_3); }
    { long long vb = LD(vt, (136 + g) * 12 + 0 + t4); MMA16816(p0_0, p0_1, p0_2, p0_3, vb & 4294967295LL, vb >> 32, o17_0, o17_1, o17_2, o17_3); }
    { long long vb = LD(vt, (144 + g) * 12 + 0 + t4); MMA16816(p0_0, p0_1, p0_2, p0_3, vb & 4294967295LL, vb >> 32, o18_0, o18_1, o18_2, o18_3); }
    { long long vb = LD(vt, (152 + g) * 12 + 0 + t4); MMA16816(p0_0, p0_1, p0_2, p0_3, vb & 4294967295LL, vb >> 32, o19_0, o19_1, o19_2, o19_3); }
    { long long vb = LD(vt, (160 + g) * 12 + 0 + t4); MMA16816(p0_0, p0_1, p0_2, p0_3, vb & 4294967295LL, vb >> 32, o20_0, o20_1, o20_2, o20_3); }
    { long long vb = LD(vt, (168 + g) * 12 + 0 + t4); MMA16816(p0_0, p0_1, p0_2, p0_3, vb & 4294967295LL, vb >> 32, o21_0, o21_1, o21_2, o21_3); }
    { long long vb = LD(vt, (176 + g) * 12 + 0 + t4); MMA16816(p0_0, p0_1, p0_2, p0_3, vb & 4294967295LL, vb >> 32, o22_0, o22_1, o22_2, o22_3); }
    { long long vb = LD(vt, (184 + g) * 12 + 0 + t4); MMA16816(p0_0, p0_1, p0_2, p0_3, vb & 4294967295LL, vb >> 32, o23_0, o23_1, o23_2, o23_3); }
    { long long vb = LD(vt, (192 + g) * 12 + 0 + t4); MMA16816(p0_0, p0_1, p0_2, p0_3, vb & 4294967295LL, vb >> 32, o24_0, o24_1, o24_2, o24_3); }
    { long long vb = LD(vt, (200 + g) * 12 + 0 + t4); MMA16816(p0_0, p0_1, p0_2, p0_3, vb & 4294967295LL, vb >> 32, o25_0, o25_1, o25_2, o25_3); }
    { long long vb = LD(vt, (208 + g) * 12 + 0 + t4); MMA16816(p0_0, p0_1, p0_2, p0_3, vb & 4294967295LL, vb >> 32, o26_0, o26_1, o26_2, o26_3); }
    { long long vb = LD(vt, (216 + g) * 12 + 0 + t4); MMA16816(p0_0, p0_1, p0_2, p0_3, vb & 4294967295LL, vb >> 32, o27_0, o27_1, o27_2, o27_3); }
    { long long vb = LD(vt, (224 + g) * 12 + 0 + t4); MMA16816(p0_0, p0_1, p0_2, p0_3, vb & 4294967295LL, vb >> 32, o28_0, o28_1, o28_2, o28_3); }
    { long long vb = LD(vt, (232 + g) * 12 + 0 + t4); MMA16816(p0_0, p0_1, p0_2, p0_3, vb & 4294967295LL, vb >> 32, o29_0, o29_1, o29_2, o29_3); }
    { long long vb = LD(vt, (240 + g) * 12 + 0 + t4); MMA16816(p0_0, p0_1, p0_2, p0_3, vb & 4294967295LL, vb >> 32, o30_0, o30_1, o30_2, o30_3); }
    { long long vb = LD(vt, (248 + g) * 12 + 0 + t4); MMA16816(p0_0, p0_1, p0_2, p0_3, vb & 4294967295LL, vb >> 32, o31_0, o31_1, o31_2, o31_3); }
    unsigned int p1_0 = HPACK2(s2_0, s2_1);
    unsigned int p1_1 = HPACK2(s2_2, s2_3);
    unsigned int p1_2 = HPACK2(s3_0, s3_1);
    unsigned int p1_3 = HPACK2(s3_2, s3_3);
    { long long vb = LD(vt, (0 + g) * 12 + 4 + t4); MMA16816(p1_0, p1_1, p1_2, p1_3, vb & 4294967295LL, vb >> 32, o0_0, o0_1, o0_2, o0_3); }
    { long long vb = LD(vt, (8 + g) * 12 + 4 + t4); MMA16816(p1_0, p1_1, p1_2, p1_3, vb & 4294967295LL, vb >> 32, o1_0, o1_1, o1_2, o1_3); }
    { long long vb = LD(vt, (16 + g) * 12 + 4 + t4); MMA16816(p1_0, p1_1, p1_2, p1_3, vb & 4294967295LL, vb >> 32, o2_0, o2_1, o2_2, o2_3); }
    { long long vb = LD(vt, (24 + g) * 12 + 4 + t4); MMA16816(p1_0, p1_1, p1_2, p1_3, vb & 4294967295LL, vb >> 32, o3_0, o3_1, o3_2, o3_3); }
    { long long vb = LD(vt, (32 + g) * 12 + 4 + t4); MMA16816(p1_0, p1_1, p1_2, p1_3, vb & 4294967295LL, vb >> 32, o4_0, o4_1, o4_2, o4_3); }
    { long long vb = LD(vt, (40 + g) * 12 + 4 + t4); MMA16816(p1_0, p1_1, p1_2, p1_3, vb & 4294967295LL, vb >> 32, o5_0, o5_1, o5_2, o5_3); }
    { long long vb = LD(vt, (48 + g) * 12 + 4 + t4); MMA16816(p1_0, p1_1, p1_2, p1_3, vb & 4294967295LL, vb >> 32, o6_0, o6_1, o6_2, o6_3); }
    { long long vb = LD(vt, (56 + g) * 12 + 4 + t4); MMA16816(p1_0, p1_1, p1_2, p1_3, vb & 4294967295LL, vb >> 32, o7_0, o7_1, o7_2, o7_3); }
    { long long vb = LD(vt, (64 + g) * 12 + 4 + t4); MMA16816(p1_0, p1_1, p1_2, p1_3, vb & 4294967295LL, vb >> 32, o8_0, o8_1, o8_2, o8_3); }
    { long long vb = LD(vt, (72 + g) * 12 + 4 + t4); MMA16816(p1_0, p1_1, p1_2, p1_3, vb & 4294967295LL, vb >> 32, o9_0, o9_1, o9_2, o9_3); }
    { long long vb = LD(vt, (80 + g) * 12 + 4 + t4); MMA16816(p1_0, p1_1, p1_2, p1_3, vb & 4294967295LL, vb >> 32, o10_0, o10_1, o10_2, o10_3); }
    { long long vb = LD(vt, (88 + g) * 12 + 4 + t4); MMA16816(p1_0, p1_1, p1_2, p1_3, vb & 4294967295LL, vb >> 32, o11_0, o11_1, o11_2, o11_3); }
    { long long vb = LD(vt, (96 + g) * 12 + 4 + t4); MMA16816(p1_0, p1_1, p1_2, p1_3, vb & 4294967295LL, vb >> 32, o12_0, o12_1, o12_2, o12_3); }
    { long long vb = LD(vt, (104 + g) * 12 + 4 + t4); MMA16816(p1_0, p1_1, p1_2, p1_3, vb & 4294967295LL, vb >> 32, o13_0, o13_1, o13_2, o13_3); }
    { long long vb = LD(vt, (112 + g) * 12 + 4 + t4); MMA16816(p1_0, p1_1, p1_2, p1_3, vb & 4294967295LL, vb >> 32, o14_0, o14_1, o14_2, o14_3); }
    { long long vb = LD(vt, (120 + g) * 12 + 4 + t4); MMA16816(p1_0, p1_1, p1_2, p1_3, vb & 4294967295LL, vb >> 32, o15_0, o15_1, o15_2, o15_3); }
    { long long vb = LD(vt, (128 + g) * 12 + 4 + t4); MMA16816(p1_0, p1_1, p1_2, p1_3, vb & 4294967295LL, vb >> 32, o16_0, o16_1, o16_2, o16_3); }
    { long long vb = LD(vt, (136 + g) * 12 + 4 + t4); MMA16816(p1_0, p1_1, p1_2, p1_3, vb & 4294967295LL, vb >> 32, o17_0, o17_1, o17_2, o17_3); }
    { long long vb = LD(vt, (144 + g) * 12 + 4 + t4); MMA16816(p1_0, p1_1, p1_2, p1_3, vb & 4294967295LL, vb >> 32, o18_0, o18_1, o18_2, o18_3); }
    { long long vb = LD(vt, (152 + g) * 12 + 4 + t4); MMA16816(p1_0, p1_1, p1_2, p1_3, vb & 4294967295LL, vb >> 32, o19_0, o19_1, o19_2, o19_3); }
    { long long vb = LD(vt, (160 + g) * 12 + 4 + t4); MMA16816(p1_0, p1_1, p1_2, p1_3, vb & 4294967295LL, vb >> 32, o20_0, o20_1, o20_2, o20_3); }
    { long long vb = LD(vt, (168 + g) * 12 + 4 + t4); MMA16816(p1_0, p1_1, p1_2, p1_3, vb & 4294967295LL, vb >> 32, o21_0, o21_1, o21_2, o21_3); }
    { long long vb = LD(vt, (176 + g) * 12 + 4 + t4); MMA16816(p1_0, p1_1, p1_2, p1_3, vb & 4294967295LL, vb >> 32, o22_0, o22_1, o22_2, o22_3); }
    { long long vb = LD(vt, (184 + g) * 12 + 4 + t4); MMA16816(p1_0, p1_1, p1_2, p1_3, vb & 4294967295LL, vb >> 32, o23_0, o23_1, o23_2, o23_3); }
    { long long vb = LD(vt, (192 + g) * 12 + 4 + t4); MMA16816(p1_0, p1_1, p1_2, p1_3, vb & 4294967295LL, vb >> 32, o24_0, o24_1, o24_2, o24_3); }
    { long long vb = LD(vt, (200 + g) * 12 + 4 + t4); MMA16816(p1_0, p1_1, p1_2, p1_3, vb & 4294967295LL, vb >> 32, o25_0, o25_1, o25_2, o25_3); }
    { long long vb = LD(vt, (208 + g) * 12 + 4 + t4); MMA16816(p1_0, p1_1, p1_2, p1_3, vb & 4294967295LL, vb >> 32, o26_0, o26_1, o26_2, o26_3); }
    { long long vb = LD(vt, (216 + g) * 12 + 4 + t4); MMA16816(p1_0, p1_1, p1_2, p1_3, vb & 4294967295LL, vb >> 32, o27_0, o27_1, o27_2, o27_3); }
    { long long vb = LD(vt, (224 + g) * 12 + 4 + t4); MMA16816(p1_0, p1_1, p1_2, p1_3, vb & 4294967295LL, vb >> 32, o28_0, o28_1, o28_2, o28_3); }
    { long long vb = LD(vt, (232 + g) * 12 + 4 + t4); MMA16816(p1_0, p1_1, p1_2, p1_3, vb & 4294967295LL, vb >> 32, o29_0, o29_1, o29_2, o29_3); }
    { long long vb = LD(vt, (240 + g) * 12 + 4 + t4); MMA16816(p1_0, p1_1, p1_2, p1_3, vb & 4294967295LL, vb >> 32, o30_0, o30_1, o30_2, o30_3); }
    { long long vb = LD(vt, (248 + g) * 12 + 4 + t4); MMA16816(p1_0, p1_1, p1_2, p1_3, vb & 4294967295LL, vb >> 32, o31_0, o31_1, o31_2, o31_3); }
}
float ia = sa > 0.0f ? 1.0f / sa : 0.0f;
float ib = sb > 0.0f ? 1.0f / sb : 0.0f;
long long oa = ((la ? pa : 0) * nh + kh * gq + j) * 256;
long long ob = ((lb ? pb : 0) * nh + kh * gq + j) * 256;
if (la) { ST(out, oa + 0 + 2 * t4, o0_0 * ia); ST(out, oa + 0 + 2 * t4 + 1, o0_1 * ia); }
if (lb) { ST(out, ob + 0 + 2 * t4, o0_2 * ib); ST(out, ob + 0 + 2 * t4 + 1, o0_3 * ib); }
if (la) { ST(out, oa + 8 + 2 * t4, o1_0 * ia); ST(out, oa + 8 + 2 * t4 + 1, o1_1 * ia); }
if (lb) { ST(out, ob + 8 + 2 * t4, o1_2 * ib); ST(out, ob + 8 + 2 * t4 + 1, o1_3 * ib); }
if (la) { ST(out, oa + 16 + 2 * t4, o2_0 * ia); ST(out, oa + 16 + 2 * t4 + 1, o2_1 * ia); }
if (lb) { ST(out, ob + 16 + 2 * t4, o2_2 * ib); ST(out, ob + 16 + 2 * t4 + 1, o2_3 * ib); }
if (la) { ST(out, oa + 24 + 2 * t4, o3_0 * ia); ST(out, oa + 24 + 2 * t4 + 1, o3_1 * ia); }
if (lb) { ST(out, ob + 24 + 2 * t4, o3_2 * ib); ST(out, ob + 24 + 2 * t4 + 1, o3_3 * ib); }
if (la) { ST(out, oa + 32 + 2 * t4, o4_0 * ia); ST(out, oa + 32 + 2 * t4 + 1, o4_1 * ia); }
if (lb) { ST(out, ob + 32 + 2 * t4, o4_2 * ib); ST(out, ob + 32 + 2 * t4 + 1, o4_3 * ib); }
if (la) { ST(out, oa + 40 + 2 * t4, o5_0 * ia); ST(out, oa + 40 + 2 * t4 + 1, o5_1 * ia); }
if (lb) { ST(out, ob + 40 + 2 * t4, o5_2 * ib); ST(out, ob + 40 + 2 * t4 + 1, o5_3 * ib); }
if (la) { ST(out, oa + 48 + 2 * t4, o6_0 * ia); ST(out, oa + 48 + 2 * t4 + 1, o6_1 * ia); }
if (lb) { ST(out, ob + 48 + 2 * t4, o6_2 * ib); ST(out, ob + 48 + 2 * t4 + 1, o6_3 * ib); }
if (la) { ST(out, oa + 56 + 2 * t4, o7_0 * ia); ST(out, oa + 56 + 2 * t4 + 1, o7_1 * ia); }
if (lb) { ST(out, ob + 56 + 2 * t4, o7_2 * ib); ST(out, ob + 56 + 2 * t4 + 1, o7_3 * ib); }
if (la) { ST(out, oa + 64 + 2 * t4, o8_0 * ia); ST(out, oa + 64 + 2 * t4 + 1, o8_1 * ia); }
if (lb) { ST(out, ob + 64 + 2 * t4, o8_2 * ib); ST(out, ob + 64 + 2 * t4 + 1, o8_3 * ib); }
if (la) { ST(out, oa + 72 + 2 * t4, o9_0 * ia); ST(out, oa + 72 + 2 * t4 + 1, o9_1 * ia); }
if (lb) { ST(out, ob + 72 + 2 * t4, o9_2 * ib); ST(out, ob + 72 + 2 * t4 + 1, o9_3 * ib); }
if (la) { ST(out, oa + 80 + 2 * t4, o10_0 * ia); ST(out, oa + 80 + 2 * t4 + 1, o10_1 * ia); }
if (lb) { ST(out, ob + 80 + 2 * t4, o10_2 * ib); ST(out, ob + 80 + 2 * t4 + 1, o10_3 * ib); }
if (la) { ST(out, oa + 88 + 2 * t4, o11_0 * ia); ST(out, oa + 88 + 2 * t4 + 1, o11_1 * ia); }
if (lb) { ST(out, ob + 88 + 2 * t4, o11_2 * ib); ST(out, ob + 88 + 2 * t4 + 1, o11_3 * ib); }
if (la) { ST(out, oa + 96 + 2 * t4, o12_0 * ia); ST(out, oa + 96 + 2 * t4 + 1, o12_1 * ia); }
if (lb) { ST(out, ob + 96 + 2 * t4, o12_2 * ib); ST(out, ob + 96 + 2 * t4 + 1, o12_3 * ib); }
if (la) { ST(out, oa + 104 + 2 * t4, o13_0 * ia); ST(out, oa + 104 + 2 * t4 + 1, o13_1 * ia); }
if (lb) { ST(out, ob + 104 + 2 * t4, o13_2 * ib); ST(out, ob + 104 + 2 * t4 + 1, o13_3 * ib); }
if (la) { ST(out, oa + 112 + 2 * t4, o14_0 * ia); ST(out, oa + 112 + 2 * t4 + 1, o14_1 * ia); }
if (lb) { ST(out, ob + 112 + 2 * t4, o14_2 * ib); ST(out, ob + 112 + 2 * t4 + 1, o14_3 * ib); }
if (la) { ST(out, oa + 120 + 2 * t4, o15_0 * ia); ST(out, oa + 120 + 2 * t4 + 1, o15_1 * ia); }
if (lb) { ST(out, ob + 120 + 2 * t4, o15_2 * ib); ST(out, ob + 120 + 2 * t4 + 1, o15_3 * ib); }
if (la) { ST(out, oa + 128 + 2 * t4, o16_0 * ia); ST(out, oa + 128 + 2 * t4 + 1, o16_1 * ia); }
if (lb) { ST(out, ob + 128 + 2 * t4, o16_2 * ib); ST(out, ob + 128 + 2 * t4 + 1, o16_3 * ib); }
if (la) { ST(out, oa + 136 + 2 * t4, o17_0 * ia); ST(out, oa + 136 + 2 * t4 + 1, o17_1 * ia); }
if (lb) { ST(out, ob + 136 + 2 * t4, o17_2 * ib); ST(out, ob + 136 + 2 * t4 + 1, o17_3 * ib); }
if (la) { ST(out, oa + 144 + 2 * t4, o18_0 * ia); ST(out, oa + 144 + 2 * t4 + 1, o18_1 * ia); }
if (lb) { ST(out, ob + 144 + 2 * t4, o18_2 * ib); ST(out, ob + 144 + 2 * t4 + 1, o18_3 * ib); }
if (la) { ST(out, oa + 152 + 2 * t4, o19_0 * ia); ST(out, oa + 152 + 2 * t4 + 1, o19_1 * ia); }
if (lb) { ST(out, ob + 152 + 2 * t4, o19_2 * ib); ST(out, ob + 152 + 2 * t4 + 1, o19_3 * ib); }
if (la) { ST(out, oa + 160 + 2 * t4, o20_0 * ia); ST(out, oa + 160 + 2 * t4 + 1, o20_1 * ia); }
if (lb) { ST(out, ob + 160 + 2 * t4, o20_2 * ib); ST(out, ob + 160 + 2 * t4 + 1, o20_3 * ib); }
if (la) { ST(out, oa + 168 + 2 * t4, o21_0 * ia); ST(out, oa + 168 + 2 * t4 + 1, o21_1 * ia); }
if (lb) { ST(out, ob + 168 + 2 * t4, o21_2 * ib); ST(out, ob + 168 + 2 * t4 + 1, o21_3 * ib); }
if (la) { ST(out, oa + 176 + 2 * t4, o22_0 * ia); ST(out, oa + 176 + 2 * t4 + 1, o22_1 * ia); }
if (lb) { ST(out, ob + 176 + 2 * t4, o22_2 * ib); ST(out, ob + 176 + 2 * t4 + 1, o22_3 * ib); }
if (la) { ST(out, oa + 184 + 2 * t4, o23_0 * ia); ST(out, oa + 184 + 2 * t4 + 1, o23_1 * ia); }
if (lb) { ST(out, ob + 184 + 2 * t4, o23_2 * ib); ST(out, ob + 184 + 2 * t4 + 1, o23_3 * ib); }
if (la) { ST(out, oa + 192 + 2 * t4, o24_0 * ia); ST(out, oa + 192 + 2 * t4 + 1, o24_1 * ia); }
if (lb) { ST(out, ob + 192 + 2 * t4, o24_2 * ib); ST(out, ob + 192 + 2 * t4 + 1, o24_3 * ib); }
if (la) { ST(out, oa + 200 + 2 * t4, o25_0 * ia); ST(out, oa + 200 + 2 * t4 + 1, o25_1 * ia); }
if (lb) { ST(out, ob + 200 + 2 * t4, o25_2 * ib); ST(out, ob + 200 + 2 * t4 + 1, o25_3 * ib); }
if (la) { ST(out, oa + 208 + 2 * t4, o26_0 * ia); ST(out, oa + 208 + 2 * t4 + 1, o26_1 * ia); }
if (lb) { ST(out, ob + 208 + 2 * t4, o26_2 * ib); ST(out, ob + 208 + 2 * t4 + 1, o26_3 * ib); }
if (la) { ST(out, oa + 216 + 2 * t4, o27_0 * ia); ST(out, oa + 216 + 2 * t4 + 1, o27_1 * ia); }
if (lb) { ST(out, ob + 216 + 2 * t4, o27_2 * ib); ST(out, ob + 216 + 2 * t4 + 1, o27_3 * ib); }
if (la) { ST(out, oa + 224 + 2 * t4, o28_0 * ia); ST(out, oa + 224 + 2 * t4 + 1, o28_1 * ia); }
if (lb) { ST(out, ob + 224 + 2 * t4, o28_2 * ib); ST(out, ob + 224 + 2 * t4 + 1, o28_3 * ib); }
if (la) { ST(out, oa + 232 + 2 * t4, o29_0 * ia); ST(out, oa + 232 + 2 * t4 + 1, o29_1 * ia); }
if (lb) { ST(out, ob + 232 + 2 * t4, o29_2 * ib); ST(out, ob + 232 + 2 * t4 + 1, o29_3 * ib); }
if (la) { ST(out, oa + 240 + 2 * t4, o30_0 * ia); ST(out, oa + 240 + 2 * t4 + 1, o30_1 * ia); }
if (lb) { ST(out, ob + 240 + 2 * t4, o30_2 * ib); ST(out, ob + 240 + 2 * t4 + 1, o30_3 * ib); }
if (la) { ST(out, oa + 248 + 2 * t4, o31_0 * ia); ST(out, oa + 248 + 2 * t4 + 1, o31_1 * ia); }
if (lb) { ST(out, ob + 248 + 2 * t4, o31_2 * ib); ST(out, ob + 248 + 2 * t4 + 1, o31_3 * ib); }
`

: s FA_TC_F16 `SHARED_L(kk, 2176);
SHARED_L(vt, 3072);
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
long long kvdim = nkv * 256;
long long ngr = kvdim / 32;
long long pa = qt * 16 + g;
long long pb = pa + 8;
bool la = pa < batch;
bool lb = pb < batch;
long long qa = ((la ? pa : 0) * nh + kh * gq + j) * 256;
long long qb = ((lb ? pb : 0) * nh + kh * gq + j) * 256;
float qs = (float)qscale;
unsigned int q0_0 = la ? HPACK2(LD(q, qa + 0 + 2 * t4) * qs, LD(q, qa + 1 + 2 * t4) * qs) : 0u;
unsigned int q0_1 = lb ? HPACK2(LD(q, qb + 0 + 2 * t4) * qs, LD(q, qb + 1 + 2 * t4) * qs) : 0u;
unsigned int q0_2 = la ? HPACK2(LD(q, qa + 8 + 2 * t4) * qs, LD(q, qa + 9 + 2 * t4) * qs) : 0u;
unsigned int q0_3 = lb ? HPACK2(LD(q, qb + 8 + 2 * t4) * qs, LD(q, qb + 9 + 2 * t4) * qs) : 0u;
unsigned int q1_0 = la ? HPACK2(LD(q, qa + 16 + 2 * t4) * qs, LD(q, qa + 17 + 2 * t4) * qs) : 0u;
unsigned int q1_1 = lb ? HPACK2(LD(q, qb + 16 + 2 * t4) * qs, LD(q, qb + 17 + 2 * t4) * qs) : 0u;
unsigned int q1_2 = la ? HPACK2(LD(q, qa + 24 + 2 * t4) * qs, LD(q, qa + 25 + 2 * t4) * qs) : 0u;
unsigned int q1_3 = lb ? HPACK2(LD(q, qb + 24 + 2 * t4) * qs, LD(q, qb + 25 + 2 * t4) * qs) : 0u;
unsigned int q2_0 = la ? HPACK2(LD(q, qa + 32 + 2 * t4) * qs, LD(q, qa + 33 + 2 * t4) * qs) : 0u;
unsigned int q2_1 = lb ? HPACK2(LD(q, qb + 32 + 2 * t4) * qs, LD(q, qb + 33 + 2 * t4) * qs) : 0u;
unsigned int q2_2 = la ? HPACK2(LD(q, qa + 40 + 2 * t4) * qs, LD(q, qa + 41 + 2 * t4) * qs) : 0u;
unsigned int q2_3 = lb ? HPACK2(LD(q, qb + 40 + 2 * t4) * qs, LD(q, qb + 41 + 2 * t4) * qs) : 0u;
unsigned int q3_0 = la ? HPACK2(LD(q, qa + 48 + 2 * t4) * qs, LD(q, qa + 49 + 2 * t4) * qs) : 0u;
unsigned int q3_1 = lb ? HPACK2(LD(q, qb + 48 + 2 * t4) * qs, LD(q, qb + 49 + 2 * t4) * qs) : 0u;
unsigned int q3_2 = la ? HPACK2(LD(q, qa + 56 + 2 * t4) * qs, LD(q, qa + 57 + 2 * t4) * qs) : 0u;
unsigned int q3_3 = lb ? HPACK2(LD(q, qb + 56 + 2 * t4) * qs, LD(q, qb + 57 + 2 * t4) * qs) : 0u;
unsigned int q4_0 = la ? HPACK2(LD(q, qa + 64 + 2 * t4) * qs, LD(q, qa + 65 + 2 * t4) * qs) : 0u;
unsigned int q4_1 = lb ? HPACK2(LD(q, qb + 64 + 2 * t4) * qs, LD(q, qb + 65 + 2 * t4) * qs) : 0u;
unsigned int q4_2 = la ? HPACK2(LD(q, qa + 72 + 2 * t4) * qs, LD(q, qa + 73 + 2 * t4) * qs) : 0u;
unsigned int q4_3 = lb ? HPACK2(LD(q, qb + 72 + 2 * t4) * qs, LD(q, qb + 73 + 2 * t4) * qs) : 0u;
unsigned int q5_0 = la ? HPACK2(LD(q, qa + 80 + 2 * t4) * qs, LD(q, qa + 81 + 2 * t4) * qs) : 0u;
unsigned int q5_1 = lb ? HPACK2(LD(q, qb + 80 + 2 * t4) * qs, LD(q, qb + 81 + 2 * t4) * qs) : 0u;
unsigned int q5_2 = la ? HPACK2(LD(q, qa + 88 + 2 * t4) * qs, LD(q, qa + 89 + 2 * t4) * qs) : 0u;
unsigned int q5_3 = lb ? HPACK2(LD(q, qb + 88 + 2 * t4) * qs, LD(q, qb + 89 + 2 * t4) * qs) : 0u;
unsigned int q6_0 = la ? HPACK2(LD(q, qa + 96 + 2 * t4) * qs, LD(q, qa + 97 + 2 * t4) * qs) : 0u;
unsigned int q6_1 = lb ? HPACK2(LD(q, qb + 96 + 2 * t4) * qs, LD(q, qb + 97 + 2 * t4) * qs) : 0u;
unsigned int q6_2 = la ? HPACK2(LD(q, qa + 104 + 2 * t4) * qs, LD(q, qa + 105 + 2 * t4) * qs) : 0u;
unsigned int q6_3 = lb ? HPACK2(LD(q, qb + 104 + 2 * t4) * qs, LD(q, qb + 105 + 2 * t4) * qs) : 0u;
unsigned int q7_0 = la ? HPACK2(LD(q, qa + 112 + 2 * t4) * qs, LD(q, qa + 113 + 2 * t4) * qs) : 0u;
unsigned int q7_1 = lb ? HPACK2(LD(q, qb + 112 + 2 * t4) * qs, LD(q, qb + 113 + 2 * t4) * qs) : 0u;
unsigned int q7_2 = la ? HPACK2(LD(q, qa + 120 + 2 * t4) * qs, LD(q, qa + 121 + 2 * t4) * qs) : 0u;
unsigned int q7_3 = lb ? HPACK2(LD(q, qb + 120 + 2 * t4) * qs, LD(q, qb + 121 + 2 * t4) * qs) : 0u;
unsigned int q8_0 = la ? HPACK2(LD(q, qa + 128 + 2 * t4) * qs, LD(q, qa + 129 + 2 * t4) * qs) : 0u;
unsigned int q8_1 = lb ? HPACK2(LD(q, qb + 128 + 2 * t4) * qs, LD(q, qb + 129 + 2 * t4) * qs) : 0u;
unsigned int q8_2 = la ? HPACK2(LD(q, qa + 136 + 2 * t4) * qs, LD(q, qa + 137 + 2 * t4) * qs) : 0u;
unsigned int q8_3 = lb ? HPACK2(LD(q, qb + 136 + 2 * t4) * qs, LD(q, qb + 137 + 2 * t4) * qs) : 0u;
unsigned int q9_0 = la ? HPACK2(LD(q, qa + 144 + 2 * t4) * qs, LD(q, qa + 145 + 2 * t4) * qs) : 0u;
unsigned int q9_1 = lb ? HPACK2(LD(q, qb + 144 + 2 * t4) * qs, LD(q, qb + 145 + 2 * t4) * qs) : 0u;
unsigned int q9_2 = la ? HPACK2(LD(q, qa + 152 + 2 * t4) * qs, LD(q, qa + 153 + 2 * t4) * qs) : 0u;
unsigned int q9_3 = lb ? HPACK2(LD(q, qb + 152 + 2 * t4) * qs, LD(q, qb + 153 + 2 * t4) * qs) : 0u;
unsigned int q10_0 = la ? HPACK2(LD(q, qa + 160 + 2 * t4) * qs, LD(q, qa + 161 + 2 * t4) * qs) : 0u;
unsigned int q10_1 = lb ? HPACK2(LD(q, qb + 160 + 2 * t4) * qs, LD(q, qb + 161 + 2 * t4) * qs) : 0u;
unsigned int q10_2 = la ? HPACK2(LD(q, qa + 168 + 2 * t4) * qs, LD(q, qa + 169 + 2 * t4) * qs) : 0u;
unsigned int q10_3 = lb ? HPACK2(LD(q, qb + 168 + 2 * t4) * qs, LD(q, qb + 169 + 2 * t4) * qs) : 0u;
unsigned int q11_0 = la ? HPACK2(LD(q, qa + 176 + 2 * t4) * qs, LD(q, qa + 177 + 2 * t4) * qs) : 0u;
unsigned int q11_1 = lb ? HPACK2(LD(q, qb + 176 + 2 * t4) * qs, LD(q, qb + 177 + 2 * t4) * qs) : 0u;
unsigned int q11_2 = la ? HPACK2(LD(q, qa + 184 + 2 * t4) * qs, LD(q, qa + 185 + 2 * t4) * qs) : 0u;
unsigned int q11_3 = lb ? HPACK2(LD(q, qb + 184 + 2 * t4) * qs, LD(q, qb + 185 + 2 * t4) * qs) : 0u;
unsigned int q12_0 = la ? HPACK2(LD(q, qa + 192 + 2 * t4) * qs, LD(q, qa + 193 + 2 * t4) * qs) : 0u;
unsigned int q12_1 = lb ? HPACK2(LD(q, qb + 192 + 2 * t4) * qs, LD(q, qb + 193 + 2 * t4) * qs) : 0u;
unsigned int q12_2 = la ? HPACK2(LD(q, qa + 200 + 2 * t4) * qs, LD(q, qa + 201 + 2 * t4) * qs) : 0u;
unsigned int q12_3 = lb ? HPACK2(LD(q, qb + 200 + 2 * t4) * qs, LD(q, qb + 201 + 2 * t4) * qs) : 0u;
unsigned int q13_0 = la ? HPACK2(LD(q, qa + 208 + 2 * t4) * qs, LD(q, qa + 209 + 2 * t4) * qs) : 0u;
unsigned int q13_1 = lb ? HPACK2(LD(q, qb + 208 + 2 * t4) * qs, LD(q, qb + 209 + 2 * t4) * qs) : 0u;
unsigned int q13_2 = la ? HPACK2(LD(q, qa + 216 + 2 * t4) * qs, LD(q, qa + 217 + 2 * t4) * qs) : 0u;
unsigned int q13_3 = lb ? HPACK2(LD(q, qb + 216 + 2 * t4) * qs, LD(q, qb + 217 + 2 * t4) * qs) : 0u;
unsigned int q14_0 = la ? HPACK2(LD(q, qa + 224 + 2 * t4) * qs, LD(q, qa + 225 + 2 * t4) * qs) : 0u;
unsigned int q14_1 = lb ? HPACK2(LD(q, qb + 224 + 2 * t4) * qs, LD(q, qb + 225 + 2 * t4) * qs) : 0u;
unsigned int q14_2 = la ? HPACK2(LD(q, qa + 232 + 2 * t4) * qs, LD(q, qa + 233 + 2 * t4) * qs) : 0u;
unsigned int q14_3 = lb ? HPACK2(LD(q, qb + 232 + 2 * t4) * qs, LD(q, qb + 233 + 2 * t4) * qs) : 0u;
unsigned int q15_0 = la ? HPACK2(LD(q, qa + 240 + 2 * t4) * qs, LD(q, qa + 241 + 2 * t4) * qs) : 0u;
unsigned int q15_1 = lb ? HPACK2(LD(q, qb + 240 + 2 * t4) * qs, LD(q, qb + 241 + 2 * t4) * qs) : 0u;
unsigned int q15_2 = la ? HPACK2(LD(q, qa + 248 + 2 * t4) * qs, LD(q, qa + 249 + 2 * t4) * qs) : 0u;
unsigned int q15_3 = lb ? HPACK2(LD(q, qb + 248 + 2 * t4) * qs, LD(q, qb + 249 + 2 * t4) * qs) : 0u;
float o0_0 = 0.0f; float o0_1 = 0.0f; float o0_2 = 0.0f; float o0_3 = 0.0f;
float o1_0 = 0.0f; float o1_1 = 0.0f; float o1_2 = 0.0f; float o1_3 = 0.0f;
float o2_0 = 0.0f; float o2_1 = 0.0f; float o2_2 = 0.0f; float o2_3 = 0.0f;
float o3_0 = 0.0f; float o3_1 = 0.0f; float o3_2 = 0.0f; float o3_3 = 0.0f;
float o4_0 = 0.0f; float o4_1 = 0.0f; float o4_2 = 0.0f; float o4_3 = 0.0f;
float o5_0 = 0.0f; float o5_1 = 0.0f; float o5_2 = 0.0f; float o5_3 = 0.0f;
float o6_0 = 0.0f; float o6_1 = 0.0f; float o6_2 = 0.0f; float o6_3 = 0.0f;
float o7_0 = 0.0f; float o7_1 = 0.0f; float o7_2 = 0.0f; float o7_3 = 0.0f;
float o8_0 = 0.0f; float o8_1 = 0.0f; float o8_2 = 0.0f; float o8_3 = 0.0f;
float o9_0 = 0.0f; float o9_1 = 0.0f; float o9_2 = 0.0f; float o9_3 = 0.0f;
float o10_0 = 0.0f; float o10_1 = 0.0f; float o10_2 = 0.0f; float o10_3 = 0.0f;
float o11_0 = 0.0f; float o11_1 = 0.0f; float o11_2 = 0.0f; float o11_3 = 0.0f;
float o12_0 = 0.0f; float o12_1 = 0.0f; float o12_2 = 0.0f; float o12_3 = 0.0f;
float o13_0 = 0.0f; float o13_1 = 0.0f; float o13_2 = 0.0f; float o13_3 = 0.0f;
float o14_0 = 0.0f; float o14_1 = 0.0f; float o14_2 = 0.0f; float o14_3 = 0.0f;
float o15_0 = 0.0f; float o15_1 = 0.0f; float o15_2 = 0.0f; float o15_3 = 0.0f;
float o16_0 = 0.0f; float o16_1 = 0.0f; float o16_2 = 0.0f; float o16_3 = 0.0f;
float o17_0 = 0.0f; float o17_1 = 0.0f; float o17_2 = 0.0f; float o17_3 = 0.0f;
float o18_0 = 0.0f; float o18_1 = 0.0f; float o18_2 = 0.0f; float o18_3 = 0.0f;
float o19_0 = 0.0f; float o19_1 = 0.0f; float o19_2 = 0.0f; float o19_3 = 0.0f;
float o20_0 = 0.0f; float o20_1 = 0.0f; float o20_2 = 0.0f; float o20_3 = 0.0f;
float o21_0 = 0.0f; float o21_1 = 0.0f; float o21_2 = 0.0f; float o21_3 = 0.0f;
float o22_0 = 0.0f; float o22_1 = 0.0f; float o22_2 = 0.0f; float o22_3 = 0.0f;
float o23_0 = 0.0f; float o23_1 = 0.0f; float o23_2 = 0.0f; float o23_3 = 0.0f;
float o24_0 = 0.0f; float o24_1 = 0.0f; float o24_2 = 0.0f; float o24_3 = 0.0f;
float o25_0 = 0.0f; float o25_1 = 0.0f; float o25_2 = 0.0f; float o25_3 = 0.0f;
float o26_0 = 0.0f; float o26_1 = 0.0f; float o26_2 = 0.0f; float o26_3 = 0.0f;
float o27_0 = 0.0f; float o27_1 = 0.0f; float o27_2 = 0.0f; float o27_3 = 0.0f;
float o28_0 = 0.0f; float o28_1 = 0.0f; float o28_2 = 0.0f; float o28_3 = 0.0f;
float o29_0 = 0.0f; float o29_1 = 0.0f; float o29_2 = 0.0f; float o29_3 = 0.0f;
float o30_0 = 0.0f; float o30_1 = 0.0f; float o30_2 = 0.0f; float o30_3 = 0.0f;
float o31_0 = 0.0f; float o31_1 = 0.0f; float o31_2 = 0.0f; float o31_3 = 0.0f;
float ma = -1e30f; float mb = -1e30f; float sa = 0.0f; float sb = 0.0f;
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
    for (long long task = tid; task < 256; task += bdim) {
        long long key = task >> 3;
        long long gl = task & 7;
        long long t = kt + key;
        bool kv = t < hiend;
        long long eb = 2 * ((kv ? t : 0) * kvdim + kh * 256 + gl * 32);
        ST(kk, key * 68 + (2 * gl + 0) * 4 + 0, kv ? ((long long)LD32(K, eb + 0) | ((long long)LD32(K, eb + 16) << 32)) : 0LL);
        ST(kk, key * 68 + (2 * gl + 0) * 4 + 1, kv ? ((long long)LD32(K, eb + 4) | ((long long)LD32(K, eb + 20) << 32)) : 0LL);
        ST(kk, key * 68 + (2 * gl + 0) * 4 + 2, kv ? ((long long)LD32(K, eb + 8) | ((long long)LD32(K, eb + 24) << 32)) : 0LL);
        ST(kk, key * 68 + (2 * gl + 0) * 4 + 3, kv ? ((long long)LD32(K, eb + 12) | ((long long)LD32(K, eb + 28) << 32)) : 0LL);
        ST(kk, key * 68 + (2 * gl + 1) * 4 + 0, kv ? ((long long)LD32(K, eb + 32) | ((long long)LD32(K, eb + 48) << 32)) : 0LL);
        ST(kk, key * 68 + (2 * gl + 1) * 4 + 1, kv ? ((long long)LD32(K, eb + 36) | ((long long)LD32(K, eb + 52) << 32)) : 0LL);
        ST(kk, key * 68 + (2 * gl + 1) * 4 + 2, kv ? ((long long)LD32(K, eb + 40) | ((long long)LD32(K, eb + 56) << 32)) : 0LL);
        ST(kk, key * 68 + (2 * gl + 1) * 4 + 3, kv ? ((long long)LD32(K, eb + 44) | ((long long)LD32(K, eb + 60) << 32)) : 0LL);
    }
    for (long long task = tid; task < 128; task += bdim) {
        long long hf = task & 1;
        long long gl = (task >> 1) & 7;
        long long tt = (task >> 4) & 3;
        long long k2 = task >> 6;
        long long gi = kh * 8 + gl;
        long long t0 = kt + 16 * k2 + 2 * tt;
        bool v0 = t0 < hiend;
        long long e0 = 2 * ((v0 ? t0 : 0) * kvdim + kh * 256 + gl * 32 + 16 * hf);
        long long t1 = kt + 16 * k2 + 2 * tt + 1;
        bool v1 = t1 < hiend;
        long long e1 = 2 * ((v1 ? t1 : 0) * kvdim + kh * 256 + gl * 32 + 16 * hf);
        long long t2 = kt + 16 * k2 + 8 + 2 * tt;
        bool v2 = t2 < hiend;
        long long e2 = 2 * ((v2 ? t2 : 0) * kvdim + kh * 256 + gl * 32 + 16 * hf);
        long long t3 = kt + 16 * k2 + 9 + 2 * tt;
        bool v3 = t3 < hiend;
        long long e3 = 2 * ((v3 ? t3 : 0) * kvdim + kh * 256 + gl * 32 + 16 * hf);
        ST(vt, (gl * 32 + 16 * hf + 0) * 12 + k2 * 4 + tt, (long long)HPACK2((v0 ? F16(LD16(V, e0 + 0)) : 0.0f), (v1 ? F16(LD16(V, e1 + 0)) : 0.0f)) | ((long long)HPACK2((v2 ? F16(LD16(V, e2 + 0)) : 0.0f), (v3 ? F16(LD16(V, e3 + 0)) : 0.0f)) << 32));
        ST(vt, (gl * 32 + 16 * hf + 1) * 12 + k2 * 4 + tt, (long long)HPACK2((v0 ? F16(LD16(V, e0 + 2)) : 0.0f), (v1 ? F16(LD16(V, e1 + 2)) : 0.0f)) | ((long long)HPACK2((v2 ? F16(LD16(V, e2 + 2)) : 0.0f), (v3 ? F16(LD16(V, e3 + 2)) : 0.0f)) << 32));
        ST(vt, (gl * 32 + 16 * hf + 2) * 12 + k2 * 4 + tt, (long long)HPACK2((v0 ? F16(LD16(V, e0 + 4)) : 0.0f), (v1 ? F16(LD16(V, e1 + 4)) : 0.0f)) | ((long long)HPACK2((v2 ? F16(LD16(V, e2 + 4)) : 0.0f), (v3 ? F16(LD16(V, e3 + 4)) : 0.0f)) << 32));
        ST(vt, (gl * 32 + 16 * hf + 3) * 12 + k2 * 4 + tt, (long long)HPACK2((v0 ? F16(LD16(V, e0 + 6)) : 0.0f), (v1 ? F16(LD16(V, e1 + 6)) : 0.0f)) | ((long long)HPACK2((v2 ? F16(LD16(V, e2 + 6)) : 0.0f), (v3 ? F16(LD16(V, e3 + 6)) : 0.0f)) << 32));
        ST(vt, (gl * 32 + 16 * hf + 4) * 12 + k2 * 4 + tt, (long long)HPACK2((v0 ? F16(LD16(V, e0 + 8)) : 0.0f), (v1 ? F16(LD16(V, e1 + 8)) : 0.0f)) | ((long long)HPACK2((v2 ? F16(LD16(V, e2 + 8)) : 0.0f), (v3 ? F16(LD16(V, e3 + 8)) : 0.0f)) << 32));
        ST(vt, (gl * 32 + 16 * hf + 5) * 12 + k2 * 4 + tt, (long long)HPACK2((v0 ? F16(LD16(V, e0 + 10)) : 0.0f), (v1 ? F16(LD16(V, e1 + 10)) : 0.0f)) | ((long long)HPACK2((v2 ? F16(LD16(V, e2 + 10)) : 0.0f), (v3 ? F16(LD16(V, e3 + 10)) : 0.0f)) << 32));
        ST(vt, (gl * 32 + 16 * hf + 6) * 12 + k2 * 4 + tt, (long long)HPACK2((v0 ? F16(LD16(V, e0 + 12)) : 0.0f), (v1 ? F16(LD16(V, e1 + 12)) : 0.0f)) | ((long long)HPACK2((v2 ? F16(LD16(V, e2 + 12)) : 0.0f), (v3 ? F16(LD16(V, e3 + 12)) : 0.0f)) << 32));
        ST(vt, (gl * 32 + 16 * hf + 7) * 12 + k2 * 4 + tt, (long long)HPACK2((v0 ? F16(LD16(V, e0 + 14)) : 0.0f), (v1 ? F16(LD16(V, e1 + 14)) : 0.0f)) | ((long long)HPACK2((v2 ? F16(LD16(V, e2 + 14)) : 0.0f), (v3 ? F16(LD16(V, e3 + 14)) : 0.0f)) << 32));
        ST(vt, (gl * 32 + 16 * hf + 8) * 12 + k2 * 4 + tt, (long long)HPACK2((v0 ? F16(LD16(V, e0 + 16)) : 0.0f), (v1 ? F16(LD16(V, e1 + 16)) : 0.0f)) | ((long long)HPACK2((v2 ? F16(LD16(V, e2 + 16)) : 0.0f), (v3 ? F16(LD16(V, e3 + 16)) : 0.0f)) << 32));
        ST(vt, (gl * 32 + 16 * hf + 9) * 12 + k2 * 4 + tt, (long long)HPACK2((v0 ? F16(LD16(V, e0 + 18)) : 0.0f), (v1 ? F16(LD16(V, e1 + 18)) : 0.0f)) | ((long long)HPACK2((v2 ? F16(LD16(V, e2 + 18)) : 0.0f), (v3 ? F16(LD16(V, e3 + 18)) : 0.0f)) << 32));
        ST(vt, (gl * 32 + 16 * hf + 10) * 12 + k2 * 4 + tt, (long long)HPACK2((v0 ? F16(LD16(V, e0 + 20)) : 0.0f), (v1 ? F16(LD16(V, e1 + 20)) : 0.0f)) | ((long long)HPACK2((v2 ? F16(LD16(V, e2 + 20)) : 0.0f), (v3 ? F16(LD16(V, e3 + 20)) : 0.0f)) << 32));
        ST(vt, (gl * 32 + 16 * hf + 11) * 12 + k2 * 4 + tt, (long long)HPACK2((v0 ? F16(LD16(V, e0 + 22)) : 0.0f), (v1 ? F16(LD16(V, e1 + 22)) : 0.0f)) | ((long long)HPACK2((v2 ? F16(LD16(V, e2 + 22)) : 0.0f), (v3 ? F16(LD16(V, e3 + 22)) : 0.0f)) << 32));
        ST(vt, (gl * 32 + 16 * hf + 12) * 12 + k2 * 4 + tt, (long long)HPACK2((v0 ? F16(LD16(V, e0 + 24)) : 0.0f), (v1 ? F16(LD16(V, e1 + 24)) : 0.0f)) | ((long long)HPACK2((v2 ? F16(LD16(V, e2 + 24)) : 0.0f), (v3 ? F16(LD16(V, e3 + 24)) : 0.0f)) << 32));
        ST(vt, (gl * 32 + 16 * hf + 13) * 12 + k2 * 4 + tt, (long long)HPACK2((v0 ? F16(LD16(V, e0 + 26)) : 0.0f), (v1 ? F16(LD16(V, e1 + 26)) : 0.0f)) | ((long long)HPACK2((v2 ? F16(LD16(V, e2 + 26)) : 0.0f), (v3 ? F16(LD16(V, e3 + 26)) : 0.0f)) << 32));
        ST(vt, (gl * 32 + 16 * hf + 14) * 12 + k2 * 4 + tt, (long long)HPACK2((v0 ? F16(LD16(V, e0 + 28)) : 0.0f), (v1 ? F16(LD16(V, e1 + 28)) : 0.0f)) | ((long long)HPACK2((v2 ? F16(LD16(V, e2 + 28)) : 0.0f), (v3 ? F16(LD16(V, e3 + 28)) : 0.0f)) << 32));
        ST(vt, (gl * 32 + 16 * hf + 15) * 12 + k2 * 4 + tt, (long long)HPACK2((v0 ? F16(LD16(V, e0 + 30)) : 0.0f), (v1 ? F16(LD16(V, e1 + 30)) : 0.0f)) | ((long long)HPACK2((v2 ? F16(LD16(V, e2 + 30)) : 0.0f), (v3 ? F16(LD16(V, e3 + 30)) : 0.0f)) << 32));
    }
    SYNC();
    float s0_0 = 0.0f; float s0_1 = 0.0f; float s0_2 = 0.0f; float s0_3 = 0.0f;
    float s1_0 = 0.0f; float s1_1 = 0.0f; float s1_2 = 0.0f; float s1_3 = 0.0f;
    float s2_0 = 0.0f; float s2_1 = 0.0f; float s2_2 = 0.0f; float s2_3 = 0.0f;
    float s3_0 = 0.0f; float s3_1 = 0.0f; float s3_2 = 0.0f; float s3_3 = 0.0f;
    { long long kb = LD(kk, (0 + g) * 68 + 0 + t4); MMA16816(q0_0, q0_1, q0_2, q0_3, kb & 4294967295LL, kb >> 32, s0_0, s0_1, s0_2, s0_3); }
    { long long kb = LD(kk, (8 + g) * 68 + 0 + t4); MMA16816(q0_0, q0_1, q0_2, q0_3, kb & 4294967295LL, kb >> 32, s1_0, s1_1, s1_2, s1_3); }
    { long long kb = LD(kk, (16 + g) * 68 + 0 + t4); MMA16816(q0_0, q0_1, q0_2, q0_3, kb & 4294967295LL, kb >> 32, s2_0, s2_1, s2_2, s2_3); }
    { long long kb = LD(kk, (24 + g) * 68 + 0 + t4); MMA16816(q0_0, q0_1, q0_2, q0_3, kb & 4294967295LL, kb >> 32, s3_0, s3_1, s3_2, s3_3); }
    { long long kb = LD(kk, (0 + g) * 68 + 4 + t4); MMA16816(q1_0, q1_1, q1_2, q1_3, kb & 4294967295LL, kb >> 32, s0_0, s0_1, s0_2, s0_3); }
    { long long kb = LD(kk, (8 + g) * 68 + 4 + t4); MMA16816(q1_0, q1_1, q1_2, q1_3, kb & 4294967295LL, kb >> 32, s1_0, s1_1, s1_2, s1_3); }
    { long long kb = LD(kk, (16 + g) * 68 + 4 + t4); MMA16816(q1_0, q1_1, q1_2, q1_3, kb & 4294967295LL, kb >> 32, s2_0, s2_1, s2_2, s2_3); }
    { long long kb = LD(kk, (24 + g) * 68 + 4 + t4); MMA16816(q1_0, q1_1, q1_2, q1_3, kb & 4294967295LL, kb >> 32, s3_0, s3_1, s3_2, s3_3); }
    { long long kb = LD(kk, (0 + g) * 68 + 8 + t4); MMA16816(q2_0, q2_1, q2_2, q2_3, kb & 4294967295LL, kb >> 32, s0_0, s0_1, s0_2, s0_3); }
    { long long kb = LD(kk, (8 + g) * 68 + 8 + t4); MMA16816(q2_0, q2_1, q2_2, q2_3, kb & 4294967295LL, kb >> 32, s1_0, s1_1, s1_2, s1_3); }
    { long long kb = LD(kk, (16 + g) * 68 + 8 + t4); MMA16816(q2_0, q2_1, q2_2, q2_3, kb & 4294967295LL, kb >> 32, s2_0, s2_1, s2_2, s2_3); }
    { long long kb = LD(kk, (24 + g) * 68 + 8 + t4); MMA16816(q2_0, q2_1, q2_2, q2_3, kb & 4294967295LL, kb >> 32, s3_0, s3_1, s3_2, s3_3); }
    { long long kb = LD(kk, (0 + g) * 68 + 12 + t4); MMA16816(q3_0, q3_1, q3_2, q3_3, kb & 4294967295LL, kb >> 32, s0_0, s0_1, s0_2, s0_3); }
    { long long kb = LD(kk, (8 + g) * 68 + 12 + t4); MMA16816(q3_0, q3_1, q3_2, q3_3, kb & 4294967295LL, kb >> 32, s1_0, s1_1, s1_2, s1_3); }
    { long long kb = LD(kk, (16 + g) * 68 + 12 + t4); MMA16816(q3_0, q3_1, q3_2, q3_3, kb & 4294967295LL, kb >> 32, s2_0, s2_1, s2_2, s2_3); }
    { long long kb = LD(kk, (24 + g) * 68 + 12 + t4); MMA16816(q3_0, q3_1, q3_2, q3_3, kb & 4294967295LL, kb >> 32, s3_0, s3_1, s3_2, s3_3); }
    { long long kb = LD(kk, (0 + g) * 68 + 16 + t4); MMA16816(q4_0, q4_1, q4_2, q4_3, kb & 4294967295LL, kb >> 32, s0_0, s0_1, s0_2, s0_3); }
    { long long kb = LD(kk, (8 + g) * 68 + 16 + t4); MMA16816(q4_0, q4_1, q4_2, q4_3, kb & 4294967295LL, kb >> 32, s1_0, s1_1, s1_2, s1_3); }
    { long long kb = LD(kk, (16 + g) * 68 + 16 + t4); MMA16816(q4_0, q4_1, q4_2, q4_3, kb & 4294967295LL, kb >> 32, s2_0, s2_1, s2_2, s2_3); }
    { long long kb = LD(kk, (24 + g) * 68 + 16 + t4); MMA16816(q4_0, q4_1, q4_2, q4_3, kb & 4294967295LL, kb >> 32, s3_0, s3_1, s3_2, s3_3); }
    { long long kb = LD(kk, (0 + g) * 68 + 20 + t4); MMA16816(q5_0, q5_1, q5_2, q5_3, kb & 4294967295LL, kb >> 32, s0_0, s0_1, s0_2, s0_3); }
    { long long kb = LD(kk, (8 + g) * 68 + 20 + t4); MMA16816(q5_0, q5_1, q5_2, q5_3, kb & 4294967295LL, kb >> 32, s1_0, s1_1, s1_2, s1_3); }
    { long long kb = LD(kk, (16 + g) * 68 + 20 + t4); MMA16816(q5_0, q5_1, q5_2, q5_3, kb & 4294967295LL, kb >> 32, s2_0, s2_1, s2_2, s2_3); }
    { long long kb = LD(kk, (24 + g) * 68 + 20 + t4); MMA16816(q5_0, q5_1, q5_2, q5_3, kb & 4294967295LL, kb >> 32, s3_0, s3_1, s3_2, s3_3); }
    { long long kb = LD(kk, (0 + g) * 68 + 24 + t4); MMA16816(q6_0, q6_1, q6_2, q6_3, kb & 4294967295LL, kb >> 32, s0_0, s0_1, s0_2, s0_3); }
    { long long kb = LD(kk, (8 + g) * 68 + 24 + t4); MMA16816(q6_0, q6_1, q6_2, q6_3, kb & 4294967295LL, kb >> 32, s1_0, s1_1, s1_2, s1_3); }
    { long long kb = LD(kk, (16 + g) * 68 + 24 + t4); MMA16816(q6_0, q6_1, q6_2, q6_3, kb & 4294967295LL, kb >> 32, s2_0, s2_1, s2_2, s2_3); }
    { long long kb = LD(kk, (24 + g) * 68 + 24 + t4); MMA16816(q6_0, q6_1, q6_2, q6_3, kb & 4294967295LL, kb >> 32, s3_0, s3_1, s3_2, s3_3); }
    { long long kb = LD(kk, (0 + g) * 68 + 28 + t4); MMA16816(q7_0, q7_1, q7_2, q7_3, kb & 4294967295LL, kb >> 32, s0_0, s0_1, s0_2, s0_3); }
    { long long kb = LD(kk, (8 + g) * 68 + 28 + t4); MMA16816(q7_0, q7_1, q7_2, q7_3, kb & 4294967295LL, kb >> 32, s1_0, s1_1, s1_2, s1_3); }
    { long long kb = LD(kk, (16 + g) * 68 + 28 + t4); MMA16816(q7_0, q7_1, q7_2, q7_3, kb & 4294967295LL, kb >> 32, s2_0, s2_1, s2_2, s2_3); }
    { long long kb = LD(kk, (24 + g) * 68 + 28 + t4); MMA16816(q7_0, q7_1, q7_2, q7_3, kb & 4294967295LL, kb >> 32, s3_0, s3_1, s3_2, s3_3); }
    { long long kb = LD(kk, (0 + g) * 68 + 32 + t4); MMA16816(q8_0, q8_1, q8_2, q8_3, kb & 4294967295LL, kb >> 32, s0_0, s0_1, s0_2, s0_3); }
    { long long kb = LD(kk, (8 + g) * 68 + 32 + t4); MMA16816(q8_0, q8_1, q8_2, q8_3, kb & 4294967295LL, kb >> 32, s1_0, s1_1, s1_2, s1_3); }
    { long long kb = LD(kk, (16 + g) * 68 + 32 + t4); MMA16816(q8_0, q8_1, q8_2, q8_3, kb & 4294967295LL, kb >> 32, s2_0, s2_1, s2_2, s2_3); }
    { long long kb = LD(kk, (24 + g) * 68 + 32 + t4); MMA16816(q8_0, q8_1, q8_2, q8_3, kb & 4294967295LL, kb >> 32, s3_0, s3_1, s3_2, s3_3); }
    { long long kb = LD(kk, (0 + g) * 68 + 36 + t4); MMA16816(q9_0, q9_1, q9_2, q9_3, kb & 4294967295LL, kb >> 32, s0_0, s0_1, s0_2, s0_3); }
    { long long kb = LD(kk, (8 + g) * 68 + 36 + t4); MMA16816(q9_0, q9_1, q9_2, q9_3, kb & 4294967295LL, kb >> 32, s1_0, s1_1, s1_2, s1_3); }
    { long long kb = LD(kk, (16 + g) * 68 + 36 + t4); MMA16816(q9_0, q9_1, q9_2, q9_3, kb & 4294967295LL, kb >> 32, s2_0, s2_1, s2_2, s2_3); }
    { long long kb = LD(kk, (24 + g) * 68 + 36 + t4); MMA16816(q9_0, q9_1, q9_2, q9_3, kb & 4294967295LL, kb >> 32, s3_0, s3_1, s3_2, s3_3); }
    { long long kb = LD(kk, (0 + g) * 68 + 40 + t4); MMA16816(q10_0, q10_1, q10_2, q10_3, kb & 4294967295LL, kb >> 32, s0_0, s0_1, s0_2, s0_3); }
    { long long kb = LD(kk, (8 + g) * 68 + 40 + t4); MMA16816(q10_0, q10_1, q10_2, q10_3, kb & 4294967295LL, kb >> 32, s1_0, s1_1, s1_2, s1_3); }
    { long long kb = LD(kk, (16 + g) * 68 + 40 + t4); MMA16816(q10_0, q10_1, q10_2, q10_3, kb & 4294967295LL, kb >> 32, s2_0, s2_1, s2_2, s2_3); }
    { long long kb = LD(kk, (24 + g) * 68 + 40 + t4); MMA16816(q10_0, q10_1, q10_2, q10_3, kb & 4294967295LL, kb >> 32, s3_0, s3_1, s3_2, s3_3); }
    { long long kb = LD(kk, (0 + g) * 68 + 44 + t4); MMA16816(q11_0, q11_1, q11_2, q11_3, kb & 4294967295LL, kb >> 32, s0_0, s0_1, s0_2, s0_3); }
    { long long kb = LD(kk, (8 + g) * 68 + 44 + t4); MMA16816(q11_0, q11_1, q11_2, q11_3, kb & 4294967295LL, kb >> 32, s1_0, s1_1, s1_2, s1_3); }
    { long long kb = LD(kk, (16 + g) * 68 + 44 + t4); MMA16816(q11_0, q11_1, q11_2, q11_3, kb & 4294967295LL, kb >> 32, s2_0, s2_1, s2_2, s2_3); }
    { long long kb = LD(kk, (24 + g) * 68 + 44 + t4); MMA16816(q11_0, q11_1, q11_2, q11_3, kb & 4294967295LL, kb >> 32, s3_0, s3_1, s3_2, s3_3); }
    { long long kb = LD(kk, (0 + g) * 68 + 48 + t4); MMA16816(q12_0, q12_1, q12_2, q12_3, kb & 4294967295LL, kb >> 32, s0_0, s0_1, s0_2, s0_3); }
    { long long kb = LD(kk, (8 + g) * 68 + 48 + t4); MMA16816(q12_0, q12_1, q12_2, q12_3, kb & 4294967295LL, kb >> 32, s1_0, s1_1, s1_2, s1_3); }
    { long long kb = LD(kk, (16 + g) * 68 + 48 + t4); MMA16816(q12_0, q12_1, q12_2, q12_3, kb & 4294967295LL, kb >> 32, s2_0, s2_1, s2_2, s2_3); }
    { long long kb = LD(kk, (24 + g) * 68 + 48 + t4); MMA16816(q12_0, q12_1, q12_2, q12_3, kb & 4294967295LL, kb >> 32, s3_0, s3_1, s3_2, s3_3); }
    { long long kb = LD(kk, (0 + g) * 68 + 52 + t4); MMA16816(q13_0, q13_1, q13_2, q13_3, kb & 4294967295LL, kb >> 32, s0_0, s0_1, s0_2, s0_3); }
    { long long kb = LD(kk, (8 + g) * 68 + 52 + t4); MMA16816(q13_0, q13_1, q13_2, q13_3, kb & 4294967295LL, kb >> 32, s1_0, s1_1, s1_2, s1_3); }
    { long long kb = LD(kk, (16 + g) * 68 + 52 + t4); MMA16816(q13_0, q13_1, q13_2, q13_3, kb & 4294967295LL, kb >> 32, s2_0, s2_1, s2_2, s2_3); }
    { long long kb = LD(kk, (24 + g) * 68 + 52 + t4); MMA16816(q13_0, q13_1, q13_2, q13_3, kb & 4294967295LL, kb >> 32, s3_0, s3_1, s3_2, s3_3); }
    { long long kb = LD(kk, (0 + g) * 68 + 56 + t4); MMA16816(q14_0, q14_1, q14_2, q14_3, kb & 4294967295LL, kb >> 32, s0_0, s0_1, s0_2, s0_3); }
    { long long kb = LD(kk, (8 + g) * 68 + 56 + t4); MMA16816(q14_0, q14_1, q14_2, q14_3, kb & 4294967295LL, kb >> 32, s1_0, s1_1, s1_2, s1_3); }
    { long long kb = LD(kk, (16 + g) * 68 + 56 + t4); MMA16816(q14_0, q14_1, q14_2, q14_3, kb & 4294967295LL, kb >> 32, s2_0, s2_1, s2_2, s2_3); }
    { long long kb = LD(kk, (24 + g) * 68 + 56 + t4); MMA16816(q14_0, q14_1, q14_2, q14_3, kb & 4294967295LL, kb >> 32, s3_0, s3_1, s3_2, s3_3); }
    { long long kb = LD(kk, (0 + g) * 68 + 60 + t4); MMA16816(q15_0, q15_1, q15_2, q15_3, kb & 4294967295LL, kb >> 32, s0_0, s0_1, s0_2, s0_3); }
    { long long kb = LD(kk, (8 + g) * 68 + 60 + t4); MMA16816(q15_0, q15_1, q15_2, q15_3, kb & 4294967295LL, kb >> 32, s1_0, s1_1, s1_2, s1_3); }
    { long long kb = LD(kk, (16 + g) * 68 + 60 + t4); MMA16816(q15_0, q15_1, q15_2, q15_3, kb & 4294967295LL, kb >> 32, s2_0, s2_1, s2_2, s2_3); }
    { long long kb = LD(kk, (24 + g) * 68 + 60 + t4); MMA16816(q15_0, q15_1, q15_2, q15_3, kb & 4294967295LL, kb >> 32, s3_0, s3_1, s3_2, s3_3); }
    { long long key = kt + 0 + 2 * t4 + 0; if (key >= nha || key < loa) { s0_0 = -1e30f; } }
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
    o0_0 *= ca; o0_1 *= ca; o0_2 *= cb; o0_3 *= cb;
    o1_0 *= ca; o1_1 *= ca; o1_2 *= cb; o1_3 *= cb;
    o2_0 *= ca; o2_1 *= ca; o2_2 *= cb; o2_3 *= cb;
    o3_0 *= ca; o3_1 *= ca; o3_2 *= cb; o3_3 *= cb;
    o4_0 *= ca; o4_1 *= ca; o4_2 *= cb; o4_3 *= cb;
    o5_0 *= ca; o5_1 *= ca; o5_2 *= cb; o5_3 *= cb;
    o6_0 *= ca; o6_1 *= ca; o6_2 *= cb; o6_3 *= cb;
    o7_0 *= ca; o7_1 *= ca; o7_2 *= cb; o7_3 *= cb;
    o8_0 *= ca; o8_1 *= ca; o8_2 *= cb; o8_3 *= cb;
    o9_0 *= ca; o9_1 *= ca; o9_2 *= cb; o9_3 *= cb;
    o10_0 *= ca; o10_1 *= ca; o10_2 *= cb; o10_3 *= cb;
    o11_0 *= ca; o11_1 *= ca; o11_2 *= cb; o11_3 *= cb;
    o12_0 *= ca; o12_1 *= ca; o12_2 *= cb; o12_3 *= cb;
    o13_0 *= ca; o13_1 *= ca; o13_2 *= cb; o13_3 *= cb;
    o14_0 *= ca; o14_1 *= ca; o14_2 *= cb; o14_3 *= cb;
    o15_0 *= ca; o15_1 *= ca; o15_2 *= cb; o15_3 *= cb;
    o16_0 *= ca; o16_1 *= ca; o16_2 *= cb; o16_3 *= cb;
    o17_0 *= ca; o17_1 *= ca; o17_2 *= cb; o17_3 *= cb;
    o18_0 *= ca; o18_1 *= ca; o18_2 *= cb; o18_3 *= cb;
    o19_0 *= ca; o19_1 *= ca; o19_2 *= cb; o19_3 *= cb;
    o20_0 *= ca; o20_1 *= ca; o20_2 *= cb; o20_3 *= cb;
    o21_0 *= ca; o21_1 *= ca; o21_2 *= cb; o21_3 *= cb;
    o22_0 *= ca; o22_1 *= ca; o22_2 *= cb; o22_3 *= cb;
    o23_0 *= ca; o23_1 *= ca; o23_2 *= cb; o23_3 *= cb;
    o24_0 *= ca; o24_1 *= ca; o24_2 *= cb; o24_3 *= cb;
    o25_0 *= ca; o25_1 *= ca; o25_2 *= cb; o25_3 *= cb;
    o26_0 *= ca; o26_1 *= ca; o26_2 *= cb; o26_3 *= cb;
    o27_0 *= ca; o27_1 *= ca; o27_2 *= cb; o27_3 *= cb;
    o28_0 *= ca; o28_1 *= ca; o28_2 *= cb; o28_3 *= cb;
    o29_0 *= ca; o29_1 *= ca; o29_2 *= cb; o29_3 *= cb;
    o30_0 *= ca; o30_1 *= ca; o30_2 *= cb; o30_3 *= cb;
    o31_0 *= ca; o31_1 *= ca; o31_2 *= cb; o31_3 *= cb;
    unsigned int p0_0 = HPACK2(s0_0, s0_1);
    unsigned int p0_1 = HPACK2(s0_2, s0_3);
    unsigned int p0_2 = HPACK2(s1_0, s1_1);
    unsigned int p0_3 = HPACK2(s1_2, s1_3);
    { long long vb = LD(vt, (0 + g) * 12 + 0 + t4); MMA16816(p0_0, p0_1, p0_2, p0_3, vb & 4294967295LL, vb >> 32, o0_0, o0_1, o0_2, o0_3); }
    { long long vb = LD(vt, (8 + g) * 12 + 0 + t4); MMA16816(p0_0, p0_1, p0_2, p0_3, vb & 4294967295LL, vb >> 32, o1_0, o1_1, o1_2, o1_3); }
    { long long vb = LD(vt, (16 + g) * 12 + 0 + t4); MMA16816(p0_0, p0_1, p0_2, p0_3, vb & 4294967295LL, vb >> 32, o2_0, o2_1, o2_2, o2_3); }
    { long long vb = LD(vt, (24 + g) * 12 + 0 + t4); MMA16816(p0_0, p0_1, p0_2, p0_3, vb & 4294967295LL, vb >> 32, o3_0, o3_1, o3_2, o3_3); }
    { long long vb = LD(vt, (32 + g) * 12 + 0 + t4); MMA16816(p0_0, p0_1, p0_2, p0_3, vb & 4294967295LL, vb >> 32, o4_0, o4_1, o4_2, o4_3); }
    { long long vb = LD(vt, (40 + g) * 12 + 0 + t4); MMA16816(p0_0, p0_1, p0_2, p0_3, vb & 4294967295LL, vb >> 32, o5_0, o5_1, o5_2, o5_3); }
    { long long vb = LD(vt, (48 + g) * 12 + 0 + t4); MMA16816(p0_0, p0_1, p0_2, p0_3, vb & 4294967295LL, vb >> 32, o6_0, o6_1, o6_2, o6_3); }
    { long long vb = LD(vt, (56 + g) * 12 + 0 + t4); MMA16816(p0_0, p0_1, p0_2, p0_3, vb & 4294967295LL, vb >> 32, o7_0, o7_1, o7_2, o7_3); }
    { long long vb = LD(vt, (64 + g) * 12 + 0 + t4); MMA16816(p0_0, p0_1, p0_2, p0_3, vb & 4294967295LL, vb >> 32, o8_0, o8_1, o8_2, o8_3); }
    { long long vb = LD(vt, (72 + g) * 12 + 0 + t4); MMA16816(p0_0, p0_1, p0_2, p0_3, vb & 4294967295LL, vb >> 32, o9_0, o9_1, o9_2, o9_3); }
    { long long vb = LD(vt, (80 + g) * 12 + 0 + t4); MMA16816(p0_0, p0_1, p0_2, p0_3, vb & 4294967295LL, vb >> 32, o10_0, o10_1, o10_2, o10_3); }
    { long long vb = LD(vt, (88 + g) * 12 + 0 + t4); MMA16816(p0_0, p0_1, p0_2, p0_3, vb & 4294967295LL, vb >> 32, o11_0, o11_1, o11_2, o11_3); }
    { long long vb = LD(vt, (96 + g) * 12 + 0 + t4); MMA16816(p0_0, p0_1, p0_2, p0_3, vb & 4294967295LL, vb >> 32, o12_0, o12_1, o12_2, o12_3); }
    { long long vb = LD(vt, (104 + g) * 12 + 0 + t4); MMA16816(p0_0, p0_1, p0_2, p0_3, vb & 4294967295LL, vb >> 32, o13_0, o13_1, o13_2, o13_3); }
    { long long vb = LD(vt, (112 + g) * 12 + 0 + t4); MMA16816(p0_0, p0_1, p0_2, p0_3, vb & 4294967295LL, vb >> 32, o14_0, o14_1, o14_2, o14_3); }
    { long long vb = LD(vt, (120 + g) * 12 + 0 + t4); MMA16816(p0_0, p0_1, p0_2, p0_3, vb & 4294967295LL, vb >> 32, o15_0, o15_1, o15_2, o15_3); }
    { long long vb = LD(vt, (128 + g) * 12 + 0 + t4); MMA16816(p0_0, p0_1, p0_2, p0_3, vb & 4294967295LL, vb >> 32, o16_0, o16_1, o16_2, o16_3); }
    { long long vb = LD(vt, (136 + g) * 12 + 0 + t4); MMA16816(p0_0, p0_1, p0_2, p0_3, vb & 4294967295LL, vb >> 32, o17_0, o17_1, o17_2, o17_3); }
    { long long vb = LD(vt, (144 + g) * 12 + 0 + t4); MMA16816(p0_0, p0_1, p0_2, p0_3, vb & 4294967295LL, vb >> 32, o18_0, o18_1, o18_2, o18_3); }
    { long long vb = LD(vt, (152 + g) * 12 + 0 + t4); MMA16816(p0_0, p0_1, p0_2, p0_3, vb & 4294967295LL, vb >> 32, o19_0, o19_1, o19_2, o19_3); }
    { long long vb = LD(vt, (160 + g) * 12 + 0 + t4); MMA16816(p0_0, p0_1, p0_2, p0_3, vb & 4294967295LL, vb >> 32, o20_0, o20_1, o20_2, o20_3); }
    { long long vb = LD(vt, (168 + g) * 12 + 0 + t4); MMA16816(p0_0, p0_1, p0_2, p0_3, vb & 4294967295LL, vb >> 32, o21_0, o21_1, o21_2, o21_3); }
    { long long vb = LD(vt, (176 + g) * 12 + 0 + t4); MMA16816(p0_0, p0_1, p0_2, p0_3, vb & 4294967295LL, vb >> 32, o22_0, o22_1, o22_2, o22_3); }
    { long long vb = LD(vt, (184 + g) * 12 + 0 + t4); MMA16816(p0_0, p0_1, p0_2, p0_3, vb & 4294967295LL, vb >> 32, o23_0, o23_1, o23_2, o23_3); }
    { long long vb = LD(vt, (192 + g) * 12 + 0 + t4); MMA16816(p0_0, p0_1, p0_2, p0_3, vb & 4294967295LL, vb >> 32, o24_0, o24_1, o24_2, o24_3); }
    { long long vb = LD(vt, (200 + g) * 12 + 0 + t4); MMA16816(p0_0, p0_1, p0_2, p0_3, vb & 4294967295LL, vb >> 32, o25_0, o25_1, o25_2, o25_3); }
    { long long vb = LD(vt, (208 + g) * 12 + 0 + t4); MMA16816(p0_0, p0_1, p0_2, p0_3, vb & 4294967295LL, vb >> 32, o26_0, o26_1, o26_2, o26_3); }
    { long long vb = LD(vt, (216 + g) * 12 + 0 + t4); MMA16816(p0_0, p0_1, p0_2, p0_3, vb & 4294967295LL, vb >> 32, o27_0, o27_1, o27_2, o27_3); }
    { long long vb = LD(vt, (224 + g) * 12 + 0 + t4); MMA16816(p0_0, p0_1, p0_2, p0_3, vb & 4294967295LL, vb >> 32, o28_0, o28_1, o28_2, o28_3); }
    { long long vb = LD(vt, (232 + g) * 12 + 0 + t4); MMA16816(p0_0, p0_1, p0_2, p0_3, vb & 4294967295LL, vb >> 32, o29_0, o29_1, o29_2, o29_3); }
    { long long vb = LD(vt, (240 + g) * 12 + 0 + t4); MMA16816(p0_0, p0_1, p0_2, p0_3, vb & 4294967295LL, vb >> 32, o30_0, o30_1, o30_2, o30_3); }
    { long long vb = LD(vt, (248 + g) * 12 + 0 + t4); MMA16816(p0_0, p0_1, p0_2, p0_3, vb & 4294967295LL, vb >> 32, o31_0, o31_1, o31_2, o31_3); }
    unsigned int p1_0 = HPACK2(s2_0, s2_1);
    unsigned int p1_1 = HPACK2(s2_2, s2_3);
    unsigned int p1_2 = HPACK2(s3_0, s3_1);
    unsigned int p1_3 = HPACK2(s3_2, s3_3);
    { long long vb = LD(vt, (0 + g) * 12 + 4 + t4); MMA16816(p1_0, p1_1, p1_2, p1_3, vb & 4294967295LL, vb >> 32, o0_0, o0_1, o0_2, o0_3); }
    { long long vb = LD(vt, (8 + g) * 12 + 4 + t4); MMA16816(p1_0, p1_1, p1_2, p1_3, vb & 4294967295LL, vb >> 32, o1_0, o1_1, o1_2, o1_3); }
    { long long vb = LD(vt, (16 + g) * 12 + 4 + t4); MMA16816(p1_0, p1_1, p1_2, p1_3, vb & 4294967295LL, vb >> 32, o2_0, o2_1, o2_2, o2_3); }
    { long long vb = LD(vt, (24 + g) * 12 + 4 + t4); MMA16816(p1_0, p1_1, p1_2, p1_3, vb & 4294967295LL, vb >> 32, o3_0, o3_1, o3_2, o3_3); }
    { long long vb = LD(vt, (32 + g) * 12 + 4 + t4); MMA16816(p1_0, p1_1, p1_2, p1_3, vb & 4294967295LL, vb >> 32, o4_0, o4_1, o4_2, o4_3); }
    { long long vb = LD(vt, (40 + g) * 12 + 4 + t4); MMA16816(p1_0, p1_1, p1_2, p1_3, vb & 4294967295LL, vb >> 32, o5_0, o5_1, o5_2, o5_3); }
    { long long vb = LD(vt, (48 + g) * 12 + 4 + t4); MMA16816(p1_0, p1_1, p1_2, p1_3, vb & 4294967295LL, vb >> 32, o6_0, o6_1, o6_2, o6_3); }
    { long long vb = LD(vt, (56 + g) * 12 + 4 + t4); MMA16816(p1_0, p1_1, p1_2, p1_3, vb & 4294967295LL, vb >> 32, o7_0, o7_1, o7_2, o7_3); }
    { long long vb = LD(vt, (64 + g) * 12 + 4 + t4); MMA16816(p1_0, p1_1, p1_2, p1_3, vb & 4294967295LL, vb >> 32, o8_0, o8_1, o8_2, o8_3); }
    { long long vb = LD(vt, (72 + g) * 12 + 4 + t4); MMA16816(p1_0, p1_1, p1_2, p1_3, vb & 4294967295LL, vb >> 32, o9_0, o9_1, o9_2, o9_3); }
    { long long vb = LD(vt, (80 + g) * 12 + 4 + t4); MMA16816(p1_0, p1_1, p1_2, p1_3, vb & 4294967295LL, vb >> 32, o10_0, o10_1, o10_2, o10_3); }
    { long long vb = LD(vt, (88 + g) * 12 + 4 + t4); MMA16816(p1_0, p1_1, p1_2, p1_3, vb & 4294967295LL, vb >> 32, o11_0, o11_1, o11_2, o11_3); }
    { long long vb = LD(vt, (96 + g) * 12 + 4 + t4); MMA16816(p1_0, p1_1, p1_2, p1_3, vb & 4294967295LL, vb >> 32, o12_0, o12_1, o12_2, o12_3); }
    { long long vb = LD(vt, (104 + g) * 12 + 4 + t4); MMA16816(p1_0, p1_1, p1_2, p1_3, vb & 4294967295LL, vb >> 32, o13_0, o13_1, o13_2, o13_3); }
    { long long vb = LD(vt, (112 + g) * 12 + 4 + t4); MMA16816(p1_0, p1_1, p1_2, p1_3, vb & 4294967295LL, vb >> 32, o14_0, o14_1, o14_2, o14_3); }
    { long long vb = LD(vt, (120 + g) * 12 + 4 + t4); MMA16816(p1_0, p1_1, p1_2, p1_3, vb & 4294967295LL, vb >> 32, o15_0, o15_1, o15_2, o15_3); }
    { long long vb = LD(vt, (128 + g) * 12 + 4 + t4); MMA16816(p1_0, p1_1, p1_2, p1_3, vb & 4294967295LL, vb >> 32, o16_0, o16_1, o16_2, o16_3); }
    { long long vb = LD(vt, (136 + g) * 12 + 4 + t4); MMA16816(p1_0, p1_1, p1_2, p1_3, vb & 4294967295LL, vb >> 32, o17_0, o17_1, o17_2, o17_3); }
    { long long vb = LD(vt, (144 + g) * 12 + 4 + t4); MMA16816(p1_0, p1_1, p1_2, p1_3, vb & 4294967295LL, vb >> 32, o18_0, o18_1, o18_2, o18_3); }
    { long long vb = LD(vt, (152 + g) * 12 + 4 + t4); MMA16816(p1_0, p1_1, p1_2, p1_3, vb & 4294967295LL, vb >> 32, o19_0, o19_1, o19_2, o19_3); }
    { long long vb = LD(vt, (160 + g) * 12 + 4 + t4); MMA16816(p1_0, p1_1, p1_2, p1_3, vb & 4294967295LL, vb >> 32, o20_0, o20_1, o20_2, o20_3); }
    { long long vb = LD(vt, (168 + g) * 12 + 4 + t4); MMA16816(p1_0, p1_1, p1_2, p1_3, vb & 4294967295LL, vb >> 32, o21_0, o21_1, o21_2, o21_3); }
    { long long vb = LD(vt, (176 + g) * 12 + 4 + t4); MMA16816(p1_0, p1_1, p1_2, p1_3, vb & 4294967295LL, vb >> 32, o22_0, o22_1, o22_2, o22_3); }
    { long long vb = LD(vt, (184 + g) * 12 + 4 + t4); MMA16816(p1_0, p1_1, p1_2, p1_3, vb & 4294967295LL, vb >> 32, o23_0, o23_1, o23_2, o23_3); }
    { long long vb = LD(vt, (192 + g) * 12 + 4 + t4); MMA16816(p1_0, p1_1, p1_2, p1_3, vb & 4294967295LL, vb >> 32, o24_0, o24_1, o24_2, o24_3); }
    { long long vb = LD(vt, (200 + g) * 12 + 4 + t4); MMA16816(p1_0, p1_1, p1_2, p1_3, vb & 4294967295LL, vb >> 32, o25_0, o25_1, o25_2, o25_3); }
    { long long vb = LD(vt, (208 + g) * 12 + 4 + t4); MMA16816(p1_0, p1_1, p1_2, p1_3, vb & 4294967295LL, vb >> 32, o26_0, o26_1, o26_2, o26_3); }
    { long long vb = LD(vt, (216 + g) * 12 + 4 + t4); MMA16816(p1_0, p1_1, p1_2, p1_3, vb & 4294967295LL, vb >> 32, o27_0, o27_1, o27_2, o27_3); }
    { long long vb = LD(vt, (224 + g) * 12 + 4 + t4); MMA16816(p1_0, p1_1, p1_2, p1_3, vb & 4294967295LL, vb >> 32, o28_0, o28_1, o28_2, o28_3); }
    { long long vb = LD(vt, (232 + g) * 12 + 4 + t4); MMA16816(p1_0, p1_1, p1_2, p1_3, vb & 4294967295LL, vb >> 32, o29_0, o29_1, o29_2, o29_3); }
    { long long vb = LD(vt, (240 + g) * 12 + 4 + t4); MMA16816(p1_0, p1_1, p1_2, p1_3, vb & 4294967295LL, vb >> 32, o30_0, o30_1, o30_2, o30_3); }
    { long long vb = LD(vt, (248 + g) * 12 + 4 + t4); MMA16816(p1_0, p1_1, p1_2, p1_3, vb & 4294967295LL, vb >> 32, o31_0, o31_1, o31_2, o31_3); }
}
float ia = sa > 0.0f ? 1.0f / sa : 0.0f;
float ib = sb > 0.0f ? 1.0f / sb : 0.0f;
long long oa = ((la ? pa : 0) * nh + kh * gq + j) * 256;
long long ob = ((lb ? pb : 0) * nh + kh * gq + j) * 256;
if (la) { ST(out, oa + 0 + 2 * t4, o0_0 * ia); ST(out, oa + 0 + 2 * t4 + 1, o0_1 * ia); }
if (lb) { ST(out, ob + 0 + 2 * t4, o0_2 * ib); ST(out, ob + 0 + 2 * t4 + 1, o0_3 * ib); }
if (la) { ST(out, oa + 8 + 2 * t4, o1_0 * ia); ST(out, oa + 8 + 2 * t4 + 1, o1_1 * ia); }
if (lb) { ST(out, ob + 8 + 2 * t4, o1_2 * ib); ST(out, ob + 8 + 2 * t4 + 1, o1_3 * ib); }
if (la) { ST(out, oa + 16 + 2 * t4, o2_0 * ia); ST(out, oa + 16 + 2 * t4 + 1, o2_1 * ia); }
if (lb) { ST(out, ob + 16 + 2 * t4, o2_2 * ib); ST(out, ob + 16 + 2 * t4 + 1, o2_3 * ib); }
if (la) { ST(out, oa + 24 + 2 * t4, o3_0 * ia); ST(out, oa + 24 + 2 * t4 + 1, o3_1 * ia); }
if (lb) { ST(out, ob + 24 + 2 * t4, o3_2 * ib); ST(out, ob + 24 + 2 * t4 + 1, o3_3 * ib); }
if (la) { ST(out, oa + 32 + 2 * t4, o4_0 * ia); ST(out, oa + 32 + 2 * t4 + 1, o4_1 * ia); }
if (lb) { ST(out, ob + 32 + 2 * t4, o4_2 * ib); ST(out, ob + 32 + 2 * t4 + 1, o4_3 * ib); }
if (la) { ST(out, oa + 40 + 2 * t4, o5_0 * ia); ST(out, oa + 40 + 2 * t4 + 1, o5_1 * ia); }
if (lb) { ST(out, ob + 40 + 2 * t4, o5_2 * ib); ST(out, ob + 40 + 2 * t4 + 1, o5_3 * ib); }
if (la) { ST(out, oa + 48 + 2 * t4, o6_0 * ia); ST(out, oa + 48 + 2 * t4 + 1, o6_1 * ia); }
if (lb) { ST(out, ob + 48 + 2 * t4, o6_2 * ib); ST(out, ob + 48 + 2 * t4 + 1, o6_3 * ib); }
if (la) { ST(out, oa + 56 + 2 * t4, o7_0 * ia); ST(out, oa + 56 + 2 * t4 + 1, o7_1 * ia); }
if (lb) { ST(out, ob + 56 + 2 * t4, o7_2 * ib); ST(out, ob + 56 + 2 * t4 + 1, o7_3 * ib); }
if (la) { ST(out, oa + 64 + 2 * t4, o8_0 * ia); ST(out, oa + 64 + 2 * t4 + 1, o8_1 * ia); }
if (lb) { ST(out, ob + 64 + 2 * t4, o8_2 * ib); ST(out, ob + 64 + 2 * t4 + 1, o8_3 * ib); }
if (la) { ST(out, oa + 72 + 2 * t4, o9_0 * ia); ST(out, oa + 72 + 2 * t4 + 1, o9_1 * ia); }
if (lb) { ST(out, ob + 72 + 2 * t4, o9_2 * ib); ST(out, ob + 72 + 2 * t4 + 1, o9_3 * ib); }
if (la) { ST(out, oa + 80 + 2 * t4, o10_0 * ia); ST(out, oa + 80 + 2 * t4 + 1, o10_1 * ia); }
if (lb) { ST(out, ob + 80 + 2 * t4, o10_2 * ib); ST(out, ob + 80 + 2 * t4 + 1, o10_3 * ib); }
if (la) { ST(out, oa + 88 + 2 * t4, o11_0 * ia); ST(out, oa + 88 + 2 * t4 + 1, o11_1 * ia); }
if (lb) { ST(out, ob + 88 + 2 * t4, o11_2 * ib); ST(out, ob + 88 + 2 * t4 + 1, o11_3 * ib); }
if (la) { ST(out, oa + 96 + 2 * t4, o12_0 * ia); ST(out, oa + 96 + 2 * t4 + 1, o12_1 * ia); }
if (lb) { ST(out, ob + 96 + 2 * t4, o12_2 * ib); ST(out, ob + 96 + 2 * t4 + 1, o12_3 * ib); }
if (la) { ST(out, oa + 104 + 2 * t4, o13_0 * ia); ST(out, oa + 104 + 2 * t4 + 1, o13_1 * ia); }
if (lb) { ST(out, ob + 104 + 2 * t4, o13_2 * ib); ST(out, ob + 104 + 2 * t4 + 1, o13_3 * ib); }
if (la) { ST(out, oa + 112 + 2 * t4, o14_0 * ia); ST(out, oa + 112 + 2 * t4 + 1, o14_1 * ia); }
if (lb) { ST(out, ob + 112 + 2 * t4, o14_2 * ib); ST(out, ob + 112 + 2 * t4 + 1, o14_3 * ib); }
if (la) { ST(out, oa + 120 + 2 * t4, o15_0 * ia); ST(out, oa + 120 + 2 * t4 + 1, o15_1 * ia); }
if (lb) { ST(out, ob + 120 + 2 * t4, o15_2 * ib); ST(out, ob + 120 + 2 * t4 + 1, o15_3 * ib); }
if (la) { ST(out, oa + 128 + 2 * t4, o16_0 * ia); ST(out, oa + 128 + 2 * t4 + 1, o16_1 * ia); }
if (lb) { ST(out, ob + 128 + 2 * t4, o16_2 * ib); ST(out, ob + 128 + 2 * t4 + 1, o16_3 * ib); }
if (la) { ST(out, oa + 136 + 2 * t4, o17_0 * ia); ST(out, oa + 136 + 2 * t4 + 1, o17_1 * ia); }
if (lb) { ST(out, ob + 136 + 2 * t4, o17_2 * ib); ST(out, ob + 136 + 2 * t4 + 1, o17_3 * ib); }
if (la) { ST(out, oa + 144 + 2 * t4, o18_0 * ia); ST(out, oa + 144 + 2 * t4 + 1, o18_1 * ia); }
if (lb) { ST(out, ob + 144 + 2 * t4, o18_2 * ib); ST(out, ob + 144 + 2 * t4 + 1, o18_3 * ib); }
if (la) { ST(out, oa + 152 + 2 * t4, o19_0 * ia); ST(out, oa + 152 + 2 * t4 + 1, o19_1 * ia); }
if (lb) { ST(out, ob + 152 + 2 * t4, o19_2 * ib); ST(out, ob + 152 + 2 * t4 + 1, o19_3 * ib); }
if (la) { ST(out, oa + 160 + 2 * t4, o20_0 * ia); ST(out, oa + 160 + 2 * t4 + 1, o20_1 * ia); }
if (lb) { ST(out, ob + 160 + 2 * t4, o20_2 * ib); ST(out, ob + 160 + 2 * t4 + 1, o20_3 * ib); }
if (la) { ST(out, oa + 168 + 2 * t4, o21_0 * ia); ST(out, oa + 168 + 2 * t4 + 1, o21_1 * ia); }
if (lb) { ST(out, ob + 168 + 2 * t4, o21_2 * ib); ST(out, ob + 168 + 2 * t4 + 1, o21_3 * ib); }
if (la) { ST(out, oa + 176 + 2 * t4, o22_0 * ia); ST(out, oa + 176 + 2 * t4 + 1, o22_1 * ia); }
if (lb) { ST(out, ob + 176 + 2 * t4, o22_2 * ib); ST(out, ob + 176 + 2 * t4 + 1, o22_3 * ib); }
if (la) { ST(out, oa + 184 + 2 * t4, o23_0 * ia); ST(out, oa + 184 + 2 * t4 + 1, o23_1 * ia); }
if (lb) { ST(out, ob + 184 + 2 * t4, o23_2 * ib); ST(out, ob + 184 + 2 * t4 + 1, o23_3 * ib); }
if (la) { ST(out, oa + 192 + 2 * t4, o24_0 * ia); ST(out, oa + 192 + 2 * t4 + 1, o24_1 * ia); }
if (lb) { ST(out, ob + 192 + 2 * t4, o24_2 * ib); ST(out, ob + 192 + 2 * t4 + 1, o24_3 * ib); }
if (la) { ST(out, oa + 200 + 2 * t4, o25_0 * ia); ST(out, oa + 200 + 2 * t4 + 1, o25_1 * ia); }
if (lb) { ST(out, ob + 200 + 2 * t4, o25_2 * ib); ST(out, ob + 200 + 2 * t4 + 1, o25_3 * ib); }
if (la) { ST(out, oa + 208 + 2 * t4, o26_0 * ia); ST(out, oa + 208 + 2 * t4 + 1, o26_1 * ia); }
if (lb) { ST(out, ob + 208 + 2 * t4, o26_2 * ib); ST(out, ob + 208 + 2 * t4 + 1, o26_3 * ib); }
if (la) { ST(out, oa + 216 + 2 * t4, o27_0 * ia); ST(out, oa + 216 + 2 * t4 + 1, o27_1 * ia); }
if (lb) { ST(out, ob + 216 + 2 * t4, o27_2 * ib); ST(out, ob + 216 + 2 * t4 + 1, o27_3 * ib); }
if (la) { ST(out, oa + 224 + 2 * t4, o28_0 * ia); ST(out, oa + 224 + 2 * t4 + 1, o28_1 * ia); }
if (lb) { ST(out, ob + 224 + 2 * t4, o28_2 * ib); ST(out, ob + 224 + 2 * t4 + 1, o28_3 * ib); }
if (la) { ST(out, oa + 232 + 2 * t4, o29_0 * ia); ST(out, oa + 232 + 2 * t4 + 1, o29_1 * ia); }
if (lb) { ST(out, ob + 232 + 2 * t4, o29_2 * ib); ST(out, ob + 232 + 2 * t4 + 1, o29_3 * ib); }
if (la) { ST(out, oa + 240 + 2 * t4, o30_0 * ia); ST(out, oa + 240 + 2 * t4 + 1, o30_1 * ia); }
if (lb) { ST(out, ob + 240 + 2 * t4, o30_2 * ib); ST(out, ob + 240 + 2 * t4 + 1, o30_3 * ib); }
if (la) { ST(out, oa + 248 + 2 * t4, o31_0 * ia); ST(out, oa + 248 + 2 * t4 + 1, o31_1 * ia); }
if (lb) { ST(out, ob + 248 + 2 * t4, o31_2 * ib); ST(out, ob + 248 + 2 * t4 + 1, o31_3 * ib); }
`

// Can lk_fattn_tc take this attention? (CUDA, 256-wide heads, q4 or f16
// rows, a prefill chunk, at most 8 query heads a kv head; NURLLAMA_FA_TC=0
// or NURLLAMA_TC=0 keeps lk_fattn)
@ lk_fattn_tc_ok GpuKit kit i kvt i nh i nkv i hd i batch → b {
    // (the tensor cores: before sm_80 the MMAs are shuffles, slower than
    // the plain kernel)
    ( _lk_env )
    ? | ! ( gk_tensor_cores kit ) < g_lk_tc 1 { ^ F } {}
    ?? ( env_get `NURLLAMA_FA_TC` ) { T v → { ? != 0 ( nurl_str_eq ( string_data v ) `0` ) { ^ F } {} } F → {} }
    ? | != hd 256 & != kvt 4 != kvt 16 { ^ F } {}
    ? | < batch 16 != % nh nkv 0 { ^ F } {}
    : i g / nh nkv
    ^ & >= g 1 <= g 8
}

@ lk_fattn_tc GpuKit kit i kvt GkBuf q GkBuf kc GkBuf vc GkBuf out i nh i nkv i npos0 i batch f qscale i window i causal inout ( Vec GkLaunch ) plan → b {
    : i g / nh nkv
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `q` q )
    ( gk_call_bytes_in c `K` ( gk_bbuf_of kc 0 * 4 ( gk_buf_len kc ) ) ) ( gk_call_bytes_in c `V` ( gk_bbuf_of vc 0 * 4 ( gk_buf_len vc ) ) )
    ( gk_call_dev c `out` out )
    ( gk_call_i64 c `nh` nh ) ( gk_call_i64 c `nkv` nkv )
    : String pnp ( _lk_pscalar c `npos0` npos0 1 1 )
    ( gk_call_i64 c `batch` batch ) ( gk_call_f64 c `qscale` qscale ) ( gk_call_i64 c `window` window )
    ( gk_call_i64 c `causal` causal ) ( gk_call_i64 c `rowb` ( lk_kv_row_bytes kvt * nkv 256 ) )
    : i grid * nkv / + batch 15 16
    : String bq4 ( string_concat pnp ( string_from FA_TC_Q4 ) )
    : String bf16 ( string_concat pnp ( string_from FA_TC_F16 ) )
    ? == kvt 4 { ^ ( _lk_rec kit c `nl_fattn_tc_q4` ( string_data bq4 ) grid * 32 g plan ) } {}
    ^ ( _lk_rec kit c `nl_fattn_tc_f16` ( string_data bf16 ) grid * 32 g plan )
}
