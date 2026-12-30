// packages/audio/src/wav.nu — RIFF/WAVE, read and write.
//
// The chunk layout is the whole format, and it is also the whole attack
// surface: every chunk announces its own size, and a file is free to lie about
// it. So the reader walks the chunks with a bounded cursor — a size that runs
// past the end of the file, a `data` chunk longer than the bytes that follow, a
// zero or absurd sample rate, a channel count of 0, a bit depth nobody has ever
// used: all of them are a clean error, none of them are an allocation sized by
// what the header claimed.
//
//   ( wav_read path )                  → !Wav String      f32 samples, interleaved
//   ( wav_parse bytes )                → !Wav String      the same, from bytes in hand
//   ( wav_open path )                  → !WavFile String  …or a piece at a time:
//   ( wav_next f n )                   → !( Vec f ) String   the next n of each channel
//   ( wav_mono w )                     → ( Vec f )        the channels averaged
//   ( wav_encode samples rate ch )     → ( Vec u )        16-bit PCM file bytes
//   ( wav_write path samples rate ch ) → !v String        16-bit PCM
//   ( wav_free w )                     → v                early release (optional)
//
// Samples come back as f32 in [-1, 1], whatever the file stored them as:
// 8-bit unsigned, 16/24/32-bit signed PCM, or 32/64-bit IEEE float.

