// packages/nurllama/src/dorykern.nu — what a looped model (dory2) computes
// beside its mixers and FFNs: rows scaled and shifted by vectors that hold for
// every position of a loop.
//
//   lk_rmsnorm_t y ← RMSNorm(x) · w + t: a long row's norm and shift
//   lk_relu_sq   g ← (s · relu(g))²
//   lk_mulrow    y ← y · s
//   lk_gateadd   x ← x + y · s
//   lk_sumto     z ← x + y
//   lk_loop_in   x ← x + t (+ h · u): a loop's entry, x normed
//   lk_loop_out  z ← z + σ(g + b) · a · (x − z): a loop's exit
//
// Every vector is n long, the rows `count` · n.

$ `kernels.nu`

@ lk_relu_sq GpuKit kit GkBuf g f by i n inout ( Vec GkLaunch ) plan → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev c `g` g ) ( gk_call_f64 c `by` by ) ( gk_call_i64 c `n` n )
    ^ ( _lk_ew kit c `nl_relu_sq` `if (gid < n) { float v = LD(g, gid) * (float)by; ST(g, gid, v > 0.0f ? v * v : 0.0f); }` n plan )
}

@ lk_mulrow GpuKit kit GkBuf y GkBuf s_ i n i count inout ( Vec GkLaunch ) plan → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev c `y` y ) ( gk_call_dev_in c `s` s_ ) ( gk_call_i64 c `n` n ) ( gk_call_i64 c `count` count )
    ^ ( _lk_ew kit c `nl_mulrow` `if (gid < n * count) { ST(y, gid, LD(y, gid) * LD(s, gid % n)); }` * n count plan )
}

@ lk_gateadd GpuKit kit GkBuf x GkBuf y GkBuf s_ i n i count inout ( Vec GkLaunch ) plan → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev c `x` x ) ( gk_call_dev_in c `y` y ) ( gk_call_dev_in c `s` s_ ) ( gk_call_i64 c `n` n ) ( gk_call_i64 c `count` count )
    ^ ( _lk_ew kit c `nl_gateadd` `if (gid < n * count) { ST(x, gid, LD(x, gid) + LD(y, gid) * LD(s, gid % n)); }` * n count plan )
}

@ lk_sumto GpuKit kit GkBuf z GkBuf x GkBuf y i n inout ( Vec GkLaunch ) plan → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev c `z` z ) ( gk_call_dev_in c `x` x ) ( gk_call_dev_in c `y` y ) ( gk_call_i64 c `n` n )
    ^ ( _lk_ew kit c `nl_sumto` `if (gid < n) { ST(z, gid, LD(x, gid) + LD(y, gid)); }` n plan )
}

// (`u` none: nothing of h)
@ lk_loop_in GpuKit kit GkBuf x GkBuf t GkBuf h GkBuf u i n i count inout ( Vec GkLaunch ) plan → b {
    : b mix ( gk_buf_ok u )
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev c `x` x ) ( gk_call_dev_in c `t` t ) ( gk_call_dev_in c `h` h ) ( gk_call_dev_in c `u` ? mix u t )
    ( gk_call_i64 c `mix` ? mix 1 0 ) ( gk_call_i64 c `n` n ) ( gk_call_i64 c `count` count )
    ^ ( _lk_ew kit c `nl_loop_in` `if (gid < n * count) {
    long long j = gid % n;
    float v = LD(x, gid) + LD(t, j);
    ST(x, gid, mix != 0 ? v + LD(h, gid) * LD(u, j) : v);
}` * n count plan )
}

@ lk_loop_out GpuKit kit GkBuf z GkBuf x GkBuf g GkBuf b_ GkBuf a i n i count inout ( Vec GkLaunch ) plan → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev c `z` z ) ( gk_call_dev_in c `x` x ) ( gk_call_dev_in c `g` g ) ( gk_call_dev_in c `b` b_ ) ( gk_call_dev_in c `a` a )
    ( gk_call_i64 c `n` n ) ( gk_call_i64 c `count` count )
    ^ ( _lk_ew kit c `nl_loop_out` `if (gid < n * count) {
    long long j = gid % n;
    float zv = LD(z, gid);
    ST(z, gid, zv + LD(a, j) / (1.0f + expf(-(LD(g, gid) + LD(b, j)))) * (LD(x, gid) - zv));
}` * n count plan )
}

@ lk_rmsnorm_t GpuKit kit GkBuf x GkBuf w GkBuf t GkBuf y i n f eps i count inout ( Vec GkLaunch ) plan → b {
    ? & > n 2048 != 0 ( nurl_str_eq ( gk_backend kit ) `cuda` ) {} {
        ^ & ( lk_rmsnorm kit x w y n eps count plan ) ( lk_addrow kit y t n count plan )
    }
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `x` x ) ( gk_call_dev_in c `w` w ) ( gk_call_dev_in c `t` t ) ( gk_call_dev c `y` y )
    ( gk_call_i64 c `n` n ) ( gk_call_f64 c `eps` eps )
    // (lk_rmsnorm_s's, a row a block)
    ^ ( _lk_rec kit c `nl_rmsnorm_kt` `SHARED_F(red, 32);
long long row = bid;
float ss = 0.0f;
for (long long j = tid; j < n; j += 1024) { float v = LD(x, row * n + j); ss += v * v; }
for (int m = 16; m > 0; m >>= 1) { ss += SHFL_XOR(ss, m); }
if ((tid & 31) == 0) { ST(red, tid >> 5, ss); }
SYNC();
float tot = LD(red, tid & 31);
for (int m = 16; m > 0; m >>= 1) { tot += SHFL_XOR(tot, m); }
float inv = rsqrtf(tot / n + (float)eps);
for (long long i = tid; i < n; i += 1024) { ST(y, row * n + i, LD(x, row * n + i) * inv * LD(w, i) + LD(t, i)); }` count 1024 plan )
}
