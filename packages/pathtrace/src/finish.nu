// pathtrace/finish.nu — the kernels between a film and a picture.
//
// What is left of the noise goes in three steps: a dot far above everything round it
// is brought down to it; the frame before, seen from where the camera is now, is
// mixed in; and a smoothing that widens five times over keeps to one surface and to
// what the noise itself says is no edge (after Schied et al. 2017). All of it works
// on the light without the surfaces' own colours, so textures stay sharp.

// film → `c` (light, in units of the exposure, how sure), `g` (normal, distance), `a` (colour, how fast the
// distance changes from pixel to pixel).
@ _fin_split_src → s {
    ^ `
int w = (int)width; int h = (int)height; if (gid >= (long long)w * h) { return; }
int x = (int)(gid % w); int y = (int)(gid / w);
FN(vec4, col, int i, int j) { i = i < 0 ? 0 : (i >= w ? w - 1 : i); j = j < 0 ? 0 : (j >= h ? h - 1 : j); vec4 v = LDV4(film, ((long long)j * w + i) * 16); float k = (float)unit / fmaxf(v.w, 1.0f); return vec4(v.x * k, v.y * k, v.z * k, v.w); }
FN(float, zed, int i, int j) { i = i < 0 ? 0 : (i >= w ? w - 1 : i); j = j < 0 ? 0 : (j >= h ? h - 1 : j); long long b = ((long long)j * w + i) * 16; float n = LD(film, b + 12); return n > 0.0f ? LD(film, b + 11) / n : 0.0f; }
vec4 c = col(x, y); float n = fmaxf(c.w, 1.0f); vec4 a = LDV4(film, gid * 16 + 4); vec4 g = LDV4(film, gid * 16 + 8);
vec3 al = vec3(a.x, a.y, a.z) / n + vec3(0.002f); vec3 rgb = vec3(c.x, c.y, c.z);
float l = 0.2126f * c.x + 0.7152f * c.y + 0.0722f * c.z; float var = fmaxf(a.w / n * (float)(unit * unit) - l * l, 0.0f) / n;
// the brightest and the second brightest around
float m1 = 0.0f; float m2 = 0.0f; float s1 = 0.0f; float s2 = 0.0f;
for (int j = -2; j <= 2; j++) { for (int i = -2; i <= 2; i++) { if (i != 0 || j != 0) { vec4 q = col(x + i, y + j); float ql = 0.2126f * q.x + 0.7152f * q.y + 0.0722f * q.z; if (ql > m1) { m2 = m1; m1 = ql; } else if (ql > m2) { m2 = ql; } s1 += ql; s2 += ql * ql; } } }
if (l > 1.5f * m2 + 1e-4f && l > 0.0f && n < 4000.0f) { float k = (1.5f * m2 + 1e-4f) / l;
    // (one path of many found it: then the noise is as large as the light)
    if (sqrtf(var) > 0.4f * l) { rgb = rgb * k; var = var * k * k; } }
float ll = 0.2126f * al.x + 0.7152f * al.y + 0.0722f * al.z;
rgb = rgb / al; var = var / (ll * ll);
float z = zed(x, y); float zx = fminf(fabsf(zed(x + 1, y) - z), fabsf(z - zed(x - 1, y))); float zy = fminf(fabsf(zed(x, y + 1) - z), fabsf(z - zed(x, y - 1)));
// (shorter than 1 where the pixel looks every way at once, as leaves do)
vec3 nn = vec3(g.x, g.y, g.z) / n; float nl = length(nn); if (nl > 1.0f) { nn = nn / nl; }
ST(c0, 4 * gid, rgb.x); ST(c0, 4 * gid + 1, rgb.y); ST(c0, 4 * gid + 2, rgb.z); ST(c0, 4 * gid + 3, var);
ST(g0, 4 * gid, nn.x); ST(g0, 4 * gid + 1, nn.y); ST(g0, 4 * gid + 2, nn.z); ST(g0, 4 * gid + 3, z);
ST(a0, 4 * gid, al.x); ST(a0, 4 * gid + 1, al.y); ST(a0, 4 * gid + 2, al.z); ST(a0, 4 * gid + 3, fmaxf(zx, zy));
`
}

