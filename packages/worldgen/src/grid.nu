// worldgen/grid.nu — square grids of numbers, on the host and on the device.
//
// A grid is n × n places `cell` metres apart, x running fastest. On the host it is a
// Vec f32, on the device a GkBuf of f32; a step over it is a checked kernel run once
// for every place.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/io.nu`
$ `stdlib/std/float.nu`
$ `deps/gpukit/src/checked.nu`
$ `deps/vmath/src/vmath.nu`

@ grid_buf GpuKit kit i n → GkBuf { ^ ( gk_dbuf_new kit * n n GK_F32 ) }

@ grid_up GpuKit kit ( Vec f32 ) v → GkBuf {
    : i n ( vec_len [f32] v )
    : GkBuf b ( gk_dbuf_new kit ? < n 4 4 n GK_F32 )
    ? > n 0 { : b _u ( gk_dbuf_upload_bytes kit ( gk_buf_view b 0 n ) ( gpu_bytes_f32 ( slice_from_vec [f32] v ) ) ) } {}
    ^ b
}

@ grid_down GpuKit kit GkBuf b → ( Vec f32 ) {
    : ( Vec f32 ) v ( vec_zeroed [f32] ( gk_buf_len b ) )
    : b _s ( gk_sync kit )
    : b _d ( gk_dbuf_download_bytes kit b ( gpu_bytes_f32 ( slice_from_vec [f32] v ) ) )
    ^ v
}

// The kernel over all n × n places. A kernel that does not build or run is said on
// stderr: it is a fault of this package, not of what it was asked.
@ grid_run GpuKit kit inout GkCall c s name String src i n → b {
    ( gk_call_i64 c `n` n )
    ? ( gk_run_checked_dev kit c name ( string_data src ) / + * n n 255 256 256 ) { ^ T } {}
    ( nurl_eprint `worldgen: ` ) ( nurl_eprint name ) ( nurl_eprint `: ` ) ( nurl_eprintln ( gk_checked_error c ) )
    ^ F
}

// What kernels over a grid begin with: the place (x, z) of the thread, and noise.
//   gn(seed, x, y)            gradient noise, about -1 … 1
//   fbm(seed, x, y, oct, g)   octaves of it, each g as strong as the one before
//   ridge(seed, x, y, oct)    sharp crests, 0 … 1
@ grid_head → s {
    ^ `
int w = (int)n; if (gid >= (long long)w * w) { return; }
int x = (int)(gid % w); int z = (int)(gid / w);
FN(unsigned int, hh, unsigned int s, int a, int b) { unsigned int h = (unsigned int)a * 73856093u ^ (unsigned int)b * 19349663u ^ s * 2654435761u; h = h ^ (h >> 16); h = h * 0x7feb352du; h = h ^ (h >> 15); h = h * 0x846ca68bu; return h ^ (h >> 16); }
FN(float, h01, unsigned int s, int a, int b) { return (float)(hh(s, a, b) >> 8) * 5.9604645e-8f; }
FN(float, gg, unsigned int h, float a, float b) {
    unsigned int k = h & 7u; float u = k < 4u ? a : b; float v = k < 4u ? b : a;
    return ((h & 8u) != 0u ? -u : u) + ((h & 16u) != 0u ? -0.5f * v : 0.5f * v);
}
FN(float, gn, unsigned int s, float px, float py) {
    float fx = floorf(px); float fy = floorf(py); int ix = (int)fx; int iy = (int)fy; float a = px - fx; float b = py - fy;
    float u = a * a * a * (a * (a * 6.0f - 15.0f) + 10.0f); float v = b * b * b * (b * (b * 6.0f - 15.0f) + 10.0f);
    float r0 = mix(gg(hh(s, ix, iy), a, b), gg(hh(s, ix + 1, iy), a - 1.0f, b), u); float r1 = mix(gg(hh(s, ix, iy + 1), a, b - 1.0f), gg(hh(s, ix + 1, iy + 1), a - 1.0f, b - 1.0f), u);
    return mix(r0, r1, v) * 1.25f;
}
FN(float, fbm, unsigned int s, float px, float py, int oct, float g) {
    float t = 0.0f; float a = 1.0f; float al = 0.0f;
    for (int k = 0; k < oct; k++) { t += a * gn(s + (unsigned int)k, px, py); al += a; a = a * g; float q = px * 1.6f - py * 1.2f + 31.7f; py = px * 1.2f + py * 1.6f - 17.3f; px = q; }
    return t / al * 1.4f;
}
FN(float, ridge, unsigned int s, float px, float py, int oct) {
    float t = 0.0f; float a = 1.0f; float al = 0.0f; float pr = 1.0f;
    for (int k = 0; k < oct; k++) { float r = 1.0f - fabsf(gn(s + (unsigned int)k, px, py)) * 1.35f; r = r < 0.0f ? 0.0f : r * r; t += a * r * pr; al += a; pr = r; a = a * 0.5f; float q = px * 1.6f - py * 1.2f + 11.7f; py = px * 1.2f + py * 1.6f - 27.3f; px = q; }
    return t / al;
}
FN(float, sstep, float a, float b, float v) { float t = clamp((v - a) / (b - a), 0.0f, 1.0f); return t * t * (3.0f - 2.0f * t); }
`
}

