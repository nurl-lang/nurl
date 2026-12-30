// worldgen/scatter.nu — where things stand.
//
// The land is laid out in squares a little smaller than what a grown tree wants for
// itself. Each square has one seed at a place of its own in it; whether it comes up, as
// what, and how strong it grows follows from the ground there. Of two that stand too
// close the stronger lives. All of it is one kernel, so a million trees are a moment.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/float.nu`
$ `deps/vmath/src/vmath.nu`
$ `grid.nu`
$ `world.nu`

// What the kernels know of the land, on the device.
: Soil { GkBuf land GkBuf moist GkBuf near GkBuf way i steps GkBuf wat }

// `way`: the places the camera passes.
@ soil_new GpuKit kit World w ( Vec V3 ) way → Soil {
    : ( Vec f32 ) v ( vec_new [f32] )
    ~ q way { ( push3 v q ) ( vec_push [f32] v # f32 0.0 ) }
    ? == ( vec_len [f32] v ) 0 { ( push3 v ( v3_zero ) ) ( vec_push [f32] v # f32 0.0 ) } {}
    ^ @ Soil { ( grid_up kit . w land ) ( grid_up kit . w moist ) ( grid_up kit . w near ) ( grid_up kit v ) / ( vec_len [f32] v ) 4 ( grid_up kit . w water ) }
}

// Four numbers for each that stands: x, z, what it is (from 1), and its strength 0 … 1.
: Stands { ( Vec f32 ) v }

@ stands_len Stands s → i { ^ / ( vec_len [f32] . s v ) 4 }

@ stand_num Stands s i k i c → f { ^ # f ( vec_at [f32] . s v + * 4 k c ) }

// What both kernels begin with. `lh` and `lw` are the land's height and the
// water's at a place, `lk` the number of the nearest place of the grids; `way_d` the distance to the camera's way.
@ _stand_src → s {
    ^ `
int g = (int)ln; float gc = (float)cell; float half_ = 0.5f * (float)size; unsigned int s = (unsigned int)(long long)seed * 7919u + (unsigned int)(long long)salt; float sp = (float)gap;
FN(float, lh, float a, float b) { float u = clamp((a + half_) / gc, 0.0f, (float)g - 1.001f); float v = clamp((b + half_) / gc, 0.0f, (float)g - 1.001f); int i = (int)u; int j = (int)v; float fu = u - (float)i; float fv = v - (float)j; int k = j * g + i; return mix(mix(LD(land, k), LD(land, k + 1), fu), mix(LD(land, k + g), LD(land, k + g + 1), fu), fv); }
FN(float, lw, float a, float b) { float u = clamp((a + half_) / gc, 0.0f, (float)g - 1.001f); float v = clamp((b + half_) / gc, 0.0f, (float)g - 1.001f); int i = (int)u; int j = (int)v; float fu = u - (float)i; float fv = v - (float)j; int k = j * g + i; return mix(mix(LD(wat, k), LD(wat, k + 1), fu), mix(LD(wat, k + g), LD(wat, k + g + 1), fu), fv); }
FN(int, lk, float a, float b) { int i = (int)clamp((a + half_) / gc + 0.5f, 0.0f, (float)(g - 1)); int j = (int)clamp((b + half_) / gc + 0.5f, 0.0f, (float)(g - 1)); return j * g + i; }
FN(float, way_d, float a, float b) { float m = 1e12f; for (int i = 0; i < (int)steps; i++) { float dx = LD(way, 4 * i) - a; float dz = LD(way, 4 * i + 2) - b; m = fminf(m, dx * dx + dz * dz); } return sqrtf(m); }
FN(float, cx, int i, int j) { return (float)left + ((float)i + 0.02f + 0.96f * h01(s + 1u, i, j)) * sp; }
FN(float, cz, int i, int j) { return (float)top + ((float)j + 0.02f + 0.96f * h01(s + 2u, i, j)) * sp; }
`
}

@ __gather ( Vec f32 ) v → Stands {
    : ( Slice f32 ) s ( slice_from_vec [f32] v )
    : ( Vec f32 ) out ( vec_new [f32] )
    : i n / ( slice_len [f32] s ) 4
    : ~ i k 0
    ~ < k n {
        ? > # f ( slice_at [f32] s + * 4 k 2 ) 0.0 {
            ( vec_push [f32] out ( slice_at [f32] s * 4 k ) ) ( vec_push [f32] out ( slice_at [f32] s + * 4 k 1 ) )
            ( vec_push [f32] out ( slice_at [f32] s + * 4 k 2 ) ) ( vec_push [f32] out ( slice_at [f32] s + * 4 k 3 ) )
        } {}
        = k + k 1
    }
    ^ @ Stands { out }
}

@ __stand GpuKit kit World w Soil so s name s body i m f left f top f gap i salt f reach f full → Stands {
    ? < m 1 { ^ @ Stands { ( vec_new [f32] ) } } {}
    : GkBuf out ( gk_dbuf_new kit * 4 * m m GK_F32 )
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `land` . so land ) ( gk_call_dev_in c `moist` . so moist ) ( gk_call_dev_in c `near` . so near ) ( gk_call_dev_in c `way` . so way ) ( gk_call_dev_in c `wat` . so wat ) ( gk_call_dev c `out` out )
    ( gk_call_i64 c `ln` . . w plan n ) ( gk_call_i64 c `steps` . so steps ) ( gk_call_i64 c `seed` . . w plan seed ) ( gk_call_i64 c `salt` salt )
    ( gk_call_f64 c `cell` ( plan_cell . w plan ) ) ( gk_call_f64 c `size` . . w plan size ) ( gk_call_f64 c `trees` . . w plan trees )
    ( gk_call_f64 c `left` left ) ( gk_call_f64 c `top` top ) ( gk_call_f64 c `gap` gap ) ( gk_call_f64 c `reach` reach ) ( gk_call_f64 c `full` full )
    : ~ String src ( string_from ( grid_head ) )
    ( string_push_str src ( _stand_src ) )
    ( string_push_str src body )
    ? ( grid_run kit c name src m ) {} { ^ @ Stands { ( vec_new [f32] ) } }
    ^ ( __gather ( grid_down kit out ) )
}

// The room two trees need between them, m: twice this times the mean of their strengths
// and a bit.
: f TREE_GAP 3.4

// Trees: 1 spruce, 2 pine, 3 birch, 4 a dead pine that still stands.
@ stand_trees GpuKit kit World w Soil so → Stands {
    : f size . . w plan size
    ^ ( __stand kit w so `wg_trees` `
FN(vec4, seedling, int i, int j) {
    // what comes up at the seed of a square: kind, strength
    if (i < 0 || j < 0 || i >= w || j >= w) { return vec4(0.0f, 0.0f, 0.0f, 0.0f); }
    float a = cx(i, j); float b = cz(i, j); int k = lk(a, b); float o = LD(near, k); if (o < 2.0f || lw(a, b) > lh(a, b) - 0.02f) { return vec4(a, b, 0.0f, 0.0f); }
    float y = lh(a, b); float r = 7.0f; float gx = (lh(a + r, b) - lh(a - r, b)) / (2.0f * r); float gz = (lh(a, b + r) - lh(a, b - r)) / (2.0f * r); float sl = sqrtf(gx * gx + gz * gz); float m = LD(moist, k);
    float up = (y - (float)trees) / 100.0f + 0.35f * fbm(s + 11u, a * 0.004f, b * 0.004f, 3, 0.5f) + 0.5f * gz * 0.6f;
    float open = fbm(s + 13u, a * 0.0075f, b * 0.0075f, 4, 0.55f); float patch = fbm(s + 17u, a * 0.0045f, b * 0.0045f, 3, 0.5f); float fine = fbm(s + 19u, a * 0.03f, b * 0.03f, 3, 0.6f);
    float bog = sstep(0.60f, 0.74f, m) * (1.0f - sstep(0.06f, 0.16f, sl)) * sstep(6.0f, 22.0f, o);
    float base = sstep(-0.50f, -0.18f, open + 0.22f * fine) * (1.0f - sstep(0.62f, 0.98f, sl));
    float spruce = base * (1.0f - sstep(-1.0f, -0.25f, up)) * sstep(0.20f, 0.42f, m + 0.35f * patch) * (1.0f - bog);
    float pine = base * (1.0f - sstep(-1.3f, -0.5f, up)) * (1.0f - sstep(0.30f, 0.52f, m + 0.35f * patch)) * 0.75f + bog * 0.10f * (1.0f - sstep(-1.3f, -0.5f, up));
    float birch = (1.0f - bog) * (1.0f - sstep(0.7f, 1.05f, sl)) * (0.10f * base + 0.55f * sstep(-1.3f, -0.4f, up) * (1.0f - sstep(-0.1f, 0.55f, up + 0.5f * fine)) * sstep(-0.35f, 0.1f, open + fine) + 0.42f * (1.0f - sstep(8.0f, 26.0f, o)) * sstep(-0.3f, 0.1f, patch + fine) + 0.35f * sstep(0.12f, 0.35f, patch - 0.2f * open) * base);
    float all = spruce + pine + birch; float u = h01(s + 23u, i, j); if (u * fmaxf(1.0f, all) >= all) { return vec4(a, b, 0.0f, 0.0f); }
    float q = h01(s + 29u, i, j) * all; float kind = q < spruce ? 1.0f : (q < spruce + pine ? 2.0f : 3.0f); if (h01(s + 31u, i, j) < 0.018f && kind == 2.0f) { kind = 4.0f; }
    // old and young, better in the valley than near the tree line, poor in the bog
    float age = h01(s + 37u, i, j); float grow = (0.22f + 0.78f * sqrtf(age)) * (1.0f - 0.72f * sstep(-2.6f, 0.2f, up)) * (1.0f - 0.65f * bog) * (0.85f + 0.3f * fine);
    return vec4(a, b, kind, clamp(grow, 0.10f, 1.0f));
}
vec4 me = seedling(x, z); float kind = me.z;
if (kind > 0.0f) {
    for (int j = -1; j <= 1; j++) { for (int i = -1; i <= 1; i++) {
        if (i == 0 && j == 0) { continue; } vec4 q = seedling(x + i, z + j); if (q.z <= 0.0f) { continue; }
        float room = fminf(sp, sp * (0.24f + 0.5f * (q.w + me.w))); float dx = q.x - me.x; float dz = q.y - me.y;
        if (dx * dx + dz * dz < room * room && (q.w > me.w || (q.w == me.w && (j > 0 || (j == 0 && i > 0))))) { kind = 0.0f; }
    } }
}
ST(out, 4 * gid, me.x); ST(out, 4 * gid + 1, me.y); ST(out, 4 * gid + 2, kind); ST(out, 4 * gid + 3, me.w);
` # i / size TREE_GAP * -0.5 size * -0.5 size TREE_GAP 100 0.0 0.0 )
}

// The room between two trees of these strengths, m.
@ tree_room f a f b → f { ^ ( f_min TREE_GAP * TREE_GAP + 0.24 * 0.5 + a b ) }

// What stands low, by number.
: i BERRY 1

: i HEATHER 2

: i GRASS 3

: i SEDGE 4

: i FERN 5

: i STONE 6

: i BOULDER 7

: i REED 8

: i COTTON 9

: i JUNIPER 10

: i BUSH 11

: i FIREWEED 12

: i LOG 13

: i STUMP 14

// Small things in squares of `gap` m, up to `reach` from the camera's way: all of them out
// to `full`, then fewer and fewer.
@ __stand_low GpuKit kit World w Soil so ( Vec V3 ) way f gap f reach f full i salt s name s pick → Stands {
    : ~ Box3 b ( box3_none )
    ~ q way { = b ( box3_grow b q ) }
    ? ( box3_is_none b ) { ^ @ Stands { ( vec_new [f32] ) } } {}
    : f wide + * 2.0 reach ( f_max - . . b hi x . . b lo x - . . b hi z . . b lo z )
    // (a long way is seen from in wider squares, so that they stay countable)
    : f g ( f_max gap / wide 3000.0 )
    : ~ String src ( string_from `
float a = cx(x, z); float b = cz(x, z); ST(out, 4 * gid + 2, 0.0f); if (fabsf(a) > half_ - 8.0f || fabsf(b) > half_ - 8.0f) { return; }
float wd = way_d(a, b); if (wd > (float)reach) { return; } float all_ = (float)full; float thin = wd <= all_ ? 1.0f : (all_ / wd) * (all_ / wd); if (h01(s + 5u, x, z) > thin) { return; }
int k = lk(a, b); float o = LD(near, k); float y = lh(a, b); float r = 2.5f; float gx = (lh(a + r, b) - lh(a - r, b)) / (2.0f * r); float gz = (lh(a, b + r) - lh(a, b - r)) / (2.0f * r); float sl = sqrtf(gx * gx + gz * gz); float m = LD(moist, k);
float up = (y - (float)trees) / 100.0f + 0.35f * fbm(s + 11u, a * 0.004f, b * 0.004f, 3, 0.5f); float n1 = fbm((unsigned int)(long long)seed + 41u, a * 0.05f, b * 0.05f, 3, 0.55f); float n2 = fbm((unsigned int)(long long)seed + 43u, a * 0.17f, b * 0.17f, 3, 0.55f); float n3 = fbm((unsigned int)(long long)seed + 47u, a * 0.012f, b * 0.012f, 3, 0.5f);
float bog = sstep(0.56f, 0.7f, m) * (1.0f - sstep(0.06f, 0.16f, sl)); float u = h01(s + 23u, x, z); float grow = h01(s + 37u, x, z); float kind = 0.0f;
` )
    ( string_push_str src pick )
    ( string_push_str src `
ST(out, 4 * gid, a); ST(out, 4 * gid + 1, b); ST(out, 4 * gid + 2, kind); ST(out, 4 * gid + 3, grow);
` )
    ^ ( __stand kit w so name ( string_data src ) # i / wide g - * 0.5 + . . b lo x . . b hi x * 0.5 wide - * 0.5 + . . b lo z . . b hi z * 0.5 wide g salt reach full )
}

// Plants of a step's size, and stones: close to the camera's way.
@ stand_undergrowth GpuKit kit World w Soil so ( Vec V3 ) way f gap f reach f full → Stands {
    ^ ( __stand_low kit w so way gap reach full 200 `wg_under` `
if (o <= 0.0f) {
    float dp = LD(wat, k) - y; if (dp > 0.08f && dp < 0.75f && n3 + 0.4f * n1 > 0.12f && u < 0.75f) { kind = 8.0f; } else if (dp < 1.2f && u < 0.10f) { kind = 6.0f; }
} else if (o < 3.5f && sl < 0.8f && u < 0.30f) { kind = u < 0.22f ? 6.0f : 4.0f; }
else if (sl > 0.95f) { if (u < 0.10f) { kind = 6.0f; } }
else if (bog > 0.5f) { kind = u < 0.62f ? 4.0f : (u < 0.70f && n1 > 0.0f ? 9.0f : (u < 0.80f && n1 < 0.0f ? 2.0f : 0.0f)); }
else if (up > -0.2f) { float hs = sstep(-0.25f, 0.2f, n1); kind = u < 0.68f * hs ? 2.0f : (u < 0.68f * hs + 0.12f + 0.45f * (1.0f - hs) ? 3.0f : (u > 0.95f ? 6.0f : 0.0f)); if (up > 2.0f && u < 0.6f && u > 0.2f) { kind = kind > 0.0f ? 6.0f : 0.0f; } }
else {
    float shade = sstep(-0.35f, 0.1f, n1); float wet = sstep(0.32f, 0.5f, m);
    if (u < 0.66f * shade) { kind = wet < 0.5f && n2 > 0.15f ? 2.0f : 1.0f; } else if (u < 0.66f * shade + 0.10f * wet * sstep(-0.1f, 0.2f, n3)) { kind = 5.0f; } else if (u < 0.66f * shade + 0.12f + 0.62f * (1.0f - shade)) { kind = 3.0f; } else if (u > 0.975f) { kind = 6.0f; }
}
` )
}

// What is as big as a man or bigger: boulders, bushes, fallen wood.
@ stand_large GpuKit kit World w Soil so ( Vec V3 ) way f reach f full → Stands {
    ^ ( __stand_low kit w so way 4.0 reach full 300 `wg_large` `
if (o <= 0.0f) {
    // stones lie thick where the water falls
    float dp = LD(wat, k) - y; float wf = 0.0f;
    for (int j = -3; j <= 3; j++) { for (int i = -3; i <= 3; i++) { int e = lk(a + (float)i * gc, b + (float)j * gc); if (LD(wat, e) > LD(land, e)) { float v = fabsf(LD(wat, e) - LD(wat, k)); wf = fmaxf(wf, v < 3.0f ? v : 0.0f); } } }
    float fast = sstep(0.05f, 0.35f, wf); if (dp < 2.2f && u < 0.05f + 0.10f * sstep(0.0f, 0.3f, n1) + 0.70f * fast) { kind = 7.0f; grow = grow * (1.0f - 0.74f * fast) + 0.74f * fast; }
}
else if (u < 0.030f + 0.16f * sstep(0.1f, 0.45f, n3 + 0.4f * n1) + 0.14f * (1.0f - sstep(1.0f, 7.0f, o)) + 0.10f * sstep(0.35f, 0.7f, sl)) { kind = 7.0f; }
else if (sl > 0.8f) { kind = 0.0f; }
else if (up > -0.7f && up < 1.6f) { if (u < 0.55f && u > 0.55f - 0.30f * sstep(-0.1f, 0.3f, n1 + m - 0.35f)) { kind = 11.0f; } else if (u > 0.94f && up < 0.6f) { kind = 10.0f; } }
else if (up <= -0.7f && bog < 0.5f) {
    float light = 1.0f - sstep(-0.3f, 0.1f, n3 + n1); if (u > 0.972f) { kind = 13.0f; } else if (u > 0.955f) { kind = 14.0f; } else if (u > 0.92f - 0.05f * light) { kind = 10.0f; } else if (u > 0.80f && u < 0.80f + 0.16f * light && n2 > 0.0f) { kind = 12.0f; } else if (u > 0.60f && u < 0.60f + 0.35f * (1.0f - sstep(3.0f, 12.0f, o))) { kind = 11.0f; }
}
` )
}
