// pathtrace/ground.nu — land and water as heights: the tables, and a ray over them.
//
// Over the grid lies a pyramid of the highest places: a ray steps over a whole block
// of it that it passes above. At the bottom each cell is the bilinear patch between
// its four corners.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `deps/scene3d/src/scene.nu`
$ `bake.nu`

// `h`: the land's heights, its pyramid, then the water's heights and pyramid; `par`
// is what the kernel calls gp; `kinds` four bytes a place.
: Fields { ( Vec f32 ) h ( Vec f32 ) par ( Vec u ) kinds i levels b water }

@ __pyramid ( Vec f32 ) out ( Vec f32 ) h i nx i nz ( Vec i ) offs → v {
    : ~ i w - nx 1
    : ~ i d - nz 1
    : ( Slice f32 ) s ( slice_from_vec [f32] h )
    ( vec_push [i] offs ( vec_len [f32] out ) )
    ( vec_push [i] offs w )
    : ~ i z 0
    ~ < z d {
        : ~ i x 0
        ~ < x w {
            : i k + * z nx x
            : f32 a ( slice_at [f32] s k )
            : f32 b ( slice_at [f32] s + k 1 )
            : f32 c ( slice_at [f32] s + k nx )
            : f32 e ( slice_at [f32] s + + k nx 1 )
            : f32 ab ? > a b a b
            : f32 ce ? > c e c e
            ( vec_push [f32] out ? > ab ce ab ce )
            = x + x 1
        }
        = z + z 1
    }
    ~ | > w 1 > d 1 {
        : i from ( vec_at [i] offs - ( vec_len [i] offs ) 2 )
        : i w2 / + w 1 2
        : i d2 / + d 1 2
        ( vec_push [i] offs ( vec_len [f32] out ) )
        ( vec_push [i] offs w2 )
        = z 0
        ~ < z d2 {
            : ~ i x 0
            ~ < x w2 {
                : ~ f32 m # f32 -3.0e38
                : ~ i j 0
                ~ < j 4 {
                    : i xx + * 2 x & j 1
                    : i zz + * 2 z >> j 1
                    ? & < xx w < zz d { : f32 q ( vec_at [f32] out + from + * zz w xx ) ? > q m { = m q } {} } {}
                    = j + j 1
                }
                ( vec_push [f32] out m )
                = x + x 1
            }
            = z + z 1
        }
        = w w2
        = d d2
    }
}

@ fields_none → Fields { ^ @ Fields { ( vec_zeroed [f32] 4 ) ( vec_zeroed [f32] 192 ) ( vec_zeroed [u] 16 ) 0 F } }

