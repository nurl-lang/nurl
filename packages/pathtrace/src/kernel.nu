// pathtrace/kernel.nu — light transport, as the body of a checked kernel.
//
// A thread draws one pixel: `spp` paths, one ray at a time. The ray that looks for
// a light and the ray that goes on share one walk through the trees, so that all
// threads of a warp do the same thing at the same time.

$ `stdlib/core/string.nu`
$ `deps/bvh/src/kernel.nu`
$ `air.nu`
$ `ground.nu`
$ `things.nu`
$ `night.nu`

// Numbers from 0 to 1 that fill the square evenly: the first two dimensions of
// Sobol's sequence, shuffled and scrambled after Owen anew for every pair a path
// asks for (Burley 2020), so that `spp` samples are spread over the whole launch.
@ __k_random → s {
    ^ `
FN(unsigned int, rev32, unsigned int x) {
    x = (x >> 16) | (x << 16);
    x = ((x & 0x00ff00ffu) << 8) | ((x & 0xff00ff00u) >> 8);
    x = ((x & 0x0f0f0f0fu) << 4) | ((x & 0xf0f0f0f0u) >> 4);
    x = ((x & 0x33333333u) << 2) | ((x & 0xccccccccu) >> 2);
    return ((x & 0x55555555u) << 1) | ((x & 0xaaaaaaaau) >> 1);
}
FN(unsigned int, owen, unsigned int x, unsigned int seed) {
    x = x ^ (x * 0x3d20adeau); x = x + seed; x = x * ((seed >> 16) | 1u);
    x = x ^ (x * 0x05526c56u); return x ^ (x * 0x53a22864u);
}
FN(unsigned int, sobol1, unsigned int i) {
    unsigned int r = 0u; unsigned int v = 0x80000000u;
    while (i != 0u) { if ((i & 1u) != 0u) { r = r ^ v; } i = i >> 1; v = v ^ (v >> 1); }
    return r;
}
unsigned int pix_seed = 0u; unsigned int smp = 0u; unsigned int dim = 0u;
FN(vec2, rnd2) {
    unsigned int k = h32(pix_seed ^ (dim * 0x9e3779b9u)); dim++;
    unsigned int i = rev32(owen(rev32(smp), k));
    unsigned int x = rev32(owen(i, h32(k ^ 0xa511e9b3u)));
    unsigned int y = rev32(owen(rev32(sobol1(i)), h32(k ^ 0x63d83595u)));
    return vec2((float)(x >> 8) * 5.9604645e-8f, (float)(y >> 8) * 5.9604645e-8f);
}
`
}

// How far what stands at the height `root` leans in the wind, a metre of height: all
// parts of one tree have one root, and lean together.
@ __k_lean → s {
    ^ `
vec4 lean_w = LDV4(par, 48);
FN(vec2, lean_of, float root) {
    unsigned int h = h32(AS_UINT(root)); float a = (float)(h & 1023u) * 0.0061359f; float b = (float)((h >> 10) & 1023u) * 0.0061359f; float f = 0.8f + (float)((h >> 20) & 1023u) * 0.0006f; float t = lean_w.z;
    float k = 0.5f + 0.3f * sinf(t * f + a) + 0.14f * sinf(t * f * 2.3f + b) + 0.06f * sinf(t * 5.1f * f + a + b); float q = 0.16f * sinf(t * f * 1.37f + b);
    return vec2(lean_w.x * k - lean_w.y * q, lean_w.y * k + lean_w.x * q);
}
`
}

@ __k_tools → s {
    ^ `
FN(vec3, oct3, float w) {
    unsigned int b = AS_UINT(w);
    float x = (float)(b & 65535u) * 3.0518044e-5f - 1.0f; float y = (float)(b >> 16) * 3.0518044e-5f - 1.0f;
    float z = 1.0f - fabsf(x) - fabsf(y);
    if (z < 0.0f) { float ox = x; x = (1.0f - fabsf(y)) * (ox < 0.0f ? -1.0f : 1.0f); y = (1.0f - fabsf(ox)) * (y < 0.0f ? -1.0f : 1.0f); }
    return normalize(vec3(x, y, z));
}
FN(vec3, axis_x, vec3 n) { float s = n.z < 0.0f ? -1.0f : 1.0f; float a = -1.0f / (s + n.z); return vec3(1.0f + s * n.x * n.x * a, s * n.x * n.y * a, -s * n.x); }
FN(float, lum, vec3 c) { return 0.2126f * c.x + 0.7152f * c.y + 0.0722f * c.z; }
FN(vec3, unpack_rgb, float w) { unsigned int b = AS_UINT(w); return vec3((float)(b & 255u), (float)((b >> 8) & 255u), (float)((b >> 16) & 255u)) * 0.0039215689f; }
FN(vec3, linear3, vec3 c) { return c * (c * (c * 0.305306011f + 0.682171111f) + 0.012522878f); }
// (every path ends its texture reads on one pixel of the four around, picked by
// how near it is: the mean is the bilinear picture)
FN(int, wrapped, int i, int n, unsigned int mode) {
    if (mode == 2u) { return i < 0 ? 0 : (i >= n ? n - 1 : i); }
    int m = mode == 1u ? 2 * n : n;
    int r = i % m; if (r < 0) { r += m; }
    return r >= n ? 2 * n - 1 - r : r;
}
FN(vec4, texel, long long at, float u, float v, vec2 j) {
    // at: of a texture reference in mats
    vec4 r0 = LDV4(mats, at); vec4 r1 = LDV4(mats, at + 4);
    long long t = (long long)(AS_UINT(r0.x) - 1u) * 4;
    vec4 ds = LDV4(tdesc, t);
    int w = (int)AS_UINT(ds.y); int h = (int)AS_UINT(ds.z); unsigned int fl = AS_UINT(ds.w);
    float x = u * r0.y; float y = v * r0.z;
    if (r0.w != 0.0f) { float c = cosf(r0.w); float s = sinf(r0.w); float x2 = c * x + s * y; y = c * y - s * x; x = x2; }
    x = (x + r1.x) * (float)w; y = (y + r1.y) * (float)h;
    if ((fl & 2u) == 0u) { x += j.x - 0.5f; y += j.y - 0.5f; }
    if (!(fabsf(x) < 1e9f && fabsf(y) < 1e9f)) { return vec4(1.0f); }
    int ix = wrapped((int)floorf(x), w, (fl >> 2) & 3u); int iy = wrapped((int)floorf(y), h, (fl >> 4) & 3u);
    unsigned int p = LD32(texels, ((long long)AS_UINT(ds.x) + (long long)iy * w + ix) * 4);
    vec3 c = vec3((float)(p & 255u), (float)((p >> 8) & 255u), (float)((p >> 16) & 255u)) * 0.0039215689f;
    if ((fl & 1u) != 0u) { c = linear3(c); }
    return vec4(c, (float)(p >> 24) * 0.0039215689f);
}
`
}

