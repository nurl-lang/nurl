// pttvoice/test_opus_roundtrip.nu — exercises the libopus FFI offline: synth a
// sawtooth PCM signal, encode each 20 ms frame, decode it back, and confirm the
// codec produced a non-empty packet and a full lossy-but-energetic frame. No
// audio hardware needed — this is pure codec, so it runs headless.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `pttvoice/opus.nu`

// one 960-sample frame of a sawtooth (period 100 samples, ±10000)
@ make_frame i phase0 → ( Vec u ) {
    : ( Vec u ) pcm ( vec_new [u] )
    : i fs ( opus_frame_samples )
    : ~ i k 0
    ~ < k fs {
        : i ph % + phase0 k 100
        : i saw - * ph 200 10000
        ( pcm_push pcm saw )
        = k + k 1
    }
    ^ pcm
}

@ yn s label b v → v { ( nurl_print label ) ( nurl_print ? v `YES\n` `NO\n` ) }

@ main → i {
    : OpusEnc enc ( opus_enc_new )
    : OpusDec dec ( opus_dec_new )
    ( yn `encoder created: ` . enc ok )
    ( yn `decoder created: ` . dec ok )

    : ~ i last_samples 0
    : ~ i last_energy 0
    : ~ i last_pkt 0
    : ~ i f 0
    ~ < f 6 {
        : ( Vec u ) pcm ( make_frame * f 7 )
        : ( Vec u ) pkt ( opus_encode_frame enc pcm )
        : ( Vec u ) out ( opus_decode_frame dec pkt )
        = last_pkt ( vec_len [u] pkt )
        = last_samples ( pcm_samples out )
        = last_energy ( pcm_energy out )
        = f + f 1
    }

    ( yn `encoded packet is non-empty: ` > last_pkt 0 )
    ( yn `decoded a full 960-sample frame: ` == last_samples 960 )
    ( yn `decoded frame carries energy (lossy roundtrip): ` > last_energy 0 )

    // libopus reads a whole frame however little it is given, and answers a
    // damaged packet with a negative number.
    : ( Vec u ) short ( make_frame 0 )
    ( vec_truncate [u] short 100 )
    ( yn `less than a frame gives no packet: ` == 0 ( vec_len [u] ( opus_encode_frame enc short ) ) )
    : ( Vec u ) damaged ( vec_new [u] )
    ( vec_push [u] damaged # u 255 )
    ( yn `a damaged packet gives no samples: ` == 0 ( pcm_samples ( opus_decode_frame dec damaged ) ) )
    ^ 0
}