// The logarithm (to 2) of the mean light in each tile of the picture: of the mean, for a
// pixel no path has found light for yet would count for more than all others.
@ _fin_tiles_src → s {
    ^ `
if (gid >= tw * th) { return; }
int w = (int)width; int h = (int)height; int sd = (int)side; int tx = (int)(gid % tw); int ty = (int)(gid / tw); float s = 0.0f; float n = 0.0f;
for (int j = 0; j < sd; j++) { for (int i = 0; i < sd; i++) { int x = tx * sd + i; int y = ty * sd + j; if (x >= w || y >= h) { continue; } vec4 v = LDV4(film, ((long long)y * w + x) * 16); float l = (0.2126f * v.x + 0.7152f * v.y + 0.0722f * v.z) / fmaxf(v.w, 1.0f); s += l; n += 1.0f; } }
ST(out, gid, log2f(fmaxf(s / n, 1e-12f)));
`
}

// The frame before (`hc`, `hg`; the fourth of hc is its variance, `hn` how many
// frames are in it) where this one's pixels were then. `cam` holds both cameras.
@ _fin_time_src → s {
    ^ `
int w = (int)width; int h = (int)height; if (gid >= (long long)w * h) { return; }
int x = (int)(gid % w); int y = (int)(gid / w);
vec4 c = LDV4(c0, 4 * gid); vec4 g = LDV4(g0, 4 * gid); vec3 cur = vec3(c.x, c.y, c.z);
vec4 ax = LDV4(cam, 0); vec4 ay = LDV4(cam, 4); vec4 az = LDV4(cam, 8); vec4 e = LDV4(cam, 12); vec4 bx = LDV4(cam, 16); vec4 by = LDV4(cam, 20); vec4 bz = LDV4(cam, 24); vec4 f = LDV4(cam, 28);
float sx = 2.0f * ((float)x + 0.5f) / (float)w - 1.0f; float sy = 1.0f - 2.0f * ((float)y + 0.5f) / (float)h;
vec3 d = normalize(vec3(ax.x, ax.y, ax.z) * (sx * ax.w) + vec3(ay.x, ay.y, ay.z) * (sy * ay.w) - vec3(az.x, az.y, az.z));
bool far_ = g.w <= 0.0f; vec3 v = far_ ? d : vec3(e.x, e.y, e.z) + d * g.w - vec3(f.x, f.y, f.z);
float dz = -dot(v, vec3(bz.x, bz.y, bz.z)); vec3 out3 = cur; float var = c.w; float frames = 1.0f;
if (use > 0 && dz > 1e-6f) {
    float px = (dot(v, vec3(bx.x, bx.y, bx.z)) / (dz * bx.w) + 1.0f) * 0.5f * (float)w - 0.5f; float py = (1.0f - dot(v, vec3(by.x, by.y, by.z)) / (dz * by.w)) * 0.5f * (float)h - 0.5f;
    if (px > -0.5f && py > -0.5f && px < (float)w - 0.5f && py < (float)h - 0.5f) {
        int ix = (int)floorf(px); int iy = (int)floorf(py); float fx = px - (float)ix; float fy = py - (float)iy; float want = far_ ? 0.0f : length(v);
        vec3 sum = vec3(0.0f); float sv = 0.0f; float sw = 0.0f; float sn = 0.0f;
        for (int k = 0; k < 4; k++) {
            int qx = ix + (k & 1); int qy = iy + (k >> 1); if (qx < 0 || qy < 0 || qx >= w || qy >= h) { continue; }
            long long q = ((long long)qy * w + qx) * 4; vec4 og = LDV4(hg, q); bool same = far_ ? og.w <= 0.0f : (og.w > 0.0f && fabsf(og.w - want) < 0.03f * want + 2.0f * LD(a0, 4 * gid + 3) && og.x * g.x + og.y * g.y + og.z * g.z > 0.8f * (g.x * g.x + g.y * g.y + g.z * g.z) - 0.1f);
            if (!same) { continue; }
            float wt = ((k & 1) != 0 ? fx : 1.0f - fx) * ((k >> 1) != 0 ? fy : 1.0f - fy); vec4 oc = LDV4(hc, q); sum += vec3(oc.x, oc.y, oc.z) * wt; sv += oc.w * wt; sw += wt; sn += LD(hn, q / 4) * wt;
        }
        if (sw > 0.05f) {
            vec3 old = sum / sw; float n = sn / sw;
            // what the frame before says must be possible here now
            vec3 m = vec3(0.0f); vec3 m2 = vec3(0.0f); float cnt = 0.0f;
            for (int j = -2; j <= 2; j++) { for (int i = -2; i <= 2; i++) { int qx = x + i; int qy = y + j; if (qx < 0 || qy < 0 || qx >= w || qy >= h) { continue; } vec4 q = LDV4(c0, ((long long)qy * w + qx) * 4); vec3 q3 = vec3(q.x, q.y, q.z); m += q3; m2 += q3 * q3; cnt += 1.0f; } }
            m = m / cnt; vec3 sd = fmaxf(m2 / cnt - m * m, vec3(0.0f)); sd = vec3(sqrtf(sd.x), sqrtf(sd.y), sqrtf(sd.z)) * 1.25f + vec3(1e-4f);
            old = fminf(fmaxf(old, m - sd), m + sd);
            frames = fminf(n + 1.0f, 8.0f); float a = 1.0f / frames; out3 = mix(old, cur, a); var = mix(sv / sw * (1.0f - a), var * a, a) ;
        }
    }
}
ST(c1, 4 * gid, out3.x); ST(c1, 4 * gid + 1, out3.y); ST(c1, 4 * gid + 2, out3.z); ST(c1, 4 * gid + 3, var); ST(n1, gid, frames);
`
}

