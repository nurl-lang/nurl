// tests/walk.nu — rays through instances of two trees on the graphics card (or the
// CPU backend) find what trying every triangle finds. Needs the gpukit package.
$ `stdlib/core/io.nu`
$ `stdlib/std/time.nu`
$ `deps/vmath/src/vmath.nu`
$ `deps/gpukit/src/checked.nu`
$ `src/bvh.nu`

: World { ( Vec f32 ) nodes ( Vec f32 ) tris ( Vec f32 ) inst i top i ninst i ntri }

@ tri_soup i seed i n f spread f size → ( Vec V3 ) {
    : ( Vec V3 ) v ( vec_new [V3] )
    : ~ i k 0
    ~ < k n {
        : V3 c @ V3 { ( rand_between seed * 9 k - 0.0 spread spread ) ( rand_between seed + 1 * 9 k - 0.0 spread spread ) ( rand_between seed + 2 * 9 k - 0.0 spread spread ) }
        ( vec_push [V3] v c )
        ( vec_push [V3] v ( v3_add c @ V3 { ( rand_between seed + 3 * 9 k - 0.0 size size ) ( rand_between seed + 4 * 9 k - 0.0 size size ) ( rand_between seed + 5 * 9 k - 0.0 size size ) } ) )
        ( vec_push [V3] v ( v3_add c @ V3 { ( rand_between seed + 6 * 9 k - 0.0 size size ) ( rand_between seed + 7 * 9 k - 0.0 size size ) ( rand_between seed + 8 * 9 k - 0.0 size size ) } ) )
        = k + k 1
    }
    ^ v
}