// The sky: a picture round about, its middle at -Z, the top at +Y.
@ __k_sky → s {
    ^ `
FN(vec3, sky_at, vec3 dir, bool behind) {
    float u = 0.5f + atan2f(dir.x, -dir.z) * 0.15915494f; float v = acosf(clamp(dir.y, -1.0f, 1.0f)) * 0.31830989f;
    float x = u * sky_w - 0.5f; float y = v * sky_h - 0.5f;
    int x0 = (int)floorf(x); int y0 = (int)floorf(y); float fx = x - (float)x0; float fy = y - (float)y0;
    int w = (int)sky_w; int h = (int)sky_h;
    int xa = (x0 + w) % w; int xb = (x0 + 1 + w) % w; int ya = y0 < 0 ? 0 : (y0 >= h ? h - 1 : y0); int yb = y0 + 1 >= h ? h - 1 : y0 + 1;
    vec4 a = mix(behind ? LDV4(clear, ((long long)ya * w + xa) * 4) : LDV4(sky, ((long long)ya * w + xa) * 4), behind ? LDV4(clear, ((long long)ya * w + xb) * 4) : LDV4(sky, ((long long)ya * w + xb) * 4), fx);
    vec4 b = mix(behind ? LDV4(clear, ((long long)yb * w + xa) * 4) : LDV4(sky, ((long long)yb * w + xa) * 4), behind ? LDV4(clear, ((long long)yb * w + xb) * 4) : LDV4(sky, ((long long)yb * w + xb) * 4), fx);
    vec4 c = mix(a, b, fy);
    return vec3(c.x, c.y, c.z);
}
FN(float, sky_pdf, vec3 dir) {
    float u = 0.5f + atan2f(dir.x, -dir.z) * 0.15915494f; float cy = clamp(dir.y, -1.0f, 1.0f); float v = acosf(cy) * 0.31830989f;
    int w = (int)sky_w; int h = (int)sky_h; int x = (int)(u * sky_w); int y = (int)(v * sky_h);
    x = x >= w ? w - 1 : (x < 0 ? 0 : x); y = y >= h ? h - 1 : y;
    float s = sqrtf(fmaxf(1e-8f, 1.0f - cy * cy));
    return LDV4(sky, ((long long)y * w + x) * 4).w / (s * 19.739209f);
}
`
}

// What a surface does with light. All of it in the frame of the shading normal
// (+z), `wo` towards where the path came from.
@ __k_surface → s {
    ^ `
vec3 mb = vec3(0.0f); float m_metal = 0.0f; float m_ax = 1.0f; float m_ay = 1.0f; float m_trans = 0.0f; float m_through = 0.0f;
vec3 m_ttint = vec3(1.0f); vec3 m_f0 = vec3(0.04f); vec3 m_sheen = vec3(0.0f); float m_shr = 0.5f; float m_coat = 0.0f; float m_ca = 0.001f;
float m_eta = 1.5f; bool m_thin = false; float p_spec = 0.0f; float p_diff = 0.0f; float p_glass = 0.0f; float p_thr = 0.0f; float p_coat = 0.0f; float m_kd = 0.0f; float m_under = 1.0f; float m_f90 = 1.0f; vec3 m_more = vec3(1.0f); float m_glmore = 1.0f; int m_slot = 0; float m_cmore = 1.0f; vec3 m_es = vec3(0.0f);
vec3 bs_f = vec3(0.0f); float bs_pdf = 0.0f;
FN(float, p5, float x) { float y = x * x; return y * y * x; }
FN(float, fresnel, float c, float eta) {
    float s2 = (1.0f - c * c) / (eta * eta);
    if (s2 >= 1.0f) { return 1.0f; }
    float ct = sqrtf(1.0f - s2);
    float a = (eta * c - ct) / (eta * c + ct); float b = (c - eta * ct) / (c + eta * ct);
    return 0.5f * (a * a + b * b);
}
FN(float, ggx_d, vec3 h, float ax, float ay) { float k = sq(h.x / ax) + sq(h.y / ay) + h.z * h.z; return 0.31830989f / (ax * ay * k * k); }
FN(float, ggx_l, vec3 v, float ax, float ay) { return 0.5f * (sqrtf(1.0f + (sq(ax * v.x) + sq(ay * v.y)) / fmaxf(v.z * v.z, 1e-12f)) - 1.0f); }
FN(vec3, ggx_h, vec3 v, float ax, float ay, vec2 r) {
    vec3 t = normalize(vec3(ax * v.x, ay * v.y, v.z));
    float z = (1.0f - r.y) * (1.0f + t.z) - t.z; float s = sqrtf(clamp(1.0f - z * z, 0.0f, 1.0f)); float ph = 6.2831853f * r.x;
    vec3 h = vec3(s * cosf(ph), s * sinf(ph), z) + t;
    return normalize(vec3(ax * h.x, ay * h.y, fmaxf(h.z, 1e-6f)));
}
// (the share a rough mirror gives back: x of its reflectance, y of the rim's)
FN(vec2, share_of, float nv, float rough, int slot) {
    int b = slot * 1024;
    float x = clamp(sqrtf(nv) * 32.0f - 0.5f, 0.0f, 31.0f); float y = clamp(rough * 31.0f, 0.0f, 31.0f);
    int xa = (int)x; int ya = (int)y; int xb = xa < 31 ? xa + 1 : 31; int yb = ya < 31 ? ya + 1 : 31; float fx = x - (float)xa; float fy = y - (float)ya;
    vec4 v = mix(mix(LDV4(share, (b + ya * 32 + xa) * 4), LDV4(share, (b + ya * 32 + xb) * 4), fx), mix(LDV4(share, (b + yb * 32 + xa) * 4), LDV4(share, (b + yb * 32 + xb) * 4), fx), fy);
    return vec2(v.x, v.y);
}
FN(vec3, fres, float vh) {
    // a mirror's colour at the angle: metal by Schlick, glass and the rest exactly
    vec3 m = mb + (vec3(1.0f) - mb) * p5(1.0f - vh);
    vec3 d = m_trans > 0.0f ? vec3(fresnel(vh, m_eta)) : m_f0 + (vec3(m_f90) - m_f0) * p5(1.0f - vh);
    return mix(d, m, m_metal);
}
// How often each way of going on is tried, for the way wo.
FN(void, plan, vec3 wo, float rough) {
    vec3 f0 = mix(m_f0, mb, m_metal); float f90 = mix(m_f90, 1.0f, m_metal);
    vec2 sh = share_of(wo.z, rough, 0); float lost = 1.0f / fmaxf(sh.x + sh.y, 0.05f) - 1.0f;
    m_more = vec3(1.0f) + f0 * lost; m_glmore = m_trans > 0.0f && m_slot > 0 ? 1.0f / fmaxf(share_of(wo.z, rough, m_slot).x, 0.05f) : 1.0f;
    vec3 es = (f0 * sh.x + vec3(f90 * sh.y)) * m_more; m_es = es;
    float ec = 0.0f;
    if (m_coat > 0.0f) { vec2 sc = share_of(wo.z, sqrtf(m_ca), 0); m_cmore = 1.0f + 0.04f * (1.0f / fmaxf(sc.x + sc.y, 0.05f) - 1.0f); ec = m_coat * (0.04f * sc.x + sc.y) * m_cmore; }
    m_under = 1.0f - ec;
    m_kd = (1.0f - m_metal) * (1.0f - m_trans) * (1.0f - fmaxf(es.x, fmaxf(es.y, es.z)));
    float gl = (1.0f - m_metal) * m_trans;
    float ws = lum(es) * (1.0f - gl); float wd = m_kd * (1.0f - m_through) * fmaxf(lum(mb), 0.02f) + 0.3f * lum(m_sheen);
    float wt = m_kd * m_through * fmaxf(lum(mb * m_ttint), 0.02f);
    p_coat = ec; float rest = (1.0f - ec) / fmaxf(ws + wd + wt + gl, 1e-6f);
    p_spec = ws * rest; p_diff = wd * rest; p_thr = wt * rest; p_glass = gl * rest;
}
// f · cos and the density of wi over all ways.
FN(void, scatter, vec3 wo, vec3 wi) {
    bs_f = vec3(0.0f); bs_pdf = 0.0f;
    float nv = wo.z; float nl = wi.z;
    if (nv <= 0.0f || nl == 0.0f) { return; }
    float gl = (1.0f - m_metal) * m_trans;
    if (nl > 0.0f) {
        vec3 h = normalize(wo + wi); float vh = clamp(dot(wo, h), 0.0f, 1.0f);
        float d = ggx_d(h, m_ax, m_ay); float lv = ggx_l(wo, m_ax, m_ay); float ll = ggx_l(wi, m_ax, m_ay);
        float base = d / (4.0f * nv); vec3 f = fres(vh);
        float pv = base / (1.0f + lv);
        bs_f = f * mix(m_more, vec3(m_glmore), gl) * (base / (1.0f + lv + ll));
        bs_pdf = pv * (p_spec + p_glass * f.x);
        bs_f += mb * (m_kd * (1.0f - m_through) * nl * 0.31830989f);
        bs_pdf += p_diff * nl * 0.31830989f;
        if (lum(m_sheen) > 0.0f) {
            float a = fmaxf(m_shr * m_shr, 0.01f); float sn = sqrtf(fmaxf(0.0f, 1.0f - h.z * h.z));
            float ds = (2.0f + 1.0f / a) * powf(sn, 1.0f / a) * 0.15915494f;
            bs_f += m_sheen * (ds * nl / (4.0f * (nl + nv - nl * nv)));
        }
        if (m_coat > 0.0f) {
            float dc = ggx_d(h, m_ca, m_ca); float cv = ggx_l(wo, m_ca, m_ca); float cl = ggx_l(wi, m_ca, m_ca);
            float bc = dc / (4.0f * nv); float fc = m_coat * (0.04f + 0.96f * p5(1.0f - vh));
            bs_f = bs_f * m_under + vec3(m_cmore * fc * bc / (1.0f + cv + cl));
            bs_pdf += p_coat * bc / (1.0f + cv);
        }
    } else {
        bs_f = mb * m_ttint * (m_kd * m_through * -nl * 0.31830989f);
        bs_pdf = p_thr * -nl * 0.31830989f;
        if (gl > 0.0f) {
            if (m_thin) {
                vec3 wr = vec3(wi.x, wi.y, -wi.z); vec3 h = normalize(wo + wr); float vh = clamp(dot(wo, h), 0.0f, 1.0f);
                float d = ggx_d(h, m_ax, m_ay); float lv = ggx_l(wo, m_ax, m_ay); float ll = ggx_l(wr, m_ax, m_ay);
                float base = d / (4.0f * nv); float f = fresnel(vh, m_eta);
                bs_f += mb * (m_glmore * gl * (1.0f - f) * base / (1.0f + lv + ll)); bs_pdf += p_glass * (1.0f - f) * base / (1.0f + lv);
            } else {
                vec3 h = normalize(wo + wi * m_eta); if (h.z < 0.0f) { h = -h; }
                float oh = dot(wo, h); float ih = dot(wi, h);
                if (oh > 0.0f && ih < 0.0f) {
                    float d = ggx_d(h, m_ax, m_ay); float lv = ggx_l(wo, m_ax, m_ay); float ll = ggx_l(wi, m_ax, m_ay);
                    float f = fresnel(oh, m_eta); float den = sq(ih + oh / m_eta); float jac = -ih / den;
                    float c = d * oh * jac / nv;
                    bs_f += mb * (m_glmore * gl * (1.0f - f) * c / ((1.0f + lv + ll) * m_eta * m_eta)); bs_pdf += p_glass * (1.0f - f) * c / (1.0f + lv);
                }
            }
        }
        bs_f = bs_f * m_under;
    }
}
// A way to go on; (0 0 0) for none.
FN(vec3, choose, vec3 wo, vec2 r, vec2 q) {
    float u = q.x;
    if (u < p_diff + p_thr) {
        float s = sqrtf(r.x); float ph = 6.2831853f * r.y; float z = sqrtf(fmaxf(0.0f, 1.0f - r.x));
        return vec3(s * cosf(ph), s * sinf(ph), u < p_diff ? z : -z);
    }
    u -= p_diff + p_thr;
    bool co = u < p_coat;
    vec3 h = co ? ggx_h(wo, m_ca, m_ca, r) : ggx_h(wo, m_ax, m_ay, r);
    float vh = dot(wo, h);
    vec3 up = h * (2.0f * vh) - wo;
    u -= p_coat;
    if (co || u < p_spec) { return up.z > 0.0f ? up : vec3(0.0f); }
    float f = fresnel(vh, m_eta);
    if (q.y < f) { return up.z > 0.0f ? up : vec3(0.0f); }
    if (m_thin) { return up.z > 0.0f ? vec3(up.x, up.y, -up.z) : vec3(0.0f); }
    float s2 = (1.0f - vh * vh) / (m_eta * m_eta);
    if (s2 >= 1.0f) { return vec3(0.0f); }
    vec3 dn = h * (vh / m_eta - sqrtf(1.0f - s2)) - wo * (1.0f / m_eta);
    return dn.z < 0.0f ? dn : vec3(0.0f);
}
`
}

