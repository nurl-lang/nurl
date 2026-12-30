// fluid3d/surface.nu — the skin of a liquid, as a mesh.
//
//   : Part p ( liquid_surface l 2 )      two grid places a cell of the liquid
//
// Every particle is a blob, flattened the way its neighbours lie (after Yu and Turk):
// a calm surface is flat, a sheet is thin, a drop is round. The blobs add up to a field
// that is 1 in the liquid; where it crosses a half is the skin. A cell of the grid that
// the skin passes through holds one vertex, and every edge it crosses is a quad between
// the four cells around: each side of a triangle has its other side, so the mesh is closed.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/floatbits.nu`
$ `deps/scene3d/src/scene.nu`
$ `kit.nu`
$ `flow.nu`
$ `liquid.nu`

// Each particle's blob, into a1 (its middle), bx1 and by1 (the matrix that makes it round).
@ __blobs inout Liquid l → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `a` . l a ) ( gk_call_dev_in c `start` . l start ) ( gk_call_dev c `m` . l a1 ) ( gk_call_dev c `g1` . l bx1 ) ( gk_call_dev c `g2` . l by1 ) ( gk_call_i64 c `n` . l n ) ( _liquid_grid c l )
    ^ ( fl_go . l kit c `fl_blobs` \ → String {
        : ~ String o ( fl_join ( _grid_src ) `
if (gid >= n) { return; } vec4 me = LDV4(a, 4 * gid); vec3 x = vec3(me.x, me.y, me.z); float R = 2.0f; float sw = 0.0f; vec3 sx = vec3(0.0f); vec3 d2 = vec3(0.0f); vec3 od = vec3(0.0f);
` )
        ( string_push_str o ( string_data ( _rows `(int)floorf(x.x - R)` `(int)floorf(x.x + R)` `(int)floorf(x.y - R)` `(int)floorf(x.y + R)` `(int)floorf(x.z - R)` `(int)floorf(x.z + R)` `vec3 d = vec3(a4.x, a4.y, a4.z) - x; float r2 = dot(d, d); if (r2 < R * R) { float r = sqrtf(r2) / R; float w = 1.0f - r * r * r; sw += w; sx += d * w; d2 += d * d * w; od += vec3(d.x * d.y, d.x * d.z, d.y * d.z) * w; }` ) ) )
        ( string_push_str o `
vec3 mean = sx / sw; float k = 1.0f / (0.15f * R * R); vec3 c = (d2 / sw - mean * mean) * k; vec3 e = (od / sw - vec3(mean.x * mean.y, mean.x * mean.z, mean.y * mean.z)) * k; float eps = 0.18f;
float xx = c.x + eps; float yy = c.y + eps; float zz = c.z + eps; float xy = e.x; float xz = e.y; float yz = e.z;
float cx = yy * zz - yz * yz; float cy = xz * yz - xy * zz; float cz = xy * yz - xz * yy; float det = xx * cx + xy * cy + xz * cz; float q = (1.0f + eps) / fmaxf(det, 1e-6f);
float gxx = cx * q; float gxy = cy * q; float gxz = cz * q; float gyy = (xx * zz - xz * xz) * q; float gyz = (xy * xz - xx * yz) * q; float gzz = (xx * yy - xy * xy) * q;
// too few around it to say: a drop
float full = sw / (16.755f * R * R * R); float t = clamp((full - 0.12f) / 0.2f, 0.0f, 1.0f); float s = 1.9f * (1.0f - t); gxx = gxx * t + s; gyy = gyy * t + s; gzz = gzz * t + s; gxy = gxy * t; gxz = gxz * t; gyz = gyz * t;
float D = gxx * (gyy * gzz - gyz * gyz) - gxy * (gxy * gzz - gyz * gxz) + gxz * (gxy * gyz - gyy * gxz); vec3 mid = x + mean * (0.94f * t);
long long w4 = 4 * gid; ST(m, w4, mid.x); ST(m, w4 + 1, mid.y); ST(m, w4 + 2, mid.z); ST(m, w4 + 3, D);
ST(g1, w4, gxx); ST(g1, w4 + 1, gyy); ST(g1, w4 + 2, gzz); ST(g1, w4 + 3, gxy); ST(g2, w4, gxz); ST(g2, w4 + 1, gyz); ST(g2, w4 + 2, 0.0f); ST(g2, w4 + 3, 0.0f);
` )
        ^ o
    } . l n )
}

