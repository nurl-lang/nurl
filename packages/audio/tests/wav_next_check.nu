// packages/audio/tests/wav_next_check.nu — a WAV read a piece at a time is the
// WAV read at once.
//
//   wav_next_check <file.wav> …
//
// Pieces of 1 to 3000 samples a channel; samples, rate and channels have to be
// wav_read's, and a file that one of the two refuses the other refuses in the
// same words.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `../src/wav.nu`

@ pieces s path Wav want → !b String {
    : ~ WavFile f \ ( wav_open path )
    ? | | != . f rate . want rate != . f channels . want channels != * . f frames . f channels ( vec_len [f] . want samples ) { ^ @ !b String { T F } } {}
    : ~ i at 0
    : ~ i n 1
    : ~ b more T
    ~ more {
        : ( Vec f ) got \ ( wav_next f n )
        ? == 0 ( vec_len [f] got ) { = more F } {}
        ~ x got {
            ? != x ( vec_at [f] . want samples at ) { ^ @ !b String { T F } } {}
            = at + at 1
        }
        = n + 1 % * + n 7 131 3000
    }
    ^ @ !b String { T == at ( vec_len [f] . want samples ) }
}

@ alike s path → b {
    ?? ( wav_read path ) {
        T w → { ^ ?? ( pieces path w ) { T same → same F _ → F } }
        F e → { ^ ?? ( wav_open path ) { T _ → F F other → != 0 ( nurl_str_eq ( string_data e ) ( string_data other ) ) } }
    }
}

@ main → i {
    : ~ i bad 0
    : ~ i k 1
    ~ < k ( nurl_argc ) {
        ? ! ( alike ( nurl_argv k ) ) { = bad + bad 1 ( nurl_print `    differs: ` ) ( nurl_println ( nurl_argv k ) ) } {}
        = k + k 1
    }
    ^ ? == bad 0 0 1
}
