// nurllama/src/siftkern.nu — a few thousand of a long row's scores, picked by
// the whole device.
//
// The keys a position attends to are the topkb best of all it has before it.
// lk_qsa_select finds them with a block of threads a position, which waits for
// memory once for every sixteen scores it reads and reads them six times: 0.9 ms
// for a row of a million. Here most of them are ruled out first:
//
//   nl_sel_guess   a sample of 8192 scores says where the topkb-th lies, a
//                  little too low on purpose
//   nl_sel_sift    256 threads to every 4096 scores keep what is not below it,
//                  in order, each with its number
//   nl_sel_pick    a block a position picks among those — the same picks: every
//                  score that was ruled out is below topkb others
//
// A row whose sample misled (fewer kept than asked for, or too many for one
// block) is marked in the last place of its scores, which is no key's,
// and lk_qsa_select's kernel does it.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `deps/gpukit/src/gpukit.nu`
$ `deps/gpukit/src/dev.nu`
$ `kernels.nu`

// The scores a block of the sift takes, the most it leaves a pick, and the
// rows from which it is worth its launches.
: i SEL_SEG 4096

: i SEL_CAP 8192

: i SEL_MIN 32768

// What a kernel of whole blocks asks of a row before it does anything: is it
// done?
@ lk_sel_done → s { ^ `LD(isc, b * maxblk + maxblk - 1) >= 0.0f` }

// What the three share: the position, its row, its list.
@ __sel_head → String {
    ^ ( string_from `long long pos = pos0 + b0 + b;
int ncb = (int)((pos + 1) / kp);
long long ib = (b0 + b) * (lmax + 1);
long long base = b * maxblk;
` )
}

// `red` holds a warp's counts of its keys by digit, four words of four; the
// digit the r-th largest key has is put in front of `lo`, `above` the keys
// over it.
@ __sel_digit s rank → String {
    ^ ( string_replace ( string_from `        for (int off = 16; off > 0; off >>= 1) { w0 += SHFL_XOR(w0, off); w1 += SHFL_XOR(w1, off); w2 += SHFL_XOR(w2, off); w3 += SHFL_XOR(w3, off); }
        if (lane < 4) { ST(red, wv * 4 + lane, lane < 2 ? (lane == 0 ? w0 : w1) : (lane == 2 ? w2 : w3)); }
        SYNC();
        if (tid < 16) {
            long long all = 0;
            for (int w = 0; w < 16; w++) { all += (LD(red, w * 4 + (tid >> 2)) >> ((tid & 3) * 16)) & 65535; }
            ST(red, 64 + tid, all);
        }
        SYNC();
        if (done == 0) {
            unsigned int part = 0;
            int found = 0;
            for (int d = 15; d >= 0; d--) {
                long long nd = LD(red, 64 + d);
                if (found == 0) {
                    if (above + nd >= RANK) { found = 1; part = (unsigned int)d; done = above + nd == RANK ? 1 : 0; } else { above += nd; }
                }
            }
            lo += part << shift;
        }
        SYNC();
` ) `RANK` rank )
}

// Key x counted under its digit.
@ __sel_count s x → String {
    ^ ( string_replace ( string_from `            unsigned int d = ((unsigned int)(FKEY(X) + 2147483648) - lo) >> shift;
            long long one = d < 16 ? (long long)1 << ((d & 3) * 16) : 0;
            w0 += d < 4 ? one : 0; w1 += d >> 2 == 1 ? one : 0; w2 += d >> 2 == 2 ? one : 0; w3 += d >> 2 == 3 ? one : 0;
` ) `X` x )
}

@ __sel_guess_body → String {
    : ~ String o ( string_from `SHARED_F(v, 8192);
SHARED_L(red, 80);
long long b = bid;
` )
    ( string_push_str o ( string_data ( __sel_head ) ) )
    ( string_push_str o `int lane = (int)(tid & 31);
int wv = (int)(tid >> 5);
for (int j = (int)tid; j < 8192; j += 512) { ST(v, j, LD(isc, base + (((long long)j * ncb) >> 13))); }
SYNC();
float share = 8192.0f * (float)topkb / (float)ncb;
long long rank = (long long)(share + 3.0f * sqrtf(share)) + 2;
unsigned int lo = 0;
long long above = 0;
int done = 0;
for (int pass = 0; pass < 6; pass++) {
    int shift = 28 - 4 * pass;
    long long w0 = 0;
    long long w1 = 0;
    long long w2 = 0;
    long long w3 = 0;
    done = 0;
    for (int j = (int)tid; j < 8192; j += 512) {
` )
    ( string_push_str o ( string_data ( __sel_count `LD(v, j)` ) ) )
    ( string_push_str o `    }
` )
    ( string_push_str o ( string_data ( __sel_digit `rank` ) ) )
    ( string_push_str o `}
if (tid == 0) { ST(idx, ib + 1, (float)(lo >> 16)); ST(idx, ib + 2, (float)(lo & 65535)); }` )
    ^ o
}

