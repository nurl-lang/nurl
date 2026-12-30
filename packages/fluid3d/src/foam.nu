// fluid3d/foam.nu — spray, foam and bubbles of a moving liquid (after Ihmsen et al.).
//
//   : ~ Foam f ( foam_new kit 1000000 )
//   ( liquid_step l dt )
//   ( foam_step f l dt )                       once a frame, after the liquid
//   : Scatter s ( foam_scatter f @ Froth { Spray } mesh 0.002 )
//
// Fast water that hits water traps air, and so does a crest that breaks: there they
// are made. One outside the liquid flies, one on its skin goes along with it and
// fades, one inside rises. Which of the three it is, is seen anew every step.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `deps/vmath/src/vmath.nu`
$ `deps/scene3d/src/scene.nu`
$ `kit.nu`
$ `noise.nu`
$ `flow.nu`
$ `solid.nu`
$ `liquid.nu`

: | Froth { Spray Lather Bubble }

: Foam {
    GpuKit kit
    i n
    i most
    i born  // so far
    // change these at any time
    f trapped  // how many a particle makes a second where air is trapped hardest
    f crest  // and at a breaking crest
    f slow  // m/s: below this nothing is made …
    f fast  // … and above this as much as can be
    f life  // s, of what floats
    f rise  // m/s, of bubbles
    f drag  // of the air on spray, 1/s
    i seed
    GkBuf a  // place in cells, which of the three
    GkBuf b  // velocity, seconds left
    GkBuf a1
    GkBuf b1
    GkBuf to
    GkBuf tmp
    V3 from
    f cell
}

@ foam_new GpuKit kit i many → Foam {
    // (`foam_ok` is F for a number that cannot be)
    : b can & >= many 0 <= many 2147483000
    : i most ? can many 0
    : i q ? can * 4 most -1
    ^ @ Foam {
        ( GpuKit_share kit ) 0 most 0 500.0 300.0 0.6 3.0 3.0 0.25 0.4 1
        ( fl_f32 kit q ) ( fl_f32 kit q ) ( fl_f32 kit q ) ( fl_f32 kit q ) ( fl_f32 kit + most 1 ) ( fl_f32 kit + 64 / most 32 ) ( v3_zero ) 1.0
    }
}

@ foam_ok Foam f → b { ^ & ( gk_buf_ok . f b1 ) ( gk_buf_ok . f tmp ) }

// ── making ──

