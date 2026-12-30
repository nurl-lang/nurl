// fluid3d/pressure.nu — the pressure that takes the divergence out of a flow.
//
// One equation a cell: diag·p − Σ w·p(neighbour) = b, over the cells whose diag is
// above 0; every other cell's p is 0. The word of a cell holds the w of its three
// lower faces, a byte each: how open the face between two wet cells is. What an open
// side or a free surface adds stands in diag alone, so walls, obstacles, open air and
// water with a surface are one kind of system.
//
// Conjugate gradients, each step helped by one V-cycle of a multigrid whose grids
// halve in every direction. The cycle is symmetric: red then black on the way down,
// black then red on the way up.

$ `stdlib/core/vec.nu`
$ `kit.nu`

: Level { i nx i ny i nz GkBuf w GkBuf d GkBuf x GkBuf b GkBuf t }

: Pressure {
    GpuKit kit
    ( Vec Level ) levels  // the first one's x and b are the cycle's result and the residual
    GkBuf s  // the direction
    GkBuf q  // and the operator on it
    Reduce red
    i smooth  // red-black rounds before and after each coarser grid
    i steps  // of conjugate gradients, at most
    f enough  // the greatest divergence left that is good enough, in units of b
    f left  // what was left, and after how many steps
    i took
}

@ _cell_src → s {
    ^ `int nx = (int)gx; int ny = (int)gy; int nz = (int)gz; int sy = nx; int sz = nx * ny;
`
}

@ __size inout GkCall c Level l → v { ( gk_call_i64 c `gx` . l nx ) ( gk_call_i64 c `gy` . l ny ) ( gk_call_i64 c `gz` . l nz ) }

@ __cells Level l → i { ^ * * . l nx . l ny . l nz }

@ pressure_new GpuKit kit i nx i ny i nz → Pressure {
    : ( Vec Level ) ls ( vec_new [Level] )
    : ~ i x nx
    : ~ i y ny
    : ~ i z nz
    : ~ b more T
    ~ more {
        : i n * * x y z
        ( vec_push [Level] ls @ Level { x y z ( fl_f32 kit n ) ( fl_f32 kit n ) ( fl_f32 kit n ) ( fl_f32 kit n ) ( fl_f32 kit n ) } )
        ? | | <= x 4 <= y 4 <= z 4 { = more F } {
            = x / + x 1 2
            = y / + y 1 2
            = z / + z 1 2
        }
    }
    : i n0 * * nx ny nz
    ^ @ Pressure { ( GpuKit_share kit ) ls ( fl_f32 kit n0 ) ( fl_f32 kit n0 ) ( reduce_new kit n0 8 ) 2 12 1.0e-3 0.0 0 }
}

@ pressure_ok Pressure p → b {
    ~ l . p levels { ? & & & & ( gk_buf_ok . l w ) ( gk_buf_ok . l d ) ( gk_buf_ok . l x ) ( gk_buf_ok . l b ) ( gk_buf_ok . l t ) {} { ^ F } }
    ^ & & ( gk_buf_ok . p s ) ( gk_buf_ok . p q ) ( gk_buf_ok . . p red out )
}

// Where the words and diags go that the caller writes; pressure_grids makes the
// coarser ones after them.
@ pressure_words Pressure p → GkBuf { ^ . ( vec_at [Level] . p levels 0 ) w }

@ pressure_diag Pressure p → GkBuf { ^ . ( vec_at [Level] . p levels 0 ) d }

@ pressure_rhs Pressure p → GkBuf { ^ . ( vec_at [Level] . p levels 0 ) b }

