// fluid3d/particles.nu — rain, snow, dust, pollen, leaves and embers: what the air carries
// and does not feel.
//
//   : ~ Drift d ( drift_snow kit 200000 ( v3 -10.0 0.0 -10.0 ) ( v3 20.0 8.0 20.0 ) )
//   = . d wind ( v3 3.0 0.0 1.0 )
//   ( drift_step d 0.04 )
//   : Scatter s ( drift_scatter d flake 0.02 0.0 1.0e9 )
//
// Each one goes after the air it is in: the wind, its gusts, and eddies that travel
// with it. Weather fills a box and enters again on the other side; a source sends out
// new ones from a ball. What meets the ground lies there, bounces or breaks.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/float.nu`
$ `deps/vmath/src/vmath.nu`
$ `deps/scene3d/src/scene3d.nu`
$ `kit.nu`
$ `noise.nu`
$ `flow.nu`
$ `solid.nu`
$ `smoke.nu`

// How it is shown: along its way (rain, sparks), turning over (flakes, leaves), or as
// it is (dust).
: | Bearing { Along Tumbling Upright }

: Drift {
    GpuKit kit
    i n
    f time
    i steps
    V3 from  // the box weather fills, evenly wherever it goes: move it with the camera
    V3 size
    // change these at any time
    b weather  // F: from the source
    V3 source
    f spread  // radius of the source, m
    V3 vel  // of what comes out …
    f scatter_vel  // … give or take
    f rate  // of the source, 1/s
    f life  // s in the air, give or take a third; 0: for ever
    f fall  // m/s through still air, at the middle size
    f follow  // how fast it takes the air's speed, 1/s
    V3 wind
    f gust  // 0 … 1 and more
    f gust_size  // m
    f swirl  // m/s of the eddies
    f swirl_size
    f flutter  // m/s to and fro of what is flat
    f stay  // s it lies where it fell; 0: gone at once
    f lift_off  // m/s of wind beside the ground that takes up what lies there; 0: none
    f splash  // 0 … 1: how much of its speed it bounces back with, in a fine spray, before it goes
    f small  // least and greatest size, m
    f large
    f spin  // turns a second
    Bearing pose
    i seed
    f sent  // by the source so far
    GkBuf a  // place, size
    GkBuf b  // velocity, age; lying: the age is -1 - the seconds left; none: -1e9
    SolidMap map
}

// (`drift_ok` is F, and so is every step, for a number that cannot be.)
@ __drift GpuKit kit i many V3 from V3 size → Drift {
    : b can & >= many 0 <= many 2147483000
    : i n ? can many 0
    : i q ? can * 4 n -1
    : ~ Drift d @ Drift {
        ( GpuKit_share kit ) n 0.0 0 from size T ( v3_zero ) 0.1 ( v3_zero ) 0.0 0.0 0.0 1.0 5.0 ( v3_zero ) 0.3 8.0 0.3 2.0 0.0 0.0 0.0 0.0 0.002 0.004 0.0
        @ Bearing { Upright } 1 0.0 ( fl_f32 kit q ) ( fl_f32 kit q ) ( solid_map_new kit )
    }
    ^ d
}

@ drift_rain GpuKit kit i n V3 from V3 size → Drift {
    : ~ Drift d ( __drift kit n from size )
    = . d fall 7.5
    = . d follow 2.0
    = . d swirl 0.4
    = . d splash 0.18
    = . d small 0.0008
    = . d large 0.0018
    = . d pose @ Bearing { Along }
    ^ d
}

@ drift_snow GpuKit kit i n V3 from V3 size → Drift {
    : ~ Drift d ( __drift kit n from size )
    = . d fall 1.0
    = . d follow 6.0
    = . d gust 0.8
    = . d swirl 0.7
    = . d swirl_size 1.6
    = . d flutter 0.25
    = . d stay 1.5
    = . d lift_off 4.5
    = . d small 0.004
    = . d large 0.013
    = . d spin 0.6
    = . d pose @ Bearing { Tumbling }
    ^ d
}