@ __make inout Foam f inout Liquid l f dt → b {
    : GpuKit kit . f kit
    ? ( _liquid_order l ) {} { ^ F }
    ? == . l n 0 { ^ T } {}
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `a` . l a ) ( gk_call_dev_in c `bx` . l bx ) ( gk_call_dev_in c `by` . l by ) ( gk_call_dev_in c `bz` . l bz ) ( gk_call_i64 c `n` . l n ) ( gk_call_dev_in c `start` . l start ) ( gk_call_dev c `o` . l key ) ( _liquid_grid c l )
    ( gk_call_f64 c `trapped` * dt . f trapped ) ( gk_call_f64 c `crest` * dt . f crest ) ( gk_call_f64 c `slow` . f slow ) ( gk_call_f64 c `fast` . f fast ) ( gk_call_i64 c `seed` + . f seed * 7919 . l steps )
    ? ( fl_go kit c `fl_foam_count` \ → String {
        : ~ String o ( fl_join3 ( _grid_src ) ( _noise_src ) `
if (gid >= n) { return; } vec4 me = LDV4(a, 4 * gid); vec3 x = vec3(me.x, me.y, me.z); vec3 v = vec3(LD(bx, 4 * gid), LD(by, 4 * gid), LD(bz, 4 * gid)); float sp = length(v); float go = clamp((sp * sp - (float)(slow * slow)) / (float)(fast * fast - slow * slow), 0.0f, 1.0f);
if (go <= 0.0f) { ST(o, gid, 0.0f); return; } float sw = 0.0f; float air = 0.0f; vec3 away = vec3(0.0f); float R = 1.0f;
` )
        ( string_push_str o ( string_data ( _rows `(int)x.x - 1` `(int)x.x + 1` `(int)x.y - 1` `(int)x.y + 1` `(int)x.z - 1` `(int)x.z + 1` `vec3 d = x - vec3(a4.x, a4.y, a4.z); float r = length(d); if (r < R && r > 1e-6f) { float t = 1.0f - r; vec3 u = v - vec3(LD(bx, 4 * (long long)q), LD(by, 4 * (long long)q), LD(bz, 4 * (long long)q)); float ul = length(u); if (ul > 1e-6f) { air += t * ul * (1.0f - dot(u, d) / (ul * r)); } away += d * (t / r); sw += t; }` ) ) )
        ( string_push_str o `
float ia = clamp((air / fmaxf(sw, 1.0f) - 0.03f * (float)fast) / (0.27f * (float)fast), 0.0f, 1.0f); float edge = length(away) / fmaxf(sw, 0.5f); vec3 nn = away / fmaxf(length(away), 1e-6f);
float ic = edge > 0.45f && dot(v, nn) > 0.6f * sp ? clamp((edge - 0.45f) * 3.0f, 0.0f, 1.0f) : 0.0f; if (sw < 1.5f) { ic = 0.0f; ia = 0.0f; }
float want = go * (ia * (float)trapped + ic * (float)crest); unsigned int k = (unsigned int)fminf(want + rnd((unsigned int)seed, AS_UINT(me.w) ^ (unsigned int)gid), 64.0f); ST(o, gid, AS_FLOAT(k));
` )
        ^ o
    } . l n ) {} { ^ F }
    ? ( fl_scan kit . l key . l tmp . l n ) {} { ^ F }
    : i more ( least_i ( fl_word kit . l tmp ) - . f most . f n )
    ? <= more 0 { ^ T } {}
    : ~ GkCall d ( gk_call_new )
    ( gk_call_dev_in d `a` . l a ) ( gk_call_dev_in d `bx` . l bx ) ( gk_call_dev_in d `by` . l by ) ( gk_call_dev_in d `bz` . l bz ) ( gk_call_i64 d `n` . l n ) ( gk_call_dev_in d `to` . l key )
    ( gk_call_dev d `fa` . f a ) ( gk_call_dev d `fb` . f b ) ( gk_call_i64 d `have` . f n ) ( gk_call_i64 d `more` more ) ( gk_call_f64 d `t` / dt . l cell ) ( gk_call_f64 d `life` . f life ) ( gk_call_i64 d `seed` + . f seed * 104729 . l steps )
    ? ( fl_go kit d `fl_foam_make` \ → String { ^ ( fl_join ( _noise_src ) `
if (gid >= n) { return; } long long from = AS_UINT(LD(to, gid)); long long end = gid + 1 < n ? (long long)AS_UINT(LD(to, gid + 1)) : more; end = end < more ? end : more;
vec4 me = LDV4(a, 4 * gid); vec3 v = vec3(LD(bx, 4 * gid), LD(by, 4 * gid), LD(bz, 4 * gid)); float sp = length(v); vec3 dir = v / fmaxf(sp, 1e-6f); vec3 s1 = fabsf(dir.y) < 0.9f ? normalize(cross(dir, vec3(0.0f, 1.0f, 0.0f))) : vec3(1.0f, 0.0f, 0.0f); vec3 s2 = cross(dir, s1);
for (long long q = from; q < end; q++) {
    // in a pipe about the way it goes
    unsigned int k = (unsigned int)(have + q); float r = 0.5f * sqrtf(rnd((unsigned int)seed, 4u * k)); float an = 6.2831853f * rnd((unsigned int)seed, 4u * k + 1u); float up = rnd((unsigned int)seed, 4u * k + 2u); vec3 off = s1 * (r * cosf(an)) + s2 * (r * sinf(an));
    long long o = 4 * (have + q); ST(fa, o, me.x + off.x + v.x * up * (float)t); ST(fa, o + 1, me.y + off.y + v.y * up * (float)t); ST(fa, o + 2, me.z + off.z + v.z * up * (float)t); ST(fa, o + 3, 0.0f);
    float w = 0.3f * sp; ST(fb, o, v.x + off.x * w); ST(fb, o + 1, v.y + off.y * w); ST(fb, o + 2, v.z + off.z * w); ST(fb, o + 3, (float)life * (0.4f + 0.9f * rnd((unsigned int)seed, 4u * k + 3u)));
}
` ) } . l n ) {} { ^ F }
    = . f n + . f n more
    = . f born + . f born more
    ^ T
}

// ── moving ──