// The lamps: one is picked by its share of the light; `li` its radiance over the
// density, `ld` the way to it, `lt` how far, `lpdf` the density over directions (0:
// a point, which no ray can meet).
@ __k_lamps → s {
    ^ `
vec3 li = vec3(0.0f); vec3 ld = vec3(0.0f); float lt = 0.0f; float lpdf = 0.0f;
FN(bool, lamp, vec3 at, vec2 r, vec2 q) {
    float x = q.x * (float)nlights; int k = (int)x; if (k >= (int)nlights) { k = (int)nlights - 1; }
    long long b = (long long)k * 16;
    if (x - (float)k >= LDV4(lights, b + 8).w) { b = (long long)AS_UINT(LDV4(lights, b + 12).w) * 16; }
    vec4 a0 = LDV4(lights, b); vec4 a1 = LDV4(lights, b + 4); vec4 a2 = LDV4(lights, b + 8); vec4 a3 = LDV4(lights, b + 12);
    int kind = (int)AS_UINT(a0.w); vec3 c = vec3(a0.x, a0.y, a0.z); vec3 e = vec3(a3.x, a3.y, a3.z); float pick = a1.w;
    if (pick <= 0.0f) { return false; }
    if (kind >= 2) {
        // (a ball of the lamp's radius: the shadow is as soft)
        vec3 w = c - at; float d2 = dot(w, w); if (d2 <= 1e-12f) { return false; }
        float dist = sqrtf(d2); vec3 dir = w * (1.0f / dist); float at2 = 1.0f / d2;
        if (kind == 3) { float cs = -dot(dir, vec3(a2.x, a2.y, a2.z)); float f = clamp((cs - a1.z) / fmaxf(a1.y - a1.z, 1e-4f), 0.0f, 1.0f); at2 = at2 * f * f; }
        if (a1.x > 0.0f) { vec3 tx = axis_x(dir); vec3 ty = cross(dir, tx); float rr = a1.x * sqrtf(r.x); float ph = 6.2831853f * r.y; w += tx * (rr * cosf(ph)) + ty * (rr * sinf(ph)); dist = length(w); dir = w * (1.0f / dist); }
        ld = dir; lt = dist; lpdf = 0.0f; li = e * (at2 / pick);
        return at2 > 0.0f;
    }
    vec3 s1 = vec3(a1.x, a1.y, a1.z); vec3 s2 = vec3(a2.x, a2.y, a2.z);
    float u = r.x; float v = r.y;
    if (kind == 0) { float su = sqrtf(u); u = 1.0f - su; v = v * su; }
    vec3 w = c + s1 * u + s2 * v - at; vec3 n = cross(s1, s2); float area = length(n) * (kind == 0 ? 0.5f : 1.0f);
    float d2 = dot(w, w); if (d2 <= 1e-12f || area <= 0.0f) { return false; }
    float dist = sqrtf(d2); vec3 dir = w * (1.0f / dist); float cs = -dot(dir, n) / length(n);
    if (kind == 0) { cs = fabsf(cs); }
    if (cs <= 1e-6f) { return false; }
    ld = dir; lt = dist; lpdf = pick * d2 / (cs * area); li = e * (1.0f / lpdf);
    // (a rectangle has no surface that a ray could meet)
    if (kind == 1) { lpdf = 0.0f; }
    return true;
}
`
}

// Which parts a scene needs: what is not there costs nothing.
: Needs { b two_trees b holes b land b clouds b air b smoke b splats b night b wind }

