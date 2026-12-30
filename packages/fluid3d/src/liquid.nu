// fluid3d/liquid.nu — a liquid as particles that carry it and a grid that keeps it from
// being squeezed (FLIP with APIC's affine part).
//
//   : ~ Liquid l ( liquid_new kit ( v3 0.0 0.0 0.0 ) ( v3 2.0 1.0 1.0 ) 0.01 4000000 )
//   : ~ Obstacles pool ( obstacles_new )
//   : i _b ( obstacles_box pool ( v3 0.25 0.5 0.5 ) ( aff_move ( v3 0.25 0.5 0.5 ) ) )
//   : b _f ( liquid_fill l pool ( v3_zero ) )       what a shape holds becomes liquid
//   ( liquid_step l 0.04 )
//
// A kernel can not add into a place that another thread adds to as well, so the
// particles are sorted by cell each step and every face of the grid gathers from the
// ones around it: in the sorted order a row of cells is one run of particles.
//
// Places are in cells from the box's corner, velocities metres a second. A particle is
// four times four numbers: its place and a number of its own; then for x, y and z the
// velocity and how it changes along each axis, a cell's length.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/float.nu`
$ `deps/vmath/src/vmath.nu`
$ `deps/scene3d/src/scene.nu`
$ `kit.nu`
$ `flow.nu`
$ `solid.nu`
$ `pressure.nu`

: i PARTICLES_A_CELL 8

// Something that pours: the shape is kept full of liquid that moves at `vel`.
: Spout { SolidMap shape V3 vel b on }

: Liquid {
    GpuKit kit
    i nx
    i ny
    i nz
    f cell
    V3 from
    f time
    i steps
    i n  // particles
    i most  // the most there is room for
    // what it does; change these at any time
    b x0  // is the box open on this side: what leaves is gone
    b x1
    b z0
    b z1
    V3 gravity
    f flip  // 0: smooth and thick, 1: as lively as it gets
    f grip  // 0 … 1: how much solids hold back what runs along them
    f cfl
    f max_step
    f blob  // how far a particle reaches in the skin, cells: more is smoother
    i smooth  // rounds of smoothing the skin
    i seed
    ( Vec Spout ) spouts
    // on the device
    GkBuf a
    GkBuf bx
    GkBuf by
    GkBuf bz
    GkBuf a1
    GkBuf bx1
    GkBuf by1
    GkBuf bz1
    GkBuf key
    GkBuf val
    Sorter sorter
    GkBuf start  // of each cell's particles in the order; one more at the end
    GkBuf tmp
    GkBuf u
    GkBuf v
    GkBuf w
    GkBuf u1
    GkBuf v1
    GkBuf w1
    GkBuf known  // which faces have a velocity
    GkBuf phi  // about how far a cell's middle is from the surface, in cells, below 0 inside
    GkBuf rho  // particles about it, 1 for as many as there should be
    GkBuf ex
    GkBuf p
    GkBuf faces_open  // as the solids leave them
    GkBuf dry  // distance of the solids from a cell's middle, m
    Pressure pr
    SolidMap map
    Reduce red
    b fresh
}

// A box with room for `many` particles, eight a cell where there is liquid. `liquid_ok`
// is F, and so is every step of it, where there can be none: a cell of nothing, a size
// that is no number, more than two thousand million cells or particles.
@ liquid_new GpuKit kit V3 from V3 size f cell i many → Liquid {
    : i sx ( fl_side . size x cell 8 )
    : i sy ( fl_side . size y cell 8 )
    : i sz ( fl_side . size z cell 8 )
    : b can & & ( fl_fits sx sy sz ) ( v3_is_finite from ) & >= many 0 <= many 2147483000
    : i nx ? can sx 8
    : i ny ? can sy 8
    : i nz ? can sz 8
    : i most ? can many 0
    : i n * * nx ny nz
    : i m ( faces_n nx ny nz )
    : i q ? can * 4 most -1
    ^ @ Liquid {
        ( GpuKit_share kit ) nx ny nz ? can cell 1.0 from 0.0 0 0 most
        F F F F ( v3 0.0 -9.81 0.0 ) 0.97 0.0 1.5 0.02 1.6 5 1 ( vec_new [Spout] )
        ( fl_f32 kit q ) ( fl_f32 kit q ) ( fl_f32 kit q ) ( fl_f32 kit q ) ( fl_f32 kit q ) ( fl_f32 kit q ) ( fl_f32 kit q ) ( fl_f32 kit q )
        ( fl_f32 kit most ) ( fl_f32 kit most ) ( sorter_new kit most ) ( fl_f32 kit + n 1 ) ( fl_f32 kit + 64 / n 48 )
        ( fl_f32 kit m ) ( fl_f32 kit m ) ( fl_f32 kit m ) ( fl_f32 kit m ) ( fl_f32 kit m ) ( fl_f32 kit m ) ( fl_f32 kit m )
        ( fl_f32 kit n ) ( fl_f32 kit n ) ( fl_f32 kit n ) ( fl_f32 kit n ) ( fl_f32 kit n ) ( fl_f32 kit n )
        ( pressure_new kit nx ny nz ) ( solid_map_new kit ) ( reduce_new kit ( most_i m most ) 8 ) T
    }
}

@ liquid_ok Liquid l → b { ^ & & & & & ( gk_buf_ok . l a ) ( gk_buf_ok . l bz1 ) ( gk_buf_ok . l known ) ( gk_buf_ok . l dry ) ( pressure_ok . l pr ) ( gk_buf_ok . . l sorter tmp ) }

@ liquid_obstacles inout Liquid l Obstacles o → b { = . l fresh T ^ ( solid_map_put . l kit . l map o ) }

