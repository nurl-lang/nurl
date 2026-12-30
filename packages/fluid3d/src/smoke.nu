// fluid3d/smoke.nu — smoke and fire in a box of cells.
//
//   : ~ Smoke s ( smoke_new kit ( v3 -1.0 0.0 -1.0 ) ( v3 2.0 4.0 2.0 ) 0.02 )
//   : i pit ( smoke_puff s ( puff_new ( v3 0.0 0.1 0.0 ) 0.2 ) )
//   ( smoke_step s 0.04 )                          a frame further, in as many steps as it takes
//   : Volume v ( smoke_volume s `smoke` )
//
// Velocities stand on the cells' faces and are carried by themselves with a second
// look back (MacCormack), so that eddies live. A cell holds four numbers: smoke, heat
// (kelvin above the air's), fuel, and how much burnt there just now.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/float.nu`
$ `deps/vmath/src/vmath.nu`
$ `deps/scene3d/src/scene.nu`
$ `kit.nu`
$ `noise.nu`
$ `flow.nu`
$ `solid.nu`
$ `pressure.nu`

// Something that gives off smoke, heat or fuel: a Ball, a Block or a Pill (`size` as
// a Body's; a Mould counts as a ball). What is inside comes to the values given, by 1 − exp(−rate·seconds).
: Puff {
    Blocker kind
    V3 size
    Aff at
    V3 vel  // of what comes out
    f push  // how hard it is brought to vel, 1/s; 0: not at all
    f smoke
    f heat
    f fuel
    f rate
    f ragged  // 0 … 1: how much of it noise eats away
    f grain  // size of the noise's lumps, m
    f flicker  // how fast it changes, 1/s
    b on
}

@ puff_new V3 at f r → Puff { ^ @ Puff { @ Blocker { Ball } ( v3 r 0.0 0.0 ) ( aff_move at ) ( v3_zero ) 0.0 1.0 200.0 0.0 20.0 0.5 * 0.5 r 1.5 T } }

// Which sides of the box air passes through.
: Sides { b x0 b x1 b y0 b y1 b z0 b z1 }

@ sides_open → Sides { ^ @ Sides { T T F T T T } }

@ sides_closed → Sides { ^ @ Sides { F F F F F F } }

: Smoke {
    GpuKit kit
    i nx
    i ny
    i nz
    f cell
    V3 from  // the box's corner
    f time
    i steps
    // what it does; change these at any time
    Sides sides
    f air  // kelvin
    f lift  // times what hot air is lifted by
    f weight  // m/s² down for smoke of 1
    f curl  // how fast eddies the grid loses are spun up again, 1/s
    f stir  // turbulence smaller than the box knows, m/s²
    f stir_size
    f fade  // of smoke, 1/s
    f cool  // heat lost to mixing, 1/s
    f glowing  // heat lost as light: 1/s at 1500 K
    V3 wind
    f gust  // 0 … 1
    f burn  // how fast fuel burns, 1/s
    f ignite  // kelvin above the air's
    f fuel_heat  // kelvin that a fuel of 1 gives
    f soot  // smoke that a fuel of 1 gives
    f flame  // density of the soot that glows in a flame: what smoke_volume adds where fuel of 1 burns
    f swell  // how many times its own volume burning fuel of 1 adds
    f keen  // 0 … 1: how much of what carrying blurs is brought back; near 1 the grid shows
    f cfl  // cells a step may carry things
    f max_step  // s
    i seed
    ( Vec Puff ) puffs
    // on the device
    GkBuf u
    GkBuf v
    GkBuf w
    GkBuf u1
    GkBuf v1
    GkBuf w1
    GkBuf q
    GkBuf q1
    GkBuf q2
    GkBuf ex
    GkBuf p
    Pressure pr
    SolidMap map
    Reduce red
    b fresh  // the walls are to be looked at again
    i was_sides
}

@ __bits Sides s → i {
    ^ + + + + + ? . s x0 1 0 ? . s x1 2 0 ? . s y0 4 0 ? . s y1 8 0 ? . s z0 16 0 ? . s z1 32 0
}

// Fuel that burns as it comes out: a bed of embers r wide, `deep` thick.
@ puff_fire V3 at f r f deep → Puff {
    ^ @ Puff { @ Blocker { Block } ( v3 r * 0.5 deep r ) ( aff_move at ) ( v3_zero ) 0.0 0.0 700.0 1.0 15.0 0.9 * 0.45 r 3.0 T }
}

// What the numbers of a wood fire are.
@ smoke_burns inout Smoke s → v {
    = . s curl 4.0
    = . s fade 0.5
    = . s cool 0.5
    = . s glowing 2.0
    = . s burn 5.0
    = . s soot 0.15
    = . s flame 1.0
    = . s swell 2.0
}

// A box of still air at `from`, at least `size`; its cells are `cell` wide and as many
// along each side as is a multiple of 16. `smoke_ok` is F, and so is every step of it,
// where there can be no such box: a cell of nothing, a size that is no number, more than
// two thousand million cells.
@ smoke_new GpuKit kit V3 from V3 size f cell → Smoke {
    : i sx ( fl_side . size x cell 16 )
    : i sy ( fl_side . size y cell 16 )
    : i sz ( fl_side . size z cell 16 )
    : b can & ( fl_fits sx sy sz ) ( v3_is_finite from )
    : i nx ? can sx 16
    : i ny ? can sy 16
    : i nz ? can sz 16
    : i n ? can * * nx ny nz -1
    : i m ? can ( faces_n nx ny nz ) -1
    : Smoke s @ Smoke {
        ( GpuKit_share kit ) nx ny nz ? can cell 1.0 from 0.0 0
        ( sides_open ) 293.0 1.0 0.2 2.0 0.0 0.1 0.05 0.1 0.3 ( v3_zero ) 0.0
        8.0 150.0 1600.0 0.3 1.0 2.0 0.85 2.5 0.02 1 ( vec_new [Puff] )
        ( fl_f32 kit m ) ( fl_f32 kit m ) ( fl_f32 kit m ) ( fl_f32 kit m ) ( fl_f32 kit m ) ( fl_f32 kit m )
        ( fl_f32 kit * 4 n ) ( fl_f32 kit * 4 n ) ( fl_f32 kit * 4 n ) ( fl_f32 kit n ) ( fl_f32 kit n )
        ( pressure_new kit nx ny nz ) ( solid_map_new kit ) ( reduce_new kit ( most_i 1 m ) 8 ) T 0
    }
    ^ s
}

// The device has room for it.
@ smoke_ok Smoke s → b { ^ & & & & & ( gk_buf_ok . s w1 ) ( gk_buf_ok . s q ) ( gk_buf_ok . s q1 ) ( gk_buf_ok . s q2 ) ( gk_buf_ok . s p ) ( pressure_ok . s pr ) }

// Its number, by which `. s puffs` has it.
@ smoke_puff inout Smoke s sink Puff p → i { ( vec_push [Puff] . s puffs p ) ^ - ( vec_len [Puff] . s puffs ) 1 }

// The solids as they stand now. Again whenever one has moved.
@ smoke_obstacles inout Smoke s Obstacles o → b {
    = . s fresh T
    ^ ( solid_map_put . s kit . s map o )
}

@ __cells Smoke s → i { ^ * * . s nx . s ny . s nz }

@ __faces Smoke s → i { ^ ( faces_n . s nx . s ny . s nz ) }

@ __grid inout GkCall c Smoke s → v { ( _bind_grid c . s nx . s ny . s nz ) }

@ __in3 inout GkCall c GkBuf u GkBuf v GkBuf w → v { ( gk_call_dev_in c `u` u ) ( gk_call_dev_in c `v` v ) ( gk_call_dev_in c `w` w ) }

@ __io3 inout GkCall c GkBuf u GkBuf v GkBuf w → v { ( gk_call_dev c `u` u ) ( gk_call_dev c `v` v ) ( gk_call_dev c `w` w ) }

// Metres of a place in cells.
@ __place inout GkCall c Smoke s → v { ( gk_call_f64 c `h` . s cell ) ( gk_call_f64 c `ox` . . s from x ) ( gk_call_f64 c `oy` . . s from y ) ( gk_call_f64 c `oz` . . s from z ) }

