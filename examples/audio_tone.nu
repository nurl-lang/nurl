// examples/audio_tone.nu — chiptune square-wave melody + oscilloscope.
//
// Demonstrates AUDIO OUTPUT in the NURL playground's WebAssembly runner.
// Each frame we synthesize a block of PCM into a Vec and hand it to the
// browser's Web Audio sink (stdlib/ext/audio_out.nu), while drawing the
// waveform on the canvas (stdlib/ext/canvas.nu). Press Build, then Run.
//
// Audio format: packed-stereo i64 samples — low 16 bits = left, high 16
// bits = right (both signed 16-bit) — pushed at 48 kHz.
//
// The sample blocks and the framebuffer are Vecs written with vec_put:
// bounds-checked, no raw pointers, and every buffer frees itself.

$ `stdlib/core/vec.nu`
$ `stdlib/ext/canvas.nu`
$ `stdlib/ext/audio_out.nu`

: i W 320
: i H 140
: i SPF 800  // samples per frame (≈ 48000 / 60)

// A one-octave major scale (C4..C5), in Hz.
@ note_freq i n → i {
    ?? n {
        0 → ^ 262 1 → ^ 294 2 → ^ 330 3 → ^ 349
        4 → ^ 392 5 → ^ 440 6 → ^ 494 7 → ^ 523
        _ → ^ 440
    }
}

// A Vec of `n` zeros.
@ zeros i n → ( Vec i ) {
    : ~ ( Vec i ) v ( vec_new [i] )
    ( vec_reserve [i] v n )
    : ~ i k 0
    ~ < k n { ( vec_push [i] v 0 ) = k + k 1 }
    ^ v
}

// Draw: clear, then plot the waveform held in `scope`.
@ draw ( Vec i ) fb ( Vec i ) scope → v {
    : i tot * W H
    : ~ i p 0
    ~ < p tot { ( vec_put [i] fb p 0xFF101418 ) = p + p 1 }

    : ~ i x 0
    ~ < x W {
        : i si / * x SPF W
        : i s ( vec_at [i] scope si )
        : ~ i y + / H 2 / * s / H 2 32768
        ? < y 0 { = y 0 } {}
        ? >= y H { = y - H 1 } {}
        ( vec_put [i] fb + * y W x 0xFF33FF66 )
        = x + x 1
    }
}

@ main → i {
    : ( Vec i ) fb ( canvas_open W H )
    : ( Vec i ) sbuf ( zeros SPF )  // packed samples handed to audio
    : ( Vec i ) scope ( zeros SPF )  // raw signed samples for the scope
    : i rate 48000
    : i amp 5000  // square-wave amplitude (modest)

    : ~ i phase 0
    : ~ i note 0
    : ~ i frame 0

    ~ ! ( canvas_should_close ) {
        : i freq ( note_freq note )
        : i period / rate freq
        : i half / period 2

        // ── synthesize one frame of a square wave ──
        : ~ i i 0
        ~ < i SPF {
            : i ph % phase period
            : i s ? < ph half amp - 0 amp
            ( vec_put [i] scope i s )
            ( vec_put [i] sbuf i | & s 0xFFFF << & s 0xFFFF 16 )
            = phase + phase 1
            = i + i 1
        }
        ( audio_out_push sbuf )

        ( draw fb scope )

        ( canvas_present fb )
        ( canvas_sleep 16 )

        = frame + frame 1
        ? >= frame 28 { = frame 0 = note % + note 1 8 } {}  // next note ≈ 0.47 s
    }
    ^ 0
}
