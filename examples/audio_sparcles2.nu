// audio_sparcles2.nu — a variant of audio_sparkles.nu: a bigger particle
// pool, more spawns per frame, and a spray that fans out along the top.
//
// wasm-only, like audio_sparkles.nu: the audio_* hooks come from the
// playground (stdlib/ext/audio.nu → stdlib/audio_wasm.c).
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
: i MAX_PART 4000
: i FADE_MASK 16645629  // 0x00FDFDFD – keep 7/8 of each channel
: i ALPHA 4278190080  // 0xFF000000 – opaque alpha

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

// Linear‑congruential scramble – gives each pitch a distinct hue.
@ hue_from_bin i bin → i {
    : i h + * bin 53 17
    ^ % h 360
}

// Convert hue (0‑360) to a rough RGB value (0x00RRGGBB).
@ hue_rgb i hue → i {
    : i seg / hue 60
    : i f * % hue 60 4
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

// Fade the whole framebuffer toward black (motion‑blur effect).
@ fade_frame ( Vec i ) fb → v {
    : i total_px ( vec_len [i] fb )
    : ~ i i 0
    ~ < i total_px {
        : i old ( vec_at [i] fb i )
        : i kept & old FADE_MASK
        : i faded - kept / kept 8
        ( vec_put [i] fb i | ALPHA & faded 16777215 )
        = i + i 1
    }
}

// Spawn up to `count` particles of colour `col`, aimed at `bias_y`, their
// speed growing with the loudness `lvl`.
@ spawn ( Vec i ) px ( Vec i ) py ( Vec i ) pvx ( Vec i ) pvy ( Vec i ) pcol ( Vec i ) plife i count f lvl i col i bias_y → v {
    : ~ i s 0
    ~ < s count {
        // Find a free slot (plife == 0).
        : ~ i slot 0
        : ~ i found 0
        ~ & == 0 found < slot MAX_PART {
            ? == ( vec_at [i] plife slot ) 0 { = found 1 } { = slot + slot 1 }
        }
        // If the pool is full, abort further spawns.
        ? == 0 found { = s count } {}

        ? != 0 found {
            ( vec_put [i] px slot / slot 2 )
            ( vec_put [i] py slot bias_y )
            : i speed + 100 # i * lvl 800.0
            : i vx - % ( rand_next ) 400 200
            : i vy - % ( rand_next ) 400 200
            ( vec_put [i] pvx slot / * vx speed 200 )
            ( vec_put [i] pvy slot / * vy speed 200 )
            ( vec_put [i] pcol slot col )
            ( vec_put [i] plife slot + 60 % ( rand_next ) 60 )  // life 60‑120 frames
        } {}
        = s + s 1
    }
}

// Update and draw the live particles.
@ integrate ( Vec i ) px ( Vec i ) py ( Vec i ) pvx ( Vec i ) pvy ( Vec i ) pcol ( Vec i ) plife ( Vec i ) fb → v {
    : ~ i i 0
    ~ < i MAX_PART {
        ? != 0 ( vec_at [i] plife i ) {
            // Advance position (fixed‑point Q8).
            ( vec_put [i] px i + ( vec_at [i] px i ) / ( vec_at [i] pvx i ) 100 )
            ( vec_put [i] py i + ( vec_at [i] py i ) / ( vec_at [i] pvy i ) 100 )
            // Simple gravity.
            ( vec_put [i] pvy i + ( vec_at [i] pvy i ) 4 )
            // Age.
            ( vec_put [i] plife i - ( vec_at [i] plife i ) 1 )

            // Draw if inside the canvas.
            : i x ( vec_at [i] px i )
            : i y ( vec_at [i] py i )
            : i col ( vec_at [i] pcol i )
            ? & >= x 0 < x W {
                ? & >= y 0 < y H {
                    ( vec_put [i] fb + * y W x col )
                } {}
            } {}
            // Kill particles that wander off‑screen. Four conditions,
            // so three `&` — with two, the y test was consumed as the
            // bare then-value and the kill ran as an unconditional
            // statement, culling every particle on every frame.
            ? & & & >= x 0 < x W >= y 0 < y H {} { ( vec_put [i] plife i 0 ) }
        } {}
        = i + i 1
    }
}

// --------------------------------------------------------------------
//  Main program – microphone‑driven pixel fireworks
// --------------------------------------------------------------------
@ main → i {
    // Particle pools (parallel i64 arrays); a life counter of 0 is a
    // free slot.
    : ( Vec i ) px ( zeros MAX_PART )
    : ( Vec i ) py ( zeros MAX_PART )
    : ( Vec i ) pvx ( zeros MAX_PART )
    : ( Vec i ) pvy ( zeros MAX_PART )
    : ( Vec i ) pcol ( zeros MAX_PART )
    : ( Vec i ) plife ( zeros MAX_PART )

    // Open a canvas.
    : ( Vec i ) fb ( canvas_open W H )
    : i frame_ms / 1000 FPS

    // Main render loop – run while the window stays open.
    ~ ! ( canvas_should_close ) {
        // 1️⃣  Fade previous frame (motion blur).
        ( fade_frame fb )

        // 2️⃣  Sample audio – guarded by audio_ready.
        : b ready ( audio_ready )
        : f lvl ? ready ( audio_level ) 0.0
        : i peak ? ready ( audio_peak_bin ) 0
        : f cen ? ready ( audio_centroid ) 0.0
        : b silent ( audio_is_silent 2 )

        // 3️⃣  Spawn new particles proportional to loudness.
        : ~ i spawn_cnt # i * lvl 500.0
        ? silent { = spawn_cnt 0 } {}

        // Colour based on dominant pitch.
        : i hue ( hue_from_bin peak )
        : i col | ALPHA ( hue_rgb hue )

        // 4️⃣  Vertical bias from centroid (bright sound → top).
        : i cen_i # i cen
        : ~ i bias_y - H / * cen_i H 8000
        ? < bias_y 0 { = bias_y 0 } {}
        ? >= bias_y H { = bias_y - H 1 } {}

        // 5️⃣  Spawn particles.
        ( spawn px py pvx pvy pcol plife spawn_cnt lvl col bias_y )

        // 6️⃣  Update and draw existing particles.
        ( integrate px py pvx pvy pcol plife fb )

        // 7️⃣  Present the frame and sleep.
        ( canvas_present fb )
        ( canvas_sleep frame_ms )
    }

    // Cleanup.
    ( canvas_close )
    ^ 0
}