// A coarse face is as open as its four fine ones together. What a fine cell has in
// its diag beyond its faces is a surface where p = 0, 1 / that far from its middle:
// seen from the coarse cell's middle it is half a fine cell further.
@ __coarse_src → s {
    ^ `
int cx = (int)hx; int cy = (int)hy; int cz = (int)hz; if (gid >= (long long)cx * cy * cz) { return; }
int I = (int)(gid % cx); int J = (int)((gid / cx) % cy); int K = (int)(gid / ((long long)cx * cy));
FN(float, dia, int i, int j, int k) { return i < nx && j < ny && k < nz ? LD(d, (k * ny + j) * nx + i) : 0.0f; }
FN(unsigned int, wrd, int i, int j, int k) { return i < nx && j < ny && k < nz ? AS_UINT(LD(w, (k * ny + j) * nx + i)) : 0u; }
unsigned int ax = 0u; unsigned int ay = 0u; unsigned int az = 0u; unsigned int bx = 0u; unsigned int by = 0u; unsigned int bz = 0u; float e = 0.0f; bool wet = false;
for (int a = 0; a < 8; a++) {
    int i = 2 * I + (a & 1); int j = 2 * J + ((a >> 1) & 1); int k = 2 * K + (a >> 2); float dd = dia(i, j, k); if (dd <= 0.0f) { continue; } wet = true;
    unsigned int v = wrd(i, j, k); unsigned int vx = wrd(i + 1, j, k) & 255u; unsigned int vy = (wrd(i, j + 1, k) >> 8) & 255u; unsigned int vz = (wrd(i, j, k + 1) >> 16) & 255u;
    if ((a & 1) == 0) { ax += v & 255u; } else { bx += vx; }
    if ((a & 2) == 0) { ay += (v >> 8) & 255u; } else { by += vy; }
    if ((a & 4) == 0) { az += (v >> 16) & 255u; } else { bz += vz; }
    float more = dd - (float)((v & 255u) + ((v >> 8) & 255u) + ((v >> 16) & 255u) + vx + vy + vz) * 0.003921569f; if (more > 0.01f) { e += 0.25f * 2.0f * more / (1.0f + 0.5f * more); }
}
ax = (ax + 2u) / 4u; ay = (ay + 2u) / 4u; az = (az + 2u) / 4u; bx = (bx + 2u) / 4u; by = (by + 2u) / 4u; bz = (bz + 2u) / 4u;
ST(ow, gid, AS_FLOAT(ax | (ay << 8) | (az << 16)));
ST(od, gid, wet ? (float)(ax + ay + az + bx + by + bz) * 0.003921569f + e : 0.0f);
`
}

@ pressure_grids Pressure p → b {
    : ~ b ok T
    : ~ i k 1
    ~ < k ( vec_len [Level] . p levels ) {
        : Level a ( vec_at [Level] . p levels - k 1 )
        : Level o ( vec_at [Level] . p levels k )
        : ~ GkCall c ( gk_call_new )
        ( gk_call_dev_in c `w` . a w ) ( gk_call_dev_in c `d` . a d ) ( gk_call_dev c `ow` . o w ) ( gk_call_dev c `od` . o d )
        ( __size c a ) ( gk_call_i64 c `hx` . o nx ) ( gk_call_i64 c `hy` . o ny ) ( gk_call_i64 c `hz` . o nz )
        = ok & ok ( fl_go . p kit c `fl_mg_coarse` \ → String { ^ ( fl_join ( _cell_src ) ( __coarse_src ) ) } ( __cells o ) )
        = k + k 1
    }
    ^ ok
}

// Σ w·x over a cell's neighbours.
@ __around_src → s {
    ^ `
FN(float, around, int c, int i, int j, int k) {
    unsigned int v = AS_UINT(LD(w, c)); float s = 0.0f;
    if (i > 0) { s += (float)(v & 255u) * LD(x, c - 1); }
    if (j > 0) { s += (float)((v >> 8) & 255u) * LD(x, c - sy); }
    if (k > 0) { s += (float)((v >> 16) & 255u) * LD(x, c - sz); }
    if (i < nx - 1) { s += (float)(AS_UINT(LD(w, c + 1)) & 255u) * LD(x, c + 1); }
    if (j < ny - 1) { s += (float)((AS_UINT(LD(w, c + sy)) >> 8) & 255u) * LD(x, c + sy); }
    if (k < nz - 1) { s += (float)((AS_UINT(LD(w, c + sz)) >> 16) & 255u) * LD(x, c + sz); }
    return s * 0.003921569f;
}
`
}

