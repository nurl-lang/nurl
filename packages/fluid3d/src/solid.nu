// fluid3d/solid.nu — what a flow meets: balls, boxes, pills, meshes and land.
//
//   : ~ Obstacles o ( obstacles_new )
//   : i ball ( obstacles_ball o ( v3 0.0 1.0 0.0 ) 0.4 )
//   : i cup ( obstacles_mesh o part 0.02 ( aff_one ) )
//   ( obstacles_land o ground )
//   ( obstacles_move o ball ( aff_move ( v3 0.1 1.0 0.0 ) ) dt )     it moved there within dt
//
// All of them become one signed distance, below 0 inside, and one velocity. A mesh
// is a grid of distances in its own frame, so moving it costs nothing.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/float.nu`
$ `deps/vmath/src/vmath.nu`
$ `deps/scene3d/src/scene.nu`
$ `kit.nu`

: | Blocker { Ball Block Pill Mould }

// `size`: a ball's radius, a block's half sizes, a pill's radius and half its
// length along y. `at` turns, moves and scales evenly.
: Body { Blocker kind V3 size Aff at V3 vel V3 spin i cast b gone }

// Distances on a grid, x fastest, from `from`, `cell` apart.
: Cast { i nx i ny i nz f cell V3 from ( Vec f32 ) d }

: Obstacles {
    ( Vec Body ) bodies
    ( Vec Cast ) casts
    i land_nx
    i land_nz
    f land_cell
    f land_x
    f land_z
    ( Vec f32 ) land  // heights; empty: none
}

@ obstacles_new → Obstacles { ^ @ Obstacles { ( vec_new [Body] ) ( vec_new [Cast] ) 0 0 1.0 0.0 0.0 ( vec_new [f32] ) } }

@ __body inout Obstacles o sink Blocker kind V3 size Aff at i cast → i {
    ( vec_push [Body] . o bodies @ Body { kind size at ( v3_zero ) ( v3_zero ) cast F } )
    ^ - ( vec_len [Body] . o bodies ) 1
}

// Each gives the number it is moved by.
@ obstacles_ball inout Obstacles o V3 at f r → i { ^ ( __body o @ Blocker { Ball } ( v3 r 0.0 0.0 ) ( aff_move at ) -1 ) }

@ obstacles_box inout Obstacles o V3 half Aff at → i { ^ ( __body o @ Blocker { Block } half at -1 ) }

@ obstacles_pill inout Obstacles o f r f half Aff at → i { ^ ( __body o @ Blocker { Pill } ( v3 r half 0.0 ) at -1 ) }

// A closed mesh, its distances known every `cell` metres. -1, and nothing added, where
// that cannot be: a cell of nothing, more than 2²⁸ cells, corners that are no numbers or
// not there.
@ obstacles_mesh inout Obstacles o Part p f cell Aff at → i {
    ? ( __can_cast p cell ) {} { ^ -1 }
    ( vec_push [Cast] . o casts ( cast_of p cell ) )
    ^ ( __body o @ Blocker { Mould } ( v3_zero ) at - ( vec_len [Cast] . o casts ) 1 )
}

@ obstacles_land inout Obstacles o Ground g → v {
    = . o land_nx . g nx
    = . o land_nz . g nz
    = . o land_cell . g cell
    = . o land_x . g x0
    = . o land_z . g z0
    = . o land ( vec_clone [f32] . g height )
}

// The body is at `at` now and was where it was `dt` seconds ago: its velocity.
@ obstacles_move inout Obstacles o i k Aff at f dt → v {
    ?? ( vec_get [Body] . o bodies k ) {
        T b0 → {
            : ~ Body b b0
            : f per ? > dt 0.0 / 1.0 dt 0.0
            : Trs t0 ( aff_split . b at )
            : Trs t1 ( aff_split at )
            = . b vel ( v3_scale ( v3_sub . t1 t . t0 t ) per )
            : ~ Quat q ( quat_mul . t1 r ( quat_conj . t0 r ) )
            ? < . q w 0.0 { = q @ Quat { - 0.0 . q x - 0.0 . q y - 0.0 . q z - 0.0 . q w } } {}
            : V3 ax ( v3 . q x . q y . q z )
            : f sn ( v3_len ax )
            : f an * 2.0 ( float_atan2 sn . q w )
            = . b spin ? > sn 1.0e-12 ( v3_scale ax / * an per sn ) ( v3_zero )
            = . b at at
            ( vec_put [Body] . o bodies k b )
        }
        F → {}
    }
}

