// bvh/kernel.nu — a ray through instances of trees, as helpers for a checked
// kernel (gpukit's FN and vec3).
//
// The kernel has three f32 device buffers, bound under these names:
//
//   bvh_n   nodes, bvh8 words, of all trees one after the other: 5 groups of 4 a node
//   bvh_t   triangles in the trees' order, 3 groups a triangle: the first corner, the
//           way to the second, the way to the third; the fourth numbers are the
//           caller's
//   bvh_i   instances in the top tree's order, 4 groups an instance: three rows of the
//           transform from the world to the tree, then, as bits (AS_UINT), the
//           tree's first node, its first triangle, and two of the caller's
//
// Node and entry numbers in a tree count from the tree's own first. The top tree
// is at node `top`, of instances (at most one in a leaf).
//
//   bool walk(vec3 from, vec3 dir, float tmin, float tmax, bool any, int top)
//
// is whether something is hit, any of it or the nearest, and leaves
//
//   hit_t (in lengths of dir), hit_tri (in bvh_t), hit_inst, hit_u, hit_v
//
// Put `( bvh_walk_src )` at the start of the body, before what calls it.
//
// `( bvh_walk_lean_src lean )` is the same with `lean`, statements that may bend the ray
// (`lo`, `ld`, in the world) as it goes into an instance, whose last four numbers are
// `m3`: a lean of the ray is the other way round one of the thing. The instance's box
// has to hold the thing as it leans.

$ `stdlib/core/string.nu`

@ bvh_walk_src → String { ^ ( bvh_walk_lean_src `` ) }

