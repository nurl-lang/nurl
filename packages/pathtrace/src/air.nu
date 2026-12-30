// pathtrace/air.nu — the atmosphere and the clouds, as checked kernels.
//
// The air is Earth's: Rayleigh and Mie scattering and ozone, one scattering followed
// along the ray and all further ones from a small table (Hillaire 2020). The clouds
// are a layer of tiling noise cut by how much of the sky they cover; how much of the
// sun is left at every place among them is a grid made once a frame.

// The air over a round Earth. Lengths in metres; `Tsun` is what is left of the
// sun's light at a height and cosine of its angle.
@ _air_src → s {
    ^ `
float hz = (float)haze; float air_r = 6360000.0f; float air_top = 6460000.0f;
FN(vec3, air_ext, float h) {
    float r = expf(-h / 8000.0f); float m = expf(-h / 1200.0f) * hz; float o = fmaxf(0.0f, 1.0f - fabsf(h - 25000.0f) / 15000.0f);
    return vec3(5.802e-6f, 13.558e-6f, 33.1e-6f) * r + vec3(4.44e-6f) * m + vec3(0.65e-6f, 1.881e-6f, 0.085e-6f) * o;
}
FN(float, ball, float r, float mu, float R) {
    // how far to the sphere R from inside or outside of it; -1 for never
    float d = r * r * (mu * mu - 1.0f) + R * R;
    if (d < 0.0f) { return -1.0f; }
    float q = sqrtf(d); float a = -r * mu - q; float b = -r * mu + q;
    return a > 0.0f ? a : (b > 0.0f ? b : -1.0f);
}
FN(vec3, tsun, float h, float mu) {
    float r = air_r + h;
    if (ball(r, mu, air_r) > 0.0f && mu < 0.0f) { return vec3(0.0f); }
    float len = ball(r, mu, air_top); vec3 t = vec3(0.0f); float prev = 0.0f;
    for (int i = 0; i < 20; i++) {
        float x = ((float)i + 1.0f) / 20.0f; float s = len * x * x; float ds = s - prev; float m = prev + 0.5f * ds; prev = s;
        t += air_ext(sqrtf(m * m + r * r + 2.0f * r * mu * m) - air_r) * ds;
    }
    return vec3(expf(-t.x), expf(-t.y), expf(-t.z));
}
`
}

// The table: what one unit of sunlight has become after two scatterings and more,
// for the sun's height (across) and the height above ground (down), 32 × 32.
@ _air_table_src → s {
    ^ `
int x = (int)(gid % 32); int y = (int)(gid / 32);
float mu_s = ((float)x + 0.5f) / 16.0f - 1.0f; float h0 = ((float)y + 0.5f) / 32.0f; h0 = h0 * h0 * 99000.0f + 1.0f;
vec3 l2 = vec3(0.0f); vec3 fms = vec3(0.0f); vec3 s = vec3(sqrtf(fmaxf(0.0f, 1.0f - mu_s * mu_s)), mu_s, 0.0f); float r0 = air_r + h0;
for (int k = 0; k < 64; k++) {
    float cz = 1.0f - 2.0f * ((float)k + 0.5f) / 64.0f; float ph = 2.3999632f * (float)k; float sn = sqrtf(1.0f - cz * cz); vec3 d = vec3(sn * cosf(ph), cz, sn * sinf(ph));
    float tg = d.y < 0.0f ? ball(r0, d.y, air_r) : -1.0f; float len = tg > 0.0f ? tg : ball(r0, d.y, air_top);
    vec3 tr = vec3(1.0f); float ds = len / 20.0f;
    for (int i = 0; i < 20; i++) {
        float t = ((float)i + 0.5f) * ds; vec3 p = vec3(0.0f, r0, 0.0f) + d * t; float r = length(p); float h = fmaxf(r - air_r, 0.0f);
        vec3 ext = air_ext(h); vec3 sc = vec3(5.802e-6f, 13.558e-6f, 33.1e-6f) * expf(-h / 8000.0f) + vec3(3.996e-6f) * (hz * expf(-h / 1200.0f));
        vec3 st = vec3(expf(-ext.x * ds), expf(-ext.y * ds), expf(-ext.z * ds)); vec3 g = (vec3(1.0f) - st) / fmaxf(ext, vec3(1e-12f)) * tr * sc;
        l2 += g * tsun(h, dot(p, s) / r) * 0.07957747f; fms += g; tr = tr * st;
    }
    if (tg > 0.0f) { vec3 n = normalize(vec3(0.0f, r0, 0.0f) + d * tg); float c = fmaxf(dot(n, s), 0.0f); l2 += tr * tsun(0.0f, c) * (c * 0.3f * 0.31830989f); }
}
l2 = l2 / 64.0f; fms = fms / 64.0f;
vec3 m = l2 / (vec3(1.0f) - fms);
ST(out, 4 * gid, m.x); ST(out, 4 * gid + 1, m.y); ST(out, 4 * gid + 2, m.z); ST(out, 4 * gid + 3, 0.0f);
`
}