@ obstacles_remove inout Obstacles o i k → v {
    ?? ( vec_get [Body] . o bodies k ) { T b0 → { : ~ Body b b0 = . b gone T ( vec_put [Body] . o bodies k b ) } F → {} }
}

@ obstacles_moving Obstacles o → b {
    ~ b . o bodies { ? & ! . b gone > + ( v3_dot . b vel . b vel ) ( v3_dot . b spin . b spin ) 0.0 { ^ T } {} }
    ^ F
}

// ── a mesh as distances ──

@ __tri_dist V3 p V3 a V3 b V3 c → f {
    // (Ericson: the nearest point of a triangle)
    : V3 ab ( v3_sub b a )
    : V3 ac ( v3_sub c a )
    : V3 ap ( v3_sub p a )
    : f d1 ( v3_dot ab ap )
    : f d2 ( v3_dot ac ap )
    ? & <= d1 0.0 <= d2 0.0 { ^ ( v3_len ap ) } {}
    : V3 bp ( v3_sub p b )
    : f d3 ( v3_dot ab bp )
    : f d4 ( v3_dot ac bp )
    ? & >= d3 0.0 <= d4 d3 { ^ ( v3_len bp ) } {}
    : f vc - * d1 d4 * d3 d2
    ? & & <= vc 0.0 >= d1 0.0 <= d3 0.0 { ^ ( v3_dist p ( v3_mad a ab / d1 - d1 d3 ) ) } {}
    : V3 cp ( v3_sub p c )
    : f d5 ( v3_dot ab cp )
    : f d6 ( v3_dot ac cp )
    ? & >= d6 0.0 <= d5 d6 { ^ ( v3_len cp ) } {}
    : f vb - * d5 d2 * d1 d6
    ? & & <= vb 0.0 >= d2 0.0 <= d6 0.0 { ^ ( v3_dist p ( v3_mad a ac / d2 - d2 d6 ) ) } {}
    : f va - * d3 d6 * d5 d4
    ? & & <= va 0.0 >= - d4 d3 0.0 >= - d5 d6 0.0 { ^ ( v3_dist p ( v3_mad b ( v3_sub c b ) / - d4 d3 + - d4 d3 - d5 d6 ) ) } {}
    : f k / 1.0 + + va vb vc
    ^ ( v3_dist p ( v3_mad ( v3_mad a ab * vb k ) ac * vc k ) )
}

