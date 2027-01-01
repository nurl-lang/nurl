// worldgen/terrain.nu — the land: raised by slow folds, cut by rivers, ground by ice,
// washed by rain.

$ `stdlib/core/vec.nu`
$ `stdlib/std/float.nu`
$ `grid.nu`
$ `flow.nu`
$ `erosion.nu`
$ `lines.nu`

// What land is wished for. Lengths in metres.
: Plan {
    i seed
    i n  // places a side: 512, 1024, 2048 or 4096
    f size  // of the square, a side
    f relief  // from the valleys to the summits
    f peaks  // 0: worn fells, 1: sharp mountains
    f ice  // 0 … 1: how much glaciers dug
    f hills  // height of the small hills and hollows of the lowland
    f rivers  // how wide a river of a square kilometre is
    f snow  // height above which snow stays; above `relief`: none
    f trees  // height of the tree line
    f autumn  // 0: summer, 1: the birches are yellow and the ground is red
    f mires  // 0: none, 1: as many as in the north, where small waters grew over
}

@ plan_new i seed → Plan { ^ @ Plan { seed 4096 8192.0 900.0 0.45 0.75 9.0 5.0 760.0 420.0 0.0 0.0 } }

@ plan_cell Plan p → f { ^ / . p size # f - . p n 1 }

// The uplift of every place, 0 … 1, and how land outside the square goes on: both are
// written for places in metres from the middle of the square.
@ _lift_src → s {
    ^ `
FN(float, lift, float px, float pz) {
    float u = px * 0.00022f; float v = pz * 0.00022f; unsigned int s = (unsigned int)(long long)seed * 7919u;
    float a = u + 0.42f * fbm(s + 11u, u * 0.9f, v * 0.9f, 4, 0.5f); float b = v + 0.42f * fbm(s + 23u, u * 0.9f + 5.0f, v * 0.9f, 4, 0.5f);
    float mass = sstep(-0.16f, 0.42f, fbm(s + 31u, a * 0.62f + 0.3f, b * 0.62f, 3, 0.5f));
    float r = ridge(s + 41u, a * 1.15f, b * 1.15f, 4); float low = 0.5f + 0.5f * fbm(s + 53u, u * 1.7f, v * 1.7f, 4, 0.5f);
    return clamp((0.02f + 0.07f * low + mass * (0.16f + 0.95f * r * sqrtf(r))) * (1.0f + 0.55f * fbm(s + 71u, px * 0.0035f, pz * 0.0035f, 4, 0.6f)), 0.005f, 1.3f);
}
FN(float, sill, float px, float pz) { unsigned int s = (unsigned int)(long long)seed * 7919u; return 0.02f + 0.07f * (0.5f + 0.5f * fbm(s + 61u, px * 0.0003f, pz * 0.0003f, 3, 0.5f)); }
`
}

@ __world_src s body → String {
    : ~ String o ( string_from ( grid_head ) )
    ( string_push_str o ( _lift_src ) )
    ( string_push_str o `float cl = (float)cell; float px = ((float)x - 0.5f * (float)(w - 1)) * cl; float pz = ((float)z - 0.5f * (float)(w - 1)) * cl;
` )
    ( string_push_str o body )
    ^ o
}

@ __lift GpuKit kit Plan p i n → GkBuf {
    : GkBuf out ( grid_buf kit n )
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev c `out` out ) ( gk_call_i64 c `seed` . p seed ) ( gk_call_f64 c `cell` / . p size # f - n 1 )
    : b _r ( grid_run kit c `wg_lift` ( __world_src `ST(out, gid, lift(px, pz));` ) n )
    ^ out
}

// Rivers and slopes at work for `rounds`, on a grid of n × n. Slopes stand the steeper
// the faster the land rises; `least` is how much land feeds the smallest stream, m².
@ __carve GpuKit kit Plan p GkBuf h0 GkBuf rise f lift_by i n i rounds f power f least i slides → GkBuf {
    : f cell / . p size # f - n 1
    : ( Vec f32 ) lift ( grid_down kit rise )
    : GkBuf steep ( grid_buf kit n )
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `h` rise ) ( gk_call_dev c `out` steep ) ( gk_call_f64 c `peaks` . p peaks )
    : b _r ( grid_run kit c `wg_steep` ( grid_src_h `float u = at(x, z); ST(out, gid, 0.07f + (0.32f + 0.55f * (float)peaks) * powf(u, 0.8f));` ) n )
    : ~ GkBuf h h0
    : ~ i t 0
    ~ < t rounds {
        : ( Vec f32 ) land ( grid_down kit h )
        : Flow w ( flow_of land n cell + . p seed n 0.5 )
        ( stream_step land lift lift_by w n cell power least 1.0 )
        = h ( slope_steps kit ( grid_up kit land ) n cell steep - 0.5 * 0.4 . p peaks 0.0 slides )
        = t + t 1
    }
    ^ h
}