@ __cells Liquid l → i { ^ * * . l nx . l ny . l nz }

@ __faces Liquid l → i { ^ ( faces_n . l nx . l ny . l nz ) }

@ _liquid_grid inout GkCall c Liquid l → v { ( _bind_grid c . l nx . l ny . l nz ) }

@ _liquid_place inout GkCall c Liquid l → v { ( gk_call_f64 c `h` . l cell ) ( gk_call_f64 c `ox` . . l from x ) ( gk_call_f64 c `oy` . . l from y ) ( gk_call_f64 c `oz` . . l from z ) }

@ __in3 inout GkCall c GkBuf u GkBuf v GkBuf w → v { ( gk_call_dev_in c `u` u ) ( gk_call_dev_in c `v` v ) ( gk_call_dev_in c `w` w ) }

@ __io3 inout GkCall c GkBuf u GkBuf v GkBuf w → v { ( gk_call_dev c `u` u ) ( gk_call_dev c `v` v ) ( gk_call_dev c `w` w ) }

@ __beads inout GkCall c Liquid l → v { ( gk_call_dev_in c `a` . l a ) ( gk_call_dev_in c `bx` . l bx ) ( gk_call_dev_in c `by` . l by ) ( gk_call_dev_in c `bz` . l bz ) ( gk_call_i64 c `n` . l n ) }

@ __beads_out inout GkCall c Liquid l → v { ( gk_call_dev c `a` . l a ) ( gk_call_dev c `bx` . l bx ) ( gk_call_dev c `by` . l by ) ( gk_call_dev c `bz` . l bz ) ( gk_call_i64 c `n` . l n ) }

@ _liquid_open Liquid l → i { ^ + + + ? . l x0 1 0 ? . l x1 2 0 ? . l z0 16 0 ? . l z1 32 0 }

@ __bits_for i n → i { : ~ i b 1 ~ < << 1 b n { = b + b 1 } ^ b }

// ── the solids ──

@ __walls inout Liquid l → b {
    ? . l fresh {} { ^ T }
    = . l fresh F
    : GpuKit kit . l kit
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev c `wo` . l faces_open ) ( _liquid_grid c l ) ( _liquid_place c l ) ( solid_bind c . l map ) ( gk_call_i64 c `any` ? . . l map any 1 0 )
    ? ( fl_go kit c `fl_walls` \ → String { ^ ( fl_join3 ( _grid_src ) ( _solid_src ) ( string_data ( fl_join CELL_OF ( _walls_src ) ) ) ) } ( __cells l ) ) {} { ^ F }
    : ~ GkCall d ( gk_call_new )
    ( gk_call_dev d `o` . l dry ) ( _liquid_grid d l ) ( _liquid_place d l ) ( solid_bind d . l map )
    ^ ( fl_go kit d `fl_dry` \ → String { ^ ( fl_join3 ( _grid_src ) ( _solid_src ) ( string_data ( fl_join CELL_OF `ST(o, gid, solid_d(vec3((float)ox, (float)oy, (float)oz) + g * (float)h));` ) ) ) } ( __cells l ) )
}

// ── filling ──

// Every cell whose middle the shape holds gets as many particles as it lacks.
@ __pour inout Liquid l SolidMap shape V3 vel → b {
    : GpuKit kit . l kit
    : i n ( __cells l )
    // (what the last order was does not matter: they are counted anew)
    ? ( _liquid_order l ) {} { ^ F }
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `start` . l start ) ( gk_call_dev c `o` . l ex ) ( _liquid_grid c l ) ( _liquid_place c l ) ( solid_bind c shape ) ( gk_call_dev_in c `dry` . l dry )
    ? ( fl_go kit c `fl_pour_count` \ → String { ^ ( fl_join3 ( _grid_src ) ( _solid_src ) ( string_data ( fl_join CELL_OF `
int want = 0; float hh = (float)h; vec3 p = vec3((float)ox, (float)oy, (float)oz) + g * hh;
if (solid_d(p) < 0.0f && LD(dry, c) > 0.0f) { int have = (int)(AS_UINT(LD(start, c + 1)) - AS_UINT(LD(start, c))); want = have < 8 ? 8 - have : 0; }
ST(o, gid, AS_FLOAT((unsigned int)want));
` ) ) ) } n ) {} { ^ F }
    ? ( fl_scan kit . l ex . l tmp n ) {} { ^ F }
    : i more ( fl_word kit . l tmp )
    ? == more 0 { ^ T } {}
    : ~ GkCall d ( gk_call_new )
    ( __beads_out d l ) ( gk_call_dev_in d `to` . l ex ) ( gk_call_i64 d `more` more ) ( _liquid_grid d l ) ( gk_call_f64 d `vx` . vel x ) ( gk_call_f64 d `vy` . vel y ) ( gk_call_f64 d `vz` . vel z )
    ( gk_call_i64 d `seed` + * 7919 . l steps . l seed ) ( gk_call_i64 d `most` . l most )
    ? ( fl_go kit d `fl_pour` \ → String { ^ ( fl_join3 ( _grid_src ) CELL_OF `
int from = (int)AS_UINT(LD(to, c)); int end = c + 1 < sz * nz ? (int)AS_UINT(LD(to, c + 1)) : (int)more;
unsigned int s = ((unsigned int)c * 2654435761u) ^ ((unsigned int)seed * 747796405u);
for (int q = from; q < end; q++) {
    long long at = n + q; if (at >= most) { break; }
    int e = q - from; s = s * 1664525u + 1013904223u; unsigned int t = s ^ (s >> 15); t = t * 0x2c1b3c6du; t = t ^ (t >> 12);
    vec3 r = (vec3((float)(t & 1023u), (float)((t >> 10) & 1023u), (float)((t >> 20) & 1023u)) / 1024.0f - vec3(0.5f)) * 0.42f;
    at = at * 4; ST(a, at, (float)i + 0.25f + 0.5f * (float)(e & 1) + r.x); ST(a, at + 1, (float)j + 0.25f + 0.5f * (float)((e >> 1) & 1) + r.y); ST(a, at + 2, (float)k + 0.25f + 0.5f * (float)((e >> 2) & 1) + r.z); ST(a, at + 3, (float)(t >> 8) * 5.9604645e-8f);
    ST(bx, at, (float)vx); ST(by, at, (float)vy); ST(bz, at, (float)vz);
    for (int m = 1; m < 4; m++) { ST(bx, at + m, 0.0f); ST(by, at + m, 0.0f); ST(bz, at + m, 0.0f); }
}
` ) } n ) {} { ^ F }
    = . l n ( least_i + . l n more . l most )
    ^ T
}