@ drift_dust GpuKit kit i n V3 from V3 size → Drift {
    : ~ Drift d ( __drift kit n from size )
    = . d fall 0.01
    = . d follow 20.0
    = . d swirl 0.06
    = . d swirl_size 0.7
    = . d small 0.0002
    = . d large 0.0007
    ^ d
}

@ drift_pollen GpuKit kit i n V3 from V3 size → Drift {
    : ~ Drift d ( __drift kit n from size )
    = . d fall 0.05
    = . d follow 12.0
    = . d swirl 0.25
    = . d swirl_size 1.2
    = . d stay 3.0
    = . d small 0.001
    = . d large 0.003
    = . d spin 0.3
    = . d pose @ Bearing { Tumbling }
    ^ d
}

@ drift_leaves GpuKit kit i n V3 from V3 size → Drift {
    : ~ Drift d ( __drift kit n from size )
    = . d fall 1.3
    = . d follow 4.0
    = . d gust 0.9
    = . d swirl 0.8
    = . d swirl_size 2.5
    = . d flutter 1.1
    = . d stay 30.0
    = . d lift_off 4.0
    = . d small 0.03
    = . d large 0.07
    = . d spin 0.8
    = . d pose @ Bearing { Tumbling }
    ^ d
}

// Sparks that a fire at `at` throws up.
@ drift_embers GpuKit kit i n V3 at f r f rate → Drift {
    : ~ Drift d ( __drift kit n ( v3_sub at ( v3_all 50.0 ) ) ( v3_all 100.0 ) )
    = . d weather F
    = . d source at
    = . d spread r
    = . d rate rate
    = . d vel ( v3 0.0 2.0 0.0 )
    = . d scatter_vel 0.7
    = . d life 1.8
    = . d fall 0.5
    = . d follow 5.0
    = . d swirl 0.9
    = . d swirl_size 0.35
    = . d small 0.0008
    = . d large 0.0022
    = . d pose @ Bearing { Along }
    ^ d
}

@ drift_ok Drift d → b { ^ & ( gk_buf_ok . d a ) ( gk_buf_ok . d b ) }

@ drift_obstacles inout Drift d Obstacles o → b { ^ ( solid_map_put . d kit . d map o ) }

// ── time ──

@ __v3 inout GkCall c s x s y s z V3 v → v { ( gk_call_f64 c x . v x ) ( gk_call_f64 c y . v y ) ( gk_call_f64 c z . v z ) }

@ __numbers inout GkCall c Drift d → v {
    ( gk_call_dev c `a` . d a ) ( gk_call_dev c `b` . d b ) ( gk_call_i64 c `n` . d n ) ( gk_call_i64 c `seed` . d seed ) ( gk_call_i64 c `steps` . d steps ) ( solid_bind c . d map ) ( gk_call_i64 c `any` ? . . d map any 1 0 )
    ( __v3 c `ox` `oy` `oz` . d from ) ( __v3 c `lx` `ly` `lz` . d size ) ( gk_call_f64 c `small_` . d small ) ( gk_call_f64 c `large_` . d large )
}

@ __begin inout Drift d → b {
    : ~ GkCall c ( gk_call_new )
    ( __numbers c d ) ( gk_call_i64 c `weather` ? . d weather 1 0 )
    ^ ( fl_go . d kit c `fl_drift_begin` \ → String { ^ ( fl_join3 ( _noise_src ) ( _solid_src ) `
if (gid >= n) { return; } unsigned int id = (unsigned int)gid; unsigned int sd = (unsigned int)seed; vec3 o = vec3((float)ox, (float)oy, (float)oz); vec3 l = vec3((float)lx, (float)ly, (float)lz); vec3 p = o; bool good = false;
for (unsigned int k = 0u; k < 12u && !good; k++) { p = o + l * vec3(rnd(sd + k * 977u, 4u * id), rnd(sd + k * 977u, 4u * id + 1u), rnd(sd + k * 977u, 4u * id + 2u)); good = any == 0 || solid_d(p) > 0.0f; }
float r = rnd(sd, 4u * id + 3u); ST(a, 4 * gid, p.x); ST(a, 4 * gid + 1, p.y); ST(a, 4 * gid + 2, p.z); ST(a, 4 * gid + 3, mix((float)small_, (float)large_, r * r));
ST(b, 4 * gid, 0.0f); ST(b, 4 * gid + 1, 0.0f); ST(b, 4 * gid + 2, 0.0f); ST(b, 4 * gid + 3, weather > 0 && good ? 0.0f : -1e9f);
` ) } . d n )
}