@ __sel_sift_body → String {
    : ~ String o ( string_from `SHARED_L(red, 8);
long long nseg = (maxblk + 4095) / 4096;
long long b = bid / nseg;
long long start = (bid % nseg) * 4096;
` )
    ( string_push_str o ( string_data ( __sel_head ) ) )
    ( string_push_str o `int lane = (int)(tid & 31);
int wv = (int)(tid >> 5);
unsigned int lo = ((unsigned int)LD(idx, ib + 1) << 16) + (unsigned int)LD(idx, ib + 2);
int k0 = (int)(start + 16 * tid);
int gm = 0;
` )
    : ~ i g 0
    ~ < g 4 {
        : ~ String t ( string_from `{
    float x0; float x1; float x2; float x3;
    LD4(isc, base + k0 + @g, x0, x1, x2, x3);
` )
        : ~ i e 0
        ~ < e 4 {
            : String es ( string_new )
            ( string_push_int es e )
            ( string_push_str t ( string_data ( string_replace ( string_from `    gm |= k0 + @g + @e < ncb && (unsigned int)(FKEY(x@e) + 2147483648) >= lo ? 1 << (@g + @e) : 0;
` ) `@e` ( string_data es ) ) ) )
            = e + e 1
        }
        ( string_push_str t `}
` )
        : String gs ( string_new )
        ( string_push_int gs * 4 g )
        ( string_push_str o ( string_data ( string_replace t `@g` ( string_data gs ) ) ) )
        = g + g 1
    }
    ( string_push_str o `int pg = gm - ((gm >> 1) & 21845);
pg = (pg & 13107) + ((pg >> 2) & 13107);
pg = (pg + (pg >> 4)) & 3855;
int all = (pg + (pg >> 8)) & 31;
int at = 0;
for (int off = 1; off < 32; off <<= 1) {
    int o = SHFL_XOR(all, off);
    at += (lane & off) != 0 ? o : 0;
    all += o;
}
if (lane == 0) { ST(red, wv, all); }
SYNC();
int total = 0;
for (int w = 0; w < 8; w++) {
    int c = (int)LD(red, w);
    at += w < wv ? c : 0;
    total += c;
}
// (its number and its score, after how many there are)
while (gm != 0) {
    int low = gm & (0 - gm);
    int k = k0 + (int)(FKEY((float)low) >> 23) - 127;
    long long to = start + 1 + 2 * (long long)at;
    if (at < 2047 && to + 1 < maxblk) {
        ST(scr, base + to, LD(isc, base + k));
        ST(scr, base + to + 1, (float)k);
    }
    at++;
    gm ^= low;
}
if (tid == 0) { ST(scr, base + start, (float)(2 * total + 1 > (maxblk - start < 4096 ? maxblk - start : 4096) ? 1048576 : total)); }` )
    ^ o
}