// Places of the skin's grid along an axis of n cells: two spare on both sides.
@ __fine i n i per → i { ^ + * n per 5 }

// The grid of the skin: x is a place in cells, `room` how far the nearest wall is; beside
// one x is moved a little way off it, where there are particles all round.
@ __beside_src → String {
    ^ ( fl_join3 ( _grid_src ) ( _solid_src ) `
if (gid >= mx * my * mz) { return; } int I = (int)(gid % mx); int J = (int)((gid / mx) % my); int K = (int)(gid / (mx * my)); vec3 x = vec3((float)(I - 2), (float)(J - 2), (float)(K - 2)) / (float)per; float hh = (float)h;
float gap = 0.4f; float room = 9.0f; vec3 y0 = x;
FN(float, wall, float v, float len, bool lo, bool hi) { if (lo) { room = fminf(room, v); if (v < gap) { v = gap; } } if (hi) { room = fminf(room, len - v); if (v > len - gap) { v = len - gap; } } return v; }
x.x = wall(x.x, (float)nx, (open & 1) == 0, (open & 2) == 0); x.y = wall(x.y, (float)ny, true, true); x.z = wall(x.z, (float)nz, (open & 16) == 0, (open & 32) == 0);
if (any > 0) { vec3 org = vec3((float)ox, (float)oy, (float)oz); float d = solid_d(org + y0 * hh) / hh; room = fminf(room, d); if (d < gap && d > -2.5f) { vec3 q = solid_n(org + y0 * hh, 0.5f * hh); x = x + q * (gap - d); } }
` )
}

@ __beside_bind inout GkCall c Liquid l i per → v {
    ( gk_call_i64 c `mx` ( __fine . l nx per ) ) ( gk_call_i64 c `my` ( __fine . l ny per ) ) ( gk_call_i64 c `mz` ( __fine . l nz per ) ) ( gk_call_i64 c `per` per )
    ( _liquid_grid c l ) ( _liquid_place c l ) ( solid_bind c . l map ) ( gk_call_i64 c `any` ? . . l map any 1 0 ) ( gk_call_i64 c `open` ( _liquid_open l ) )
}

@ __field inout Liquid l GkBuf f i per f reach → b {
    : i mx ( __fine . l nx per )
    : i my ( __fine . l ny per )
    : i mz ( __fine . l nz per )
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `a` . l a1 ) ( gk_call_dev_in c `g1` . l bx1 ) ( gk_call_dev_in c `g2` . l by1 ) ( gk_call_dev_in c `start` . l start ) ( gk_call_dev c `f` f ) ( __beside_bind c l per ) ( gk_call_f64 c `reach` reach )
    ^ ( fl_go . l kit c `fl_field` \ → String {
        : ~ String o ( __beside_src )
        ( string_push_str o `
float H = (float)reach; float R = H + 0.45f; float s = 0.0f;
// deep inside, where every cell around is full, there is nothing to find
FN(int, count, int i, int j, int k) { if (i < 0 || j < 0 || k < 0 || i >= nx || j >= ny || k >= nz) { return 0; } int c = k * sz + j * sy + i; return (int)(AS_UINT(LD(start, c + 1)) - AS_UINT(LD(start, c))); }
int ci = (int)floorf(x.x); int cj = (int)floorf(x.y); int ck = (int)floorf(x.z); bool deep = true;
for (int k = -1; k <= 1 && deep; k++) { for (int j = -1; j <= 1 && deep; j++) { for (int i = -1; i <= 1 && deep; i++) { if (count(ci + i, cj + j, ck + k) < 3) { deep = false; } } } }
if (deep) { ST(f, gid, 1.0f); return; }
` )
        ( string_push_str o ( string_data ( _rows `(int)floorf(x.x - R)` `(int)floorf(x.x + R)` `(int)floorf(x.y - R)` `(int)floorf(x.y + R)` `(int)floorf(x.z - R)` `(int)floorf(x.z + R)` `vec3 d = (x - vec3(a4.x, a4.y, a4.z)) / H; vec4 g = LDV4(g1, 4 * (long long)q); vec4 e = LDV4(g2, 4 * (long long)q); vec3 y = vec3(g.x * d.x + g.w * d.y + e.x * d.z, g.w * d.x + g.y * d.y + e.y * d.z, e.x * d.x + e.y * d.y + g.z * d.z); float r2 = dot(y, y); if (r2 < 1.0f) { float t = 1.0f - r2; s += t * t * t * a4.w; }` ) ) )
        ( string_push_str o `ST(f, gid, fminf(s * 0.19583f / (H * H * H), 1.0f));
` )
        ^ o
    } * * mx my mz )
}