@ __zero Smoke s → b {
    : i m ( __faces s )
    ^ & & & & & ( fl_fill . s kit . s u m . . s wind x ) ( fl_fill . s kit . s v m . . s wind y ) ( fl_fill . s kit . s w m . . s wind z )
    ( fl_fill . s kit . s q * 4 ( __cells s ) 0.0 ) ( fl_fill . s kit . s ex ( __cells s ) 0.0 ) ( fl_fill . s kit . s p ( __cells s ) 0.0 )
}

// ── carrying ──

@ __outside inout GkCall c Smoke s → v { ( gk_call_i64 c `open` ( __bits . s sides ) ) ( gk_call_f64 c `wx` . . s wind x ) ( gk_call_f64 c `wy` . . s wind y ) ( gk_call_f64 c `wz` . . s wind z ) }

// `beyond(p)`: outside, through an open side, where the air has the wind's speed.
@ __beyond → s {
    ^ `
FN(bool, beyond, vec3 p) { return (p.x < 0.0f && (open & 1) != 0) || (p.x > (float)nx && (open & 2) != 0) || (p.y < 0.0f && (open & 4) != 0) || (p.y > (float)ny && (open & 8) != 0) || (p.z < 0.0f && (open & 16) != 0) || (p.z > (float)nz && (open & 32) != 0); }
`
}

@ __carry_faces inout Smoke s f t → b {
    : GpuKit kit . s kit
    : i m ( __faces s )
    : ~ GkCall c ( gk_call_new )
    ( __in3 c . s u . s v . s w ) ( gk_call_dev c `ou` . s u1 ) ( gk_call_dev c `ov` . s v1 ) ( gk_call_dev c `ow` . s w1 ) ( __grid c s ) ( gk_call_f64 c `t` t ) ( __outside c s )
    ? ( fl_go kit c `fl_carry_faces` \ → String { ^ ( fl_join3 ( string_data ( fl_join ( string_data ( _flow_src ) ) ( __beyond ) ) ) FACE_OF `
vec3 a = gone(g + vec3(0.0f, 0.5f, 0.5f), (float)t); if (iu) { ST(ou, c, beyond(a) ? (float)wx : u_at(a)); }
a = gone(g + vec3(0.5f, 0.0f, 0.5f), (float)t); if (iv) { ST(ov, c, beyond(a) ? (float)wy : v_at(a)); }
a = gone(g + vec3(0.5f, 0.5f, 0.0f), (float)t); if (iw) { ST(ow, c, beyond(a) ? (float)wz : w_at(a)); }
` ) } m ) {} { ^ F }
    // back again: half of what the way there and back changed was lost on the way there.
    // The faces' new speeds wait in q2, three a cell, until the cells were carried by the old
    : ~ GkCall d ( gk_call_new )
    ( __in3 d . s u . s v . s w ) ( gk_call_dev_in d `u1` . s u1 ) ( gk_call_dev_in d `v1` . s v1 ) ( gk_call_dev_in d `w1` . s w1 )
    ( gk_call_dev d `o` . s q2 ) ( __grid d s ) ( gk_call_f64 d `t` t ) ( gk_call_f64 d `kv` * 0.5 . s keen ) ( __outside d s )
    ? ( fl_go kit d `fl_carry_faces_back` \ → String {
        : ~ String o ( _flow_src )
        ( _readers o `1` )
        ( string_push_str o ( __beyond ) )
        ( string_push_str o FACE_OF )
        ( string_push_str o `
float r = 0.0f; int cc = k * sz + j * sy + i; bool keep = i < nx && j < ny && k < nz; float tt = (float)t; if (!keep) { return; }
{ vec3 p = g + vec3(0.0f, 0.5f, 0.5f); vec3 a = gone(p, tt); vec3 b = gone(p, -tt); if (beyond(a)) { r = (float)wx; } else { u_at(a); float lo = s_lo; float hi = s_hi; r = LD(u1, c); if (!beyond(b)) { r = clamp(r + (float)kv * (LD(u, c) - u1_at(b)), lo, hi); } } ST(o, 4 * (long long)cc, r); }
{ vec3 p = g + vec3(0.5f, 0.0f, 0.5f); vec3 a = gone(p, tt); vec3 b = gone(p, -tt); if (beyond(a)) { r = (float)wy; } else { v_at(a); float lo = s_lo; float hi = s_hi; r = LD(v1, c); if (!beyond(b)) { r = clamp(r + (float)kv * (LD(v, c) - v1_at(b)), lo, hi); } } ST(o, 4 * (long long)cc + 1, r); }
{ vec3 p = g + vec3(0.5f, 0.5f, 0.0f); vec3 a = gone(p, tt); vec3 b = gone(p, -tt); if (beyond(a)) { r = (float)wz; } else { w_at(a); float lo = s_lo; float hi = s_hi; r = LD(w1, c); if (!beyond(b)) { r = clamp(r + (float)kv * (LD(w, c) - w1_at(b)), lo, hi); } } ST(o, 4 * (long long)cc + 2, r); }
` )
        ^ o
    } m ) {} { ^ F }
    ^ T
}

// The four numbers of a cell, by the old velocities; then the faces get their new ones.
@ __carry_cells inout Smoke s f t → b {
    : GpuKit kit . s kit
    : i n ( __cells s )
    : i open ( __bits . s sides )
    : ~ GkCall c ( gk_call_new )
    ( __in3 c . s u . s v . s w ) ( gk_call_dev_in c `q` . s q ) ( gk_call_dev c `o` . s q1 ) ( __grid c s ) ( gk_call_f64 c `t` t ) ( gk_call_i64 c `open` open )
    ? ( fl_go kit c `fl_carry_cells` \ → String { ^ ( fl_join3 ( string_data ( _flow_src ) ) ( string_data ( fl_join ( __beyond ) ( string_data ( _replace ( __cell_reader ) `@` `q` ) ) ) ) ( string_data ( fl_join CELL_OF `
vec4 r = q_at(gone(g, (float)t)); ST(o, 4 * gid, r.x); ST(o, 4 * gid + 1, r.y); ST(o, 4 * gid + 2, r.z); ST(o, 4 * gid + 3, r.w);
` ) ) ) } n ) {} { ^ F }
    // (into lists that are free here, as the old numbers are still read: u1, v1, w1 and ex)
    : ~ GkCall d ( gk_call_new )
    ( __in3 d . s u . s v . s w ) ( gk_call_dev_in d `q` . s q ) ( gk_call_dev_in d `q1` . s q1 )
    ( gk_call_dev d `a` . s u1 ) ( gk_call_dev d `b` . s v1 ) ( gk_call_dev d `d` . s w1 ) ( gk_call_dev d `e` . s ex ) ( __grid d s ) ( gk_call_f64 d `t` t ) ( gk_call_f64 d `kv` * 0.5 . s keen ) ( gk_call_i64 d `open` open )
    ? ( fl_go kit d `fl_carry_cells_back` \ → String {
        : ~ String o ( _flow_src )
        ( string_push_str o ( __beyond ) )
        ( string_push_str o ( string_data ( _replace ( __cell_reader ) `@` `q` ) ) )
        ( string_push_str o ( string_data ( _replace ( __cell_reader ) `@` `q1` ) ) )
        ( string_push_str o CELL_OF )
        ( string_push_str o `
q_at(gone(g, (float)t)); vec4 lo = q_lo; vec4 hi = q_hi; vec4 r = LDV4(q1, 4 * gid) + (LDV4(q, 4 * gid) - q1_at(gone(g, -(float)t))) * (float)kv; r = fminf(fmaxf(r, lo), hi);
ST(a, gid, r.x); ST(b, gid, r.y); ST(d, gid, r.z); ST(e, gid, r.w);
` )
        ^ o
    } n ) {} { ^ F }
    : ~ GkCall f ( gk_call_new )
    ( gk_call_dev_in f `a` . s u1 ) ( gk_call_dev_in f `b` . s v1 ) ( gk_call_dev_in f `d` . s w1 ) ( gk_call_dev_in f `e` . s ex ) ( gk_call_dev f `q` . s q ) ( gk_call_i64 f `n` n )
    ? ( fl_go kit f `fl_carry_put` \ → String { ^ ( fl_text `if (gid < n) { ST(q, 4 * gid, LD(a, gid)); ST(q, 4 * gid + 1, LD(b, gid)); ST(q, 4 * gid + 2, LD(d, gid)); ST(q, 4 * gid + 3, LD(e, gid)); }` ) } n ) {} { ^ F }
    // the faces' new velocities
    : ~ GkCall g ( gk_call_new )
    ( __io3 g . s u . s v . s w ) ( gk_call_dev_in g `q` . s q2 ) ( __grid g s )
    ^ ( fl_go kit g `fl_carry_faces_put` \ → String { ^ ( fl_join3 ( _grid_src ) CELL_OF `
int f = k * fz + j * fy + i; vec4 r = LDV4(q, 4 * gid); ST(u, f, r.x); ST(v, f, r.y); ST(w, f, r.z); if (i == nx - 1) { ST(u, f + 1, r.x); } if (j == ny - 1) { ST(v, f + fy, r.y); } if (k == nz - 1) { ST(w, f + fz, r.z); }
` ) } n )
}

