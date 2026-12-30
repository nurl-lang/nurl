// pathtrace/things.nu — what is neither a surface nor the air: boxes of smoke and
// fire, and Gaussian splats.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `deps/scene3d/src/scene3d.nu`
$ `bake.nu`

: i VOL_WORDS 32

// The boxes a pose shows: 32 numbers each: three rows from the world to the box's
// places; how many places, where they start in the numbers; what they scatter, how
// far forward; what they take, how much their heat shines; the densest place's
// extinction, where the heat starts (-1: none), its share of the taking.
@ bake_volumes Scene sc Pose pose ( Vec i ) starts inout Lights l → ( Vec f32 ) {
    : ( Vec f32 ) out ( vec_new [f32] )
    : ~ i k 0
    ~ < k ( vec_len [SceneNode] . sc nodes ) {
        : i vk . ( vec_at [SceneNode] . sc nodes k ) volume
        ? & & >= vk 0 < vk ( vec_len [Volume] . sc volumes ) ! ( vec_at [b] . pose hidden k ) { ( __volume out ( vec_at [Volume] . sc volumes vk ) ( vec_at [Aff] . pose world k ) ( vec_at [i] starts vk ) l ) } {}
        = k + k 1
    }
    ^ out
}

@ __volume ( Vec f32 ) out Volume v Aff m i start inout Lights l → v {
    : i n * * . v nx . v ny . v nz
    ? | | < start 0 < n 1 != ( vec_len [f32] . v density ) n { ^ } {}
    : Aff box ( aff_mul m @ Aff { ( v3 . . v size x 0.0 0.0 ) ( v3 0.0 . . v size y 0.0 ) ( v3 0.0 0.0 . . v size z ) ( v3_zero ) } )
    ?? ( aff_inverse box ) {
        T w → {
            ( put4 out * . . w x x # f . v nx * . . w y x # f . v nx * . . w z x # f . v nx * . . w t x # f . v nx )
            ( put4 out * . . w x y # f . v ny * . . w y y # f . v ny * . . w z y # f . v ny * . . w t y # f . v ny )
            ( put4 out * . . w x z # f . v nz * . . w y z # f . v nz * . . w z z # f . v nz * . . w t z # f . v nz )
            ( put4 out # f . v nx # f . v ny # f . v nz 0.0 )
            ( vec_put [f32] out - ( vec_len [f32] out ) 1 ( bits_to_f32 start ) )
            ( put3w out . v scatter . v forward )
            ( put3w out . v absorb . v glow )
            : ~ f32 most # f32 0.0
            ~ x . v density { ? > x most { = most x } {} }
            : V3 ext ( v3_add . v scatter . v absorb )
            : f top * # f most ( f_max . ext x ( f_max . ext y . ext z ) )
            : V3 d ( v3 ( v3_len . box x ) ( v3_len . box y ) ( v3_len . box z ) )
            : b hot == ( vec_len [f32] . v heat ) n
            // (what shines but hardly stops light is looked at often enough, too)
            : f least ? hot / 24.0 ( f_max . d x ( f_max . d y . d z ) ) 0.0
            ( vec_push [f32] out # f32 ( f_max top least ) ) ( put_bits out ? hot + start n -1 ) ( vec_push [f32] out # f32 0.0 ) ( vec_push [f32] out # f32 0.0 )
            ( put4 out 0.0 0.0 0.0 0.0 )
            ? & hot > . v glow 0.0 { ( __fire_lamp v box l ) } {}
        }
        F → {}
    }
}

// Light of a body of `t` kelvin in red, green and blue, 1 in green at 2000 K: Planck
// at 610, 550 and 465 nm.
@ planck f t → V3 {
    ? > t 300.0 {} { ^ ( v3_zero ) }
    ^ @ V3 { * 0.596 ( float_exp - 13.08 / 23587.0 t ) ( float_exp - 13.08 / 26160.0 t ) * 2.314 ( float_exp - 13.08 / 30942.0 t ) }
}

// What a fire gives to the things around it: a lamp for each part of its box where
// something burns, so that a log hides some of them and not all.
: i __FIRE_X 4

: i __FIRE_Y 6

@ __fire_lamp Volume v Aff box inout Lights l → v {
    : ( Slice f32 ) den ( slice_from_vec [f32] . v density )
    : ( Slice f32 ) heat ( slice_from_vec [f32] . v heat )
    : i parts * * __FIRE_X __FIRE_Y __FIRE_X
    : ( Vec V3 ) sum ( vec_zeroed [V3] parts )
    : ( Vec V3 ) at ( vec_zeroed [V3] parts )
    : ( Vec f ) all ( vec_zeroed [f] parts )
    : ~ i z 0
    ~ < z . v nz {
        : i pz / * z __FIRE_X . v nz
        : ~ i y 0
        ~ < y . v ny {
            : i py / * y __FIRE_Y . v ny
            : ~ i x 0
            ~ < x . v nx {
                : i k + * + * z . v ny y . v nx x
                : f t # f ( slice_at [f32] heat k )
                ? > t 700.0 {
                    : i q + * + * pz __FIRE_Y py __FIRE_X / * x __FIRE_X . v nx
                    : V3 e ( v3_scale ( planck t ) # f ( slice_at [f32] den k ) )
                    : f w ( luminance e )
                    ( vec_put [V3] sum q ( v3_add ( vec_at [V3] sum q ) e ) )
                    ( vec_put [V3] at q ( v3_mad ( vec_at [V3] at q ) @ V3 { / + # f x 0.5 # f . v nx / + # f y 0.5 # f . v ny / + # f z 0.5 # f . v nz } w ) )
                    ( vec_put [f] all q + w ( vec_at [f] all q ) )
                } {}
                = x + x 1
            }
            = y + y 1
        }
        = z + z 1
    }
    // Σ glow · absorbed · volume of a place: radiance times m², which is the intensity
    : f cell / ( float_abs ( aff_det box ) ) # f * * . v nx . v ny . v nz
    : f size * 0.35 ( f_min / ( v3_len . box x ) # f __FIRE_X ( f_min / ( v3_len . box y ) # f __FIRE_Y / ( v3_len . box z ) # f __FIRE_X ) )
    : ~ i q 0
    ~ < q parts {
        : f a ( vec_at [f] all q )
        ? > a 0.0 {
            : V3 power ( v3_scale ( v3_mul ( vec_at [V3] sum q ) . v absorb ) * . v glow cell )
            : ~ Light x ( light_new `` @ LightKind { Point } power 1.0 )
            = . x size size
            ( lights_add l x ( aff_move ( aff_point box ( v3_scale ( vec_at [V3] at q ) / 1.0 a ) ) ) )
        } {}
        = q + q 1
    }
}

// Smoke between the eye and what lies behind it, by looking at chance places (delta
// tracking); a shadow is thinned the same way.
@ _smoke_src → s {
    ^ `
unsigned int vj = 1u;
FN(float, vrnd) { vj = vj * 1664525u + 1013904223u; unsigned int h = vj ^ (vj >> 15); h = h * 0x2c1b3c6du; h = h ^ (h >> 12); return (float)(h >> 8) * 5.9604645e-8f; }
FN(float, vget, int at, int nx, int ny, int nz, vec3 p) {
    float x = p.x - 0.5f; float y = p.y - 0.5f; float z = p.z - 0.5f; int ix = (int)floorf(x); int iy = (int)floorf(y); int iz = (int)floorf(z); float fx = x - (float)ix; float fy = y - (float)iy; float fz = z - (float)iz; float s = 0.0f;
    for (int k = 0; k < 8; k++) { int a = ix + (k & 1); int b = iy + ((k >> 1) & 1); int c = iz + (k >> 2); if (a < 0 || b < 0 || c < 0 || a >= nx || b >= ny || c >= nz) { continue; } s += ((k & 1) != 0 ? fx : 1.0f - fx) * (((k >> 1) & 1) != 0 ? fy : 1.0f - fy) * ((k >> 2) != 0 ? fz : 1.0f - fz) * LD(vd, (long long)at + ((long long)c * ny + b) * nx + a); }
    return s;
}
`
}

@ _smoke_step_src → s {
    ^ `
    for (int vk = 0; vk < (int)nvol; vk++) {
        long long vb = (long long)vk * 32; vec4 v0 = LDV4(vp, vb); vec4 v1 = LDV4(vp, vb + 4); vec4 v2 = LDV4(vp, vb + 8); vec4 v3 = LDV4(vp, vb + 12); vec4 v4 = LDV4(vp, vb + 16); vec4 v5 = LDV4(vp, vb + 20); vec4 v6 = LDV4(vp, vb + 24);
        vec3 po = vec3(v0.x * ro.x + v0.y * ro.y + v0.z * ro.z + v0.w, v1.x * ro.x + v1.y * ro.y + v1.z * ro.z + v1.w, v2.x * ro.x + v2.y * ro.y + v2.z * ro.z + v2.w); vec3 pd = vec3(v0.x * rd.x + v0.y * rd.y + v0.z * rd.z, v1.x * rd.x + v1.y * rd.y + v1.z * rd.z, v2.x * rd.x + v2.y * rd.y + v2.z * rd.z);
        vec3 iv = vec3(bvh_inv(pd.x), bvh_inv(pd.y), bvh_inv(pd.z)); vec3 a = -po * iv; vec3 b = (vec3(v3.x, v3.y, v3.z) - po) * iv; vec3 lo = fminf(a, b); vec3 hi = fmaxf(a, b);
        float t = fmaxf(rmin, fmaxf(lo.x, fmaxf(lo.y, lo.z))); float t1 = fminf(hit ? hit_t : rmax, fminf(hi.x, fminf(hi.y, hi.z))); float maj = v6.x; if (t >= t1 || maj <= 0.0f) { continue; }
        int at_ = (int)AS_UINT(v3.w); int hb = (int)AS_UINT(v6.y); int nx = (int)v3.x; int ny = (int)v3.y; int nz = (int)v3.z; vec3 vs = vec3(v4.x, v4.y, v4.z); vec3 va = vec3(v5.x, v5.y, v5.z); vec3 ve = vs + va; float vm = (ve.x + ve.y + ve.z) * 0.33333333f;
        for (int st = 0; st < 1024; st++) {
            t += -logf(1.0f - vrnd()) / maj; if (t >= t1) { break; }
            vec3 p = po + pd * t; float d = vget(at_, nx, ny, nz, p); if (d <= 0.0f) { continue; }
            if (shadow) { pend = pend * vec3(1.0f - clamp(d * ve.x / maj, 0.0f, 1.0f), 1.0f - clamp(d * ve.y / maj, 0.0f, 1.0f), 1.0f - clamp(d * ve.z / maj, 0.0f, 1.0f)); if (lum(pend) < 1e-7f) { break; } continue; }
            if (hb >= 0 && pdfb < 0.0f) { float T_ = vget(hb, nx, ny, nz, p); if (T_ > 700.0f) { vec3 e = vec3(0.596f * expf(13.08f - 23587.0f / T_), expf(13.08f - 26160.0f / T_), 2.314f * expf(13.08f - 30942.0f / T_)); L += thr * e * va * (v5.w * d / maj); } }
            float pc = d * vm / maj;
            if (vrnd() < pc) { thr = thr * vs / vec3(vm); hit = true; what = 3; hit_t = t; vat = ro + rd * t; vg = v4.w; break; }
            thr = thr * vec3(1.0f - d * ve.x / maj, 1.0f - d * ve.y / maj, 1.0f - d * ve.z / maj) / fmaxf(1.0f - pc, 1e-4f);
        }
    }
`
}

// ── splats ──

// A splat is drawn as a ball of 20 faces around three standard deviations, whose
// inside is as dense as the Gaussian says along the ray.
: f SPLAT_REACH 3.0

@ splat_ball i material → Part {
    : ~ Part p ( shape_ico 1.0 0 )
    // (the faces of an icosahedron come as near as 0.7947 to its middle)
    : ~ i k 0
    ~ < k ( vec_len [f32] . p pos ) { ( vec_put [f32] . p pos k * ( vec_at [f32] . p pos k ) # f32 1.2585 ) = k + k 1 }
    = . p material material
    ^ p
}

@ splat_place Splats s i k → Aff {
    : Quat q ( quat_unit @ Quat { # f ( vec_at [f32] . s rot * 4 k ) # f ( vec_at [f32] . s rot + * 4 k 1 ) # f ( vec_at [f32] . s rot + * 4 k 2 ) # f ( vec_at [f32] . s rot + * 4 k 3 ) } )
    ^ ( aff_trs ( at3 . s pos k ) q ( v3_scale ( v3_max ( at3 . s size k ) ( v3_all 0.000001 ) ) SPLAT_REACH ) )
}

// Opacity and colour coefficients, 4 + 48 numbers a splat (those it has not are 0).
: i SPLAT_WORDS 52

@ bake_splats ( Vec Splats ) all → ( Vec f32 ) {
    : ( Vec f32 ) v ( vec_new [f32] )
    ~ s all {
        : i n ( splats_count s )
        : i per * 3 * + . s degree 1 + . s degree 1
        : b whole >= ( vec_len [f32] . s sh ) * n per
        : ~ i k 0
        ~ < k n {
            ( put4 v ? < k ( vec_len [f32] . s alpha ) # f ( vec_at [f32] . s alpha k ) 1.0 # f . s degree 0.0 0.0 )
            : ~ i c 0
            ~ < c 48 { ( vec_push [f32] v ? & whole < c per ( vec_at [f32] . s sh + * k per c ) # f32 0.0 ) = c + c 1 }
            = k + k 1
        }
    }
    ? == ( vec_len [f32] v ) 0 { ( put4 v 0.0 0.0 0.0 0.0 ) } {}
    ^ v
}

@ _splat_src → s {
    ^ `
FN(vec3, splat_color, long long b, vec3 d) {
    vec3 c = vec3(0.5f) + vec3(LD(sp, b + 4), LD(sp, b + 5), LD(sp, b + 6)) * 0.28209479f; int deg = (int)LD(sp, b + 1);
    if (deg >= 1) {
        float x = d.x; float y = d.y; float z = d.z;
        c += vec3(LD(sp, b + 7), LD(sp, b + 8), LD(sp, b + 9)) * (-0.48860251f * y) + vec3(LD(sp, b + 10), LD(sp, b + 11), LD(sp, b + 12)) * (0.48860251f * z) + vec3(LD(sp, b + 13), LD(sp, b + 14), LD(sp, b + 15)) * (-0.48860251f * x);
        if (deg >= 2) {
            c += vec3(LD(sp, b + 16), LD(sp, b + 17), LD(sp, b + 18)) * (1.0925484f * x * y) + vec3(LD(sp, b + 19), LD(sp, b + 20), LD(sp, b + 21)) * (-1.0925484f * y * z) + vec3(LD(sp, b + 22), LD(sp, b + 23), LD(sp, b + 24)) * (0.31539157f * (2.0f * z * z - x * x - y * y)) + vec3(LD(sp, b + 25), LD(sp, b + 26), LD(sp, b + 27)) * (-1.0925484f * x * z) + vec3(LD(sp, b + 28), LD(sp, b + 29), LD(sp, b + 30)) * (0.5462742f * (x * x - y * y));
            if (deg >= 3) {
                c += vec3(LD(sp, b + 31), LD(sp, b + 32), LD(sp, b + 33)) * (-0.59004359f * y * (3.0f * x * x - y * y)) + vec3(LD(sp, b + 34), LD(sp, b + 35), LD(sp, b + 36)) * (2.8906114f * x * y * z) + vec3(LD(sp, b + 37), LD(sp, b + 38), LD(sp, b + 39)) * (-0.45704580f * y * (4.0f * z * z - x * x - y * y)) + vec3(LD(sp, b + 40), LD(sp, b + 41), LD(sp, b + 42)) * (0.37317633f * z * (2.0f * z * z - 3.0f * x * x - 3.0f * y * y))
                   + vec3(LD(sp, b + 43), LD(sp, b + 44), LD(sp, b + 45)) * (-0.45704580f * x * (4.0f * z * z - x * x - y * y)) + vec3(LD(sp, b + 46), LD(sp, b + 47), LD(sp, b + 48)) * (1.4453057f * z * (x * x - y * y)) + vec3(LD(sp, b + 49), LD(sp, b + 50), LD(sp, b + 51)) * (-0.59004359f * x * (x * x - 3.0f * y * y));
            }
        }
    }
    return linear3(fmaxf(c, vec3(0.0f)));
}
`
}
