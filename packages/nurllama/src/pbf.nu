// packages/nurllama/src/pbf.nu — half-precision weights, packed without loss.
//
// A checkpoint in bf16 leaves its marks on the f16 tensors a converter writes
// from it: 8 significant bits a value and no more, and exponents that keep
// close to each other. So of the 16 bits a value on the device 12¼ say it
// all. 32 values (a group) share a base, the largest biased exponent B among
// them (as f32 counts: 127 is 1.0), and a number k; each has 4 bits d and 8
// bits [sign | m]:
//
//   d < 15          ± (1 + m/128) · 2^(B − d − 127)
//   d = 15, k = 0   ±      m/128  · 2^(B − 14 − 127)      (small ones, zero)
//   d = 15, k > 0   ± (1 + m/128) · 2^(B − 14 − k − 127)
//
// (A value with more bits than that is the list's too.)
// (k is for the one value in a million whose last bits lie below the second
// line's. Two such in a group: k is 0, they are stored as zeros, and a list
// beside the weight says what they are.) B and k are a byte,
// (B − 103)·10 + k: B goes to 127, and a value of 2 or more is the list's too.
// A tensor whose list would be long does not pack.
//
// A row of `cols` (a multiple of 256) is its bases (cols / 32 bytes), its d's
// (cols / 2, the even value's in the low half) and its [sign | m] (cols):
// 392 bytes for 256 values.
//
//   ( lk_pbf_ok cols )                → b   can rows of cols be packed?
//   ( lk_pbf_bytes nb )               → i   … f16's nb bytes, packed
//   ( lk_pbf_pack kit src dst doff bad cols rows plan )
//                                     → b   f16 rows into packed ones; bad[g]:
//                                           the values of group g for the list
//   ( lk_pbf_likely src )            → b   … will they, by a look at some?
//   ( lk_pbf_misses src at cols row0 list )     … group `at`'s, found on the
//                                           host: [row, column, value] each
//   ( lk_matvec_pbf kit w … )         → b   lk_matvec_sk for such a weight

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/floatbits.nu`
$ `stdlib/std/float.nu`
$ `deps/gpukit/src/gpukit.nu`
$ `kernels.nu`

// The longest list a weight has (LkW.aux): every matvec goes through it.
: i LK_PBF_LIST 1024

@ lk_pbf_ok i cols → b { ^ & > cols 0 == % cols 256 0 }

@ lk_pbf_bytes i nb → i { ^ * / nb 512 392 }

@ lk_pbf_pack GpuKit kit GkBBuf src GkBBuf dst i doff GkBuf bad i cols i rows inout ( Vec GkLaunch ) plan → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_bytes_in c `src` src ) ( gk_call_bytes c `dst` dst ) ( gk_call_dev c `bad` bad )
    ( gk_call_i64 c `doff` doff ) ( gk_call_i64 c `cols` cols ) ( gk_call_i64 c `ng` / * rows cols 32 )
    ^ ( _lk_rec kit c `nl_pbf_pack` `if (gid < ng) {
    long long gr = cols / 32;
    long long row = gid / gr;
    long long g = gid % gr;
    long long r0 = doff + row * (cols / 256) * 392;
    unsigned int B = 103;
    for (int j = 0; j < 32; j++) {
        unsigned int h = LD16(src, (gid * 32 + j) * 2);
        unsigned int e = (h >> 10) & 31u;
        unsigned int m = h & 1023u;
        if (e == 0 && m != 0) { e = 1; while ((m & 1024u) == 0) { m = m << 1; e = e - 1; } e = e + 112u; } else { e = e == 0 ? 0u : e + 112u; }
        if (e > B && e < 128) { B = e; }
    }
    unsigned int k = 0;
    WIN(wb, dst, r0 + g, 1);
    WIN(wd, dst, r0 + gr + g * 16, 16);
    WIN(wm, dst, r0 + gr + cols / 2 + g * 32, 32);
    float lost = 0.0f;
    unsigned int low = 0;
    for (int pass = 0; pass < 3; pass++) {
        if (pass == 1 && k == 0) { continue; }
        for (int j = 0; j < 32; j++) {
            unsigned int h = LD16(src, (gid * 32 + j) * 2);
            unsigned int e = (h >> 10) & 31u;
            unsigned int m = h & 1023u;
            unsigned int d = 15;
            unsigned int v = 0;
            bool fits = true;
            if (e > 15) { fits = false; } else if (e == 0 && m == 0) { fits = k == 0; } else {
                if (e == 0) { e = 1; while ((m & 1024u) == 0) { m = m << 1; e = e - 1; } }
                m = (m & 1023u) | 1024u;
                unsigned int away = B - (e + 112u);
                if (away < 15) { d = away; v = (m >> 3) & 127u; fits = (m & 7u) == 0; }
                else if (k > 0) { v = (m >> 3) & 127u; fits = (m & 7u) == 0 && away == 14 + k; }
                else {
                    unsigned int sh = away - 11;
                    fits = sh < 11 && (m & ((1u << (sh < 11 ? sh : 11)) - 1u)) == 0;
                    v = fits ? m >> sh : 0u;
                    if (pass == 0 && !fits && away < 24) { k = away - 14; break; }
                }
            }
            if (pass == 1 && !fits) { k = 0; break; }
            if (pass == 2) {
                if (!fits) { lost += 1.0f; d = 15; v = 0; }
                ST(wm, j, (unsigned char)(((h >> 8) & 128u) | v));
                if (j & 1) { ST(wd, j >> 1, (unsigned char)(low | (d << 4))); } else { low = d; }
            }
        }
    }
    ST(wb, 0, (unsigned char)((B - 103) * 10 + k));
    ST(bad, gid, lost);
}` ( gk_grid / * rows cols 32 64 ) 64 plan )
}

// Do f16 values `src` look as if they came from bf16? 64 groups of 32 from all
// over them: a value that did ends in three zero bits, unless it is a small
// one; one that did not does so once in eight.
@ lk_pbf_likely ( Slice u ) src → b {
    : i n / ( slice_len [u] src ) 64
    : i groups ? < n 64 n 64
    : ~ i odd 0
    : ~ i g 0
    ~ < g groups {
        : i at * 64 / * g n groups
        : ~ i j 0
        ~ < j 32 {
            : i h | ( slice_byte src + at * 2 j ) << ( slice_byte src + at + * 2 j 1 ) 8
            ? & > & >> h 10 31 0 != 0 & h 7 { = odd + odd 1 } {}
            = j + j 1
        }
        = g + g 1
    }
    ^ <= odd / * groups 32 64
}

// `src`: f16 rows of cols, the first of them row0 of the tensor.
@ lk_pbf_misses ( Slice u ) src i at i cols i row0 inout ( Vec u ) list → v {
    : ~ ( Vec i ) es ( vec_new [i] )
    : ~ ( Vec i ) ms ( vec_new [i] )
    : ~ i B 103
    : ~ i j 0
    ~ < j 32 {
        : i o * 2 + * at 32 j
        : i h | ( slice_byte src o ) << ( slice_byte src + o 1 ) 8
        : ~ i e & >> h 10 31
        : ~ i m & h 1023
        ? & == e 0 > m 0 {
            = e 1
            ~ < m 1024 { = m * m 2 = e - e 1 }
        } {}
        ( vec_push [i] es ? & == e 0 == m 0 0 + e 112 )
        ( vec_push [i] ms | & m 1023 1024 )
        ? & & | > m 0 > e 0 > + e 112 B < e 16 { = B + e 112 } {}
        = j + j 1
    }
    = j 0
    ~ < j 32 {
        : i e ( vec_at [i] es j )
        : i away - B e
        : i sh - away 11
        : i m ( vec_at [i] ms j )
        // (three low bits are what bf16 does not have; a small value may keep
        // fewer of its own)
        : b fits ? & >= away 0 < away 15 == 0 % m 8 & & > away 0 < sh 11 == 0 % m << 1 ? < sh 11 sh 11
        ? > e 0 {
            ? fits {} {
                : i o * 2 + * at 32 j
                ( bytes_push_u32_le list # u32 ( f32_to_bits # f32 # f + row0 / * at 32 cols ) )
                ( bytes_push_u32_le list # u32 ( f32_to_bits # f32 # f + % * at 32 cols j ) )
                // (an infinity or a NaN too, as what it is)
                ( bytes_push_u32_le list # u32 ( f16_bits_to_f32_bits | ( slice_byte src o ) << ( slice_byte src + o 1 ) 8 ) )
            }
        } {}
        = j + j 1
    }
}

// Value `v` of the text: from its byte (`b`, bits above it whatever), its d
// (`d` likewise) and which base (B0, k0 …) is its group's.
@ __pbf_val inout String o s v s b s d s base → v {
    ( string_push_str o ( string_data ( string_replace ( string_replace ( string_replace ( string_replace ( string_from `    float @v;
    {
        unsigned int b_ = @b;
        unsigned int d_ = (@d) & 15u;
        unsigned int e_ = ((b_ & 128u) << 8) | ((B@e - (d_ < 15u ? d_ : 14u + k@e)) << 7);
        @v = BF16(e_ | (b_ & 127u));
        if (d_ == 15u && k@e == 0u) { @v -= BF16(e_); }
    }