// `@_at(p)`: the four numbers of a cell between the cells' middles, nothing beyond an
// open side; q_lo and q_hi the least and greatest around.
@ __cell_reader → s {
    ^ `
vec4 @_lo = vec4(0.0f); vec4 @_hi = vec4(0.0f);
FN(vec4, @_at, vec3 p) {
    if (beyond(p)) { @_lo = vec4(0.0f); @_hi = vec4(0.0f); return vec4(0.0f); }
    float x = clamp(p.x - 0.5f, 0.0f, (float)(nx - 1) - 0.0001f); float y = clamp(p.y - 0.5f, 0.0f, (float)(ny - 1) - 0.0001f); float z = clamp(p.z - 0.5f, 0.0f, (float)(nz - 1) - 0.0001f); int i = (int)x; int j = (int)y; int k = (int)z; float a = x - (float)i; float b = y - (float)j; float g = z - (float)k; long long c = 4 * (long long)(k * sz + j * sy + i);
    vec4 v0 = LDV4(@, c); vec4 v1 = LDV4(@, c + 4); vec4 v2 = LDV4(@, c + 4 * sy); vec4 v3 = LDV4(@, c + 4 * sy + 4); c += 4 * (long long)sz; vec4 v4 = LDV4(@, c); vec4 v5 = LDV4(@, c + 4); vec4 v6 = LDV4(@, c + 4 * sy); vec4 v7 = LDV4(@, c + 4 * sy + 4);
    @_lo = fminf(fminf(fminf(v0, v1), fminf(v2, v3)), fminf(fminf(v4, v5), fminf(v6, v7))); @_hi = fmaxf(fmaxf(fmaxf(v0, v1), fmaxf(v2, v3)), fmaxf(fmaxf(v4, v5), fmaxf(v6, v7)));
    return mix(mix(mix(v0, v1, a), mix(v2, v3, a), b), mix(mix(v4, v5, a), mix(v6, v7, a), b), g);
}
`
}

// ── sources, burning, cooling ──

@ __puff_words Puff p → ( Vec f32 ) {
    : ( Vec f32 ) v ( vec_new [f32] )
    : Aff back ?? ( aff_inverse . p at ) { T m → m F → ( aff_one ) }
    : i kind ?? . p kind { Ball → 0 Block → 1 Pill → 2 Mould → 0 }
    : ( @ v V3 f ) w3 \ V3 a f w → v { ( push3 v a ) ( vec_push [f32] v # f32 w ) }
    ( w3 . p size # f kind )
    ( w3 ( v3 . . back x x . . back y x . . back z x ) . . back t x )
    ( w3 ( v3 . . back x y . . back y y . . back z y ) . . back t y )
    ( w3 ( v3 . . back x z . . back y z . . back z z ) . . back t z )
    ( w3 . p vel . p push )
    ( w3 ( v3 . p smoke . p heat . p fuel ) . p rate )
    ( w3 ( v3 . p ragged ( f_max 1.0e-6 . p grain ) . p flicker ) 0.0 )
    ^ v
}

@ __puff_box Puff p → Box3 {
    : V3 half ?? . p kind { Ball → ( v3_all . . p size x ) Mould → ( v3_all . . p size x ) Block → . p size Pill → ( v3 . . p size x + . . p size x . . p size y . . p size x ) }
    ^ ( box3_moved @ Box3 { ( v3_neg half ) half } . p at )
}

// Only the cells about it are looked at.
@ __puff inout Smoke s Puff p i number f dt → b {
    ? . p on {} { ^ T }
    : GpuKit kit . s kit
    : Box3 b ( __puff_box p )
    : V3 lo ( v3_scale ( v3_sub . b lo . s from ) / 1.0 . s cell )
    : V3 hi ( v3_scale ( v3_sub . b hi . s from ) / 1.0 . s cell )
    : i i0 ( fl_whole - . lo x 2.0 0 . s nx 0 )
    : i j0 ( fl_whole - . lo y 2.0 0 . s ny 0 )
    : i k0 ( fl_whole - . lo z 2.0 0 . s nz 0 )
    : i i1 ( fl_whole + . hi x 3.0 0 . s nx 0 )
    : i j1 ( fl_whole + . hi y 3.0 0 . s ny 0 )
    : i k1 ( fl_whole + . hi z 3.0 0 . s nz 0 )
    ? | | <= i1 i0 <= j1 j0 <= k1 k0 { ^ T } {}
    : ( Vec f32 ) words ( __puff_words p )
    : GkBuf par ( fl_f32 kit ( vec_len [f32] words ) )
    ? ( fl_upload kit par words ) {} { ^ F }
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `par` par ) ( gk_call_dev c `q` . s q ) ( __io3 c . s u . s v . s w ) ( __grid c s ) ( __place c s )
    ( gk_call_i64 c `i0` i0 ) ( gk_call_i64 c `j0` j0 ) ( gk_call_i64 c `k0` k0 ) ( gk_call_i64 c `ni` - i1 i0 ) ( gk_call_i64 c `nj` - j1 j0 ) ( gk_call_i64 c `nk` - k1 k0 )
    ( gk_call_f64 c `dt` dt ) ( gk_call_f64 c `time` . s time ) ( gk_call_i64 c `seed` + . s seed * 31 number )
    ^ ( fl_go kit c `fl_puff` \ → String { ^ ( fl_join3 ( _grid_src ) ( _noise_src ) `
if (gid >= ni * nj * nk) { return; } int i = (int)(i0 + gid % ni); int j = (int)(j0 + (gid / ni) % nj); int k = (int)(k0 + gid / (ni * nj)); float hh = (float)h;
vec4 s = LDV4(par, 0); vec4 r0 = LDV4(par, 4); vec4 r1 = LDV4(par, 8); vec4 r2 = LDV4(par, 12); vec4 vl = LDV4(par, 16); vec4 to = LDV4(par, 20); vec4 rg = LDV4(par, 24); int kind = (int)s.w; vec3 org = vec3((float)ox, (float)oy, (float)oz);
FN(float, inside, vec3 a) {
    // 0 … 1: how much of the source is here, half way at its skin
    vec4 p1 = vec4(org + a * hh, 1.0f); vec3 q = vec3(dot(r0, p1), dot(r1, p1), dot(r2, p1)); float sc = 1.0f / sqrtf(r0.x * r0.x + r0.y * r0.y + r0.z * r0.z); float d;
    if (kind == 1) { vec3 e = vec3(fabsf(q.x) - s.x, fabsf(q.y) - s.y, fabsf(q.z) - s.z); d = length(fmaxf(e, vec3(0.0f))) + fminf(fmaxf(e.x, fmaxf(e.y, e.z)), 0.0f); }
    else if (kind == 2) { d = length(vec3(q.x, q.y - clamp(q.y, -s.y, s.y), q.z)) - s.x; } else { d = length(q) - s.x; }
    d = d * sc; float ti = (float)time * rg.z; float n = 0.5f + 0.9f * noise_sum(vec3(p1.x / rg.y + 13.1f, p1.y / rg.y - ti, p1.z / rg.y + 0.35f * ti), 3, (unsigned int)seed);
    float in_ = clamp(0.5f - d / (1.5f * hh), 0.0f, 1.0f); return in_ * clamp(1.0f - rg.x + rg.x * clamp(n * 1.6f - 0.3f, 0.0f, 1.5f), 0.0f, 1.5f);
}
float m = inside(vec3((float)i + 0.5f, (float)j + 0.5f, (float)k + 0.5f)); long long c = 4 * (long long)(k * sz + j * sy + i);
if (m > 0.0f) { float a = 1.0f - expf(-to.w * (float)dt * fminf(m, 1.0f)); vec4 o = LDV4(q, c); m = fmaxf(m, 0.35f);
    ST(q, c, o.x + fmaxf(to.x * m - o.x, 0.0f) * a); ST(q, c + 1, o.y + fmaxf(to.y * m - o.y, 0.0f) * a); ST(q, c + 2, o.z + fmaxf(to.z * m - o.z, 0.0f) * a); }
if (vl.w > 0.0f) { int f = k * fz + j * fy + i; float b = vl.w * (float)dt;
    float a = inside(vec3((float)i, (float)j + 0.5f, (float)k + 0.5f)); if (a > 0.0f) { ST(u, f, mix(LD(u, f), vl.x, 1.0f - expf(-b * a))); }
    a = inside(vec3((float)i + 0.5f, (float)j, (float)k + 0.5f)); if (a > 0.0f) { ST(v, f, mix(LD(v, f), vl.y, 1.0f - expf(-b * a))); }
    a = inside(vec3((float)i + 0.5f, (float)j + 0.5f, (float)k)); if (a > 0.0f) { ST(w, f, mix(LD(w, f), vl.z, 1.0f - expf(-b * a))); } }
` ) } * * - i1 i0 - j1 j0 - k1 k0 )
}

// Fuel becomes heat and soot where it is hot, and swells; heat goes into the air and
// away as light, by its fourth power.
@ __burn inout Smoke s f dt → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev c `q` . s q ) ( gk_call_dev c `ex` . s ex ) ( gk_call_i64 c `n` ( __cells s ) ) ( gk_call_f64 c `dt` dt )
    ( gk_call_f64 c `burn` . s burn ) ( gk_call_f64 c `ignite` . s ignite ) ( gk_call_f64 c `fuel_heat` . s fuel_heat ) ( gk_call_f64 c `soot` . s soot ) ( gk_call_f64 c `swell` . s swell )
    ( gk_call_f64 c `fade` ( float_exp * - 0.0 . s fade dt ) ) ( gk_call_f64 c `cool` ( float_exp * - 0.0 . s cool dt ) ) ( gk_call_f64 c `glowing` . s glowing )
    ^ ( fl_go . s kit c `fl_burn` \ → String { ^ ( fl_text `
if (gid >= n) { return; } vec4 a = LDV4(q, 4 * gid); float d = (float)dt; float df = 0.0f;
if (a.z > 0.0f && a.y > (float)ignite) { df = a.z * (1.0f - expf(-(float)burn * d)); if (a.z < 1e-4f) { df = a.z; } a.z = a.z - df; a.y = a.y + df * (float)fuel_heat; a.x = a.x + df * (float)soot; }
a.y = a.y * (float)cool; a.x = a.x * (float)fade; a.w = a.w * expf(-6.0f * d) + df;
float y = a.y * 0.00066666667f; if (y > 0.01f && glowing > 0.0) { float i3 = 1.0f / (y * y * y) + 3.0f * (float)glowing * d; a.y = 1500.0f / powf(i3, 0.33333333f); }
if (a.x < 1e-5f) { a.x = 0.0f; } if (a.y < 1e-3f) { a.y = 0.0f; }
ST(q, 4 * gid, a.x); ST(q, 4 * gid + 1, a.y); ST(q, 4 * gid + 2, a.z); ST(q, 4 * gid + 3, a.w); ST(ex, gid, df * (float)swell / d);
` ) } ( __cells s ) )
}