@ __k_main Needs n → String {
    : ~ String o ( string_from `
// a block of threads draws 16 × 16 pixels, 32 threads that go together 8 × 4 of them:
// their rays meet the same things
int tiles = ((int)width + 15) / 16; int tb = (int)(gid >> 8); int tt = (int)(gid & 255);
int px = (tb % tiles) * 16 + (tt & 7) + ((tt >> 5) & 1) * 8; int py = (tb / tiles) * 16 + ((tt >> 3) & 3) + (tt >> 6) * 4;
if (px >= (int)width || py >= (int)height) { return; }
pix_seed = h32((unsigned int)px + h32((unsigned int)py + h32((unsigned int)seed)));
vec4 c0 = LDV4(par, 0); vec4 c1 = LDV4(par, 4); vec4 c2 = LDV4(par, 8); vec4 c3 = LDV4(par, 12); vec4 c4 = LDV4(par, 16);
vec4 s0 = LDV4(par, 20); vec4 s1 = LDV4(par, 24);
vec3 sun_d = vec3(s0.x, s0.y, s0.z); vec3 sun_l = vec3(s1.x, s1.y, s1.z); float sun_x = s0.w; float sun_pdf = 1.0f / (6.2831853f * sun_x);
FN(bool, in_sun, vec3 d) { vec3 c = cross(d, sun_d); return dot(d, sun_d) > 0.0f && dot(c, c) <= sun_x * (2.0f - sun_x); }
bool has_sun = lum(sun_l) > 0.0f; bool has_sky = s1.w > 0.0f; bool has_lamps = nlights > 0;
float pick_n = (has_sun ? 1.0f : 0.0f) + (has_sky ? 1.0f : 0.0f) + (has_lamps ? 1.0f : 0.0f); float pick_p = pick_n > 0.0f ? 1.0f / pick_n : 0.0f;
vec3 sum = vec3(0.0f); vec3 sum_a = vec3(0.0f); vec3 sum_n = vec3(0.0f); float sum_z = 0.0f; float sum_l2 = 0.0f; float sum_cov = 0.0f;
int s = 0; bool alive = false; bool shadow = false; bool go_on = false; int depth = 0; int pass = 0; bool noted = false; bool seen = false;
vec3 ro = vec3(0.0f); vec3 rd = vec3(0.0f); float rmin = 0.0f; float rmax = 0.0f;
vec3 no = vec3(0.0f); vec3 nd = vec3(0.0f); float nmin = 0.0f;
vec3 thr = vec3(1.0f); vec3 L = vec3(0.0f); vec3 pend = vec3(0.0f); vec3 inside = vec3(0.0f); float pdfb = 0.0f; float spread = 0.0f; bool in_water = false; vec3 amb = vec3(LD(par, 29), LD(par, 30), LD(par, 31));
vec3 al = vec3(0.0f); vec3 nn = vec3(0.0f); float zz = 0.0f;
while (true) {
    if (!alive) {
        if (s >= (int)spp) { break; }
        smp = (unsigned int)sample0 + (unsigned int)s; dim = 0u; s++;
        vec2 j = rnd2(); vec2 a = rnd2();
        // a tent over two pixels: smooth edges without ringing
        float fx = j.x < 0.5f ? sqrtf(2.0f * j.x) - 1.0f : 1.0f - sqrtf(2.0f - 2.0f * j.x); float fy = j.y < 0.5f ? sqrtf(2.0f * j.y) - 1.0f : 1.0f - sqrtf(2.0f - 2.0f * j.y);
        float x = 2.0f * ((float)px + 0.5f + fx * 0.75f) / (float)width - 1.0f; float y = 1.0f - 2.0f * ((float)py + 0.5f + fy * 0.75f) / (float)height;
        vec3 ax = vec3(c0.x, c0.y, c0.z); vec3 ay = vec3(c1.x, c1.y, c1.z); vec3 az = vec3(c2.x, c2.y, c2.z); vec3 eye = vec3(c3.x, c3.y, c3.z);
        if (c2.w > 0.0f) { ro = eye + ax * (x * c0.w) + ay * (y * c1.w); rd = -az; }
        else {
            vec3 dir = ax * (x * c0.w) + ay * (y * c1.w) - az;
            if (c3.w > 0.0f) {
                float lr = sqrtf(a.x); float ph = 6.2831853f * a.y;
                if (c4.y > 2.5f) { float bl = floorf(c4.y); float k = floorf(a.y * bl); float f = a.y * bl - k; float p0 = 6.2831853f * k / bl; float p1 = 6.2831853f * (k + 1.0f) / bl;
                    vec2 q = mix(vec2(cosf(p0), sinf(p0)), vec2(cosf(p1), sinf(p1)), f) * lr; lr = length(q); ph = atan2f(q.y, q.x); }
                vec3 off = (ax * cosf(ph) + ay * sinf(ph)) * (lr * c3.w); dir = dir * c4.x - off; ro = eye + off;
            } else { ro = eye; }
            rd = normalize(dir);
        }
        rmin = 0.0f; rmax = 1e30f; alive = true; shadow = false; depth = 0; pass = 0; noted = false; seen = false; thr = vec3(1.0f); L = vec3(0.0f); in_water = LD(par, 35) > 0.5f; inside = in_water ? vec3(LD(gp, 16), LD(gp, 17), LD(gp, 18)) : vec3(0.0f); pdfb = -1.0f;
        al = vec3(0.0f); nn = vec3(0.0f); zz = 0.0f;
    }
` )
    ? . n two_trees {
        ( string_push_str o `
    float bt = rmax; int btri = -1; int binst = -1; float bu = 0.0f; float bv = 0.0f;
    for (int tr = 0; tr < 2; tr++) {
        int tp = tr == 0 ? (int)top : (int)top2;
        if (tp >= 0 && !(shadow && btri >= 0)) { if (walk(ro, rd, rmin, bt, ` )
        ( string_push_str o ? . n holes `false` `shadow` )
        ( string_push_str o `, tp)) { bt = hit_t; btri = hit_tri; binst = hit_inst; bu = hit_u; bv = hit_v; } }
    }
    bool hit = btri >= 0; hit_t = bt; hit_tri = btri; hit_inst = binst; hit_u = bu; hit_v = bv;
` )
    } {
        ( string_push_str o `
    bool hit = walk(ro, rd, rmin, rmax, ` )
        ( string_push_str o ? . n holes `false` `shadow` )
        ( string_push_str o `, (int)top);
` )
    }
    ( string_push_str o `
    int what = 0; if (!hit) { hit_t = rmax; }
` )
    ? . n land {
        ( string_push_str o `
    for (int fw = 0; fw < 2; fw++) {
        if (fw == 1 && !g_wet || shadow && hit) { break; }
        if (field(fw == 1, ro, rd, rmin, hit_t)) {
            // light finds its way out of the water
            if (fw == 1 && shadow && rd.y > 0.0f) { vec4 wa = LDV4(gp, 16); float wl = f_t - rmin; pend = pend * vec3(expf(-wa.x * wl), expf(-wa.y * wl), expf(-wa.z * wl)) * 0.96f; }
            else { hit = true; what = fw + 1; hit_t = f_t; }
        }
    }
` )
    } {}
    ? | . n air . n smoke { ( string_push_str o `    vec3 vat = vec3(0.0f); float vg = 0.0f;
` ) } {}
    ? . n air {
        ( string_push_str o `
    if (!in_water) {
        float far_ = hit ? hit_t : fminf(rmax, 1e5f); float ms = m_mist.x * expf(-fmaxf(ro.y - m_mist.y, -m_mist.z) / m_mist.z); float mk_ = rd.y / m_mist.z; float ak = fabsf(mk_ * far_) < 1e-4f ? far_ : (1.0f - expf(-clamp(mk_ * far_, -40.0f, 80.0f))) / mk_;
        if (shadow) { float o = expf(-ms * ak); pend = pend * o; }
        else {
            vec2 u = rnd2(); float tm = 1e30f; float ta = 1e30f;
            if (ms > 0.0f) { float q = -logf(1.0f - u.x) / ms; if (fabsf(mk_) < 1e-7f) { tm = q; } else { float a = 1.0f - q * mk_; if (a > 0.0f) { tm = -logf(a) / mk_; } } }
            float sa = (air_s.x + air_s.y + air_s.z) * 0.33333f; if (hit && sa > 0.0f) { ta = -logf(1.0f - u.y) / sa; }
            float tc = fminf(tm, ta); float tw_ = fminf(tc, hit ? hit_t : 1e30f);
            if (hit && sa > 0.0f) { thr = thr * vec3(expf((sa - air_s.x) * tw_), expf((sa - air_s.y) * tw_), expf((sa - air_s.z) * tw_)); }
            if (tc < (hit ? hit_t : 1e30f) && tc < 1e5f) {
                if (ta < tm) { thr = thr * air_s * (0.97f / sa); vg = 0.15f; } else { thr = thr * vec3(LD(par, 36), LD(par, 37), LD(par, 38)); vg = LD(par, 39); }
                hit = true; what = 3; hit_t = tc; vat = ro + rd * tc;
            }
        }
    }
` )
    } {}
    ? . n smoke { ( string_push_str o ( _smoke_step_src ) ) } {}
    ? . n clouds {
        ( string_push_str o `
    if (!shadow && !in_water && (depth == 0 || pdfb < 0.0f)) {
        vec3 c = cloud_walk(ro, rd, hit ? hit_t : 1e30f, vec3(LD(cp, 16), LD(cp, 17), LD(cp, 18)), vec3(LD(cp, 20), LD(cp, 21), LD(cp, 22)), vec3(LD(cp, 24), LD(cp, 25), LD(cp, 26)), 80);
        if (cw_t < 1.0f) { float f = expf(-cw_z / 45000.0f); L += thr * mix(sky_at(rd, true) * (1.0f - cw_t), c, f); thr = thr * cw_t; if (!noted && depth == 0) { al = vec3(1.0f) * (1.0f - cw_t); } }
    }
` )
    } {}
    ? . n holes {} {
        ( string_push_str o `
    if (shadow) {
        if (!hit) { L += pend; }
        shadow = false;
        if (go_on) { ro = no; rd = nd; rmin = nmin; rmax = 1e30f; continue; }
        hit = false; alive = false;
    } else
` )
    }
    ( string_push_str o `
    if (!hit) {
` )
    ? . n holes {
        ( string_push_str o `
        if (shadow) {
            L += pend; shadow = false; pass = 0;
            if (go_on) { ro = no; rd = nd; rmin = nmin; rmax = 1e30f; continue; }
            alive = false;
        } else {
` )
    } { ( string_push_str o `        {
` ) }
    ( string_push_str o `
            vec3 e = vec3(0.0f);
            if (has_sky || s1.w < 0.0f) {
                e = sky_at(rd, depth == 0 || pdfb < 0.0f); float w = 1.0f;
                if (pdfb > 0.0f && has_sky) { float p = sky_pdf(rd) * pick_p; w = pdfb * pdfb / (pdfb * pdfb + p * p); }
                e = e * w;
            }
            NIGHTSKY
            if (has_sun && in_sun(rd)) { float w = 1.0f; if (pdfb > 0.0f) { float p = sun_pdf * pick_p; w = pdfb * pdfb / (pdfb * pdfb + p * p); } e += sun_l * w * SUNCLOUD; }
            L += thr * e; alive = false;
            if (!noted) { al = depth == 0 ? vec3(1.0f) : al; nn = vec3(0.0f); zz = 0.0f; }
        }
    } else if (alive) {
        vec3 at = ro + rd * hit_t; vec2 tj = rnd2(); long long mk = 0; float tu = 0.0f; float tv = 0.0f; vec3 tint = vec3(1.0f); float alpha = 1.0f; vec3 ng = vec3(0.0f, 1.0f, 0.0f); vec3 ns = ng;
        vec3 tw = vec3(1.0f, 0.0f, 0.0f); float side = 1.0f; int li0 = -1; int lk = -1; float more_rough = 0.0f; float foam = 0.0f;
        if (what == 0) {
            vec4 r0 = LDV4(bvh_i, (long long)hit_inst * 16); vec4 r1 = LDV4(bvh_i, (long long)hit_inst * 16 + 4); vec4 r2 = LDV4(bvh_i, (long long)hit_inst * 16 + 8); vec4 r3 = LDV4(bvh_i, (long long)hit_inst * 16 + 12);
            long long ta = (long long)hit_tri * 16;
            vec4 a0 = LDV4(attr, ta); vec4 a1 = LDV4(attr, ta + 4); vec4 a2 = LDV4(attr, ta + 8); vec4 a3 = LDV4(attr, ta + 12);
            float w0 = 1.0f - hit_u - hit_v; mk = (long long)AS_UINT(a0.w) * 72;
            tu = a1.x * w0 + a1.z * hit_u + a2.x * hit_v; tv = a1.y * w0 + a1.w * hit_u + a2.y * hit_v;
            tint = unpack_rgb(a3.x) * w0 + unpack_rgb(a3.y) * hit_u + unpack_rgb(a3.z) * hit_v; alpha = (float)((AS_UINT(a3.x) >> 24) & 255u) * 0.0039215689f;
            vec3 rx = vec3(r0.x, r0.y, r0.z); vec3 ry = vec3(r1.x, r1.y, r1.z); vec3 rz = vec3(r2.x, r2.y, r2.z);
            vec4 e1 = LDV4(bvh_t, (long long)hit_tri * 12 + 4); vec4 e2 = LDV4(bvh_t, (long long)hit_tri * 12 + 8);
            vec3 go = cross(vec3(e1.x, e1.y, e1.z), vec3(e2.x, e2.y, e2.z)); ng = normalize(rx * go.x + ry * go.y + rz * go.z);
            vec3 n1 = oct3(a0.x) * w0 + oct3(a0.y) * hit_u + oct3(a0.z) * hit_v; ns = normalize(rx * n1.x + ry * n1.y + rz * n1.z);
            vec3 to = oct3(a2.z); vec3 cx = cross(ry, rz); vec3 cy = cross(rz, rx); vec3 cz = cross(rx, ry); float dt = dot(rx, cx) < 0.0f ? -1.0f : 1.0f;
            tw = (cx * to.x + cy * to.y + cz * to.z) * dt; side = a2.w * dt; li0 = (int)AS_UINT(r3.w); lk = (int)AS_UINT(a3.w);
        }
` )
    ? . n land {
        ( string_push_str o `
        else if (what == 1) {
            ns = field_n(false); ng = field_patch(false); if (dot(ng, rd) < 0.0f && dot(ns, rd) > -0.02f) { ns = normalize(ns - rd * (dot(ns, rd) + 0.02f)); } float foot = hit_t * 2.0f * c1.w / (float)height; 
            // (a wall is as wide as it is high, not as wide as its shadow)
            float wl_x = fabsf(ns.x); float wl_z = fabsf(ns.z); vec2 gpos = ns.y > 0.62f ? vec2(at.x, at.z) : (wl_x > wl_z ? vec2(at.z + at.x * 0.3f, at.y * 0.8f) : vec2(at.x + at.z * 0.3f, at.y * 0.8f));
            vec2 kj = rnd2(); int kx = f_x + (kj.x < f_u ? 1 : 0); int kz = f_z + (kj.y < f_v ? 1 : 0); unsigned int kw = LD32(gk, 4 * ((long long)kz * g_nx + kx)); float ks = (float)((kw & 255u) + ((kw >> 8) & 255u) + ((kw >> 16) & 255u) + (kw >> 24)); float kr = rnd2().x * ks; int kk = 0;
            for (int q = 0; q < 4; q++) { float w = (float)((kw >> (8 * q)) & 255u); if (w > 0.0f) { kk = q; if (kr < w) { break; } kr -= w; } }
            mk = (long long)AS_UINT(LD(gp, 12 + kk)) * 72; tu = gpos.x; tv = gpos.y;
            if (depth <= 1) {
                float f1 = fnoise(gpos * 0.09f, 4); float f2 = foot < 0.5f ? fnoise(gpos * 1.9f, 4) : 0.47f; tint = vec3((0.62f + 0.8f * f1) * (0.62f + 0.8f * f2)); tint.x = tint.x * (0.94f + 0.14f * f2);
                float bh = LD(gp, 6); if (bh > 0.0f && foot < 0.6f) { float e = fmaxf(0.03f, foot); float h0 = fnoise(gpos * 2.7f, 4); vec2 ds = vec2(fnoise(vec2(gpos.x + e, gpos.y) * 2.7f, 4) - h0, fnoise(vec2(gpos.x, gpos.y + e) * 2.7f, 4) - h0) * (bh / e * clamp(1.5f - foot * 2.5f, 0.0f, 1.0f)); ns = normalize(vec3(ng.x - ds.x * ng.y, ng.y, ng.z - ds.y * ng.y)); }
            }
        } else if (what == 2) {
            ng = field_n(true); vec2 ws = waves(vec2(at.x, at.z), hit_t * 2.0f * c1.w / (float)height / fmaxf(fabsf(rd.y), 0.05f)); ns = normalize(vec3(ng.x - ws.x, ng.y, ng.z - ws.y)); mk = (long long)AS_UINT(LD(gp, 9)) * 72; more_rough = w_var;
            float gd = at.y - mix(mix(LD(gh, f_z * g_nx + f_x), LD(gh, f_z * g_nx + f_x + 1), f_u), mix(LD(gh, (f_z + 1) * g_nx + f_x), LD(gh, (f_z + 1) * g_nx + f_x + 1), f_u), f_v);
            float fall = sqrtf(ng.x * ng.x + ng.z * ng.z); float wt_ = LD(gp, 24); float fo = fnoise(vec2(at.x - ng.x * wt_ * 6.0f, at.z - ng.z * wt_ * 6.0f) * 3.1f, 4);
            // (level, deep water has none: the noise stays below 0.94)
            foam = clamp((fo - 0.95f + clamp(fall * 6.0f - 0.2f, 0.0f, 0.72f) + 0.36f * clamp(1.0f - gd * 6.0f, 0.0f, 1.0f)) * 2.6f, 0.0f, 0.8f);
        }
` )
    } {}
    ( string_push_str o `
        vec4 m0 = LDV4(mats, mk); vec4 m1 = LDV4(mats, mk + 4); vec4 m2 = LDV4(mats, mk + 8); vec4 m5 = LDV4(mats, mk + 20);
        unsigned int fl = AS_UINT(m5.w); alpha = alpha * m1.y; mb = vec3(m0.x, m0.y, m0.z) * tint;
        if (AS_UINT(LD(mats, mk + 32)) != 0u) { vec4 t = texel(mk + 32, tu, tv, tj); mb = mb * vec3(t.x, t.y, t.z); alpha = alpha * t.w; }
` )
    ? . n holes {
        ( string_push_str o `
        // a hole, or a pane a shadow goes through
        bool blob = false; float bl_a = 0.0f; long long bl_b = 0;
SPLATTEST        bool gone = what != 0 ? false : (fl & 8u) != 0u ? alpha < LD(mats, mk + 31) : ((fl & 16u) != 0u ? rnd2().x >= alpha : false);
        if (!gone && what == 0 && shadow && (fl & 1u) != 0u && m1.w > 0.0f) { pend = pend * mb * (m1.w * 0.92f); gone = true; }
        if (blob) { gone = !(rnd2().x < bl_a); } if (gone && pass < 512) { pass++; rmin = hit_t * 1.000001f + 1e-5f; continue; }
        pass = 0;
        if (shadow) {
            shadow = false;
            if (go_on) { ro = no; rd = nd; rmin = nmin; rmax = 1e30f; continue; }
            alive = false; continue;
        }
` )
    } {}
    ( string_push_str o `
        bool front = dot(ng, rd) < 0.0f;
        if (what == 3) { front = true; }
        vec3 pre = thr; if (what != 3 && dot(inside, inside) > 0.0f) { thr = thr * vec3(expf(-inside.x * hit_t), expf(-inside.y * hit_t), expf(-inside.z * hit_t)); if (in_water) { vec4 mw = LDV4(gp, 20); vec3 t = vec3(expf(-inside.x * hit_t), expf(-inside.y * hit_t), expf(-inside.z * hit_t)); L += pre * amb * (vec3(1.0f) - t) * vec3(mw.x, mw.y, mw.z) / fmaxf(inside, vec3(1e-4f)); } }
        // what shines
        vec3 em = vec3(m2.x, m2.y, m2.z);
        if (what != 3 && lum(em) > 0.0f && (front || (fl & 2u) != 0u)) {
            if (AS_UINT(LD(mats, mk + 56)) != 0u) { vec4 t = texel(mk + 56, tu, tv, tj); em = em * vec3(t.x, t.y, t.z); }
            float w = 1.0f; 
            if (pdfb > 0.0f && li0 >= 0 && lk >= 0 && has_lamps) {
                long long b = (long long)(li0 + lk) * 16; vec4 q1 = LDV4(lights, b + 4); vec4 q2 = LDV4(lights, b + 8);
                float ar = 0.5f * length(cross(vec3(q1.x, q1.y, q1.z), vec3(q2.x, q2.y, q2.z))); float p = pick_p * q1.w * hit_t * hit_t / fmaxf(fabsf(dot(ng, rd)) * ar, 1e-12f);
                w = pdfb * pdfb / (pdfb * pdfb + p * p);
            }
            L += thr * em * w;
        }
        bool stop = false;
        if (what != 3 && (fl & 4u) != 0u) { L += thr * mb; stop = true; if (!noted) { al = mb; nn = ns; zz = hit_t; noted = true; } }
        if (!front) { ns = -ns; ng = -ng; }
        // the frame, turned by the normal map
        float rough = m1.x; m_metal = m0.w;
        if (AS_UINT(LD(mats, mk + 40)) != 0u) { vec4 t = texel(mk + 40, tu, tv, tj); rough = rough * t.y; m_metal = m_metal * t.z; }
        vec3 tx = tw - ns * dot(tw, ns); float tl = length(tx);
        tx = tl > 1e-12f ? tx * (1.0f / tl) : axis_x(ns);
        vec3 ty = cross(ns, tx);
        if (AS_UINT(LD(mats, mk + 48)) != 0u) {
            vec4 t = texel(mk + 48, tu, tv, tj); float k = LD(mats, mk + 27); float sd = side * (front ? 1.0f : -1.0f);
            vec3 q = vec3((t.x * 2.0f - 1.0f) * k, (t.y * 2.0f - 1.0f) * k * sd, t.z * 2.0f - 1.0f);
            ns = normalize(tx * q.x + ty * q.y + ns * fmaxf(q.z, 1e-3f)); tx = normalize(tx - ns * dot(tx, ns)); ty = cross(ns, tx);
        }
        // (a shading normal that looks away from the eye would lose the light)
        float vn = -dot(ns, rd);
        if (vn < 0.02f) { ns = normalize(ns + rd * (vn - 0.02f)); vn = -dot(ns, rd); if (vn <= 0.0f) { ns = ng; } tx = normalize(axis_x(ns)); ty = cross(ns, tx); }
        vec3 wo = vec3(-dot(rd, tx), -dot(rd, ty), -dot(rd, ns)); wo.z = fmaxf(wo.z, 1e-4f);
        vec4 m3 = LDV4(mats, mk + 12); vec4 m4 = LDV4(mats, mk + 16); vec4 m6 = LDV4(mats, mk + 24); vec4 m7 = LDV4(mats, mk + 28);
        rough = clamp(rough, 0.0f, 1.0f); if (more_rough > 0.0f) { rough = fminf(sqrtf(sqrtf(rough * rough * rough * rough + 2.0f * more_rough)), 1.0f); }
        // (behind a rough bounce sharp mirrors are drawn a little softer: a path that
        // finds a lamp that way is one in a million, and a white dot)
        float rs = fmaxf(rough, spread); float al2 = fmaxf(rs * rs, 0.0012f); float an = sqrtf(1.0f - 0.9f * fabsf(m4.w));
        m_ax = m4.w >= 0.0f ? al2 / an : al2 * an; m_ay = m4.w >= 0.0f ? al2 * an : al2 / an;
        m_trans = m1.w; if (AS_UINT(LD(mats, mk + 64)) != 0u) { m_trans = m_trans * texel(mk + 64, tu, tv, tj).x; }
        m_through = m2.w; m_ttint = vec3(m6.x, m6.y, m6.z); m_thin = (fl & 1u) != 0u; if (depth == 0 && what == 0 && !front && !m_thin && m_trans > 0.0f && dot(inside, inside) <= 0.0f) { thr = thr * vec3(expf(-m5.x * hit_t), expf(-m5.y * hit_t), expf(-m5.z * hit_t)); inside = vec3(m5.x, m5.y, m5.z); } m_eta = front || m_thin ? m1.z : 1.0f / m1.z;
        float f00 = sq((m1.z - 1.0f) / (m1.z + 1.0f)); m_f0 = fminf(vec3(m7.x, m7.y, m7.z) * (f00 * m3.w), vec3(1.0f));
        m_f90 = fminf(m3.w, 1.0f); m_coat = m3.x; m_ca = fmaxf(m3.y * m3.y, 0.0012f); m_shr = m3.z; m_sheen = vec3(m4.x, m4.y, m4.z);
        m_slot = m1.w > 0.0f ? (int)AS_UINT(LD(mats, mk + 38)) + (front || m_thin ? 0 : 1) : 0;
        if (foam > 0.0f && rnd2().x < foam) { m_trans = 0.0f; mb = vec3(0.82f, 0.86f, 0.88f); m_ax = 0.6f; m_ay = 0.6f; rs = 0.8f; m_slot = 0; }
        plan(wo, rs);
        if (what != 3 && !noted && !stop && (rs > 0.25f || depth >= 3) && m_trans < 0.5f) {
            noted = true; al = mb * (1.0f - m_metal) + m_es; nn = what == 2 ? ng : ns; zz = seen ? zz : hit_t;
        }
        if (what != 3 && !seen) { zz = hit_t; if (!noted) { nn = what == 2 ? ng : ns; al = vec3(1.0f); } seen = true; }
        float scale = fmaxf(fmaxf(fabsf(at.x), fabsf(at.y)), fabsf(at.z)) + hit_t; float eps = 1.2e-6f * scale + 1e-6f;
        go_on = false; bool look = false; vec3 vdir = rd;
        bool vol = what == 3; if (vol) { stop = false; if (!noted) { noted = true; seen = true; al = vec3(1.0f); nn = -rd; zz = hit_t; } }
        if (!stop) {
            // towards a light
            if (pick_n > 0.0f && (vol || al2 > 0.003f || m_kd > 0.01f)) {
                vec2 q = rnd2(); vec2 r = rnd2(); float k = q.x * pick_n; int which = (int)k; if (which >= (int)pick_n) { which = (int)pick_n - 1; } q.x = clamp(k - (float)which, 0.0f, 0.99999994f);
                if (!has_sun) { which++; } if (which >= 1 && !has_sky) { which++; }
                vec3 dl = vec3(0.0f); vec3 pw = vec3(0.0f); float pl = 0.0f; float far_ = 1e30f; bool ok = true;
                if (which == 0) {
                    float cx_ = r.x * sun_x; float cs = 1.0f - cx_; float sn = sqrtf(cx_ * (2.0f - cx_)); float ph = 6.2831853f * r.y; vec3 bx = axis_x(sun_d); vec3 by = cross(sun_d, bx);
                    dl = normalize(bx * (sn * cosf(ph)) + by * (sn * sinf(ph)) + sun_d * cs); pl = sun_pdf * pick_p; pw = sun_l * (1.0f / pl) * CLOUDAT;
                } else if (which == 1) {
                    int n = (int)(sky_w * sky_h); float x = q.x * (float)n; int c = (int)x; if (c >= n) { c = n - 1; }
                    float u = q.y; if (r.x >= LD(sky_keep, c)) { c = (int)LD(sky_other, c); }
                    float ph = ((float)(c % (int)sky_w) + u) / sky_w; float th = ((float)(c / (int)sky_w) + r.y) / sky_h; float st = sinf(3.1415927f * th); float a = 6.2831853f * (ph - 0.5f);
                    dl = vec3(st * sinf(a), cosf(3.1415927f * th), -st * cosf(a)); pl = sky_pdf(dl) * pick_p; ok = pl > 0.0f; pw = ok ? sky_at(dl, false) * (1.0f / pl) : vec3(0.0f);
                } else { ok = lamp(at, r, q); dl = ld; far_ = lt * 0.9999f - eps; pw = li * pick_n; pl = lpdf * pick_p; }
                if (ok) {
                    vec3 wi = vec3(dot(dl, tx), dot(dl, ty), dot(dl, ns)); float gs = dot(dl, ng);
                    if (vol) { bs_pdf = hg(dot(rd, dl), VG_); bs_f = vec3(bs_pdf); gs = 1.0f; wi.z = 1.0f; } else { scatter(wo, wi); }
                    if (gs * wi.z > 0.0f && lum(bs_f) > 0.0f) {
                        float w = pl > 0.0f ? pl * pl / (pl * pl + bs_pdf * bs_pdf) : 1.0f;
                        pend = thr * bs_f * pw * w; float top_ = LD(par, 28); float pk = lum(pend); if (depth > 0 && pk > top_) { pend = pend * (top_ / pk); }
                        look = true; ro = vol ? at : at + ng * (gs > 0.0f ? eps : -eps); vdir = rd; rd = dl; rmin = 0.0f; rmax = far_ - eps;
                    }
                }
            }
            // and on
            vec2 r = rnd2(); vec2 q = rnd2();
            if (vol) {
                if (depth + 1 < (int)max_depth) {
                    float g = VG_; float c = fabsf(g) < 1e-3f ? 1.0f - 2.0f * r.x : (1.0f + g * g - sq((1.0f - g * g) / (1.0f + g - 2.0f * g * r.x))) / (2.0f * g); float sn = sqrtf(fmaxf(0.0f, 1.0f - c * c)); float ph = 6.2831853f * r.y;
                    vec3 bx = axis_x(vdir); vec3 by = cross(vdir, bx); no = at; nd = normalize(bx * (sn * cosf(ph)) + by * (sn * sinf(ph)) + vdir * c); nmin = 0.0f; pdfb = hg(c, g);
                    float keep = depth >= 2 ? clamp(lum(thr), 0.05f, 1.0f) : 1.0f; if (q.x < keep) { go_on = true; thr = thr * (1.0f / keep); depth++; spread = fmaxf(spread, 0.35f); }
                }
            } else {
            vec3 wi = choose(wo, r, q);
            if (wi.z != 0.0f && depth + 1 < (int)max_depth) {
                scatter(wo, wi);
                vec3 dn = normalize(tx * wi.x + ty * wi.y + ns * wi.z); float gs = dot(dn, ng);
                if (bs_pdf > 1e-12f && gs * wi.z > 0.0f) {
                    vec3 nt = thr * bs_f * (1.0f / bs_pdf); float keep = 1.0f;
                    // (a path that carries little is mostly given up at once: twice the pictures an hour)
                    keep = clamp(fmaxf(nt.x, fmaxf(nt.y, nt.z)) * 2.0f, 0.08f, 1.0f);
                    if (rnd2().x < keep) {
                        // (thr is used up by the light found above)
                        go_on = true; no = at + ng * (gs > 0.0f ? eps : -eps); nd = dn; nmin = 0.0f;
                        thr = nt * (1.0f / keep); pdfb = al2 <= 0.003f && m_kd <= 0.01f ? -1.0f : bs_pdf; spread = fmaxf(spread, depth == 0 && rs > 0.3f ? 0.25f : (rs > 0.3f ? 0.35f : 0.0f));
                        if (gs < 0.0f && !m_thin && m_trans > 0.0f) { inside = front ? vec3(m5.x, m5.y, m5.z) : vec3(0.0f); if (what == 2) { in_water = front; } }
                        depth++;
                    }
                }
            } }
        }
        shadow = look;
        if (!look) { if (go_on) { ro = no; rd = nd; rmin = nmin; rmax = 1e30f; } else { alive = false; } }
    }
    if (!alive) {
        if (!(L.x + L.y + L.z < 1e20f)) { L = vec3(0.0f); }
        sum += L; float g = lum(L); sum_l2 += g * g; sum_a += al; sum_n += nn; sum_z += zz; sum_cov += zz > 0.0f ? 1.0f : 0.0f; spread = 0.0f;
    }
}
long long f = ((long long)py * (long long)width + px) * 16;
ST(film, f, LD(film, f) + sum.x); ST(film, f + 1, LD(film, f + 1) + sum.y); ST(film, f + 2, LD(film, f + 2) + sum.z); ST(film, f + 3, LD(film, f + 3) + (float)spp);
ST(film, f + 4, LD(film, f + 4) + sum_a.x); ST(film, f + 5, LD(film, f + 5) + sum_a.y); ST(film, f + 6, LD(film, f + 6) + sum_a.z); ST(film, f + 7, LD(film, f + 7) + sum_l2);
ST(film, f + 8, LD(film, f + 8) + sum_n.x); ST(film, f + 9, LD(film, f + 9) + sum_n.y); ST(film, f + 10, LD(film, f + 10) + sum_n.z); ST(film, f + 11, LD(film, f + 11) + sum_z);
ST(film, f + 12, LD(film, f + 12) + sum_cov);
` )
    ^ o
}