@ __move inout Foam f Liquid l f dt → b {
    : GpuKit kit . f kit
    ? == . f n 0 { ^ T } {}
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `u` . l u ) ( gk_call_dev_in c `v` . l v ) ( gk_call_dev_in c `w` . l w ) ( gk_call_dev_in c `rho` . l rho ) ( gk_call_dev c `a` . f a ) ( gk_call_dev c `b` . f b ) ( gk_call_dev c `alive` . f to ) ( gk_call_i64 c `n` . f n )
    ( _liquid_grid c l ) ( _liquid_place c l ) ( solid_bind c . l map ) ( gk_call_i64 c `any` ? . . l map any 1 0 ) ( gk_call_f64 c `dt` dt ) ( gk_call_i64 c `open` ( _liquid_open l ) )
    ( gk_call_f64 c `ax` . . l gravity x ) ( gk_call_f64 c `ay` . . l gravity y ) ( gk_call_f64 c `az` . . l gravity z ) ( gk_call_f64 c `rise` . f rise ) ( gk_call_f64 c `drag` . f drag )
    ? ( fl_go kit c `fl_foam_move` \ → String {
        : ~ String o ( _flow_src )
        ( string_push_str o ( _solid_src ) )
        ( string_push_str o `
if (gid >= n) { return; } vec4 p4 = LDV4(a, 4 * gid); vec4 v4 = LDV4(b, 4 * gid); vec3 x = vec3(p4.x, p4.y, p4.z); vec3 vv = vec3(v4.x, v4.y, v4.z); float d = (float)dt; float hh = (float)h; float left = v4.w; vec3 grav = vec3((float)ax, (float)ay, (float)az);
FN(float, thick, vec3 p) { float X = clamp(p.x - 0.5f, 0.0f, (float)nx - 1.001f); float Y = clamp(p.y - 0.5f, 0.0f, (float)ny - 1.001f); float Z = clamp(p.z - 0.5f, 0.0f, (float)nz - 1.001f); int i = (int)X; int j = (int)Y; int k = (int)Z; int c = k * sz + j * sy + i; float e = X - (float)i; float g = Y - (float)j; float m = Z - (float)k;
    return mix(mix(mix(LD(rho, c), LD(rho, c + 1), e), mix(LD(rho, c + sy), LD(rho, c + sy + 1), e), g), mix(mix(LD(rho, c + sz), LD(rho, c + sz + 1), e), mix(LD(rho, c + sz + sy), LD(rho, c + sz + sy + 1), e), g), m); }
float th = thick(x); float kind = th < 0.18f ? 0.0f : (th > 0.8f ? 2.0f : 1.0f); vec3 up = grav * (-1.0f / fmaxf(length(grav), 1e-6f));
if (kind == 0.0f) { vv = (vv + grav * d) * expf(-(float)drag * d); left -= 0.15f * d; }
else if (kind == 1.0f) { vv = vel(x); vv += up * (2.0f * (th - 0.45f) * (float)rise); left -= d; }
else { vec3 to = vel(x) + up * (float)rise; vv = to + (vv - to) * expf(-8.0f * d); left -= 0.3f * d; }
x += vv * (d / hh);
if (any > 0) { vec3 org = vec3((float)ox, (float)oy, (float)oz); vec3 p = org + x * hh; float q = solid_d(p); if (q < 0.0f) { vec3 nn = solid_n(p, 0.5f * hh); p += nn * (0.02f * hh - q); x = (p - org) / hh; float into = dot(vv, nn); if (into < 0.0f) { vv = (vv - nn * (1.2f * into)) * 0.6f; } } }
if ((open & 1) == 0) { if (x.x < 0.01f) { x.x = 0.01f; vv.x = -0.2f * vv.x; } } if ((open & 2) == 0) { if (x.x > (float)nx - 0.01f) { x.x = (float)nx - 0.01f; vv.x = -0.2f * vv.x; } } if (x.y < 0.01f) { x.y = 0.01f; vv.y = -0.2f * vv.y; vv.x *= 0.7f; vv.z *= 0.7f; }
if ((open & 16) == 0) { if (x.z < 0.01f) { x.z = 0.01f; vv.z = -0.2f * vv.z; } } if ((open & 32) == 0) { if (x.z > (float)nz - 0.01f) { x.z = (float)nz - 0.01f; vv.z = -0.2f * vv.z; } }
bool in_ = left > 0.0f && x.x >= 0.0f && x.z >= 0.0f && x.x <= (float)nx && x.z <= (float)nz && x.y <= (float)(2 * ny);
long long o = 4 * gid; ST(a, o, x.x); ST(a, o + 1, x.y); ST(a, o + 2, x.z); ST(a, o + 3, kind); ST(b, o, vv.x); ST(b, o + 1, vv.y); ST(b, o + 2, vv.z); ST(b, o + 3, left); ST(alive, gid, AS_FLOAT(in_ ? 1u : 0u));
` )
        ^ o
    } . f n ) {} { ^ F }
    // those that are gone make room
    ? ( fl_scan kit . f to . f tmp . f n ) {} { ^ F }
    : i left ( fl_word kit . f tmp )
    : ~ GkCall d ( gk_call_new )
    ( gk_call_dev_in d `a` . f a ) ( gk_call_dev_in d `b` . f b ) ( gk_call_dev_in d `to` . f to ) ( gk_call_dev d `a1` . f a1 ) ( gk_call_dev d `b1` . f b1 ) ( gk_call_i64 d `n` . f n ) ( gk_call_i64 d `left` left )
    ? ( fl_go kit d `fl_foam_close` \ → String { ^ ( fl_text `
if (gid >= n) { return; } long long t = AS_UINT(LD(to, gid)); long long e = gid + 1 < n ? (long long)AS_UINT(LD(to, gid + 1)) : left; if (e == t) { return; }
vec4 p = LDV4(a, 4 * gid); vec4 v = LDV4(b, 4 * gid); t = 4 * t; ST(a1, t, p.x); ST(a1, t + 1, p.y); ST(a1, t + 2, p.z); ST(a1, t + 3, p.w); ST(b1, t, v.x); ST(b1, t + 1, v.y); ST(b1, t + 2, v.z); ST(b1, t + 3, v.w);
` ) } . f n ) {} { ^ F }
    : GkBuf a ( mem_dup . f a )
    : GkBuf b0 ( mem_dup . f b )
    = . f a ( mem_dup . f a1 )
    = . f b ( mem_dup . f b1 )
    = . f a1 a
    = . f b1 b0
    = . f n left
    ^ T
}

