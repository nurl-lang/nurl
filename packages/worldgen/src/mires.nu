// worldgen/mires.nu — mires: shallow waters that grew over with moss, and the low ground round
// them that got wet.
//
// A small or shallow lake fills with peat up to its brim, and what lies little higher turns
// into mire with it. Round some of them the land is a plain as level as the water, a few hundred
// metres across, and only its higher hills still stand out of the peat as islands. What was
// deepest may stay open, and the peat has a face of its own: a net of strings with wet hollows
// and pools between them.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/float.nu`
$ `deps/vmath/src/vmath.nu`
$ `grid.nu`
$ `terrain.nu`
$ `water.nu`
$ `lines.nu`

// How deep water moss grows over in a lake of that size, m: small ones close, large ones get
// a soft shore here and there.
@ __closes Plan p i id f size → f {
    : f u ( rand_u01 + . p seed 4100 id )
    : f small - 1.0 ( f_smoothstep 1.5e4 1.2e5 size )
    ^ * . p mires + * small ? < u 0.72 5.5 0.5 * 0.9 ( rand_u01 + . p seed 4200 id )
}

// How far the plain goes round it, m.
@ __plain Plan p i id f size → f {
    : f u ( rand_u01 + . p seed 4300 id )
    ^ ? | > size 1.5e5 > ( rand_u01 + . p seed 4100 id ) 0.72 0.0 * . p mires ( f_lerp 50.0 340.0 * u u )
}