// Scales the heights, the lowest to 0 and all but the highest places under `relief`;
// gives by how much.
@ __relief GpuKit kit GkBuf h f relief → f {
    : ( Vec f32 ) v ( grid_down kit h )
    : RowSpan s ( grid_span v 0.998 )
    : f k / relief ( f_max 1.0 - . s at . s lo )
    : ( Slice f32 ) vs ( slice_from_vec [f32] v )
    : ~ i j 0
    ~ < j ( slice_len [f32] vs ) { ( slice_put [f32] vs j # f32 * k - # f ( slice_at [f32] vs j ) . s lo ) = j + j 1 }
    : b _u ( gk_dbuf_upload_bytes kit h ( gpu_bytes_f32 vs ) )
    ^ k
}

// The land after rivers alone, on its own grid.
@ land_by_rivers GpuKit kit Plan p → GkBuf {
    : f power 1.0
    : ~ i m 512
    : ~ GkBuf h ( grid_buf kit m )
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev c `out` h ) ( gk_call_i64 c `seed` . p seed ) ( gk_call_f64 c `cell` / . p size # f - m 1 )
    : b _r ( grid_run kit c `wg_base` ( __world_src `
float e = lift(px, pz); bool rim = x == 0 || z == 0 || x == w - 1 || z == w - 1;
ST(out, gid, rim ? sill(px, pz) * 600.0f : (sill(px, pz) + 0.3f * e) * 600.0f + 14.0f * fbm(5u + (unsigned int)(long long)seed, px * 0.004f, pz * 0.004f, 5, 0.6f));
` ) m )
    = h ( __carve kit p h ( __lift kit p m ) 45.0 m 60 power 20000.0 60 )
    // how high it has become says how fast it has to rise for the relief that is wished
    : f k ( __relief kit h . p relief )
    ~ & < m . p n < m 2048 {
        : i m2 * m 2
        = h ( grid_resize kit h m m2 )
        = m m2
        = h ( __carve kit p h ( __lift kit p m ) * k 16.0 m ? == m 1024 12 5 power ? == m 1024 8000.0 3000.0 40 )
    }
    : f _k ( __relief kit h . p relief )
    ^ ? == m . p n h ( grid_resize kit h m . p n )
}

// Ice in the valleys: their sides steep, their floors broad and flat, with basins that
// become long lakes.
@ land_by_ice GpuKit kit Plan p GkBuf h i n → GkBuf {
    : f cell / . p size # f - n 1
    : f km2 1.0e6
    : ( Vec f32 ) land ( grid_down kit h )
    : Flow w ( flow_of land n cell . p seed 0.4 )
    : ~ Lines l ( lines_of_flow w n cell * 1.1 km2 . w fill )
    : i reach # i / 60.0 cell
    ( lines_smooth l 0 reach 3 )
    ( lines_smooth l 2 reach 3 )
    ( lines_smooth l 1 * 2 reach 2 )
    : i np ( lines_len l )
    : ~ i k 0
    ~ < k np {
        : f a / ( line_get l k 6 ) km2
        : f x * cell ( line_get l k 0 )
        : f z * cell ( line_get l k 2 )
        : f grow ( f_smoothstep 1.0 3.5 a )
        ( line_put l k 3 * + 60.0 * 95.0 ( float_pow a 0.36 ) + 1.0 * 0.45 ( fbm3 + 7 . p seed @ V3 { * x 0.0016 0.0 * z 0.0016 } 3 2.0 0.5 ) )
        : f rim ( f_smoothstep 250.0 900.0 ( f_min ( f_min x - . p size x ) ( f_min z - . p size z ) ) )
        : f basin ( f_smoothstep -0.05 0.4 ( fbm3 + 19 . p seed @ V3 { * x 0.0011 3.0 * z 0.0011 } 2 2.0 0.5 ) )
        ( line_put l k 4 * * . p ice rim * grow + 3.0 * 48.0 basin )
        = k + k 1
    }
    ( lines_smooth l 3 reach 1 )
    ( lines_smooth l 4 reach 2 )
    : Near nr ( lines_near kit l n cell T )
    : GkBuf out ( grid_buf kit n )
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `h` h ) ( gk_call_dev_in c `near` . nr near ) ( gk_call_dev_in c `more` . nr more ) ( gk_call_dev c `out` out ) ( gk_call_f64 c `ice` . p ice )
    : b _r ( grid_run kit c `wg_ice` ( grid_src_h `
float c = at(x, z); vec4 q = LDV4(near, 4 * gid); float dig = LD(more, 4 * gid); if (q.x > 1e8f) { ST(out, gid, c); return; }
float t = q.x / fmaxf(q.z, 1.0f); float base = q.y - dig; float wall = base + q.z * (t < 1.1f ? 0.30f * t * t : 0.363f + 0.66f * (t - 1.1f)) + dig * sstep(0.35f, 1.25f, t);
// what stands above the trough's wall goes, softly; the narrow foot of the old valley fills
float k = 14.0f; float e = clamp(0.5f + 0.5f * (wall - c) / k, 0.0f, 1.0f); float cut = mix(wall, c, e) - k * e * (1.0f - e);
float low = base + (c - base) * 0.12f; float flat_ = 1.0f - sstep(0.25f, 0.8f, t); if (cut < base) { cut = mix(cut, low, flat_); }
ST(out, gid, mix(c, cut, (float)ice * (1.0f - sstep(2.2f, 3.0f, t))));
` ) n )
    ^ out
}

// What a grid this fine shows that the rivers' did not: hills and hollows of the lowland,
// knolls everywhere.
@ land_hills GpuKit kit Plan p GkBuf h i n → GkBuf {
    : GkBuf out ( grid_buf kit n )
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `h` h ) ( gk_call_dev c `out` out ) ( gk_call_i64 c `seed` . p seed ) ( gk_call_f64 c `cell` / . p size # f - n 1 ) ( gk_call_f64 c `hills` . p hills )
    : b _r ( grid_run kit c `wg_hills` ( grid_src_h `
float cl = (float)cell; float px = (float)x * cl; float pz = (float)z * cl; unsigned int s = (unsigned int)(long long)seed * 7919u + 1000u;
int r = (int)fmaxf(1.0f, 14.0f / cl); float gx = (at(x + r, z) - at(x - r, z)) / (2.0f * (float)r * cl); float gz = (at(x, z + r) - at(x, z - r)) / (2.0f * (float)r * cl); float sl = sqrtf(gx * gx + gz * gz);
float edge = fminf(fminf(px, pz), fminf((float)(w - 1) * cl - px, (float)(w - 1) * cl - pz)); float in = sstep(40.0f, 500.0f, edge);
float low = 1.0f - sstep(0.10f, 0.34f, sl); float wx = px + 40.0f * fbm(s, px * 0.006f, pz * 0.006f, 3, 0.5f); float wz = pz + 40.0f * fbm(s + 9u, px * 0.006f, pz * 0.006f, 3, 0.5f);
float a = fbm(s + 17u, wx * 0.0042f, wz * 0.0042f, 3, 0.45f) + 0.35f * fbm(s + 29u, wx * 0.013f, wz * 0.013f, 3, 0.5f);
float knoll = fbm(s + 53u, px * 0.045f, pz * 0.045f, 4, 0.55f);
ST(out, gid, at(x, z) + in * (low * a * (float)hills * 1.5f + knoll * (0.55f + 0.5f * sstep(0.2f, 0.5f, sl))));
` ) n )
    ^ out
}

// Rock where it is steep: benches with walls between them, split by clefts, and blocks.
@ land_crags GpuKit kit Plan p GkBuf h i n → GkBuf {
    : GkBuf out ( grid_buf kit n )
    : GkBuf broad ( grid_blur kit h n # i ( f_max 3.0 / 60.0 / . p size # f n ) 1.0 )
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `h` h ) ( gk_call_dev_in c `broad` broad ) ( gk_call_dev c `out` out ) ( gk_call_i64 c `seed` . p seed ) ( gk_call_f64 c `cell` / . p size # f - n 1 )
    : b _r ( grid_run kit c `wg_crags` ( grid_src_h `
float cl = (float)cell; float px = (float)x * cl; float pz = (float)z * cl; unsigned int s = (unsigned int)(long long)seed * 7919u + 2000u; float y = at(x, z);
int r = (int)fmaxf(1.0f, 12.0f / cl); FN(float, br, int a, int b) { a = a < 0 ? 0 : (a >= w ? w - 1 : a); b = b < 0 ? 0 : (b >= w ? w - 1 : b); return LD(broad, b * w + a); }
float gx = (br(x + r, z) - br(x - r, z)) / (2.0f * (float)r * cl); float gz = (br(x, z + r) - br(x, z - r)) / (2.0f * (float)r * cl); float sl = sqrtf(gx * gx + gz * gz);
float hard = sstep(0.42f, 0.70f, sl + 0.22f * fbm(s, px * 0.004f, pz * 0.004f, 3, 0.5f)); if (hard <= 0.0f) { ST(out, gid, y); return; }
// the layers lie askew, thick and thin
float tilt = 0.10f * (px * 0.8f + pz * 0.6f) + 26.0f * fbm(s + 3u, px * 0.003f, pz * 0.003f, 4, 0.5f) + 5.0f * fbm(s + 5u, px * 0.03f, pz * 0.03f, 3, 0.5f);
float d = 0.0f;
{ float th = 34.0f; float q = (y + tilt) / th; float f = q - floorf(q); float m = h01(s + 60u, (int)floorf(q), 0); float st = sstep(0.42f - 0.2f * m, 0.98f, f) ; d += (st - f) * th * (0.7f + 0.5f * m); }
{ float th = 11.0f; float q = (y + tilt * 1.3f) / th; float f = q - floorf(q); float m = h01(s + 61u, (int)floorf(q), 0); d += (sstep(0.35f, 0.95f, f) - f) * th * 1.0f * m; }
// clefts
float wob = 30.0f * fbm(s + 7u, px * 0.008f, pz * 0.008f, 3, 0.5f);
float c1 = 1.0f - fabsf(gn(s + 11u, (px + wob) * 0.018f, (pz - wob) * 0.018f)) * 2.2f; float c2 = 1.0f - fabsf(gn(s + 13u, (px - wob) * 0.047f, (pz + wob) * 0.047f)) * 2.4f;
d -= 17.0f * powf(fmaxf(c1, 0.0f), 3.0f) + 6.5f * powf(fmaxf(c2, 0.0f), 2.5f);
d += 20.0f * (ridge(s + 17u, px * 0.009f, pz * 0.009f, 6) - 0.4f) + 4.0f * fbm(s + 19u, px * 0.07f, pz * 0.07f, 3, 0.7f);
ST(out, gid, y + hard * d);
` ) n )
    ^ out
}

// The whole of it, dry, on the plan's grid.
@ land_make GpuKit kit Plan p → GkBuf {
    : ~ Plan q p
    ? > . p n 2048 { = . q n 2048 } {}
    : i m . q n
    : f cell / . p size # f - m 1
    : ~ GkBuf h ( land_by_rivers kit q )
    ? > . p ice 0.0 { = h ( land_by_ice kit p h m ) } {}
    = h ( land_hills kit p h m )
    = h ( rain_steps kit h m cell 260 1.0 )
    : i n . p n
    ? > n m { = h ( grid_resize kit h m n ) } {}
    = h ( land_crags kit p h n )
    // walls stand, but not for ever: what is steeper than they can be falls
    : GkBuf steep ( grid_buf kit n )
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev c `out` steep ) ( gk_call_f64 c `peaks` . p peaks )
    : b _r ( grid_run kit c `wg_talus` ( grid_src `ST(out, gid, 2.4f + 1.2f * (float)peaks);` ) n )
    ^ ( slope_steps kit h n ( plan_cell p ) steep 0.01 1.0 6 )
}
