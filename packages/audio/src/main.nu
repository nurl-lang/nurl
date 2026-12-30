// packages/audio/src/main.nu — the CLI.
//
//   audio info <file.wav>                 rate, channels, bits, duration
//   audio mel <file.wav> -o mel.f32       whisper log-mel (80 × 3000), raw f32 LE
//   audio resample <in.wav> <out.wav> --rate 16000
//   audio tone <out.wav> --rate 16000     a known signal, for tests
//   audio vad <file.wav>                  where the speech is (and how much is not)
//   audio mp3 <in.wav> <out.mp3> --bitrate 128    MPEG-1/2 Layer III
//   audio aac <in.wav> <out.aac> --bitrate 160    AAC-LC, with ADTS headers

$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/args.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/float.nu`
$ `stdlib/std/floatbits.nu`
$ `wav.nu`
$ `mel.nu`
$ `resample.nu`
$ `vad.nu`
$ `mp3.nu`
$ `aac.nu`

@ __say String m → v {
    ( nurl_print ( string_data m ) )
    ( nurl_print `\n` )
}

// f32 little-endian bytes of a float vector — how a spectrogram leaves this
// program and reaches numpy (or a GPU).
@ __write_f32 s path ( Vec f ) v → i {
    : ( Vec u ) d ( vec_with_cap [u] * 4 ( vec_len [f] v ) )
    : ~ i k 0
    ~ < k ( vec_len [f] v ) {
        ?? ( vec_get [f] v k ) {
            T x → { ( bytes_push_u32_le d # u32 ( f32_to_bits # f32 x ) ) }
            F → {}
        }
        = k + k 1
    }
    : ~ i rc 0
    ?? ( write_file_bytes path d ) {
        T _ → {}
        F _ → {
            ( nurl_eprintln `audio: cannot write output` )
            = rc 1
        }
    }
    ^ rc
}

// A whole recording as a bare .aac: every access unit behind a header.
@ __aac_file Wav w i kbps → !( Vec u ) String {
    : ~ AacEncoder e \ ( aac_encoder . w rate . w channels kbps )
    : ( Vec u ) units ( vec_new [u] )
    : ( Vec i32 ) sizes ( vec_new [i32] )
    ( aac_push e . w samples units sizes )
    ( aac_finish e units sizes )
    : ( Vec u ) out ( vec_with_cap [u] + ( vec_len [u] units ) * 7 ( vec_len [i32] sizes ) )
    : ~ i at 0
    ~ one sizes {
        ( bytes_extend_bytes out ( aac_adts e # i one ) )
        ( vec_extend_range [u] out units at # i one )
        = at + at # i one
    }
    ^ @ !( Vec u ) String { T out }
}

@ main → i {
    : ArgParser p ( args_new `audio` `Read WAV audio, resample it, and compute the log-mel spectrogram speech models eat.` )
    ( args_opt p `output` 111 `FILE` `for mel: write the f32-LE spectrogram here` )
    ( args_opt p `rate` 0 `HZ` `for resample/tone: the target sample rate (default 16000)` )
    ( args_opt p `seconds` 0 `S` `for tone: length in seconds (default 1)` )
    ( args_opt p `mels` 0 `N` `for mel: how many mel bands (default 80; whisper large-v3 wants 128)` )
    ( args_opt p `bitrate` 0 `KBPS` `for mp3 (default 128) and aac (default 80 a channel): kbit/s` )
    ( args_flag p `vocos` 0 `for mel: the vocos/torchaudio mel (24 kHz, 1024/256, HTK, magnitude) instead of whisper's` )
    ( args_flag p `help` 104 `show this help` )
    ? ( args_parse_argv p ) {} {
        ( nurl_eprintln ( args_error p ) )
        ^ 2
    }
    ? ( args_present p `help` ) {
        : String u ( args_usage p )
        ( nurl_print ( string_data u ) )
        ( nurl_print `\ncommands:\n  info <file.wav>\n  mel <file.wav> -o mel.f32\n  resample <in.wav> <out.wav> --rate 16000\n  mp3 <in.wav> <out.mp3> [--bitrate 128]\n  aac <in.wav> <out.aac> [--bitrate 160]\n  vad <file.wav>\n  tone <out.wav> [--rate N] [--seconds S]\n` )
        ^ 0
    } {}
    ? < ( args_positional_count p ) 2 {
        ( nurl_eprintln `usage: audio <info|mel|resample|vad|mp3|aac|tone> <file> … (audio --help)` )
        ^ 2
    } {}
    : ( Vec String ) pos ( args_positionals p )
    : ~ s cmd ``
    ?? ( vec_get [String] pos 0 ) { T c → { = cmd ( string_data c ) } F → {} }
    : ~ s path ``
    ?? ( vec_get [String] pos 1 ) { T c → { = path ( string_data c ) } F → {} }
    : ~ s path2 ``
    ? >= ( args_positional_count p ) 3 {
        ?? ( vec_get [String] pos 2 ) { T c → { = path2 ( string_data c ) } F → {} }
    } {}
    : ~ i want_rate 16000
    : String srate ( args_value_or p `rate` `16000` )
    ?? ( string_to_int srate ) { T v → { = want_rate v } F _ → {} }

    // `tone` writes a file rather than reading one
    ? ( nurl_str_eq cmd `tone` ) {
        : ~ i secs 1
        : String ssecs ( args_value_or p `seconds` `1` )
        ?? ( string_to_int ssecs ) { T v → { = secs v } F _ → {} }
        : i n * want_rate secs
        : ( Vec f ) x ( vec_with_cap [f] n )
        : ~ i k 0
        ~ < k n {
            // 440 Hz + 1 kHz, so a spectrogram has something to show
            : f t / # f k # f want_rate
            ( vec_push [f] x + * 0.5 ( sin * * 2.0 3.14159265358979323846 * 440.0 t )
            * 0.25 ( sin * * 2.0 3.14159265358979323846 * 1000.0 t ) )
            = k + k 1
        }
        : ~ i rc 0
        ?? ( wav_write path x want_rate 1 ) {
            T _ → {}
            F e → {
                ( nurl_eprintln ( string_data e ) )
                = rc 1
            }
        }
        ^ rc
    } {}

    ?? ( wav_read path ) {
        T w → {
            : ~ i rc 0
            ? ( nurl_str_eq cmd `info` ) {
                : i frames / ( vec_len [f] . w samples ) . w channels
                : String m ( string_from `wav — ` )
                ( string_push_int m . w rate )
                ( string_push_str m ` Hz, ` )
                ( string_push_int m . w channels )
                ( string_push_str m ` ch, ` )
                ( string_push_int m . w bits )
                ( string_push_str m ` bit, ` )
                ( string_push_int m frames )
                ( string_push_str m ` frames (` )
                ( string_push_float m / # f frames # f . w rate )
                ( string_push_str m ` s)` )
                ( __say m )
            } {}
            // The vocos/torchaudio mel — the one F5-TTS and every
            // vocos-family vocoder reads: HTK scale, unnormalised triangles,
            // magnitude rather than power, natural log clamped at 1e-5, at
            // 24 kHz with n_fft 1024 and hop 256, and no frame dropped.
            ? & != 0 ( nurl_str_eq cmd `mel` ) ( args_present p `vocos` ) {
                : ~ i nmel 100
                : String smel ( args_value_or p `mels` `100` )
                ?? ( string_to_int smel ) { T v → { = nmel v } F _ → {} }
                : ( Vec f ) mono ( wav_mono w )
                : ( Vec f ) at24 ( resample mono . w rate 24000 )
                : ( Vec f ) mel ( log_mel_vocos at24 1024 256 nmel 24000 )
                : String o ( args_value_or p `output` `mel.f32` )
                = rc ( __write_f32 ( string_data o ) mel )
                : String m ( string_from `mel (vocos) — ` )
                ( string_push_int m / ( vec_len [f] mel ) nmel )
                ( string_push_str m ` frames x ` )
                ( string_push_int m nmel )
                ( string_push_str m ` mels → ` )
                ( string_push_str m ( string_data o ) )
                ( __say m )
                ^ rc
            } {}
            ? ( nurl_str_eq cmd `mel` ) {
                : ~ i nmel 80
                : String smel ( args_value_or p `mels` `80` )
                ?? ( string_to_int smel ) { T v → { = nmel v } F _ → {} }
                : ( Vec f ) mono ( wav_mono w )
                : ( Vec f ) at16 ( resample mono . w rate 16000 )
                // whisper always feeds its encoder exactly 30 s
                : ( Vec f ) mel ( log_mel_whisper_padded at16 480000 400 160 nmel 16000 )
                : String o ( args_value_or p `output` `mel.f32` )
                = rc ( __write_f32 ( string_data o ) mel )
                : String m ( string_from `mel — ` )
                ( string_push_int m / ( vec_len [f] mel ) nmel )
                ( string_push_str m ` frames x ` )
                ( string_push_int m nmel )
                ( string_push_str m ` mels → ` )
                ( string_push_str m ( string_data o ) )
                ( __say m )
            } {}
            ? ( nurl_str_eq cmd `vad` ) {
                : ( Vec f ) mono ( wav_mono w )
                : ( Vec f ) at16 ( resample mono . w rate 16000 )
                : ( Vec VadSeg ) segs ( vad_segments at16 16000 ( vad_default_opts ) )
                : i total ( vec_len [f] at16 )
                : i voiced ( vad_voiced_samples segs )
                : ~ i k 0
                ~ < k ( vec_len [VadSeg] segs ) {
                    ?? ( vec_get [VadSeg] segs k ) {
                        T sg → {
                            : String m ( string_new )
                            ( string_push_float m / # f . sg start 16000.0 )
                            ( string_push_str m ` - ` )
                            ( string_push_float m / # f . sg end 16000.0 )
                            ( string_push_str m ` s` )
                            ( __say m )
                        }
                        F → {}
                    }
                    = k + k 1
                }
                : String m ( string_from `vad — ` )
                ( string_push_int m ( vec_len [VadSeg] segs ) )
                ( string_push_str m ` segment(s), ` )
                ( string_push_float m / * 100.0 # f voiced # f ? > total 0 total 1 )
                ( string_push_str m ` % of the audio is speech` )
                ( __say m )
            } {}
            ? ( nurl_str_eq cmd `mp3` ) {
                : ~ i kbps 128
                : String skb ( args_value_or p `bitrate` `128` )
                ?? ( string_to_int skb ) { T v → { = kbps v } F _ → {} }
                ?? ( mp3_encode . w samples . w rate . w channels kbps ) {
                    T bytes → {
                        ?? ( write_file_bytes path2 bytes ) {
                            T _ → {}
                            F _ → {
                                ( nurl_eprintln `audio: cannot write the mp3` )
                                = rc 1
                            }
                        }
                        : String m ( string_from `mp3 — ` )
                        ( string_push_int m ( vec_len [u] bytes ) )
                        ( string_push_str m ` bytes at ` )
                        ( string_push_int m kbps )
                        ( string_push_str m ` kbit/s → ` )
                        ( string_push_str m path2 )
                        ( __say m )
                    }
                    F e → {
                        ( nurl_eprintln ( string_data e ) )
                        = rc 1
                    }
                }
            } {}
            ? ( nurl_str_eq cmd `aac` ) {
                : ~ i kbps * 80 . w channels
                : String skb ( args_value_or p `bitrate` `` )
                ?? ( string_to_int skb ) { T v → { = kbps v } F _ → {} }
                ?? ( __aac_file w kbps ) {
                    T bytes → {
                        ?? ( write_file_bytes path2 bytes ) {
                            T _ → {
                                : String m ( string_from `aac — ` )
                                ( string_push_int m ( vec_len [u] bytes ) )
                                ( string_push_str m ` bytes at ` )
                                ( string_push_int m kbps )
                                ( string_push_str m ` kbit/s → ` )
                                ( string_push_str m path2 )
                                ( __say m )
                            }
                            F _ → {
                                ( nurl_eprintln `audio: cannot write the aac` )
                                = rc 1
                            }
                        }
                    }
                    F e → {
                        ( nurl_eprintln ( string_data e ) )
                        = rc 1
                    }
                }
            } {}
            ? ( nurl_str_eq cmd `resample` ) {
                : ( Vec f ) mono ( wav_mono w )
                : ( Vec f ) rs ( resample mono . w rate want_rate )
                ?? ( wav_write path2 rs want_rate 1 ) {
                    T _ → {}
                    F e → {
                        ( nurl_eprintln ( string_data e ) )
                        = rc 1
                    }
                }
            } {}
            ^ rc
        }
        F e → {
            ( nurl_eprintln ( string_data e ) )
            ^ 1
        }
    }
}
