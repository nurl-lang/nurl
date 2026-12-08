// audio_sparkles.nu — Microphone-driven pixel fireworks.
//
// Reads the browser microphone through the `audio` FFI and paints
// particles on a pixel canvas whose count, colour and velocity track
// the sound:
//
//   audio_level      → brightness + number of new particles / frame
//   audio_peak_bin   → hue shift (dominant pitch)
//   audio_centroid   → vertical bias (bright sound → top)
//   audio_is_silent  → particles fall & fade (no new spawns)
//
// Build (in-browser): press Build then Run in the NURL playground.
// The browser will ask for microphone permission on first run.
//
// The program is wasm-only: all audio_* hooks are provided by the
// playground's JS shim (stdlib/ext/audio.nu → stdlib/audio_wasm.c). A
// native SDL2 back-end is *not* wired up for audio today, so running
// this via `nurl.sh` will link-fail with unresolved host imports.
//
// The particle pools and the framebuffer are Vecs, read with vec_at and
// written with vec_put: bounds-checked, no raw pointers, and every buffer
// frees itself (nothing is freed by hand).

$ `stdlib/core/vec.nu`
$ `stdlib/ext/canvas.nu`
$ `stdlib/ext/audio.nu`

: i W 480
: i H 270
: i FPS 60
: i MAX_PART 2000
: i FADE_MASK 16645629  // 0x00FDFDFD — keep 7/8 of each channel
: i ALPHA 4278190080  // 0xFF000000

// ─── RNG: the C standard's sample rand(), 0..32767 ────────────
: ~ i RNG 1

@ rand_next → i {
    = RNG & + * RNG 1103515245 12345 2147483647
    ^ % / RNG 65536 32768
}

// A Vec of `n` zeros.
@ zeros i n → ( Vec i ) {
    : ~ ( Vec i ) v ( vec_new [i] )
    ( vec_reserve [i] v n )
    : ~ i k 0
    ~ < k n { ( vec_push [i] v 0 ) = k + k 1 }
    ^ v
}

// Linear-congruential-ish scramble so `hue_from_bin` doesn't just
// produce rainbows; gives each dominant pitch a distinct colour.
@ hue_from_bin i bin → i {
    : i h + * bin 53 17
    ^ % h 360
}

// Convert hue 0..360 into a rough RGB value (sextant-based, no sat/val).
// Returns 0x00RRGGBB (alpha added by caller).
@ hue_rgb i hue → i {
    : i seg / hue 60
    : i f * % hue 60 4  // 0..236 within segment
    : i q - 255 f
    : ~ i r 0 : ~ i g 0 : ~ i b 0
    ? == seg 0 { = r 255 = g f = b 0 } {}
    ? == seg 1 { = r q = g 255 = b 0 } {}
    ? == seg 2 { = r 0 = g 255 = b f } {}
    ? == seg 3 { = r 0 = g q = b 255 } {}
    ? == seg 4 { = r f = g 0 = b 255 } {}
    ? == seg 5 { = r 255 = g 0 = b q } {}
    ^ | | * r 65536 * g 256 b
}

// Fade the whole framebuffer toward black for motion blur.
@ fade ( Vec i ) fb → v {
    : i total_px ( vec_len [i] fb )
    : ~ i px_idx 0
    ~ < px_idx total_px {
        : i old ( vec_at [i] fb px_idx )
        // Preserve 7/8 of each 8-bit channel → smooth exponential fade.
        : i kept & old FADE_MASK
        // Integer division by 8 is the moral equivalent of `kept >> 3`
        // for the unsigned channel bytes.
        : i faded - kept / kept 8  // approx *7/8
        ( vec_put [i] fb px_idx | ALPHA & faded 16777215 )
        = px_idx + px_idx 1
    }
}

