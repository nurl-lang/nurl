// fluid3d/noise.nu — noise in a kernel: gradient noise, sums of octaves, and a flow
// without sources made of them.

// `mixbits(u)`, `rnd(seed, k)` 0 … 1, `noise(p, seed)` about -1 … 1, `noise_sum(p,
// octaves, seed)`, `curl_noise(p, seed)`: velocities of about 1 over lengths of about 1.
@ _noise_src → s {
    ^ `
FN(unsigned int, mixbits, unsigned int h) { h = h ^ (h >> 16); h = h * 0x7feb352du; h = h ^ (h >> 15); h = h * 0x846ca68bu; return h ^ (h >> 16); }
FN(float, rnd, unsigned int seed_, unsigned int k) { return (float)(mixbits(seed_ * 2654435761u ^ (k * 747796405u + 0x9e3779b9u)) >> 8) * 5.9604645e-8f; }
FN(float, n_grad, unsigned int h, float x, float y, float z) {
    unsigned int k = h & 15u; float a = k < 8u ? x : y; float b = k < 4u ? y : ((k == 12u || k == 14u) ? x : z);
    return ((k & 1u) != 0u ? -a : a) + ((k & 2u) != 0u ? -b : b);
}
FN(float, noise, vec3 p, unsigned int seed_) {
    float x = floorf(p.x); float y = floorf(p.y); float z = floorf(p.z); float fx = p.x - x; float fy = p.y - y; float fz = p.z - z;
    unsigned int X = (unsigned int)(int)x * 73856093u; unsigned int Y = (unsigned int)(int)y * 19349663u; unsigned int Z = (unsigned int)(int)z * 83492791u ^ seed_ * 2654435761u; unsigned int X1 = X + 73856093u; unsigned int Y1 = Y + 19349663u; unsigned int Z1 = ((unsigned int)((int)z + 1) * 83492791u) ^ seed_ * 2654435761u;
    float u = fx * fx * fx * (fx * (fx * 6.0f - 15.0f) + 10.0f); float v = fy * fy * fy * (fy * (fy * 6.0f - 15.0f) + 10.0f); float w = fz * fz * fz * (fz * (fz * 6.0f - 15.0f) + 10.0f);
    float a = mix(mix(n_grad(mixbits(X ^ Y ^ Z), fx, fy, fz), n_grad(mixbits(X1 ^ Y ^ Z), fx - 1.0f, fy, fz), u), mix(n_grad(mixbits(X ^ Y1 ^ Z), fx, fy - 1.0f, fz), n_grad(mixbits(X1 ^ Y1 ^ Z), fx - 1.0f, fy - 1.0f, fz), u), v);
    float b = mix(mix(n_grad(mixbits(X ^ Y ^ Z1), fx, fy, fz - 1.0f), n_grad(mixbits(X1 ^ Y ^ Z1), fx - 1.0f, fy, fz - 1.0f), u), mix(n_grad(mixbits(X ^ Y1 ^ Z1), fx, fy - 1.0f, fz - 1.0f), n_grad(mixbits(X1 ^ Y1 ^ Z1), fx - 1.0f, fy - 1.0f, fz - 1.0f), u), v);
    return mix(a, b, w);
}
FN(float, noise_sum, vec3 p, int octaves, unsigned int seed_) { float s = 0.0f; float a = 1.0f; for (int k = 0; k < octaves; k++) { s += a * noise(p, seed_ + (unsigned int)k * 17u); p = p * 2.03f; a = a * 0.5f; } return s; }
FN(vec3, curl_noise, vec3 p, unsigned int seed_) {
    float e = 0.05f; vec3 ex = vec3(e, 0.0f, 0.0f); vec3 ey = vec3(0.0f, e, 0.0f); vec3 ez = vec3(0.0f, 0.0f, e); unsigned int b = seed_ + 101u; unsigned int c = seed_ + 202u;
    float zy = noise(p + ey, c) - noise(p - ey, c); float yz = noise(p + ez, b) - noise(p - ez, b); float xz = noise(p + ez, seed_) - noise(p - ez, seed_);
    float zx = noise(p + ex, c) - noise(p - ex, c); float yx = noise(p + ex, b) - noise(p - ex, b); float xy = noise(p + ey, seed_) - noise(p - ey, seed_);
    return vec3(zy - yz, xz - zx, yx - xy) * (0.5f / e);
}
`
}