// What the shape holds, once: every cell whose middle lies in one of its bodies.
@ liquid_fill inout Liquid l Obstacles shape V3 vel → b {
    ? ( liquid_ok l ) {} { ^ F }
    : ~ SolidMap m ( solid_map_new . l kit )
    ? & ( solid_map_put . l kit m shape ) ( __walls l ) {} { ^ F }
    ^ ( __pour l m vel )
}

// The number it has in `. l spouts`.
@ liquid_spout inout Liquid l Obstacles shape V3 vel → i {
    : ~ SolidMap m ( solid_map_new . l kit )
    : b on ( solid_map_put . l kit m shape )
    ( vec_push [Spout] . l spouts @ Spout { m vel on } )
    ^ - ( vec_len [Spout] . l spouts ) 1
}

// ── the order ──

// Sorts the particles by cell, lets go of those that left, and counts each cell's.
@ _liquid_order inout Liquid l → b {
    : GpuKit kit . l kit
    : i cells ( __cells l )
    ? ( fl_fill kit . l start + cells 1 0.0 ) {} { ^ F }
    ? == . l n 0 { ^ T } {}
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `a` . l a ) ( gk_call_dev c `key` . l key ) ( gk_call_dev c `val` . l val ) ( gk_call_i64 c `n` . l n ) ( _liquid_grid c l )
    ? ( fl_go kit c `fl_key` \ → String { ^ ( fl_join ( _grid_src ) `
if (gid >= n) { return; } vec4 p = LDV4(a, 4 * gid); bool in_ = p.x >= 0.0f && p.y >= 0.0f && p.z >= 0.0f && p.x < (float)nx && p.y < (float)ny && p.z < (float)nz;
ST(key, gid, AS_FLOAT(in_ ? (unsigned int)((int)p.z * sz + (int)p.y * sy + (int)p.x) : (unsigned int)(sz * nz))); ST(val, gid, AS_FLOAT((unsigned int)gid));
` ) } . l n ) {} { ^ F }
    ? ( fl_sort kit . l sorter . l key . l val . l n ( __bits_for + cells 1 ) ) {} { ^ F }
    : ~ GkCall d ( gk_call_new )
    ( __beads d l ) ( gk_call_dev_in d `key` . l key ) ( gk_call_dev_in d `val` . l val ) ( gk_call_dev d `start` . l start )
    ( gk_call_dev d `a1` . l a1 ) ( gk_call_dev d `bx1` . l bx1 ) ( gk_call_dev d `by1` . l by1 ) ( gk_call_dev d `bz1` . l bz1 )
    ? ( fl_go kit d `fl_reorder` \ → String { ^ ( fl_text `
if (gid >= n) { return; } long long f = 4 * (long long)AS_UINT(LD(val, gid)); long long t = 4 * gid;
FN(void, put, long long at, vec4 x, int which) {
    if (which == 0) { ST(a1, at, x.x); ST(a1, at + 1, x.y); ST(a1, at + 2, x.z); ST(a1, at + 3, x.w); } if (which == 1) { ST(bx1, at, x.x); ST(bx1, at + 1, x.y); ST(bx1, at + 2, x.z); ST(bx1, at + 3, x.w); }
    if (which == 2) { ST(by1, at, x.x); ST(by1, at + 1, x.y); ST(by1, at + 2, x.z); ST(by1, at + 3, x.w); } if (which == 3) { ST(bz1, at, x.x); ST(bz1, at + 1, x.y); ST(bz1, at + 2, x.z); ST(bz1, at + 3, x.w); }
}
put(t, LDV4(a, f), 0); put(t, LDV4(bx, f), 1); put(t, LDV4(by, f), 2); put(t, LDV4(bz, f), 3);
// the last of a cell counts them all
unsigned int me = AS_UINT(LD(key, gid)); if (gid == n - 1 || AS_UINT(LD(key, gid + 1)) != me) { long long k = gid; while (k > 0 && AS_UINT(LD(key, k - 1)) == me) { k--; } ST(start, me, AS_FLOAT((unsigned int)(gid - k + 1))); }
` ) } . l n ) {} { ^ F }
    : GkBuf a ( mem_dup . l a )
    : GkBuf bx ( mem_dup . l bx )
    : GkBuf by ( mem_dup . l by )
    : GkBuf bz ( mem_dup . l bz )
    = . l a ( mem_dup . l a1 )
    = . l bx ( mem_dup . l bx1 )
    = . l by ( mem_dup . l by1 )
    = . l bz ( mem_dup . l bz1 )
    = . l a1 a
    = . l bx1 bx
    = . l by1 by
    = . l bz1 bz
    // (the last count is of those outside: behind the sum it is how many are inside)
    ? ( fl_scan kit . l start . l tmp + cells 1 ) {} { ^ F }
    = . l n ( fl_word kit ( gk_buf_view . l start cells 1 ) )
    ^ T
}