$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/floatbits.nu`
$ `stdlib/std/float.nu`
$ `stdlib/core/slice.nu`

: i WAV_PCM 1
: i WAV_FLOAT 3
: i WAV_EXTENSIBLE 65534

: Wav {
    ( Vec f ) samples  // interleaved
    i channels
    i rate
    i bits  // as stored in the file (informational)
}

// Let go of `w` now rather than at the end of its owner's scope. A Wav is
// a plain value (its samples are a Vec): nothing needs releasing by hand.
@ wav_free sink Wav w → v {}

@ __wav_err s msg → !Wav String {
    ^ @ !Wav String { F ( string_from msg ) }
}

// A bounded cursor over the file bytes. Every read checks the budget against
// what is LEFT, never by forming off + k (which a hostile size would wrap).
: WCur {
    ( Vec u ) d
    i n
    i off
    b fail
}

@ __wc_need inout WCur c i k → b {
    ? . c fail { ^ F } {}
    ? | < k 0 > k - . c n . c off { = . c fail T ^ F } {}
    ^ T
}

@ __wc_u8 inout WCur c → i {
    ? ( __wc_need c 1 ) {} { ^ 0 }
    : i v ( __wbyte . c d . c off )
    = . c off + . c off 1
    ^ v
}

@ __wbyte ( Vec u ) d i k → i {
    ?? ( vec_get [u] d k ) { T b → { ^ # i b } F → { ^ 0 } }
}

@ __wc_u16 inout WCur c → i {
    ? ( __wc_need c 2 ) {} { ^ 0 }
    : i o . c off
    = . c off + o 2
    ^ | ( __wbyte . c d o ) << ( __wbyte . c d + o 1 ) 8
}

@ __wc_u32 inout WCur c → i {
    ? ( __wc_need c 4 ) {} { ^ 0 }
    : i o . c off
    = . c off + o 4
    ^ | ( __wbyte . c d o ) | << ( __wbyte . c d + o 1 ) 8
    | << ( __wbyte . c d + o 2 ) 16 << ( __wbyte . c d + o 3 ) 24
}

@ __wc_tag inout WCur c → i {
    ? ( __wc_need c 4 ) {} { ^ 0 }
    : i o . c off
    = . c off + o 4
    // big-endian so a tag compares as the four ASCII bytes in order
    ^ | << ( __wbyte . c d o ) 24 | << ( __wbyte . c d + o 1 ) 16
    | << ( __wbyte . c d + o 2 ) 8 ( __wbyte . c d + o 3 )
}

// 'RIFF' 'WAVE' 'fmt ' 'data' as big-endian 32-bit constants
@ __tag s four → i {
    ^ | << ( nurl_str_get four 0 ) 24 | << ( nurl_str_get four 1 ) 16
    | << ( nurl_str_get four 2 ) 8 ( nurl_str_get four 3 )
}

// Sign-extend a little-endian integer of `bytes` width read from the data.
@ __wav_int ( Vec u ) d i off i bytes → i {
    : ~ i v 0
    : ~ i k 0
    ~ < k bytes {
        = v | v << ( __wbyte d + off k ) * 8 k
        = k + k 1
    }
    : i bits * 8 bytes
    : i half << 1 - bits 1
    ^ ? >= v half - v << 1 bits v
}

@ wav_read s path → !Wav String {
    ?? ( read_file_bytes path ) {
        T data → {
            : !Wav String r ( __wav_parse data )
            ^ r
        }
        F _ → {
            : String m ( string_from `wav: cannot read ` )
            ( string_push_str m path )
            ^ @ !Wav String { F m }
        }
    }
}

// The same parser, from bytes already in hand — an HTTP server that just
// received a WAV upload has no path to give. Same hostile-input treatment:
// the bytes are a stranger's whichever way they arrived.
@ wav_parse ( Vec u ) data → !Wav String {
    ^ ( __wav_parse data )
}

@ __wav_parse ( Vec u ) data → !Wav String {
    : i n ( vec_len [u] data )
    ? < n 12 { ^ ( __wav_err `wav: file too small to be RIFF` ) } {}
    : ~ WCur c @ WCur { data n 0 F }
    ? != ( __wc_tag c ) ( __tag `RIFF` ) { ^ ( __wav_err `wav: not a RIFF file` ) } {}
    : i _riff_size ( __wc_u32 c )
    ? != ( __wc_tag c ) ( __tag `WAVE` ) { ^ ( __wav_err `wav: RIFF file is not WAVE` ) } {}

    : ~ i fmt -1
    : ~ i ch 0
    : ~ i rate 0
    : ~ i bits 0
    : ~ i data_off -1
    : ~ i data_len 0

    // Walk the chunks. A chunk whose size runs past the end of the file is a
    // truncated (or lying) file — stop, do not read what is not there.
    ~ & ! . c fail <= + . c off 8 n {
        : i tag ( __wc_tag c )
        : i sz ( __wc_u32 c )
        ? . c fail {} {}
        ? | < sz 0 > sz - n . c off {
            ^ ( __wav_err `wav: a chunk claims more bytes than the file holds` )
        } {}
        ? == tag ( __tag `fmt ` ) {
            ? < sz 16 { ^ ( __wav_err `wav: fmt chunk is too short` ) } {}
            : i base . c off
            = fmt ( __wc_u16 c )
            = ch ( __wc_u16 c )
            = rate ( __wc_u32 c )
            : i _byterate ( __wc_u32 c )
            : i _align ( __wc_u16 c )
            = bits ( __wc_u16 c )
            // WAVE_FORMAT_EXTENSIBLE hides the real format in its GUID's first
            // two bytes; everything else about the fmt chunk is the same.
            ? & == fmt WAV_EXTENSIBLE >= sz 40 {
                = . c off + base 24
                = fmt ( __wc_u16 c )
            } {}
            = . c off + base sz
        } {
            ? == tag ( __tag `data` ) {
                = data_off . c off
                = data_len sz
                = . c off + . c off sz
            } {
                = . c off + . c off sz
            }
        }
        // chunks are word-aligned: an odd size carries one pad byte
        ? & == 1 % sz 2 < . c off n { = . c off + . c off 1 } {}
    }
    ? . c fail { ^ ( __wav_err `wav: truncated chunk header` ) } {}
    : WavForm form @ WavForm { fmt ch rate bits data_off data_len }
    : s wrong ( __wav_wrong form )
    ? != 0 ( nurl_str_len wrong ) { ^ ( __wav_err wrong ) } {}
    : i count * ch / data_len * / bits 8 ch
    : ( Vec f ) out ( vec_with_cap [f] count )
    ( __wav_samples data data_off count form out )
    ^ @ !Wav String { T @ Wav { out ch rate bits } }
}

// What a file says of its samples, and where they are.
: WavForm { i fmt i channels i rate i bits i at i len }

// Why such a file is not read; empty when it is.
@ __wav_wrong WavForm w → s {
    ? < . w fmt 0 { ^ `wav: no fmt chunk` } {}
    ? < . w at 0 { ^ `wav: no data chunk` } {}
    ? | < . w channels 1 > . w channels 64 { ^ `wav: channel count out of range` } {}
    ? | < . w rate 1 > . w rate 4000000 { ^ `wav: sample rate out of range` } {}
    ? & != . w fmt WAV_PCM != . w fmt WAV_FLOAT { ^ `wav: not PCM or IEEE-float (compressed WAV is not supported)` } {}
    : i bps / . w bits 8
    ? | | == bps 0 > bps 8 != 0 % . w bits 8 { ^ `wav: unsupported bit depth` } {}
    ? & == . w fmt WAV_FLOAT & != . w bits 32 != . w bits 64 { ^ `wav: float WAV must be 32- or 64-bit` } {}
    ^ ``
}

// `count` samples from byte `at` of `data` on, to the end of `out`.
@ __wav_samples ( Vec u ) data i at i count WavForm w ( Vec f ) out → v {
    : i bits . w bits
    : i bps / bits 8
    : f scale ? == bits 8 128.0 ? == bits 16 32768.0 ? == bits 24 8388608.0 2147483648.0
    : ~ i k 0
    ~ < k count {
        : i off + at * k bps
        : ~ f v 0.0
        ? == . w fmt WAV_FLOAT {
            ? == bits 32 {
                : i b32 ( __wav_uint data off 4 )
                = v # f ( bits_to_f32 b32 )
            } {
                = v ( bits_to_f64 ( __wav_uint data off 8 ) )
            }
        } {
            ? == bits 8 {
                // 8-bit WAV is UNSIGNED, alone among the PCM depths
                = v / - # f ( __wbyte data off ) 128.0 128.0
            } {
                = v / # f ( __wav_int data off bps ) scale
            }
        }
        ( vec_push [f] out v )
        = k + k 1
    }
}

// ── A piece at a time ───────────────────────────────────────────────

// A WAV file that is read as it is needed, however long it is.
: WavFile {
    File file
    i channels
    i rate
    i frames  // samples of each channel
    i next  // the first one not read yet
    WavForm form
}

@ __wav_file_err s msg → !WavFile String { ^ @ !WavFile String { F ( string_from msg ) } }

@ __wav_at File file i off i n → ( Vec u ) { ^ ?? ( file_read_at file off n ) { T d → d F _ → ( vec_new [u] ) } }

@ wav_open s path → !WavFile String {
    ?? ( file_size path ) {
        F _ → { : String m ( string_from `wav: cannot read ` ) ( string_push_str m path ) ^ @ !WavFile String { F m } }
        T size → {
            ?? ( file_open path ) {
                F _ → { : String m ( string_from `wav: cannot read ` ) ( string_push_str m path ) ^ @ !WavFile String { F m } }
                T file → { ^ ( __wav_open file size ) }
            }
        }
    }
}

@ __wav_open File file i size → !WavFile String {
    : ( Vec u ) head ( __wav_at file 0 12 )
    : ~ WCur h @ WCur { head ( vec_len [u] head ) 0 F }
    ? != ( __wc_tag h ) ( __tag `RIFF` ) { ^ ( __wav_file_err `wav: not a RIFF file` ) } {}
    : i _riff_size ( __wc_u32 h )
    ? != ( __wc_tag h ) ( __tag `WAVE` ) { ^ ( __wav_file_err `wav: RIFF file is not WAVE` ) } {}
    : ~ WavForm w @ WavForm { -1 0 0 0 -1 0 }
    : ~ i at 12
    ~ <= + at 8 size {
        : ( Vec u ) chunk ( __wav_at file at 8 )
        : ~ WCur c @ WCur { chunk ( vec_len [u] chunk ) 0 F }
        : i tag ( __wc_tag c )
        : i sz ( __wc_u32 c )
        ? | . c fail > sz - - size at 8 { ^ ( __wav_file_err `wav: a chunk claims more bytes than the file holds` ) } {}
        ? == tag ( __tag `fmt ` ) {
            ? < sz 16 { ^ ( __wav_file_err `wav: fmt chunk is too short` ) } {}
            : ( Vec u ) said ( __wav_at file + at 8 ? < sz 40 sz 40 )
            : ~ WCur f @ WCur { said ( vec_len [u] said ) 0 F }
            = . w fmt ( __wc_u16 f )
            = . w channels ( __wc_u16 f )
            = . w rate ( __wc_u32 f )
            : i _rest ( __wc_u32 f )
            : i _align ( __wc_u16 f )
            = . w bits ( __wc_u16 f )
            ? & == . w fmt WAV_EXTENSIBLE >= sz 40 { = . f off 24 = . w fmt ( __wc_u16 f ) } {}
        } {}
        ? == tag ( __tag `data` ) { = . w at + at 8 = . w len sz } {}
        // (an odd size carries a byte more)
        = at + + at 8 + sz & sz 1
    }
    : s wrong ( __wav_wrong w )
    ? != 0 ( nurl_str_len wrong ) { ^ ( __wav_file_err wrong ) } {}
    ^ @ !WavFile String { T @ WavFile { file . w channels . w rate / . w len * / . w bits 8 . w channels 0 w } }
}

// The next `n` samples of each channel, interleaved; fewer at the end, none
// after it.
@ wav_next inout WavFile w i n → !( Vec f ) String {
    : i left - . w frames . w next
    : i count ? < n 0 0 ? < left n left n
    : ( Vec f ) out ( vec_with_cap [f] * count . w channels )
    ? == count 0 { ^ @ !( Vec f ) String { T out } } {}
    : i frame * / . . w form bits 8 . w channels
    : ( Vec u ) data ( __wav_at . w file + . . w form at * . w next frame * count frame )
    ? < ( vec_len [u] data ) * count frame { ^ @ !( Vec f ) String { F ( string_from `wav: the file cannot be read to its end` ) } } {}
    ( __wav_samples data 0 * count . w channels . w form out )
    = . w next + . w next count
    ^ @ !( Vec f ) String { T out }
}

// Unsigned little-endian read of `bytes` bytes (for the float bit patterns).
@ __wav_uint ( Vec u ) d i off i bytes → i {
    : ~ i v 0
    : ~ i k 0
    ~ < k bytes {
        = v | v << ( __wbyte d + off k ) * 8 k
        = k + k 1
    }
    ^ v
}

// ── mono ────────────────────────────────────────────────────────────

// Average the channels. (Speech models want one channel; picking the left one
// throws away half of a stereo recording's information.)
@ wav_mono Wav w → ( Vec f ) {
    : i ch . w channels
    : i n / ( vec_len [f] . w samples ) ch
    : ( Vec f ) out ( vec_with_cap [f] n )
    ? == ch 1 {
        : ~ i k 0
        ~ < k n {
            ( vec_push [f] out ( __wav_get . w samples k ) )
            = k + k 1
        }
        ^ out
    } {}
    : ~ i k 0
    ~ < k n {
        : ~ f s 0.0
        : ~ i c 0
        ~ < c ch {
            = s + s ( __wav_get . w samples + * k ch c )
            = c + c 1
        }
        ( vec_push [f] out / s # f ch )
        = k + k 1
    }
    ^ out
}

@ __wav_get ( Vec f ) v i k → f {
    ?? ( vec_get [f] v k ) { T x → { ^ x } F → { ^ 0.0 } }
}

// ── write ───────────────────────────────────────────────────────────

@ __wpush_u32 ( Vec u ) d i v → v {
    ( vec_push [u] d # u & v 255 )
    ( vec_push [u] d # u & >> v 8 255 )
    ( vec_push [u] d # u & >> v 16 255 )
    ( vec_push [u] d # u & >> v 24 255 )
}

@ __wpush_u16 ( Vec u ) d i v → v {
    ( vec_push [u] d # u & v 255 )
    ( vec_push [u] d # u & >> v 8 255 )
}

@ __wpush_tag ( Vec u ) d s four → v {
    : ( Slice u ) four_v ( slice_of_str four )
    : ~ i k 0
    ~ < k 4 {
        ( vec_push [u] d # u ( slice_byte four_v k ) )
        = k + k 1
    }
}

// 16-bit PCM, which every tool on earth reads.
// The same file, as BYTES. An HTTP server that has just synthesised audio has
// no path to write it to and no reason to invent one — it has a socket.
@ wav_encode ( Vec f ) samples i rate i channels → ( Vec u ) {
    : i n ( vec_len [f] samples )
    : i data_len * n 2
    : ( Vec u ) d ( vec_with_cap [u] + 44 data_len )
    ( __wpush_tag d `RIFF` )
    ( __wpush_u32 d + 36 data_len )
    ( __wpush_tag d `WAVE` )
    ( __wpush_tag d `fmt ` )
    ( __wpush_u32 d 16 )
    ( __wpush_u16 d WAV_PCM )
    ( __wpush_u16 d channels )
    ( __wpush_u32 d rate )
    ( __wpush_u32 d * * rate channels 2 )
    ( __wpush_u16 d * channels 2 )
    ( __wpush_u16 d 16 )
    ( __wpush_tag d `data` )
    ( __wpush_u32 d data_len )
    : ~ i k 0
    ~ < k n {
        : f v ( __wav_get samples k )
        : f cl ? > v 1.0 1.0 ? < v -1.0 -1.0 v
        : i q # i ( round * cl 32767.0 )
        ( __wpush_u16 d & q 65535 )
        = k + k 1
    }
    ^ d
}

@ wav_write s path ( Vec f ) samples i rate i channels → !v String {
    : i n ( vec_len [f] samples )
    : i data_len * n 2
    : ( Vec u ) d ( vec_with_cap [u] + 44 data_len )
    ( __wpush_tag d `RIFF` )
    ( __wpush_u32 d + 36 data_len )
    ( __wpush_tag d `WAVE` )
    ( __wpush_tag d `fmt ` )
    ( __wpush_u32 d 16 )
    ( __wpush_u16 d WAV_PCM )
    ( __wpush_u16 d channels )
    ( __wpush_u32 d rate )
    ( __wpush_u32 d * * rate channels 2 )
    ( __wpush_u16 d * channels 2 )
    ( __wpush_u16 d 16 )
    ( __wpush_tag d `data` )
    ( __wpush_u32 d data_len )
    : ~ i k 0
    ~ < k n {
        : f v ( __wav_get samples k )
        : f cl ? > v 1.0 1.0 ? < v -1.0 -1.0 v
        : i q # i ( round * cl 32767.0 )
        ( __wpush_u16 d & q 65535 )
        = k + k 1
    }
    ?? ( write_file_bytes path d ) {
        T _ → {
            ^ @ !v String { T 0 }
        }
        F _ → {
            ^ @ !v String { F ( string_from `wav: cannot write file` ) }
        }
    }
}