@ put4 ( Vec f32 ) v f a f b f c f d → v { ( vec_push [f32] v # f32 a ) ( vec_push [f32] v # f32 b ) ( vec_push [f32] v # f32 c ) ( vec_push [f32] v # f32 d ) }

@ put_bits ( Vec f32 ) v i x → v { ( vec_push [f32] v ( bits_to_f32 x ) ) }

// A soup's tree and triangles behind what the world holds; its box.
@ add_tree inout World w ( Vec V3 ) s inout Box3 whole → v {
    : i n / ( vec_len [V3] s ) 3
    : ~ Boxes b ( boxes_new n )
    : ~ i k 0
    ~ < k n {
        : Box3 t ( box3_grow ( box3_grow ( box3_grow ( box3_none ) ( vec_at [V3] s * 3 k ) ) ( vec_at [V3] s + * 3 k 1 ) ) ( vec_at [V3] s + * 3 k 2 ) )
        ( boxes_push b . t lo . t hi )
        = whole ( box3_join whole t )
        = k + k 1
    }
    : Bvh8 t ( bvh8_from ( bvh2_build b 3 12 ) )
    ( vec_extend [f32] . w nodes . t words )
    ~ e . t order {
        : V3 a ( vec_at [V3] s * 3 # i e )
        : V3 p ( v3_sub ( vec_at [V3] s + * 3 # i e 1 ) a )
        : V3 q ( v3_sub ( vec_at [V3] s + * 3 # i e 2 ) a )
        ( put4 . w tris . a x . a y . a z 0.0 ) ( put4 . w tris . p x . p y . p z 0.0 ) ( put4 . w tris . q x . q y . q z 0.0 )
    }
    = . w ntri / ( vec_len [f32] . w tris ) 12
}

@ main → i {
    : GpuKit kit ( gk_open_best )
    ? ( gk_ok kit ) {} { ( nurl_println `no device` ) ^ 1 }
    : ~ World w @ World { ( vec_new [f32] ) ( vec_new [f32] ) ( vec_new [f32] ) 0 0 0 }
    : ~ Box3 b0 ( box3_none )
    : ~ Box3 b1 ( box3_none )
    ( add_tree w ( tri_soup 1 3000 1.0 0.08 ) b0 )
    : i node1 / ( vec_len [f32] . w nodes ) 20
    : i tri1 . w ntri
    ( add_tree w ( tri_soup 2 700 1.0 0.3 ) b1 )
    : i ninst 40
    : ~ ( Vec Aff ) at ( vec_new [Aff] )
    : ~ Boxes ib ( boxes_new ninst )
    : ~ i k 0
    ~ < k ninst {
        : V3 p @ V3 { ( rand_between 5 * 8 k -6.0 6.0 ) ( rand_between 5 + 1 * 8 k -6.0 6.0 ) ( rand_between 5 + 2 * 8 k -6.0 6.0 ) }
        : V3 ax @ V3 { ( rand_between 5 + 3 * 8 k -1.0 1.0 ) ( rand_between 5 + 4 * 8 k -1.0 1.0 ) 0.3 }
        : Aff m ( aff_trs p ( quat_axis ax ( rand_between 5 + 5 * 8 k 0.0 6.0 ) ) @ V3 { ( rand_between 5 + 6 * 8 k 0.4 2.0 ) ( rand_between 5 + 7 * 8 k 0.4 2.0 ) -1.0 } )
        ( vec_push [Aff] at m )
        : Box3 mb ( box3_moved ? == % k 2 0 b0 b1 m )
        ( boxes_push ib . mb lo . mb hi )
        = k + k 1
    }
    : Bvh8 top ( bvh8_from ( bvh2_build ib 1 1 ) )
    = . w top / ( vec_len [f32] . w nodes ) 20
    ( vec_extend [f32] . w nodes . top words )
    ~ e . top order {
        ?? ( aff_inverse ( vec_at [Aff] at # i e ) ) {
            T m → {
                ( put4 . w inst . . m x x . . m y x . . m z x . . m t x )
                ( put4 . w inst . . m x y . . m y y . . m z y . . m t y )
                ( put4 . w inst . . m x z . . m y z . . m z z . . m t z )
            }
            F → {}
        }
        : b first == % # i e 2 0
        ( put_bits . w inst ? first 0 node1 ) ( put_bits . w inst ? first 0 tri1 ) ( put_bits . w inst ? first tri1 - . w ntri tri1 ) ( put_bits . w inst # i e )
    }
    : i rays * 256 1024
    : GkBuf nb ( gk_dbuf_new kit ( vec_len [f32] . w nodes ) GK_F32 )
    : GkBuf tb ( gk_dbuf_new kit ( vec_len [f32] . w tris ) GK_F32 )
    : GkBuf xb ( gk_dbuf_new kit ( vec_len [f32] . w inst ) GK_F32 )
    : GkBuf out ( gk_dbuf_new kit * 4 rays GK_F32 )
    : b _1 ( gk_dbuf_upload_bytes kit nb ( gpu_bytes_f32 ( slice_from_vec [f32] . w nodes ) ) )
    : b _2 ( gk_dbuf_upload_bytes kit tb ( gpu_bytes_f32 ( slice_from_vec [f32] . w tris ) ) )
    : b _3 ( gk_dbuf_upload_bytes kit xb ( gpu_bytes_f32 ( slice_from_vec [f32] . w inst ) ) )
    : ~ i all 0
    ~ < all 2 {
        : ~ GkCall c ( gk_call_new )
        ( gk_call_dev_in c `bvh_n` nb ) ( gk_call_dev_in c `bvh_t` tb ) ( gk_call_dev_in c `bvh_i` xb )
        ( gk_call_dev c `out` out )
        ( gk_call_i64 c `top` . w top ) ( gk_call_i64 c `ninst` ninst ) ( gk_call_i64 c `brute` all )
        : ~ String src ( bvh_walk_src )
        ( string_push_str src `
unsigned int seed = (unsigned int)gid * 747796405u + 2891336453u;
FN(float, rnd) { seed = seed * 1664525u + 1013904223u; unsigned int x = seed ^ (seed >> 16); x = x * 0x7feb352du; x = x ^ (x >> 15); return (float)(x >> 8) * 5.9604645e-8f; }
vec3 o = vec3(rnd() * 20.0f - 10.0f, rnd() * 20.0f - 10.0f, rnd() * 20.0f - 10.0f);
vec3 d = vec3(rnd() * 14.0f - 7.0f, rnd() * 14.0f - 7.0f, rnd() * 14.0f - 7.0f) - o;
if ((gid & 15) == 0) { d.x = 0.0f; }
if ((gid & 31) == 0) { d.y = 0.0f; }
float t = 1e30f; int hits = 0;
if (brute == 0) {
    hits = walk(o, d, 0.0f, 1e30f, false, (int)top) ? 1 : 0;
    t = hit_t;
    int any = walk(o, d, 0.0f, 1e30f, true, (int)top) ? 1 : 0;
    if (any != hits) { hits = 7; }
} else {
    for (int i = 0; i < (int)ninst; i++) {
        vec4 m0 = LDV4(bvh_i, i * 16); vec4 m1 = LDV4(bvh_i, i * 16 + 4); vec4 m2 = LDV4(bvh_i, i * 16 + 8); vec4 m3 = LDV4(bvh_i, i * 16 + 12);
        vec4 o4 = vec4(o, 1.0f); vec4 d4 = vec4(d, 0.0f);
        vec3 oo = vec3(dot(m0, o4), dot(m1, o4), dot(m2, o4)); vec3 dd = vec3(dot(m0, d4), dot(m1, d4), dot(m2, d4));
        int t0 = (int)AS_UINT(m3.y); int nt = (int)AS_UINT(m3.z);
        for (int k = t0; k < t0 + nt; k++) {
            vec4 v0 = LDV4(bvh_t, k * 12); vec4 e1 = LDV4(bvh_t, k * 12 + 4); vec4 e2 = LDV4(bvh_t, k * 12 + 8);
            vec3 a = vec3(e1.x, e1.y, e1.z); vec3 b = vec3(e2.x, e2.y, e2.z);
            vec3 p = cross(dd, b); float det = dot(a, p); float inv = 1.0f / det;
            vec3 s = oo - vec3(v0.x, v0.y, v0.z); float u = dot(s, p) * inv; vec3 q = cross(s, a); float v = dot(dd, q) * inv; float tt = dot(b, q) * inv;
            if (det != 0.0f && u >= 0.0f && v >= 0.0f && u + v <= 1.0f && tt > 0.0f && tt < t) { t = tt; hits = 1; }
        }
    }
}
ST(out, 4 * gid + 2 * brute, t); ST(out, 4 * gid + 2 * brute + 1, hits);
` )
        : i t0 ( monotonic_ns )
        ? ( gk_run_checked_dev kit c `bvh_walk` ( string_data src ) / rays 256 256 ) {} { ( nurl_println ( gk_checked_error c ) ) ^ 1 }
        : i _s ( gk_sync kit )
        ( nurl_print ? == all 0 `walk ms ` `every triangle ms ` ) ( nurl_println ( nurl_str_int / - ( monotonic_ns ) t0 1000000 ) )
        = all + all 1
    }
    : ( Vec f ) r ( vec_zeroed [f] * 4 rays )
    : b _d ( gk_dbuf_download kit out r )
    : ~ i bad 0
    : ~ i hit 0
    = k 0
    ~ < k rays {
        : f a ( vec_at [f] r * 4 k )
        : f b ( vec_at [f] r + * 4 k 2 )
        : f ha ( vec_at [f] r + * 4 k 1 )
        : f hb ( vec_at [f] r + * 4 k 3 )
        ? & == ha hb == a b {} { = bad + bad 1 }
        ? > hb 0.5 { = hit + hit 1 } {}
        = k + k 1
    }
    ( nurl_print ? & == bad 0 > hit 1000 `ok   ` `FAIL ` ) ( nurl_print ( nurl_str_int rays ) ) ( nurl_print ` rays, ` ) ( nurl_print ( nurl_str_int hit ) ) ( nurl_print ` hits, ` ) ( nurl_print ( nurl_str_int bad ) ) ( nurl_println ` differ` )
    ^ ? & == bad 0 > hit 1000 0 1
}
