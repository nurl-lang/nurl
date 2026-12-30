// worldgen/erosion.nu — what wears land down: rivers, slopes that slide, creep, ice
// and running rain.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/float.nu`
$ `grid.nu`
$ `flow.nu`

// One step of the stream-power law, implicit in height (Braun & Willett 2013): each
// place, from the mouths upwards, sinks towards the one it drains to, the faster the
// more land drains through it. `lift` is the uplift of the step, `power` how much
// rivers cut; where less than `least` m² drains through there is none. What lies under water is first filled up by `silt` of its depth.
@ stream_step ( Vec f32 ) land ( Vec f32 ) lift f lift_by Flow w i n f cell f power f least f silt → v {
    : ( Slice f32 ) h ( slice_from_vec [f32] land )
    : ( Slice f32 ) up ( slice_from_vec [f32] lift )
    : ( Slice f32 ) fill ( slice_from_vec [f32] . w fill )
    : ( Slice f32 ) area ( slice_from_vec [f32] . w area )
    : ( Slice i32 ) down ( slice_from_vec [i32] . w down )
    : ( Slice i32 ) order ( slice_from_vec [i32] . w order )
    : i all * n n
    : f straight / power cell
    : f across / straight 1.4142135623730951
    : f none ( float_exp * 0.45 ( float_log ( f_max 1.0 least ) ) )
    : ~ i k 0
    ~ < k all {
        : i c # i ( slice_at [i32] order k )
        : i d # i ( slice_at [i32] down c )
        ? >= d 0 {
            : f hc # f ( slice_at [f32] h c )
            : f u * lift_by # f ( slice_at [f32] up c )
            : f fc # f ( slice_at [f32] fill c )
            : i off - c d
            : b side | | | == off 1 == off -1 == off n == off - 0 n
            // area ^ 0.45
            : f a ( f_max 0.0 - ( float_exp * 0.45 ( float_log # f ( slice_at [f32] area c ) ) ) none )
            : f e * a ? side straight across
            : f hd # f ( slice_at [f32] h d )
            : f was + + hc u * silt - fc hc
            ( slice_put [f32] h c # f32 ? > was hd / + was * e hd + 1.0 e was )
        } {}
        = k + k 1
    }
}

// What is steeper than `steep` (rise over run, a grid too) slides to its neighbours below, and
// everything creeps a little (`creep`, 0 … 0.2: the share of the difference to the mean
// that goes in a round). `lands`: the share of it that comes to rest below; the rest is
// carried off by the rivers. Border places stay.
@ slope_steps GpuKit kit GkBuf h i n f cell GkBuf steep f creep f lands i times → GkBuf {
    : ~ GkBuf a h
    : ~ GkBuf b ( grid_buf kit n )
    : ~ GkBuf other ( grid_buf kit n )
    : String src ( grid_src_h `
float c = at(x, z); if (x == 0 || z == 0 || x == w - 1 || z == w - 1) { ST(out, gid, c); return; }
float cl = (float)cell; float tl = LD(steep, gid) * cl; float s = 0.0f; float m = 0.0f;
for (int j = -1; j <= 1; j++) { for (int i = -1; i <= 1; i++) {
    if (i == 0 && j == 0) { continue; }
    float g = (i != 0 && j != 0) ? 1.4142136f : 1.0f; float d = at(x + i, z + j) - c; m += d / (g * g);
    float lim = tl * g; if (d > lim) { s += (d - lim) / g; } if (d < -lim) { s += (d + lim) / g; }
} }
s = s * 0.11f; m = m * (float)creep * 0.1666f; if (s > 0.0f) { s = s * (float)lands; } if (m > 0.0f) { m = m * (float)lands; } ST(out, gid, c + s + m);
` )
    : ~ i t 0
    ~ < t times {
        : ~ GkCall c ( gk_call_new )
        ( gk_call_dev_in c `h` a ) ( gk_call_dev c `out` b ) ( gk_call_f64 c `cell` cell ) ( gk_call_dev_in c `steep` steep ) ( gk_call_f64 c `creep` creep ) ( gk_call_f64 c `lands` lands )
        : b _r ( grid_run kit c `wg_slope` src n )
        : GkBuf was a
        = a b
        = b ? == t 0 other was
        = t + t 1
    }
    ^ a
}

// Rain that runs over the land as shallow water for `times` steps, takes soil where it
// is fast and leaves it where it is slow (Mei, Decaudin & Hu 2007): gullies on the
// slopes, fans at their feet. `soft`: how easily the land gives.
@ rain_steps GpuKit kit GkBuf h0 i n f cell i times f soft → GkBuf {
    : i all * n n
    : ~ GkBuf h ( grid_buf kit n )
    : b _c ( gk_dbuf_copy kit h h0 )
    : ~ GkBuf h2 ( grid_buf kit n )
    // water, then what it carries
    : ~ GkBuf wa ( grid_up kit ( vec_zeroed [f32] * 2 all ) )
    : ~ GkBuf wb ( gk_dbuf_new kit * 2 all GK_F32 )
    : ~ GkBuf fa ( grid_up kit ( vec_zeroed [f32] * 4 all ) )
    : ~ GkBuf fb ( gk_dbuf_new kit * 4 all GK_F32 )
    : String flux ( grid_src_h `
long long k = gid; float dt = (float)step; float cl = (float)cell; float c = LD(h, k) + LD(wat, 2 * k);
FN(float, lv, int a, int b) { if (a < 0 || b < 0 || a >= w || b >= w) { return -1e9f; } return at(a, b) + LD(wat, 2 * ((long long)b * w + a)); }
vec4 f = LDV4(fin, 4 * k); float g = dt * 9.81f * 0.5f * cl; float o0 = lv(x - 1, z); float o1 = lv(x + 1, z); float o2 = lv(x, z - 1); float o3 = lv(x, z + 1);
o0 = o0 < -1e8f ? c - 0.5f : o0; o1 = o1 < -1e8f ? c - 0.5f : o1; o2 = o2 < -1e8f ? c - 0.5f : o2; o3 = o3 < -1e8f ? c - 0.5f : o3;
float a = fmaxf(0.0f, f.x * 0.985f + g * (c - o0)); float b = fmaxf(0.0f, f.y * 0.985f + g * (c - o1)); float e = fmaxf(0.0f, f.z * 0.985f + g * (c - o2)); float q = fmaxf(0.0f, f.w * 0.985f + g * (c - o3));
float s = (a + b + e + q) * dt; float have = LD(wat, 2 * k) * cl * cl; float m = s > have ? have / fmaxf(s, 1e-12f) : 1.0f;
ST(fo, 4 * k, a * m); ST(fo, 4 * k + 1, b * m); ST(fo, 4 * k + 2, e * m); ST(fo, 4 * k + 3, q * m);
` )
    : String move ( grid_src_h `
long long k = gid; float dt = (float)step; float cl = (float)cell; vec4 f = LDV4(fin, 4 * k);
float l = x > 0 ? LD(fin, 4 * (k - 1) + 1) : 0.0f; float r = x < w - 1 ? LD(fin, 4 * (k + 1)) : 0.0f; float u = z > 0 ? LD(fin, 4 * (k - w) + 3) : 0.0f; float d = z < w - 1 ? LD(fin, 4 * (k + w) + 2) : 0.0f;
FN(float, sedi, int a, int b) { if (a < 0 || b < 0 || a >= w || b >= w) { return 0.0f; } long long q = (long long)b * w + a; return LD(wat, 2 * q + 1) / fmaxf(LD(wat, 2 * q), 1e-4f); }
float d0 = LD(wat, 2 * k); float s0 = LD(wat, 2 * k + 1); float in = l + r + u + d; float ou = f.x + f.y + f.z + f.w; float d1 = fmaxf(0.0f, d0 + dt * (in - ou) / (cl * cl));
// what the water carries goes with it
float cc = s0 / fmaxf(d0, 1e-4f); float s1 = fmaxf(0.0f, s0 + dt * (l * sedi(x - 1, z) + r * sedi(x + 1, z) + u * sedi(x, z - 1) + d * sedi(x, z + 1) - ou * cc) / (cl * cl));
float dm = fmaxf(0.5f * (d0 + d1), 0.004f); float vx = 0.5f * (l - f.x + f.y - r) / (cl * dm); float vz = 0.5f * (u - f.z + f.w - d) / (cl * dm); float v = fminf(sqrtf(vx * vx + vz * vz), 9.0f);
float gx = (at(x + 1, z) - at(x - 1, z)) / (2.0f * cl); float gz = (at(x, z + 1) - at(x, z - 1)) / (2.0f * cl); float sl = sqrtf(gx * gx + gz * gz); sl = sl / sqrtf(1.0f + sl * sl);
float cap = 0.055f * fmaxf(sl, 0.02f) * v * fminf(d1 * 6.0f, 1.0f) * (float)soft; float c = LD(h, k); float mv = 0.0f;
bool rim = x < 2 || z < 2 || x > w - 3 || z > w - 3;
if (cap > s1) { mv = -fminf(0.35f * dt * (cap - s1), 0.12f); } else { mv = 0.30f * dt * (s1 - cap); }
if (rim) { mv = 0.0f; s1 = 0.0f; }
// never below the lowest around, never above the highest: no pits, no pins
float lo = fminf(fminf(at(x - 1, z), at(x + 1, z)), fminf(at(x, z - 1), at(x, z + 1))); float hi = fmaxf(fmaxf(at(x - 1, z), at(x + 1, z)), fmaxf(at(x, z - 1), at(x, z + 1)));
if (mv < 0.0f) { mv = -fminf(-mv, fmaxf(0.0f, c - lo) * 0.45f + 0.004f); } else { mv = fminf(mv, fmaxf(0.0f, hi - c) * 0.45f + 0.002f); }
ST(ho, k, c + mv); ST(wo, 2 * k, d1 * (1.0f - 0.012f * dt) + (float)rain * dt * (0.6f + 0.8f * h01(77u + (unsigned int)(long long)turn, x >> 1, z >> 1))); ST(wo, 2 * k + 1, fmaxf(0.0f, s1 - mv));
` )
    : f dt * 0.12 ( f_min 1.0 / cell 2.0 )
    : f step ( f_max dt * 0.05 cell )
    : ~ i t 0
    ~ < t times {
        : ~ GkCall c ( gk_call_new )
        ( gk_call_dev_in c `h` h ) ( gk_call_dev_in c `wat` wa ) ( gk_call_dev_in c `fin` fa ) ( gk_call_dev c `fo` fb ) ( gk_call_f64 c `step` step ) ( gk_call_f64 c `cell` cell )
        : b _a ( grid_run kit c `wg_flux` flux n )
        : ~ GkCall e ( gk_call_new )
        ( gk_call_dev_in e `h` h ) ( gk_call_dev_in e `wat` wa ) ( gk_call_dev_in e `fin` fb ) ( gk_call_dev e `ho` h2 ) ( gk_call_dev e `wo` wb )
        ( gk_call_f64 e `step` step ) ( gk_call_f64 e `cell` cell ) ( gk_call_f64 e `soft` soft ) ( gk_call_f64 e `rain` ? < * 3 t * 2 times 0.004 0.0 ) ( gk_call_i64 e `turn` t )
        : b _b ( grid_run kit e `wg_carry` move n )
        : GkBuf x h
        = h h2
        = h2 x
        : GkBuf y wa
        = wa wb
        = wb y
        : GkBuf q fa
        = fa fb
        = fb q
        = t + t 1
    }
    ^ h
}
