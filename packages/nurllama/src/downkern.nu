// nurllama/src/downkern.nu — a down projection laid out by columns.
//
// A ReLU² expert leaves most of its hidden units at exactly zero (85 % in
// NemoChonk), and of the down projection only the columns of the others are
// needed. In the row layout (lk_repack) every column runs through every row's
// blocks. Here the weights of `rows` × `cols` MXFP4 lie a block of 32 columns
// after another, each
//
//     rows bytes             the block's exponent in each row
//     32 × rows / 2 bytes    column after column, two rows a byte (the even
//                            one low)
//
// — the bytes of the row layout, in another order. A decode step reads the
// columns it needs (lk_down_cols), wherever they lie: a slot of the expert
// cache, or the copy in the host's memory, over the bus. A prefill's product
// decodes whole tiles, as from rows (__lk_gemm_cols). Every sum is made of the
// same terms in the same order as over the row layout: the same bits.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `deps/gpukit/src/gpukit.nu`
$ `deps/gpukit/src/dev.nu`
$ `kernels.nu`

// The type of weights laid out so (LkW.gt): no ggml type.
: i LK_MX4_COLS 1039

// Can `rows` × `cols` weights of ggml type gt lie so on this kit?
@ lk_cols_ok GpuKit kit i gt i rows i cols → b {
    ^ & & & == gt 39 != 0 ( nurl_str_eq ( gk_backend kit ) `cuda` ) & == 0 % rows 256 == 0 % cols 256 ( _lk_gexp_tc kit )
}

// `n` matrices from ggml's 17-byte blocks (a row's after another) into it.
@ lk_cols_repack GpuKit kit GkBBuf src GkBBuf dst i rows i cols i n inout ( Vec GkLaunch ) plan → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_bytes_in c `src` src ) ( gk_call_bytes c `dst` dst )
    ( gk_call_i64 c `rows` rows ) ( gk_call_i64 c `nb` / cols 32 ) ( gk_call_i64 c `n` n )
    // a thread two rows of a block of columns
    ^ ( _lk_rec kit c `nl_cols_repack` `long long pr = gid / nb;
long long g = gid % nb;
if (pr < n * (rows / 2)) {
    long long e = pr / (rows / 2);
    long long r = 2 * (pr % (rows / 2));
    long long per = rows * nb * 17;
    WIN(a, src, e * per + (r * nb + g) * 17, 17);
    WIN(b, src, e * per + ((r + 1) * nb + g) * 17, 17);
    long long at = e * per + g * rows * 17;
    if (LEN(a) == 17 && LEN(b) == 17) {
        ST(dst, at + r, LD(a, 0));
        ST(dst, at + r + 1, LD(b, 0));
        for (int k = 0; k < 16; k++) {
            unsigned int x = LD(a, 1 + k);
            unsigned int y = LD(b, 1 + k);
            ST(dst, at + rows + k * (rows / 2) + r / 2, (x & 15u) | ((y & 15u) << 4));
            ST(dst, at + rows + (k + 16) * (rows / 2) + r / 2, (x >> 4) | (y & 240u));
        }
    }
}` ( gk_grid / * * n rows cols 64 256 ) 256 plan )
}

// Where copies in the host's memory are: `pcs` holds them, `grain` a piece,
// `per` bytes each, the projection `off` bytes into its copy.
: LkFar { GkPieces pcs i grain i per i off }

// y[a] ← D · h[a] for `na` assignments: rows y of `rows`, h of `cols` floats,
// weights at slot sl[a] of W, or — below -1, with a `far` — in copy
// -2 - sl[a] of the host's memory; at -1 there are none. A block of 512
// threads takes 128 rows of one: sixteen threads to each of the 32 lanes of
// the row layout's warp a row — lane l the words l, l + 32, … of four and four
// columns —, each of them eight rows. What h has at zero is not read. (With
// 1024 threads they have too few registers, and the memory that stands in for
// them is not to be had on a device the experts fill.)
@ lk_down_cols GpuKit kit GkBBuf w GkBuf h GkBuf y GkBuf sl i rows i cols i na inout ( Vec GkLaunch ) plan → b {
    ^ ( __lk_down_cols kit w @ ?LkFar { F } h y sl rows cols na plan )
}

@ lk_down_cols_far GpuKit kit GkBBuf w LkFar far GkBuf h GkBuf y GkBuf sl i rows i cols i na inout ( Vec GkLaunch ) plan → b {
    ^ ( __lk_down_cols kit w @ ?LkFar { T far } h y sl rows cols na plan )
}

@ __lk_down_cols GpuKit kit GkBBuf w ? LkFar far GkBuf h GkBuf y GkBuf sl i rows i cols i na inout ( Vec GkLaunch ) plan → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_bytes_in c `W` w ) ( gk_call_dev_in c `h` h ) ( gk_call_dev c `y` y ) ( gk_call_dev_in c `sl` sl )
    ( gk_call_i64 c `rows` rows ) ( gk_call_i64 c `cols` cols ) ( gk_call_i64 c `na` na )
    ?? far {
        T f → {
            ( gk_call_pieces_in c `P` . f pcs )
            ( gk_call_i64 c `piece` ( gk_pieces_at . f pcs 1 0 ) ) ( gk_call_i64 c `grain` . f grain )
            ( gk_call_i64 c `per` . f per ) ( gk_call_i64 c `poff` . f off )
            ^ ( _lk_rec kit c `nl_down_cols_far` ( string_data ( __lk_down_cols_body T ) ) * na / rows 128 512 plan )
        }
        F → { ^ ( _lk_rec kit c `nl_down_cols` ( string_data ( __lk_down_cols_body F ) ) * na / rows 128 512 plan ) }
    }
}

