// worldgen/skin.nu — pictures for the ground's layers, that go on without a seam: rock
// with cracks, streaks and lichen, forest floor, heath.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `deps/scene3d/src/scene.nu`
$ `deps/image/src/core.nu`
$ `grid.nu`

: i SKIN_N 1024

// Noise on a square that repeats: `pn(seed, u, v, cells)` for u and v in 0 … 1, with
// `cells` squares a side, and octaves of it.
@ __skin_src → s {
    ^ `
FN(int, wr, int a, int m) { a = a % m; return a < 0 ? a + m : a; }
FN(float, pn, unsigned int s, float u, float v, int m) {
    float px = u * (float)m; float py = v * (float)m; float fx = floorf(px); float fy = floorf(py); int ix = (int)fx; int iy = (int)fy; float a = px - fx; float b = py - fy;
    float p = a * a * a * (a * (a * 6.0f - 15.0f) + 10.0f); float q = b * b * b * (b * (b * 6.0f - 15.0f) + 10.0f);
    float r0 = mix(gg(hh(s, wr(ix, m), wr(iy, m)), a, b), gg(hh(s, wr(ix + 1, m), wr(iy, m)), a - 1.0f, b), p); float r1 = mix(gg(hh(s, wr(ix, m), wr(iy + 1, m)), a, b - 1.0f), gg(hh(s, wr(ix + 1, m), wr(iy + 1, m)), a - 1.0f, b - 1.0f), p);
    return mix(r0, r1, q) * 1.25f;
}
FN(float, pf, unsigned int s, float u, float v, int m, int oct, float g) { float t = 0.0f; float a = 1.0f; float al = 0.0f; for (int k = 0; k < oct; k++) { t += a * pn(s + (unsigned int)k, u, v, m); al += a; a = a * g; m = m * 2; } return t / al * 1.5f; }
float u = (float)x / (float)w; float v = (float)z / (float)w; vec3 c = vec3(0.0f);
`
}

// `what`: ROCK, FLOOR or HEATH. Linear light, 1 the brightest; the material's base
// colour goes on top.
@ skin_texture GpuKit kit s name i what i seed → Texture {
    : i n SKIN_N
    : GkBuf out ( gk_dbuf_new kit * 4 * n n GK_F32 )
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev c `out` out ) ( gk_call_i64 c `what` what ) ( gk_call_i64 c `seed` seed )
    : ~ String src ( string_from ( grid_head ) )
    ( string_push_str src ( __skin_src ) )
    ( string_push_str src `
unsigned int s = (unsigned int)(long long)seed * 131u + (unsigned int)(long long)what * 17u; int k = (int)what;
float b = pf(s, u, v, 4, 7, 0.62f); float fine = pf(s + 20u, u, v, 48, 4, 0.7f); float wu = u + 0.02f * pf(s + 30u, u, v, 8, 3, 0.5f); float wv = v + 0.02f * pf(s + 40u, u, v, 8, 3, 0.5f);
if (k == 0) {
    float crack = 1.0f - fabsf(pn(s + 50u, wu, wv, 9)) * 9.0f; float crack2 = 1.0f - fabsf(pn(s + 51u, wu, wv, 26)) * 6.0f; float dark = fmaxf(fmaxf(crack, 0.0f), 0.7f * fmaxf(crack2, 0.0f));
    float li = sstep(0.10f, 0.35f, pf(s + 60u, u, v, 14, 5, 0.65f)); float bl = sstep(0.05f, 0.45f, pf(s + 70u, u, v, 7, 6, 0.65f));
    c = vec3(0.62f, 0.60f, 0.57f) * (1.0f + 0.55f * b + 0.45f * fine); c = mix(c, vec3(0.70f, 0.74f, 0.56f), 0.55f * li); c = mix(c, vec3(0.17f, 0.165f, 0.16f), 0.70f * bl); c = c * (1.0f - 0.65f * dark);
} else if (k == 1) {
    float moss = sstep(-0.1f, 0.25f, b); float litter = sstep(0.0f, 0.4f, pf(s + 60u, u, v, 10, 5, 0.6f));
    c = mix(vec3(0.80f, 0.56f, 0.40f), vec3(0.56f, 0.78f, 0.30f), moss); c = mix(c, vec3(0.55f, 0.34f, 0.22f), 0.6f * litter); c = c * (1.0f + 0.5f * fine);
} else {
    float red = sstep(0.0f, 0.35f, b); float pale = sstep(0.05f, 0.4f, pf(s + 60u, u, v, 11, 5, 0.65f)); float dark = sstep(0.05f, 0.4f, pf(s + 70u, u, v, 16, 5, 0.65f));
    c = mix(vec3(0.60f, 0.70f, 0.42f), vec3(0.74f, 0.46f, 0.34f), red); c = mix(c, vec3(0.98f, 0.95f, 0.78f), 0.45f * pale); c = mix(c, vec3(0.28f, 0.28f, 0.18f), 0.6f * dark); c = c * (1.0f + 0.5f * fine);
}
ST(out, 4 * gid, c.x); ST(out, 4 * gid + 1, c.y); ST(out, 4 * gid + 2, c.z); ST(out, 4 * gid + 3, 0.0f);
` )
    : b _r ( grid_run kit c `wg_skin` src n )
    : ( Vec f32 ) v ( grid_down kit out )
    : ( Slice f32 ) vs ( slice_from_vec [f32] v )
    : ( Vec u ) px ( vec_with_cap [u] * 3 * n n )
    : ~ i j 0
    ~ < j * n n {
        : ~ i q 0
        ~ < q 3 { ( vec_push [u] px # u # i + 0.5 * 255.0 ( linear_to_srgb ( f_clamp # f ( slice_at [f32] vs + * 4 j q ) 0.0 1.0 ) ) ) = q + q 1 }
        = j + j 1
    }
    ^ ( texture_new name ( image_of n n 3 px ) T )
}

// A place of the texture for something whose coordinates are metres: one copy every
// `across` m, turned so that its rows do not lie along the land's.
@ skin_ref i tex f across → TexRef { : ~ TexRef r ( tex_ref tex ) = . r su / 1.0 across = . r sv / 1.0 across = . r rot 0.6 ^ r }
