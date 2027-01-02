// world3d/fly_light.nu — the page that flies through a made world: its shaders.
//
// They stand in the page as they are, one element each; `common` goes in front of all.

@ fly_shaders → s {
    ^ `
<script type="x-shader" id="common">
precision highp float; precision highp int; precision highp sampler2D; precision highp sampler2DArray; precision highp sampler3D; precision highp sampler2DShadow;
layout(std140) uniform Frame {
    mat4 view_to_clip;      // from the world
    mat4 clip_to_dir;       // directions from the eye
    mat4 shadow_near; mat4 shadow_wide;
    vec4 eye;               // w: time, s
    vec4 sun;               // towards it; w: exposure
    vec4 sunlight;          // w: how much of the ground near by has shadow maps
    vec4 land;              // side, places a side, squares a side, haze
    vec4 sky_mix;           // between the two cloud pictures; cover; wind
    vec4 under;             // how much water there is over the eye, m; 0: the eye is in the air; where the map of paths begins, and one over its side
    vec4 ages;              // how old the two cloud pictures are, s; z: which picture of a round this is, for noise that is new in each
};
uniform sampler2D t_tread; uniform sampler2D t_height, t_water, t_normal, t_kinds, t_sky, t_cloud_a, t_cloud_b, t_shade, t_detail;
uniform sampler3D t_noise;
const float PI = 3.14159265;
float sat(float x) { return clamp(x, 0.0, 1.0); }
float lum(vec3 c) { return dot(c, vec3(0.2126, 0.7152, 0.0722)); }
float hash(vec2 p) { vec3 q = fract(vec3(p.xyx) * 0.1031); q += dot(q, q.yzx + 33.33); return fract((q.x + q.y) * q.z); }
// Small things that lie side by side, one to a place: how far off the middle of the nearest is, how far its edge, which
// it is, and where its middle lies. (round: after how many places across it comes again, or 0)
vec2 strewn(vec2 p, float round) { if (round > 0.0) { p.x = mod(p.x, round); } vec3 q = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973)); q += dot(q, q.yzx + 33.33); return fract((q.xx + q.yz) * q.zy); }
vec3 strewing(vec2 p, float round, out vec2 to) {
    vec2 at = floor(p); vec2 f = p - at; float a = 9.0; float b = 9.0; float id = 0.0;
    for (int j = -1; j < 2; j++) for (int i = -1; i < 2; i++) { vec2 k = vec2(i, j); vec2 h = strewn(at + k, round); vec2 r = k + 0.15 + 0.7 * h - f; float d = dot(r, r); if (d < a) { b = a; a = d; to = r; id = fract(h.x * 7.31 + h.y * 3.17); } else if (d < b) { b = d; } }
    a = sqrt(a); return vec3(a, sqrt(b) - a, id);
}
// noise that is even on the screen
float grain(vec2 p) { return fract(52.9829189 * fract(dot(p + 5.588238 * ages.z, vec2(0.06711056, 0.00583715)))); }
// how trodden the ground is, 0 … 1, and how far the middle of the road is, m, or 5
float trodden(vec2 xz) { vec2 q = (xz - under.yz) * under.w; return min(q.x, q.y) <= 0.0 || max(q.x, q.y) >= 1.0 ? 0.0 : textureLod(t_tread, q, 0.0).r; }
float to_road(vec2 xz) { vec2 q = (xz - under.yz) * under.w; return min(q.x, q.y) <= 0.0 || max(q.x, q.y) >= 1.0 ? 5.0 : 5.0 * (1.0 - textureLod(t_tread, q, 0.0).g); }
vec2 to_uv(vec2 xz) { return (xz / land.x + 0.5) * ((land.y - 1.0) / land.y) + 0.5 / land.y; }
float grid(sampler2D t, vec2 xz) {
    vec2 q = clamp((xz / land.x + 0.5) * (land.y - 1.0), vec2(0.0), vec2(land.y - 1.001)); ivec2 i = ivec2(q); vec2 f = q - vec2(i);
    return mix(mix(texelFetch(t, i, 0).r, texelFetch(t, i + ivec2(1, 0), 0).r, f.x), mix(texelFetch(t, i + ivec2(0, 1), 0).r, texelFetch(t, i + ivec2(1, 1), 0).r, f.x), f.y);
}
vec2 sky_uv(vec3 d) { float e = asin(clamp(d.y, -1.0, 1.0)) / (0.5 * PI); return vec2(atan(d.z, d.x) / (2.0 * PI) + 0.5, 0.5 + 0.5 * sign(e) * sqrt(abs(e))); }
vec3 sky_at(vec3 d, float soft) { return textureLod(t_sky, sky_uv(d), soft).rgb; }
// where one finds, in a picture of the clouds painted so many seconds ago, what is now seen along d
vec2 cloud_uv(vec3 d, float old) { float y = max(d.y, 0.0); float far = 1900.0 / (y + 0.10); vec3 q = normalize(d * far + vec3(9.0, 0.0, 5.0) * old); return vec2(atan(q.z, q.x) / (2.0 * PI) + 0.5, sqrt(asin(min(q.y, 1.0)) / (0.5 * PI))); }
vec4 clouds_at(vec3 d, float soft) {
    if (d.y <= 0.0) { return vec4(0.0, 0.0, 0.0, 1.0); }
    return mix(textureLod(t_cloud_a, cloud_uv(d, ages.x), soft), textureLod(t_cloud_b, cloud_uv(d, ages.y), soft), sky_mix.x);
}
// what the open sky gives a surface that looks along n
vec3 dome(vec3 n) { return PI * 1.35 * mix(sky_at(vec3(0.0, 1.0, 0.0), 5.0) * 0.55 + sky_at(normalize(n * vec3(1.0, 0.3, 1.0) + vec3(0.0, 0.5, 0.0)), 6.0) * 0.45, vec3(0.055, 0.05, 0.04) * lum(sunlight.rgb) * max(sun.y, 0.05), 0.45 - 0.45 * n.y); }
// light from above that has come through leaves is green and gold, not blue
vec3 under_leaves(float wood) { return mix(vec3(1.0), vec3(1.10, 1.06, 0.62), sat(wood)); }
// a cloud between here and the sun
float cloud_shade(vec3 p) {
    vec3 q = p + sun.xyz * ((1700.0 - p.y) / max(sun.y, 0.08));
    float n = textureLod(t_noise, vec3(q.xz / 7000.0 + sky_mix.zw, 0.31).xzy, 0.0).r;
    return 1.0 - 0.72 * smoothstep(0.98 - sky_mix.y, 1.16 - sky_mix.y, n * 1.25) * smoothstep(0.03, 0.15, sun.y);
}
// the sun's share at a place, for the hills between
float hill_shade(vec2 xz) { return textureLod(t_shade, xz / land.x + 0.5, 0.0).r; }
// …and what the wood leaves of it at a height over the ground: no trees are drawn for that
float wood_shade(vec2 xz, float high) { return pow(textureLod(t_shade, xz / land.x + 0.5, 0.0).g, sat(1.0 - (high - 4.0) / 13.0)); }
// the air between: what comes through it, and what it adds
// (a lake of the north is brown as tea: blue goes first)
const vec3 MURK = vec3(0.21, 0.19, 0.33);
vec3 air_through(float d, float y0, float y1) {
    // (water: as far as it reaches, and what light lost on its way down to there)
    if (under.x > 0.0) { float up = y1 - eye.y; float l = up > under.x ? d * under.x / up : d; return exp(-MURK * (l + 0.8 * max(under.x - up, 0.0))); }
    float a = max(min(y0, y1), 0.0); float thick = exp(-0.5 * (max(y0, 0.0) + max(y1, 0.0)) / 1400.0); float low = exp(-a / 260.0);
    return exp(-d * (vec3(6.5e-6, 1.35e-5, 3.1e-5) * 1.5 * thick + vec3(2.2e-5) * land.w * thick + vec3(1.0e-4) * max(land.w - 1.0, 0.0) * low));
}
vec3 air_light(vec3 dir) {
    if (under.x > 0.0) { return vec3(0.026, 0.036, 0.018) * (sunlight.rgb * max(sun.y, 0.0) * 0.6 + dome(vec3(0.0, 1.0, 0.0))) * exp(-MURK * under.x) * (0.55 + 0.45 * dir.y); }
    vec3 h = normalize(vec3(dir.x, max(dir.y, 0.0) * 0.5 + 0.035, dir.z)); float t = max(dot(dir, sun.xyz), 0.0);
    return sky_at(h, 2.0) * 0.92 + sunlight.rgb * 0.018 * pow(t, 10.0);
}
// No two trees are alike: from how one is turned (a byte) come its girth, which way and how far it leans, and its tint.
vec4 own_ways(float turn) { float k = floor(turn / 6.2831853 * 255.0 + 0.5); vec3 h = fract(k * vec3(0.37137, 0.71933, 0.17731)); float a = h.y * 6.2831853; float lean = 0.010 + 0.075 * h.z * h.z * h.z * h.z; return vec4(mix(0.84, 1.17, h.x), cos(a) * lean, sin(a) * lean, fract(k * 0.5393)); }
vec3 own_tint(float k) { return mix(vec3(0.86, 0.96, 0.98), vec3(1.17, 1.04, 0.84), k); }
vec3 in_air(vec3 c, vec3 p) { vec3 r = p - eye.xyz; float d = length(r); vec3 t = air_through(d, eye.y, p.y); return c * t + air_light(r / d) * (1.0 - t); }
</script>

<script type="x-shader" id="screen_v">
out vec2 uv; void main() { uv = vec2((gl_VertexID << 1) & 2, gl_VertexID & 2); gl_Position = vec4(uv * 2.0 - 1.0, 1.0, 1.0); }
</script>

<script type="x-shader" id="sky_make_f">
// the clear sky, light scattered once in a round atmosphere and a guess at the rest
in vec2 uv; out vec4 o; uniform vec3 u_sun;
const float R = 6360000.0; const vec3 BR = vec3(5.8e-6, 13.5e-6, 33.1e-6); const float BM = 6.0e-6; const vec3 BO = vec3(0.65e-6, 1.88e-6, 0.085e-6);
vec3 thick(float h) { return vec3(exp(-h / 8000.0), exp(-h / 1200.0), max(0.0, 1.0 - abs(h - 25000.0) / 15000.0)); }
vec3 to_sun(vec3 p) {
    float b = dot(p, u_sun); float c = dot(p, p) - R * R; if (b < 0.0 && b * b - c > 0.0) { return vec3(1e9); }
    float l = -b + sqrt(b * b - dot(p, p) + (R + 60000.0) * (R + 60000.0)); vec3 s = vec3(0.0); for (int i = 0; i < 8; i++) { float t = (float(i) + 0.5) / 8.0; t = t * t; s += thick(length(p + u_sun * l * t) - R) * l * (2.0 * sqrt(t)) / 8.0; } return s;
}
vec3 lost(vec3 d) { return exp(-(BR * d.x + BM * 1.1 * d.y + BO * d.z)); }
void main() {
    float a = (uv.x - 0.5) * 2.0 * PI; float v = uv.y * 2.0 - 1.0; float e = sign(v) * v * v * 0.5 * PI; vec3 d = vec3(cos(e) * cos(a), max(sin(e), 0.0), cos(e) * sin(a)); d = normalize(d);
    vec3 p0 = vec3(0.0, R + 300.0, 0.0); float b = dot(p0, d); float l = -b + sqrt(b * b - dot(p0, p0) + (R + 60000.0) * (R + 60000.0));
    float m = dot(d, u_sun); float pr = 0.0597 * (1.0 + m * m); float g = 0.76; float pm = 0.1194 * (1.0 - g * g) * (1.0 + m * m) / ((2.0 + g * g) * pow(1.0 + g * g - 2.0 * g * m, 1.5));
    vec3 seen = vec3(0.0); vec3 c = vec3(0.0); float was = 0.0;
    for (int i = 0; i < 32; i++) {
        float t = (float(i) + 1.0) / 32.0; t = t * t * l; float dt = t - was; vec3 p = p0 + d * (was + 0.5 * dt); was = t; vec3 h = thick(length(p) - R); seen += h * dt; vec3 lit = lost(to_sun(p)); vec3 left = lost(seen);
        c += dt * left * (lit * (BR * h.x * pr + BM * h.y * pm) + (BR * h.x + BM * h.y) * 0.035 * exp(-6.0 * max(0.12 - u_sun.y, 0.0)) * vec3(0.9, 1.0, 1.1) * sat(u_sun.y * 4.0 + 0.6));
    }
    c = c * 22.0; if (v < 0.0) { c = mix(c, c * 0.35, sat(-v * 3.0)); }
    o = vec4(c + vec3(0.0008, 0.0012, 0.0026), 1.0);
}
</script>

<script type="x-shader" id="cloud_make_f">
in vec2 uv; out vec4 o; uniform vec3 u_drift; uniform float u_cover;
const float LOW = 1500.0; const float TOP = 2700.0; const float R = 6360000.0;
float dens(vec3 p, bool fine) {
    float h = (p.y - LOW) / (TOP - LOW); if (h < 0.0 || h > 1.0) { return 0.0; }
    vec3 q = p + u_drift; float n = textureLod(t_noise, vec3(q.x / 7000.0, 0.31 + h * 0.10, q.z / 7000.0), 0.0).r * 1.25;
    float d = n - (0.98 - u_cover) - 0.30 * max(h - 0.10, 0.0) - 0.60 * max(0.0, 0.08 - h); if (d <= 0.0) { return 0.0; }
    if (fine) { vec3 w = textureLod(t_noise, q / 1150.0, 0.0).rgb; d -= 0.16 * (w.g * 0.75 + 0.25 * textureLod(t_noise, q / 260.0, 0.0).g); }
    return sat(d * 5.0) * 0.035;
}
float shell(float y, float h) { return -R * y + sqrt(R * R * y * y + 2.0 * R * h + h * h); }
void main() {
    float a = (uv.x - 0.5) * 2.0 * PI; float e = uv.y * uv.y * 0.5 * PI; vec3 d = vec3(cos(e) * cos(a), sin(e), cos(e) * sin(a));
    float t0 = shell(d.y, LOW); float t1 = min(shell(d.y, TOP), t0 + 14000.0); float st = (t1 - t0) / 44.0; float t = t0 + st * grain(gl_FragCoord.xy); float left = 1.0; vec3 c = vec3(0.0);
    float m = dot(d, sun.xyz); float ph = mix(0.08, 0.55 * (1.0 - 0.6) / pow(1.36 - 1.2 * m, 1.5) * 0.4 + 0.05, 0.75); vec3 amb = sky_at(vec3(0.0, 1.0, 0.0), 5.0) * 0.9 + sky_at(normalize(vec3(d.x, 0.2, d.z)), 5.0) * 0.35;
    for (int i = 0; i < 44; i++) {
        vec3 p = d * t; p.y = LOW + (length(vec3(d.x * t, d.y * t + R, d.z * t)) - R - LOW); float k = dens(p, true);
        if (k > 0.0) {
            float s = 0.0; for (int j = 1; j <= 4; j++) { float w = float(j * j) * 26.0; s += dens(p + sun.xyz * w, false) * 26.0 * float(2 * j - 1); }
            float lit = exp(-s) * 0.75 + 0.25 * exp(-s * 0.22); float powder = 1.0 - 0.6 * exp(-k * 160.0); float h = (p.y - LOW) / (TOP - LOW); vec3 s0 = sunlight.rgb * lit * ph * powder * 2.4 + amb * (0.35 + 0.65 * h);
            float x = exp(-k * st); c += left * s0 * (1.0 - x); left *= x; if (left < 0.01) { break; }
        }
        t += st;
    }
    float far = exp(-t0 / 26000.0); vec3 haze = sky_at(normalize(vec3(d.x, max(d.y, 0.03), d.z)), 1.0); c = mix(haze * (1.0 - left), c, far); o = vec4(c, left);
}
</script>

<script type="x-shader" id="sky_f">
in vec2 uv; out vec4 o;
void main() {
    vec4 q = clip_to_dir * vec4(uv * 2.0 - 1.0, 1.0, 1.0); vec3 d = normalize(q.xyz); if (under.x > 0.0) { o = vec4(air_light(d), 1.0); return; } vec3 c = sky_at(d, 0.0);
    float m = dot(d, sun.xyz); vec4 w = clouds_at(d, 0.0); float disc = smoothstep(0.99995, 0.99998, m);
    c += sunlight.rgb * disc * 90.0 * smoothstep(-0.01, 0.0, d.y);
    // stars, once it is dark
    float night = sat(0.02 - sun.y * 6.0); if (night > 0.0 && d.y > 0.0) { vec2 g = sky_uv(d) * vec2(900.0, 500.0); float s = hash(floor(g)); vec2 f = fract(g) - 0.5; c += vec3(0.9, 0.95, 1.1) * night * step(0.9965, s) * exp(-dot(f, f) * 40.0) * 0.12; }
    c = c * w.a + w.rgb; vec3 far = in_air(c, eye.xyz + d * 1.0); o = vec4(mix(c, sky_at(normalize(vec3(d.x, 0.02, d.z)), 1.0), smoothstep(0.02, -0.06, d.y)), 1.0);
}
</script>

<script type="x-shader" id="normal_make_f">
in vec2 uv; out vec4 o; uniform sampler2D u_wood;
float at(ivec2 p) { return texelFetch(t_height, clamp(p, ivec2(0), ivec2(land.y) - 1), 0).r; }
void main() {
    ivec2 p = ivec2(gl_FragCoord.xy); float c = land.x / (land.y - 1.0); float l = at(p - ivec2(1, 0)); float r = at(p + ivec2(1, 0)); float u = at(p - ivec2(0, 1)); float d = at(p + ivec2(0, 1));
    vec3 n = normalize(vec3(l - r, 2.0 * c, u - d)); float s = 0.0; for (int i = 0; i < 8; i++) { float a = float(i) * 0.785398; vec2 q = vec2(cos(a), sin(a)); s += max(0.0, atan(at(p + ivec2(q * 6.0)) - at(p), 6.0 * c)) + max(0.0, atan(at(p + ivec2(q * 20.0)) - at(p), 20.0 * c)); }
    o = vec4(n.xz * 0.5 + 0.5, 1.0 - sat(s / 16.0 / 0.9), texture(u_wood, uv).r);
}
</script>

<script type="x-shader" id="shade_make_f">
in vec2 uv; out vec4 o; uniform vec3 u_sun;
void main() {
    vec2 p = (uv - 0.5) * land.x; float y = grid(t_height, p) + 0.5; float open = 1.0; float cell = land.x / land.y; float t = cell * (1.0 + hash(gl_FragCoord.xy)); vec2 h = u_sun.xz;
    if (u_sun.y <= -0.02) { o = vec4(0.0); return; }
    for (int i = 0; i < 90; i++) { vec3 q = vec3(p.x + h.x * t, y + u_sun.y * t, p.y + h.y * t); if (abs(q.x) > land.x * 0.5 || abs(q.z) > land.x * 0.5 || q.y > 1400.0) { break; } float over = q.y - grid(t_height, q.xz); open = min(open, 0.5 + over / (t * 0.022)); if (open <= 0.0) { break; } t += max(cell * 0.8, t * 0.055); }
    // …and what the wood lets through on the way: leaves lie between a third and all of its height, some 16 m
    float leaves = 0.0; for (int i = 0; i < 10; i++) { float up = 5.0 + 1.15 * (float(i) + 0.5); vec2 q = p + h / max(u_sun.y, 0.06) * up; leaves += -log(max(1.0 - textureLod(t_normal, to_uv(q), 0.0).a, 0.004)) * 0.1; }
    o = vec4(smoothstep(0.0, 1.0, open), exp(-0.36 * leaves / max(u_sun.y, 0.16)), 0.0, 1.0);
}
</script>

<script type="x-shader" id="lit">
// shadow maps near the eye, and how light falls on what grows and lies
uniform sampler2DShadow t_shadow_near, t_shadow_wide;
// (beyond: the light where the maps do not reach)
float four(highp sampler2DShadow m, vec3 a) { float k = 1.0 / float(textureSize(m, 0).x); return 0.25 * (texture(m, a + vec3(k, 0.4 * k, 0.0)) + texture(m, a + vec3(-0.4 * k, k, 0.0)) + texture(m, a + vec3(-k, -0.4 * k, 0.0)) + texture(m, a + vec3(0.4 * k, -k, 0.0))); }
float map_shade(vec3 p, vec3 n, float beyond) {
    if (sunlight.w <= 0.0) { return beyond; }
    // (each map goes over into the next towards its edge)
    vec3 a = (shadow_near * vec4(p + n * 0.05, 1.0)).xyz * 0.5 + 0.5; vec2 e = abs(a.xy - 0.5); float near = 1.0 - smoothstep(0.40, 0.49, max(e.x, e.y)); float s = near > 0.0 ? four(t_shadow_near, a) : 0.0;
    if (near < 1.0) { a = (shadow_wide * vec4(p + n * 0.3, 1.0)).xyz * 0.5 + 0.5; e = abs(a.xy - 0.5); float m = max(e.x, e.y); float w = m < 0.5 ? mix(four(t_shadow_wide, a), beyond, smoothstep(0.36, 0.5, m)) : beyond; s = mix(w, s, near); }
    return mix(beyond, s, sunlight.w);
}
vec3 leaf_light(vec3 c, vec3 n, float open, float through, float shade, vec3 dir, vec3 over) {
    float l = dot(n, sun.xyz); float front = sat((l + 0.35) / 1.35); float back = through * pow(sat(dot(dir, sun.xyz) * 0.5 + 0.5), 4.0) * 0.62 + through * 0.15;
    return c / PI * (sunlight.rgb * shade * (front * mix(0.55, 1.0, open) + back * open * vec3(1.15, 1.25, 0.55)) + over * mix(0.25, 1.0, open) * 1.15);
}
</script>

<script type="x-shader" id="needles">
// how much of a twig's blade is needles: they leave its middle at a slant and end in points.
// along in metres, across -1 … 1; far away only their share of it is left
float needles(float along, float across, bool brush) {
    // (a pine's long needles go together in twos, fours, … as they get smaller than a pixel: a brush stays one)
    float y = abs(across); float s = along - y * (brush ? 0.085 : 0.024) + (across < 0.0 ? 0.0023 : 0.0); float apart = brush ? 0.0062 : 0.0052; if (brush) { apart *= exp2(clamp(ceil(log2(max(fwidth(s) / (0.34 * apart), 1.0))), 0.0, 4.0)); } float u = s / apart; float w = fwidth(s) / apart; float id = fract(sin(floor(u) * 12.9898 + (across < 0.0 ? 4.1 : 0.0)) * 43758.5453); float t = abs(fract(u) - 0.35 - 0.3 * id) * 2.0; float thick = (brush ? 0.60 : 0.52) * (1.0 - y * (brush ? 0.3 : 0.6)) * step(y, 0.62 + 0.38 * id); float line = sat((thick - t) / max(2.0 * w, 0.02) + 0.5); float stem = 1.0 - smoothstep(0.05, 0.10 + fwidth(y), y);
    return max(stem, mix(line, brush ? 0.74 - 0.28 * y : 0.62 - 0.30 * y, smoothstep(0.30, 0.80, w)));
}
// …and of leaves: they stand by turns on both sides of the twig; along is counted in leaves
float leaves(float along, float across) {
    float y = abs(across); float side = across < 0.0 ? 0.5 : 0.0; float u = along * 1.15 - y * 0.75 + side; float id = fract(sin(floor(u) * 7.13 + side * 9.7) * 43758.5453);
    vec2 p = vec2((fract(u) - 0.5) * 1.25, (y - 0.50 - 0.10 * id) * 1.15); float d = length(p * vec2(1.75, 1.75)); float w = max(fwidth(along) * 1.8, fwidth(y) * 1.6); float leaf = sat((0.86 - d) / max(w, 0.05) + 0.5);
    return max(1.0 - smoothstep(0.02, 0.05 + fwidth(y), y), mix(leaf, 0.66, smoothstep(0.7, 1.8, w)));
}
// a tree's spray is a picture: how much of it is there, how light, and how much of that is wood; u_spray: which, -1 none
uniform highp sampler2DArray t_spray; uniform float u_spray; uniform float u_full;
// (blue below 0: this corner's blade is not cut by the picture)
vec3 spray(vec3 twig) { if (u_spray < 0.0) { return vec3(1.0, 1.0, -1.0); } vec3 s = texture(t_spray, vec3((twig.z * 255.0 - 128.0) / 126.0, twig.y * 0.5 + 0.5, u_spray)).rgb;
    // (leaves smaller than a pixel hide more than their mean says: they lie before each other)
    vec2 w = fwidth(vec2(twig.z * 2.0238, twig.y * 0.5)) * vec2(textureSize(t_spray, 0).xy); return twig.z * 255.0 < 127.0 ? vec3(1.0, 1.0, -1.0) : vec3(min(1.0, s.r * (1.0 + u_full * max(0.0, log2(max(w.x, w.y))))), s.gb / max(s.r, 0.004)); }
vec3 dyed(vec3 c, vec3 s) { return s.b < 0.0 ? c : mix(c * s.g * 1.5, vec3(0.055, 0.034, 0.024), s.b); }
// what a corner says of its blade: wood 0, a whole leaf 1, needles or leaves between
float cover(vec3 twig) { if (twig.z <= 0.0 || twig.z > 0.999) { return 1.0; } float k = twig.z * 255.0; return k < 127.0 ? needles(k * 0.02, twig.y, k > 63.5) : leaves((k - 128.0) / 8.0, twig.y); }
</script>

<script type="x-shader" id="patch_v">
layout(location = 0) in vec2 a_at; layout(location = 1) in vec4 a_patch; // corner, side, how far it is seen
uniform sampler2D u_top; out vec3 v_at;
void main() {
    vec2 g = a_at; vec2 xz = a_patch.xy + g * a_patch.z; float y = grid(u_top, xz); float d = distance(vec3(xz.x, y, xz.y), eye.xyz);
    float m = sat((d / a_patch.w - 0.70) / 0.25); vec2 odd = fract(g * 16.0) / 16.0; xz -= odd * a_patch.z * m; y = grid(u_top, xz); v_at = vec3(xz.x, y, xz.y); gl_Position = view_to_clip * vec4(v_at, 1.0);
}
</script>

<script type="x-shader" id="ground_f">
// the wood's light on the ground: patches of sun as large as the gaps between crowns, finer ones fade with the distance
float dappled(vec2 xz, float d) {
    float t = wood_shade(xz, 0.0); if (t > 0.97) { return t; }
    float a = texture(t_detail, xz / 83.0).b * 0.6 + texture(t_detail, xz.yx / 29.0).b * 0.4; return mix(smoothstep(1.02 - t, 1.10 - t + 0.10, a + 0.26), t, sat(d / 2200.0) * 0.8);
}
in vec3 v_at; out vec4 o; uniform sampler2DArray t_skin; uniform sampler2D t_site; uniform vec4 u_layer[4]; uniform vec3 u_wood; uniform float u_leaves;
// Bare rock. It is split along two ways that cross, in long straight joints, some open and some hardly to be seen, and
// what lies between two of them is a little lighter or darker than the next and turned a little its own way. Rock looks
// alike from near and far, so the blocks are as large as one sees them best, and a size gives way to the next as one
// comes nearer. xy: how a block leans, z: how light it is, w: how far its joint is open.
vec4 blocks(vec2 q, float size) {
    vec2 p = q / size + (texture(t_detail, q / size / 9.0).xy - 0.5) * 0.35; float row = floor(p.y); vec2 h = strewn(vec2(row, 3.0), 0.0); float x = p.x * (0.28 + 0.45 * h.x) + 9.0 * h.y; float col = floor(x); vec2 k = strewn(vec2(col, row), 0.0); vec2 k2 = strewn(vec2(row, col + 31.0), 0.0);
    vec2 f = vec2(x - col, p.y - row); float across = min(f.x, 1.0 - f.x) / (0.28 + 0.45 * h.x); float along = min(f.y, 1.0 - f.y); float joint = min(mix(1.0, smoothstep(0.0, 0.035, across), 0.35 + 0.65 * step(0.45, k.y)), mix(1.0, smoothstep(0.0, 0.030, along), 0.25 + 0.75 * h.y)); return vec4(k - 0.5, k2.x - 0.5, joint);
}
vec3 rock(vec3 p, vec3 n, float d, out vec3 turned) {
    float g1 = grain(gl_FragCoord.xy + 17.0); float g2 = grain(gl_FragCoord.yx + 5.0); float face = smoothstep(0.88, 0.62, n.y); bool side = n.y < 0.75 + 0.05 * (g1 - 0.5); bool along_x = side && abs(n.x) > abs(n.z) * (1.0 + 0.10 * (g2 - 0.5)); vec2 q = along_x ? p.zy : side ? p.xy : mat2(0.825, 0.565, -0.565, 0.825) * p.xz;
    float o = log2(max(d, 2.5) / 11.0) / 1.585; float f = smoothstep(0.15, 0.85, fract(o)); float s = 2.3 * pow(3.0, floor(o));
#ifdef SMALL
    vec4 b = mix(blocks(q, s), blocks(q + 7.3, s * 3.0), f);
#else
    bool large = f > 0.4 + 0.2 * grain(gl_FragCoord.xy + 41.0); vec4 b = blocks(large ? q + 7.3 : q, large ? s * 3.0 : s);
#endif
    // (ice has ground smooth what lies flat; a face has broken along its joints)
    turned = (along_x ? vec3(0.0, b.y, b.x) : side ? vec3(b.x, b.y, 0.0) : vec3(b.x, 0.0, b.y)) * mix(0.10, 0.60, face); vec3 c = vec3((1.0 + b.z * mix(0.12, 0.42, face)) * mix(0.45, 1.0, b.w));
    // water runs down a face and leaves dark ways; lichens, grey, dark and yellow-green, sit in patches; near by it is grained
    float far = smoothstep(260.0, 60.0, d); float wide = texture(t_detail, q / 173.0).b; float mid = texture(t_detail, q.yx / 37.0).b; c *= 0.78 + 0.22 * wide + 0.24 * mid;
    if (side) { float run = texture(t_detail, vec2(q.x / 67.0 + 0.13 * mid, q.y / 900.0)).b * 0.62 + texture(t_detail, vec2(q.x / 17.0 + 0.2 * wide, q.y / 400.0)).b * 0.38; c *= 1.0 - 0.48 * smoothstep(0.48, 0.66, run); }
    float patchy = texture(t_detail, q / 4.7).b * 0.5 + texture(t_detail, q.yx / 13.1 + 0.3).b * 0.5; c = mix(c, vec3(0.94, 1.02, 0.88) * 1.15, far * 0.50 * smoothstep(0.53, 0.60, patchy)); c = mix(c, vec3(0.36, 0.36, 0.35), far * 0.55 * smoothstep(0.43, 0.35, patchy));
    float near = smoothstep(16.0, 3.0, d); if (near > 0.0) { float fleck = texture(t_detail, mat2(0.8, 0.6, -0.6, 0.8) * q / 0.23).b * 0.55 + texture(t_detail, mat2(0.28, 0.96, -0.96, 0.28) * q / 0.71).b * 0.45; c *= mix(1.0, 0.45 + 1.10 * fleck, near); float crust = texture(t_detail, q / 1.7 + 0.4).b; c = mix(c, vec3(0.92, 1.00, 0.44), near * 0.55 * smoothstep(0.60, 0.65, crust) * step(0.35, fleck)); }
    return c * vec3(1.03, 1.0, 0.95);
}
vec3 skin(float k, vec2 p, float across) { vec2 q = mat2(0.825, 0.565, -0.565, 0.825) * p / across; vec3 a = texture(t_skin, vec3(q, k)).rgb; vec3 b = texture(t_skin, vec3(q.yx * 0.137 + 0.37, k)).rgb; return mix(vec3(0.36), a, k < 0.5 ? 0.42 : 0.85) * (0.45 + 1.1 * b); }
void main() {
    vec2 u = to_uv(v_at.xz); vec4 nm = texture(t_normal, u); vec3 n; n.xz = nm.xy * 2.0 - 1.0; n.y = sqrt(max(0.02, 1.0 - dot(n.xz, n.xz))); vec3 r = v_at - eye.xyz; float d = length(r);
    vec4 k = texture(t_kinds, u); vec4 fine = d < 420.0 ? texture(t_detail, v_at.xz / 7.3) : vec4(0.494, 0.494, 0.459, 1.0); vec4 mid = texture(t_detail, v_at.zx / 61.0); float w = (fine.b - 0.5) * 0.9 + (mid.b - 0.5) * 0.7;
    // the layers meet by what stands higher, not by a wash of both
    k = max(k + vec4(w, -w, w * 0.5, -0.2 * w) * step(0.02, k) * 0.6, 0.0); k = k * k; k /= max(dot(k, vec4(1.0)), 1e-3);
    vec3 c = vec3(0.0); vec2 lean = vec2(0.0); float steep = smoothstep(0.80, 0.60, n.y);
    vec3 turned = vec3(0.0); if (k.x > 0.01) { c += k.x * u_layer[0].rgb * 0.62 * rock(v_at, n, d, turned); }
    // what lies on the soil follows from how it feeds and how wet it is: lichen on barren heaths,
    // feather mosses on the common ones, peat moss in mires, litter and mould in groves
    if (k.y + k.z > 0.01) {
        vec2 s = texture(t_site, v_at.xz / land.x + 0.5).rg; vec3 base = (k.y * u_layer[1].rgb * skin(1.0, v_at.xz, u_layer[1].w) + k.z * u_layer[2].rgb * skin(2.0, v_at.xz, u_layer[2].w)) / (k.y + k.z);
        float p = (d < 220.0 ? texture(t_detail, v_at.xz / 3.1).b : 0.459) * 0.6 + fine.b * 0.4; float q = mid.b; float grainy = d < 45.0 ? 0.55 + 0.9 * texture(t_detail, v_at.xz / 0.43).b : 0.963;
        float bog = smoothstep(0.70, 0.86, s.g) * (1.0 - 0.7 * smoothstep(0.75, 0.95, s.r)); float dry = 1.0 - smoothstep(0.35, 0.60, s.g);
        float lichen = dry * smoothstep(0.30, 0.06, s.r) * smoothstep(0.30, 0.52, p + 0.25 * (q - 0.5) + 0.25 * (0.15 - s.r));
        float moss = smoothstep(0.10, 0.34, s.r) * (1.0 - 0.72 * smoothstep(0.62, 0.84, s.r)) * smoothstep(0.26, 0.50, p + 0.30 * (q - 0.5) + 0.12) * (1.0 - bog);
        vec3 moss_c = mix(vec3(0.062, 0.082, 0.016), vec3(0.105, 0.112, 0.022), smoothstep(0.40, 0.62, fine.b)); // (green peat moss, yellow where it is wettest, brown and red on the tussocks)
        vec3 peat = moss_c; if (bog > 0.005) { float t1 = texture(t_detail, v_at.zx / 11.0).b * 0.55 + texture(t_detail, (v_at.xz + v_at.zx * 0.4) / 47.0).b * 0.45; float t2 = texture(t_detail, v_at.xz / 173.0 + 0.3).b; peat = mix(vec3(0.098, 0.122, 0.030), vec3(0.150, 0.146, 0.042), smoothstep(0.40, 0.62, t2)); peat = mix(peat, vec3(0.128, 0.074, 0.036), smoothstep(0.50, 0.64, t1) * (0.35 + 0.45 * smoothstep(0.58, 0.40, t2)) * exp(-d / 900.0)); }
#ifdef SMALL
        // near by: the shoots of moss, each with light on its tip and shade round its foot
        float close = smoothstep(8.0, 2.2, d); if (close > 0.0) {
            vec2 to; vec2 p2 = v_at.xz * 84.0 + (texture(t_detail, v_at.xz / 0.9).xy - 0.5) * 7.0; vec3 m = strewing(p2, 0.0, to); float star = m.x * (1.0 + 0.45 * cos(6.0 * atan(to.y, to.x) + 6.28 * m.z)); float tip = 1.0 - smoothstep(0.05, 0.85, star);
            float clump = texture(t_detail, v_at.xz / 0.62).b; float deep = (0.52 + 0.85 * tip) * (0.80 + 0.40 * m.z) * (0.62 + 0.76 * clump); float soft = min(moss + bog * 0.8 + 0.3, 1.0) * close; grainy = mix(grainy, deep * 1.05, soft); lean = -to * 0.5 * soft * (1.0 - smoothstep(0.2, 0.6, trodden(v_at.xz))); base *= mix(1.0, deep * 1.05, close * 0.7); }
#endif
        vec3 pale = vec3(0.128, 0.136, 0.102);
#ifdef SMALL
        // (reindeer lichen lies in cushions of a hand's breadth, pale on their tops, full of fine holes)
        if (close > 0.0 && lichen > 0.02) { vec2 to2; vec3 c2 = strewing(v_at.xz * 12.0 + (texture(t_detail, v_at.xz / 1.9).xy - 0.494) * 7.0 + (texture(t_detail, v_at.xz / 0.41).xy - 0.494) * 1.6, 0.0, to2); float dome = (1.0 - smoothstep(0.05, 0.45 + 0.55 * c2.z, c2.x)) * (0.45 + 0.55 * fract(c2.z * 7.7)); float holes = texture(t_detail, v_at.xz / 0.062).b; pale *= mix(1.0, (0.42 + 1.05 * dome) * (0.80 + 0.40 * c2.z) * (0.50 + 1.05 * holes), close); lean = mix(lean, -to2 * 0.8 * close, lichen); grainy = mix(grainy, 1.0, lichen * close); }
#endif
        base = mix(base, base * vec3(0.72, 0.62, 0.50), smoothstep(0.78, 0.95, s.r)); base = mix(base, moss_c * grainy, moss * 0.88); base = mix(base, pale * grainy, lichen * 0.86); base = mix(base, peat * grainy, bog * 0.9);
        c += (k.y + k.z) * base;
    }
    c += k.w * u_layer[3].rgb;
    // a path: bare earth, its edges ragged
    float way = trodden(v_at.xz); if (way > 0.0) { float ragged = d < 60.0 ? texture(t_detail, v_at.zx / 0.9).b - 0.459 : 0.0; way = smoothstep(0.34, 0.56, way + 0.34 * (fine.b - 0.459) + 0.42 * ragged); }
    if (way > 0.0) {
        float worn = texture(t_detail, v_at.xz / 1.3).b; vec3 earth = mix(vec3(0.088, 0.062, 0.040), vec3(0.046, 0.033, 0.022), worn);
#ifdef SMALL
        // near by: needles and bits of bark, roots that feet have laid bare, and stones, one here and one there
        float by = smoothstep(14.0, 4.0, d); if (by > 0.0) {
            vec2 q1 = mat2(0.6, 0.8, -0.8, 0.6) * v_at.xz; vec2 q2 = mat2(0.9, -0.44, 0.44, 0.9) * v_at.xz; float litter = max(texture(t_detail, q1 / vec2(0.62, 0.055)).b, texture(t_detail, q2 / vec2(0.055, 0.70)).b); earth *= mix(1.0, 0.62 + 0.9 * texture(t_detail, v_at.xz / 0.29).b, by); earth = mix(earth, vec3(0.135, 0.078, 0.036) * (0.7 + 0.6 * worn), by * 0.75 * smoothstep(0.60, 0.72, litter));
            float ridge = texture(t_detail, v_at.xz / 3.7 + 0.17).b + 0.06 * (texture(t_detail, v_at.xz / 0.5).b - 0.459); float root = (1.0 - smoothstep(0.006, 0.030, abs(ridge - 0.43))) * smoothstep(0.35, 0.62, nm.a); earth = mix(earth, vec3(0.105, 0.080, 0.058) * (0.6 + 0.8 * texture(t_detail, v_at.xz / 0.16).b), root * by); lean += (texture(t_detail, v_at.xz / 3.7 + 0.17).xy - 0.494) * 2.5 * root * by;
            vec2 to; vec3 s = strewing(v_at.xz * 15.0 + (texture(t_detail, v_at.xz / 0.37).xy - 0.494) * 0.55, 0.0, to); float r1 = 0.14 + 0.24 * fract(s.z * 9.7); float stone = step(0.70, s.z) * (1.0 - smoothstep(r1 * 0.82, r1, s.x)); earth *= 1.0 - 0.45 * by * step(0.70, s.z) * (1.0 - smoothstep(r1, r1 * 1.5, s.x)) * (1.0 - stone); earth = mix(earth, vec3(0.150, 0.140, 0.126) * (0.55 + 0.7 * fract(s.z * 31.0)) * (0.7 + 0.6 * texture(t_detail, v_at.xz / 0.11).b), stone * by); lean -= to / r1 * 0.75 * stone * by;
        }
#endif
        c = mix(c, earth, way * 0.92);
    }
    // the road: gravel, its two tracks worn smooth and pale, some green between them and along its edges
    float off_road = to_road(v_at.xz); if (off_road < 3.6) {
        float rough = d < 90.0 ? texture(t_detail, v_at.xz / 1.7).b - 0.459 : 0.0; float fine1 = 0.5 * texture(t_detail, v_at.xz / 0.37).b + 0.5 * texture(t_detail, mat2(0.8, 0.6, -0.6, 0.8) * v_at.xz / 0.83).b; float on_it = smoothstep(2.75, 1.95, off_road + 1.3 * rough); float worn = smoothstep(0.55, 0.20, abs(off_road - 0.95)); vec3 gravel = mix(vec3(0.112, 0.088, 0.062), vec3(0.176, 0.147, 0.111), 0.25 + 0.55 * worn + 0.5 * rough) * mix(1.0, 0.55 + 0.98 * fine1, smoothstep(26.0, 5.0, d));
#ifdef SMALL
        float by = smoothstep(16.0, 4.0, d); if (by > 0.0) { vec2 to; vec3 s = strewing(v_at.xz * 21.0, 0.0, to); float r1 = 0.18 + 0.26 * fract(s.z * 9.7); float stone = step(0.42 + 0.3 * worn, s.z) * (1.0 - smoothstep(r1 * 0.8, r1, s.x)); gravel = mix(gravel, vec3(0.185, 0.166, 0.140) * (0.45 + 0.9 * fract(s.z * 31.0)), stone * by); gravel *= 1.0 - 0.35 * by * (1.0 - stone) * (1.0 - smoothstep(r1, r1 * 1.6, s.x)); lean -= to / r1 * 0.6 * stone * by; }
#endif
        float green = (1.0 - smoothstep(0.16, 0.42, off_road + 0.9 * rough)) * 0.72; c = mix(c, mix(gravel, c * 0.85, green), on_it * 0.96);
    }
    float bump = (1.0 - k.w * 0.8) * mix(0.55, 0.16, smoothstep(20.0, 400.0, d)); vec2 g = (fine.xy - 0.5) * bump * exp(-d / 160.0) + (mid.xy - 0.5) * bump * 1.3 * exp(-d / 2500.0) + (d < 90.0 ? (texture(t_detail, v_at.xz / 1.1).xy - 0.5) * 0.7 * bump * exp(-d / 18.0) : vec2(0.0)) + lean; n = normalize(n + vec3(g.x, 0.0, g.y) * (1.0 - 0.6 * k.x) + turned * k.x);
    // wet at the water's edge
    float over = v_at.y - grid(t_water, v_at.xz); c *= mix(0.45, 1.0, smoothstep(0.0, 0.5, over));
    float wood = nm.a; float near_wood = wood * smoothstep(900.0, 60.0, d); float far_wood = wood * smoothstep(500.0, 2600.0, d); c = mix(c, u_wood, far_wood * 0.85);
    float shade = hill_shade(v_at.xz) * cloud_shade(v_at) * map_shade(v_at, n, dappled(v_at.xz, d));
    float open = mix(1.0, nm.b, 0.9) * mix(1.0, 0.55, wood); float l = sat(dot(n, sun.xyz));
    vec3 lit = c / PI * (sunlight.rgb * shade * l + dome(n) * open * under_leaves(near_wood));
    if (k.w > 0.01) { vec3 h = normalize(sun.xyz - r / d); lit += k.w * sunlight.rgb * shade * l * 0.02 * pow(sat(dot(n, h)), 40.0); }
    o = vec4(in_air(lit, v_at), 1.0);
}
</script>

<script type="x-shader" id="beyond_v">
layout(location = 0) in vec3 a_at; layout(location = 1) in vec4 a_nrm; layout(location = 2) in vec4 a_col; out vec3 v_at; out vec3 v_n; out vec3 v_c;
void main() { v_at = a_at; v_n = a_nrm.xyz; v_c = a_col.rgb * a_col.rgb; gl_Position = view_to_clip * vec4(a_at, 1.0); }
</script>
<script type="x-shader" id="beyond_f">
in vec3 v_at; in vec3 v_n; in vec3 v_c; out vec4 o;
void main() { vec3 n = normalize(v_n); vec4 mid = texture(t_detail, v_at.xz / 900.0); vec4 big = texture(t_detail, v_at.zx / 5200.0); n = normalize(n + vec3(mid.x - 0.5, 0.0, mid.y - 0.5) * 0.7 + vec3(big.x - 0.5, 0.0, big.y - 0.5) * 0.5); float l = sat(dot(n, sun.xyz)); o = vec4(in_air(v_c * (0.75 + 0.5 * mid.b) / PI * (sunlight.rgb * l * cloud_shade(v_at) + dome(n)), v_at), 1.0); }
</script>

<script type="x-shader" id="water_f">
in vec3 v_at; out vec4 o; uniform vec3 u_wood; uniform sampler2D t_seen; uniform highp sampler2D t_deep; uniform vec2 u_lens; uniform float u_highest, u_mirrors;
// What of the picture itself mirrors: the way goes on from the water until something that is seen stands in it. How
// much the answer is worth, too; on ends where the way leaves the picture or goes behind what is seen, for the land to
// answer from there, or at -1 where nothing is left to ask. (A little beside the picture its edge still serves.)
float ahead_of(vec3 q, out vec2 at) { vec4 c = view_to_clip * vec4(q, 1.0); at = c.xy / c.w * 0.5 + 0.5; if (c.w <= 0.0 || abs(at.x - 0.5) > 0.62 || at.y <= 0.0 || at.y >= 1.0) { return -1e9; } return c.w - u_lens.y / (textureLod(t_deep, vec2(clamp(at.x, 0.002, 0.998), at.y), 0.0).r * 2.0 - 1.0 + u_lens.x); }
vec4 seen_in(vec3 from, vec3 way, float d, float jitter, out float on) {
    float s = (0.5 + d * 0.008) * (0.75 + 0.5 * jitter); float was = 0.0; vec2 at; on = -1.0; float hid = -1.0;
    for (int i = 0; i < 24; i++) { float over = ahead_of(from + way * s, at); if (over < -1e8) { on = s; break; }
        if (over > 0.0 && over < 1.5 + 1.1 * (s - was)) {
            float a = was; float b = s; for (int k = 0; k < 4; k++) { float c = 0.5 * (a + b); if (ahead_of(from + way * c, at) > 0.0) { b = c; } else { a = c; } } ahead_of(from + way * b, at); on = s;
            return vec4(min(textureLod(t_seen, vec2(clamp(at.x, 0.002, 0.998), at.y), 0.0).rgb, vec3(60.0)), smoothstep(0.62, 0.52, abs(at.x - 0.5)) * smoothstep(1.0, 0.93, at.y));
        } if (over > 0.0 && hid < 0.0) { hid = s; } was = s; s *= 1.42; if (from.y + way.y * s > u_highest) { break; } }
    if (hid > 0.0) { on = hid; } return vec4(0.0);
}
void main() {
    float deep = v_at.y - grid(t_height, v_at.xz); if (deep < 0.0) { discard; }
    vec3 r = v_at - eye.xyz; float d = length(r); vec3 dir = r / d; float t = eye.w; float c = 4.0;
    vec2 fall = vec2(grid(t_water, v_at.xz - vec2(c, 0.0)) - grid(t_water, v_at.xz + vec2(c, 0.0)), grid(t_water, v_at.xz - vec2(0.0, c)) - grid(t_water, v_at.xz + vec2(0.0, c))) / (2.0 * c); float fast = clamp(length(fall) - 0.03, 0.0, 1.0); fall *= fast / (fast + 0.03); if (deep < 0.25) { fast *= deep * 4.0; }
    vec2 run = fall * t * 9.0; float calm = smoothstep(0.0, 1.6, deep); vec2 g = (texture(t_detail, v_at.xz / 9.0 + vec2(t * 0.021, t * 0.013) - run * 0.11).xy - 0.5) * exp(-d / 260.0) + (texture(t_detail, v_at.zx / 31.0 - vec2(t * 0.012, -t * 0.009)).xy - 0.5) * exp(-d / 1100.0) + (texture(t_detail, v_at.xz / 2.3 + vec2(-t * 0.05, t * 0.04) - run * 0.43).xy - 0.5) * 0.6 * exp(-d / 45.0);
    float gust = texture(t_detail, v_at.xz / 830.0 + t * 0.0021).b; g *= (0.045 + 0.16 * smoothstep(0.42, 0.68, gust)) * mix(0.35, 1.0, calm) + fast * 0.9; vec3 n = normalize(vec3(g.x, 1.0, g.y));
    if (under.x > 0.0) {
        // from beneath: the sky in a round window, and around that the water's own light
        vec3 w = refract(dir, -n, 1.333); vec3 own = air_light(vec3(0.0, -0.2, 0.0)) * 1.6; vec3 c0 = own;
        if (dot(w, w) > 0.0) { w = normalize(vec3(w.x, max(w.y, 0.01), w.z)); vec4 cl = clouds_at(w, 1.0); c0 = mix(own, sky_at(w, 1.0) * cl.a + cl.rgb + sunlight.rgb * 4.0 * pow(sat(dot(w, sun.xyz)), 700.0), 0.95 * smoothstep(0.0, 0.25, w.y)); }
        o = vec4(c0 * exp(-MURK * d) + air_light(dir) * (1.0 - exp(-MURK * d)), 1.0); return;
    }
    float f = 0.02 + 0.98 * pow(1.0 - sat(dot(-dir, n)), 5.0); vec3 m = reflect(dir, n); m.y = abs(m.y) + 0.004;
    // the land that mirrors in it
    float s = (4.0 + d * 0.02) * (0.75 + 0.5 * grain(gl_FragCoord.xy)); vec3 mirror = sky_at(normalize(m), 0.5); vec4 cl = clouds_at(normalize(m), 1.0); mirror = mirror * cl.a + cl.rgb; float hit = 0.0; vec3 q = v_at;
    float on = 1.0; vec4 seen = vec4(0.0); if (u_mirrors > 0.5) { seen = seen_in(v_at, normalize(m), d, grain(gl_FragCoord.xy), on); } if (seen.a < 1.0 && on > 0.0) for (int i = 0; i < 26; i++) { q = v_at + m * s; if (q.y > u_highest) { break; } if (abs(q.x) > land.x * 0.499 || abs(q.z) > land.x * 0.499) { break; } float h = texelFetch(t_height, ivec2((q.xz / land.x + 0.5) * (land.y - 1.0) + 0.5), 0).r; if (q.y < h + 11.0 && (q.y < h || q.y < h + 11.0 * textureLod(t_normal, to_uv(q.xz), 1.0).a)) { hit = 1.0; break; } s *= 1.24; }
    if (hit > 0.0) { vec4 nm = textureLod(t_normal, to_uv(q.xz), 2.0); vec3 n2; n2.xz = nm.xy * 2.0 - 1.0; n2.y = sqrt(max(0.02, 1.0 - dot(n2.xz, n2.xz))); vec4 k = textureLod(t_kinds, to_uv(q.xz), 3.0); vec3 a = mix(k.x * vec3(0.12) + (k.y + k.z) * vec3(0.06, 0.06, 0.035) + k.w * vec3(0.7), u_wood, nm.a * 0.9); vec3 lit = a / PI * mix(1.0, 0.6, nm.a) * (sunlight.rgb * hill_shade(q.xz) * cloud_shade(q) * sat(dot(n2, sun.xyz) * 0.7 + 0.2) + dome(n2) * 0.7); vec3 thru = air_through(s, v_at.y, q.y); mirror = mix(mirror, lit * thru + air_light(m) * (1.0 - thru), hit); }
    mirror = mix(mirror, seen.rgb, seen.a);
    float shade = hill_shade(v_at.xz) * cloud_shade(v_at) * map_shade(v_at, vec3(0.0, 1.0, 0.0), wood_shade(v_at.xz, 0.0)); vec3 h = normalize(sun.xyz - dir); float nh = sat(dot(n, h)); float sharp = mix(900.0, 160.0, sat(d / 2500.0)); vec3 glint = sunlight.rgb * shade * f * (sharp + 8.0) / 25.0 * pow(nh, sharp) * 0.6;
    float path = deep / max(0.25, -dir.y * 0.75 + 0.35); vec3 thru = exp(-path * vec3(0.62, 0.55, 0.85)); float left = lum(thru); vec3 body = vec3(0.0085, 0.0110, 0.0070) * (sunlight.rgb * shade * max(sun.y, 0.0) + dome(vec3(0.0, 1.0, 0.0))) * 0.9;
    float foam = smoothstep(0.05, 0.30, fast) * smoothstep(0.44, 0.62, texture(t_detail, v_at.xz / 2.9 - run * 0.34).b * 0.6 + texture(t_detail, v_at.zx / 0.9 - run.yx * 1.1).b * 0.4 + fast * 0.12);
    vec3 col = f * mirror + glint + (1.0 - f) * (1.0 - left) * body; float a = 1.0 - (1.0 - f) * left; vec3 white = vec3(0.75) / PI * (sunlight.rgb * shade * sat(sun.y) + dome(vec3(0.0, 1.0, 0.0))); col = mix(col, white, foam * 0.85); a = mix(a, 1.0, foam * 0.85);
    float edge = smoothstep(0.0, 0.07, deep); col *= edge; a *= edge; vec3 tr = air_through(d, eye.y, v_at.y); o = vec4(col * tr + air_light(dir) * (1.0 - tr) * a, a);
}
</script>

<script type="x-shader" id="mesh_v">
layout(location = 0) in vec4 a_at; layout(location = 1) in vec4 a_nrm; layout(location = 2) in vec4 a_col;
out vec3 v_twig; layout(location = 3) in vec4 a_inst; layout(location = 4) in vec4 a_more; // place, size; turn, lightness, how much of it is there, lean
uniform mat4 u_clip; uniform float u_size; uniform float u_wind; out vec3 v_at; out vec3 v_n; out vec4 v_c; out vec2 v_open; out vec4 v_sky; out vec3 v_thru; out vec3 v_air; out vec3 v_own;
void main() {
    vec3 p = a_at.xyz * u_size; v_own = p; vec3 pn = a_nrm.xyz; float s = sin(a_more.x); float c = cos(a_more.x); mat3 m = mat3(c, 0.0, s, 0.0, 1.0, 0.0, -s, 0.0, c); bool lies = a_more.w > 0.525;
    // (what leans or lies: its top goes over to where it is turned to, and a tree lies on any of its sides;
    // trees lean by 0.55 or more, and old trunks, which are made lying, follow slopes of up to 0.503)
    if (a_more.w != 0.0) { if (lies) { float r = fract(a_inst.x * 0.37 + a_inst.z * 0.19) * 6.2831853; mat3 own = mat3(cos(r), 0.0, sin(r), 0.0, 1.0, 0.0, -sin(r), 0.0, cos(r)); p = own * p; pn = own * pn; } float sl = sin(a_more.w); float cl = cos(a_more.w); p = vec3(p.x * cl + p.y * sl, p.y * cl - p.x * sl, p.z); pn = vec3(pn.x * cl + pn.y * sl, pn.y * cl - pn.x * sl, pn.z); }
    p = m * p * a_inst.w; v_n = m * pn; vec3 tint = vec3(1.0);
    if (u_wind > 0.9 && !lies) { vec4 w = own_ways(a_more.x); p.xz = p.xz * mix(1.0, w.x, smoothstep(0.0, 1.0, abs(p.y))) + w.yz * p.y; if (a_col.a > 0.0) { tint = own_tint(w.w); } }
    if (u_wind > 0.0) { float y = p.y; float t = eye.w; float g = 0.5 + 0.5 * sin(t * 0.6 + dot(a_inst.xz, vec2(0.021, 0.017))); p.xz += vec2(0.8, 0.45) * y * y * 0.0011 * u_wind * (g + 0.35 * sin(t * 2.1 + a_more.x * 9.0)); p += step(0.001, a_col.a) * 0.018 * u_wind * vec3(sin(t * 4.3 + p.y * 3.0 + p.x * 5.0), 0.6 * sin(t * 3.7 + p.z * 5.0), sin(t * 5.1 + p.y * 4.0)) * (0.4 + g); }
    v_twig = vec3(a_col.a * 1.275, a_nrm.w, a_col.a); v_at = a_inst.xyz + p; v_c = vec4(a_col.rgb * a_col.rgb * a_more.y * tint, step(0.001, a_col.a)); v_open = vec2(a_at.w, a_more.z); gl_Position = u_clip * vec4(v_at, 1.0);
#ifndef SHADOW
    v_sky = vec4(dome(normalize(v_n)) * under_leaves(textureLod(t_normal, to_uv(a_inst.xz), 0.0).a * exp(-0.12 * max(p.y, 0.0))), hill_shade(a_inst.xz) * cloud_shade(a_inst.xyz)); vec3 r = v_at - eye.xyz; float d = length(r); v_thru = air_through(d, eye.y, v_at.y); v_air = air_light(r / d) * (1.0 - v_thru);
#endif
}
</script>
<script type="x-shader" id="mesh_f">
uniform float u_through; uniform float u_tree; uniform sampler2D t_site; in vec3 v_at;
// what grows on a trunk: moss at its foot where the ground is fresh, more on the side away from the sun, and grey
// and yellow-green lichens above, where the air is clean and some light comes
vec3 grown_over(vec3 own, vec3 n, float d) {
    if (u_tree < 0.5 || d > 34.0) { return own; } float h = v_at.y - grid(t_height, v_at.xz); vec2 s = texture(t_site, v_at.xz / land.x + 0.5).rg; float turn = atan(n.z, n.x); float l = max(0.0, log2(d * 0.5));
    float a = textureLod(t_detail, vec2(turn * 0.31, v_at.y * 0.50) + v_at.xz * 0.013, l).b; float b = textureLod(t_detail, vec2(turn * 1.1, v_at.y * 1.7), l).b; float north = 0.5 - 0.5 * n.z;
    float moss = smoothstep(0.52, 0.66, a * 0.5 + b * 0.2 + 0.42 * exp(-max(h, 0.0) * 1.6) + 0.10 * north) * smoothstep(0.22, 0.5, s.g); moss *= smoothstep(34.0, 22.0, d); own = mix(own, vec3(0.055, 0.078, 0.016) * (0.5 + 1.1 * b), moss * 0.9);
    float grey = smoothstep(0.50, 0.60, a * 0.55 + b * 0.45 + 0.05 * north) * smoothstep(0.3, 1.6, h) * (1.0 - 0.6 * smoothstep(9.0, 18.0, h)); return mix(own, mix(vec3(0.165, 0.185, 0.150), vec3(0.190, 0.200, 0.070), step(0.62, b) * 0.6) * (0.7 + 0.6 * b), grey * 0.62 * (1.0 - moss) * smoothstep(34.0, 22.0, d));
}
in vec3 v_n; in vec4 v_c; in vec2 v_open; in vec3 v_twig; in vec4 v_sky; in vec3 v_thru; in vec3 v_air; in vec3 v_own; out vec4 o;
// Wood that lies or stands dead: cracks along it and splinters between them, and moss with its shoots where it has grown
// over; clods where it is earth. (at: along it, and round it)
vec3 dead_wood(vec3 own, inout vec3 n, float d) {
    float moss = smoothstep(0.02, 0.30, (own.g - own.r) / max(own.g, 0.001)); float l = max(0.0, log2(d * 0.45)); bool log_ = u_tree < 3.5; vec2 at = log_ ? vec2(v_own.x, atan(v_own.z, v_own.y)) : vec2(v_own.y, atan(v_own.z, v_own.x)); vec2 to; float soft = textureLod(t_detail, v_at.xz * 0.83 + v_at.y * 0.61, l).b;
    float fibre = textureLod(t_detail, vec2(at.x * 0.23, at.y * 1.9), l).b * 0.5 + textureLod(t_detail, vec2(at.x * 0.62, at.y * 5.3), l).b * 0.5; vec3 wood = own * (0.50 + 1.05 * fibre); float near = smoothstep(13.0, 3.0, d);
#ifdef SMALL
    if (near > 0.0) {
        vec3 k = strewing(vec2((at.y / 6.2831853 + 0.5) * 24.0 + (soft - 0.46) * 1.6, at.x * 1.7 + (fibre - 0.46) * 2.0), 24.0, to); wood *= mix(1.0, mix(0.30, 1.0, smoothstep(0.02, 0.20, k.y)) * (0.78 + 0.44 * k.z), near * 0.85);
        vec2 q = (abs(n.y) > 0.5 ? v_at.xz : abs(n.x) > abs(n.z) ? v_at.zy : v_at.xy) * 78.0 + (soft - 0.46) * 5.0; vec3 s = strewing(q, 0.0, to); float tip = 1.0 - smoothstep(0.05, 0.85, s.x * (1.0 + 0.45 * cos(6.0 * atan(to.y, to.x) + 6.28 * s.z))); own *= mix(1.0, (0.48 + 0.95 * tip) * (0.78 + 0.44 * s.z), near); n = normalize(n - vec3(to.x, 0.0, to.y) * 0.45 * near * moss);
    }
#endif
    return mix(wood, own * (0.45 + 1.15 * soft), moss);
}
void main() {
    if (v_open.y < 1.0 && grain(gl_FragCoord.xy) >= v_open.y) { discard; }
    vec3 s = spray(v_twig); float a = s.b < 0.0 ? cover(v_twig) : s.r;
    // (twigs before each other have to hide different parts of a pixel, or many hide no more than one)
    if (s.b >= 0.0 && a < 0.98) { a = sat(a + 0.85 * a * (1.0 - a) * 4.0 * (grain(gl_FragCoord.xy + 31.0 * floor(6.0 * distance(v_at, eye.xyz))) - 0.5)); }
    if (a < 0.04) { discard; }
#ifdef HARD
    if (a < 0.5) { discard; }
#endif
    vec3 n = normalize(v_n); float d_eye = distance(v_at, eye.xyz); vec3 dir = (v_at - eye.xyz) / d_eye; if (v_c.a < 0.5 && dot(n, dir) > 0.0) { n = -n; }
    // stones are green with moss from above, more so in the shade of a wood that is not dry
    vec3 own = v_c.rgb; if (u_tree > 2.5) { own = dead_wood(own, n, d_eye); } else if (u_tree > 1.5) { own *= 0.80 + 0.40 * texture(t_detail, vec2(v_at.y * 1.9 + v_at.x * 0.13, (v_at.x + v_at.z) * 0.31)).b; } else if (u_through <= 0.0) { float c1 = texture(t_detail, v_at.xz / 0.83 + v_at.y * 0.9).b; float c2 = texture(t_detail, v_at.zx / 0.31 + v_at.y * 1.7).b; own = mix(own, vec3(0.21, 0.215, 0.195), smoothstep(0.50, 0.58, c1) * 0.75); own = mix(own, vec3(0.185, 0.200, 0.040), smoothstep(0.60, 0.66, c2 * 0.6 + c1 * 0.4) * 0.8); own = mix(own, vec3(0.035), smoothstep(0.34, 0.28, c2) * 0.5);  vec2 s = texture(t_site, v_at.xz / land.x + 0.5).rg; float wood = textureLod(t_normal, to_uv(v_at.xz), 0.0).a; float p = texture(t_detail, v_at.xz / 1.9 + v_at.y * 0.21).b; own = mix(own, vec3(0.066, 0.086, 0.016) * (0.55 + 0.9 * texture(t_detail, v_at.xz / 0.37).b), smoothstep(0.0, 0.5, n.y + 1.6 * (p - 0.5) - 0.5 + 0.7 * wood * smoothstep(0.1, 0.5, s.g)) * wood); }
    // bark is furrowed along the trunk; a birch's has dark scars across it
    else if (v_c.a < 0.5) {
        float d = distance(v_at, eye.xyz); own = grown_over(own, n, d); float near = 1.0 - smoothstep(18.0, 45.0, d); if (near > 0.0) {
            float turn = atan(n.z, n.x); float l = max(0.0, log2(d * 0.45)); float white = smoothstep(0.16, 0.30, own.g); float a = textureLod(t_detail, vec2(turn * 0.42, v_at.y * 0.16), l).b; float b = textureLod(t_detail, vec2(turn * 0.95 + 0.3, v_at.y * 0.55), l).b;
            float rough = 0.42 + 1.15 * smoothstep(0.30, 0.66, a * 0.6 + b * 0.4); float scar = smoothstep(0.56, 0.66, 0.70 * textureLod(t_detail, vec2(turn * 0.045, v_at.y * 3.4), l).b + 0.30 * textureLod(t_detail, vec2(turn * 0.15 + 0.6, v_at.y * 11.0), l).b); own *= mix(1.0, mix(rough, 1.0 - 0.78 * scar, white), near);
#ifdef SMALL
            // (from a few steps off its plates are seen, and the cracks between them; less so up where a pine's bark is thin and red)
            float close = smoothstep(9.0, 2.5, d) * (1.0 - white) * (1.0 - smoothstep(0.35, 0.8, abs(n.y))); if (close > 0.0) { vec2 to; vec3 m = strewing(vec2((turn / 6.2831853 + 0.5) * 30.0 + 0.9 * (a - 0.5), v_at.y * 7.0 + 1.6 * (b - 0.5)), 30.0, to); float thin = smoothstep(1.9, 2.8, own.r / max(own.b, 0.004)) * 0.5; own *= mix(1.0, mix(0.34, 1.0, smoothstep(0.02, 0.22, m.y)) * (0.80 + 0.45 * m.z), close * (1.0 - thin)); }
#endif
        }
    }
    float shade = v_sky.a * map_shade(v_at, n * 2.0 + sun.xyz * 3.0, 1.0);
    vec3 c = v_c.a > 0.5 ? leaf_light(dyed(v_c.rgb, s), n, v_open.x, u_through * (1.0 - max(s.b, 0.0)), shade, dir, v_sky.rgb) : own / PI * (sunlight.rgb * shade * sat(dot(n, sun.xyz)) + v_sky.rgb * v_open.x);
    o = vec4(c * v_thru + v_air, a);
}
</script>
<script type="x-shader" id="mesh_shadow_f">
in vec2 v_open; void main() { }
</script>

<script type="x-shader" id="card_make_v">
layout(location = 0) in vec4 a_at; layout(location = 1) in vec4 a_nrm; layout(location = 2) in vec4 a_col; uniform float u_size; uniform vec4 u_box; uniform vec2 u_turn; // width, height; azimuth, elevation
out vec3 v_n; out vec4 v_c; out float v_open; out vec3 v_twig;
void main() {
    v_twig = vec3(a_col.a * 1.275, a_nrm.w, a_col.a); vec3 p = a_at.xyz * u_size; p.y -= 0.5 * u_box.y; float a = u_turn.x; float e = u_turn.y; vec3 to = vec3(cos(e) * sin(a), sin(e), cos(e) * cos(a)); vec3 x = vec3(cos(a), 0.0, -sin(a)); vec3 y = cross(to, x);
    float hh = 0.5 * u_box.y * cos(e) + u_box.x * sin(e); gl_Position = vec4(dot(p, x) / u_box.x, dot(p, y) / hh, -dot(p, to) / (u_box.y + u_box.x * 2.0), 1.0); v_n = a_nrm.xyz; v_c = a_col; v_open = a_at.w;
}
</script>
<script type="x-shader" id="card_make_f">
in vec3 v_n; in vec4 v_c; in float v_open; in vec3 v_twig; layout(location = 0) out vec4 o; layout(location = 1) out vec4 o2; void main() { vec3 s = spray(v_twig); if ((s.b < 0.0 ? cover(v_twig) : s.r) < 0.15 + 0.6 * grain(gl_FragCoord.xy)) { discard; } o = vec4(v_twig.z > 0.0 ? sqrt(dyed(v_c.rgb * v_c.rgb, s)) : v_c.rgb, 1.0); o2 = vec4(normalize(v_n) * 0.5 + 0.5, v_open); }
</script>

<script type="x-shader" id="card_v">
// (all cards of a square are one mesh, and a corner looks up its tree by its number: a card of its own for each tree keeps
// most of the card's hands idle)
uniform highp usampler2D t_trees; uniform ivec3 u_which; // the square's first tree; corners of a card, its first row
vec2 a_edge; vec2 a_at; uvec4 a_tree; int a_number; // corner; place in its square; form, size, turn, lightness
void tree() {
    int v = gl_VertexID % u_which.y; a_number = gl_VertexID / u_which.y; int k = u_which.x + a_number; uvec2 w = texelFetch(t_trees, ivec2(k & 2047, k >> 11), 0).xy;
    a_edge = vec2((v & 1) * 2 - 1, u_which.z + (v >> 1)); a_at = vec2(w.x & 65535u, w.x >> 16) / 65535.0; a_tree = uvec4(w.y & 255u, (w.y >> 8) & 255u, (w.y >> 16) & 255u, w.y >> 24);
}
uniform mat4 u_clip; uniform vec4 u_square; uniform vec4 u_near; uniform vec4 u_form[64]; uniform highp uvec4 u_hull[128]; uniform vec3 u_look; // corner, side, count; where cards begin, share, shadow
out vec3 v_at; out vec2 v_uv; flat out vec4 v_cell; flat out vec3 v_turn; flat out float v_layer; flat out vec3 v_light; flat out float v_there; flat out float v_through; flat out float v_far; flat out float v_tall; flat out vec4 v_sky; flat out vec3 v_thru; flat out vec3 v_air;
// a card is cut to its tree: from the foot up to a height it is one trapezoid, above it another
// (4 and 5: the foot and the top of the whole card, for trees too far off to be worth it)
vec2 hull(uint form, float row) {
    if (a_edge.y > 3.5) { return vec2(a_edge.x, a_edge.y * 2.0 - 9.0); }
    uvec4 two = u_hull[2u * form + uint(row) / 2u]; uvec2 h = uint(row) % 2u == 0u ? two.xy : two.zw; int k = int(a_edge.y); float cut = float(h.x & 255u) / 255.0; float y = k == 0 ? 0.0 : k == 3 ? 1.0 : cut;
    return vec2(a_edge.x * float(k == 3 ? h.y & 255u : (h.x >> uint(8 * (k + 1))) & 255u) / 255.0, y * 2.0 - 1.0);
}
void main() {
    tree(); vec2 xz = u_square.xy + a_at * u_square.z; float y = grid(t_height, xz) - 0.08; vec4 f = u_form[a_tree.x]; v_through = f.z; v_far = f.x * float(a_tree.y) / 100.0; v_tall = f.y * float(a_tree.y) / 100.0; float k = float(a_tree.y) / 100.0; vec3 at = vec3(xz.x, y, xz.y); float d = distance(at, eye.xyz);
    float last = u_near.y * u_square.w; float id = float(a_number); k *= smoothstep(last, last * 0.82, id); float few = 1.0 / sqrt(max(u_near.y, 0.05)); float wide = mix(1.0, few, 0.8);
    v_there = u_near.z > 1.5 ? step(u_near.x, d) : u_near.z > 0.0 ? 1.0 : sat((d - u_near.x) / 10.0 + 1.0); // (one that is beside the picture is given up here)
    vec4 c = u_clip * vec4(at + vec3(0.0, 0.5 * f.y * k, 0.0), 1.0); float m = 2.2 * (f.x + 0.6 * f.y) * k * (u_near.z > 0.0 ? 0.01 : 1.0) * few; if (abs(c.x) > c.w + m || abs(c.y) > c.w + m) { v_there = 0.0; }
    if (v_there <= 0.0 || k <= 0.0) { gl_Position = vec4(2.0, 2.0, 2.0, 1.0); return; }
    vec3 mid = at + vec3(0.0, 0.5 * f.y * k, 0.0); vec3 to = u_near.z > 0.0 ? sun.xyz : normalize(eye.xyz - mid); float e = clamp(asin(clamp(to.y, 0.0, 1.0)), 0.0, 1.5707); float a = atan(to.x, to.z); vec3 x = vec3(cos(a), 0.0, -sin(a)); vec3 up = cross(to, x);
    float turn = float(a_tree.z) / 255.0 * 6.2831853; vec4 w = own_ways(turn);
    float col = (a + turn) / 0.78539816; float row = e / 0.52359878; float snap = d > 350.0 ? 1.0 : 0.0; if (snap > 0.0) { float r = hash(a_at * 913.0); col = floor(col + r); row = floor(row + r); }
    // (from there on one does not see from how high a tree is looked at: one row of pictures does)
    else if (d > 180.0) { row = floor(row + hash(a_at * 577.0)); }
    float c0 = floor(col); float r0 = min(floor(row), 3.0); vec2 q = hull(a_tree.x, r0); float hh = 0.5 * f.y * cos(e) + f.x * sin(e); vec3 p = mid + (x * q.x * f.x * wide + up * q.y * hh) * k; v_cell = vec4(mod(c0, 8.0), mod(c0 + 1.0, 8.0), r0, min(r0 + 1.0, 3.0)); v_turn = vec3(col - c0, row - r0, turn); { p = mid + (x * q.x * f.x * wide * w.x + up * q.y * hh) * k; p.xz += w.yz * max(0.0, p.y - at.y); } v_uv = q * 0.5 + 0.5; v_layer = float(a_tree.x); v_light = (0.78 + 0.44 * float(a_tree.w) / 255.0) * own_tint(w.w); v_at = p + to * f.x * 0.4 * k; gl_Position = u_clip * vec4(p, 1.0);
#ifndef SHADOW
    // (what is the same all over a card is taken from the last corner of each triangle: the first two corners say nothing)
    if (gl_VertexID % u_which.y < 2) { return; }
    v_sky = vec4(dome(normalize(vec3(to.x, 0.6, to.z))), hill_shade(xz) * cloud_shade(at)); v_thru = air_through(d, eye.y, mid.y); v_air = air_light((mid - eye.xyz) / d) * (1.0 - v_thru);
#endif
}
</script>
<script type="x-shader" id="card_f">
in vec3 v_at; in vec2 v_uv; flat in vec4 v_cell; flat in vec3 v_turn; flat in float v_layer; flat in vec3 v_light; flat in float v_through; flat in float v_far; flat in float v_tall; flat in float v_there; flat in vec4 v_sky; flat in vec3 v_thru; flat in vec3 v_air; out vec4 o; uniform sampler2DArray t_cards, t_cards_n;
vec4 tap(float c, float r, float l) { return textureLod(t_cards, vec3((v_uv.x + c) / 8.0, (v_uv.y + r) / 4.0, v_layer), l); }
void main() {
    vec2 px = fwidth(v_uv) * vec2(textureSize(t_cards, 0).xy) / vec2(8.0, 4.0); float l = clamp(log2(max(max(px.x, px.y), 1.0)), 0.0, 5.0); vec4 c;
    float whole; bool next = v_turn.x > 0.5; if (v_turn.y <= 0.0 && v_turn.x > 0.0) { vec4 c0 = tap(v_cell.x, v_cell.z, l); vec4 c1 = tap(v_cell.y, v_cell.z, l); c = mix(c0, c1, v_turn.x); whole = next ? c1.a : c0.a; }
    else if (v_turn.x + v_turn.y > 0.0) { vec4 c0 = tap(v_cell.x, v_cell.z, l); vec4 c1 = tap(v_cell.y, v_cell.z, l); vec4 c2 = tap(v_cell.x, v_cell.w, l); vec4 c3 = tap(v_cell.y, v_cell.w, l); c = mix(mix(c0, c1, v_turn.x), mix(c2, c3, v_turn.x), v_turn.y); whole = next ? mix(c1.a, c3.a, v_turn.y) : mix(c0.a, c2.a, v_turn.y); } else { c = tap(v_cell.x, v_cell.z, l); whole = c.a; }
    float a = c.a * (1.0 + 0.10 * l); a = sat((a - 0.40) / max(fwidth(a) * 0.9, 0.34) + 0.5); if (v_there < 1.0 && grain(gl_FragCoord.xy) < 1.0 - v_there) { discard; } if (a < 0.03) { discard; }
#ifdef HARD
    if (a < 0.5) { discard; }
#endif
#ifdef SHADOW
    if (a < 0.5) { discard; }
#else
    // (which way it faces comes from the pictures of the nearer side, from both heights; where the
    // crown is in neither, it is the rim: open, and facing up)
    float side = next ? v_cell.y : v_cell.x; vec4 m = textureLod(t_cards_n, vec3((v_uv.x + side) / 8.0, (v_uv.y + v_cell.z) / 4.0, v_layer), l); if (v_turn.y > 0.0) { m = mix(m, textureLod(t_cards_n, vec3((v_uv.x + side) / 8.0, (v_uv.y + v_cell.w) / 4.0, v_layer), l), v_turn.y); } float sure = smoothstep(0.04, 0.22, whole);
    vec3 b = c.rgb / max(c.a, 0.02); float w = max(whole, 0.02); vec3 n = mix(vec3(0.0, 1.0, 0.0), m.xyz / w * 2.0 - 1.0, sure); float s = sin(v_turn.z); float q = cos(v_turn.z); n = normalize(mat3(q, 0.0, s, 0.0, 1.0, 0.0, -s, 0.0, q) * n + 1e-4);
    float open = mix(0.75, m.a / w, sure); vec3 dir = normalize(v_at - eye.xyz); // (leaves shade each other, the broad ones most: near by the shadow map does it;
    // a crown on its card does not shade itself, so one looks as far to the sun as it is wide)
    // …and what its own leaves and the wood beside it hold back is known already
    float own = mix(0.22, 1.0, smoothstep(0.05, 0.75, open)); float beside = wood_shade(v_at.xz, v_uv.y * v_tall);
    float shade = v_sky.a * map_shade(v_at, sun.xyz * (2.0 + 4.0 * v_far), beside) * own; open *= mix(0.35, 1.0, beside);
    o = vec4(leaf_light(b * b * v_light, n, open, v_through, shade, dir, v_sky.rgb * (0.75 + 0.35 * n.y)) * v_thru + v_air, a);
#endif
}
</script>

<script type="x-shader" id="grass_v">
layout(location = 0) in vec4 a_blade; layout(location = 1) in vec4 a_root; layout(location = 2) in vec4 a_block; // side, up, bend, which; root in the block, turn, chance
uniform vec3 u_grass, u_berry, u_heather; uniform float u_plants, u_plain; uniform sampler2D t_site; out vec3 v_at; out vec3 v_c; out vec3 v_n; out float v_up;
void main() {
    vec2 r = a_block.xy + a_root.xy * a_block.z; vec2 u = to_uv(r); vec4 k = textureLod(t_kinds, u, 0.0); vec4 nm = textureLod(t_normal, u, 0.0); float d = distance(r, eye.xz); float y = grid(t_height, r); float over = y - grid(t_water, r);
    float n1 = textureLod(t_detail, r / 17.0, 0.0).b; float n2 = textureLod(t_detail, r.yx / 53.0, 0.0).b; float soil = k.y + k.z; float there = soil * step(a_root.w, soil * 1.25 - 0.2) * step(0.12, over) * smoothstep(a_block.w, a_block.w * 0.7, d + 9.0 * a_root.w);
    // leaves of berries under the trees, grass and heather where it is open
    float berry = step(0.50, n1 * 0.7 + n2 * 0.3 + 0.16 * (k.y - k.z) + 0.10 * (a_root.w - 0.5)); float heath = (1.0 - berry) * step(0.52, n2 + 0.2 * (a_root.w - 0.5)) * step(0.35, k.z);
    // (near by the shrubs of the floor stand there themselves; barren and boggy ground has less grass)
    vec2 s = textureLod(t_site, r / land.x + 0.5, 0.0).rg; if (berry + heath > 0.5) { there *= smoothstep(0.55, 0.95, d / max(u_plants, 1.0) + 0.25 * (a_root.w - 0.5)); } there *= step(a_root.w * 0.9, smoothstep(-0.12, 0.42, s.r)); there *= 1.0 - smoothstep(0.25, 0.55, trodden(r)); float off_road = to_road(r); there *= smoothstep(1.9, 2.7, off_road) + 0.42 * (1.0 - smoothstep(0.15, 0.40, off_road));
    float high = berry > 0.5 ? 0.20 : (heath > 0.5 ? 0.26 : 0.30 + 0.35 * smoothstep(0.45, 0.62, n2)); float wide = berry > 0.5 ? 0.035 : (heath > 0.5 ? 0.013 : 0.0065); high *= (0.6 + 0.8 * fract(a_root.w * 7.31)) * there; wide *= 1.0 + d * 0.045;
    float t = eye.w; float up = a_blade.y; float a = a_root.z; vec2 along = vec2(cos(a), sin(a)); vec2 side = vec2(-along.y, along.x); float w = u_plain > 0.5 ? (1.0 - up) * 1.15 : berry > 0.5 ? sin(up * 2.9 + 0.25) : 1.0 - up * 0.85; float g = 0.5 + 0.5 * sin(t * 1.3 + dot(r, vec2(0.31, 0.22))); vec2 blow = vec2(0.8, 0.45) * (0.09 + 0.08 * g + 0.012 * sin(t * 3.1 + a_root.w * 40.0));
    vec2 off = side * a_blade.x * wide * w + along * a_blade.z * up * up * high * 0.9 + blow * up * up * high; vec3 p = vec3(r.x + off.x, y - 0.02 + up * high * (1.0 - 0.25 * a_blade.z * up), r.y + off.y); v_at = p; v_up = up;
    vec3 n; n.xz = nm.xy * 2.0 - 1.0; n.y = sqrt(max(0.02, 1.0 - dot(n.xz, n.xz))); v_n = normalize(n + 0.45 * vec3(along.x, 0.0, along.y)); v_c = (berry > 0.5 ? u_berry : (heath > 0.5 ? u_heather : u_grass)) * (0.65 + 0.7 * fract(a_root.w * 13.7)) * mix(0.45, 1.25, up);
    gl_Position = there > 0.0 ? view_to_clip * vec4(p, 1.0) : vec4(2.0, 2.0, 2.0, 1.0);
}
</script>
<script type="x-shader" id="grass_f">
in vec3 v_at; in vec3 v_c; in vec3 v_n; in float v_up; out vec4 o;
void main() { float shade = hill_shade(v_at.xz) * cloud_shade(v_at) * map_shade(v_at, vec3(0.0, 1.0, 0.0), 1.0); float wood = textureLod(t_normal, to_uv(v_at.xz), 0.0).a; o = vec4(in_air(leaf_light(v_c, normalize(v_n), mix(0.4, 1.0, v_up) * mix(1.0, 0.7, wood), 0.8, shade, normalize(v_at - eye.xyz), dome(normalize(v_n))), v_at), 1.0); }
</script>

<script type="x-shader" id="less_f">
in vec2 uv; out vec4 o; uniform sampler2D u_from; uniform vec2 u_step; uniform float u_first;
void main() { vec3 c = vec3(0.0); for (int i = 0; i < 4; i++) { vec2 q = vec2((i & 1) == 0 ? -1.0 : 1.0, i < 2 ? -1.0 : 1.0); vec3 s = min(texture(u_from, uv + q * u_step).rgb, vec3(60.0)); if (u_first > 0.0) { s *= smoothstep(0.8, 4.0, lum(s) * sun.w); } c += s; } o = vec4(c * 0.25, 1.0); }
</script>
<script type="x-shader" id="steady_f">
// One picture out of several. Each is drawn a part of a pixel beside the last; here they are laid one over the other, each
// place where it was then, so that there is more in the whole than in any of them: thin twigs are whole and flicker less.
// What was there before and does not go with what is there now is left behind. (u_share: how much the new one counts;
// u_loose: nothing moves meanwhile, a picture is being saved, and all of them are kept)
in vec2 uv; out vec4 o; uniform sampler2D u_from, u_past; uniform highp sampler2D t_deep; uniform mat4 u_then; uniform vec4 u_size; uniform vec2 u_lens; uniform float u_share, u_loose;
vec3 squeeze(vec3 c) { return c / (1.0 + lum(c) * sun.w); }
vec3 release(vec3 c) { return c / max(1.0 - lum(c) * sun.w, 0.004); }
// (between its places, along a curve that keeps edges)
vec3 past(vec2 at) {
    vec2 n = vec2(textureSize(u_past, 0)); vec2 p = at * n; vec2 c = floor(p - 0.5) + 0.5; vec2 f = p - c; vec2 w0 = f * (-0.5 + f * (1.0 - 0.5 * f)); vec2 w1 = 1.0 + f * f * (-2.5 + 1.5 * f); vec2 w2 = f * (0.5 + f * (2.0 - 1.5 * f)); vec2 w3 = f * f * (-0.5 + 0.5 * f); vec2 w12 = w1 + w2; vec2 t0 = (c - 1.0) / n; vec2 t3 = (c + 2.0) / n; vec2 t12 = (c + w2 / w12) / n;
    vec4 s = vec4(textureLod(u_past, vec2(t12.x, t0.y), 0.0).rgb, 1.0) * w12.x * w0.y + vec4(textureLod(u_past, vec2(t0.x, t12.y), 0.0).rgb, 1.0) * w0.x * w12.y + vec4(textureLod(u_past, t12, 0.0).rgb, 1.0) * w12.x * w12.y + vec4(textureLod(u_past, vec2(t3.x, t12.y), 0.0).rgb, 1.0) * w3.x * w12.y + vec4(textureLod(u_past, vec2(t12.x, t3.y), 0.0).rgb, 1.0) * w12.x * w3.y; return max(s.rgb / s.a, 0.0);
}
void main() {
    vec2 at = uv * u_size.xy + u_size.zw; ivec2 mid = ivec2(floor(at)); ivec2 top = ivec2(u_size.xy) - 1; vec4 sum = vec4(0.0); vec3 m1 = vec3(0.0); vec3 m2 = vec3(0.0); float z = 1.0;
    for (int k = 0; k < 5; k++) { ivec2 q = mid + ivec2(k == 1 ? 1 : k == 2 ? -1 : 0, k == 3 ? 1 : k == 4 ? -1 : 0); vec2 r = vec2(q) + 0.5 - at; q = clamp(q, ivec2(0), top); vec3 c = squeeze(min(texelFetch(u_from, q, 0).rgb, vec3(90.0))); sum += vec4(c, 1.0) * (exp(-6.0 * dot(r, r)) + 1e-5); m1 += c; m2 += c * c; z = min(z, texelFetch(t_deep, q, 0).r); }
    vec3 now = sum.rgb / sum.a; if (u_share >= 1.0) { o = vec4(release(now), 1.0); return; }
    float far = u_lens.y / (z * 2.0 - 1.0 + u_lens.x); vec3 dir = (clip_to_dir * vec4(at / u_size.xy * 2.0 - 1.0, 0.0, 1.0)).xyz; vec4 was = u_then * vec4(eye.xyz + dir * far, 1.0); vec2 then = was.xy / was.w * 0.5 + 0.5; if (was.w <= 0.0 || min(then.x, then.y) < 0.0 || max(then.x, then.y) > 1.0) { o = vec4(release(now), 1.0); return; }
    vec3 h = u_loose > 0.5 ? squeeze(texelFetch(u_past, ivec2(gl_FragCoord.xy), 0).rgb) : squeeze(past(then)); if (u_loose < 0.5) { m1 /= 5.0; vec3 wide = sqrt(max(m2 / 5.0 - m1 * m1, 0.0)) * 1.1 + 0.002; vec3 v = h - m1; vec3 a = abs(v) / wide; float over = max(a.x, max(a.y, a.z)); if (over > 1.0) { h = m1 + v / over; } }
    o = vec4(release(mix(h, now, u_share)), 1.0);
}
</script>
<script type="x-shader" id="bright_f">
// how bright it is where one looks, as the eye has got used to it: a small picture of logarithms, followed slowly
in vec2 uv; out vec4 o; uniform sampler2D u_from, u_glow; uniform vec3 u_now;
void main() {
    float s = 0.0; for (int k = 0; k < 16; k++) { vec2 q = fract(vec2(0.7548777, 0.5698403) * (float(k) + 16.0 * u_now.x) + grain(gl_FragCoord.xy)) - 0.5; s += log2(clamp(lum(textureLod(u_from, uv + q * u_now.yz, 0.0).rgb) * sun.w, 0.004, 8.0)); }
    o = vec4(s / 16.0, 0.0, 0.0, 1.0);
}
</script>
<script type="x-shader" id="film">
uniform sampler2D u_bright;
// The eye gets used to the shade of a wood, about half the way; and a little of it in each part of what one sees, so
// that there is something to see under the trees and in the sky over them at once.
float used_to(vec2 uv) {
    vec2 e = vec2(1.6 / 64.0, 1.6 / 36.0); float near = 0.0; for (int k = 0; k < 9; k++) { vec2 q = vec2(k % 3, k / 3) - 1.0; near += textureLod(u_bright, uv + q * e, 1.0).r * (q.x == 0.0 ? 0.5 : 0.25) * (q.y == 0.0 ? 0.5 : 0.25); }
    float all = textureLod(u_bright, vec2(0.5), 9.0).r; return exp2(clamp((-2.7 - all) * 0.60, 0.0, 1.15) + clamp((all - near) * 0.18, -0.4, 0.55));
}
// A film's curve (Hable's fit of ACES, as Narkowicz has it), the colours kept apart.
vec3 curve(vec3 c) {
    c = mat3(0.84, 0.08, 0.08, 0.07, 0.86, 0.07, 0.05, 0.07, 0.88) * c; c = clamp(c * (2.51 * c + 0.03) / (c * (2.43 * c + 0.59) + 0.14), 0.0, 1.0); c = mix(vec3(lum(c)), c, 1.14);
    return mix(12.92 * c, 1.055 * pow(max(c, vec3(0.0)), vec3(1.0 / 2.4)) - 0.055, step(0.0031308, c));
}
vec3 film(vec3 c, vec2 at) { return curve(c * sun.w * used_to(at)); }
</script>
<script type="x-shader" id="tone_f">
in vec2 uv; out vec4 o; uniform sampler2D u_from, u_glow; uniform float u_fade, u_edge;
// What several pictures together have lost of an edge is given back, and no more than lies beside it.
vec3 edged() {
    vec3 c = texture(u_from, uv).rgb; if (u_edge <= 0.0) { return c; } vec2 e = 1.0 / vec2(textureSize(u_from, 0)); vec3 a = texture(u_from, uv + vec2(e.x, 0.0)).rgb; vec3 b = texture(u_from, uv - vec2(e.x, 0.0)).rgb; vec3 d = texture(u_from, uv + vec2(0.0, e.y)).rgb; vec3 f = texture(u_from, uv - vec2(0.0, e.y)).rgb;
    vec3 low = min(c, min(min(a, b), min(d, f))); vec3 top = max(c, max(max(a, b), max(d, f))); return clamp(c + (c - 0.25 * (a + b + d + f)) * u_edge, low, top);
}
void main() {
    vec3 c = edged() + textureLod(u_glow, uv, 0.0).rgb * 0.10; c *= sun.w * used_to(uv); vec2 q = uv - 0.5; c *= 1.0 - 0.45 * dot(q, q);
    c = curve(c); o = vec4((c + (grain(gl_FragCoord.xy) - 0.5) / 255.0) * u_fade, 1.0);
}
</script>
`
}