// ── particles → grid ──

// The runs of particles in the rows of cells x0 … x1 (both in) around: `body` sees
// each as q, its place as a4.
@ _rows s x0 s x1 s y0 s y1 s z0 s z1 s body → String {
    : ~ String o ( string_from `for (int kk = ` )
    ( string_push_str o z0 ) ( string_push_str o `; kk <= ` ) ( string_push_str o z1 ) ( string_push_str o `; kk++) { if (kk < 0 || kk >= nz) { continue; } for (int jj = ` )
    ( string_push_str o y0 ) ( string_push_str o `; jj <= ` ) ( string_push_str o y1 ) ( string_push_str o `; jj++) { if (jj < 0 || jj >= ny) { continue; } int i0 = ` )
    ( string_push_str o x0 ) ( string_push_str o `; int i1 = ` ) ( string_push_str o x1 )
    ( string_push_str o `; i0 = i0 < 0 ? 0 : i0; i1 = i1 >= nx ? nx - 1 : i1; if (i0 > i1) { continue; } int r_ = kk * sz + jj * sy; int q0 = (int)AS_UINT(LD(start, r_ + i0)); int q1 = (int)AS_UINT(LD(start, r_ + i1 + 1)); for (int q = q0; q < q1; q++) { vec4 a4 = LDV4(a, 4 * (long long)q); ` )
    ( string_push_str o body ) ( string_push_str o ` } } }
` )
    ^ o
}

@ __gather s in s b s at s x1 s y1 s z1 s o → String {
    : ~ String t ( string_from `if (` )
    ( string_push_str t in ) ( string_push_str t `) { vec3 f = g + vec3(` ) ( string_push_str t at ) ( string_push_str t `); float m = 0.0f; float mv = 0.0f;
` )
    : ~ String body ( string_from `float wx = 1.0f - fabsf(a4.x - f.x); float wy = 1.0f - fabsf(a4.y - f.y); float wz = 1.0f - fabsf(a4.z - f.z); if (wx > 0.0f && wy > 0.0f && wz > 0.0f) { float t = wx * wy * wz; vec4 b = LDV4(` )
    ( string_push_str body b ) ( string_push_str body `, 4 * (long long)q); m += t; mv += t * (b.x + b.y * (f.x - a4.x) + b.z * (f.y - a4.y) + b.w * (f.z - a4.z)); }` )
    ( string_push_str t ( string_data ( _rows `i - 1` x1 `j - 1` y1 `k - 1` z1 ( string_data body ) ) ) )
    ( string_push_str t `ST(` ) ( string_push_str t o ) ( string_push_str t `, gid, m > 1e-6f ? mv / m : 0.0f); }
` )
    ^ t
}

@ __to_grid inout Liquid l → b {
    : GpuKit kit . l kit
    : ~ GkCall c ( gk_call_new )
    ( __beads c l ) ( gk_call_dev_in c `start` . l start ) ( __io3 c . l u . l v . l w ) ( _liquid_grid c l )
    ? ( fl_go kit c `fl_to_grid` \ → String {
        : ~ String o ( fl_join ( _grid_src ) FACE_OF )
        // (rows x: the cells on both sides of an x face, three rows across; and so on)
        ( string_push_str o ( string_data ( __gather `iu` `bx` `0.0f, 0.5f, 0.5f` `i` `j + 1` `k + 1` `u` ) ) )
        ( string_push_str o ( string_data ( __gather `iv` `by` `0.5f, 0.0f, 0.5f` `i + 1` `j` `k + 1` `v` ) ) )
        ( string_push_str o ( string_data ( __gather `iw` `bz` `0.5f, 0.5f, 0.0f` `i + 1` `j + 1` `k` `w` ) ) )
        ^ o
    } ( __faces l ) ) {} { ^ F }
    // how far the surface is, and how crowded it is
    : ~ GkCall d ( gk_call_new )
    ( gk_call_dev_in d `a` . l a ) ( gk_call_dev_in d `start` . l start ) ( gk_call_dev d `phi` . l phi ) ( gk_call_dev d `rho` . l rho ) ( gk_call_dev_in d `dry` . l dry ) ( gk_call_f64 d `h` . l cell ) ( _liquid_grid d l )
    ^ ( fl_go kit d `fl_near` \ → String {
        : ~ String o ( fl_join ( _grid_src ) CELL_OF )
        ( string_push_str o `float best = 9.0f; float r = 0.0f;
` )
        ( string_push_str o ( string_data ( _rows `i - 1` `i + 1` `j - 1` `j + 1` `k - 1` `k + 1` `vec3 d = vec3(a4.x, a4.y, a4.z) - g; best = fminf(best, dot(d, d)); float wx = 1.0f - fabsf(d.x); float wy = 1.0f - fabsf(d.y); float wz = 1.0f - fabsf(d.z); if (wx > 0.0f && wy > 0.0f && wz > 0.0f) { r += wx * wy * wz; }` ) ) )
        ( string_push_str o `bool wet = AS_UINT(LD(start, c + 1)) > AS_UINT(LD(start, c)) && LD(dry, c) > -0.5f * (float)h; float d = sqrtf(best) - 0.55f; ST(phi, gid, wet ? fminf(d, -0.05f) : fmaxf(d, 0.05f)); ST(rho, gid, r * 0.125f);
` )
        ^ o
    } ( __cells l ) )
}

// ── pressure ──

// `fin(a, b)`: one over how far the surface is from the middle of a wet cell towards
// a dry one, in cells.
@ __fin_src → s {
    ^ `FN(float, fin, float a, float b) { return fminf((b - a) / -a, 8.0f); }
`
}