@ bvh_walk_lean_src s lean → String {
    : ~ String o ( string_from `
LOCAL_L(bvh_stk, 72);
float hit_t = 0.0f; float hit_u = 0.0f; float hit_v = 0.0f;
int hit_tri = -1; int hit_inst = -1;
FN(float, bvh_inv, float x) {
    // (a component of 0 would make 0 * inf: far away does as well)
    return fabsf(x) > 1e-20f ? 1.0f / x : (x < 0.0f ? -1e20f : 1e20f);
}
FN(bool, walk, vec3 from, vec3 dir, float tmin, float tmax, bool any, int top) {
    hit_t = tmax; hit_tri = -1; hit_inst = -1;
    int sp = 0; int floor_ = -1; int inst = -1;
    vec3 o = from; vec3 d = dir;
    vec3 r = vec3(bvh_inv(d.x), bvh_inv(d.y), bvh_inv(d.z));
    unsigned int oct = ((d.x < 0.0f ? 0u : 4u) | (d.y < 0.0f ? 0u : 2u) | (d.z < 0.0f ? 0u : 1u)) * 0x1010101u;
    unsigned int node0 = (unsigned int)top; unsigned int tri0 = 0u;
    unsigned int nx = 0u; unsigned int ny = 0x80000000u;
    unsigned int tx = 0u; unsigned int ty = 0u;
    while (true) {
        if (ny > 0x00FFFFFFu) {
            unsigned int hits = ny;
            int bit = 31 - CLZ(hits);
            unsigned int base = nx;
            ny = ny & ~(1u << bit);
            if (ny > 0x00FFFFFFu && sp < 72) { ST(bvh_stk, sp, (long long)(((unsigned long long)nx << 32) | ny)); sp++; }
            unsigned int slot = ((unsigned int)bit - 24u) ^ (oct & 255u);
            unsigned int child = base + (unsigned int)POPC(hits & ~(0xFFFFFFFFu << slot) & 255u) + node0;
            long long at = (long long)child * 20;
            vec4 n0 = LDV4(bvh_n, at);
            vec4 n1 = LDV4(bvh_n, at + 4);
            vec4 n2 = LDV4(bvh_n, at + 8);
            vec4 n3 = LDV4(bvh_n, at + 12);
            vec4 n4 = LDV4(bvh_n, at + 16);
            unsigned int e = AS_UINT(n0.w);
            vec3 step = vec3(AS_FLOAT(((e + 127u) & 255u) << 23), AS_FLOAT((((e >> 8) + 127u) & 255u) << 23), AS_FLOAT((((e >> 16) + 127u) & 255u) << 23)) * r;
            vec3 org = (vec3(n0.x, n0.y, n0.z) - o) * r;
            nx = AS_UINT(n1.x); tx = AS_UINT(n1.y); ty = 0u;
            unsigned int hitmask = 0u;
            UNROLL for (int half_ = 0; half_ < 2; half_++) {
                unsigned int meta = half_ == 0 ? AS_UINT(n1.z) : AS_UINT(n1.w);
                unsigned int inner = (meta & (meta << 1)) & 0x10101010u;
                unsigned int imask = (inner >> 4) * 255u;
                unsigned int idx = (meta ^ (oct & imask)) & 0x1F1F1F1Fu;
                unsigned int bits = (meta >> 5) & 0x07070707u;
                unsigned int lx = half_ == 0 ? AS_UINT(n2.x) : AS_UINT(n2.y);
                unsigned int ly = half_ == 0 ? AS_UINT(n2.z) : AS_UINT(n2.w);
                unsigned int lz = half_ == 0 ? AS_UINT(n3.x) : AS_UINT(n3.y);
                unsigned int hx = half_ == 0 ? AS_UINT(n3.z) : AS_UINT(n3.w);
                unsigned int hy = half_ == 0 ? AS_UINT(n4.x) : AS_UINT(n4.y);
                unsigned int hz = half_ == 0 ? AS_UINT(n4.z) : AS_UINT(n4.w);
                unsigned int ax = d.x < 0.0f ? hx : lx; unsigned int bx = d.x < 0.0f ? lx : hx;
                unsigned int ay = d.y < 0.0f ? hy : ly; unsigned int by = d.y < 0.0f ? ly : hy;
                unsigned int az = d.z < 0.0f ? hz : lz; unsigned int bz = d.z < 0.0f ? lz : hz;
                UNROLL for (int k = 0; k < 4; k++) {
                    int sh = 8 * k;
                    float t0 = fmaxf(fmaxf((float)((ax >> sh) & 255u) * step.x + org.x, (float)((ay >> sh) & 255u) * step.y + org.y), fmaxf((float)((az >> sh) & 255u) * step.z + org.z, tmin));
                    float t1 = fminf(fminf((float)((bx >> sh) & 255u) * step.x + org.x, (float)((by >> sh) & 255u) * step.y + org.y), fminf((float)((bz >> sh) & 255u) * step.z + org.z, hit_t));
                    if (t0 <= t1 * 1.0000005f) { hitmask = hitmask | (((bits >> sh) & 255u) << ((idx >> sh) & 31u)); }
                }
            }
            ny = (hitmask & 0xFF000000u) | (e >> 24);
            ty = hitmask & 0x00FFFFFFu;
        } else {
            tx = nx; ty = ny; nx = 0u; ny = 0u;
        }
        while (ty != 0u) {
            int j = 31 - CLZ(ty);
            ty = ty & ~(1u << j);
            if (inst < 0) {
                if (ty != 0u && sp < 72) { ST(bvh_stk, sp, (long long)(((unsigned long long)tx << 32) | ty)); sp++; }
                if (ny > 0x00FFFFFFu && sp < 72) { ST(bvh_stk, sp, (long long)(((unsigned long long)nx << 32) | ny)); sp++; }
                floor_ = sp;
                inst = (int)(tx + (unsigned int)j);
                long long ia = (long long)inst * 16;
                vec4 m0 = LDV4(bvh_i, ia); vec4 m1 = LDV4(bvh_i, ia + 4); vec4 m2 = LDV4(bvh_i, ia + 8); vec4 m3 = LDV4(bvh_i, ia + 12);
                vec3 lo = from; vec3 ld = dir;
` )
    ( string_push_str o lean )
    ( string_push_str o `
                o = vec3(m0.x * lo.x + m0.y * lo.y + m0.z * lo.z + m0.w, m1.x * lo.x + m1.y * lo.y + m1.z * lo.z + m1.w, m2.x * lo.x + m2.y * lo.y + m2.z * lo.z + m2.w);
                d = vec3(m0.x * ld.x + m0.y * ld.y + m0.z * ld.z, m1.x * ld.x + m1.y * ld.y + m1.z * ld.z, m2.x * ld.x + m2.y * ld.y + m2.z * ld.z);
                r = vec3(bvh_inv(d.x), bvh_inv(d.y), bvh_inv(d.z));
                oct = ((d.x < 0.0f ? 0u : 4u) | (d.y < 0.0f ? 0u : 2u) | (d.z < 0.0f ? 0u : 1u)) * 0x1010101u;
                node0 = AS_UINT(m3.x); tri0 = AS_UINT(m3.y);
                nx = 0u; ny = 0x80000000u; ty = 0u;
            } else {
                long long ta = (long long)(tx + (unsigned int)j + tri0);
                vec4 v0 = LDV4(bvh_t, ta * 12); vec4 e1 = LDV4(bvh_t, ta * 12 + 4); vec4 e2 = LDV4(bvh_t, ta * 12 + 8);
                vec3 a = vec3(e1.x, e1.y, e1.z); vec3 b = vec3(e2.x, e2.y, e2.z);
                vec3 p = cross(d, b);
                float det = dot(a, p);
                float idet = 1.0f / det;
                vec3 s = o - vec3(v0.x, v0.y, v0.z);
                float u = dot(s, p) * idet;
                vec3 q = cross(s, a);
                float v = dot(d, q) * idet;
                float t = dot(b, q) * idet;
                if (det != 0.0f && u >= 0.0f && v >= 0.0f && u + v <= 1.0f && t > tmin && t < hit_t) {
                    hit_t = t; hit_u = u; hit_v = v; hit_tri = (int)ta; hit_inst = inst;
                    if (any) { return true; }
                }
            }
        }
        if (ny <= 0x00FFFFFFu) {
            if (inst >= 0 && sp == floor_) {
                inst = -1; floor_ = -1; o = from; d = dir;
                r = vec3(bvh_inv(d.x), bvh_inv(d.y), bvh_inv(d.z));
                oct = ((d.x < 0.0f ? 0u : 4u) | (d.y < 0.0f ? 0u : 2u) | (d.z < 0.0f ? 0u : 1u)) * 0x1010101u;
                node0 = (unsigned int)top; tri0 = 0u;
            }
            if (sp <= 0) { break; }
            sp--;
            unsigned long long g = (unsigned long long)LD(bvh_stk, sp);
            nx = (unsigned int)(g >> 32); ny = (unsigned int)(g & 0xFFFFFFFFull);
        }
    }
    return hit_tri >= 0;
}
` )
    ^ o
}
