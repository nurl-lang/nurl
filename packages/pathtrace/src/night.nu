// pathtrace/night.nu — stars and the northern lights.
//
// Stars are points: their light is spread over the pixel that sees them, and their
// numbers grow with faintness as they do in the sky. The northern lights are curtains
// from 100 to 260 km up, folded by noise, green low down and red high up.

// `stars(d, pixel)` and `aurora(d, chance)`: what comes from behind the air in the
// direction d. The kernel has h32 and says how much there is: n_star, n_aur, n_time.
@ _night_src → s {
    ^ `
FN(float, nnoise, vec2 p) {
    float x = floorf(p.x); float y = floorf(p.y); float u = p.x - x; float v = p.y - y; u = u * u * (3.0f - 2.0f * u); v = v * v * (3.0f - 2.0f * v);
    unsigned int a = (unsigned int)(int)x * 73856093u; unsigned int b = (unsigned int)(int)y * 19349663u; unsigned int a1 = a + 73856093u; unsigned int b1 = b + 19349663u;
    return mix(mix((float)(h32(a ^ b) & 65535u), (float)(h32(a1 ^ b) & 65535u), u), mix((float)(h32(a ^ b1) & 65535u), (float)(h32(a1 ^ b1) & 65535u), u), v) * 1.5259022e-5f;
}
FN(vec3, stars, vec3 d, float pix) {
    // cells on the faces of a cube, two sizes: few bright ones, many faint ones
    vec3 a = vec3(fabsf(d.x), fabsf(d.y), fabsf(d.z)); float m = fmaxf(a.x, fmaxf(a.y, a.z)); int face = 0; vec2 q = vec2(0.0f);
    if (a.x >= a.y && a.x >= a.z) { face = d.x > 0.0f ? 0 : 1; q = vec2(d.y, d.z); } else if (a.y >= a.z) { face = d.y > 0.0f ? 2 : 3; q = vec2(d.x, d.z); } else { face = d.z > 0.0f ? 4 : 5; q = vec2(d.x, d.y); }
    q = q / m; vec3 s = vec3(0.0f); float r = fmaxf(pix, 0.0004f) * 0.75f;
    float band = expf(-sq(dot(d, normalize(vec3(0.45f, 0.62f, -0.64f))) * 4.2f));
    for (int lv = 0; lv < 2; lv++) {
        float n = lv == 0 ? 22.0f : 130.0f; vec2 c = (q + vec2(1.0f)) * (0.5f * n); int cx = (int)floorf(c.x); int cy = (int)floorf(c.y);
        for (int k = 0; k < 9; k++) {
            int x = cx + k % 3 - 1; int y = cy + k / 3 - 1; unsigned int h = h32((unsigned int)(x + 512 * y) * 2654435761u ^ (unsigned int)(face * 7 + lv * 91 + 5)); unsigned int g = h32(h + 1u);
            vec2 o = vec2((float)x + (float)(h & 1023u) / 1024.0f, (float)y + (float)((h >> 10) & 1023u) / 1024.0f) * (2.0f / n) - vec2(1.0f); vec2 e = (o - q) * m; float d2 = dot(e, e); if (d2 > 9.0f * r * r) { continue; }
            // magnitudes: ten to the half more for each fainter one
            float u = (float)(g & 65535u) * 1.5258789e-5f + 1e-5f; float mag = (lv == 0 ? 3.6f : 6.9f) + 1.96f * log10f(u); if (lv == 1 && (float)(g >> 24) / 255.0f > 0.45f + 0.55f * band) { continue; }
            float t = (float)((g >> 16) & 255u) / 255.0f; vec3 cl = mix(vec3(1.0f, 0.78f, 0.55f), vec3(0.72f, 0.84f, 1.0f), t);
            float fl = 4.2e-10f * powf(10.0f, -0.4f * mag); s += cl * (fl * expf(-d2 / (r * r)) / (3.1415927f * r * r));
        }
    }
    float mw = nnoise(vec2(d.x * 9.0f + d.z * 4.0f, d.y * 9.0f)) * 0.6f + nnoise(vec2(d.x * 23.0f, d.y * 23.0f + d.z * 17.0f)) * 0.4f;
    s += vec3(1.0f, 0.95f, 0.9f) * (2.2e-7f * band * (0.25f + 1.5f * mw)) + vec3(2.0e-8f, 2.6e-8f, 2.4e-8f);
    return s * clamp(d.y * 14.0f, 0.0f, 1.0f);
}
FN(float, curtain, vec2 p, float h) {
    // a line that wanders over the sky, sharp on one side, with rays along it
    vec2 w = vec2(nnoise(p * 0.011f + vec2(n_time * 0.006f, 3.1f)) - 0.5f, nnoise(p * 0.011f + vec2(7.7f, n_time * 0.005f)) - 0.5f); vec2 q = p + w * 120.0f; float s = 0.0f;
    for (int k = 0; k < 3; k++) {
        float y0 = -120.0f + 130.0f * (float)k + 46.0f * sinf(q.x * 0.016f + (float)k * 2.1f + n_time * 0.021f) + 17.0f * sinf(q.x * 0.047f - n_time * 0.05f + (float)k);
        float e = q.y + y0 + 260.0f; float sh = e > 0.0f ? expf(-e / 13.0f) : expf(e / 2.2f); float ray = 0.35f + 1.3f * sq(nnoise(vec2(q.x * 0.33f + (float)k * 31.0f + n_time * 0.35f, 0.5f))) + 0.5f * nnoise(vec2(q.x * 1.1f - n_time * 0.8f, 9.5f));
        float on = clamp(nnoise(vec2(q.x * 0.008f + (float)k * 5.3f - n_time * 0.012f, 1.5f)) * 2.6f - 0.75f, 0.0f, 1.0f); s += sh * ray * on;
    }
    return s;
}
FN(vec3, aurora, vec3 d, float j) {
    if (d.y < 0.03f) { return vec3(0.0f); }
    vec3 s = vec3(0.0f); int n = 48; float re = 6371.0f;
    for (int i = 0; i < n; i++) {
        float x = ((float)i + j) / (float)n; float h = 98.0f + 190.0f * x * x; float dh = 380.0f * x / (float)n; float b = re * d.y; float t = sqrtf(b * b + 2.0f * re * h + h * h) - b;
        float c = curtain(vec2(d.x * t, d.z * t), h); float lo = expf(-(h - 98.0f) / 24.0f) * clamp((h - 97.0f) * 0.5f, 0.0f, 1.0f); float hi_ = expf(-sq((h - 190.0f) / 55.0f)); float slant = 1.0f / fmaxf(sqrtf(d.y * d.y + 2.0f * h / re), 0.05f);
        s += (vec3(0.10f, 1.0f, 0.32f) * lo + vec3(0.62f, 0.06f, 0.24f) * (0.16f * hi_) + vec3(0.28f, 0.05f, 0.55f) * (0.22f * expf(-(h - 98.0f) / 7.0f))) * (c * dh * slant * 0.05f);
    }
    return s * (9.0e-6f * n_aur);
}
`
}