// Word `at` bytes into the expert's weights.
@ __lk_down_rd b far s at → String {
    : ~ String o ( string_from ? far `(s >= 0 ? LD32(W, base + ` `LD32(W, base + ` )
    ( string_push_str o at )
    ? far { ( string_push_str o `) : LD32(P, base + ` ) ( string_push_str o at ) ( string_push_char o 41 ) } {}
    ( string_push_char o 41 )
    ^ o
}

@ __lk_down_cols_body b far → String {
    : ~ String o ( string_from `SHARED_F(red, 4096);
long long a = bid / (rows / 128);
long long r0 = 128 * (bid % (rows / 128));
int lane = (int)tid / 16;
int rw = (int)tid % 16;
long long s = a < na ? LD(sl, a) : -1;
` )
    : ~ i q 0
    ~ < q 8 { ( string_push_str o `float a` ) ( string_push_int o q ) ( string_push_str o ` = 0.0f;\n` ) = q + q 1 }
    ( string_push_str o ? far `long long c = s < -1 ? -2 - s : 0;
bool any = s != -1;
if (any) {
    long long base = s >= 0 ? s * (rows * (cols / 32) * 17) : (c / grain) * piece + (c % grain) * per + poff;
` `bool any = s >= 0;
if (any) {
    long long base = s * (rows * (cols / 32) * 17);
` )
    ( string_push_str o `    for (long long g = lane >> 2; g < cols / 32; g += 8) {
        long long c0 = 32 * g + 4 * (lane & 3);
        long long gb = g * rows * 17;
        long long hb = a * cols + c0;
        float x0 = LD(h, hb); float x1 = LD(h, hb + 16); float x2 = LD(h, hb + 1); float x3 = LD(h, hb + 17);
        float x4 = LD(h, hb + 2); float x5 = LD(h, hb + 18); float x6 = LD(h, hb + 3); float x7 = LD(h, hb + 19);
        if (x0 != 0.0f || x1 != 0.0f || x2 != 0.0f || x3 != 0.0f || x4 != 0.0f || x5 != 0.0f || x6 != 0.0f || x7 != 0.0f) {
            unsigned int e0 = ` )
    ( string_push_str o ( string_data ( __lk_down_rd far `gb + r0 + 8 * rw` ) ) )
    ( string_push_str o `;
            unsigned int e1 = ` )
    ( string_push_str o ( string_data ( __lk_down_rd far `gb + r0 + 8 * rw + 4` ) ) )
    ( string_push_str o `;
            long long cb = gb + rows + (rows / 2) * (4 * (lane & 3)) + r0 / 2 + 4 * rw;
` )
    = q 0
    ~ < q 8 { ( string_push_str o `            float s` ) ( string_push_int o q ) ( string_push_str o ` = 0.0f;\n` ) = q + q 1 }
    // (every read first: they are under way together)
    : ~ i k 0
    ~ < k 8 {
        ( string_push_str o `            unsigned int v` ) ( string_push_int o k ) ( string_push_str o ` = x` ) ( string_push_int o k )
        : ~ String at ( string_from `cb + (rows / 2) * ` )
        ( string_push_int at + / k 2 * 16 % k 2 )
        ( string_push_str o ` != 0.0f ? ` ) ( string_push_str o ( string_data ( __lk_down_rd far ( string_data at ) ) ) ) ( string_push_str o ` : 0u;\n` )
        = k + k 1
    }
    // (the eight columns in the order of the row layout's sum: k, k + 16, k + 1 …)
    = k 0
    ~ < k 8 {
        : String ks ( string_new )
        ( string_push_int ks k )
        : ~ String t ( string_from `            if (x@ != 0.0f) {
                unsigned int lo = 0u;
                unsigned int hi = 0u;
` )
        ( string_push_str t ( string_data ( _lk_mx4_nib `v@` `lo` `hi` ) ) )
        = q 0
        ~ < q 8 {
            : String qs ( string_new )
            ( string_push_int qs q )
            : String sh ( string_new )
            ( string_push_int sh * 8 / q 2 )
            ( string_push_str t ( string_data ( string_replace ( string_replace ( string_from ? == % q 2 0 `                sQ += (float)(signed char)((lo >> SH) & 255u) * x@;
` `                sQ += (float)(signed char)((hi >> SH) & 255u) * x@;
` ) `SH` ( string_data sh ) ) `Q` ( string_data qs ) ) ) )
            = q + q 1
        }
        ( string_push_str t `            }
` )
        ( string_push_str o ( string_data ( string_replace t `@` ( string_data ks ) ) ) )
        = k + k 1
    }
    = q 0
    ~ < q 8 {
        : String e ( string_new )
        ( string_push_str e ? < q 4 `((e0 >> ` `((e1 >> ` ) ( string_push_int e * 8 % q 4 ) ( string_push_str e `) & 255u)` )
        ( string_push_str o `            a` ) ( string_push_int o q ) ( string_push_str o ` += ` )
        ( string_push_str o ( string_data ( _lk_mx4_scale ( string_data e ) ) ) )
        ( string_push_str o ` * s` ) ( string_push_int o q ) ( string_push_str o `;\n` )
        = q + q 1
    }
    ( string_push_str o `        }
    }
}
int at = lane * 128 + 8 * rw;
` )
    = q 0
    ~ < q 8 { ( string_push_str o `ST(red, at + ` ) ( string_push_int o q ) ( string_push_str o `, a` ) ( string_push_int o q ) ( string_push_str o `);\n` ) = q + q 1 }
    // (a row's 32 sums, folded 16, 8, 4, 2, 1 apart)
    ( string_push_str o `SYNC();
if (tid < 128 && any) {
    int row = (int)tid;
    for (int m = 16; m > 0; m >>= 1) {
        for (int i = 0; i < m; i++) { ST(red, i * 128 + row, LD(red, i * 128 + row) + LD(red, (i + m) * 128 + row)); }
    }
    ST(y, a * rows + r0 + row, LD(red, row));
}` )
    ^ o
}