@ __system inout Liquid l f dt → b {
    : GpuKit kit . l kit
    : i n ( __cells l )
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `op` . l faces_open ) ( gk_call_dev_in c `phi` . l phi ) ( gk_call_dev_in c `rho` . l rho ) ( gk_call_dev_in c `dry` . l dry )
    ( gk_call_dev c `wo` ( pressure_words . l pr ) ) ( gk_call_dev c `di` ( pressure_diag . l pr ) ) ( gk_call_dev c `ex` . l ex ) ( gk_call_dev c `p` . l p )
    ( _liquid_grid c l ) ( gk_call_i64 c `open` ( _liquid_open l ) ) ( gk_call_f64 c `dt` dt ) ( gk_call_f64 c `h` . l cell )
    ^ ( fl_go kit c `fl_system` \ → String { ^ ( fl_join3 ( _grid_src ) ( __fin_src ) ( string_data ( fl_join CELL_OF `
float me = LD(phi, c); if (me >= 0.0f) { ST(wo, gid, 0.0f); ST(di, gid, 0.0f); ST(ex, gid, 0.0f); ST(p, gid, 0.0f); return; }
unsigned int a = AS_UINT(LD(op, c)); float s = 0.0f; bool in_ = LD(dry, c) > 1.5f * (float)h; unsigned int word = 0u;
FN(float, side, unsigned int byte, int o) { if (byte == 0u) { return 0.0f; } float f = (float)byte * 0.003921569f; float q = LD(phi, o); if (q < 0.0f) { return f; } in_ = false; return f * fin(me, q); }
FN(float, rim, int bit) { if ((open & bit) != 0) { return 1.0f; } return 0.0f; }
if (i > 0) { s += side(a & 255u, c - 1); if (LD(phi, c - 1) < 0.0f) { word = word | (a & 255u); } } else { s += rim(1); in_ = false; }
if (j > 0) { s += side((a >> 8) & 255u, c - sy); if (LD(phi, c - sy) < 0.0f) { word = word | (a & 0xff00u); } } else { in_ = false; }
if (k > 0) { s += side((a >> 16) & 255u, c - sz); if (LD(phi, c - sz) < 0.0f) { word = word | (a & 0xff0000u); } } else { s += rim(16); in_ = false; }
if (i < nx - 1) { s += side(AS_UINT(LD(op, c + 1)) & 255u, c + 1); } else { s += rim(2); in_ = false; }
if (j < ny - 1) { s += side((AS_UINT(LD(op, c + sy)) >> 8) & 255u, c + sy); } else { in_ = false; }
if (k < nz - 1) { s += side((AS_UINT(LD(op, c + sz)) >> 16) & 255u, c + sz); } else { s += rim(32); in_ = false; }
ST(wo, gid, AS_FLOAT(word)); ST(di, gid, s * 1.000002f);
// where it is crowded it is to spread, and where there are gaps inside to close: a little at a time
float r = LD(rho, c); float e = r > 1.05f ? r - 1.05f : (in_ && r < 0.9f ? r - 0.9f : 0.0f); ST(ex, gid, clamp(e, -0.3f, 0.6f) * fminf(0.12f / (float)dt, 12.0f));
` ) ) ) } n )
}