// ── forces ──

@ __forces inout Smoke s f dt → b {
    : GpuKit kit . s kit
    : i n ( __cells s )
    : ~ GkCall c ( gk_call_new )
    ( __in3 c . s u . s v . s w ) ( gk_call_dev c `o` . s q2 ) ( __grid c s )
    ? ( fl_go kit c `fl_whirl` \ → String { ^ ( fl_join3 ( _grid_src ) CELL_OF `
FN(vec3, mid, int a, int b, int d) { a = a < 0 ? 0 : (a >= nx ? nx - 1 : a); b = b < 0 ? 0 : (b >= ny ? ny - 1 : b); d = d < 0 ? 0 : (d >= nz ? nz - 1 : d); int f = d * fz + b * fy + a; return vec3(LD(u, f) + LD(u, f + 1), LD(v, f) + LD(v, f + fy), LD(w, f) + LD(w, f + fz)) * 0.5f; }
vec3 dx = mid(i + 1, j, k) - mid(i - 1, j, k); vec3 dy = mid(i, j + 1, k) - mid(i, j - 1, k); vec3 dz = mid(i, j, k + 1) - mid(i, j, k - 1);
vec3 r = vec3(dy.z - dz.y, dz.x - dx.z, dx.y - dy.x) * 0.5f; ST(o, 4 * gid, r.x); ST(o, 4 * gid + 1, r.y); ST(o, 4 * gid + 2, r.z); ST(o, 4 * gid + 3, length(r));
` ) } n ) {} { ^ F }
    : ~ GkCall d ( gk_call_new )
    ( gk_call_dev_in d `r` . s q2 ) ( gk_call_dev_in d `q` . s q ) ( gk_call_dev d `o` . s q1 ) ( __grid d s ) ( __place d s )
    ( gk_call_f64 d `curl` . s curl ) ( gk_call_f64 d `up` * 9.81 . s lift ) ( gk_call_f64 d `air` . s air ) ( gk_call_f64 d `weight` . s weight )
    ( gk_call_f64 d `stir` . s stir ) ( gk_call_f64 d `stir_size` . s stir_size ) ( gk_call_f64 d `time` . s time ) ( gk_call_i64 d `seed` . s seed )
    ? ( fl_go kit d `fl_force` \ → String { ^ ( fl_join3 ( _grid_src ) ( _noise_src ) ( string_data ( fl_join CELL_OF `
FN(float, a_at, int a, int b, int d) { return a >= 0 && b >= 0 && d >= 0 && a < nx && b < ny && d < nz ? LD(r, 4 * (long long)(d * sz + b * sy + a) + 3) : 0.0f; }
vec4 o4 = LDV4(r, 4 * gid); vec4 a4 = LDV4(q, 4 * gid); vec3 f = vec3(0.0f, (float)up * a4.y / ((float)air + a4.y) - a4.x * (float)weight, 0.0f);
if (curl > 0.0 && o4.w > 0.0f) { vec3 e = vec3(a_at(i + 1, j, k) - a_at(i - 1, j, k), a_at(i, j + 1, k) - a_at(i, j - 1, k), a_at(i, j, k + 1) - a_at(i, j, k - 1)) * 0.5f; float l = length(e); if (l > 1e-6f) { f += cross(e / l, vec3(o4.x, o4.y, o4.z)) * ((float)curl * fminf(1.0f, l / (0.02f * o4.w + 1e-9f))); } }
if (stir > 0.0) { float on = clamp(a4.x * 4.0f + a4.y * 0.01f, 0.0f, 1.0f); if (on > 0.0f) { vec3 p = (vec3((float)ox, (float)oy, (float)oz) + g * (float)h) / (float)stir_size; p.y = p.y - (float)time * 2.0f; f += curl_noise(p, (unsigned int)seed + 7u + (unsigned int)(int)(time * 3.0)) * ((float)stir * on); } }
ST(o, 4 * gid, f.x); ST(o, 4 * gid + 1, f.y); ST(o, 4 * gid + 2, f.z);
` ) ) ) } n ) {} { ^ F }
    : ~ GkCall g ( gk_call_new )
    ( gk_call_dev_in g `a` . s q1 ) ( __io3 g . s u . s v . s w ) ( __grid g s ) ( gk_call_f64 g `dt` dt )
    ^ ( fl_go kit g `fl_push` \ → String { ^ ( fl_join3 ( _grid_src ) CELL_OF `
int f = k * fz + j * fy + i; long long b = 4 * (long long)c; float d = 0.5f * (float)dt;
if (i > 0) { ST(u, f, LD(u, f) + d * (LD(a, b) + LD(a, b - 4))); }
if (j > 0) { ST(v, f, LD(v, f) + d * (LD(a, b + 1) + LD(a, b - 4 * sy + 1))); }
if (k > 0) { ST(w, f, LD(w, f) + d * (LD(a, b + 2) + LD(a, b - 4 * (long long)sz + 2))); }
` ) } n )
}