// The clear sky round about, seen from `eye_h`, for a sun of irradiance 1.
@ _air_sky_src → s {
    ^ `
FN(vec3, table, float h, float mu) {
    float u = clamp((mu + 1.0f) * 16.0f - 0.5f, 0.0f, 31.0f); float v = clamp(sqrtf(fmaxf(h, 0.0f) / 99000.0f) * 32.0f - 0.5f, 0.0f, 31.0f);
    int x = (int)u; int y = (int)v; int x1 = x < 31 ? x + 1 : 31; int y1 = y < 31 ? y + 1 : 31;
    vec4 a = mix(mix(LDV4(tab, (y * 32 + x) * 4), LDV4(tab, (y * 32 + x1) * 4), u - (float)x), mix(LDV4(tab, (y1 * 32 + x) * 4), LDV4(tab, (y1 * 32 + x1) * 4), u - (float)x), v - (float)y);
    return vec3(a.x, a.y, a.z);
}
int w = (int)sky_w; int hh = (int)sky_h; if (gid >= (long long)w * hh) { return; }
int px = (int)(gid % w); int py = (int)(gid / w);
float th = 3.1415927f * ((float)py + 0.5f) / (float)hh; float a = 6.2831853f * (((float)px + 0.5f) / (float)w - 0.5f);
vec3 d = vec3(sinf(th) * sinf(a), cosf(th), -sinf(th) * cosf(a)); vec3 s = vec3((float)sun_x, (float)sun_y, (float)sun_z);
float gn = (float)gain; float r0 = air_r + fmaxf((float)eye_h, 1.0f); float tg = d.y < 0.0f ? ball(r0, d.y, air_r) : -1.0f; float len = tg > 0.0f ? tg : ball(r0, d.y, air_top);
float c = dot(d, s); float pr = 0.059683104f * (1.0f + c * c); float g = 0.8f; float pm = 0.11936621f * (1.0f - g * g) * (1.0f + c * c) / ((2.0f + g * g) * powf(1.0f + g * g - 2.0f * g * c, 1.5f));
vec3 L = vec3(0.0f); vec3 tr = vec3(1.0f); float prev = 0.0f;
for (int i = 0; i < 40; i++) {
    float x = ((float)i + 1.0f) / 40.0f; float e = len * x * x; float ds = e - prev; vec3 p = vec3(0.0f, r0, 0.0f) + d * (prev + 0.5f * ds); prev = e;
    float r = length(p); float h = fmaxf(r - air_r, 0.0f); float mu = dot(p, s) / r;
    vec3 ext = air_ext(h); vec3 sr = vec3(5.802e-6f, 13.558e-6f, 33.1e-6f) * expf(-h / 8000.0f); vec3 sm = vec3(3.996e-6f) * (hz * expf(-h / 1200.0f));
    vec3 st = vec3(expf(-ext.x * ds), expf(-ext.y * ds), expf(-ext.z * ds));
    vec3 src = (sr * pr + sm * pm) * tsun(h, mu) + (sr + sm) * table(h, mu);
    L += tr * src * (vec3(1.0f) - st) / fmaxf(ext, vec3(1e-12f)); tr = tr * st;
}
if (tg > 0.0f) { vec3 n = normalize(vec3(0.0f, r0, 0.0f) + d * tg); float cg = fmaxf(dot(n, s), 0.0f); L += tr * (tsun(0.0f, cg) * cg + table(0.0f, s.y) * 3.1415927f) * vec3(0.06f, 0.055f, 0.045f); }
ST(out, 4 * gid, L.x * gn); ST(out, 4 * gid + 1, L.y * gn); ST(out, 4 * gid + 2, L.z * gn); ST(out, 4 * gid + 3, 0.0f);
`
}