@ __project inout Liquid l f dt → b {
    : GpuKit kit . l kit
    : i n ( __cells l )
    : i open ( _liquid_open l )
    // walls, and what pulls
    : ~ GkCall c ( gk_call_new )
    ( __io3 c . l u . l v . l w ) ( _liquid_grid c l ) ( gk_call_i64 c `open` open )
    ( gk_call_f64 c `ax` * dt . . l gravity x ) ( gk_call_f64 c `ay` * dt . . l gravity y ) ( gk_call_f64 c `az` * dt . . l gravity z )
    ? ( fl_go kit c `fl_pull` \ → String { ^ ( fl_join3 ( _grid_src ) FACE_OF `
if (iu) { ST(u, c, (i == 0 && (open & 1) == 0) || (i == nx && (open & 2) == 0) ? 0.0f : LD(u, c) + (float)ax); }
if (iv) { ST(v, c, j == 0 || j == ny ? 0.0f : LD(v, c) + (float)ay); }
if (iw) { ST(w, c, (k == 0 && (open & 16) == 0) || (k == nz && (open & 32) == 0) ? 0.0f : LD(w, c) + (float)az); }
` ) } ( __faces l ) ) {} { ^ F }
    ? ( __system l dt ) {} { ^ F }
    ? ( pressure_grids . l pr ) {} { ^ F }
    // (the flow out of a cell counts every face as open as the solids leave it)
    : ~ GkCall d ( gk_call_new )
    ( __in3 d . l u . l v . l w ) ( gk_call_dev_in d `wo` . l faces_open ) ( gk_call_dev_in d `di` ( pressure_diag . l pr ) ) ( gk_call_dev_in d `ex` . l ex ) ( gk_call_dev d `b` ( pressure_rhs . l pr ) )
    ( _liquid_grid d l ) ( _liquid_place d l ) ( solid_bind d . l map ) ( gk_call_i64 d `moving` ? . . l map moving 1 0 ) ( gk_call_i64 d `any` ? . . l map any 1 0 )
    ? ( fl_go kit d `fl_div` \ → String { ^ ( fl_join3 ( _grid_src ) ( _solid_src ) ( string_data ( fl_join CELL_OF ( _div_src ) ) ) ) } n ) {} { ^ F }
    = . . l pr enough * 0.02 . l cell
    = . . l pr steps 24
    ? ( pressure_solve . l pr . l p F ) {} { ^ F }
    : ~ GkCall e ( gk_call_new )
    ( __io3 e . l u . l v . l w ) ( gk_call_dev_in e `op` . l faces_open ) ( gk_call_dev_in e `phi` . l phi ) ( gk_call_dev_in e `p` . l p ) ( gk_call_dev e `known` . l known ) ( _liquid_grid e l ) ( gk_call_i64 e `open` open )
    ^ ( fl_go kit e `fl_unpress_liquid` \ → String { ^ ( fl_join3 ( _grid_src ) ( __fin_src ) ( string_data ( fl_join FACE_OF `
unsigned int got = 0u; int cc = k * sz + j * sy + i;
// a face between two cells lo and hi: what it gains, and whether it has a wet side
bool wet = false;
FN(float, gain, int hi, int lo, unsigned int byte) { float a = LD(phi, lo); float b = LD(phi, hi); wet = false; if (byte == 0u) { return 0.0f; } if (a < 0.0f && b < 0.0f) { wet = true; return LD(p, lo) - LD(p, hi); } if (a < 0.0f) { wet = true; return LD(p, lo) * fin(a, b); } if (b < 0.0f) { wet = true; return -LD(p, hi) * fin(b, a); } return 0.0f; }
FN(float, rim_gain, int in_, float sign, bool is_open) { wet = LD(phi, in_) < 0.0f; return is_open && wet ? sign * LD(p, in_) : 0.0f; }
if (iu) { float d; if (i == 0) { d = rim_gain(cc, -1.0f, (open & 1) != 0); } else if (i == nx) { d = rim_gain(cc - 1, 1.0f, (open & 2) != 0); } else { d = gain(cc, cc - 1, AS_UINT(LD(op, cc)) & 255u); } if (wet) { got = got | 1u; ST(u, c, LD(u, c) + d); } }
if (iv) { float d = 0.0f; if (j == 0) { wet = LD(phi, cc) < 0.0f; } else if (j == ny) { wet = LD(phi, cc - sy) < 0.0f; } else { d = gain(cc, cc - sy, (AS_UINT(LD(op, cc)) >> 8) & 255u); } if (wet) { got = got | 256u; ST(v, c, LD(v, c) + d); } }
if (iw) { float d; if (k == 0) { d = rim_gain(cc, -1.0f, (open & 16) != 0); } else if (k == nz) { d = rim_gain(cc - sz, 1.0f, (open & 32) != 0); } else { d = gain(cc, cc - sz, (AS_UINT(LD(op, cc)) >> 16) & 255u); } if (wet) { got = got | 65536u; ST(w, c, LD(w, c) + d); } }
ST(known, gid, AS_FLOAT(got));
` ) ) ) } ( __faces l ) )
}

// Velocities go on into the air and the solids, a face further each round; a byte for
// each of the three says in which round a face got its.
@ __spread inout Liquid l i rounds → b {
    : GpuKit kit . l kit
    : ~ b ok T
    : ~ i r 1
    ~ <= r rounds {
        : ~ GkCall c ( gk_call_new )
        ( __io3 c . l u . l v . l w ) ( gk_call_dev c `known` . l known ) ( _liquid_grid c l ) ( gk_call_i64 c `turn` r )
        = ok & ok ( fl_go kit c `fl_spread` \ → String { ^ ( fl_join3 ( _grid_src ) FACE_OF `
FN(unsigned int, when, int a, int b, int d) { return a < 0 || b < 0 || d < 0 || a > nx || b > ny || d > nz ? 0u : AS_UINT(LD(known, d * fz + b * fy + a)); }
unsigned int me = AS_UINT(LD(known, c));
unsigned int m0 = when(i - 1, j, k); unsigned int m1 = when(i + 1, j, k); unsigned int m2 = when(i, j - 1, k); unsigned int m3 = when(i, j + 1, k); unsigned int m4 = when(i, j, k - 1); unsigned int m5 = when(i, j, k + 1);
FN(bool, has, unsigned int m, int sh) { unsigned int t = (m >> sh) & 255u; return t > 0u && t <= (unsigned int)turn; }
if (((me) & 255u) == 0u && iu) { float s = 0.0f; float n = 0.0f; if (has(m0, 0)) { s += LD(u, c - 1); n += 1.0f; } if (has(m1, 0)) { s += LD(u, c + 1); n += 1.0f; } if (has(m2, 0)) { s += LD(u, c - fy); n += 1.0f; } if (has(m3, 0)) { s += LD(u, c + fy); n += 1.0f; } if (has(m4, 0)) { s += LD(u, c - fz); n += 1.0f; } if (has(m5, 0)) { s += LD(u, c + fz); n += 1.0f; } if (n > 0.0f) { ST(u, c, s / n); me = me | (unsigned int)(turn + 1); } }
if (((me >> 8) & 255u) == 0u && iv) { float s = 0.0f; float n = 0.0f; if (has(m0, 8)) { s += LD(v, c - 1); n += 1.0f; } if (has(m1, 8)) { s += LD(v, c + 1); n += 1.0f; } if (has(m2, 8)) { s += LD(v, c - fy); n += 1.0f; } if (has(m3, 8)) { s += LD(v, c + fy); n += 1.0f; } if (has(m4, 8)) { s += LD(v, c - fz); n += 1.0f; } if (has(m5, 8)) { s += LD(v, c + fz); n += 1.0f; } if (n > 0.0f) { ST(v, c, s / n); me = me | ((unsigned int)(turn + 1) << 8); } }
if (((me >> 16) & 255u) == 0u && iw) { float s = 0.0f; float n = 0.0f; if (has(m0, 16)) { s += LD(w, c - 1); n += 1.0f; } if (has(m1, 16)) { s += LD(w, c + 1); n += 1.0f; } if (has(m2, 16)) { s += LD(w, c - fy); n += 1.0f; } if (has(m3, 16)) { s += LD(w, c + fy); n += 1.0f; } if (has(m4, 16)) { s += LD(w, c - fz); n += 1.0f; } if (has(m5, 16)) { s += LD(w, c + fz); n += 1.0f; } if (n > 0.0f) { ST(w, c, s / n); me = me | ((unsigned int)(turn + 1) << 16); } }
ST(known, c, AS_FLOAT(me));
` ) } ( __faces l ) )
        = r + r 1
    }
    ^ ok
}