// ── walls and pressure ──

// A side the wind blows in through gives the air its speed: no pressure acts there.
@ __inlets Smoke s → i {
    : V3 a . s wind
    : Sides o . s sides
    ^ + + + + + ? & . o x0 > . a x 0.0 1 0 ? & . o x1 < . a x 0.0 2 0 ? & . o y0 > . a y 0.0 4 0 ? & . o y1 < . a y 0.0 8 0 ? & . o z0 > . a z 0.0 16 0 ? & . o z1 < . a z 0.0 32 0
}

// How open each face is, and each cell's diag.
@ __walls inout Smoke s → b {
    : i sides + ( __bits . s sides ) * 64 ( __inlets s )
    ? & ! . s fresh == sides . s was_sides { ^ T } {}
    = . s fresh F
    = . s was_sides sides
    : GpuKit kit . s kit
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev c `wo` ( pressure_words . s pr ) ) ( __grid c s ) ( __place c s ) ( solid_bind c . s map ) ( gk_call_i64 c `any` ? . . s map any 1 0 )
    ? ( fl_go kit c `fl_walls` \ → String { ^ ( fl_join3 ( _grid_src ) ( _solid_src ) ( string_data ( fl_join CELL_OF ( _walls_src ) ) ) ) } ( __cells s ) ) {} { ^ F }
    // what an open side adds: the pressure outside is 0, a cell away
    : ~ GkCall d ( gk_call_new )
    ( gk_call_dev_in d `wo` ( pressure_words . s pr ) ) ( gk_call_dev d `di` ( pressure_diag . s pr ) ) ( __grid d s ) ( __place d s ) ( solid_bind d . s map ) ( gk_call_i64 d `any` ? . . s map any 1 0 )
    ( gk_call_i64 d `open` - ( __bits . s sides ) ( __inlets s ) )
    ? ( fl_go kit d `fl_walls_diag` \ → String { ^ ( fl_join3 ( _grid_src ) ( _solid_src ) ( string_data ( fl_join CELL_OF `
unsigned int a = AS_UINT(LD(wo, c)); unsigned int s = (a & 255u) + ((a >> 8) & 255u) + ((a >> 16) & 255u);
if (i < nx - 1) { s += AS_UINT(LD(wo, c + 1)) & 255u; } if (j < ny - 1) { s += (AS_UINT(LD(wo, c + sy)) >> 8) & 255u; } if (k < nz - 1) { s += (AS_UINT(LD(wo, c + sz)) >> 16) & 255u; }
float e = 0.0f; if ((i == 0 && (open & 1) != 0)) { e += 1.0f; } if (i == nx - 1 && (open & 2) != 0) { e += 1.0f; } if (j == 0 && (open & 4) != 0) { e += 1.0f; } if (j == ny - 1 && (open & 8) != 0) { e += 1.0f; } if (k == 0 && (open & 16) != 0) { e += 1.0f; } if (k == nz - 1 && (open & 32) != 0) { e += 1.0f; }
if (e > 0.0f && any > 0) { if (solid_d(vec3((float)ox, (float)oy, (float)oz) + g * (float)h) < 0.0f) { e = 0.0f; } }
ST(di, gid, (float)s * 0.003921569f + e);
` ) ) ) } ( __cells s ) ) {} { ^ F }
    ? . . s map any { ? ( __pockets s ) {} { ^ F } } {}
    ^ ( pressure_grids . s pr )
}

// Air that solids shut in has no way to swell or to give way: such cells count as
// solid. What can be reached from the box's sides is marked row by row, along each
// axis there and back, a few times over.
@ __pockets inout Smoke s → b {
    : GpuKit kit . s kit
    : GkBuf mark . s ex
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `di` ( pressure_diag . s pr ) ) ( gk_call_dev c `m` mark ) ( __grid c s )
    ? ( fl_go kit c `fl_pocket_begin` \ → String { ^ ( fl_join3 ( _grid_src ) CELL_OF `
bool rim = i == 0 || j == 0 || k == 0 || i == nx - 1 || j == ny - 1 || k == nz - 1; ST(m, gid, rim && LD(di, c) > 0.0f ? 1.0f : 0.0f);
` ) } ( __cells s ) ) {} { ^ F }
    : ~ b ok T
    : ~ i r 0
    ~ < r 9 {
        : i axis % r 3
        : i len ?? axis { 0 → . s nx 1 → . s ny _ → . s nz }
        : ~ GkCall d ( gk_call_new )
        ( gk_call_dev_in d `wo` ( pressure_words . s pr ) ) ( gk_call_dev d `m` mark ) ( __grid d s ) ( gk_call_i64 d `axis` axis )
        = ok & ok ( fl_go kit d `fl_pocket_row` \ → String { ^ ( fl_join ( _grid_src ) `
int n = axis == 0 ? nx : (axis == 1 ? ny : nz); int A = axis == 0 ? ny : nx; int B = axis == 2 ? ny : nz; if (gid >= (long long)A * B) { return; } int a = (int)(gid % A); int b = (int)(gid / A);
int from = axis == 0 ? (b * ny + a) * nx : (axis == 1 ? b * sz + a : b * sy + a); int step = axis == 0 ? 1 : (axis == 1 ? sy : sz); int sh = 8 * (int)axis; bool on = false;
for (int q = 0; q < n; q++) { int c = from + q * step; bool open = ((AS_UINT(LD(wo, c)) >> sh) & 255u) != 0u; on = (on && open) || LD(m, c) > 0.0f; if (on) { ST(m, c, 1.0f); } }
on = false; bool way = false;
for (int q = n - 1; q >= 0; q--) { int c = from + q * step; on = (on && way) || LD(m, c) > 0.0f; if (on) { ST(m, c, 1.0f); } way = ((AS_UINT(LD(wo, c)) >> sh) & 255u) != 0u; }
` ) } / * * . s nx . s ny . s nz len )
        = r + r 1
    }
    : ~ GkCall e ( gk_call_new )
    ( gk_call_dev_in e `m` mark ) ( gk_call_dev e `di` ( pressure_diag . s pr ) ) ( gk_call_dev e `wo` ( pressure_words . s pr ) ) ( gk_call_i64 e `n` ( __cells s ) )
    ^ & ok ( fl_go kit e `fl_pocket_shut` \ → String { ^ ( fl_text `if (gid < n && LD(m, gid) <= 0.0f) { ST(di, gid, 0.0f); ST(wo, gid, 0.0f); }` ) } ( __cells s ) )
}

@ __divergence inout Smoke s → b {
    : GpuKit kit . s kit
    : ~ GkCall d ( gk_call_new )
    ( __in3 d . s u . s v . s w ) ( gk_call_dev_in d `wo` ( pressure_words . s pr ) ) ( gk_call_dev_in d `di` ( pressure_diag . s pr ) ) ( gk_call_dev_in d `ex` . s ex ) ( gk_call_dev d `b` ( pressure_rhs . s pr ) )
    ( __grid d s ) ( __place d s ) ( solid_bind d . s map ) ( gk_call_i64 d `moving` ? . . s map moving 1 0 ) ( gk_call_i64 d `any` ? . . s map any 1 0 )
    ^ ( fl_go kit d `fl_div` \ → String { ^ ( fl_join3 ( _grid_src ) ( _solid_src ) ( string_data ( fl_join CELL_OF ( _div_src ) ) ) ) } ( __cells s ) )
}