// The wind at a place: its gusts come along with it, and so do the eddies.
@ __air_src → s {
    ^ `
vec3 wd = vec3((float)wx, (float)wy, (float)wz); float tm = (float)time;
FN(vec3, air, vec3 p) {
    vec3 q = p - wd * tm; float g = 1.0f + (float)gust * (1.5f * noise(q / (float)gust_size + vec3(0.0f, tm * 0.11f, 0.0f), (unsigned int)seed + 31u) + 0.6f * noise(q / (0.31f * (float)gust_size) + vec3(tm * 0.2f, 0.0f, 0.0f), (unsigned int)seed + 32u));
    g = fmaxf(g, 0.0f); vec3 s = q / (float)swirl_size + vec3(0.0f, tm * 0.17f, tm * 0.13f);
    return wd * g + (curl_noise(s, (unsigned int)seed + 41u) + curl_noise(s * 2.3f, (unsigned int)seed + 43u) * 0.5f) * ((float)swirl * (0.35f + 0.65f * g));
}
`
}

@ __advance inout Drift d f dt GkBuf u GkBuf v GkBuf w i nx i ny i nz f cell V3 at → b {
    : f most 1.0e9
    : f before . d sent
    = . d sent + . d sent * dt . d rate
    : ~ GkCall c ( gk_call_new )
    ( __numbers c d ) ( gk_call_dev_in c `u` u ) ( gk_call_dev_in c `v` v ) ( gk_call_dev_in c `w` w ) ( _bind_grid c nx ny nz ) ( gk_call_f64 c `cell` cell ) ( __v3 c `atx` `aty` `atz` at )
    ( gk_call_f64 c `time` . d time ) ( gk_call_f64 c `dt` dt ) ( gk_call_i64 c `weather` ? . d weather 1 0 ) ( gk_call_i64 c `born0` # i before ) ( gk_call_i64 c `born1` ? . d weather # i before # i . d sent )
    ( __v3 c `px` `py` `pz` . d source ) ( gk_call_f64 c `spread` . d spread ) ( __v3 c `ex` `ey` `ez` . d vel ) ( gk_call_f64 c `scat` . d scatter_vel ) ( gk_call_f64 c `life` ? > . d life 0.0 . d life most )
    ( gk_call_f64 c `fall` . d fall ) ( gk_call_f64 c `follow` . d follow ) ( __v3 c `wx` `wy` `wz` . d wind ) ( gk_call_f64 c `gust` . d gust ) ( gk_call_f64 c `gust_size` ( f_max 1.0e-3 . d gust_size ) )
    ( gk_call_f64 c `swirl` . d swirl ) ( gk_call_f64 c `swirl_size` ( f_max 1.0e-3 . d swirl_size ) ) ( gk_call_f64 c `flutter` . d flutter ) ( gk_call_f64 c `stay` . d stay ) ( gk_call_f64 c `lift_off` . d lift_off ) ( gk_call_f64 c `splash` . d splash ) ( gk_call_f64 c `spin` . d spin )
    ^ ( fl_go . d kit c `fl_drift` \ → String {
        : ~ String o ( _flow_src )
        ( string_push_str o ( _noise_src ) )
        ( string_push_str o ( _solid_src ) )
        ( string_push_str o ( __air_src ) )
        ( string_push_str o `
if (gid >= n) { return; } unsigned int id = (unsigned int)gid; unsigned int sd = (unsigned int)seed ^ ((unsigned int)steps * 2246822519u); long long e = 4 * gid; vec4 p4 = LDV4(a, e); vec4 v4 = LDV4(b, e); vec3 p = vec3(p4.x, p4.y, p4.z); vec3 vv = vec3(v4.x, v4.y, v4.z); float age = v4.w; float d = (float)dt; float sz0 = p4.w;
vec3 o = vec3((float)ox, (float)oy, (float)oz); vec3 l = vec3((float)lx, (float)ly, (float)lz);
if (weather == 0) {
    // the source's next ones take the places of its oldest
    long long k = born0 + (((gid - born0) % n) + n) % n;
    if (k < born1) {
        vec3 r = vec3(rnd(sd, 8u * id), rnd(sd, 8u * id + 1u), rnd(sd, 8u * id + 2u)) * 2.0f - vec3(1.0f); vec3 s = vec3(rnd(sd, 8u * id + 3u), rnd(sd, 8u * id + 4u), rnd(sd, 8u * id + 5u)) * 2.0f - vec3(1.0f); float q = length(r); if (q > 1.0f) { r = r / q; }
        p = vec3((float)px, (float)py, (float)pz) + r * (float)spread; vv = vec3((float)ex, (float)ey, (float)ez) + s * (float)scat; age = rnd(sd, 8u * id + 6u) * d; p += vv * age;
    }
}
if (age < -1e8f && weather == 0) { ST(b, e + 3, age); return; }
// anywhere in the box, as long as that is in the air
bool found = false;
FN(vec3, somewhere, float low) { vec3 r = p; found = false; for (unsigned int k = 0u; k < 12u && !found; k++) { unsigned int sk = sd + (k + 1u) * 977u; r = o + l * vec3(rnd(sk, 8u * id), low + (1.0f - low) * rnd(sk, 8u * id + 2u), rnd(sk, 8u * id + 1u)); found = any == 0 || solid_d(r) > sz0; } return r; }
float mid = 0.5f * (float)(small_ + large_); float fl = (float)fall * sqrtf(sz0 / fmaxf(mid, 1e-9f)); bool again = false; vec3 at = (p - o) / l; bool lost = age < -1e8f;
// the box has gone from where it lies
if (age <= -1.0f && weather > 0 && (at.x < -0.02f || at.x > 1.02f || at.y < -0.02f || at.y > 1.02f || at.z < -0.02f || at.z > 1.02f)) { lost = true; }
if (lost) { p = somewhere(0.0f); vv = vec3((float)wx, (float)wy - fl, (float)wz); age = found ? 0.0f : -1e9f; ST(a, e, p.x); ST(a, e + 1, p.y); ST(a, e + 2, p.z); ST(b, e, vv.x); ST(b, e + 1, vv.y); ST(b, e + 2, vv.z); ST(b, e + 3, age); return; }
// Out on one side, in on the other, as far from it: so they stay as even as they are,
// however the box goes. Up or down, it comes in at another place; where the box went
// further than it is long, anywhere.
FN(void, wrap) {
    vec3 t = (p - o) / l; float mx = floorf(t.x); float my = floorf(t.y); float mz = floorf(t.z);
    if (mx != 0.0f || my != 0.0f || mz != 0.0f) {
        bool far_ = fabsf(mx) > 1.0f || fabsf(my) > 1.0f || fabsf(mz) > 1.0f;
        p = p - vec3(mx, my, mz) * l; if (my != 0.0f) { p.x = o.x + l.x * rnd(sd, 8u * id); p.z = o.z + l.z * rnd(sd, 8u * id + 1u); if (age < 1e6f) { age = 0.0f; } }
        if (far_ || (any > 0 && solid_d(p) < sz0)) { p = somewhere(0.0f); age = found ? 0.0f : -1e9f; }
    }
}
// (the box may have gone since the last step)
if (weather > 0 && age >= 0.0f) { wrap(); }
FN(vec3, wind_at, vec3 q) { vec3 r = air(q); if (cell > 0.0) { vec3 g = (q - vec3((float)atx, (float)aty, (float)atz)) / (float)cell; if (g.x > 0.0f && g.y > 0.0f && g.z > 0.0f && g.x < (float)nx && g.y < (float)ny && g.z < (float)nz) { r += vel(g); } } return r; }
if (age <= -1.0f) {
    // it lies
    age = age + d; if (age > -1.0f) { again = true; }
    if (lift_off > 0.0 && !again) { vec3 w_ = wind_at(p + vec3(0.0f, 0.3f, 0.0f)); float s = length(w_); if (s > (float)lift_off * (0.8f + 0.5f * rnd((unsigned int)seed, id)) && rnd(sd, 8u * id + 7u) < 6.0f * d) { age = 0.0f; vv = w_ * 0.5f + vec3(0.0f, 0.28f * s, 0.0f); p.y = p.y + 0.02f; } }
    if (age <= -1.0f) { ST(b, e + 3, age); return; }
}
if (!again) {
    vec3 w_ = wind_at(p); float ph = 6.2831853f * rnd((unsigned int)seed + 5u, id); float fq = 6.2831853f * (float)spin * (0.7f + 0.6f * rnd((unsigned int)seed + 6u, id)); float sw = fq * (float)time + ph;
    // what is flat slips to and fro, and falls slower while it does
    vec3 want = w_ + vec3((float)flutter * sinf(sw), -fl * (flutter > 0.0 ? 0.75f + 0.25f * cosf(2.0f * sw) : 1.0f), (float)flutter * cosf(0.83f * sw + ph)); bool spray = age > 1e6f;
    if (spray) { vv = vv + vec3(0.0f, -9.81f * d, 0.0f); age += d; if (age > 1e6f + 0.25f) { again = true; } } else { vv = want + (vv - want) * expf(-(float)follow * d); age += d; }
    vec3 p1 = p + vv * d; float lf = (float)life * (0.67f + 0.66f * rnd((unsigned int)seed + 9u, id)); if (!spray && age > lf) { again = true; }
    if (any > 0 && !again) {
        float q = solid_d(p1);
        if (q < 0.5f * sz0) {
            // to the skin, along the way it came
            float q0 = solid_d(p); float t = q0 > q ? clamp((q0 - 0.4f * sz0) / (q0 - q), 0.0f, 1.0f) : 0.0f; p1 = p + (p1 - p) * t; vec3 nn = solid_n(p1, 0.01f + 2.0f * sz0); q = solid_d(p1); if (q < 0.0f) { p1 += nn * (0.4f * sz0 - q); }
            if (splash > 0.0 && !spray) { vec3 r = vec3(rnd(sd, 8u * id + 1u), rnd(sd, 8u * id + 2u), rnd(sd, 8u * id + 3u)) * 2.0f - vec3(1.0f); vv = (nn * (0.6f + 0.4f * r.y) + r * 0.6f) * (length(vv) * (float)splash); age = 1e6f; p1 += nn * (0.5f * sz0); }
            else if (stay > 0.0) { age = -1.0f - (float)stay * (0.5f + rnd(sd, 8u * id + 4u)); vv = nn; } else { again = true; }
        }
    }
    p = p1;
}
if (again) {
    if (weather == 0) { age = -1e9f; vv = vec3(0.0f); }
    // in at the top, as far down as it falls in this time
    else { p = somewhere(1.0f - clamp(fl * d / l.y, 0.001f, 1.0f)); vv = vec3((float)wx, (float)wy - fl, (float)wz); age = 0.0f; if (!found) { p = somewhere(0.0f); age = found ? 0.0f : -1e9f; } }
} else if (weather > 0 && age >= 0.0f) { wrap(); }
ST(a, e, p.x); ST(a, e + 1, p.y); ST(a, e + 2, p.z); ST(b, e, vv.x); ST(b, e + 1, vv.y); ST(b, e + 2, vv.z); ST(b, e + 3, age);
` )
        ^ o
    } . d n )
}

// 0 where that would take for ever.
@ __steps_of Drift d f dt → i {
    ? & ( drift_ok d ) ( fl_finite dt ) {} { ^ 0 }
    : i k ( fl_whole * dt . d follow 0 1000000 1000000 )
    ^ ? < k 1000000 + 1 k 0
}

// `dt` seconds further.
@ drift_step inout Drift d f dt → b {
    : i parts ( __steps_of d dt )
    ? == parts 0 { ^ F } {}
    ? == . d steps 0 { ? ( __begin d ) {} { ^ F } } {}
    : GkBuf none ( fl_f32 . d kit 8 )
    : ~ b ok T
    : ~ i k 0
    ~ < k parts {
        : f h / dt # f parts
        = ok & ok ( __advance d h none none none 1 1 1 0.0 ( v3_zero ) )
        = . d time + . d time h
        = . d steps + . d steps 1
        = k + k 1
    }
    ^ ok
}

// The same in the air of a smoke or a fire: sparks go up with it.
@ drift_step_in inout Drift d Smoke s f dt → b {
    ? == . s steps 0 { ^ ( drift_step d dt ) } {}
    : i parts ( __steps_of d dt )
    ? == parts 0 { ^ F } {}
    ? == . d steps 0 { ? ( __begin d ) {} { ^ F } } {}
    : ~ b ok T
    : ~ i k 0
    ~ < k parts {
        : f h / dt # f parts
        = ok & ok ( __advance d h . s u . s v . s w . s nx . s ny . s nz . s cell . s from )
        = . d time + . d time h
        = . d steps + . d steps 1
        = k + k 1
    }
    ^ ok
}

// ── what it looks like ──

// The mesh `mesh` (about 1 across, thin along its y where it is flat, long along y
// where it goes along its way) at each of those `age0` … `age1` seconds old, in the air
// or lying; drawn as long as it moves in `shutter` seconds.
@ drift_scatter Drift d i mesh f shutter f age0 f age1 → Scatter {
    : ~ Scatter s ( scatter_new `drift` mesh )
    ? == . d steps 0 { ^ s } {}
    : GpuKit kit . d kit
    : GkBuf o ( fl_f32 kit * 12 . d n )
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `a` . d a ) ( gk_call_dev_in c `b` . d b ) ( gk_call_dev c `o` o ) ( gk_call_i64 c `n` . d n ) ( gk_call_i64 c `seed` . d seed ) ( gk_call_f64 c `time` . d time ) ( gk_call_f64 c `spin` . d spin )
    ( gk_call_i64 c `pose` ?? . d pose { Along → 0 Tumbling → 1 Upright → 2 } ) ( gk_call_f64 c `shutter` shutter ) ( gk_call_f64 c `age0` age0 ) ( gk_call_f64 c `age1` age1 )
    ? ( fl_go kit c `fl_drift_frames` \ → String { ^ ( fl_join ( _noise_src ) `
if (gid >= n) { return; } unsigned int id = (unsigned int)gid; vec4 p = LDV4(a, 4 * gid); vec4 v = LDV4(b, 4 * gid); float age = v.w; bool lies = age <= -1.0f; bool spray = age > 1e6f; float old = spray ? age - 1e6f : age; float s = p.w; if (spray) { s = s * 0.45f; }
if (age < -1e8f || (!lies && (old < (float)age0 || old >= (float)age1))) { ST(o, 12 * gid + 3, 0.0f); ST(o, 12 * gid + 4, 0.0f); return; }
vec3 x = vec3(s, 0.0f, 0.0f); vec3 y = vec3(0.0f, s, 0.0f); vec3 z = vec3(0.0f, 0.0f, s); vec3 q = vec3(v.x, v.y, v.z);
FN(void, frame, vec3 up) { x = normalize(cross(fabsf(up.y) < 0.95f ? vec3(0.0f, 1.0f, 0.0f) : vec3(1.0f, 0.0f, 0.0f), up)); z = cross(x, up); y = up; }
if (lies) { float l = length(q); frame(l > 1e-6f ? q / l : vec3(0.0f, 1.0f, 0.0f)); float t = 6.2831853f * rnd((unsigned int)seed + 71u, id); vec3 x1 = x * cosf(t) + z * sinf(t); z = z * cosf(t) - x * sinf(t); x = x1; x = x * s; y = y * s; z = z * s; }
else if (pose == 0) { float l = length(q); frame(l > 1e-6f ? q / l : vec3(0.0f, 1.0f, 0.0f)); x = x * s; z = z * s; y = y * fmaxf(s, l * (float)shutter); }
else if (pose == 1) {
    float tw = 6.2831853f * (float)spin * (0.7f + 0.6f * rnd((unsigned int)seed + 6u, id)); float ph = 6.2831853f * rnd((unsigned int)seed + 5u, id); float t = tw * (float)time + ph; vec3 ax = normalize(vec3(rnd((unsigned int)seed + 72u, id), rnd((unsigned int)seed + 73u, id), rnd((unsigned int)seed + 74u, id)) * 2.0f - vec3(0.999f));
    // leaning over as it slips, and round its own axis
    frame(normalize(vec3(0.9f * cosf(t), 1.0f, -0.9f * sinf(0.83f * t + ph)) + ax * 0.35f)); float t2 = 0.6f * tw * (float)time + 2.0f * ph; vec3 x1 = x * cosf(t2) + z * sinf(t2); z = z * cosf(t2) - x * sinf(t2); x = x1 * s; z = z * s; y = y * s;
}
long long w = 12 * gid; ST(o, w, x.x); ST(o, w + 1, x.y); ST(o, w + 2, x.z); ST(o, w + 3, y.x); ST(o, w + 4, y.y); ST(o, w + 5, y.z); ST(o, w + 6, z.x); ST(o, w + 7, z.y); ST(o, w + 8, z.z); ST(o, w + 9, p.x); ST(o, w + 10, p.y); ST(o, w + 11, p.z);
` ) } . d n ) {} { ^ s }
    : ( Vec f32 ) w ( fl_download kit o * 12 . d n )
    : ( Slice f32 ) ws ( slice_from_vec [f32] w )
    : f32 no # f32 0.0
    : ~ i k 0
    ~ < k ( vec_len [f32] w ) {
        ? | | != ( slice_at [f32] ws + k 3 ) no != ( slice_at [f32] ws + k 4 ) no != ( slice_at [f32] ws + k 5 ) no { ( vec_extend_range [f32] . s at w k 12 ) } {}
        = k + k 12
    }
    ^ s
}