// Noise that tiles: gradient noise and cells, n of them a side.
@ _tiles_src → s {
    ^ `
FN(unsigned int, nh, int x, int y, int z, int n) {
    x = ((x % n) + n) % n; y = ((y % n) + n) % n; z = ((z % n) + n) % n;
    unsigned int h = (unsigned int)x * 73856093u ^ (unsigned int)y * 19349663u ^ (unsigned int)z * 83492791u ^ (unsigned int)n * 2654435761u ^ (unsigned int)seed;
    h = h ^ (h >> 16); h = h * 0x7feb352du; h = h ^ (h >> 15); h = h * 0x846ca68bu; return h ^ (h >> 16);
}
FN(float, grad, unsigned int h, float x, float y, float z) {
    unsigned int k = h & 15u; float a = k < 8u ? x : y; float b = k < 4u ? y : ((k == 12u || k == 14u) ? x : z);
    return ((k & 1u) != 0u ? -a : a) + ((k & 2u) != 0u ? -b : b);
}
FN(float, perlin, vec3 p, int n) {
    int x = (int)floorf(p.x); int y = (int)floorf(p.y); int z = (int)floorf(p.z); float fx = p.x - (float)x; float fy = p.y - (float)y; float fz = p.z - (float)z;
    float u = fx * fx * fx * (fx * (fx * 6.0f - 15.0f) + 10.0f); float v = fy * fy * fy * (fy * (fy * 6.0f - 15.0f) + 10.0f); float w = fz * fz * fz * (fz * (fz * 6.0f - 15.0f) + 10.0f);
    float a = mix(mix(grad(nh(x, y, z, n), fx, fy, fz), grad(nh(x + 1, y, z, n), fx - 1.0f, fy, fz), u), mix(grad(nh(x, y + 1, z, n), fx, fy - 1.0f, fz), grad(nh(x + 1, y + 1, z, n), fx - 1.0f, fy - 1.0f, fz), u), v);
    float b = mix(mix(grad(nh(x, y, z + 1, n), fx, fy, fz - 1.0f), grad(nh(x + 1, y, z + 1, n), fx - 1.0f, fy, fz - 1.0f), u), mix(grad(nh(x, y + 1, z + 1, n), fx, fy - 1.0f, fz - 1.0f), grad(nh(x + 1, y + 1, z + 1, n), fx - 1.0f, fy - 1.0f, fz - 1.0f), u), v);
    return mix(a, b, w);
}
FN(float, cells, vec3 p, int n) {
    int x = (int)floorf(p.x); int y = (int)floorf(p.y); int z = (int)floorf(p.z); float best = 4.0f;
    for (int i = -1; i <= 1; i++) { for (int j = -1; j <= 1; j++) { for (int k = -1; k <= 1; k++) {
        unsigned int h = nh(x + i, y + j, z + k, n); vec3 q = vec3((float)(x + i) + (float)(h & 1023u) / 1024.0f, (float)(y + j) + (float)((h >> 10) & 1023u) / 1024.0f, (float)(z + k) + (float)((h >> 20) & 1023u) / 1024.0f) - p;
        best = fminf(best, dot(q, q));
    } } }
    return 1.0f - fminf(sqrtf(best), 1.0f);
}
FN(float, cells3, vec3 p, int n) { return cells(p * (float)n, n) * 0.625f + cells(p * (float)(2 * n), 2 * n) * 0.25f + cells(p * (float)(4 * n), 4 * n) * 0.125f; }
`
}

// The weather, 1024 places a side over WEATHER_WIDE metres: how thick the clouds are
// apt to be, how the noise of their shapes is bent along x and z, and a slower one.
: f WEATHER_WIDE 65536.0