// One round of smoothing, `gap` pixels between the 5 × 5 places looked at.
@ _fin_smooth_src → s {
    ^ `
int w = (int)width; int h = (int)height; if (gid >= (long long)w * h) { return; }
int x = (int)(gid % w); int y = (int)(gid / w); int s = (int)gap;
vec4 c = LDV4(src, 4 * gid); vec4 g = LDV4(g0, 4 * gid); float dz = LD(a0, 4 * gid + 3); float l = 0.2126f * c.x + 0.7152f * c.y + 0.0722f * c.z;
float v = 0.0f; float vw = 0.0f;
for (int j = -1; j <= 1; j++) { for (int i = -1; i <= 1; i++) { int qx = x + i; int qy = y + j; if (qx < 0 || qy < 0 || qx >= w || qy >= h) { continue; } float k = (i == 0 ? 2.0f : 1.0f) * (j == 0 ? 2.0f : 1.0f); v += k * LD(src, ((long long)qy * w + qx) * 4 + 3); vw += k; } }
float sl = 1.0f / ((float)strength * sqrtf(fmaxf(v / vw, 0.0f)) + 1e-5f + 0.002f * l);
vec3 sum = vec3(c.x, c.y, c.z) * 0.140625f; float sv = c.w * 0.01977539f; float sw = 0.140625f;
for (int j = -2; j <= 2; j++) { for (int i = -2; i <= 2; i++) {
    if (i == 0 && j == 0) { continue; }
    int qx = x + i * s; int qy = y + j * s; if (qx < 0 || qy < 0 || qx >= w || qy >= h) { continue; }
    long long q = ((long long)qy * w + qx) * 4; vec4 o = LDV4(src, q); vec4 og = LDV4(g0, q); if ((og.w <= 0.0f) != (g.w <= 0.0f)) { continue; }
    float k = (i == 0 ? 0.375f : (i == 1 || i == -1 ? 0.25f : 0.0625f)) * (j == 0 ? 0.375f : (j == 1 || j == -1 ? 0.25f : 0.0625f));
    float gl = sqrtf(g.x * g.x + g.y * g.y + g.z * g.z); float ogl = sqrtf(og.x * og.x + og.y * og.y + og.z * og.z); float same = fminf(gl, ogl); same = same * same;
    // where normals say little, they are asked little
    float dn = (g.x * og.x + g.y * og.y + g.z * og.z) / fmaxf(gl * ogl, 1e-6f); float wn = g.w > 0.0f ? mix(1.0f, powf(clamp(dn, 0.0f, 1.0f), 48.0f), 0.3f + 0.7f * same) : 1.0f;
    float dist = sqrtf((float)(i * i + j * j)) * (float)s; float wz = fabsf(og.w - g.w) / (1.5f * dz * dist + 0.004f * g.w + 1e-6f); float ol = 0.2126f * o.x + 0.7152f * o.y + 0.0722f * o.z;
    float t = k * wn * expf(-wz - fabsf(ol - l) * sl); sum += vec3(o.x, o.y, o.z) * t; sv += o.w * t * t; sw += t;
} }
sum = sum / sw; sv = sv / (sw * sw);
ST(dst, 4 * gid, sum.x); ST(dst, 4 * gid + 1, sum.y); ST(dst, 4 * gid + 2, sum.z); ST(dst, 4 * gid + 3, sv);
`
}