// `at(x, z)`: the grid `h`, its edge going on for ever.
@ grid_at_src → s { ^ `FN(float, at, int a, int b) { a = a < 0 ? 0 : (a >= w ? w - 1 : a); b = b < 0 ? 0 : (b >= w ? w - 1 : b); return LD(h, b * w + a); }
` }

@ grid_src s body → String {
    : ~ String o ( string_from ( grid_head ) )
    ( string_push_str o body )
    ^ o
}

@ grid_src_h s body → String {
    : ~ String o ( string_from ( grid_head ) )
    ( string_push_str o ( grid_at_src ) )
    ( string_push_str o body )
    ^ o
}

// From m × m to n × n over the same square, smoothly (Catmull-Rom).
@ grid_resize GpuKit kit GkBuf h i m i n → GkBuf {
    : GkBuf out ( grid_buf kit n )
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `h` h ) ( gk_call_dev c `out` out ) ( gk_call_i64 c `m` m )
    : b _r ( grid_run kit c `wg_resize` ( grid_src `
int q = (int)m; float k = (float)(q - 1) / (float)(w - 1); float px = (float)x * k; float pz = (float)z * k; int ix = (int)px; int iz = (int)pz; float fx = px - (float)ix; float fz = pz - (float)iz;
FN(float, cw, int i, float t) { float t2 = t * t; float t3 = t2 * t; return i == 0 ? -0.5f * t3 + t2 - 0.5f * t : (i == 1 ? 1.5f * t3 - 2.5f * t2 + 1.0f : (i == 2 ? -1.5f * t3 + 2.0f * t2 + 0.5f * t : 0.5f * t3 - 0.5f * t2)); }
float s = 0.0f;
for (int j = 0; j < 4; j++) { for (int i = 0; i < 4; i++) { int a = ix + i - 1; int b = iz + j - 1; a = a < 0 ? 0 : (a > q - 1 ? q - 1 : a); b = b < 0 ? 0 : (b > q - 1 ? q - 1 : b); s += cw(i, fx) * cw(j, fz) * LD(h, b * q + a); } }
ST(out, gid, s);
` ) n )
    ^ out
}

// `times` rounds of a small blur (1 2 1 both ways), each place moved by its share
// `k` of it.
@ grid_blur GpuKit kit GkBuf h i n i times f k → GkBuf {
    : ~ GkBuf a h
    : ~ GkBuf b ( grid_buf kit n )
    : ~ GkBuf other ( grid_buf kit n )
    : ~ i t 0
    ~ < t times {
        : ~ GkCall c ( gk_call_new )
        ( gk_call_dev_in c `h` a ) ( gk_call_dev c `out` b ) ( gk_call_f64 c `k` k )
        : b _r ( grid_run kit c `wg_blur` ( grid_src_h `
float s = 4.0f * at(x, z) + 2.0f * (at(x - 1, z) + at(x + 1, z) + at(x, z - 1) + at(x, z + 1)) + at(x - 1, z - 1) + at(x + 1, z - 1) + at(x - 1, z + 1) + at(x + 1, z + 1);
ST(out, gid, mix(at(x, z), s / 16.0f, (float)k));
` ) n )
        : GkBuf was a
        = a b
        = b ? == t 0 other was
        = t + t 1
    }
    ^ a
}

// The smallest and the largest number, and the one that `share` of all lie under.
: RowSpan { f lo f hi f at }

@ grid_span ( Vec f32 ) v f share → RowSpan {
    : ( Slice f32 ) s ( slice_from_vec [f32] v )
    : i n ( slice_len [f32] s )
    : ~ f lo 1.0e30
    : ~ f hi -1.0e30
    : ~ i k 0
    ~ < k n { : f x # f ( slice_at [f32] s k ) ? < x lo { = lo x } {} ? > x hi { = hi x } {} = k + k 1 }
    : ( Vec i ) hist ( vec_zeroed [i] 4096 )
    : ( Slice i ) hs ( slice_from_vec [i] hist )
    : f to / 4095.0 ( f_max 1.0e-9 - hi lo )
    = k 0
    ~ < k n { : i b # i * to - # f ( slice_at [f32] s k ) lo ( slice_put [i] hs b + 1 ( slice_at [i] hs b ) ) = k + k 1 }
    : ~ i left # i * share # f n
    = k 0
    ~ & < k 4095 > left ( slice_at [i] hs k ) { = left - left ( slice_at [i] hs k ) = k + k 1 }
    ^ @ RowSpan { lo hi + lo / # f k to }
}

// The number at a place between the grid's, in grid steps.
@ grid_at ( Slice f32 ) h i n f u f v → f {
    : f a ( f_clamp u 0.0 - # f n 1.000001 )
    : f b ( f_clamp v 0.0 - # f n 1.000001 )
    : i ix # i a
    : i iz # i b
    : f fx - a # f ix
    : f fz - b # f iz
    : i k + * iz n ix
    ^ ( f_lerp ( f_lerp # f ( slice_at [f32] h k ) # f ( slice_at [f32] h + k 1 ) fx ) ( f_lerp # f ( slice_at [f32] h + k n ) # f ( slice_at [f32] h + + k n 1 ) fx ) fz )
}
