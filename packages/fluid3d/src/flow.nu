// fluid3d/flow.nu — velocities on the faces of a grid, for kernels.
//
// Cell (i, j, k) spans i … i + 1 and so on, in cells from the box's corner. The
// velocity along x stands on the cells' lower x faces, along y and z likewise, and
// each of the three lists has a number for every corner of the grid, so that the last
// face has a place. Velocities are metres a second.

$ `stdlib/core/string.nu`
$ `kit.nu`

@ _grid_src → s {
    ^ `int nx = (int)gx; int ny = (int)gy; int nz = (int)gz; int sy = nx; int sz = nx * ny; int fy = nx + 1; int fz = (nx + 1) * (ny + 1);
`
}

@ _bind_grid inout GkCall c i nx i ny i nz → v { ( gk_call_i64 c `gx` nx ) ( gk_call_i64 c `gy` ny ) ( gk_call_i64 c `gz` nz ) }

// A function `name(p)` that reads one of the lists between its faces; s_lo and s_hi
// are then the least and the greatest of the eight numbers around p.
@ __reader inout String o s name s shift s lx s ly s lz → v {
    ( string_push_str o `FN(float, ` ) ( string_push_str o name )
    ( string_push_str o `, vec3 p) { p = p - vec3(` ) ( string_push_str o shift )
    ( string_push_str o `); float x = clamp(p.x, 0.0f, (float)(` ) ( string_push_str o lx )
    ( string_push_str o `)); float y = clamp(p.y, 0.0f, (float)(` ) ( string_push_str o ly )
    ( string_push_str o `)); float z = clamp(p.z, 0.0f, (float)(` ) ( string_push_str o lz )
    ( string_push_str o `)); int i = (int)x; int j = (int)y; int k = (int)z; i = i == ` ) ( string_push_str o lx )
    ( string_push_str o ` && i > 0 ? i - 1 : i; j = j == ` ) ( string_push_str o ly ) ( string_push_str o ` && j > 0 ? j - 1 : j; k = k == ` ) ( string_push_str o lz )
    ( string_push_str o ` && k > 0 ? k - 1 : k; float a = x - (float)i; float b = y - (float)j; float g = z - (float)k; int c = k * fz + j * fy + i;
float v0 = LD(@, c); float v1 = LD(@, c + 1); float v2 = LD(@, c + fy); float v3 = LD(@, c + fy + 1); c += fz; float v4 = LD(@, c); float v5 = LD(@, c + 1); float v6 = LD(@, c + fy); float v7 = LD(@, c + fy + 1);
s_lo = fminf(fminf(fminf(v0, v1), fminf(v2, v3)), fminf(fminf(v4, v5), fminf(v6, v7))); s_hi = fmaxf(fmaxf(fmaxf(v0, v1), fmaxf(v2, v3)), fmaxf(fmaxf(v4, v5), fmaxf(v6, v7)));
return mix(mix(mix(v0, v1, a), mix(v2, v3, a), b), mix(mix(v4, v5, a), mix(v6, v7, a), b), g); }
` )
}

@ _replace s text s mark s with → String {
    : ( Slice u ) t ( slice_of_str text )
    : i m # i ( slice_at [u] ( slice_of_str mark ) 0 )
    : ~ String o ( string_with_cap + 64 ( slice_len [u] t ) )
    : ~ i k 0
    ~ < k ( slice_len [u] t ) {
        : i ch # i ( slice_at [u] t k )
        ? == ch m { ( string_push_str o with ) } { ( string_push_char o ch ) }
        = k + k 1
    }
    ^ o
}

// `u_at`, `v_at`, `w_at` read the lists `u`, `v`, `w` (with `mark` behind each name:
// `u1_at` reads `u1`).
@ _readers inout String o s mark → v {
    : String nu ( fl_join `u` mark )
    : String nv ( fl_join `v` mark )
    : String nw ( fl_join `w` mark )
    : ~ String a ( string_new )
    ( __reader a ( string_data ( fl_join3 `u` mark `_at` ) ) `0.0f, 0.5f, 0.5f` `nx` `(ny - 1)` `(nz - 1)` )
    ( string_push_str o ( string_data ( _replace ( string_data a ) `@` ( string_data nu ) ) ) )
    = a ( string_new )
    ( __reader a ( string_data ( fl_join3 `v` mark `_at` ) ) `0.5f, 0.0f, 0.5f` `(nx - 1)` `ny` `(nz - 1)` )
    ( string_push_str o ( string_data ( _replace ( string_data a ) `@` ( string_data nv ) ) ) )
    = a ( string_new )
    ( __reader a ( string_data ( fl_join3 `w` mark `_at` ) ) `0.5f, 0.5f, 0.0f` `(nx - 1)` `(ny - 1)` `nz` )
    ( string_push_str o ( string_data ( _replace ( string_data a ) `@` ( string_data nw ) ) ) )
}

// The grid, the three readers, `vel(p)` and `gone(p, t)`: where what is at p came
// from, t seconds a cell's length ago (a negative t: where it goes).
@ _flow_src → String {
    : ~ String o ( string_from ( _grid_src ) )
    ( string_push_str o `float s_lo = 0.0f; float s_hi = 0.0f;
` )
    ( _readers o `` )
    ( string_push_str o `
FN(vec3, vel, vec3 p) { return vec3(u_at(p), v_at(p), w_at(p)); }
FN(vec3, gone, vec3 p, float t) { vec3 a = vel(p); vec3 b = vel(p - a * (0.5f * t)); return p - b * t; }
` )
    ^ o
}