// The light with its colours again, a quarter as wide and high: what glows.
@ _fin_quarter_src → s {
    ^ `
int w = (int)width; int h = (int)height; int qw = (w + 3) / 4; int qh = (h + 3) / 4; if (gid >= (long long)qw * qh) { return; }
int x = (int)(gid % qw); int y = (int)(gid / qw); vec3 s = vec3(0.0f); float n = 0.0f;
for (int j = 0; j < 4; j++) { for (int i = 0; i < 4; i++) { int a = 4 * x + i; int b = 4 * y + j; if (a >= w || b >= h) { continue; } long long q = ((long long)b * w + a) * 4; vec4 c = LDV4(src, q); vec4 al = LDV4(a0, q); s += vec3(c.x * al.x, c.y * al.y, c.z * al.z); n += 1.0f; } }
s = s / n; ST(dst, 4 * gid, s.x); ST(dst, 4 * gid + 1, s.y); ST(dst, 4 * gid + 2, s.z); ST(dst, 4 * gid + 3, 1.0f);
`
}

@ _fin_blur_src → s {
    ^ `
int w = (int)width; int h = (int)height; if (gid >= (long long)w * h) { return; }
int x = (int)(gid % w); int y = (int)(gid / w); float sg = (float)sigma; int r = (int)(sg * 2.6f) + 1; vec3 s = vec3(0.0f); float n = 0.0f;
for (int k = -r; k <= r; k++) { int a = across > 0 ? x + k : x; int b = across > 0 ? y : y + k; if (a < 0 || b < 0 || a >= w || b >= h) { continue; } float t = expf(-0.5f * (float)(k * k) / (sg * sg)); vec4 c = LDV4(src, ((long long)b * w + a) * 4); s += vec3(c.x, c.y, c.z) * t; n += t; }
s = s / n; ST(dst, 4 * gid, s.x); ST(dst, 4 * gid + 1, s.y); ST(dst, 4 * gid + 2, s.z); ST(dst, 4 * gid + 3, 1.0f);
`
}