` ) `@v` v ) `@b` b ) `@d` d ) `@e` base ) ) )
}

@ __pbf_n s a i k s z → String {
    : String o ( string_from a )
    ( string_push_int o k )
    ( string_push_str o z )
    ^ o
}

// __lk_bt's eight weights of a lane, w0 … w7: the values xa … xa + 3 and
// xa + 128 … of block blkk of the row at w0.
@ __pbf_bt → String {
    : ~ String o ( string_from `    long long at = blkk * 256 + 4 * lane;
    unsigned int m0 = LD32(W, w0 + nblk * 136 + at);
    unsigned int m1 = LD32(W, w0 + nblk * 136 + at + 128);
    unsigned int n0 = LD16(W, w0 + nblk * 8 + at / 2);
    unsigned int n1 = LD16(W, w0 + nblk * 8 + at / 2 + 64);
    unsigned int g0 = LD(W, w0 + at / 32);
    unsigned int g1 = LD(W, w0 + at / 32 + 4);
    unsigned int B0 = 103u + g0 / 10u;
    unsigned int k0 = g0 % 10u;
    unsigned int B1 = 103u + g1 / 10u;
    unsigned int k1 = g1 % 10u;
` )
    : ~ i k 0
    ~ < k 8 {
        : i h / k 4
        : i e % k 4
        : ~ String b ( __pbf_n `(m` h ` >> ` ) ( string_push_int b * 8 e ) ( string_push_str b `)` )
        : ~ String d ( __pbf_n `(n` h ` >> ` ) ( string_push_int d * 4 e ) ( string_push_str d `)` )
        ( __pbf_val o ( string_data ( __pbf_n `w` k `` ) ) ( string_data b ) ( string_data d ) ( string_data ( __pbf_n `` h `` ) ) )
        = k + k 1
    }
    ^ o
}

// The GEMM's sixteen, v0 … v15: the values kk + 16·dhf … of the row at rbase.
@ __pbf_dq → String {
    : ~ String o ( string_from `    long long at = kk + 16 * dhf;
    long long ma = rbase + nblk * 136 + at;
    long long na = rbase + nblk * 8 + at / 2;
    unsigned int m0 = LD32(W, ma);
    unsigned int m1 = LD32(W, ma + 4);
    unsigned int m2 = LD32(W, ma + 8);
    unsigned int m3 = LD32(W, ma + 12);
    unsigned int n0 = LD32(W, na);
    unsigned int n1 = LD32(W, na + 4);
    unsigned int g0 = LD(W, rbase + at / 32);
    unsigned int B0 = 103u + g0 / 10u;
    unsigned int k0 = g0 % 10u;
