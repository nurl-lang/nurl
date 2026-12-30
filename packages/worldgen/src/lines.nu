// worldgen/lines.nu — lines over the land (valleys, rivers) as points a step apart, and
// the distance to the nearest of them for every place.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/float.nu`
$ `deps/vmath/src/vmath.nu`
$ `deps/scene3d/src/scene.nu`
$ `grid.nu`
$ `flow.nu`

// Points in grid steps: x, z, the height there, half the width in metres, the depth, and
// how fast it falls (rise over run). Points of one line follow each other from its spring
// to its mouth; `line` is the number of the line each is of.
: Lines { ( Vec f32 ) p ( Vec i ) line }

: i LINE_WORDS 8

@ lines_new → Lines { ^ @ Lines { ( vec_new [f32] ) ( vec_new [i] ) } }

@ lines_len Lines l → i { ^ ( vec_len [i] . l line ) }

@ line_get Lines l i k i c → f { ^ # f ( vec_at [f32] . l p + * LINE_WORDS k c ) }

@ line_put Lines l i k i c f x → v { ( vec_put [f32] . l p + * LINE_WORDS k c # f32 x ) }

@ line_push inout Lines l i id f x f z f h f half f deep f area → v {
    ( push3 . l p @ V3 { x h z } )
    ( push3 . l p @ V3 { half deep 0.0 } )
    ( push2 . l p area # f id )
    ( vec_push [i] . l line id )
}

// The lines of all places that more than `least` m² drain through: each from its head to
// where it meets one that is already there, or the border. The longest come first.
@ lines_of_flow Flow w i n f cell f least ( Vec f32 ) level → Lines {
    : ~ Lines out ( lines_new )
    : i all * n n
    : ( Slice f32 ) area ( slice_from_vec [f32] . w area )
    : ( Slice i32 ) down ( slice_from_vec [i32] . w down )
    : ( Slice i32 ) order ( slice_from_vec [i32] . w order )
    : ( Slice f32 ) lv ( slice_from_vec [f32] level )
    // for each place the neighbour above it that brings most
    : ( Vec i32 ) upv ( vec_zeroed [i32] all )
    : ( Slice i32 ) up ( slice_from_vec [i32] upv )
    : ~ i k 0
    ~ < k all {
        : i d # i ( slice_at [i32] down k )
        ? & >= d 0 >= # f ( slice_at [f32] area k ) least {
            : i u # i ( slice_at [i32] up d )
            ? | == u 0 > # f ( slice_at [f32] area k ) # f ( slice_at [f32] area - u 1 ) { ( slice_put [i32] up d # i32 + k 1 ) } {}
        } {}
        = k + k 1
    }
    : ~ i id 0
    // from the mouths: a place whose down is not reached through it begins a line
    = k 0
    ~ < k all {
        : i c # i ( slice_at [i32] order k )
        = k + k 1
        ? < # f ( slice_at [f32] area c ) least { continue } {}
        : i d # i ( slice_at [i32] down c )
        : b mouth | < d 0 != ( slice_at [i32] up d ) # i32 + c 1
        ? mouth {} { continue }
        : ( Vec i ) path ( vec_new [i] )
        ? >= d 0 { ( vec_push [i] path d ) } {}
        : ~ i at c
        ~ >= at 0 { ( vec_push [i] path at ) = at - # i ( slice_at [i32] up at ) 1 }
        : i m ( vec_len [i] path )
        ? < m 12 { continue } {}
        : ~ i j - m 1
        ~ >= j 0 {
            : i q ( vec_at [i] path j )
            ( line_push out id # f % q n # f / q n # f ( slice_at [f32] lv q ) 0.0 0.0 # f ( slice_at [f32] area q ) )
            = j - j 1
        }
        = id + id 1
    }
    ^ out
}

// The first point behind the line that starts at `from`.
@ line_end Lines l i from → i {
    : i id ( vec_at [i] . l line from )
    : ~ i k from
    ~ & < k ( lines_len l ) == ( vec_at [i] . l line k ) id { = k + k 1 }
    ^ k
}

// Number `c` of every point becomes the mean over `reach` points to both sides, `times`
// over; the ends stay where they are.
@ lines_smooth Lines l i c i reach i times → v {
    : i n ( lines_len l )
    : ( Slice f32 ) p ( slice_from_vec [f32] . l p )
    : ~ i t 0
    ~ < t times {
        : ( Vec f ) sum ( vec_zeroed [f] + n 1 )
        : ( Slice f ) s ( slice_from_vec [f] sum )
        : ~ i k 0
        ~ < k n { ( slice_put [f] s + k 1 + ( slice_at [f] s k ) # f ( slice_at [f32] p + * LINE_WORDS k c ) ) = k + k 1 }
        : ~ i from 0
        ~ < from n {
            : i to ( line_end l from )
            = k from
            ~ < k to {
                : i a - k from
                : i b - - to 1 k
                : i r ? < a b ? < a reach a reach ? < b reach b reach
                ( slice_put [f32] p + * LINE_WORDS k c # f32 / - ( slice_at [f] s + + k r 1 ) ( slice_at [f] s - k r ) # f + 1 * 2 r )
                = k + k 1
            }
            = from to
        }
        = t + t 1
    }
}

// How near the lines are. `near` has four numbers a place: the distance to the nearest
// line in metres (1e9 where none is within reach), and that line's height, half width and
// depth there; `more` its fall and the number of the nearest point.
: Near { GkBuf near GkBuf more }

// The nearest is meant in half widths where `by_width`, so that a wide river is not cut
// by a narrow one beside it.
@ lines_near GpuKit kit Lines l i n f cell b by_width → Near {
    : i all * n n
    : i np ( lines_len l )
    : GkBuf near ( gk_dbuf_new kit * 4 all GK_F32 )
    : GkBuf more ( gk_dbuf_new kit * 4 all GK_F32 )
    : ( Vec f32 ) seedv ( vec_zeroed [f32] all )
    : ( Slice f32 ) sd ( slice_from_vec [f32] seedv )
    : ~ i k 0
    ~ < k np {
        : i x # i ( float_round ( f_clamp ( line_get l k 0 ) 0.0 # f - n 1 ) )
        : i z # i ( float_round ( f_clamp ( line_get l k 2 ) 0.0 # f - n 1 ) )
        : i q + * z n x
        : i was - # i ( slice_at [f32] sd q ) 1
        ? | < was 0 > ( line_get l k 3 ) ( line_get l was 3 ) { ( slice_put [f32] sd q # f32 + k 1 ) } {}
        = k + k 1
    }
    : ~ GkBuf a ( grid_up kit seedv )
    : ~ GkBuf b ( grid_buf kit n )
    : GkBuf pts ( grid_up kit ? == np 0 ( vec_zeroed [f32] 8 ) . l p )
    : f byw ? by_width 1.0 0.0
    : String jump ( grid_src `
float best = 1e30f; float id = 0.0f; int s = (int)stride; float cl = (float)cell;
for (int j = -1; j <= 1; j++) { for (int i = -1; i <= 1; i++) {
    int a = x + i * s; int b = z + j * s; if (a < 0 || b < 0 || a >= w || b >= w) { continue; }
    float q = LD(h, (long long)b * w + a); if (q <= 0.0f) { continue; }
    long long e = ((long long)q - 1) * 8; float dx = (LD(pts, e) - (float)x) * cl; float dz = (LD(pts, e + 2) - (float)z) * cl; float d = sqrtf(dx * dx + dz * dz);
    if ((float)byw > 0.0f) { d = d / fmaxf(LD(pts, e + 3), 0.01f); }
    if (d < best) { best = d; id = q; }
} }
ST(out, gid, id);
` )
    : ~ i s / n 2
    ~ > np 0 {
        : ~ GkCall c ( gk_call_new )
        ( gk_call_dev_in c `h` a ) ( gk_call_dev_in c `pts` pts ) ( gk_call_dev c `out` b ) ( gk_call_i64 c `stride` s ) ( gk_call_f64 c `cell` cell ) ( gk_call_f64 c `byw` byw )
        : b _r ( grid_run kit c `wg_jump` jump n )
        : GkBuf was a
        = a b
        = b was
        ? <= s 1 { break } {}
        = s / s 2
    }
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `h` a ) ( gk_call_dev_in c `pts` pts ) ( gk_call_dev c `near` near ) ( gk_call_dev c `more` more ) ( gk_call_i64 c `np` np ) ( gk_call_f64 c `cell` cell )
    : b _r ( grid_run kit c `wg_near` ( grid_src `
float q = np > 0 ? LD(h, gid) : 0.0f; float bd = 1e9f; vec4 r = vec4(0.0f); vec4 mo = vec4(0.0f); float cl = (float)cell;
if (q > 0.0f) {
    long long e = (long long)q - 1; float line = LD(pts, e * 8 + 7);
    // the pieces of the line around the nearest point
    for (int j = -4; j < 4; j++) {
        long long a = e + j; if (a < 0 || a + 1 >= np) { continue; }
        vec4 p0 = LDV4(pts, a * 8); vec4 p1 = LDV4(pts, a * 8 + 8); vec4 q0 = LDV4(pts, a * 8 + 4); vec4 q1 = LDV4(pts, a * 8 + 12);
        if (q0.w != line || q1.w != line) { continue; }
        float ux = p1.x - p0.x; float uz = p1.z - p0.z; float vx = (float)x - p0.x; float vz = (float)z - p0.z; float t = clamp((ux * vx + uz * vz) / fmaxf(ux * ux + uz * uz, 1e-9f), 0.0f, 1.0f);
        float dx = vx - ux * t; float dz = vz - uz * t; float d = sqrtf(dx * dx + dz * dz) * cl;
        if (d < bd) { bd = d; r = vec4(d, mix(p0.y, p1.y, t), mix(p0.w, p1.w, t), mix(q0.x, q1.x, t)); mo = vec4(mix(q0.y, q1.y, t), (float)a + t, mix(q0.z, q1.z, t), line); }
    }
}
ST(near, 4 * gid, bd); ST(near, 4 * gid + 1, r.y); ST(near, 4 * gid + 2, r.z); ST(near, 4 * gid + 3, r.w);
ST(more, 4 * gid, mo.x); ST(more, 4 * gid + 1, mo.y); ST(more, 4 * gid + 2, mo.z); ST(more, 4 * gid + 3, mo.w);
` ) n )
    ^ @ Near { near more }
}