@ __project inout Smoke s → b {
    : GpuKit kit . s kit
    : i inlets ( __inlets s )
    : i open - ( __bits . s sides ) inlets
    // the sides: still walls, and the wind
    : ~ GkCall c ( gk_call_new )
    ( __io3 c . s u . s v . s w ) ( __grid c s ) ( __place c s ) ( gk_call_i64 c `open` open ) ( gk_call_i64 c `inlets` inlets )
    ( gk_call_f64 c `wx` . . s wind x ) ( gk_call_f64 c `wy` . . s wind y ) ( gk_call_f64 c `wz` . . s wind z ) ( gk_call_f64 c `gust` . s gust ) ( gk_call_f64 c `time` . s time ) ( gk_call_i64 c `seed` . s seed )
    ? ( fl_go kit c `fl_sides` \ → String { ^ ( fl_join3 ( _grid_src ) ( _noise_src ) ( string_data ( fl_join FACE_OF `
if (i > 0 && j > 0 && k > 0 && i < nx && j < ny && k < nz) { return; }
FN(float, blow, float a, int bit) { if ((inlets & bit) == 0) { return 0.0f; } vec3 p = (vec3((float)ox, (float)oy, (float)oz) + g * (float)h) * 0.7f; float t = (float)time; return a * fmaxf(0.0f, 1.0f + (float)gust * (1.3f * noise(vec3(t * 0.7f, 3.3f, 1.7f), (unsigned int)seed + 5u) + 0.9f * noise(p + vec3(0.0f, 0.0f, t * 0.8f), (unsigned int)seed + 6u))); }
if (iu && i == 0 && (open & 1) == 0) { ST(u, c, blow((float)wx, 1)); } if (iu && i == nx && (open & 2) == 0) { ST(u, c, blow((float)wx, 2)); }
if (iv && j == 0 && (open & 4) == 0) { ST(v, c, blow((float)wy, 4)); } if (iv && j == ny && (open & 8) == 0) { ST(v, c, blow((float)wy, 8)); }
if (iw && k == 0 && (open & 16) == 0) { ST(w, c, blow((float)wz, 16)); } if (iw && k == nz && (open & 32) == 0) { ST(w, c, blow((float)wz, 32)); }
` ) ) ) } ( __faces s ) ) {} { ^ F }
    ? ( __divergence s ) {} { ^ F }
    ? ( pressure_solve . s pr . s p == open 0 ) {} { ^ F }
    ^ ( __unpress s open )
}

@ __unpress inout Smoke s i open → b {
    : GpuKit kit . s kit
    : ~ GkCall g ( gk_call_new )
    ( __io3 g . s u . s v . s w ) ( gk_call_dev_in g `wo` ( pressure_words . s pr ) ) ( gk_call_dev_in g `p` . s p ) ( __grid g s ) ( gk_call_i64 g `open` open )
    ? ( fl_go kit g `fl_unpress` \ → String { ^ ( fl_join3 ( _grid_src ) CELL_OF `
int f = k * fz + j * fy + i; unsigned int a = AS_UINT(LD(wo, c)); float p0 = LD(p, c);
if (i > 0) { if ((a & 255u) != 0u) { ST(u, f, LD(u, f) - p0 + LD(p, c - 1)); } } else if ((open & 1) != 0) { ST(u, f, LD(u, f) - p0); }
if (j > 0) { if (((a >> 8) & 255u) != 0u) { ST(v, f, LD(v, f) - p0 + LD(p, c - sy)); } } else if ((open & 4) != 0) { ST(v, f, LD(v, f) - p0); }
if (k > 0) { if (((a >> 16) & 255u) != 0u) { ST(w, f, LD(w, f) - p0 + LD(p, c - sz)); } } else if ((open & 16) != 0) { ST(w, f, LD(w, f) - p0); }
if (i == nx - 1 && (open & 2) != 0) { ST(u, f + 1, LD(u, f + 1) + p0); } if (j == ny - 1 && (open & 8) != 0) { ST(v, f + fy, LD(v, f + fy) + p0); } if (k == nz - 1 && (open & 32) != 0) { ST(w, f + fz, LD(w, f + fz) + p0); }
` ) } ( __cells s ) ) {} { ^ F }
    ? . . s map any {} { ^ T }
    // into the solids a cell deep: what flows along them goes on, so that they do not
    // hold it back, and smoke does not thin out beside them
    : ~ GkCall d ( gk_call_new )
    ( __io3 d . s u . s v . s w ) ( gk_call_dev_in d `wo` ( pressure_words . s pr ) ) ( gk_call_dev_in d `di` ( pressure_diag . s pr ) ) ( gk_call_dev d `q` . s q ) ( __grid d s ) ( __place d s ) ( solid_bind d . s map )
    ^ ( fl_go kit d `fl_inside` \ → String { ^ ( fl_join3 ( _grid_src ) ( _solid_src ) ( string_data ( fl_join CELL_OF `
int f = k * fz + j * fy + i; unsigned int a = AS_UINT(LD(wo, c)); vec3 org = vec3((float)ox, (float)oy, (float)oz);
FN(bool, free_, int x, int y, int z, int sh) { return x >= 0 && y >= 0 && z >= 0 && x < nx && y < ny && z < nz && ((AS_UINT(LD(wo, z * sz + y * sy + x)) >> sh) & 255u) != 0u; }
if (i > 0 && (a & 255u) == 0u) { float s = 0.0f; float n = 0.0f;
    if (free_(i - 1, j, k, 0)) { s += LD(u, f - 1); n += 1.0f; } if (free_(i + 1, j, k, 0)) { s += LD(u, f + 1); n += 1.0f; } if (free_(i, j - 1, k, 0)) { s += LD(u, f - fy); n += 1.0f; } if (free_(i, j + 1, k, 0)) { s += LD(u, f + fy); n += 1.0f; } if (free_(i, j, k - 1, 0)) { s += LD(u, f - fz); n += 1.0f; } if (free_(i, j, k + 1, 0)) { s += LD(u, f + fz); n += 1.0f; }
    if (n > 0.0f) { ST(u, f, s / n); } else { vec3 p = org + vec3((float)i, (float)j + 0.5f, (float)k + 0.5f) * (float)h; solid_d(p); ST(u, f, solid_v(p).x); } }
if (j > 0 && ((a >> 8) & 255u) == 0u) { float s = 0.0f; float n = 0.0f;
    if (free_(i - 1, j, k, 8)) { s += LD(v, f - 1); n += 1.0f; } if (free_(i + 1, j, k, 8)) { s += LD(v, f + 1); n += 1.0f; } if (free_(i, j - 1, k, 8)) { s += LD(v, f - fy); n += 1.0f; } if (free_(i, j + 1, k, 8)) { s += LD(v, f + fy); n += 1.0f; } if (free_(i, j, k - 1, 8)) { s += LD(v, f - fz); n += 1.0f; } if (free_(i, j, k + 1, 8)) { s += LD(v, f + fz); n += 1.0f; }
    if (n > 0.0f) { ST(v, f, s / n); } else { vec3 p = org + vec3((float)i + 0.5f, (float)j, (float)k + 0.5f) * (float)h; solid_d(p); ST(v, f, solid_v(p).y); } }
if (k > 0 && ((a >> 16) & 255u) == 0u) { float s = 0.0f; float n = 0.0f;
    if (free_(i - 1, j, k, 16)) { s += LD(w, f - 1); n += 1.0f; } if (free_(i + 1, j, k, 16)) { s += LD(w, f + 1); n += 1.0f; } if (free_(i, j - 1, k, 16)) { s += LD(w, f - fy); n += 1.0f; } if (free_(i, j + 1, k, 16)) { s += LD(w, f + fy); n += 1.0f; } if (free_(i, j, k - 1, 16)) { s += LD(w, f - fz); n += 1.0f; } if (free_(i, j, k + 1, 16)) { s += LD(w, f + fz); n += 1.0f; }
    if (n > 0.0f) { ST(w, f, s / n); } else { vec3 p = org + vec3((float)i + 0.5f, (float)j + 0.5f, (float)k) * (float)h; solid_d(p); ST(w, f, solid_v(p).z); } }
vec4 s = vec4(0.0f); float n = 0.0f;
FN(void, take, int x, int y, int z) { if (x < 0 || y < 0 || z < 0 || x >= nx || y >= ny || z >= nz) { return; } int o = z * sz + y * sy + x; if (LD(di, o) > 0.0f) { s += LDV4(q, 4 * (long long)o); n += 1.0f; } }
if (LD(di, c) <= 0.0f) {
    take(i - 1, j, k); take(i + 1, j, k); take(i, j - 1, k); take(i, j + 1, k); take(i, j, k - 1); take(i, j, k + 1); if (n > 0.0f) { s = s / n; } long long o = 4 * gid; ST(q, o, s.x); ST(q, o + 1, s.y); ST(q, o + 2, s.z); ST(q, o + 3, s.w); }
` ) ) ) } ( __cells s ) )
}