` )
    : ~ i k 0
    ~ < k 16 {
        : ~ String b ( __pbf_n `(m` / k 4 ` >> ` ) ( string_push_int b * 8 % k 4 ) ( string_push_str b `)` )
        : ~ String d ( __pbf_n `(n` / k 8 ` >> ` ) ( string_push_int d * 4 % k 8 ) ( string_push_str d `)` )
        ( __pbf_val o ( string_data ( __pbf_n `v` k `` ) ) ( string_data b ) ( string_data d ) `0` )
        = k + k 1
    }
    ^ o
}

// y[b] ← W·x[b] for `batch` positions, as lk_matvec_sk (CUDA): a prefill
// chunk on the tensor-core GEMM, or its SIMT form; fewer positions eight at a
// time, each row read once for them.
@ lk_matvec_pbf GpuKit kit LkW w GkBuf x i xoff GkBuf y i yoff i rows i cols i batch GkBuf sk i nsm inout ( Vec GkLaunch ) plan → b {
    ? ( __pbf_mv kit w x xoff y yoff rows cols batch sk nsm plan ) {} { ^ F }
    ? ( gk_buf_ok . w aux ) {} { ^ T }
    // (what the list holds, on top)
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `L` . w aux ) ( gk_call_dev_in c `x` x ) ( gk_call_dev c `y` y )
    ( gk_call_i64 c `n` / ( gk_buf_len . w aux ) 3 ) ( gk_call_i64 c `rows` rows ) ( gk_call_i64 c `cols` cols )
    ( gk_call_i64 c `batch` batch ) ( gk_call_i64 c `xoff` xoff ) ( gk_call_i64 c `yoff` yoff )
    ^ ( _lk_rec kit c `nl_pbf_list` `if (gid < batch) {
    for (long long i = 0; i < n; i++) {
        long long r = (long long)LD(L, i * 3);
        long long k = (long long)LD(L, i * 3 + 1);
        if (r < rows && k < cols) { ST(y, yoff + gid * rows + r, LD(y, yoff + gid * rows + r) + LD(L, i * 3 + 2) * LD(x, xoff + gid * cols + k)); }
    }
}` ( gk_grid batch 64 ) 64 plan )
}

@ __pbf_mv GpuKit kit LkW w GkBuf x i xoff GkBuf y i yoff i rows i cols i batch GkBuf sk i nsm inout ( Vec GkLaunch ) plan → b {
    ? & ( lk_pbf_ok cols ) == % xoff 4 0 {} { ^ F }
    : ~ GkCall c ( gk_call_new )
    ( gk_call_bytes_in c `W` . w q ) ( gk_call_dev_in c `x` x ) ( gk_call_dev c `y` y )
    ( gk_call_i64 c `rows` rows ) ( gk_call_i64 c `cols` cols ) ( gk_call_i64 c `batch` batch )
    ( gk_call_i64 c `woff` 0 ) ( gk_call_i64 c `xoff` xoff ) ( gk_call_i64 c `yoff` yoff )
    ( _lk_env )
    ? & >= g_lk_tc 1 >= batch ( lk_gemm_min ) { ^ ( _lk_gemm_rec kit c `nl_gemm_pbf` ( _lk_gemm_for kit 392 256 ( string_data ( __pbf_dq ) ) ) y yoff rows cols batch 256 sk nsm plan ) } {}
    : i nbt ? > batch 8 8 batch
    : i ngr / + batch - nbt 1 nbt
    : i R ( _lk_bt_r nbt )
    : ~ String nm ( __pbf_n `nl_bt4_pbf_` nbt `r` ) ( string_push_int nm R )
    ^ ( _lk_rec kit c ( string_data nm ) ( string_data ( _lk_bt nbt 256 392 `` `blkk * 256 + 4 * lane` `blkk * 256 + 128 + 4 * lane` ( string_data ( __pbf_bt ) ) ) ) * / + rows - R 1 R ngr 128 plan )
}
