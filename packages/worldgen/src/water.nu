// worldgen/water.nu — lakes at the brim of the land's hollows, and rivers with a bed of
// their own whose surface is level from bank to bank and falls along its way.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/float.nu`
$ `grid.nu`
$ `flow.nu`
$ `lines.nu`

// `land` with its beds and shores, `water` the height of the surface (under the land
// where it is dry), `lake` the number of the lake at a place (0: none), `levels` and
// `sizes` (m²) by that number, the rivers, and how wet each place is, 0 … 1. `near` is the
// distance to the nearest open water, m, at most 130.
: Waters { ( Vec f32 ) land ( Vec f32 ) water ( Vec i32 ) lake ( Vec f ) levels ( Vec f ) sizes Lines rivers ( Vec f32 ) moist ( Vec f32 ) near }

: Lakes { ( Vec i32 ) lake ( Vec f ) levels ( Vec f ) sizes }

// The hollows that hold a lake; those too small or too shallow are filled up in `land`.
@ __lakes ( Vec f32 ) land Flow w i n f cell f least f shallow → Lakes {
    : i all * n n
    : ( Slice f32 ) h ( slice_from_vec [f32] land )
    : ( Slice f32 ) fill ( slice_from_vec [f32] . w fill )
    : ( Vec i32 ) lakev ( vec_zeroed [i32] all )
    : ( Slice i32 ) lake ( slice_from_vec [i32] lakev )
    : ( Vec f ) levels ( vec_new [f] )
    : ( Vec f ) sizes ( vec_new [f] )
    ( vec_push [f] levels 0.0 )
    ( vec_push [f] sizes 0.0 )
    : ( Vec i ) heap ( vec_new [i] )
    : ~ i k 0
    ~ < k all {
        ? & == ( slice_at [i32] lake k ) # i32 0 > # f ( slice_at [f32] fill k ) # f ( slice_at [f32] h k ) {
            : i id ( vec_len [f] levels )
            : f lv # f ( slice_at [f32] fill k )
            ( vec_clear [i] heap )
            ( vec_push [i] heap k )
            ( slice_put [i32] lake k # i32 id )
            : ~ i at 0
            : ~ f deep 0.0
            ~ < at ( vec_len [i] heap ) {
                : i c ( vec_at [i] heap at )
                = at + at 1
                = deep ( f_max deep - lv # f ( slice_at [f32] h c ) )
                : i x % c n
                : i z / c n
                : ~ i j 0
                ~ < j 9 {
                    : i a + x - % j 3 1
                    : i b + z - / j 3 1
                    ? & & & >= a 0 >= b 0 < a n < b n {
                        : i q + * b n a
                        ? & & == ( slice_at [i32] lake q ) # i32 0 > # f ( slice_at [f32] fill q ) # f ( slice_at [f32] h q ) == # f ( slice_at [f32] fill q ) lv {
                            ( slice_put [i32] lake q # i32 id )
                            ( vec_push [i] heap q )
                        } {}
                    } {}
                    = j + j 1
                }
            }
            : f size * * cell cell # f ( vec_len [i] heap )
            : b keep & >= size least >= deep shallow
            ? keep {
                ( vec_push [f] levels lv )
                ( vec_push [f] sizes size )
            } {
                // (marked, so that it is not looked at again; the mark goes below)
                ~ c heap { ( slice_put [f32] h c # f32 lv ) ( slice_put [i32] lake c # i32 0 ) }
            }
        } {}
        = k + k 1
    }
    ^ @ Lakes { lakev levels sizes }
}

// Heights along the rivers: each point no higher than the one before it, the lakes' own
// on them, and a river that flows into another ends at that one's.
@ __river_levels Lines l Lakes lk Flow w i n f cell → v {
    : i np ( lines_len l )
    : ( Slice i32 ) lake ( slice_from_vec [i32] . lk lake )
    : ( Vec i32 ) whose ( vec_zeroed [i32] * n n )
    : ( Vec i ) place ( vec_with_cap [i] np )
    : ( Vec f ) fixed ( vec_with_cap [f] np )
    : ~ i k 0
    ~ < k np {
        : i q + * n # i ( line_get l k 2 ) # i ( line_get l k 0 )
        ( vec_push [i] place q )
        : i id # i ( slice_at [i32] lake q )
        ( vec_push [f] fixed ? > id 0 ( vec_at [f] . lk levels id ) -1.0e9 )
        = k + k 1
    }
    : i reach # i ( f_max 2.0 / 14.0 cell )
    ( lines_smooth l 0 reach 3 )
    ( lines_smooth l 2 reach 3 )
    // (a fall is spread over a stretch of rapids)
    ( lines_smooth l 1 * 5 reach 2 )
    ( lines_smooth l 3 reach 2 )
    : ~ i from 0
    ~ < from np {
        : i to ( line_end l from )
        // where it ends in another river: that one's place and height
        : i other # i ( vec_at [i32] whose ( vec_at [i] place - to 1 ) )
        : ~ f low -1.0e9
        ? > other 0 {
            = low ( line_get l - other 1 1 )
            : f ex - ( line_get l - other 1 0 ) ( line_get l - to 1 0 )
            : f ez - ( line_get l - other 1 2 ) ( line_get l - to 1 2 )
            : i bend ? < - to from * 4 reach - to from * 4 reach
            : ~ i j 0
            ~ < j bend {
                : f s ( f_smoothstep 0.0 1.0 - 1.0 / # f j # f bend )
                ( line_put l - - to 1 j 0 + ( line_get l - - to 1 j 0 ) * s ex )
                ( line_put l - - to 1 j 2 + ( line_get l - - to 1 j 2 ) * s ez )
                = j + j 1
            }
        } {}
        : ( Vec f ) floor ( vec_zeroed [f] - to from )
        = k - to 1
        ~ >= k from {
            = low ( f_max low ( vec_at [f] fixed k ) )
            ( vec_put [f] floor - k from low )
            = k - k 1
        }
        : ~ f high 1.0e9
        = k from
        ~ < k to {
            : f fx ( vec_at [f] fixed k )
            : f bed - ( line_get l k 1 ) * 0.25 ( float_sqrt ( line_get l k 3 ) )
            : ~ f v ( f_max ( vec_at [f] floor - k from ) ( f_min high bed ) )
            ? > fx -1.0e8 { = v ( f_min high fx ) } {}
            = high v
            ( line_put l k 1 v )
            = k + k 1
        }
        = k from
        ~ < k to {
            : f a ( line_get l ? > k + from 2 - k 2 from 1 )
            : i e ? < + k 2 - to 1 + k 2 - to 1
            : f fall / ( f_max 0.0 - a ( line_get l e 1 ) ) * cell 4.0
            ( line_put l k 5 fall )
            ? == ( vec_at [i32] whose ( vec_at [i] place k ) ) # i32 0 { ( vec_put [i32] whose ( vec_at [i] place k ) # i32 + k 1 ) } {}
            = k + k 1
        }
        = from to
    }
}

// Lakes, rivers, shores and moisture for the land `h0` of n × n places. `wide` is the
// width in metres of a river that drains a square kilometre.
@ water_make GpuKit kit GkBuf h0 i n f cell f wide → Waters {
    : i all * n n
    : ( Vec f32 ) land ( grid_down kit h0 )
    : Flow w ( flow_of land n cell 0 0.0 )
    ^ ( _waters_with kit land w ( __lakes land w n cell 1500.0 1.1 ) n cell wide )
}

// …with lakes that are known. `wide` 0: no rivers.
@ _waters_with GpuKit kit ( Vec f32 ) land Flow w Lakes lk i n f cell f wide → Waters {
    : i all * n n
    // a river shows from about the width of a step of the grid
    : f least ? > wide 0.0 * 1.0e6 ( float_pow / ( f_max 2.2 * 0.95 cell ) wide 2.0 ) 1.0e30
    : ~ Lines l ( lines_of_flow w n cell least . w fill )
    : i np ( lines_len l )
    : ~ i k 0
    ~ < k np {
        : f half * * 0.5 wide ( float_sqrt / ( line_get l k 6 ) 1.0e6 )
        ( line_put l k 3 half )
        ( line_put l k 4 ( f_max 0.45 * 0.42 ( float_pow * 2.0 half 0.72 ) ) )
        = k + k 1
    }
    ( __river_levels l lk w n cell )
    : Near nr ( lines_near kit l n cell T )
    // the lakes' levels, reaching out over the shore
    : ( Vec f32 ) lev ( vec_zeroed [f32] all )
    : ( Slice f32 ) ls ( slice_from_vec [f32] lev )
    : ( Slice i32 ) lake ( slice_from_vec [i32] . lk lake )
    = k 0
    ~ < k all { : i id # i ( slice_at [i32] lake k ) ( slice_put [f32] ls k # f32 ? > id 0 ( vec_at [f] . lk levels id ) -1.0e9 ) = k + k 1 }
    : GkBuf own ( grid_up kit lev )
    : ~ GkBuf a own
    : ~ GkBuf b ( grid_buf kit n )
    : ~ i t 0
    : i spread # i ( f_max 3.0 / 36.0 cell )
    ~ < t spread {
        : ~ GkCall c ( gk_call_new )
        ( gk_call_dev_in c `h` a ) ( gk_call_dev c `out` b )
        : b _r ( grid_run kit c `wg_spread` ( grid_src_h `
float c = at(x, z); if (c < -1e8f) { float m = -1e9f; for (int j = -1; j <= 1; j++) { for (int i = -1; i <= 1; i++) { m = fmaxf(m, at(x + i, z + j)); } } c = m; }
ST(out, gid, c);
` ) n )
        : GkBuf was a
        = a b
        = b ? == t 0 ( grid_buf kit n ) was
        = t + t 1
    }
    : GkBuf dry ( grid_up kit land )
    : GkBuf out ( grid_buf kit n )
    : GkBuf wat ( grid_buf kit n )
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `h` dry ) ( gk_call_dev_in c `own` own ) ( gk_call_dev_in c `lev` a ) ( gk_call_dev_in c `near` . nr near ) ( gk_call_dev_in c `more` . nr more ) ( gk_call_dev c `out` out ) ( gk_call_dev c `wat` wat ) ( gk_call_f64 c `cell` cell )
    : b _r ( grid_run kit c `wg_beds` ( grid_src_h `
float cl = (float)cell; float c = at(x, z); float lv = LD(lev, gid); float ow = LD(own, gid); bool in = ow > -1e8f; float o = -1e9f;
// a shore is flatter than the slope it lies on, above the water and below it
if (lv > -1e8f) { float d = c - lv; float q = 2.0f; d = d * (d * d + 0.3f * q * q) / (d * d + q * q); c = lv + d; }
bool shore = in; if (!in) { for (int j = -1; j <= 1; j++) { for (int i = -1; i <= 1; i++) { int e = x + i; int g = z + j; if (e < 0 || g < 0 || e >= w || g >= w) { continue; } float v = LD(own, (long long)g * w + e); if (v > -1e8f && c >= v - 1e-3f) { shore = true; o = fmaxf(o, v); } } } } else { o = ow; }
vec4 r = LDV4(near, 4 * gid); float hw = r.z; float d = r.x; float deep = r.w;
if (d < 1e8f && !(in && ow - c > 0.4f * deep)) {
    float L = r.y; float t = d / fmaxf(hw, 0.1f);
    if (t < 1.0f) { float bed = L - deep * (1.0f - t * t * t) - 0.06f; c = in ? fminf(c, bed) : bed; o = fmaxf(o, L); }
    else {
        float e = d - hw; float up = L + 0.10f + e * 0.16f + e * e * 0.035f; if (c > up) { float k = 3.0f; c = up + (c - up) * (1.0f - expf(-(c - up) / (30.0f + 2.0f * e))) * sstep(0.0f, 24.0f + 3.0f * hw, e); }
        if (e < 2.2f * cl && !in) { c = fmaxf(c, L + 0.05f + 0.06f * e); o = fmaxf(o, L); }
    }
}
if (o < -1e8f) { o = c - 4.0f; }
ST(out, gid, c); ST(wat, gid, o);
` ) n )
    : GkBuf area ( grid_up kit . w area )
    : ~ GkBuf open ( _near_within kit out wat n cell 130.0 )
    : GkBuf moist ( grid_buf kit n )
    : ~ GkCall m ( gk_call_new )
    ( gk_call_dev_in m `h` out ) ( gk_call_dev_in m `area` ( grid_blur kit area n 6 1.0 ) ) ( gk_call_dev_in m `open` open ) ( gk_call_dev m `out` moist ) ( gk_call_f64 m `cell` cell )
    : b _m ( grid_run kit m `wg_moist` ( grid_src_h `
float cl = (float)cell; int r = (int)fmaxf(1.0f, 8.0f / cl); float gx = (at(x + r, z) - at(x - r, z)) / (2.0f * (float)r * cl); float gz = (at(x, z + r) - at(x, z - r)) / (2.0f * (float)r * cl); float sl = sqrtf(gx * gx + gz * gz);
int q = (int)fmaxf(2.0f, 24.0f / cl); float bow = (at(x + q, z) + at(x - q, z) + at(x, z + q) + at(x, z - q)) * 0.25f - at(x, z);
float t = logf(fmaxf(LD(area, gid), 1.0f) / cl / (sl + 0.025f)); float m = (t - 4.2f) / 7.0f + clamp(bow * 0.10f, -0.22f, 0.22f) - 0.25f * sstep(0.2f, 0.7f, sl);
float s = LD(open, gid); m = fmaxf(m, (1.0f - sstep(0.0f, 18.0f, s)) * (1.0f - sstep(0.1f, 0.5f, sl)) * 0.95f);
ST(out, gid, clamp(m, 0.0f, 1.0f));
` ) n )
    ^ @ Waters { ( grid_down kit out ) ( grid_down kit wat ) . lk lake . lk levels . lk sizes l ( grid_down kit ( grid_blur kit moist n 3 1.0 ) ) ( grid_down kit open ) }
}

// The distance to the nearest place under water, m; `most` where there is none near.
@ _near_within GpuKit kit GkBuf land GkBuf wat i n f cell f most → GkBuf {
    : ~ GkBuf a ( grid_buf kit n )
    : ~ GkBuf b ( grid_buf kit n )
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `h` land ) ( gk_call_dev_in c `wat` wat ) ( gk_call_dev c `out` a ) ( gk_call_f64 c `most` most )
    : b _r ( grid_run kit c `wg_wet` ( grid_src_h `ST(out, gid, LD(wat, gid) > at(x, z) ? 0.0f : (float)most);` ) n )
    : i rounds # i / - most 10.0 cell
    : ~ i t 0
    ~ < t rounds {
        : ~ GkCall e ( gk_call_new )
        ( gk_call_dev_in e `h` a ) ( gk_call_dev e `out` b ) ( gk_call_f64 e `cell` cell )
        : b _s ( grid_run kit e `wg_far` ( grid_src_h `
float c = at(x, z); float cl = (float)cell; for (int j = -1; j <= 1; j++) { for (int i = -1; i <= 1; i++) { float g = (i != 0 && j != 0) ? 1.4142136f : 1.0f; c = fminf(c, at(x + i, z + j) + (i == 0 && j == 0 ? 0.0f : g * cl)); } }
ST(out, gid, c);
` ) n )
        : GkBuf was a
        = a b
        = b was
        = t + t 1
    }
    ^ a
}