@ __can_cast Part p f cell → b {
    ~ x . p pos { ? < ( float_abs # f x ) 1.0e30 {} { ^ F } }
    : i nv / ( vec_len [f32] . p pos ) 3
    ~ k . p idx { ? < # i k nv {} { ^ F } }
    ? & > cell 1.0e-30 > nv 0 {} { ^ F }
    : V3 z ( v3_scale ( box3_size ( part_box p ) ) / 1.0 cell )
    ^ < * * + . z x 7.0 + . z y 7.0 + . z z 7.0 268435456.0
}

// (Of what `obstacles_mesh` lets in.)
@ cast_of Part p f cell → Cast {
    : Box3 bx ( part_box p )
    : V3 z ( box3_size bx )
    : V3 from ( v3_sub . bx lo ( v3_all * 3.0 cell ) )
    : i nx + 7 # i ( float_ceil / . z x cell )
    : i ny + 7 # i ( float_ceil / . z y cell )
    : i nz + 7 # i ( float_ceil / . z z cell )
    : i n * * nx ny nz
    : ( Vec f32 ) d ( vec_with_cap [f32] n )
    : ~ i k 0
    ~ < k n { ( vec_push [f32] d # f32 1.0e9 ) = k + k 1 }
    : ( Vec i ) turns ( vec_zeroed [i] n )  // crossings of the surface between this place and the one before it in x
    : i nt ( part_triangles p )
    : f inv / 1.0 cell
    = k 0
    ~ < k nt {
        // in cells
        : V3 a ( v3_scale ( v3_sub ( at3 . p pos # i ( vec_at [u32] . p idx * 3 k ) ) from ) inv )
        : V3 b ( v3_scale ( v3_sub ( at3 . p pos # i ( vec_at [u32] . p idx + * 3 k 1 ) ) from ) inv )
        : V3 c ( v3_scale ( v3_sub ( at3 . p pos # i ( vec_at [u32] . p idx + * 3 k 2 ) ) from ) inv )
        : V3 lo ( v3_min a ( v3_min b c ) )
        : V3 hi ( v3_max a ( v3_max b c ) )
        : i x0 # i ( f_max 0.0 - . lo x 1.5 )
        : i x1 # i ( f_min # f - nx 1 + . hi x 2.5 )
        : i y0 # i ( f_max 0.0 - . lo y 1.5 )
        : i y1 # i ( f_min # f - ny 1 + . hi y 2.5 )
        : i z0 # i ( f_max 0.0 - . lo z 1.5 )
        : i z1 # i ( f_min # f - nz 1 + . hi z 2.5 )
        : f area - * - . b y . a y - . c z . a z * - . b z . a z - . c y . a y
        : ~ i iz z0
        ~ <= iz z1 {
            : ~ i iy y0
            ~ <= iy y1 {
                : i row * nx + * iz ny iy
                : ~ i ix x0
                ~ <= ix x1 {
                    : f32 q # f32 * cell ( __tri_dist ( v3 # f ix # f iy # f iz ) a b c )
                    ? < q ( vec_at [f32] d + row ix ) { ( vec_put [f32] d + row ix q ) } {}
                    = ix + ix 1
                }
                // (the line along x a hair beside the grid's, so that it meets no corner)
                : f y + # f iy 1.234567e-5
                : f w + # f iz 3.456789e-5
                : f e0 - * - . b y y - . c z w * - . b z w - . c y y
                : f e1 - * - . c y y - . a z w * - . c z w - . a y y
                : f e2 - * - . a y y - . b z w * - . a z w - . b y y
                ? & != area 0.0 | & & > e0 0.0 > e1 0.0 > e2 0.0 & & < e0 0.0 < e1 0.0 < e2 0.0 {
                    : f x / + + * e0 . a x * e1 . b x * e2 . c x + + e0 e1 e2
                    : i at # i ( f_clamp ( float_ceil x ) 0.0 # f - nx 1 )
                    ( vec_put [i] turns + row at + 1 ( vec_at [i] turns + row at ) )
                } {}
                = iy + iy 1
            }
            = iz + iz 1
        }
        = k + k 1
    }
    // how far it is where no triangle is near: from place to place, there and back
    : ~ i turn 0
    ~ < turn 2 {
        : ~ i j 0
        ~ < j n {
            : i at ? == turn 0 j - - n 1 j
            : i ix % at nx
            : i iy % / at nx ny
            : i iz / at * nx ny
            : ~ f best # f ( vec_at [f32] d at )
            ? == turn 0 {
                ? > ix 0 { = best ( f_min best + cell # f ( vec_at [f32] d - at 1 ) ) } {}
                ? > iy 0 { = best ( f_min best + cell # f ( vec_at [f32] d - at nx ) ) } {}
                ? > iz 0 { = best ( f_min best + cell # f ( vec_at [f32] d - at * nx ny ) ) } {}
            } {
                ? < ix - nx 1 { = best ( f_min best + cell # f ( vec_at [f32] d + at 1 ) ) } {}
                ? < iy - ny 1 { = best ( f_min best + cell # f ( vec_at [f32] d + at nx ) ) } {}
                ? < iz - nz 1 { = best ( f_min best + cell # f ( vec_at [f32] d + at * nx ny ) ) } {}
            }
            ( vec_put [f32] d at # f32 best )
            = j + j 1
        }
        = turn + turn 1
    }
    : ~ i j 0
    ~ < j n {
        : ~ i inside 0
        : ~ i x 0
        ~ < x nx {
            = inside & 1 + inside ( vec_at [i] turns + j x )
            ? == inside 1 { ( vec_put [f32] d + j x # f32 - 0.0 # f ( vec_at [f32] d + j x ) ) } {}
            = x + x 1
        }
        = j + j nx
    }
    ^ @ Cast { nx ny nz cell from d }
}

// ── on the device ──

: SolidMap { GkBuf bod GkBuf cast GkBuf land i n b moving b any i cast_n i land_n }

@ solid_map_new GpuKit kit → SolidMap {
    // (no land and no bodies)
    : GkBuf none ( fl_f32 kit 32 )
    : b _z ( fl_fill kit none 32 0.0 )
    ^ @ SolidMap { none ( gk_dbuf_new kit 16 GK_F32 ) ( gk_dbuf_new kit 16 GK_F32 ) 0 F F 0 0 }
}

@ __w3 ( Vec f32 ) v V3 a f w → v { ( push3 v a ) ( vec_push [f32] v # f32 w ) }

@ __words ( Vec f32 ) v i a i b i c i d → v { ( vec_push [f32] v # f32 # f a ) ( vec_push [f32] v # f32 # f b ) ( vec_push [f32] v # f32 # f c ) ( vec_push [f32] v # f32 # f d ) }

// What `_solid_src` reads: 8 numbers about the land, 24 more to make a body's 32,
// then each body.
@ __records Obstacles o ( Vec i ) starts → ( Vec f32 ) {
    : ( Vec f32 ) v ( vec_new [f32] )
    ( __words v . o land_nx . o land_nz 0 0 )
    ( __w3 v ( v3 . o land_cell . o land_x . o land_z ) 0.0 )
    : ~ i k 0
    ~ < k 24 { ( vec_push [f32] v # f32 0.0 ) = k + k 1 }
    ~ b . o bodies {
        ? . b gone {} {
            : i kind ?? . b kind { Ball → 0 Block → 1 Pill → 2 Mould → 3 }
            : Aff back ?? ( aff_inverse . b at ) { T m → m F → ( aff_one ) }
            : f scale ( float_cbrt ( float_abs ( aff_det . b at ) ) )
            ( __w3 v ? == kind 3 . ( vec_at [Cast] . o casts . b cast ) from . b size # f kind )
            ( __w3 v ( v3 . . back x x . . back y x . . back z x ) . . back t x )
            ( __w3 v ( v3 . . back x y . . back y y . . back z y ) . . back t y )
            ( __w3 v ( v3 . . back x z . . back y z . . back z z ) . . back t z )
            ( __w3 v . b vel scale )
            ( __w3 v . b spin 0.0 )
            ( __w3 v . . b at t ? == kind 3 . ( vec_at [Cast] . o casts . b cast ) cell 0.0 )
            ? == kind 3 {
                : Cast c ( vec_at [Cast] . o casts . b cast )
                ( __words v . c nx . c ny . c nz 0 )
                ( vec_put [f32] v - ( vec_len [f32] v ) 1 ( bits_to_f32 ( vec_at [i] starts . b cast ) ) )
            } { ( __words v 0 0 0 0 ) }
        }
    }
    ^ v
}

@ solid_map_put GpuKit kit inout SolidMap m Obstacles o → b {
    : ( Vec i ) starts ( vec_new [i] )
    : ~ i total 0
    ~ c . o casts { ( vec_push [i] starts total ) = total + total ( vec_len [f32] . c d ) }
    // (a mesh's distances never change: only new ones are sent)
    ? != total . m cast_n {
        = . m cast ( fl_f32 kit + 16 total )
        : ~ i k 0
        ~ < k ( vec_len [Cast] . o casts ) {
            : Cast c ( vec_at [Cast] . o casts k )
            : i at ( vec_at [i] starts k )
            ? ( gk_dbuf_upload_bytes kit ( gk_buf_view . m cast at ( vec_len [f32] . c d ) ) ( gpu_bytes_f32 ( slice_from_vec [f32] . c d ) ) ) {} { ^ F }
            = k + k 1
        }
        = . m cast_n total
    } {}
    ? > ( vec_len [f32] . o land ) 0 {
        ? != . m land_n ( vec_len [f32] . o land ) { = . m land ( fl_f32 kit ( vec_len [f32] . o land ) ) = . m land_n ( vec_len [f32] . o land ) } {}
        ? ( fl_upload kit . m land . o land ) {} { ^ F }
    } {}
    : ( Vec f32 ) v ( __records o starts )
    ? < ( gk_buf_len . m bod ) ( vec_len [f32] v ) { = . m bod ( fl_f32 kit ( vec_len [f32] v ) ) } {}
    = . m n - / ( vec_len [f32] v ) 32 1
    = . m moving ( obstacles_moving o )
    = . m any | > . m n 0 > ( vec_len [f32] . o land ) 0
    ^ ( fl_upload kit . m bod v )
}

@ solid_bind inout GkCall c SolidMap m → v {
    ( gk_call_dev_in c `bod` . m bod ) ( gk_call_dev_in c `cast` . m cast ) ( gk_call_dev_in c `land` . m land ) ( gk_call_i64 c `nbod` . m n )
}

// `solid_d(p)`: how far p (metres) is from the nearest solid, below 0 inside; s_k is
// then which body it is, -1 for land. `solid_n(p, e)`: away from it. `solid_v(p)`: the
// velocity of body s_k at p.
@ _solid_src → s {
    ^ `
int s_k = -1; int land_nx = (int)LD(bod, 0); int land_nz = (int)LD(bod, 1); float land_c = LD(bod, 4); float land_x = LD(bod, 5); float land_z = LD(bod, 6);
FN(float, land_h, float x, float z) {
    float u = clamp((x - land_x) / land_c, 0.0f, (float)land_nx - 1.001f); float v = clamp((z - land_z) / land_c, 0.0f, (float)land_nz - 1.001f); int i = (int)u; int j = (int)v; long long c = (long long)j * land_nx + i;
    return mix(mix(LD(land, c), LD(land, c + 1), u - (float)i), mix(LD(land, c + land_nx), LD(land, c + land_nx + 1), u - (float)i), v - (float)j);
}
FN(float, cast_d, vec3 q, vec4 g, float cell) {
    int gx_ = (int)g.x; int gy_ = (int)g.y; int gz_ = (int)g.z; long long b = (long long)AS_UINT(g.w);
    vec3 a = vec3(clamp(q.x, 0.0f, g.x - 1.001f), clamp(q.y, 0.0f, g.y - 1.001f), clamp(q.z, 0.0f, g.z - 1.001f)); int i = (int)a.x; int j = (int)a.y; int k = (int)a.z; float fx = a.x - (float)i; float fy = a.y - (float)j;
    long long c = b + ((long long)k * gy_ + j) * gx_ + i; long long sy_ = gx_; long long sz_ = (long long)gx_ * gy_;
    float lo = mix(mix(LD(cast, c), LD(cast, c + 1), fx), mix(LD(cast, c + sy_), LD(cast, c + sy_ + 1), fx), fy); c += sz_;
    float hi = mix(mix(LD(cast, c), LD(cast, c + 1), fx), mix(LD(cast, c + sy_), LD(cast, c + sy_ + 1), fx), fy);
    return mix(lo, hi, a.z - (float)k) + length(q - a) * cell;
}
FN(float, solid_d, vec3 p) {
    float best = 1e6f; s_k = -1;
    if (land_nx > 1) { float e = 0.5f * land_c; float h = land_h(p.x, p.z); float sx = (land_h(p.x + e, p.z) - land_h(p.x - e, p.z)) / land_c; float sz_ = (land_h(p.x, p.z + e) - land_h(p.x, p.z - e)) / land_c; best = (p.y - h) / sqrtf(1.0f + sx * sx + sz_ * sz_); }
    for (int k = 0; k < (int)nbod; k++) {
        long long b = 32 * (long long)(k + 1); vec4 s = LDV4(bod, b); vec4 r0 = LDV4(bod, b + 4); vec4 r1 = LDV4(bod, b + 8); vec4 r2 = LDV4(bod, b + 12); vec4 v = LDV4(bod, b + 16); vec4 p1 = vec4(p, 1.0f);
        vec3 q = vec3(dot(r0, p1), dot(r1, p1), dot(r2, p1)); float d; int kind = (int)s.w;
        if (kind == 0) { d = length(q) - s.x; }
        else if (kind == 1) { vec3 e = vec3(fabsf(q.x) - s.x, fabsf(q.y) - s.y, fabsf(q.z) - s.z); d = length(fmaxf(e, vec3(0.0f))) + fminf(fmaxf(e.x, fmaxf(e.y, e.z)), 0.0f); }
        else if (kind == 2) { d = length(vec3(q.x, q.y - clamp(q.y, -s.y, s.y), q.z)) - s.x; }
        else { float c = LD(bod, b + 27); d = cast_d((q - vec3(s.x, s.y, s.z)) / c, LDV4(bod, b + 28), c); }
        d = d * v.w; if (d < best) { best = d; s_k = k; }
    }
    return best;
}
FN(vec3, solid_n, vec3 p, float e) {
    float dx = solid_d(p + vec3(e, 0.0f, 0.0f)) - solid_d(p - vec3(e, 0.0f, 0.0f)); float dy = solid_d(p + vec3(0.0f, e, 0.0f)) - solid_d(p - vec3(0.0f, e, 0.0f)); float dz = solid_d(p + vec3(0.0f, 0.0f, e)) - solid_d(p - vec3(0.0f, 0.0f, e));
    vec3 n = vec3(dx, dy, dz); float l = length(n); return l > 1e-12f ? n / l : vec3(0.0f, 1.0f, 0.0f);
}
FN(vec3, solid_v, vec3 p) {
    if (s_k < 0) { return vec3(0.0f); }
    long long b = 32 * (long long)(s_k + 1); vec4 v = LDV4(bod, b + 16); vec4 w = LDV4(bod, b + 20); vec4 o = LDV4(bod, b + 24);
    return vec3(v.x, v.y, v.z) + cross(vec3(w.x, w.y, w.z), p - vec3(o.x, o.y, o.z));
}
`
}
