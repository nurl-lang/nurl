// pttvoice/audio.nu — ALSA capture/playback for 48 kHz mono signed-16 PCM, the
// raw audio the Opus codec consumes/produces. Thin FFI over snd_pcm_*; every
// op is a no-op (or silence) when there is no device, so a host with no sound
// device (CI, a headless server) still runs the app — it just hears/sends
// silence. The app substitutes a synth source there.
//
// Self-contained for the future standalone project; nurl.sh auto-links
// -lasound when these symbols appear.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

// ── ALSA FFI ─────────────────────────────────────────────────────
// snd_pcm_open's first arg is snd_pcm_t** (out); name is a C string; format/
// access are enums; writei/readi take a frame count and return frames or -errno.
// A C `int` is an i32 here: its errors are negative, and only the low half of
// the register that carries it is defined. A frame count is a C `long`.
& `asound` @ snd_pcm_open *u pcmp s name i32 stream i32 mode → i32

& `asound` @ snd_pcm_set_params *u pcm i32 format i32 access i32 channels i32 rate i32 soft_resample i32 latency → i32

& `asound` @ snd_pcm_writei *u pcm *u buffer i size → i

& `asound` @ snd_pcm_readi *u pcm *u buffer i size → i

& `asound` @ snd_pcm_recover *u pcm i32 err i32 silent → i32

& `asound` @ snd_pcm_drain *u pcm → i32

& `asound` @ snd_pcm_close *u pcm → i32

@ __snd_stream_playback → i { ^ 0 }

@ __snd_stream_capture → i { ^ 1 }

@ __snd_format_s16_le → i { ^ 2 }  // SND_PCM_FORMAT_S16_LE
@ __snd_access_rw_inter → i { ^ 3 }  // SND_PCM_ACCESS_RW_INTERLEAVED
@ audio_rate → i { ^ 48000 }

@ audio_channels → i { ^ 1 }

// An open sound device, drained and closed with its owner. `ok` is F where
// there is none (headless).
: AudioPcm { * u pcm b ok }

% Drop AudioPcm {
    // SAFETY: `pcm` is open while `ok` holds: only __aud_open makes an
    // AudioPcm, and it has one owner.
    unsafe @ drop AudioPcm self → v {
        ? . self ok { ( snd_pcm_drain . self pcm ) ( snd_pcm_close . self pcm ) } {}
    }
}

// SAFETY: snd_pcm_open writes one pointer, the size of `hp`, and only where it
// answers 0 is it a handle.
unsafe @ __aud_open i stream → AudioPcm {
    : ( Vec i ) hp ( vec_zeroed [i] 1 )
    : i rc # i ( snd_pcm_open # *u ( vec_data [i] hp ) `default` # i32 stream # i32 0 )
    : *u pcm # *u ( vec_at [i] hp 0 )
    ? | < rc 0 == # i pcm 0 { ^ @ AudioPcm { # *u 0 F } } {}
    // 100 ms target latency, soft-resample on
    : i set # i ( snd_pcm_set_params pcm # i32 ( __snd_format_s16_le ) # i32 ( __snd_access_rw_inter ) # i32 ( audio_channels ) # i32 ( audio_rate ) # i32 1 # i32 100000 )
    ? < set 0 {
        ( snd_pcm_close pcm )
        ^ @ AudioPcm { # *u 0 F }
    } {}
    ^ @ AudioPcm { pcm T }
}

// Open the default playback / capture device; `ok` is F if none (headless).
@ audio_play_open → AudioPcm { ^ ( __aud_open ( __snd_stream_playback ) ) }

@ audio_capture_open → AudioPcm { ^ ( __aud_open ( __snd_stream_capture ) ) }

// Play one PCM frame (Vec u of LE int16). No-op without a device.
// SAFETY: a frame is one sample of two bytes (audio_channels, S16), so
// snd_pcm_writei reads 2 * frames bytes, no more than `frame` holds.
unsafe @ audio_play AudioPcm out ( Vec u ) frame → v {
    : i frames / ( vec_len [u] frame ) 2
    ? | ! . out ok == frames 0 { ^ v } {}
    : i n ( snd_pcm_writei . out pcm ( vec_data [u] frame ) frames )
    ? < n 0 { ( snd_pcm_recover . out pcm # i32 n # i32 1 ) } {}
}

// Capture up to `frames` samples (at most a second) → PCM (Vec u, two bytes a
// sample). Empty without a device (the app fills synth audio in that case) and
// on a failed read.
// SAFETY: snd_pcm_readi writes at most `want` frames of two bytes, the size of
// `buf`.
unsafe @ audio_capture AudioPcm in i frames → ( Vec u ) {
    ? | ! . in ok <= frames 0 { ^ ( vec_new [u] ) } {}
    : i want ? > frames ( audio_rate ) ( audio_rate ) frames
    : ( Vec u ) buf ( vec_zeroed [u] * want 2 )
    : i n ( snd_pcm_readi . in pcm ( vec_data [u] buf ) want )
    ? < n 0 { ( snd_pcm_recover . in pcm # i32 n # i32 1 ) } {}
    ( vec_truncate [u] buf ? > n 0 * n 2 0 )
    ^ buf
}