// ── grid → particles ──

// `slope_@(p)`: a velocity between the faces, and how it changes along x, y and z.
@ __slope s name s shift s lx s ly s lz → String {
    : String a ( _replace `FN(vec4, slope_@, vec3 p) {
    p = p - vec3($); float X = clamp(p.x, 0.0f, (float)(%) - 0.0001f); float Y = clamp(p.y, 0.0f, (float)(#) - 0.0001f); float Z = clamp(p.z, 0.0f, (float)(!) - 0.0001f);
    int i = (int)X; int j = (int)Y; int k = (int)Z; float a_ = X - (float)i; float b_ = Y - (float)j; float g_ = Z - (float)k; int c = k * fz + j * fy + i;
    float v0 = LD(@, c); float v1 = LD(@, c + 1); float v2 = LD(@, c + fy); float v3 = LD(@, c + fy + 1); c += fz; float v4 = LD(@, c); float v5 = LD(@, c + 1); float v6 = LD(@, c + fy); float v7 = LD(@, c + fy + 1);
    float e00 = mix(v0, v1, a_); float e10 = mix(v2, v3, a_); float e01 = mix(v4, v5, a_); float e11 = mix(v6, v7, a_);
    return vec4(mix(mix(e00, e10, b_), mix(e01, e11, b_), g_), mix(mix(v1 - v0, v3 - v2, b_), mix(v5 - v4, v7 - v6, b_), g_), mix(e10 - e00, e11 - e01, g_), mix(e01 - e00, e11 - e10, b_));
}
` `@` name )
    : String b ( _replace ( string_data a ) `$` shift )
    : String c ( _replace ( string_data b ) `%` lx )
    : String d ( _replace ( string_data c ) `#` ly )
    ^ ( _replace ( string_data d ) `!` lz )
}

@ __to_beads inout Liquid l f dt → b {
    : ~ GkCall c ( gk_call_new )
    ( __in3 c . l u . l v . l w ) ( gk_call_dev_in c `u1` . l u1 ) ( gk_call_dev_in c `v1` . l v1 ) ( gk_call_dev_in c `w1` . l w1 ) ( __beads_out c l ) ( _liquid_grid c l ) ( _liquid_place c l ) ( solid_bind c . l map )
    ( gk_call_i64 c `any` ? . . l map any 1 0 ) ( gk_call_i64 c `open` ( _liquid_open l ) ) ( gk_call_f64 c `t` / dt . l cell ) ( gk_call_f64 c `flip` ( float_pow ( f_clamp . l flip 0.0 1.0 ) * dt 120.0 ) ) ( gk_call_f64 c `grip` . l grip )
    ^ ( fl_go . l kit c `fl_to_beads` \ → String {
        : ~ String o ( _flow_src )
        ( _readers o `1` )
        ( string_push_str o ( string_data ( __slope `u` `0.0f, 0.5f, 0.5f` `nx` `ny - 1` `nz - 1` ) ) )
        ( string_push_str o ( string_data ( __slope `v` `0.5f, 0.0f, 0.5f` `nx - 1` `ny` `nz - 1` ) ) )
        ( string_push_str o ( string_data ( __slope `w` `0.5f, 0.5f, 0.0f` `nx - 1` `ny - 1` `nz` ) ) )
        ( string_push_str o ( _solid_src ) )
        ( string_push_str o `
if (gid >= n) { return; } long long e = 4 * gid; vec4 a4 = LDV4(a, e); vec3 x = vec3(a4.x, a4.y, a4.z); float fl = (float)flip; float hh = (float)h; vec3 org = vec3((float)ox, (float)oy, (float)oz);
vec4 pu = slope_u(x); vec4 pv = slope_v(x); vec4 pw = slope_w(x); vec3 was = vec3(LD(bx, e), LD(by, e), LD(bz, e)) - vec3(u1_at(x), v1_at(x), w1_at(x)); vec3 nv = vec3(pu.x, pv.x, pw.x) + was * fl;
vec3 y = gone(x, -(float)t);
if (any > 0) {
    vec3 p = org + y * hh; float d = solid_d(p); float m = 0.1f * hh;
    if (d < m) {
        vec3 q = solid_n(p, 0.5f * hh); p += q * (m - d); y = (p - org) / hh; solid_d(p); vec3 sv = solid_v(p); vec3 rel = nv - sv; float into = dot(rel, q); if (into < 0.0f) { rel = rel - q * into; } nv = sv + rel * (1.0f - (float)grip);
    }
}
float s_ = 0.001f; float X = (float)nx; float Y = (float)ny; float Z = (float)nz;
if ((open & 1) == 0 && y.x < s_) { y.x = s_; nv.x = fmaxf(nv.x, 0.0f); } if ((open & 2) == 0 && y.x > X - s_) { y.x = X - s_; nv.x = fminf(nv.x, 0.0f); }
if (y.y < s_) { y.y = s_; nv.y = fmaxf(nv.y, 0.0f); } if (y.y > Y - s_) { y.y = Y - s_; nv.y = fminf(nv.y, 0.0f); }
if ((open & 16) == 0 && y.z < s_) { y.z = s_; nv.z = fmaxf(nv.z, 0.0f); } if ((open & 32) == 0 && y.z > Z - s_) { y.z = Z - s_; nv.z = fminf(nv.z, 0.0f); }
ST(a, e, y.x); ST(a, e + 1, y.y); ST(a, e + 2, y.z);
ST(bx, e, nv.x); ST(bx, e + 1, pu.y); ST(bx, e + 2, pu.z); ST(bx, e + 3, pu.w); ST(by, e, nv.y); ST(by, e + 1, pv.y); ST(by, e + 2, pv.z); ST(by, e + 3, pv.w); ST(bz, e, nv.z); ST(bz, e + 1, pw.y); ST(bz, e + 2, pw.z); ST(bz, e + 3, pw.w);
` )
        ^ o
    } . l n )
}