// ── time ──

// The greatest speed along an axis, m/s.
@ smoke_speed Smoke s → f {
    : i m ( __faces s )
    ? & & ( fl_most . s kit . s red . s u m 0 ) ( fl_most . s kit . s red . s v m 1 ) ( fl_most . s kit . s red . s w m 2 ) {} { ^ 0.0 }
    : ( Vec f ) r ( fl_results . s kit . s red )
    ^ ( f_max ( vec_at [f] r 0 ) ( f_max ( vec_at [f] r 1 ) ( vec_at [f] r 2 ) ) )
}

// One step of `dt` seconds, whatever the speeds.
@ smoke_once inout Smoke s f dt → b {
    ? & ( smoke_ok s ) ( fl_finite dt ) {} { ^ F }
    ? == . s steps 0 { ? ( __zero s ) {} { ^ F } } {}
    ? ( __walls s ) {} { ^ F }
    : f t / dt . s cell
    ? & ( __carry_faces s t ) ( __carry_cells s t ) {} { ^ F }
    : ~ i k 0
    ~ < k ( vec_len [Puff] . s puffs ) {
        : Puff p ( mem_dup ( vec_at [Puff] . s puffs k ) )
        ? ( __puff s p k dt ) {} { ^ F }
        = k + k 1
    }
    = . . s pr enough * 1.0e-2 . s cell
    ? & & ( __burn s dt ) ( __forces s dt ) ( __project s ) {} { ^ F }
    = . s time + . s time dt
    = . s steps + . s steps 1
    ^ T
}

// `dt` seconds further, in as many even steps as `cfl` and `max_step` ask for.
@ smoke_step inout Smoke s f dt → b {
    ? & ( smoke_ok s ) ( fl_finite dt ) {} { ^ F }
    ( gk_async . s kit T )
    : ~ f left dt
    : ~ b ok T
    ~ & ok > left * 1.0e-9 dt {
        : f sp ( f_max ( smoke_speed s ) ( f_max ( float_abs . . s wind x ) ( float_abs . . s wind z ) ) )
        // (hot air at rest is about to move)
        : f most ( f_min . s max_step / * . s cfl . s cell ( f_max sp 1.0e-6 ) )
        : f h ( fl_part left most )
        = ok & > h 0.0 ( smoke_once s h )
        = left - left h
    }
    ( gk_async . s kit F )
    ^ & ok ( gk_sync . s kit )
}

// ── how much there is ──

// Σ over the box: smoke, heat and fuel times m³, and ½v² times m³.
: SmokeTotals { f smoke f heat f fuel f kinetic }

@ smoke_totals Smoke s → SmokeTotals {
    : GpuKit kit . s kit
    : i n ( __cells s )
    : i m ( __faces s )
    : f v * . s cell * . s cell . s cell
    ? | == . s steps 0 ! & & & & & ( fl_sum kit . s red . s q n 4 0 0 ) ( fl_sum kit . s red . s q n 4 1 1 ) ( fl_sum kit . s red . s q n 4 2 2 ) ( fl_dot kit . s red . s u . s u m 3 ) ( fl_dot kit . s red . s v . s v m 4 ) ( fl_dot kit . s red . s w . s w m 5 ) { ^ @ SmokeTotals { 0.0 0.0 0.0 0.0 } } {}
    : ( Vec f ) r ( fl_results kit . s red )
    ^ @ SmokeTotals { * v ( vec_at [f] r 0 ) * v ( vec_at [f] r 1 ) * v ( vec_at [f] r 2 ) * * 0.5 v + + ( vec_at [f] r 3 ) ( vec_at [f] r 4 ) ( vec_at [f] r 5 ) }
}

// The greatest divergence of the velocities as they are, less what burning adds: 1/s.
@ smoke_divergence inout Smoke s → f {
    ? & ( __divergence s ) ( fl_most . s kit . s red ( pressure_rhs . s pr ) ( __cells s ) 0 ) {} { ^ -1.0 }
    ^ / ( vec_at [f] ( fl_results . s kit . s red ) 0 ) . s cell
}

// ── a box that goes along ──

// The cells smoke, heat or fuel is in, and the sources: least and greatest of each axis.
@ __filled inout Smoke s inout ( Vec i ) lo inout ( Vec i ) hi → b {
    : GpuKit kit . s kit
    : i n ( __cells s )
    : ( Vec i ) dim ( vec_new [i] )
    ( vec_push [i] dim . s nx ) ( vec_push [i] dim . s ny ) ( vec_push [i] dim . s nz )
    : ~ i k 0
    ~ < k 6 {
        : ~ GkCall c ( gk_call_new )
        ( gk_call_dev_in c `q` . s q ) ( gk_call_dev c `o` . s ex ) ( __grid c s ) ( gk_call_i64 c `axis` / k 2 ) ( gk_call_i64 c `up` % k 2 )
        ? & ( fl_go kit c `fl_filled` \ → String { ^ ( fl_join3 ( _grid_src ) CELL_OF `
vec4 a = LDV4(q, 4 * gid); int p = axis == 0 ? i : (axis == 1 ? j : k); int m = axis == 0 ? nx : (axis == 1 ? ny : nz); bool on = a.x > 0.003f || a.y > 3.0f || a.z > 0.003f; ST(o, gid, on ? (float)(up > 0 ? p + 1 : m - p) : 0.0f);
` ) } n ) ( fl_most kit . s red . s ex n k ) {} { ^ F }
        = k + k 1
    }
    : ( Vec f ) r ( fl_results kit . s red )
    : V3 inv ( v3_all / 1.0 . s cell )
    = k 0
    ~ < k 3 {
        : i a # i ( vec_at [f] r * 2 k )
        : i b0 # i ( vec_at [f] r + * 2 k 1 )
        : i m ( vec_at [i] dim k )
        ( vec_push [i] lo ? == b0 0 m - m a ) ( vec_push [i] hi b0 )
        = k + k 1
    }
    ~ p . s puffs {
        ? . p on {
            : Box3 b ( __puff_box p )
            : V3 a ( v3_mul ( v3_sub . b lo . s from ) inv )
            : V3 e ( v3_mul ( v3_sub . b hi . s from ) inv )
            ( __wider lo hi 0 . a x . e x ) ( __wider lo hi 1 . a y . e y ) ( __wider lo hi 2 . a z . e z )
        } {}
    }
    ^ T
}

@ __wider inout ( Vec i ) lo inout ( Vec i ) hi i k f a f b → v {
    : i x ( fl_whole ( float_floor a ) -1000000000 1000000000 ( vec_at [i] lo k ) )
    : i y ( fl_whole ( float_ceil b ) -1000000000 1000000000 ( vec_at [i] hi k ) )
    ? < x ( vec_at [i] lo k ) { ( vec_put [i] lo k x ) } {}
    ? > y ( vec_at [i] hi k ) { ( vec_put [i] hi k y ) } {}
}

// Where one axis goes: from `lo`, `len` cells; a closed side stays.
: Span { i lo i len }

@ __span i lo i hi i len i margin b stay0 b stay1 i top0 i top1 → Span {
    : ~ i a - lo margin
    : ~ i b + hi margin
    ? | stay0 < a top0 { = a ? stay0 0 top0 } {}
    ? | stay1 > b top1 { = b ? stay1 len top1 } {}
    : i need - b a
    // it grows as soon as it must, and shrinks when that saves much
    ? & & <= 0 a <= b len > * 4 need * 3 len { ^ @ Span { 0 len } } {}
    : ~ i m * 16 / + ( most_i need 16 ) 15 16
    ? stay0 { ^ @ Span { 0 m } } {}
    ? stay1 { ^ @ Span { - len m m } } {}
    ^ @ Span { - a / - m need 2 m }
}

// The cell a wall of the room is at; `none` where the room has no end.
@ __wall f x i none → i { ^ ( fl_whole ( float_round x ) -1000000000 1000000000 none ) }