// `dt` seconds of the liquid's motion as it is now.
@ foam_step inout Foam f inout Liquid l f dt → b {
    ? & & ( foam_ok f ) ( liquid_ok l ) ( fl_finite dt ) {} { ^ F }
    = . f from . l from
    = . f cell . l cell
    ( gk_async . f kit T )
    : ~ b ok ( __make f l dt )
    // (no further than two cells at once)
    : i parts + 1 ( fl_whole / * dt ( liquid_speed l ) * 2.0 . l cell 0 63 63 )
    : ~ i k 0
    ~ & ok < k parts { = ok ( __move f l / dt # f parts ) = k + k 1 }
    ( gk_async . f kit F )
    ^ & ok ( gk_sync . f kit )
}

// ── what it looks like ──

@ froth_number Froth k → i { ^ ?? k { Spray → 0 Lather → 1 Bubble → 2 } }

// The mesh `mesh` (of about size 1) where one of the three kinds is, `size` metres
// large, give or take, and smaller as it fades.
@ foam_scatter Foam f Froth which i mesh f size → Scatter {
    : ~ Scatter s ( scatter_new `foam` mesh )
    : ( Vec f32 ) a ( fl_download . f kit . f a * 4 . f n )
    : ( Vec f32 ) v ( fl_download . f kit . f b * 4 . f n )
    : f want # f ( froth_number which )
    : ~ i k 0
    ~ < k / ( vec_len [f32] a ) 4 {
        ? == # f ( vec_at [f32] a + * 4 k 3 ) want {
            : f left # f ( vec_at [f32] v + * 4 k 3 )
            : f e * * size + 0.5 ( rand_u01 77 & 1048575 ( f32_to_bits ( vec_at [f32] v + * 4 k 3 ) ) ) ( f_clamp * 4.0 left 0.0 1.0 )
            ( scatter_push s @ Aff { ( v3 e 0.0 0.0 ) ( v3 0.0 e 0.0 ) ( v3 0.0 0.0 e ) ( v3_mad . f from ( at4 a k ) . f cell ) } )
        } {}
        = k + k 1
    }
    ^ s
}

@ at4 ( Vec f32 ) v i k → V3 { ^ @ V3 { # f ( vec_at [f32] v * 4 k ) # f ( vec_at [f32] v + * 4 k 1 ) # f ( vec_at [f32] v + * 4 k 2 ) } }