// The decoding of a tile's step from columns, for __lk_gemm's text: a thread
// four rows of four columns, a word of the tile's.
@ __lk_gemm_cols_dq → String {
    : ~ String o ( string_from `    int rq = (int)(tid >> 3);
    int ch = (int)(tid >> 2) & 1;
    int tw = (int)(tid & 3);
    long long gb = rbase + blk * rows * 17;
    long long r4 = row0 + 4 * rq;
    unsigned int ex = LD32(W, gb + r4);
    long long ca = gb + rows + (rows / 2) * (16 * ch + 2 * tw) + r4 / 2;
    unsigned int va = LD16(W, ca) | (LD16(W, ca + rows / 2) << 16);
    unsigned int vb = LD16(W, ca + 8 * (rows / 2)) | (LD16(W, ca + 9 * (rows / 2)) << 16);
    unsigned int la = 0u;
    unsigned int ha = 0u;
    unsigned int lb = 0u;
    unsigned int hb = 0u;
` )
    ( string_push_str o ( string_data ( _lk_mx4_nib `va` `la` `ha` ) ) )
    ( string_push_str o ( string_data ( _lk_mx4_nib `vb` `lb` `hb` ) ) )
    : ~ i r 0
    ~ < r 4 {
        : String sh ( string_new )
        ( string_push_int sh * 8 / r 2 )
        : String e ( string_from `((ex >> ` )
        ( string_push_int e * 8 r )
        ( string_push_str e `) & 255u)` )
        : ~ String t ( string_from `    {
        float dsc = SCALE;
        float p0 = dsc * (float)(signed char)((LA >> SH) & 255u);
        float p1 = dsc * (float)(signed char)((LA >> (SH + 16)) & 255u);
        float p2 = dsc * (float)(signed char)((LB >> SH) & 255u);
        float p3 = dsc * (float)(signed char)((LB >> (SH + 16)) & 255u);
        ST(ws, (4 * rq + ROW) * 12 + 4 * ch + tw, (long long)HPACK2(p0, p1) | ((long long)HPACK2(p2, p3) << 32));
    }
` )
        = t ( string_replace ( string_replace ( string_replace t `LA` ? == % r 2 0 `la` `ha` ) `LB` ? == % r 2 0 `lb` `hb` ) `SH` ( string_data sh ) )
        : String rs ( string_new )
        ( string_push_int rs r )
        ( string_push_str o ( string_data ( string_replace ( string_replace t `SCALE` ( string_data ( _lk_mx4_scale ( string_data e ) ) ) ) `ROW` ( string_data rs ) ) ) )
        = r + r 1
    }
    ^ o
}

// __lk_gemm's text with that instead of a row's decoding (which the marker
// stands for) and its stores.
@ _lk_gemm_cols → String {
    : String gen ( _lk_gemm 17 32 `@` )
    : String o ( string_replace gen `@    int wo = drow * 12 + 4 * dhf;
    ST(ws, wo, (long long)HPACK2(v0, v1) | ((long long)HPACK2(v8, v9) << 32));
    ST(ws, wo + 1, (long long)HPACK2(v2, v3) | ((long long)HPACK2(v10, v11) << 32));
    ST(ws, wo + 2, (long long)HPACK2(v4, v5) | ((long long)HPACK2(v12, v13) << 32));
    ST(ws, wo + 3, (long long)HPACK2(v6, v7) | ((long long)HPACK2(v14, v15) << 32));
` ( string_data ( __lk_gemm_cols_dq ) ) )
    ^ ( string_replace o `long long rbase = woff + grow * nblk * 17;` `long long rbase = woff + (grow - grow % rstride) * nblk * 17;` )
}