// Spawn up to `count` new particles of colour `col` from the bottom
// centre, aimed at `bias_y`, their speed growing with the loudness `lvl`.
@ spawn ( Vec i ) px ( Vec i ) py ( Vec i ) pvx ( Vec i ) pvy ( Vec i ) pcol ( Vec i ) plife i count f lvl i col i bias_y → v {
    : ~ i s 0
    ~ < s count {
        // Find a free slot (plife == 0).
        : ~ i slot 0
        : ~ i found 0
        ~ & == 0 found < slot MAX_PART {
            ? == ( vec_at [i] plife slot ) 0 { = found 1 } { = slot + slot 1 }
        }
        ? == 0 found { = s count } {}  // pool full, stop spawning

        ? != 0 found {
            ( vec_put [i] px slot / W 2 )
            ( vec_put [i] py slot bias_y )
            // Velocity: random direction, magnitude ∝ loudness.
            : i speed + 100 # i * lvl 800.0
            : i ang % ( rand_next ) 360
            // Cheap sin/cos via table is overkill; approximate with
            // modulo-branches. Use rand again for variety.
            : i vx - % ( rand_next ) 400 200
            : i vy - % ( rand_next ) 400 200
            ( vec_put [i] pvx slot / * vx speed 200 )
            ( vec_put [i] pvy slot / * vy speed 200 )
            ( vec_put [i] pcol slot col )
            ( vec_put [i] plife slot + 60 % ( rand_next ) 60 )  // 60–120 frames
        } {}

        = s + s 1
    }
}

// Integrate and draw the live particles.
@ integrate ( Vec i ) px ( Vec i ) py ( Vec i ) pvx ( Vec i ) pvy ( Vec i ) pcol ( Vec i ) plife ( Vec i ) fb → v {
    : ~ i i 0
    ~ < i MAX_PART {
        ? != 0 ( vec_at [i] plife i ) {
            // Advance position (vx/vy are pixels/frame × 100).
            ( vec_put [i] px i + ( vec_at [i] px i ) / ( vec_at [i] pvx i ) 100 )
            ( vec_put [i] py i + ( vec_at [i] py i ) / ( vec_at [i] pvy i ) 100 )
            // Gravity (pulls down).
            ( vec_put [i] pvy i + ( vec_at [i] pvy i ) 4 )
            // Decay life.
            ( vec_put [i] plife i - ( vec_at [i] plife i ) 1 )

            : i xx ( vec_at [i] px i )
            : i yy ( vec_at [i] py i )
            ? & & >= xx 0 < xx W & >= yy 0 < yy H {
                ( vec_put [i] fb + * yy W xx ( vec_at [i] pcol i ) )
            } { ( vec_put [i] plife i 0 ) }
        } {}
        = i + i 1
    }
}

@ main → i {
    // Particle pools: parallel i64 arrays. Positions are in framebuffer
    // coords. vx/vy are pixels/frame × 100 (fixed-point Q8-ish). A slot
    // whose life counter is 0 is free.
    : ( Vec i ) px ( zeros MAX_PART )
    : ( Vec i ) py ( zeros MAX_PART )
    : ( Vec i ) pvx ( zeros MAX_PART )
    : ( Vec i ) pvy ( zeros MAX_PART )
    : ( Vec i ) pcol ( zeros MAX_PART )
    : ( Vec i ) plife ( zeros MAX_PART )

    : ( Vec i ) fb ( canvas_open W H )
    : i frame_ms / 1000 FPS

    ~ ! ( canvas_should_close ) {

        // ── 1. Fade the whole framebuffer toward black for motion blur.
        ( fade fb )

        // ── 2. Sample microphone.
        : b ready ( audio_ready )
        : f lvl ? ready ( audio_level ) 0.0
        : i peak ? ready ( audio_peak_bin ) 0
        : f cen ? ready ( audio_centroid ) 0.0
        : b silent ( audio_is_silent 2 )

        // ── 3. Spawn up to N new particles proportional to loudness.
        //      lvl is 0..1; typical speech/music peaks around 0.2–0.5.
        : ~ i spawn_cnt # i * lvl 300.0
        ? silent { = spawn_cnt 0 } {}

        : i hue ( hue_from_bin peak )
        : i col | ALPHA ( hue_rgb hue )

        // cen is in Hz; map a rough 50–8000 Hz range to vertical bias
        // 0 (top) .. H (bottom). Bright pitches aim up.
        : i cen_i # i cen
        : ~ i bias_y - H / * cen_i H 8000
        ? < bias_y 0 { = bias_y 0 } {}
        ? >= bias_y H { = bias_y - H 1 } {}

        ( spawn px py pvx pvy pcol plife spawn_cnt lvl col bias_y )

        // ── 4. Integrate and draw existing particles.
        ( integrate px py pvx pvy pcol plife fb )

        ( canvas_present fb )
        ( canvas_sleep frame_ms )
    }

    ( canvas_close )
    ^ 0
}