// Half a round: the cells of one colour. `first`: nothing is known yet, so the cells
// of the first colour are b / diag and the others 0.
@ __relax GpuKit kit Level l i color b first → b {
    : i hx / + . l nx 1 2
    : ~ GkCall c ( gk_call_new )
    ? first {
        ( gk_call_dev_in c `d` . l d ) ( gk_call_dev_in c `b` . l b ) ( gk_call_dev c `x` . l x ) ( __size c l ) ( gk_call_i64 c `color` color )
        ^ ( fl_go kit c `fl_mg_first` \ → String { ^ ( fl_join ( _cell_src ) `
if (gid >= (long long)sz * nz) { return; } int i = (int)(gid % nx); int j = (int)((gid / nx) % ny); int k = (int)(gid / sz); float a = LD(d, gid);
ST(x, gid, a > 0.0f && ((i + j + k) & 1) == (int)color ? LD(b, gid) / a : 0.0f);
` ) } ( __cells l ) )
    } {}
    ( gk_call_dev_in c `w` . l w ) ( gk_call_dev_in c `d` . l d ) ( gk_call_dev_in c `b` . l b ) ( gk_call_dev c `x` . l x ) ( __size c l ) ( gk_call_i64 c `color` color )
    ^ ( fl_go kit c `fl_mg_relax` \ → String { ^ ( fl_join3 ( _cell_src ) ( __around_src ) `
int hx = (nx + 1) / 2; if (gid >= (long long)hx * ny * nz) { return; } int j = (int)((gid / hx) % ny); int k = (int)(gid / ((long long)hx * ny)); int i = 2 * (int)(gid % hx) + ((j + k + (int)color) & 1); if (i >= nx) { return; }
int c = k * sz + j * sy + i; float a = LD(d, c); if (a <= 0.0f) { return; }
ST(x, c, (LD(b, c) + around(c, i, j, k)) / a);
` ) } * * hx . l ny . l nz )
}

@ __residual GpuKit kit Level l GkBuf x GkBuf b GkBuf out → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `w` . l w ) ( gk_call_dev_in c `d` . l d ) ( gk_call_dev_in c `b` b ) ( gk_call_dev_in c `x` x ) ( gk_call_dev c `o` out ) ( __size c l )
    ^ ( fl_go kit c `fl_mg_residual` \ → String { ^ ( fl_join3 ( _cell_src ) ( __around_src ) `
if (gid >= (long long)sz * nz) { return; } int c = (int)gid; int i = c % nx; int j = (c / nx) % ny; int k = c / sz; float a = LD(d, c);
ST(o, c, a > 0.0f ? LD(b, c) - a * LD(x, c) + around(c, i, j, k) : 0.0f);
` ) } ( __cells l ) )
}

@ __restrict GpuKit kit Level f Level o → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `r` . f t ) ( gk_call_dev_in c `d` . o d ) ( gk_call_dev c `o` . o b ) ( __size c f )
    ( gk_call_i64 c `hx` . o nx ) ( gk_call_i64 c `hy` . o ny ) ( gk_call_i64 c `hz` . o nz )
    ^ ( fl_go kit c `fl_mg_restrict` \ → String { ^ ( fl_join ( _cell_src ) `
int cx = (int)hx; int cy = (int)hy; int cz = (int)hz; if (gid >= (long long)cx * cy * cz) { return; } if (LD(d, gid) <= 0.0f) { ST(o, gid, 0.0f); return; }
int I = 2 * (int)(gid % cx); int J = 2 * (int)((gid / cx) % cy); int K = 2 * (int)(gid / ((long long)cx * cy)); float s = 0.0f;
for (int k = K; k < K + 2 && k < nz; k++) { for (int j = J; j < J + 2 && j < ny; j++) { int c = k * sz + j * sy + I; s += LD(r, c) + (I + 1 < nx ? LD(r, c + 1) : 0.0f); } }
ST(o, gid, s * 0.5f);
` ) } ( __cells o ) )
}