@ _weather_src → s {
    ^ `
vec3 p = vec3(((float)(gid & 1023) + 0.5f) / 1024.0f, 0.0f, ((float)(gid >> 10) + 0.5f) / 1024.0f);
FN(float, many, vec3 q, int n, int oct) { float s = 0.0f; float a = 1.0f; float t = 0.0f; for (int k = 0; k < oct; k++) { s += a * perlin(vec3(q.x * (float)n, q.y + (float)k * 1.7f, q.z * (float)n), n); t += a; a = a * 0.55f; n = n * 2; } return s / t; }
float a = many(vec3(p.x, 0.31f, p.z), 9, 5); float b = many(vec3(p.x, 7.43f, p.z), 3, 3); float x = many(vec3(p.x, 13.7f, p.z), 7, 4); float z = many(vec3(p.x, 23.9f, p.z), 7, 4);
ST(out, 4 * gid, a * 1.5f); ST(out, 4 * gid + 1, x); ST(out, 4 * gid + 2, z); ST(out, 4 * gid + 3, b * 1.5f);
`
}

// Tiling noise, 128 a side, four bytes a place: billows, then three finer and finer
// cell noises.
@ _cloud_noise_src → s {
    ^ `
vec3 p = (vec3((float)(gid & 127), (float)((gid >> 7) & 127), (float)(gid >> 14)) + vec3(0.5f)) / 128.0f;
float f = 0.0f; float am = 1.0f; float al = 0.0f; int n = 4;
for (int o = 0; o < 5; o++) { f += am * perlin(p * (float)n, n); al += am; am = am * 0.55f; n = n * 2; }
f = clamp(0.5f + 0.75f * f / al * 1.4f, 0.0f, 1.0f); float w0 = cells3(p, 4);
float pw = clamp((f - (w0 - 1.0f)) / (2.0f - w0) , 0.0f, 1.0f); pw = clamp(w0 + f * (1.0f - w0), 0.0f, 1.0f);
ST(out, 4 * gid, pw * 255.0f); ST(out, 4 * gid + 1, cells3(p, 4) * 255.0f); ST(out, 4 * gid + 2, cells3(p, 8) * 255.0f); ST(out, 4 * gid + 3, cells3(p, 14) * 255.0f);
`
}