// ── time ──

// The greatest speed along an axis, m/s.
@ liquid_speed Liquid l → f {
    : i m ( __faces l )
    ? | == . l steps 0 ! & & ( fl_most . l kit . l red . l u m 0 ) ( fl_most . l kit . l red . l v m 1 ) ( fl_most . l kit . l red . l w m 2 ) { ^ 0.0 } {}
    : ( Vec f ) r ( fl_results . l kit . l red )
    ^ ( f_max ( vec_at [f] r 0 ) ( f_max ( vec_at [f] r 1 ) ( vec_at [f] r 2 ) ) )
}

// One step of `dt` seconds, whatever the speeds.
@ liquid_once inout Liquid l f dt → b {
    ? & ( liquid_ok l ) ( fl_finite dt ) {} { ^ F }
    : GpuKit kit . l kit
    ? ( __walls l ) {} { ^ F }
    ? == . l steps 0 { ? ( fl_fill kit . l p ( __cells l ) 0.0 ) {} { ^ F } } {}
    : ~ i k 0
    ~ < k ( vec_len [Spout] . l spouts ) {
        : Spout s ( mem_dup ( vec_at [Spout] . l spouts k ) )
        ? . s on { ? ( __pour l . s shape . s vel ) {} { ^ F } } {}
        = k + k 1
    }
    ? ( _liquid_order l ) {} { ^ F }
    : i m ( __faces l )
    ? > . l n 0 {
        ? & & & ( __to_grid l ) ( fl_copy kit . l u1 . l u m ) ( fl_copy kit . l v1 . l v m ) ( fl_copy kit . l w1 . l w m ) {} { ^ F }
        ? & & ( __project l dt ) ( __spread l 4 ) ( __to_beads l dt ) {} { ^ F }
    } {}
    = . l time + . l time dt
    = . l steps + . l steps 1
    ^ T
}

// `dt` seconds further, in as many even steps as `cfl` and `max_step` ask for.
@ liquid_step inout Liquid l f dt → b {
    ? & ( liquid_ok l ) ( fl_finite dt ) {} { ^ F }
    ( gk_async . l kit T )
    : f g ( v3_len . l gravity )
    : ~ f left dt
    : ~ b ok T
    ~ & ok > left * 1.0e-9 dt {
        : f sp ( liquid_speed l )
        // (what falls gets faster within the step)
        : f most ( f_min . l max_step / * . l cfl . l cell ( f_max 1.0e-6 + sp ( float_sqrt * * g . l cell . l cfl ) ) )
        : f h ( fl_part left most )
        = ok & > h 0.0 ( liquid_once l h )
        = left - left h
    }
    ( gk_async . l kit F )
    ^ & ok ( gk_sync . l kit )
}

// Where the particles are, metres: three numbers each.
@ liquid_points Liquid l → ( Vec f32 ) {
    : ( Vec f32 ) o ( vec_with_cap [f32] * 3 . l n )
    : ( Vec f32 ) a ( fl_download . l kit . l a * 4 . l n )
    : ( Slice f32 ) s ( slice_from_vec [f32] a )
    : ~ i k 0
    ~ < k / ( vec_len [f32] a ) 4 {
        ( push3 o ( v3_mad . l from ( v3 # f ( slice_at [f32] s * 4 k ) # f ( slice_at [f32] s + * 4 k 1 ) # f ( slice_at [f32] s + * 4 k 2 ) ) . l cell ) )
        = k + k 1
    }
    ^ o
}

// Of water, 1000 kg/m³: its volume in m³, its energy of motion and of height over the
// box's floor in J.
: LiquidTotals { f volume f kinetic f potential }

@ liquid_totals Liquid l → LiquidTotals {
    : GpuKit kit . l kit
    : f bead / * . l cell * . l cell . l cell # f PARTICLES_A_CELL
    : ~ GkCall c ( gk_call_new )
    ( __beads c l ) ( gk_call_dev c `o` . l val )
    ? | == . l n 0 ! & & ( fl_go kit c `fl_speeds` \ → String { ^ ( fl_text `if (gid < n) { float x = LD(bx, 4 * gid); float y = LD(by, 4 * gid); float z = LD(bz, 4 * gid); ST(o, gid, x * x + y * y + z * z); }` ) } . l n ) ( fl_sum kit . l red . l val . l n 1 0 0 ) ( fl_sum kit . l red . l a . l n 4 1 1 ) { ^ @ LiquidTotals { 0.0 0.0 0.0 } } {}
    : ( Vec f ) r ( fl_results kit . l red )
    ^ @ LiquidTotals { * bead # f . l n * * 500.0 bead ( vec_at [f] r 0 ) * * * 1000.0 bead . l cell * ( vec_at [f] r 1 ) ( float_abs . . l gravity y ) }
}