// The liquid ends at the walls and the solids, flat along them.
@ __cut inout Liquid l GkBuf f i per → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev c `f` f ) ( __beside_bind c l per )
    ^ ( fl_go . l kit c `fl_field_cut` \ → String {
        : ~ String o ( __beside_src )
        ( string_push_str o `
if (I == 0 || J == 0 || K == 0 || I == (int)mx - 1 || J == (int)my - 1 || K == (int)mz - 1) { ST(f, gid, 0.0f); return; }
ST(f, gid, fmaxf(0.0f, fminf(LD(f, gid), 0.5f + room * (float)per * 0.5f)));
` )
        ^ o
    } * * ( __fine . l nx per ) ( __fine . l ny per ) ( __fine . l nz per ) )
}

@ __mesh_grid inout GkCall c i mx i my i mz → v { ( gk_call_i64 c `gx` mx ) ( gk_call_i64 c `gy` my ) ( gk_call_i64 c `gz` mz ) }

// A round of smoothing the field, each place with the ones beside it.
@ __smooth GpuKit kit GkBuf from GkBuf to i mx i my i mz → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `f` from ) ( gk_call_dev c `o` to ) ( __mesh_grid c mx my mz )
    ^ ( fl_go kit c `fl_field_smooth` \ → String { ^ ( fl_join3 ( _grid_src ) CELL_OF `
float s = LD(f, c); if (i == 0 || j == 0 || k == 0 || i == nx - 1 || j == ny - 1 || k == nz - 1) { ST(o, gid, s); return; }
ST(o, gid, 0.4f * s + 0.1f * (LD(f, c - 1) + LD(f, c + 1) + LD(f, c - sy) + LD(f, c + sy) + LD(f, c - sz) + LD(f, c + sz)));
` ) } * * mx my mz )
}