// How thick a cloud is at a place: 0 … 1. The kernel has `cn` (the noise) and `cw` (the weather) and reads
// its numbers from the f32 buffer `cp`: cover, base, top, extinction; size and the
// drift; the middle of the grid of shadows (x, z), half its width, -; the sun.
@ _cloud_src → s {
    ^ `
vec4 cl0 = LDV4(cp, 0); vec4 cl1 = LDV4(cp, 4); vec4 cl2 = LDV4(cp, 8); vec4 cl3 = LDV4(cp, 12); bool has_clouds = cl0.x > 0.0f;
unsigned int cj = 1u;
FN(vec4, cnoise, vec3 p) {
    // one of the eight places around, picked by how near it is
    cj = cj * 1664525u + 1013904223u; unsigned int h = cj ^ (cj >> 15); h = h * 0x2c1b3c6du; h = h ^ (h >> 12);
    int x = (int)floorf(p.x * 128.0f + (float)(h & 1023u) * 0.0009765625f - 0.5f); int y = (int)floorf(p.y * 128.0f + (float)((h >> 10) & 1023u) * 0.0009765625f - 0.5f); int z = (int)floorf(p.z * 128.0f + (float)((h >> 20) & 1023u) * 0.0009765625f - 0.5f);
    unsigned int v = LD32(cn, ((long long)(((z & 127) << 14) | ((y & 127) << 7) | (x & 127))) * 4);
    return vec4((float)(v & 255u), (float)((v >> 8) & 255u), (float)((v >> 16) & 255u), (float)(v >> 24)) * 0.0039215689f;
}
FN(vec4, cnoise8, vec3 p) {
    // all eight, each by its share
    float x = p.x * 128.0f - 0.5f; float y = p.y * 128.0f - 0.5f; float z = p.z * 128.0f - 0.5f; int ix = (int)floorf(x); int iy = (int)floorf(y); int iz = (int)floorf(z); float fx = x - (float)ix; float fy = y - (float)iy; float fz = z - (float)iz; vec4 s = vec4(0.0f);
    UNROLL for (int k = 0; k < 8; k++) { unsigned int v = LD32(cn, ((long long)((((iz + (k >> 2)) & 127) << 14) | (((iy + ((k >> 1) & 1)) & 127) << 7) | ((ix + (k & 1)) & 127))) * 4); float t = ((k & 1) != 0 ? fx : 1.0f - fx) * (((k >> 1) & 1) != 0 ? fy : 1.0f - fy) * ((k >> 2) != 0 ? fz : 1.0f - fz); s += vec4((float)(v & 255u), (float)((v >> 8) & 255u), (float)((v >> 16) & 255u), (float)(v >> 24)) * (t * 0.0039215689f); }
    return s;
}
FN(vec4, weather, vec2 p) {
    float x = p.x * 0.015625f; float z = p.y * 0.015625f; float ax = floorf(x); float az = floorf(z); float fx = x - ax; float fz = z - az; int ix = (int)ax & 1023; int iz = (int)az & 1023; int jx = (ix + 1) & 1023; int jz = (iz + 1) & 1023;
    return mix(mix(LDV4(cw, ((iz << 10) + ix) * 4), LDV4(cw, ((iz << 10) + jx) * 4), fx), mix(LDV4(cw, ((jz << 10) + ix) * 4), LDV4(cw, ((jz << 10) + jx) * 4), fx), fz);
}
FN(float, cloud_at, vec3 p, bool fine) {
    float h = (p.y - cl0.y) / (cl0.z - cl0.y);
    if (h <= 0.0f || h >= 1.0f) { return 0.0f; }
    vec3 q = p + vec3(cl1.y, cl1.z, cl1.w); float k = 1.0f / cl1.x; vec4 w = weather(vec2(q.x, q.z));
    float cov = clamp(cl0.x * 1.5f - 0.36f + w.x * 1.25f + w.w * 0.8f, 0.0f, 1.0f);
    // (the noise tiles: bent and turned, its rows do not show)
    q = vec3(q.x * 0.8f - q.z * 0.6f + w.y * cl1.x * 0.8f, q.y, q.x * 0.6f + q.z * 0.8f + w.z * cl1.x * 0.8f);
    // each has a height of its own: the thicker, the taller
    float tall = clamp(0.25f + cov * 0.9f, 0.0f, 1.0f); float g = clamp(h * 12.0f, 0.0f, 1.0f) * clamp((tall - h) / (tall * 0.55f), 0.0f, 1.0f);
    if (cov * g <= 0.0f) { return 0.0f; }
    vec4 n = fine ? cnoise8(vec3(q.x, q.y * 1.25f, q.z) * k) : cnoise(vec3(q.x, q.y * 1.25f, q.z) * k); float fb = n.y * 0.625f + n.z * 0.25f + n.w * 0.125f;
    float b = clamp((n.x - (1.0f - fb) * 0.45f) * 1.45f, 0.0f, 1.0f) * g; float d = clamp((b - (1.0f - cov)) / fmaxf(cov, 0.02f), 0.0f, 1.0f);
    if (d <= 0.0f || !fine) { return d; }
    // the edges eaten away twice, into billows and then into curls
    vec4 e = cnoise(vec3(q.x, q.y, q.z) * (k * 6.1f)); float hf = e.y * 0.55f + e.z * 0.3f + e.w * 0.15f; hf = mix(hf, 1.0f - hf, clamp(h * 6.0f, 0.0f, 1.0f));
    d = (d - hf * 0.46f) / (1.0f - hf * 0.46f); if (d <= 0.0f) { return 0.0f; }
    vec4 e2 = cnoise(vec3(q.x + 311.0f, q.y, q.z - 97.0f) * (k * 23.7f)); float h2 = 1.0f - (e2.y * 0.5f + e2.z * 0.3f + e2.w * 0.2f); float rim = 1.0f - clamp(d * 3.0f, 0.0f, 1.0f);
    d = clamp((d - h2 * 0.34f * rim) / (1.0f - h2 * 0.34f * rim), 0.0f, 1.0f);
    return fminf(d * 2.2f, 1.0f);
}
`
}