@ __prolong GpuKit kit Level f Level o → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev c `x` . f x ) ( gk_call_dev_in c `d` . f d ) ( gk_call_dev_in c `e` . o x ) ( __size c f )
    ( gk_call_i64 c `hx` . o nx ) ( gk_call_i64 c `hy` . o ny ) ( gk_call_i64 c `hz` . o nz )
    ^ ( fl_go kit c `fl_mg_prolong` \ → String { ^ ( fl_join ( _cell_src ) `
if (gid >= (long long)sz * nz) { return; } if (LD(d, gid) <= 0.0f) { return; } int cx = (int)hx; int cy = (int)hy; int cz = (int)hz;
int I = (int)(gid % nx) >> 1; int J = (int)((gid / nx) % ny) >> 1; int K = (int)(gid / sz) >> 1;
ST(x, gid, LD(x, gid) + LD(e, ((long long)K * cy + J) * cx + I));
` ) } ( __cells f ) )
}

// The rounds of the last level by one thread: where a launch costs more than its few
// cells (the CPU backend). The same numbers as round by round.
@ __bottom GpuKit kit Level l i rounds → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `w` . l w ) ( gk_call_dev_in c `d` . l d ) ( gk_call_dev_in c `b` . l b ) ( gk_call_dev c `x` . l x ) ( __size c l ) ( gk_call_i64 c `rounds` rounds )
    ^ ( fl_go kit c `fl_mg_bottom` \ → String { ^ ( fl_join3 ( _cell_src ) ( __around_src ) `
if (gid > 0) { return; } for (int c = 0; c < sz * nz; c++) { ST(x, c, 0.0f); }
for (int r = 0; r < 4 * (int)rounds; r++) {
    int color = r < 2 * (int)rounds ? (r & 1) : 1 - (r & 1); int c = 0;
    for (int k = 0; k < nz; k++) { for (int j = 0; j < ny; j++) { for (int i = 0; i < nx; i++, c++) { if (((i + j + k) & 1) == color) { float a = LD(d, c); if (a > 0.0f) { ST(x, c, (LD(b, c) + around(c, i, j, k)) / a); } } } } }
}
` ) } 1 )
}

// x ← about A⁻¹ b on the level k.
@ __cycle Pressure p i k → b {
    : GpuKit kit . p kit
    : Level l ( vec_at [Level] . p levels k )
    : b last == k - ( vec_len [Level] . p levels ) 1
    : i rounds ? last 8 . p smooth
    ? & & last ( gpu_is_cpu ) < ( __cells l ) 1025 { ^ ( __bottom kit l rounds ) } {}
    : ~ b ok & ( __relax kit l 0 T ) ( __relax kit l 1 F )
    : ~ i j 1
    ~ < j rounds { = ok & & ok ( __relax kit l 0 F ) ( __relax kit l 1 F ) = j + j 1 }
    ? last {} {
        : Level o ( vec_at [Level] . p levels + k 1 )
        = ok & & & & ok ( __residual kit l . l x . l b . l t ) ( __restrict kit l o ) ( __cycle p + k 1 ) ( __prolong kit l o )
    }
    = j 0
    ~ < j rounds { = ok & & ok ( __relax kit l 1 F ) ( __relax kit l 0 F ) = j + j 1 }
    ^ ok
}

@ __apply Pressure p → b {
    : Level l ( vec_at [Level] . p levels 0 )
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `w` . l w ) ( gk_call_dev_in c `d` . l d ) ( gk_call_dev_in c `x` . p s ) ( gk_call_dev c `o` . p q ) ( __size c l )
    ^ ( fl_go . p kit c `fl_cg_apply` \ → String { ^ ( fl_join3 ( _cell_src ) ( __around_src ) `
if (gid >= (long long)sz * nz) { return; } int c = (int)gid; float a = LD(d, c); ST(o, c, a > 0.0f ? a * LD(x, c) - around(c, c % nx, (c / nx) % ny, c / sz) : 0.0f);
` ) } ( __cells l ) )
}