// Lets the box go after the smoke: at least `margin` metres of air about it through the
// open sides, and never beyond `room`. A plume then costs what it fills. Closed sides stay
// where they are. T with nothing done where the box fits.
@ smoke_fit inout Smoke s f margin Box3 room → b {
    ? == . s steps 0 { ^ T } {}
    : ~ ( Vec i ) lo ( vec_new [i] )
    : ~ ( Vec i ) hi ( vec_new [i] )
    ? ( __filled s lo hi ) {} { ^ F }
    ? >= ( vec_at [i] lo 0 ) ( vec_at [i] hi 0 ) { ^ T } {}
    : i m ( fl_whole ( float_ceil / margin . s cell ) 0 1000000000 0 )
    : V3 r0 ( v3_scale ( v3_sub . room lo . s from ) / 1.0 . s cell )
    : V3 r1 ( v3_scale ( v3_sub . room hi . s from ) / 1.0 . s cell )
    : Sides o . s sides
    : Span x ( __span ( vec_at [i] lo 0 ) ( vec_at [i] hi 0 ) . s nx m ! . o x0 ! . o x1 ( __wall . r0 x -1000000000 ) ( __wall . r1 x 1000000000 ) )
    : Span y ( __span ( vec_at [i] lo 1 ) ( vec_at [i] hi 1 ) . s ny m ! . o y0 ! . o y1 ( __wall . r0 y -1000000000 ) ( __wall . r1 y 1000000000 ) )
    : Span z ( __span ( vec_at [i] lo 2 ) ( vec_at [i] hi 2 ) . s nz m ! . o z0 ! . o z1 ( __wall . r0 z -1000000000 ) ( __wall . r1 z 1000000000 ) )
    ? & & & & & == . x lo 0 == . y lo 0 == . z lo 0 == . x len . s nx == . y len . s ny == . z len . s nz { ^ T } {}
    ? ( fl_fits . x len . y len . z len ) {} { ^ F }
    ^ ( __move_box s x y z )
}

@ __move_box inout Smoke s Span x Span y Span z → b {
    : GpuKit kit . s kit
    : i nx . x len
    : i ny . y len
    : i nz . z len
    : i n * * nx ny nz
    : i m ( faces_n nx ny nz )
    : GkBuf u ( fl_f32 kit m )
    : GkBuf v ( fl_f32 kit m )
    : GkBuf w ( fl_f32 kit m )
    : GkBuf q ( fl_f32 kit * 4 n )
    : GkBuf p ( fl_f32 kit n )
    ? & & & & ( gk_buf_ok u ) ( gk_buf_ok v ) ( gk_buf_ok w ) ( gk_buf_ok q ) ( gk_buf_ok p ) {} { ^ F }
    : ~ GkCall c ( gk_call_new )
    ( __io3 c u v w ) ( gk_call_dev_in c `u0` . s u ) ( gk_call_dev_in c `v0` . s v ) ( gk_call_dev_in c `w0` . s w ) ( _bind_grid c nx ny nz )
    ( gk_call_i64 c `mx` . s nx ) ( gk_call_i64 c `my` . s ny ) ( gk_call_i64 c `mz` . s nz ) ( gk_call_i64 c `x0` . x lo ) ( gk_call_i64 c `y0` . y lo ) ( gk_call_i64 c `z0` . z lo )
    ( gk_call_f64 c `wx` . . s wind x ) ( gk_call_f64 c `wy` . . s wind y ) ( gk_call_f64 c `wz` . . s wind z )
    ? ( fl_go kit c `fl_box_faces` \ → String { ^ ( fl_join3 ( _grid_src ) FACE_OF `
long long a = i + x0; long long b = j + y0; long long d = k + z0; long long o = (d * (my + 1) + b) * (mx + 1) + a; bool in_ = a >= 0 && b >= 0 && d >= 0;
ST(u, c, in_ && a <= mx && b < my && d < mz ? LD(u0, o) : (float)wx); ST(v, c, in_ && a < mx && b <= my && d < mz ? LD(v0, o) : (float)wy); ST(w, c, in_ && a < mx && b < my && d <= mz ? LD(w0, o) : (float)wz);
` ) } m ) {} { ^ F }
    : ~ GkCall d ( gk_call_new )
    ( gk_call_dev d `q` q ) ( gk_call_dev d `p` p ) ( gk_call_dev_in d `q0` . s q ) ( gk_call_dev_in d `p0` . s p ) ( _bind_grid d nx ny nz )
    ( gk_call_i64 d `mx` . s nx ) ( gk_call_i64 d `my` . s ny ) ( gk_call_i64 d `mz` . s nz ) ( gk_call_i64 d `x0` . x lo ) ( gk_call_i64 d `y0` . y lo ) ( gk_call_i64 d `z0` . z lo )
    ? ( fl_go kit d `fl_box_cells` \ → String { ^ ( fl_join3 ( _grid_src ) CELL_OF `
long long a = i + x0; long long b = j + y0; long long d = k + z0; long long o = (d * my + b) * mx + a; bool in_ = a >= 0 && b >= 0 && d >= 0 && a < mx && b < my && d < mz; vec4 t = in_ ? LDV4(q0, 4 * o) : vec4(0.0f);
ST(q, 4 * gid, t.x); ST(q, 4 * gid + 1, t.y); ST(q, 4 * gid + 2, t.z); ST(q, 4 * gid + 3, t.w); ST(p, gid, in_ ? LD(p0, o) : 0.0f);
` ) } n ) {} { ^ F }
    = . s from ( v3_mad . s from ( v3 # f . x lo # f . y lo # f . z lo ) . s cell )
    ( __room s nx ny nz )
    = . s u u
    = . s v v
    = . s w w
    = . s q q
    = . s p p
    ^ ( smoke_ok s )
}

// Everything the box's size decides, but what it holds.
@ __room inout Smoke s i nx i ny i nz → v {
    : GpuKit kit ( GpuKit_share . s kit )
    : i n * * nx ny nz
    : i m ( faces_n nx ny nz )
    = . s nx nx
    = . s ny ny
    = . s nz nz
    = . s u1 ( fl_f32 kit m )
    = . s v1 ( fl_f32 kit m )
    = . s w1 ( fl_f32 kit m )
    = . s q1 ( fl_f32 kit * 4 n )
    = . s q2 ( fl_f32 kit * 4 n )
    = . s ex ( fl_f32 kit n )
    = . s pr ( pressure_new kit nx ny nz )
    = . s red ( reduce_new kit m 8 )
    = . s fresh T
}

// An empty box of that many cells in place of the one there is.
@ smoke_room inout Smoke s i nx i ny i nz → b {
    ? ( fl_fits nx ny nz ) {} { ^ F }
    : i n * * nx ny nz
    : i m ( faces_n nx ny nz )
    ( __room s nx ny nz )
    = . s u ( fl_f32 . s kit m )
    = . s v ( fl_f32 . s kit m )
    = . s w ( fl_f32 . s kit m )
    = . s q ( fl_f32 . s kit * 4 n )
    = . s p ( fl_f32 . s kit n )
    ^ ( smoke_ok s )
}

// ── what it looks like ──

// which · gain + add, and as much of what burns as `flame`; nothing stays nothing.
@ __channel Smoke s i which f add f flame → ( Vec f32 ) {
    ? ( smoke_ok s ) {} { ^ ( vec_new [f32] ) }
    : i n ( __cells s )
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `q` . s q ) ( gk_call_dev c `o` . s ex ) ( gk_call_i64 c `n` n ) ( gk_call_i64 c `which` which ) ( gk_call_f64 c `add` add ) ( gk_call_f64 c `flame` flame )
    ? ( fl_go . s kit c `fl_channel` \ → String { ^ ( fl_text `if (gid < n) { float a = LD(q, 4 * gid + which) + (float)flame * LD(q, 4 * gid + 3); ST(o, gid, a > 1e-4f ? a + (float)add : 0.0f); }` ) } n ) {} { ^ ( vec_new [f32] ) }
    ^ ( fl_download . s kit . s ex n )
}

// Smoke, and its temperature where it is hot, for a renderer: put it at . s from.
@ smoke_volume Smoke s s name → Volume {
    ^ @ Volume {
        ( string_from name ) . s nx . s ny . s nz ( v3_scale ( v3 # f . s nx # f . s ny # f . s nz ) . s cell )
        ( __channel s 0 0.0 . s flame ) ( __channel s 1 . s air 0.0 ) ( v3_all 20.0 ) ( v3_all 5.0 ) 0.3 1.0
    }
}