// The grid: how thick the clouds are from each place towards the sun. 256 × 256
// places over the middle, 24 between the clouds' heights.
@ _cloud_shadow_src → s {
    ^ `
int ix = (int)(gid & 255); int iz = (int)((gid >> 8) & 255); int iy = (int)(gid >> 16);
if (iy >= 24) { return; }
cj = (unsigned int)gid * 747796405u + 77u;
vec3 p = vec3(cl2.x + (((float)ix + 0.5f) / 128.0f - 1.0f) * cl2.z, cl0.y + (cl0.z - cl0.y) * ((float)iy + 0.5f) / 24.0f, cl2.y + (((float)iz + 0.5f) / 128.0f - 1.0f) * cl2.z);
vec3 s = vec3(cl3.x, cl3.y, cl3.z); float up = fmaxf(s.y, 0.04f); float len = fminf((cl0.z - p.y) / up, 14000.0f); float t = 0.0f; float o = 0.0f; int n = 40;
for (int i = 0; i < n; i++) { float a = ((float)i + 0.5f) / (float)n; float b = 1.0f / (float)n; o += cloud_at(p + s * (len * a * a), true) * (2.0f * a * b * len); }
ST(out, gid, o * cl0.w);
`
}

// Bits of x mixed, and a square.
@ _h32_src → s {
    ^ `FN(unsigned int, h32, unsigned int x) { x = x ^ (x >> 16); x = x * 0x7feb352du; x = x ^ (x >> 15); x = x * 0x846ca68bu; return x ^ (x >> 16); }
FN(float, sq, float x) { return x * x; }
`
}

// The chance of a turn by the angle of cosine c (Henyey and Greenstein), per steradian.
@ _hg_src → s {
    ^ `FN(float, hg, float c, float g) { float k = 1.0f + g * g - 2.0f * g * c; return 0.07957747f * (1.0f - g * g) / (k * sqrtf(k)); }
`
}

// `cloud_sun(p)`: how thick the clouds are between p and the sun, from the grid `cs`.
// `cloud_walk(o, d, tmax, sun, up, down)`: the light the clouds between o and tmax
// send back, with `cw_t` what they let through and `cw_z` how far they are; `sun` is
// the sun's irradiance above them, `up` and `down` the light from the sky and the land.
@ _cloud_walk_src → s {
    ^ `
FN(float, cloud_sun, vec3 p) {
    if (!has_clouds) { return 0.0f; }
    vec3 s = vec3(cl3.x, cl3.y, cl3.z);
    if (p.y < cl0.y) { p = p + s * ((cl0.y - p.y) / fmaxf(s.y, 0.04f)); }
    if (p.y >= cl0.z) { return 0.0f; }
    float x = clamp(((p.x - cl2.x) / cl2.z + 1.0f) * 128.0f - 0.5f, 0.0f, 254.99f); float z = clamp(((p.z - cl2.y) / cl2.z + 1.0f) * 128.0f - 0.5f, 0.0f, 254.99f); float y = clamp((p.y - cl0.y) / (cl0.z - cl0.y) * 24.0f - 0.5f, 0.0f, 22.99f);
    int ix = (int)x; int iy = (int)y; int iz = (int)z; float fx = x - (float)ix; float fy = y - (float)iy; float fz = z - (float)iz; long long b = ((long long)iy << 16) | (iz << 8) | ix;
    float a0 = mix(mix(LD(cs, b), LD(cs, b + 1), fx), mix(LD(cs, b + 256), LD(cs, b + 257), fx), fz); float a1 = mix(mix(LD(cs, b + 65536), LD(cs, b + 65537), fx), mix(LD(cs, b + 65792), LD(cs, b + 65793), fx), fz);
    return mix(a0, a1, fy);
}
float cw_t = 1.0f; float cw_z = 0.0f;
FN(vec3, cloud_walk, vec3 o, vec3 d, float tmax, vec3 sun, vec3 up, vec3 down, int steps) {
    cw_t = 1.0f; cw_z = 0.0f; vec3 L = vec3(0.0f);
    float t0 = 0.0f; float t1 = fminf(tmax, 60000.0f);
    if (fabsf(d.y) < 1e-5f) { if (o.y < cl0.y || o.y > cl0.z) { return L; } }
    else { float a = (cl0.y - o.y) / d.y; float b = (cl0.z - o.y) / d.y; t0 = fmaxf(t0, fminf(a, b)); t1 = fminf(t1, fmaxf(a, b)); }
    if (t1 <= t0) { return L; }
    t1 = fminf(t1, t0 + 24000.0f);
    // long steps through the clear, short ones from just before a cloud on
    vec3 s = vec3(cl3.x, cl3.y, cl3.z); float c = dot(d, s); float big = fmaxf((t1 - t0) / (float)steps, 60.0f); float small_ = fmaxf(big * 0.12f, 14.0f + 0.0016f * t0); cj = cj * 1664525u + 1013904223u;
    float jit = (float)((cj >> 8) & 65535u) * 1.5258789e-5f; float t = t0 + big * jit; float zw = 0.0f; int clear_ = 99; int n = steps * 5; float ds = small_;
    for (int i = 0; i < n && t < t1; i++) {
        vec3 p = o + d * t; bool near_ = clear_ < 7;
        if (!near_) { if (cloud_at(p, false) > 0.0f) { t = fmaxf(t - big, t0 + small_ * jit); clear_ = 0; } else { t += big; } continue; }
        float den = cloud_at(p, true); ds = small_;
        if (den > 0.002f) {
            clear_ = 0; float ext = den * cl0.w; float st = expf(-ext * ds); float od = cloud_sun(p); float h = (p.y - cl0.y) / (cl0.z - cl0.y);
            // light that was scattered often: each time less, softer and deeper
            float a = 1.0f; float b = 1.0f; float g = 0.82f; float sl = 0.0f;
            for (int k = 0; k < 5; k++) { sl += b * expf(-od * a) * mix(hg(c, g), hg(c, -0.3f * g), 0.18f); a = a * 0.42f; b = b * 0.62f; g = g * 0.55f; }
            // (little of it has found its way into the thin rim yet)
            float pw = 0.35f + 0.65f * (1.0f - expf(-den * 5.0f - od * 0.5f));
            vec3 src = sun * (sl * pw) + (up * (0.35f + 0.65f * h) + down * (0.45f * (1.0f - h))) * (0.55f + 0.45f * expf(-den * 2.0f));
            L += src * (cw_t * (1.0f - st)); zw += t * cw_t * (1.0f - st); cw_t = cw_t * st;
            if (cw_t < 0.004f) { cw_t = 0.0f; break; }
        } else { clear_++; }
        t += ds;
    }
    float got = 1.0f - cw_t; cw_z = got > 1e-4f ? zw / got : 0.0f;
    // what is far is seen through the air
    return L;
}
`
}

