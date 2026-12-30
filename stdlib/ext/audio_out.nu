// stdlib/ext/audio_out.nu — play sound: hand the host blocks of samples.
//
//   ( audio_out_open i rate i ch )        → v   optional: the sample rate
//                                               (default 48000)
//   ( audio_out_push ( Vec i ) samples )  → v   queue every sample of the Vec
//
// A sample is packed stereo in one i64: the low 16 bits are the left
// channel, the next 16 the right, both signed 16-bit. The host copies a
// pushed block into its own queue (in the playground a 1-second ring a
// Web Audio node drains; a full ring drops the rest of the block), so the
// Vec is the program's again as soon as the call returns. wasm only: the
// playground provides the sink; a native build of a program that calls
// these fails to link.
//
// Microphone input is stdlib/ext/audio.nu.

$ `stdlib/core/vec.nu`

// ── The host (the playground's "env" imports) ───────────────────────

& `audio` @ nurl_audio_out_push in *i buf i n → v

& `audio` @ nurl_audio_out_open i rate i ch → v

// ── The program's side ──────────────────────────────────────────────

// SAFETY: the one place the samples' address leaves NURL. Sound because the host
// only reads, only `vec_len` samples from the start of the Vec's own
// buffer, and only during this call (it copies them into its queue and
// keeps no pointer), while `samples` is borrowed for the whole call, so
// the buffer can neither move nor be released under the read.
unsafe @ audio_out_push ( Vec i ) samples → v {
    ( nurl_audio_out_push ( vec_data [i] samples ) ( vec_len [i] samples ) )
}

@ audio_out_open i rate i ch → v { ( nurl_audio_out_open rate ch ) }
