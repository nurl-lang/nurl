// fluid3d/tests/view.nu — a quick picture of a Volume: one scattering of a sun, the
// sky all round, and the light of what is hot.

$ `stdlib/core/vec.nu`
$ `deps/vmath/src/vmath.nu`
$ `deps/scene3d/src/scene.nu`
$ `deps/image/src/image.nu`
$ `src/kit.nu`

: View { V3 eye V3 at f yfov i w i h V3 sun V3 back f gain }

@ view_volume GpuKit kit Volume v V3 from View e s path → b {
    : i n * * . v nx . v ny . v nz
    : GkBuf d ( fl_f32 kit n )
    : GkBuf t ( fl_f32 kit n )
    : b hot == ( vec_len [f32] . v heat ) n
    : b _u ( fl_upload kit d . v density )
    : b _w ? hot ( fl_upload kit t . v heat ) ( fl_fill kit t n 0.0 )
    : f cell / . . v size x # f . v nx
    : GkBuf lit ( fl_f32 kit n )
    : V3 sun ( v3_unit . e sun )
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `d` d ) ( gk_call_dev c `lit` lit ) ( gk_call_i64 c `gx` . v nx ) ( gk_call_i64 c `gy` . v ny ) ( gk_call_i64 c `gz` . v nz )
    ( gk_call_f64 c `sx` . sun x ) ( gk_call_f64 c `sy` . sun y ) ( gk_call_f64 c `sz` . sun z ) ( gk_call_f64 c `ext` * cell + . . v scatter x . . v absorb x )
    : b _a ( fl_go kit c `view_light` \ → String { ^ ( fl_join ( __dens ) `
if (gid >= (long long)nx * ny * nz) { return; } int i = (int)(gid % nx); int j = (int)((gid / nx) % ny); int k = (int)(gid / ((long long)nx * ny));
vec3 s = vec3((float)sx, (float)sy, (float)sz); vec3 p = vec3((float)i + 0.5f, (float)j + 0.5f, (float)k + 0.5f); float o = 0.0f; p = p + s * 1.2f;
for (int a = 0; a < 700; a++) { if (p.x < 0.0f || p.y < 0.0f || p.z < 0.0f || p.x > (float)nx || p.y > (float)ny || p.z > (float)nz) { break; } o += dens(p) * 1.5f; p = p + s * 1.5f; }
ST(lit, gid, expf(-o * (float)ext));
` ) } n )
    : Aff cam ( aff_look . e eye . e at ( v3 0.0 1.0 0.0 ) )
    : f hh ( float_tan * 0.5 . e yfov )
    : ( Vec f32 ) w ( vec_new [f32] )
    : ( @ v V3 ) p4 \ V3 a → v { ( push3 w a ) ( vec_push [f32] w # f32 0.0 ) }
    ( p4 ( v3_scale . cam x / * hh # f . e w # f . e h ) ) ( p4 ( v3_scale . cam y hh ) ) ( p4 . cam z ) ( p4 ( v3_scale ( v3_sub . cam t from ) / 1.0 cell ) )
    ( p4 sun ) ( p4 . e back )
    : GkBuf par ( fl_f32 kit 24 )
    : b _p ( fl_upload kit par w )
    : i px * . e w . e h
    : GkBuf out ( gk_dbuf_new kit / + * 3 px 3 4 GK_F32 )
    : ~ GkCall g ( gk_call_new )
    ( gk_call_dev_in g `d` d ) ( gk_call_dev_in g `t` t ) ( gk_call_dev_in g `lit` lit ) ( gk_call_dev_in g `par` par ) ( gk_call_bytes g `out` ( gk_bbuf_of out 0 * 3 px ) )
    ( gk_call_i64 g `gx` . v nx ) ( gk_call_i64 g `gy` . v ny ) ( gk_call_i64 g `gz` . v nz ) ( gk_call_i64 g `w` . e w ) ( gk_call_i64 g `hh` . e h )
    ( gk_call_f64 g `sca` * cell . . v scatter x ) ( gk_call_f64 g `abso` * cell . . v absorb x ) ( gk_call_f64 g `gain` . e gain ) ( gk_call_f64 g `glow` . v glow ) ( gk_call_f64 g `fw` . v forward )
    : b ok ( fl_go kit g `view_march` \ → String { ^ ( fl_join3 ( __dens ) ( __more ) `
if (gid >= w * hh) { return; } int px = (int)(gid % w); int py = (int)(gid / w); vec4 X = LDV4(par, 0); vec4 Y = LDV4(par, 4); vec4 Z = LDV4(par, 8); vec4 E = LDV4(par, 12); vec4 S = LDV4(par, 16); vec4 B = LDV4(par, 20);
float u = 2.0f * ((float)px + 0.5f) / (float)w - 1.0f; float v = 1.0f - 2.0f * ((float)py + 0.5f) / (float)hh; vec3 r = normalize(vec3(X.x, X.y, X.z) * u + vec3(Y.x, Y.y, Y.z) * v - vec3(Z.x, Z.y, Z.z)); vec3 o = vec3(E.x, E.y, E.z);
float t0 = 0.0f; float t1 = 1e9f; vec3 n3 = vec3((float)nx, (float)ny, (float)nz);
{ float a = (0.0f - o.x) / r.x; float b = (n3.x - o.x) / r.x; t0 = fmaxf(t0, fminf(a, b)); t1 = fminf(t1, fmaxf(a, b)); a = (0.0f - o.y) / r.y; b = (n3.y - o.y) / r.y; t0 = fmaxf(t0, fminf(a, b)); t1 = fminf(t1, fmaxf(a, b)); a = (0.0f - o.z) / r.z; b = (n3.z - o.z) / r.z; t0 = fmaxf(t0, fminf(a, b)); t1 = fminf(t1, fmaxf(a, b)); }
vec3 bg = vec3(B.x, B.y, B.z) * (0.75f + 0.25f * v); vec3 L = vec3(0.0f); float T = 1.0f;
unsigned int hs = (unsigned int)gid * 747796405u; hs = hs ^ (hs >> 15); hs = hs * 0x2c1b3c6du; hs = hs ^ (hs >> 12); float ds = 0.7f; float q = t0 + ds * (float)(hs & 65535u) / 65535.0f;
vec3 s3 = vec3(S.x, S.y, S.z); float cs = dot(r, s3); float g = (float)fw; float ph = (1.0f - g * g) / powf(1.0f + g * g - 2.0f * g * cs, 1.5f); ph = 0.5f * ph + 0.5f;
FN(vec3, black, float k) { if (k < 500.0f) { return vec3(0.0f); } float a = 1.0f / k; return vec3(expf(-14388.0f / 0.61f * (a - 0.00066667f)) , 1.55f * 0.32f * expf(-14388.0f / 0.55f * (a - 0.00066667f)), 0.075f * expf(-14388.0f / 0.465f * (a - 0.00066667f))); }
for (int a = 0; a < 3000 && q < t1 && T > 0.003f; a++) {
    vec3 p = o + r * q; float de = dens(p); float te = tem(p);
    if (de > 0.0005f) { float se = de * (float)(sca + abso) * ds; float tr = expf(-se); float li = lits(p); vec3 src = (bg * 8.0f * (li * ph) + bg * 1.3f) * (float)(sca / (sca + abso)); L += src * (T * (1.0f - tr)); L += black(te) * (T * ds * (float)glow * de * (float)abso); T = T * tr; }
    q += ds;
}
L += bg * T; L = L * (float)gain; L = vec3(L.x * (1.0f + L.x * 0.04f) / (1.0f + L.x), L.y * (1.0f + L.y * 0.04f) / (1.0f + L.y), L.z * (1.0f + L.z * 0.04f) / (1.0f + L.z));
ST(out, 3 * gid, clamp(powf(L.x, 0.4545f) * 255.0f, 0.0f, 255.0f)); ST(out, 3 * gid + 1, clamp(powf(L.y, 0.4545f) * 255.0f, 0.0f, 255.0f)); ST(out, 3 * gid + 2, clamp(powf(L.z, 0.4545f) * 255.0f, 0.0f, 255.0f));
` ) } px )
    : ( Vec u ) data ( vec_zeroed [u] * 4 ( gk_buf_len out ) )
    ? & ok ( gk_dbuf_download_bytes kit out ( slice_from_vec [u] data ) ) {} { ^ F }
    : b _t ( vec_truncate [u] data * 3 px )
    ^ ( image_save_png path ( image_of . e w . e h 3 data ) )
}

@ __dens → s {
    ^ `
int nx = (int)gx; int ny = (int)gy; int nz = (int)gz;
FN(long long, spot, vec3 p) { int i = (int)clamp(p.x, 0.0f, (float)nx - 1.001f); int j = (int)clamp(p.y, 0.0f, (float)ny - 1.001f); int k = (int)clamp(p.z, 0.0f, (float)nz - 1.001f); return ((long long)k * ny + j) * nx + i; }
FN(vec3, frac3, vec3 p) { p = vec3(clamp(p.x, 0.0f, (float)nx - 1.001f), clamp(p.y, 0.0f, (float)ny - 1.001f), clamp(p.z, 0.0f, (float)nz - 1.001f)); return p - vec3(floorf(p.x), floorf(p.y), floorf(p.z)); }
FN(float, dens, vec3 p) { p = p - vec3(0.5f); long long c = spot(p); vec3 f = frac3(p); long long e = c + (long long)nx * ny; return mix(mix(mix(LD(d, c), LD(d, c + 1), f.x), mix(LD(d, c + nx), LD(d, c + nx + 1), f.x), f.y), mix(mix(LD(d, e), LD(d, e + 1), f.x), mix(LD(d, e + nx), LD(d, e + nx + 1), f.x), f.y), f.z); }
`
}

@ __more → s {
    ^ `
FN(float, tem, vec3 p) { p = p - vec3(0.5f); long long c = spot(p); vec3 f = frac3(p); long long e = c + (long long)nx * ny; return mix(mix(mix(LD(t, c), LD(t, c + 1), f.x), mix(LD(t, c + nx), LD(t, c + nx + 1), f.x), f.y), mix(mix(LD(t, e), LD(t, e + 1), f.x), mix(LD(t, e + nx), LD(t, e + nx + 1), f.x), f.y), f.z); }
FN(float, lits, vec3 p) { p = p - vec3(0.5f); long long c = spot(p); vec3 f = frac3(p); long long e = c + (long long)nx * ny; return mix(mix(mix(LD(lit, c), LD(lit, c + 1), f.x), mix(LD(lit, c + nx), LD(lit, c + nx + 1), f.x), f.y), mix(mix(LD(lit, e), LD(lit, e + 1), f.x), mix(LD(lit, e + nx), LD(lit, e + nx + 1), f.x), f.y), f.z); }
`
}