// Light into numbers for a screen: the lens' glow and dark corners, the exposure, AgX's
// curve (Sobotka; Wrensch's fit), grain, and a rounding that leaves no bands.
@ _fin_tone_src → s {
    ^ `
int w = (int)width; int h = (int)height; if (gid >= (long long)w * h) { return; }
int x = (int)(gid % w); int y = (int)(gid / w); vec4 c4_ = LDV4(src, 4 * gid); vec4 al = LDV4(a0, 4 * gid); vec3 c = vec3(c4_.x * al.x, c4_.y * al.y, c4_.z * al.z);
int qw = (w + 3) / 4; int qh = (h + 3) / 4; float u = ((float)x + 0.5f) * 0.25f - 0.5f; float v = ((float)y + 0.5f) * 0.25f - 0.5f; int ux = (int)floorf(u); int uy = (int)floorf(v); float fx = u - (float)ux; float fy = v - (float)uy;
FN(vec3, glow, int i, int j) { i = i < 0 ? 0 : (i >= qw ? qw - 1 : i); j = j < 0 ? 0 : (j >= qh ? qh - 1 : j); long long q = ((long long)j * qw + i) * 4; vec4 a = LDV4(b1, q); vec4 b = LDV4(b2, q); vec4 e = LDV4(b3, q); return vec3(a.x, a.y, a.z) * 0.5f + vec3(b.x, b.y, b.z) * 0.3f + vec3(e.x, e.y, e.z) * 0.2f; }
vec3 gl = mix(mix(glow(ux, uy), glow(ux + 1, uy), fx), mix(glow(ux, uy + 1), glow(ux + 1, uy + 1), fx), fy); c = mix(c, gl, (float)bloom);
float px = ((float)x + 0.5f) / (float)w - 0.5f; float py = (((float)y + 0.5f) / (float)h - 0.5f) * (float)h / (float)w; float r2 = (px * px + py * py) * 4.0f; float vd = 1.0f + (float)vignette * r2; float vg = 1.0f / (vd * vd); c = c * vg;
c = c * vec3((float)warm_r, 1.0f, (float)warm_b);
unsigned int hs = (unsigned int)gid * 747796405u ^ ((unsigned int)frame * 2654435761u); hs = hs ^ (hs >> 15); hs = hs * 0x2c1b3c6du; hs = hs ^ (hs >> 12); hs = hs * 0x297a2d39u; hs = hs ^ (hs >> 15);
float n1 = (float)(hs & 65535u) * 1.5258789e-5f; float n2 = (float)(hs >> 16) * 1.5258789e-5f;
vec3 t = vec3(c.x * 0.842479062f + c.y * 0.0784336f + c.z * 0.0792237451f, c.x * 0.0423282423f + c.y * 0.878468636f + c.z * 0.0791661275f, c.x * 0.0423756549f + c.y * 0.0784336f + c.z * 0.879142974f);
FN(float, curve, float q) { q = clamp((log2f(fmaxf(q, 1e-10f)) + 12.47393f) / 16.5f, 0.0f, 1.0f); float q2 = q * q; float q4 = q2 * q2; return 15.5f * q4 * q2 - 40.14f * q4 * q + 31.96f * q4 - 6.868f * q2 * q + 0.4298f * q2 + 0.1191f * q - 0.00232f; }
t = vec3(curve(t.x), curve(t.y), curve(t.z)); t = fmaxf(t, vec3(0.0f));
float ct = (float)contrast; t = vec3(powf(t.x, ct), powf(t.y, ct), powf(t.z, ct)); float lm = 0.2126f * t.x + 0.7152f * t.y + 0.0722f * t.z; t = vec3(lm) + (t - vec3(lm)) * (float)saturation;
vec3 o = vec3(t.x * 1.196879005f - t.y * 0.0980208811f - t.z * 0.0990297441f, t.x * -0.0528968518f + t.y * 1.15190313f - t.z * 0.0989611768f, t.x * -0.0529716355f - t.y * 0.0980434501f + t.z * 1.151073673f);
float gr = (float)grain * (n1 + n2 - 1.0f) * (0.35f + lm); float di = (n1 - n2);
o = vec3(clamp(o.x + gr, 0.0f, 1.0f), clamp(o.y + gr, 0.0f, 1.0f), clamp(o.z + gr, 0.0f, 1.0f));
ST(out, 3 * gid, clamp(o.x * 255.0f + di * 0.9f + 0.5f, 0.0f, 255.0f)); ST(out, 3 * gid + 1, clamp(o.y * 255.0f + di * 0.9f + 0.5f, 0.0f, 255.0f)); ST(out, 3 * gid + 2, clamp(o.z * 255.0f + di * 0.9f + 0.5f, 0.0f, 255.0f));
`
}