// Place and size of each, four numbers; the size is 0 where there is none.
@ drift_places Drift d → ( Vec f32 ) {
    : ( Vec f32 ) a ( fl_download . d kit . d a * 4 . d n )
    : ( Vec f32 ) b ( fl_download . d kit . d b * 4 . d n )
    : ~ i k 0
    ~ < k / ( vec_len [f32] b ) 4 { ? < # f ( vec_at [f32] b + * 4 k 3 ) -1.0e8 { ( vec_put [f32] a + * 4 k 3 # f32 0.0 ) } {} = k + k 1 }
    ^ a
}

// Velocity and age of each, four numbers.
@ drift_velocities Drift d → ( Vec f32 ) { ^ ( fl_download . d kit . d b * 4 . d n ) }

// A mesh for each kind, to be scattered: a drop, a flake of six arms, a bent leaf, a grain.
@ drift_shape Drift d → Part {
    : b flat ?? . d pose { Tumbling → T _ → F }
    ? flat {} { ^ ( shape_ico 0.5 1 ) }
    ? < . d large 0.02 {
        : ~ Part p ( part_new -1 )
        : i _m ( part_vertex p ( v3 0.0 0.05 0.0 ) ( v3 0.0 1.0 0.0 ) 0.5 0.5 )
        : ~ i k 0
        ~ < k 12 {
            : f a * 0.5235987755982988 # f k
            : f r ? == 0 % k 2 0.5 0.24
            : i _v ( part_vertex p ( v3 * r ( float_cos a ) 0.0 * r ( float_sin a ) ) ( v3 0.0 1.0 0.0 ) + 0.5 * r ( float_cos a ) + 0.5 * r ( float_sin a ) )
            = k + k 1
        }
        = k 0
        ~ < k 12 { ( part_tri p 0 + 1 % + k 1 12 + 1 k ) = k + k 1 }
        ^ p
    } {}
    // (as long as wide twice over, pointed at both ends, its sides and its tip bent up)
    ^ ( shape_grid 6 2 \ f u f v → V3 {
        : f w * 0.42 ( float_pow ( f_max 0.0 ( float_sin * PI ( float_pow u 0.8 ) ) ) 0.8 )
        : f s - * 2.0 v 1.0
        ^ ( v3 - u 0.5 + * 0.09 * s s * 0.22 * - u 0.4 - u 0.4 * 0.5 * w s )
    } )
}