@ faces_n i nx i ny i nz → i { ^ * * + nx 1 + ny 1 + nz 1 }

// The face and the cell a thread is about: c its number, g its place.
: s FACE_OF `
if (gid >= (long long)fz * (nz + 1)) { return; } int c = (int)gid; int i = c % fy; int j = (c / fy) % (ny + 1); int k = c / fz; bool iu = j < ny && k < nz; bool iv = i < nx && k < nz; bool iw = i < nx && j < ny; vec3 g = vec3((float)i, (float)j, (float)k);
`

: s CELL_OF `
if (gid >= (long long)sz * nz) { return; } int c = (int)gid; int i = c % nx; int j = (c / nx) % ny; int k = c / sz; vec3 g = vec3((float)i + 0.5f, (float)j + 0.5f, (float)k + 0.5f);
`

// How open the lower faces of a cell are, from the distances of the solids at their
// corners, into `wo`: a byte each for x, y and z.
@ _walls_src → s {
    ^ `
unsigned int wx = i > 0 ? 255u : 0u; unsigned int wy = j > 0 ? 255u : 0u; unsigned int wz = k > 0 ? 255u : 0u;
float hh = (float)h; vec3 b = vec3((float)ox, (float)oy, (float)oz) + (g - vec3(0.5f)) * hh;
FN(float, corner, float a, float e, float d) { return solid_d(b + vec3(a, e, d) * hh); }
FN(unsigned int, part, float a, float e, float d, float t) { float o = fmaxf(a, 0.0f) + fmaxf(e, 0.0f) + fmaxf(d, 0.0f) + fmaxf(t, 0.0f); float all = fabsf(a) + fabsf(e) + fabsf(d) + fabsf(t) + 1e-12f; float f = o / all; return f < 0.1f ? 0u : (unsigned int)(f * 255.0f + 0.5f); }
if (any > 0) {
    float c0 = solid_d(b + vec3(0.5f * hh));
    if (c0 < 2.0f * hh) {
        float a0 = corner(0.0f, 0.0f, 0.0f); float ax = corner(1.0f, 0.0f, 0.0f); float ay = corner(0.0f, 1.0f, 0.0f); float az = corner(0.0f, 0.0f, 1.0f); float axy = corner(1.0f, 1.0f, 0.0f); float axz = corner(1.0f, 0.0f, 1.0f); float ayz = corner(0.0f, 1.0f, 1.0f);
        unsigned int px = part(a0, ay, az, ayz); unsigned int py = part(a0, ax, az, axz); unsigned int pz = part(a0, ax, ay, axy); wx = wx > 0u ? px : 0u; wy = wy > 0u ? py : 0u; wz = wz > 0u ? pz : 0u;
    }
}
ST(wo, gid, AS_FLOAT(wx | (wy << 8) | (wz << 16)));
`
}

// What flows out of a cell, less what is to: a solid's own motion passes through the
// part of a face it covers.
@ _div_src → s {
    ^ `
if (LD(di, c) <= 0.0f) { ST(b, gid, 0.0f); return; }
int f = k * fz + j * fy + i; vec3 org = vec3((float)ox, (float)oy, (float)oz);
// (a cell of the box's border whose middle a solid holds lets nothing through the border)
bool shut = any > 0 && (i == 0 || j == 0 || k == 0 || i == nx - 1 || j == ny - 1 || k == nz - 1) && solid_d(org + g * (float)h) < 0.0f;
FN(float, flux, float uu, unsigned int byte, bool rim, int ax, vec3 at) {
    if (rim) { return shut ? 0.0f : uu; }
    float a = (float)byte * 0.003921569f; if (byte == 255u || moving == 0) { return a * uu; }
    vec3 p = org + at * (float)h; solid_d(p); vec3 v3_ = solid_v(p); return a * uu + (1.0f - a) * (ax == 0 ? v3_.x : (ax == 1 ? v3_.y : v3_.z));
}
unsigned int a0 = AS_UINT(LD(wo, c));
float s = flux(LD(u, f + 1), i < nx - 1 ? AS_UINT(LD(wo, c + 1)) & 255u : 0u, i == nx - 1, 0, g + vec3(0.5f, 0.0f, 0.0f)) - flux(LD(u, f), a0 & 255u, i == 0, 0, g - vec3(0.5f, 0.0f, 0.0f))
        + flux(LD(v, f + fy), j < ny - 1 ? (AS_UINT(LD(wo, c + sy)) >> 8) & 255u : 0u, j == ny - 1, 1, g + vec3(0.0f, 0.5f, 0.0f)) - flux(LD(v, f), (a0 >> 8) & 255u, j == 0, 1, g - vec3(0.0f, 0.5f, 0.0f))
        + flux(LD(w, f + fz), k < nz - 1 ? (AS_UINT(LD(wo, c + sz)) >> 16) & 255u : 0u, k == nz - 1, 2, g + vec3(0.0f, 0.0f, 0.5f)) - flux(LD(w, f), (a0 >> 16) & 255u, k == 0, 2, g - vec3(0.0f, 0.0f, 0.5f));
ST(b, gid, LD(ex, gid) * (float)h - s);
`
}
