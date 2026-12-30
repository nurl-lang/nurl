// worldgen/cover.nu — what the ground is covered with: rock, forest floor, heath, and
// snow or sand, from slope, height, wetness and the shape of the land.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/float.nu`
$ `deps/scene3d/src/scene.nu`
$ `grid.nu`
$ `terrain.nu`
$ `water.nu`
$ `skin.nu`

// The numbers of the four layers.
: i ROCK 0

: i FLOOR 1

: i HEATH 2

: i SNOW 3

// Is the fourth layer snow (else sand)?
@ plan_snowy Plan p → b { ^ < . p snow . p relief }

@ _mix3 V3 a V3 b f t → V3 { ^ ( v3_lerp a b ( f_clamp t 0.0 1.0 ) ) }

// The four materials into the scene; their numbers in the order of the layers.
@ cover_materials inout Scene sc GpuKit kit Plan p → ( Vec i ) {
    : f a . p autumn
    : ( Vec i ) out ( vec_new [i] )
    : ~ Material rock ( material_new `rock` ( v3 0.165 0.158 0.150 ) 0.0 0.82 )
    = . rock base_tex ( skin_ref ( scene_texture sc ( skin_texture kit `rock` ROCK . p seed ) ) 46.0 )
    ( vec_push [i] out ( scene_material sc rock ) )
    : ~ Material wood ( material_new `forest floor` ( _mix3 ( v3 0.066 0.066 0.050 ) ( v3 0.115 0.072 0.052 ) a ) 0.0 0.95 )
    = . wood base_tex ( skin_ref ( scene_texture sc ( skin_texture kit `floor` FLOOR . p seed ) ) 19.0 )
    ( vec_push [i] out ( scene_material sc wood ) )
    : ~ Material heath ( material_new `heath` ( _mix3 ( v3 0.098 0.105 0.058 ) ( v3 0.20 0.092 0.050 ) a ) 0.0 0.95 )
    = . heath base_tex ( skin_ref ( scene_texture sc ( skin_texture kit `heath` HEATH . p seed ) ) 23.0 )
    ( vec_push [i] out ( scene_material sc heath ) )
    ( vec_push [i] out ( scene_material sc ? ( plan_snowy p ) ( material_new `snow` ( v3 0.82 0.86 0.92 ) 0.0 0.55 ) ( material_new `sand` ( v3 0.26 0.22 0.165 ) 0.0 0.9 ) ) )
    ^ out
}

// Four bytes a place, how much of each layer is there.
@ cover_make GpuKit kit Plan p Waters w → ( Vec u ) {
    : i n . p n
    : i all * n n
    : GkBuf out ( gk_dbuf_new kit * 4 all GK_F32 )
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `h` ( grid_up kit . w land ) ) ( gk_call_dev_in c `moist` ( grid_up kit . w moist ) ) ( gk_call_dev_in c `open` ( grid_up kit . w near ) ) ( gk_call_dev c `out` out )
    ( gk_call_f64 c `cell` ( plan_cell p ) ) ( gk_call_i64 c `seed` . p seed ) ( gk_call_f64 c `trees` . p trees ) ( gk_call_f64 c `snow` ? ( plan_snowy p ) . p snow 1.0e6 )
    : b _r ( grid_run kit c `wg_cover` ( grid_src_h `
float cl = (float)cell; float px = (float)x * cl; float pz = (float)z * cl; unsigned int s = (unsigned int)(long long)seed * 7919u + 3000u; float y = at(x, z);
int r = (int)fmaxf(1.0f, 5.0f / cl); float gx = (at(x + r, z) - at(x - r, z)) / (2.0f * (float)r * cl); float gz = (at(x, z + r) - at(x, z - r)) / (2.0f * (float)r * cl); float sl = sqrtf(gx * gx + gz * gz);
int q = (int)fmaxf(2.0f, 20.0f / cl); float bow = (at(x + q, z) + at(x - q, z) + at(x, z + q) + at(x, z - q)) * 0.25f - y;
float n1 = fbm(s, px * 0.02f, pz * 0.02f, 5, 0.6f); float n2 = fbm(s + 7u, px * 0.004f, pz * 0.004f, 4, 0.55f); float n3 = fbm(s + 13u, px * 0.11f, pz * 0.11f, 3, 0.6f);
float m = LD(moist, gid); float wd = LD(open, gid); float hi_ = y - (float)trees - 90.0f * n2;
// bare rock: where it is steep, on the high tops, at the water's edge
float rock = sstep(0.56f, 0.84f, sl + 0.30f * n1 + 0.16f * n3 - 0.15f * m); float top = sstep(180.0f, 520.0f, hi_) * sstep(-0.25f, 0.45f, n1 * 0.8f + n3 * 0.6f - bow * 0.12f); rock = fmaxf(rock, top * 0.92f);
rock = fmaxf(rock, (1.0f - sstep(1.0f, 5.0f + 4.0f * n1, wd)) * sstep(-0.35f, 0.25f, n1 + n3));
float white = 0.0f; float sand = 0.0f;
if ((float)snow < 1e5f) { white = sstep(-60.0f, 220.0f, y - (float)snow + 130.0f * n2 + bow * 16.0f - 60.0f * gz) * (1.0f - sstep(0.75f, 1.15f, sl + 0.15f * n3)); white = sstep(0.35f, 0.62f, white + 0.28f * n1 + 0.16f * n3); }
else { sand = (1.0f - sstep(2.0f, 9.0f, wd + 5.0f * n1)) * (1.0f - sstep(0.12f, 0.3f, sl)) * sstep(-0.1f, 0.3f, n2); }
// the forest's floor under the trees, heath above them, grass where it is wet and flat
float heath = sstep(-70.0f, 40.0f, hi_ + 60.0f * n1); heath = fmaxf(heath, sstep(0.62f, 0.8f, m) * (1.0f - sstep(0.08f, 0.22f, sl))); heath = fmaxf(heath, 0.75f * sstep(0.12f, 0.5f, n1 + 0.4f * n2));
float a = white; float left = 1.0f - white; float b = left * fmaxf(sand, 0.0f); left = left - b; float e = left * rock; left = left - e; float g = left * heath; left = left - g;
ST(out, 4 * gid, e); ST(out, 4 * gid + 1, left); ST(out, 4 * gid + 2, g); ST(out, 4 * gid + 3, a + b);
` ) n )
    : ( Vec f32 ) v ( grid_down kit out )
    : ( Slice f32 ) vs ( slice_from_vec [f32] v )
    : ( Vec u ) k4 ( vec_zeroed [u] * 4 all )
    : ( Slice u ) ks ( slice_from_vec [u] k4 )
    : ~ i k 0
    ~ < k * 4 all { ( slice_put [u] ks k # u # i + 0.5 * 255.0 ( f_clamp # f ( slice_at [f32] vs k ) 0.0 1.0 ) ) = k + k 1 }
    ^ k4
}