// The mesh where a field on mx × my × mz places crosses `level`: inside is above it, and
// its border places are outside. `from` is the first place, `step` metres to the next.
@ field_mesh GpuKit kit GkBuf f i mx i my i mz f level V3 from f step → Part {
    : ~ Part p ( part_new -1 )
    : i n * * mx my mz
    : GkBuf vid ( fl_f32 kit + n 1 )
    : GkBuf qid ( fl_f32 kit + n 1 )
    : GkBuf tmp ( fl_f32 kit + 64 / n 32 )
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `f` f ) ( gk_call_dev c `v` vid ) ( gk_call_dev c `q` qid ) ( __mesh_grid c mx my mz ) ( gk_call_f64 c `level` level )
    ? ( fl_go kit c `fl_mesh_count` \ → String { ^ ( fl_join3 ( _grid_src ) CELL_OF `
bool rim = i == nx - 1 || j == ny - 1 || k == nz - 1; if (rim) { ST(v, gid, 0.0f); ST(q, gid, 0.0f); return; } float l = (float)level;
bool a0 = LD(f, c) > l; bool a1 = LD(f, c + 1) > l; bool a2 = LD(f, c + sy) > l; bool a3 = LD(f, c + sy + 1) > l; bool a4 = LD(f, c + sz) > l; bool a5 = LD(f, c + sz + 1) > l; bool a6 = LD(f, c + sz + sy) > l; bool a7 = LD(f, c + sz + sy + 1) > l;
bool any = a0 || a1 || a2 || a3 || a4 || a5 || a6 || a7; bool all = a0 && a1 && a2 && a3 && a4 && a5 && a6 && a7;
ST(v, gid, AS_FLOAT(any && !all ? 1u : 0u)); ST(q, gid, AS_FLOAT((a0 != a1 ? 1u : 0u) + (a0 != a2 ? 1u : 0u) + (a0 != a4 ? 1u : 0u)));
` ) } n ) {} { ^ p }
    ? ( fl_scan kit vid tmp n ) {} { ^ p }
    : i nv ( fl_word kit tmp )
    ? ( fl_scan kit qid tmp n ) {} { ^ p }
    : i nq ( fl_word kit tmp )
    ? | == nv 0 == nq 0 { ^ p } {}
    : GkBuf pos ( fl_f32 kit * 3 nv )
    : GkBuf nrm ( fl_f32 kit * 3 nv )
    : GkBuf idx ( fl_f32 kit * 6 nq )
    : ~ GkCall d ( gk_call_new )
    ( gk_call_dev_in d `f` f ) ( gk_call_dev_in d `v` vid ) ( gk_call_dev d `pos` pos ) ( gk_call_dev d `nrm` nrm ) ( __mesh_grid d mx my mz ) ( gk_call_f64 d `level` level )
    ( gk_call_f64 d `ox` . from x ) ( gk_call_f64 d `oy` . from y ) ( gk_call_f64 d `oz` . from z ) ( gk_call_f64 d `h` step )
    ? ( fl_go kit d `fl_mesh_vertices` \ → String { ^ ( fl_join3 ( _grid_src ) CELL_OF `
if (i == nx - 1 || j == ny - 1 || k == nz - 1) { return; } unsigned int me = AS_UINT(LD(v, c)); if (c + 1 < sz * nz && AS_UINT(LD(v, c + 1)) == me) { return; }
float l = (float)level; float a0 = LD(f, c) - l; float a1 = LD(f, c + 1) - l; float a2 = LD(f, c + sy) - l; float a3 = LD(f, c + sy + 1) - l; float a4 = LD(f, c + sz) - l; float a5 = LD(f, c + sz + 1) - l; float a6 = LD(f, c + sz + sy) - l; float a7 = LD(f, c + sz + sy + 1) - l;
vec3 s = vec3(0.0f); float m = 0.0f;
FN(void, cut, float a, float b, vec3 at, vec3 along) { if ((a > 0.0f) != (b > 0.0f)) { s += at + along * (a / (a - b)); m += 1.0f; } }
vec3 X = vec3(1.0f, 0.0f, 0.0f); vec3 Y = vec3(0.0f, 1.0f, 0.0f); vec3 Z = vec3(0.0f, 0.0f, 1.0f);
cut(a0, a1, vec3(0.0f), X); cut(a2, a3, Y, X); cut(a4, a5, Z, X); cut(a6, a7, Y + Z, X); cut(a0, a2, vec3(0.0f), Y); cut(a1, a3, X, Y); cut(a4, a6, Z, Y); cut(a5, a7, X + Z, Y); cut(a0, a4, vec3(0.0f), Z); cut(a1, a5, X, Z); cut(a2, a6, Y, Z); cut(a3, a7, X + Y, Z);
if (m < 1.0f) { return; } s = s / m;
// the slope there, from the places' own slopes
FN(float, at, int a, int b, int d) { a = a < 0 ? 0 : (a >= nx ? nx - 1 : a); b = b < 0 ? 0 : (b >= ny ? ny - 1 : b); d = d < 0 ? 0 : (d >= nz ? nz - 1 : d); return LD(f, d * sz + b * sy + a); }
FN(vec3, slope, int a, int b, int d) { return vec3(at(a - 1, b, d) - at(a + 1, b, d), at(a, b - 1, d) - at(a, b + 1, d), at(a, b, d - 1) - at(a, b, d + 1)); }
vec3 g3 = mix(mix(mix(slope(i, j, k), slope(i + 1, j, k), s.x), mix(slope(i, j + 1, k), slope(i + 1, j + 1, k), s.x), s.y), mix(mix(slope(i, j, k + 1), slope(i + 1, j, k + 1), s.x), mix(slope(i, j + 1, k + 1), slope(i + 1, j + 1, k + 1), s.x), s.y), s.z);
float q = length(g3); g3 = q > 1e-9f ? g3 / q : vec3(0.0f, 1.0f, 0.0f); long long o = 3 * (long long)me;
ST(pos, o, (float)ox + ((float)i + s.x) * (float)h); ST(pos, o + 1, (float)oy + ((float)j + s.y) * (float)h); ST(pos, o + 2, (float)oz + ((float)k + s.z) * (float)h);
ST(nrm, o, g3.x); ST(nrm, o + 1, g3.y); ST(nrm, o + 2, g3.z);
` ) } n ) {} { ^ p }
    : ~ GkCall e ( gk_call_new )
    ( gk_call_dev_in e `f` f ) ( gk_call_dev_in e `v` vid ) ( gk_call_dev_in e `q` qid ) ( gk_call_dev_in e `pos` pos ) ( gk_call_dev e `idx` idx ) ( __mesh_grid e mx my mz ) ( gk_call_f64 e `level` level )
    ? ( fl_go kit e `fl_mesh_quads` \ → String { ^ ( fl_join3 ( _grid_src ) CELL_OF `
if (i == nx - 1 || j == ny - 1 || k == nz - 1) { return; } float l = (float)level; bool a0 = LD(f, c) > l; unsigned int to = AS_UINT(LD(q, c));
FN(vec3, spot, unsigned int a) { long long o = 3 * (long long)a; return vec3(LD(pos, o), LD(pos, o + 1), LD(pos, o + 2)); }
FN(void, quad, int A, int B, int C, int D) {
    // round the edge, seen from outside where the edge begins inside
    unsigned int a = AS_UINT(LD(v, A)); unsigned int b = AS_UINT(LD(v, a0 ? B : D)); unsigned int d = AS_UINT(LD(v, C)); unsigned int e = AS_UINT(LD(v, a0 ? D : B)); long long o = 6 * (long long)to; to = to + 1u;
    vec3 u = spot(a) - spot(d); vec3 w = spot(b) - spot(e);
    if (dot(u, u) <= dot(w, w)) { ST(idx, o, AS_FLOAT(a)); ST(idx, o + 1, AS_FLOAT(b)); ST(idx, o + 2, AS_FLOAT(d)); ST(idx, o + 3, AS_FLOAT(a)); ST(idx, o + 4, AS_FLOAT(d)); ST(idx, o + 5, AS_FLOAT(e)); }
    else { ST(idx, o, AS_FLOAT(a)); ST(idx, o + 1, AS_FLOAT(b)); ST(idx, o + 2, AS_FLOAT(e)); ST(idx, o + 3, AS_FLOAT(b)); ST(idx, o + 4, AS_FLOAT(d)); ST(idx, o + 5, AS_FLOAT(e)); }
}
if (a0 != (LD(f, c + 1) > l)) { quad(c - sy - sz, c - sz, c, c - sy); }
if (a0 != (LD(f, c + sy) > l)) { quad(c - 1 - sz, c - 1, c, c - sz); }
if (a0 != (LD(f, c + sz) > l)) { quad(c - 1 - sy, c - sy, c, c - 1); }
` ) } n ) {} { ^ p }
    = . p pos ( fl_download kit pos * 3 nv )
    = . p nrm ( fl_download kit nrm * 3 nv )
    : ( Vec f32 ) w ( fl_download kit idx * 6 nq )
    : ( Slice f32 ) ws ( slice_from_vec [f32] w )
    : ( Vec u32 ) ix ( vec_with_cap [u32] * 6 nq )
    : ~ i k 0
    ~ < k ( vec_len [f32] w ) { ( vec_push [u32] ix # u32 ( f32_to_bits ( slice_at [f32] ws k ) ) ) = k + k 1 }
    = . p idx ix
    ^ p
}

// The liquid's skin with `per` grid places along a cell; no triangles on a device error
// or where there is no liquid. The particles stay as they are.
@ liquid_surface inout Liquid l i per → Part {
    : GpuKit kit . l kit
    ? & & ( liquid_ok l ) > per 0 < per 1000 {} { ^ ( part_new -1 ) }
    : i mx ( __fine . l nx per )
    : i my ( __fine . l ny per )
    : i mz ( __fine . l nz per )
    ? ( fl_fits mx my mz ) {} { ^ ( part_new -1 ) }
    : i n * * mx my mz
    ? ( _liquid_order l ) {} { ^ ( part_new -1 ) }
    ? == . l n 0 { ^ ( part_new -1 ) } {}
    : GkBuf f ( fl_f32 kit n )
    : GkBuf g ( fl_f32 kit n )
    ? & ( __blobs l ) ( __field l f per ( f_max 0.6 . l blob ) ) {} { ^ ( part_new -1 ) }
    : ~ i k 0
    ~ < k . l smooth {
        ? ( __smooth kit ? == 0 % k 2 f g ? == 0 % k 2 g f mx my mz ) {} { ^ ( part_new -1 ) }
        = k + k 1
    }
    : f step / . l cell # f per
    ? ( __cut l ? == 0 % . l smooth 2 f g per ) {} { ^ ( part_new -1 ) }
    ^ ( field_mesh kit ? == 0 % . l smooth 2 f g mx my mz 0.5 ( v3_sub . l from ( v3_all * 2.0 step ) ) step )
}
