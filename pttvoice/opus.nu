// pttvoice/opus.nu — minimal libopus binding for the PTT voice app. Mono VoIP
// at 48 kHz, 20 ms frames (960 samples). PCM is carried as a (Vec u) of
// little-endian signed 16-bit samples; an encoded frame is an opaque (Vec u).
//
// This folder is self-contained so it can move to its own project later; it
// FFIs libopus directly (nurl.sh auto-links -lopus when these symbols appear).

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

// ── libopus FFI ──────────────────────────────────────────────────
// int* error / opus_int16* pcm / unsigned char* data are all passed as raw
// buffer pointers (*u); opus reads them at the right width. A C `int` is an
// i32 here: its errors are negative, and only the low half of the register
// that carries it is defined.
& `opus` @ opus_encoder_create i32 Fs i32 channels i32 application *u error → *u

& `opus` @ opus_encoder_destroy *u st → v

& `opus` @ opus_encode *u st *u pcm i32 frame_size *u data i32 max_data_bytes → i32

& `opus` @ opus_decoder_create i32 Fs i32 channels *u error → *u

& `opus` @ opus_decoder_destroy *u st → v

& `opus` @ opus_decode *u st *u data i32 len *u pcm i32 frame_size i32 decode_fec → i32

@ opus_rate → i { ^ 48000 }  // VoIP sample rate (Hz)
@ opus_channels → i { ^ 1 }  // mono
@ opus_frame_samples → i { ^ 960 }  // 20 ms @ 48 kHz
@ __opus_app_voip → i { ^ 2048 }  // OPUS_APPLICATION_VOIP
@ __opus_max_packet → i { ^ 4000 }  // generous per-frame ceiling

// ── encoder ──────────────────────────────────────────────────────

// A libopus encoder, destroyed with its owner. `ok` is F where libopus gave
// none; encoding with it answers an empty packet.
: OpusEnc { * u st b ok }

// SAFETY: `st` is what opus_encoder_create returned, or null: only
// opus_enc_new makes an OpusEnc, and it has one owner.
% Drop OpusEnc { unsafe @ drop OpusEnc self → v { ? . self ok { ( opus_encoder_destroy . self st ) } {} } }

// SAFETY: a null `error` is allowed (opus.h), so nothing is written here.
unsafe @ opus_enc_new → OpusEnc {
    : *u st ( opus_encoder_create # i32 ( opus_rate ) # i32 ( opus_channels ) # i32 ( __opus_app_voip ) # *u 0 )
    ^ @ OpusEnc { st != # i st 0 }
}

// Encode one frame of PCM (2*frame_samples bytes) → opaque packet bytes.
// Empty (Vec u) on failure, and for less PCM than a frame.
// SAFETY: opus_encode reads a whole frame of samples, whose length is checked
// first, and writes at most __opus_max_packet bytes, the size of `out`.
unsafe @ opus_encode_frame OpusEnc enc ( Vec u ) pcm → ( Vec u ) {
    ? | ! . enc ok < ( vec_len [u] pcm ) * 2 ( opus_frame_samples ) { ^ ( vec_new [u] ) } {}
    : ( Vec u ) out ( vec_zeroed [u] ( __opus_max_packet ) )
    : i n # i ( opus_encode . enc st ( vec_data [u] pcm ) # i32 ( opus_frame_samples ) ( vec_data [u] out ) # i32 ( __opus_max_packet ) )
    ( vec_truncate [u] out ? > n 0 n 0 )
    ^ out
}

// ── decoder ──────────────────────────────────────────────────────

// A libopus decoder, destroyed with its owner. `ok` is F where libopus gave
// none; decoding with it answers no samples.
: OpusDec { * u st b ok }

// SAFETY: `st` is what opus_decoder_create returned, or null: only
// opus_dec_new makes an OpusDec, and it has one owner.
% Drop OpusDec { unsafe @ drop OpusDec self → v { ? . self ok { ( opus_decoder_destroy . self st ) } {} } }

// SAFETY: a null `error` is allowed (opus.h), so nothing is written here.
unsafe @ opus_dec_new → OpusDec {
    : *u st ( opus_decoder_create # i32 ( opus_rate ) # i32 ( opus_channels ) # *u 0 )
    ^ @ OpusDec { st != # i st 0 }
}

// Decode one packet → PCM (2*samples bytes). Empty (Vec u) on failure, and
// for an empty or an oversized packet.
// SAFETY: opus_decode reads `len` bytes, which is the packet's own length
// (small enough for an i32), and writes at most `fs` samples, the size of `pcm`.
unsafe @ opus_decode_frame OpusDec dec ( Vec u ) packet → ( Vec u ) {
    : i fs ( opus_frame_samples )
    : i len ( vec_len [u] packet )
    ? | ! . dec ok | == len 0 > len 65536 { ^ ( vec_new [u] ) } {}
    : ( Vec u ) pcm ( vec_zeroed [u] * fs 2 )
    : i ns # i ( opus_decode . dec st ( vec_data [u] packet ) # i32 len ( vec_data [u] pcm ) # i32 fs # i32 0 )
    ( vec_truncate [u] pcm ? > ns 0 * ns 2 0 )
    ^ pcm
}

// ── PCM helpers (signed 16-bit LE in a Vec u) ────────────────────
// push one signed sample (two's-complement, no shift ops needed)
@ pcm_push ( Vec u ) buf i sample → v {
    : i vm & sample 0xffff
    ( vec_push [u] buf # u % vm 256 )
    ( vec_push [u] buf # u / vm 256 )
}
// read sample k (signed) from a PCM buffer
@ pcm_get ( Vec u ) buf i k → i {
    : i lo ?? ( vec_get [u] buf * k 2 ) { T x → # i x F → 0 }
    : i hi ?? ( vec_get [u] buf + * k 2 1 ) { T x → # i x F → 0 }
    : i v + lo * hi 256
    ^ ? >= v 32768 - v 65536 v
}

@ pcm_samples ( Vec u ) buf → i { ^ / ( vec_len [u] buf ) 2 }
// total absolute energy (0 for silence) — used by tests
@ pcm_energy ( Vec u ) buf → i {
    : i n ( pcm_samples buf )
    : ~ i e 0 : ~ i k 0
    ~ < k n { : i v ( pcm_get buf k ) = e + e ? < v 0 - 0 v v = k + k 1 }
    ^ e
}