@ __sel_pick_body → String {
    : ~ String o ( string_from `SHARED_F(v, 8192);
SHARED_L(red, 80);
SHARED_F(pre, 1024);
long long b = bid;
` )
    ( string_push_str o ( string_data ( __sel_head ) ) )
    ( string_push_str o `int lane = (int)(tid & 31);
int wv = (int)(tid >> 5);
int nseg = (int)((maxblk + 4095) / 4096);
// (how many the segments before each one kept)
int all = tid < nseg ? (int)LD(scr, base + 4096 * tid) : 0;
int at = 0;
for (int off = 1; off < 32; off <<= 1) {
    int o = SHFL_XOR(all, off);
    at += (lane & off) != 0 ? o : 0;
    all += o;
}
if (lane == 0) { ST(red, wv, all); }
SYNC();
int total = 0;
for (int w = 0; w < 16; w++) {
    int c = (int)LD(red, w);
    at += w < wv ? c : 0;
    total += c;
}
ST(pre, tid, (float)at);
SYNC();
bool ok = total >= topkb && total <= 8192;
int n = ok ? total : 0;
for (int i = (int)tid; i < n; i += 512) {
    int s0 = 0;
    int s1 = nseg;
    while (s1 - s0 > 1) { int m = (s0 + s1) >> 1; if ((int)LD(pre, m) <= i) { s0 = m; } else { s1 = m; } }
    ST(v, i, LD(scr, base + 4096 * (long long)s0 + 1 + 2 * (long long)(i - (int)LD(pre, s0))));
}
SYNC();
unsigned int lo = 0;
long long above = 0;
int done = 0;
for (int pass = 0; pass < 8; pass++) {
    int shift = 28 - 4 * pass;
    long long w0 = 0;
    long long w1 = 0;
    long long w2 = 0;
    long long w3 = 0;
    if (done == 0) {
        for (int i = (int)tid; i < n; i += 512) {
` )
    ( string_push_str o ( string_data ( __sel_count `LD(v, i)` ) ) )
    ( string_push_str o `        }
    }
` )
    ( string_push_str o ( string_data ( __sel_digit `topkb` ) ) )
    ( string_push_str o `}
long long ks = (long long)lo - 2147483648 - (done != 0 ? 1 : 0);
int need = done != 0 ? 0 : (int)(topkb - above);
int gm = 0;
int em = 0;
int i0 = 16 * (int)tid;
for (int q = 0; q < 16; q++) {
    long long y = i0 + q < n ? FKEY(LD(v, i0 + q)) : -4294967296;
    gm |= y > ks ? 1 << q : 0;
    em |= y == ks ? 1 << q : 0;
}
int pg = gm - ((gm >> 1) & 21845);
int pe = em - ((em >> 1) & 21845);
pg = (pg & 13107) + ((pg >> 2) & 13107);
pe = (pe & 13107) + ((pe >> 2) & 13107);
pg = (pg + (pg >> 4)) & 3855;
pe = (pe + (pe >> 4)) & 3855;
int gc = (pg + (pg >> 8)) & 31;
int ec = (pe + (pe >> 8)) & 31;
int gb = 0;
int eb = 0;
for (int off = 1; off < 32; off <<= 1) {
    int g1 = SHFL_XOR(gc, off);
    int e1 = SHFL_XOR(ec, off);
    gb += (lane & off) != 0 ? g1 : 0;
    eb += (lane & off) != 0 ? e1 : 0;
    gc += g1;
    ec += e1;
}
if (lane == 0) { ST(red, wv, gc); ST(red, 16 + wv, ec); }
SYNC();
for (int w = 0; w < wv; w++) { gb += (int)LD(red, w); eb += (int)LD(red, 16 + w); }
for (int q = 0; q < 16; q++) {
    int g1 = (gm >> q) & 1;
    int e1 = (em >> q) & 1;
    if (g1 != 0 || (e1 != 0 && eb < need)) {
        int i = i0 + q;
        int s0 = 0;
        int s1 = nseg;
        while (s1 - s0 > 1) { int m = (s0 + s1) >> 1; if ((int)LD(pre, m) <= i) { s0 = m; } else { s1 = m; } }
        long long tok = (long long)LD(scr, base + 4096 * (long long)s0 + 2 + 2 * (long long)(i - (int)LD(pre, s0))) * kp;
        long long to = ib + 1 + (long long)(gb + (eb < need ? eb : need)) * kp;
        for (int t = 0; t < kp; t++) { ST(idx, to + t, (float)(tok + t)); }
    }
    gb += g1;
    eb += e1;
}
long long tail0 = (long long)ncb * kp;
for (long long t = tail0 + tid; ok && t <= pos; t += 512) { ST(idx, ib + 1 + topkb * kp + (t - tail0), (float)t); }
if (tid == 0 && ok) { ST(idx, ib, (float)(topkb * kp + (pos - tail0 + 1))); }
if (tid == 0) { ST(isc, base + maxblk - 1, ok ? 1.0f : -1.0f); }` )
    ^ o
}

// lk_qsa_select_b for rows past SEL_MIN blocks on CUDA with a quantised cache:
// every position of the batch past its budget. F with nothing recorded: not
// such rows.
@ lk_sel_sift GpuKit kit GkBuf isc GkBuf scr GkBuf idx i kp i topkb i lmax i pos0 i b0 i batch i maxblk inout ( Vec GkLaunch ) plan → b {
    ? | | != 0 ( nurl_str_eq ( gk_backend kit ) `cpu` ) <= maxblk SEL_MIN | > maxblk * 512 SEL_SEG != 0 % maxblk 4 { ^ F } {}
    ? | | >= / + + pos0 b0 batch kp - maxblk 1 <= / + + pos0 b0 1 kp topkb | != 0 % . isc dptr 16 > * 2 topkb SEL_CAP { ^ F } {}
    : ~ b ok T
    : ~ i k 0
    ~ < k 3 {
        : ~ GkCall c ( gk_call_new )
        ( gk_call_i64 c `b0` b0 )
        ? < k 2 { ( gk_call_dev_in c `isc` isc ) } { ( gk_call_dev c `isc` isc ) }
        ? == k 1 { ( gk_call_dev c `scr` scr ) } {}
        ? == k 2 { ( gk_call_dev_in c `scr` scr ) } {}
        ? == k 1 { ( gk_call_dev_in c `idx` idx ) } { ( gk_call_dev c `idx` idx ) }
        ( gk_call_i64 c `kp` kp ) ( gk_call_i64 c `topkb` topkb ) ( gk_call_i64 c `lmax` lmax )
        : String ppos ( _lk_pscalar c `pos0` pos0 0 1 )
        ( gk_call_i64 c `batch` batch ) ( gk_call_i64 c `maxblk` maxblk )
        : String body ( string_concat ppos ? == k 0 ( __sel_guess_body ) ? == k 1 ( __sel_sift_body ) ( __sel_pick_body ) )
        : i seg / + maxblk 4095 SEL_SEG
        = ok & ok ( _lk_rec kit c ? == k 0 `nl_sel_guess` ? == k 1 `nl_sel_sift` `nl_sel_pick` ( string_data body ) ? == k 1 * batch seg batch ? == k 1 256 512 plan )
        = k + k 1
    }
    ^ ok
}