@ bake_ground Ground g → Fields {
    : b wet == ( vec_len [f32] . g water ) ( vec_len [f32] . g height )
    : ( Vec f32 ) h ( vec_with_cap [f32] + 64 / * ( vec_len [f32] . g height ) ? wet 14 7 3 )
    ( vec_extend [f32] h . g height )
    : ( Vec i ) lo ( vec_new [i] )
    ( __pyramid h . g height . g nx . g nz lo )
    : i wat ( vec_len [f32] h )
    : ( Vec i ) wo ( vec_new [i] )
    ? wet { ( vec_extend [f32] h . g water ) ( __pyramid h . g water . g nx . g nz wo ) } {}
    ~ != 0 % ( vec_len [f32] h ) 4 { ( vec_push [f32] h # f32 0.0 ) }
    : i levels / ( vec_len [i] lo ) 2
    : ( Vec f32 ) p ( vec_with_cap [f32] 192 )
    ( put4 p # f . g nx # f . g nz . g cell . g x0 )
    ( put4 p . g z0 # f levels . g bumps ? wet 1.0 0.0 )
    ( put_bits p wat )
    : ~ i k 0
    ~ < k 3 { ( vec_push [f32] p # f32 0.0 ) = k + k 1 }
    = k 0
    ~ < k 4 { ( put_bits p ?? ( vec_get [i] . g layers k ) { T l → + l 1 F → 0 } ) = k + k 1 }
    ( __water_words p . g wet )
    // from 32 on: where each level starts and how wide it is, land then water
    ~ < ( vec_len [f32] p ) 32 { ( vec_push [f32] p # f32 0.0 ) }
    = k 0
    ~ < k 40 {
        ? < k levels {
            ( put_bits p ( vec_at [i] lo * 2 k ) ) ( put_bits p ( vec_at [i] lo + * 2 k 1 ) )
            ? wet { ( put_bits p ( vec_at [i] wo * 2 k ) ) ( put_bits p ( vec_at [i] wo + * 2 k 1 ) ) } { ( put_bits p 0 ) ( put_bits p 0 ) }
        } { ( put4 p 0.0 0.0 0.0 0.0 ) }
        = k + k 1
    }
    : ( Vec u ) kinds ( vec_with_cap [u] + 16 * 4 * . g nx . g nz )
    ( vec_extend [u] kinds . g kinds )
    ? == ( vec_len [u] kinds ) 0 { = k 0 ~ < k * . g nx . g nz { ( vec_push [u] kinds # u 255 ) ( vec_push [u] kinds # u 0 ) ( vec_push [u] kinds # u 0 ) ( vec_push [u] kinds # u 0 ) = k + k 1 } } {}
    ~ != 0 % ( vec_len [u] kinds ) 16 { ( vec_push [u] kinds # u 0 ) }
    ^ @ Fields { h p kinds levels wet }
}

// Words 16 … 27: how the water looks at the moment.
@ __water_words ( Vec f32 ) p Water w → v {
    ( put3w p . w absorb . w wave )
    ( put3w p . w murk ( f_max 0.01 . w length ) )
    ( put4 p . w time . . w wind x . . w wind y 0.0 )
}

@ water_words Water w → ( Vec f32 ) { : ( Vec f32 ) p ( vec_new [f32] ) ( __water_words p w ) ^ p }

// `field(water, o, d, t0, t1)`: does the ray meet the land (or the water)? Leaves f_t, and
// the cell and the place in it. `field_n` is the smooth normal there, `field_patch` the
// surface's own.
@ _field_src → s {
    ^ `
int g_nx = (int)LD(gp, 0); int g_nz = (int)LD(gp, 1); float g_cell = LD(gp, 2); float g_x0 = LD(gp, 3); float g_z0 = LD(gp, 4); int g_lv = (int)LD(gp, 5); bool g_wet = LD(gp, 7) > 0.0f; int g_wat = (int)AS_UINT(LD(gp, 8));
float f_t = 0.0f; int f_x = 0; int f_z = 0; float f_u = 0.0f; float f_v = 0.0f;
FN(bool, field, bool water, vec3 o, vec3 d, float t0, float t1) {
    float ox = (o.x - g_x0) / g_cell; float oz = (o.z - g_z0) / g_cell; float dx = d.x / g_cell; float dz = d.z / g_cell;
    float wx = (float)(g_nx - 1); float wz = (float)(g_nz - 1); float ix = bvh_inv(dx); float iz = bvh_inv(dz);
    float a = (0.0f - ox) * ix; float b = (wx - ox) * ix; float c = (0.0f - oz) * iz; float e = (wz - oz) * iz;
    float t = fmaxf(t0, fmaxf(fminf(a, b), fminf(c, e))); float tend = fminf(t1, fminf(fmaxf(a, b), fmaxf(c, e)));
    int hb = water ? g_wat : 0; int l = g_lv - 1; float hx = dx > 0.0f ? 1.0f : 0.0f; float hz_ = dz > 0.0f ? 1.0f : 0.0f;
    float push = 1e-3f / fmaxf(fmaxf(fabsf(dx), fabsf(dz)), 1e-6f);
    for (int it = 0; it < 6000; it++) {
        if (t >= tend) { return false; }
        // the cell a little way on: on a border the one the ray goes into
        float tp = t + push * 0.5f; int cx = (int)floorf(ox + dx * tp); int cz = (int)floorf(oz + dz * tp);
        cx = cx < 0 ? 0 : (cx > g_nx - 2 ? g_nx - 2 : cx); cz = cz < 0 ? 0 : (cz > g_nz - 2 ? g_nz - 2 : cz);
        int bx = cx >> l; int bz = cz >> l; float sz = (float)(1 << l);
        float te = fminf(((float)bx + hx) * sz * ix - ox * ix, ((float)bz + hz_) * sz * iz - oz * iz); te = fminf(fmaxf(te, t + push), tend);
        vec4 lv = LDV4(gp, 32 + 4 * l); int off = (int)AS_UINT(water ? lv.z : lv.x); int lw = (int)AS_UINT(water ? lv.w : lv.y);
        float top_h = LD(gh, off + bz * lw + bx); float low = o.y + fminf(d.y * t, d.y * te);
        if (low > top_h) { t = te; l = l + 1 < g_lv ? l + 1 : l; continue; }
        if (l > 0) { l--; continue; }
        int k = hb + cz * g_nx + cx; float h00 = LD(gh, k); float h10 = LD(gh, k + 1); float h01 = LD(gh, k + g_nx); float h11 = LD(gh, k + g_nx + 1);
        float A = h10 - h00; float B = h01 - h00; float C = h11 - h10 - h01 + h00; float u0 = ox + dx * t - (float)cx; float v0 = oz + dz * t - (float)cz;
        float q2 = -C * dx * dz; float q1 = d.y - (A * dx + B * dz + C * (u0 * dz + v0 * dx)); float q0 = o.y + d.y * t - (h00 + A * u0 + B * v0 + C * u0 * v0);
        float s = -1.0f; float len = te - t;
        if (fabsf(q2) * len < 1e-6f * fabsf(q1)) { s = q1 != 0.0f ? -q0 / q1 : -1.0f; }
        else { float ds = q1 * q1 - 4.0f * q2 * q0; if (ds >= 0.0f) { float r = sqrtf(ds); float q = -0.5f * (q1 + (q1 < 0.0f ? -r : r)); float s1 = q / q2; float s2 = q != 0.0f ? q0 / q : -1.0f; float lo = fminf(s1, s2); float hi_ = fmaxf(s1, s2); s = lo >= 0.0f ? lo : hi_; } }
        if (s >= 0.0f && s <= len && t + s > t0) { f_t = t + s; f_x = cx; f_z = cz; f_u = clamp(u0 + dx * s, 0.0f, 1.0f); f_v = clamp(v0 + dz * s, 0.0f, 1.0f); return true; }
        t = te;
    }
    return false;
}
FN(float, gh_at, int b, int x, int z) { x = x < 0 ? 0 : (x >= g_nx ? g_nx - 1 : x); z = z < 0 ? 0 : (z >= g_nz ? g_nz - 1 : z); return LD(gh, b + z * g_nx + x); }
FN(vec2, slope_at, int b, int x, int z) { return vec2(gh_at(b, x + 1, z) - gh_at(b, x - 1, z), gh_at(b, x, z + 1) - gh_at(b, x, z - 1)) / (2.0f * g_cell); }
FN(vec3, field_n, bool water) {
    int b = water ? g_wat : 0;
    vec2 s = mix(mix(slope_at(b, f_x, f_z), slope_at(b, f_x + 1, f_z), f_u), mix(slope_at(b, f_x, f_z + 1), slope_at(b, f_x + 1, f_z + 1), f_u), f_v);
    return normalize(vec3(-s.x, 1.0f, -s.y));
}
FN(vec3, field_patch, bool water) {
    int k = (water ? g_wat : 0) + f_z * g_nx + f_x; float h00 = LD(gh, k); float h10 = LD(gh, k + 1); float h01 = LD(gh, k + g_nx); float h11 = LD(gh, k + g_nx + 1); float c = h11 - h10 - h01 + h00;
    return normalize(vec3(-(h10 - h00 + c * f_v) / g_cell, 1.0f, -(h01 - h00 + c * f_u) / g_cell));
}
FN(float, vnoise, vec2 p) {
    float x = floorf(p.x); float y = floorf(p.y); float u = p.x - x; float v = p.y - y; u = u * u * (3.0f - 2.0f * u); v = v * v * (3.0f - 2.0f * v);
    unsigned int a = (unsigned int)(int)x * 73856093u; unsigned int b = (unsigned int)(int)y * 19349663u; unsigned int a1 = a + 73856093u; unsigned int b1 = b + 19349663u;
    float n0 = mix((float)(h32(a ^ b) & 65535u), (float)(h32(a1 ^ b) & 65535u), u); float n1 = mix((float)(h32(a ^ b1) & 65535u), (float)(h32(a1 ^ b1) & 65535u), u);
    return mix(n0, n1, v) * 1.5259022e-5f;
}
FN(float, fnoise, vec2 p, int o) { float s = 0.0f; float a = 0.5f; for (int k = 0; k < o; k++) { s += a * vnoise(p); p = vec2(p.x * 1.6f - p.y * 1.2f + 17.3f, p.x * 1.2f + p.y * 1.6f - 9.1f); a = a * 0.5f; } return s; }
// The slope of the waves at a place, those finer than the eye can tell apart left out:
// w_var is how steep they are together, and makes the water rougher instead.
float w_var = 0.0f;
FN(vec2, waves, vec2 p, float fine) {
    vec4 q0 = LDV4(gp, 16); vec4 q1 = LDV4(gp, 20); vec4 q2 = LDV4(gp, 24); float amp = q0.w; float len = q1.w; float tm = q2.x; float wl = sqrtf(q2.y * q2.y + q2.z * q2.z); vec2 wd = wl > 0.0f ? vec2(q2.y / wl, q2.z / wl) : vec2(1.0f, 0.0f);
    vec2 s = vec2(0.0f); w_var = 0.0f;
    // (gusts: calm and rough patches)
    float gust = 0.35f + 1.1f * fnoise(vec2(p.x - wd.x * tm * 0.8f, p.y - wd.y * tm * 0.8f) * (0.12f / len), 3);
    for (int k = 0; k < 22; k++) {
        unsigned int h = h32((unsigned int)k * 7919u + 11u); float an = ((float)(h & 1023u) / 1023.0f - 0.5f) * (1.2f + 0.09f * (float)k); float cs = cosf(an); float sn = sinf(an);
        vec2 d = vec2(wd.x * cs - wd.y * sn, wd.x * sn + wd.y * cs); float kk = 6.2831853f / len; float om = sqrtf(9.81f * kk + 0.000074f * kk * kk * kk); float ph = (float)(h >> 10) * 0.0061f;
        float st = amp * kk * 0.32f * gust; float see = clamp(len / (fine * 3.0f) - 0.5f, 0.0f, 1.0f); float g = st * cosf((d.x * p.x + d.y * p.y) * kk - om * tm + ph);
        s += d * (g * see); w_var += 0.5f * st * st * (1.0f - see * see); amp = amp * 0.79f; len = len * 0.77f;
    }
    return s;
}
`
}