// `text` with each `from` replaced: the few places where a part of the scene has a
// word in the middle of a line.
@ __swap String text s from s to → String {
    : ( Slice u ) t ( slice_of_str ( string_data text ) )
    : ( Slice u ) f ( slice_of_str from )
    : ~ String o ( string_with_cap + 64 ( slice_len [u] t ) )
    : ~ i at 0
    ~ T {
        : i k ( slice_find_bytes t at f )
        ? < k 0 { break } {}
        ( string_push_window o t at - k at )
        ( string_push_str o to )
        = at + k ( slice_len [u] f )
    }
    ( string_push_window o t at - ( slice_len [u] t ) at )
    ^ o
}

@ path_kernel Needs n → String {
    : ~ String o ( string_with_cap 65536 )
    ( string_push_str o ( _h32_src ) )
    ? . n wind { ( string_push_str o ( __k_lean ) ) } {}
    ( string_push_str o ( string_data ( bvh_walk_lean_src ? . n wind `if (m3.w < 0.0f) { vec2 lw = lean_of(m3.z) * -m3.w; float lh = lo.y - m3.z; lo.x -= lw.x * lh; lo.z -= lw.y * lh; ld.x -= lw.x * ld.y; ld.z -= lw.y * ld.y; }` `` ) ) )
    ( string_push_str o ( __k_random ) )
    ( string_push_str o ( __k_tools ) )
    ( string_push_str o ( _hg_src ) )
    ? . n land { ( string_push_str o ( _field_src ) ) } {}
    ? . n smoke { ( string_push_str o ( _smoke_src ) ) } {}
    ? . n splats { ( string_push_str o ( _splat_src ) ) } {}
    ? . n night { ( string_push_str o `float n_star = LD(par, 44); float n_aur = LD(par, 45); float n_time = LD(par, 46);
` ) ( string_push_str o ( _night_src ) ) } {}
    ? . n clouds { ( string_push_str o ( _cloud_src ) ) ( string_push_str o ( _cloud_walk_src ) ) } {}
    ? . n air { ( string_push_str o `vec4 m_mist = LDV4(par, 32); vec3 air_s = vec3(LD(par, 40), LD(par, 41), LD(par, 42));
` ) } {}
    ( string_push_str o ( __k_surface ) )
    ( string_push_str o ( __k_lamps ) )
    // (what the sky's helpers read is set before anything calls them)
    ( string_push_str o `float sky_w = LD(par, 18); float sky_h = LD(par, 19);
` )
    ( string_push_str o ( __k_sky ) )
    : String m ( __k_main n )
    : String m1 ( __swap m `VG_` ? | . n air . n smoke `vg` `0.0f` )
    : String m2 ( __swap m1 `SUNCLOUD` ? . n clouds `(pdfb > 0.0f && depth > 0 ? expf(-cloud_sun(ro)) : 1.0f)` `1.0f` )
    : String m3 ( __swap m2 `CLOUDAT` ? . n clouds `expf(-cloud_sun(at))` `1.0f` )
    : String m3n ( __swap m3 `NIGHTSKY` ? . n night `if (depth == 0 || pdfb < 0.0f) { float px_ = 2.0f * c1.w / (float)height; e += stars(rd, px_) * n_star; if (n_aur > 0.0f) { e += aurora(rd, rnd2().x); } }` `` )
    : String m3s ? . n smoke ( __swap m3n `alive = true; shadow = false;` `alive = true; vj = h32(pix_seed ^ (smp * 6151u + 9u)); shadow = false;` ) m3n
    : String m4 ? . n clouds ( __swap m3s `alive = true;` `alive = true; cj = h32(pix_seed ^ (smp * 7919u + 3u));` ) m3s
    : String m4s ( __swap m4 `SPLATTEST` ? . n splats `        if (what == 0 && (fl & 32u) != 0u) {
            blob = true; vec4 r0 = LDV4(bvh_i, (long long)hit_inst * 16); vec4 r1 = LDV4(bvh_i, (long long)hit_inst * 16 + 4); vec4 r2 = LDV4(bvh_i, (long long)hit_inst * 16 + 8);
            vec3 so = vec3(r0.x * ro.x + r0.y * ro.y + r0.z * ro.z + r0.w, r1.x * ro.x + r1.y * ro.y + r1.z * ro.z + r1.w, r2.x * ro.x + r2.y * ro.y + r2.z * ro.z + r2.w); vec3 sd = vec3(r0.x * rd.x + r0.y * rd.y + r0.z * rd.z, r1.x * rd.x + r1.y * rd.y + r1.z * rd.z, r2.x * rd.x + r2.y * rd.y + r2.z * rd.z);
            float ta_ = -dot(so, sd) / dot(sd, sd); vec3 near_ = so + sd * ta_; float d2 = dot(near_, near_); bl_b = (long long)AS_UINT(LD(bvh_i, (long long)hit_inst * 16 + 14)) * 52;
            // each ball is met twice: once, where the ray comes in
            vec4 e1_ = LDV4(bvh_t, (long long)hit_tri * 12 + 4); vec4 e2_ = LDV4(bvh_t, (long long)hit_tri * 12 + 8); bl_a = dot(cross(vec3(e1_.x, e1_.y, e1_.z), vec3(e2_.x, e2_.y, e2_.z)), sd) < 0.0f && d2 < 1.0f ? LD(sp, bl_b) * expf(-4.5f * d2) : 0.0f; mb = splat_color(bl_b, rd);
        }
` `` )
    ? . n land { ( string_push_str o ( string_data m4s ) ) } {
        // (no land: nothing is in water)
        : String m5 ( __swap m4s `vec4 mw = LDV4(gp, 20);` `vec4 mw = vec4(0.0f);` )
        ( string_push_str o ( string_data m5 ) )
    }
    ^ o
}