// The sky with its clouds, as light falls from it: `clear` and the clouds into `out`.
@ _sky_whole_src → s {
    ^ `
int w = (int)sky_w; int hh = (int)sky_h; if (gid >= (long long)w * hh) { return; }
int px = (int)(gid % w); int py = (int)(gid / w); cj = (unsigned int)gid * 747796405u + 13u;
float th = 3.1415927f * ((float)py + 0.5f) / (float)hh; float a = 6.2831853f * (((float)px + 0.5f) / (float)w - 0.5f);
vec3 d = vec3(sinf(th) * sinf(a), cosf(th), -sinf(th) * cosf(a)); vec4 c0 = LDV4(clear, 4 * gid); vec3 c = vec3(c0.x, c0.y, c0.z);
if (n_aur > 0.0f && d.y > 0.0f) { c += (aurora(d, 0.125f) + aurora(d, 0.375f) + aurora(d, 0.625f) + aurora(d, 0.875f)) * 0.25f; }
if (n_star > 0.0f) { c += vec3(4e-8f, 4.6e-8f, 5e-8f) * (n_star * clamp(d.y * 14.0f, 0.0f, 1.0f)); }
if (has_clouds && d.y > 0.0f) {
    vec3 up = vec3(LD(cp, 20), LD(cp, 21), LD(cp, 22)); vec3 dn = vec3(LD(cp, 24), LD(cp, 25), LD(cp, 26)); vec3 su = vec3(LD(cp, 16), LD(cp, 17), LD(cp, 18)); vec3 eye = vec3(LD(cp, 28), LD(cp, 29), LD(cp, 30));
    vec3 l = vec3(0.0f); float tr = 0.0f; float z = 0.0f;
    for (int k = 0; k < 8; k++) { l += cloud_walk(eye, d, 1e30f, su, up, dn, 48); tr += cw_t; z += cw_z; }
    l = l / 8.0f; tr = tr / 8.0f; float f = expf(-z / 8.0f / 45000.0f); c = c * tr + mix(c * (1.0f - tr), l, f);
}
ST(out, 4 * gid, c.x); ST(out, 4 * gid + 1, c.y); ST(out, 4 * gid + 2, c.z); ST(out, 4 * gid + 3, 0.0f);
`
}