// The land and its waters `w` with the mires in them.
@ mires_into GpuKit kit Plan p Waters w → Waters {
    : i n . p n
    : f cell ( plan_cell p )
    : ( Vec f ) closes ( vec_with_cap [f] ( vec_len [f] . w sizes ) )
    : ( Vec f ) plains ( vec_with_cap [f] ( vec_len [f] . w sizes ) )
    : ~ i id 0
    ~ s . w sizes { ( vec_push [f] closes ( __closes p id s ) ) ( vec_push [f] plains ( __plain p id s ) ) = id + id 1 }
    : i all * n n
    // whose water each place is nearest to, and how far that is
    : ( Vec f32 ) own ( vec_zeroed [f32] all )
    : ( Vec f32 ) in ( vec_zeroed [f32] all )
    : ( Slice f32 ) os ( slice_from_vec [f32] own )
    : ( Slice f32 ) is ( slice_from_vec [f32] in )
    : ( Slice i32 ) lake ( slice_from_vec [i32] . w lake )
    : ~ i k 0
    ~ < k all {
        : i q # i ( slice_at [i32] lake k )
        ? > q 0 { ( slice_put [f32] os k # f32 q ) ( slice_put [f32] is k # f32 1.0 ) } {}
        = k + k 1
    }
    : GkBuf who ( __outward kit ( grid_up kit own ) n # i / 360.0 cell )
    : GkBuf away ( _near_within kit ( grid_up kit ( vec_zeroed [f32] all ) ) ( grid_up kit in ) n cell 360.0 )
    : GkBuf levels ( __few kit . w levels )
    : GkBuf limits ( __few kit closes )
    : GkBuf reaches ( __few kit plains )
    : GkBuf land ( grid_up kit . w land )
    // where two lakes' plains meet the one goes over into the other
    : GkBuf known ( grid_buf kit n )
    : ~ GkCall kc ( gk_call_new )
    ( gk_call_dev_in kc `h` land ) ( gk_call_dev_in kc `who` who ) ( gk_call_dev_in kc `levels` levels ) ( gk_call_dev kc `out` known )
    : b _k ( grid_run kit kc `wg_known` ( grid_src_h `int id = (int)LD(who, gid); ST(out, gid, id > 0 ? LD(levels, id) : at(x, z));` ) n )
    : GkBuf meets ( grid_blur kit known n 80 1.0 )
    : GkBuf out ( grid_buf kit n )
    : GkBuf wat ( grid_buf kit n )
    : GkBuf moist ( grid_buf kit n )
    : GkBuf broad ( grid_buf kit n )
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `h` land ) ( gk_call_dev_in c `had` ( grid_up kit . w water ) ) ( gk_call_dev_in c `wet` ( grid_up kit . w moist ) ) ( gk_call_dev_in c `who` who ) ( gk_call_dev_in c `levels` levels ) ( gk_call_dev_in c `limits` limits ) ( gk_call_dev_in c `reaches` reaches ) ( gk_call_dev_in c `away` away ) ( gk_call_dev_in c `meets` meets )
    ( gk_call_dev c `out` out ) ( gk_call_dev c `wat` wat ) ( gk_call_dev c `moist` moist ) ( gk_call_dev c `broad` broad ) ( gk_call_f64 c `cell` cell ) ( gk_call_i64 c `seed` . p seed )
    : b _r ( grid_run kit c `wg_mires` ( grid_src_h `
float cl = (float)cell; float px = (float)x * cl; float pz = (float)z * cl; unsigned int s = (unsigned int)(long long)seed * 7919u + 6200u;
float y = at(x, z); float w0 = LD(had, gid); int id = (int)LD(who, gid); float L = id > 0 ? LD(levels, id) : -1e9f; float lm = LD(limits, id); float m0 = LD(wet, gid);
float n1 = fbm(s, px * 0.030f, pz * 0.030f, 3, 0.55f); float n2 = fbm(s + 3u, px * 0.0075f, pz * 0.0075f, 3, 0.55f);
// the plain: what rises less than that over the lake is pressed down to it, rivers with their beds
float flat = 0.0f; float R = LD(reaches, id); float to_lake = LD(away, gid);
if (L > -1e8f && R > 1.0f && w0 < L + 40.0f) {
    L = mix(L, LD(meets, gid), sstep(20.0f, 90.0f, to_lake)); flat = 1.0f - sstep(0.50f, 1.0f, to_lake / R + 0.45f * n2); float isle = 15.0f;
    bool river = w0 > y; float top = river ? w0 : y; float d = top - L; if (d > 0.0f && flat > 0.0f) { float low = 0.045f * fminf(d, isle) + fmaxf(0.0f, d - isle); float to = L + mix(d, low, flat); if (river) { w0 = to; y = to - (top - y); } else { y = to; w0 = w0 - (top - to); } }
}
float c = y; float o = w0; float open = w0; float m = m0;
if (L > -1e8f && fmaxf(lm, flat) > 0.05f && (w0 <= y || w0 < L + 0.05f)) {
    float d = y - L;
    // over the water as deep as it closes, and up the shore as far as the ground stays wet
    float peat = d < 0.0f ? 1.0f - sstep(0.72f * lm, fmaxf(0.05f, lm), -d * (1.0f + 0.5f * n2)) : (1.0f - sstep(0.5f, 1.5f, d * (1.0f + 0.6f * n2))) * fmaxf(flat, fminf(1.0f, lm));
    if (peat > 0.0f) {
        float soft = peat * (1.0f - sstep(0.35f, 1.0f, d));
        // a net of strings, and the hollows in it
        float net = 1.0f - 4.2f * fabsf(n1 + 0.10f); float f = clamp(net, -1.0f, 1.0f) + 0.5f * n2; float pool = sstep(0.55f, 0.95f, -f) * sstep(0.7f, 0.95f, soft) * sstep(-0.25f, 0.10f, n2);
        float to = L + 0.10f + 0.16f * fmaxf(d, 0.0f) + 0.09f * clamp(f, -1.0f, 1.0f) * soft + 0.22f * (1.0f - soft) * fmaxf(0.0f, d) - 0.60f * pool;
        c = mix(y, to, sstep(0.0f, 0.6f, peat)); m = fmaxf(m0, mix(m0, 0.93f - 0.26f * sstep(0.15f, 1.0f, d) - 0.05f * clamp(f, 0.0f, 1.0f), sstep(0.0f, 0.5f, peat)));
        o = peat > 0.4f ? L : w0; open = peat > 0.4f ? c - 4.0f : w0;
    }
}
ST(out, gid, c); ST(wat, gid, o); ST(moist, gid, m); ST(broad, gid, open);
` ) n )
    : ~ Waters o w
    = . o land ( grid_down kit out )
    = . o water ( grid_down kit wat )
    ( __downhill . w rivers . o land . o water n cell )
    = . o moist ( grid_down kit ( grid_blur kit moist n 2 1.0 ) )
    = . o near ( grid_down kit ( _near_within kit out broad n cell 130.0 ) )
    ^ o
}

// Where the plain pressed a river down less than what flows into it, the river is taken down, bed
// and all: no water stands higher than it did upstream.
@ __downhill Lines l ( Vec f32 ) land ( Vec f32 ) water i n f cell → v {
    : ~ f last 1.0e9
    : ~ i k 0
    ~ < k ( lines_len l ) {
        ? & > k 0 == ( vec_at [i] . l line k ) ( vec_at [i] . l line - k 1 ) {} { = last 1.0e9 }
        : i x # i ( f_clamp + 0.5 ( line_get l k 0 ) 0.0 # f - n 1 )
        : i z # i ( f_clamp + 0.5 ( line_get l k 2 ) 0.0 # f - n 1 )
        : f here # f ( vec_at [f32] water + * z n x )
        // (on dry land there is nothing to lower: a mire grew over the brook)
        ? > here # f ( vec_at [f32] land + * z n x ) {
            ? > here + last 0.001 {
                : i r + 1 # i / ( line_get l k 3 ) cell
                : ~ i j 0
                ~ < j * + 1 * 2 r + 1 * 2 r {
                    : i a + x - % j + 1 * 2 r r
                    : i c + z - / j + 1 * 2 r r
                    ? & & & >= a 0 >= c 0 < a n < c n {
                        : i q + * c n a
                        : f high # f ( vec_at [f32] water q )
                        : f bed # f ( vec_at [f32] land q )
                        ? & > high bed > high last { ( vec_put [f32] land q # f32 - bed - high last ) ( vec_put [f32] water q # f32 last ) } {}
                    } {}
                    = j + j 1
                }
            } { = last here }
        } {}
        = k + k 1
    }
}

// So many numbers as they are, for a kernel to look up by lake.
@ __few GpuKit kit ( Vec f ) v → GkBuf {
    : ( Vec f32 ) o ( vec_with_cap [f32] ( vec_len [f] v ) )
    ~ x v { ( vec_push [f32] o # f32 x ) }
    ^ ( grid_up kit o )
}

// The largest number within `far` places, growing outwards from where there is one.
@ __outward GpuKit kit GkBuf from i n i far → GkBuf {
    : ~ GkBuf a from
    : ~ GkBuf b ( grid_buf kit n )
    : ~ GkBuf other ( grid_buf kit n )
    : ~ i t 0
    ~ < t far {
        : ~ GkCall c ( gk_call_new )
        ( gk_call_dev_in c `h` a ) ( gk_call_dev c `out` b )
        : b _r ( grid_run kit c `wg_outward` ( grid_src_h `
float c = at(x, z); if (c == 0.0f) { float m = c; for (int j = -1; j <= 1; j++) { for (int i = -1; i <= 1; i++) { m = fmaxf(m, at(x + i, z + j)); } } c = m; }
ST(out, gid, c);
` ) n )
        : GkBuf was a
        = a b
        = b ? == t 0 other was
        = t + t 1
    }
    ^ a
}
