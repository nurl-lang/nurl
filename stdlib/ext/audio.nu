// stdlib/ext/audio.nu — what the microphone hears, frame by frame.
//
// Synchronous pollers of the host's analyser (in the playground a Web
// Audio AnalyserNode fed by the microphone; stdlib/audio_wasm.c forwards
// to it). Each answers for the most recent analysed frame, and 0 (or -1
// where noted) while the microphone permission is still pending. wasm
// only: there is no native back-end, so a native build of a program that
// calls these fails to link.
//
//   ( audio_level )             → f   RMS amplitude, 0.0 .. 1.0
//   ( audio_bin i k )           → f   magnitude of frequency bin k, 0.0 .. 1.0
//                                     (0 when k is out of range)
//   ( audio_bin_count )         → i   number of frequency bins
//   ( audio_peak_bin )          → i   the loudest bin, -1 before any data
//   ( audio_centroid )          → f   spectral centroid in Hz, -1 before any data
//   ( audio_freq_of i k )       → f   centre frequency of bin k in Hz
//   ( audio_sample_rate )       → f   the host's sample rate in Hz
//   ( audio_is_silent i pct )   → b   RMS below pct % of full scale
//   ( audio_ready )             → b   permission granted and a frame analysed
//
// Sound OUTPUT is stdlib/ext/audio_out.nu: a program that only plays
// sound does not ask the user for the microphone.

// ── The host (stdlib/audio_wasm.c) ──────────────────────────────────

& `audio` @ nurl_audio_level → f

& `audio` @ nurl_audio_bin i k → f

& `audio` @ nurl_audio_bin_count → i

& `audio` @ nurl_audio_peak_bin → i

& `audio` @ nurl_audio_centroid → f

& `audio` @ nurl_audio_freq_of i k → f

& `audio` @ nurl_audio_sample_rate → f

& `audio` @ nurl_audio_is_silent i pct → i

& `audio` @ nurl_audio_ready → i

// ── The program's side ──────────────────────────────────────────────

@ audio_level → f { ^ ( nurl_audio_level ) }

@ audio_bin i k → f { ^ ( nurl_audio_bin k ) }

@ audio_bin_count → i { ^ ( nurl_audio_bin_count ) }

@ audio_peak_bin → i { ^ ( nurl_audio_peak_bin ) }

@ audio_centroid → f { ^ ( nurl_audio_centroid ) }

@ audio_freq_of i k → f { ^ ( nurl_audio_freq_of k ) }

@ audio_sample_rate → f { ^ ( nurl_audio_sample_rate ) }

@ audio_is_silent i pct → b { ^ != 0 ( nurl_audio_is_silent pct ) }

@ audio_ready → b { ^ != 0 ( nurl_audio_ready ) }