// The mean of b over the wet cells goes out of it: in a closed box nothing else has
// an answer.
@ __level_out Pressure p → b {
    : GpuKit kit . p kit
    : Level l ( vec_at [Level] . p levels 0 )
    : i n ( __cells l )
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `d` . l d ) ( gk_call_dev c `o` . p q ) ( gk_call_i64 c `n` n )
    ? & & ( fl_go kit c `fl_cg_wet` \ → String { ^ ( fl_text `if (gid < n) { ST(o, gid, LD(d, gid) > 0.0f ? 1.0f : 0.0f); }` ) } n ) ( fl_dot kit . p red . p q . l b n 4 ) ( fl_dot kit . p red . p q . p q n 5 ) {} { ^ F }
    : ~ GkCall g ( gk_call_new )
    ( gk_call_dev_in g `m` . p q ) ( gk_call_dev_in g `sc` . . p red out ) ( gk_call_dev g `b` . l b ) ( gk_call_i64 g `n` n )
    ^ ( fl_go kit g `fl_cg_level` \ → String { ^ ( fl_text `if (gid < n) { ST(b, gid, LD(m, gid) > 0.0f ? LD(b, gid) - (float)(LD(sc, 4) / fmax(LD(sc, 5), 1.0)) : 0.0f); }` ) } n )
}

// Solves for `x`, beginning from what it holds; the right side stands in
// pressure_rhs and is used up. `closed`: p is known nowhere (walls all round).
@ pressure_solve inout Pressure p GkBuf x b closed → b {
    : GpuKit kit . p kit
    : Level l ( vec_at [Level] . p levels 0 )
    : i n ( __cells l )
    ? closed { ? ( __level_out p ) {} { ^ F } } {}
    ? & ( __residual kit l x . l b . l t ) ( fl_copy kit . l b . l t n ) {} { ^ F }
    : ~ b ok T
    = . p took 0
    ? & ( fl_most kit . p red . l b n 3 ) T {} { ^ F }
    = . p left ( vec_at [f] ( fl_results kit . p red ) 3 )
    : ~ i k 0
    ~ & & ok < k . p steps > . p left . p enough {
        = ok & ( __cycle p 0 ) ( fl_dot kit . p red . l x . l b n ? == k 0 0 2 )
        : ~ GkCall c ( gk_call_new )
        ( gk_call_dev_in c `z` . l x ) ( gk_call_dev c `s` . p s ) ( gk_call_dev c `sc` . . p red out ) ( gk_call_i64 c `n` n ) ( gk_call_i64 c `first` ? == k 0 1 0 )
        = ok & ok ( fl_go kit c `fl_cg_turn` \ → String { ^ ( fl_text `if (gid < n) { double o = LD(sc, 0); ST(s, gid, first > 0 ? LD(z, gid) : LD(z, gid) + (o != 0.0 ? (float)fmin(fabs(LD(sc, 2) / o), 10.0) : 0.0f) * LD(s, gid)); }` ) } n )
        ? > k 0 {
            : ~ GkCall g ( gk_call_new )
            ( gk_call_dev g `sc` . . p red out )
            = ok & ok ( fl_go kit g `fl_cg_keep` \ → String { ^ ( fl_text `if (gid == 0) { ST(sc, 0, LD(sc, 2)); }` ) } 1 )
        } {}
        = ok & & ok ( __apply p ) ( fl_dot kit . p red . p s . p q n 1 )
        // (the cycle is nearly the answer, so a step's length is about 1: a much longer one is
        // a pocket that nothing flows out of, where there is no answer)
        : ~ GkCall g ( gk_call_new )
        ( gk_call_dev_in g `s` . p s ) ( gk_call_dev_in g `q` . p q ) ( gk_call_dev_in g `sc` . . p red out ) ( gk_call_dev g `x` x ) ( gk_call_dev g `r` . l b ) ( gk_call_i64 g `n` n )
        = ok & ok ( fl_go kit g `fl_cg_go` \ → String { ^ ( fl_text `if (gid < n) { double e = LD(sc, 1); float a = e > 0.0 ? (float)fmin(LD(sc, 0) / e, 4.0) : 0.0f; ST(x, gid, LD(x, gid) + a * LD(s, gid)); ST(r, gid, LD(r, gid) - a * LD(q, gid)); }` ) } n )
        = ok & ok ( fl_most kit . p red . l b n 3 )
        = . p left ( vec_at [f] ( fl_results kit . p red ) 3 )
        = k + k 1
    }
    = . p took k
    ^ ok
}
