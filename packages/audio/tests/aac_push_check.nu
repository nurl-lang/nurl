// packages/audio/tests/aac_push_check.nu — how samples are cut up on their way
// into the AAC encoder changes nothing.
//
//   aac_push_check <file.wav> <kbps>
//
// Pushed at once and in pieces of 1 to 5000 numbers, also ones that part a
// left sample from its right one: the units have to be the same bytes, and
// as many as the samples and the delay ask for.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `../src/wav.nu`
$ `../src/aac.nu`

@ coded Wav w i kbps b pieces ( Vec i32 ) sizes → !( Vec u ) String {
    : ~ AacEncoder e \ ( aac_encoder . w rate . w channels kbps )
    : ( Vec u ) out ( vec_new [u] )
    ? pieces {
        : i n ( vec_len [f] . w samples )
        : ~ i at 0
        : ~ i seed 1
        ~ < at n {
            = seed % + * seed 1103515245 12345 2147483648
            : i want + 1 % >> seed 8 ? == 0 % seed 3 7 5000
            : i take ? < want - n at want - n at
            : ( Vec f ) piece ( vec_with_cap [f] take )
            ( vec_extend_range [f] piece . w samples at take )
            ( aac_push e piece out sizes )
            = at + at take
        }
    } { ( aac_push e . w samples out sizes ) }
    ( aac_finish e out sizes )
    : i frames / ( vec_len [f] . w samples ) . w channels
    : i units ? > frames 0 / + + frames ( aac_delay e ) 1023 1024 0
    ? != units ( vec_len [i32] sizes ) { ^ @ !( Vec u ) String { F ( string_from `another number of units than the samples ask for` ) } } {}
    ^ @ !( Vec u ) String { T out }
}

@ check s path i kbps → !b String {
    : Wav w \ ( wav_read path )
    : ( Vec i32 ) one ( vec_new [i32] )
    : ( Vec i32 ) many ( vec_new [i32] )
    : ( Vec u ) a \ ( coded w kbps F one )
    : ( Vec u ) z \ ( coded w kbps T many )
    ^ @ !b String { T & ( vec_eq [u] a z \ u x u y → b { ^ == x y } ) ( vec_eq [i32] one many \ i32 x i32 y → b { ^ == x y } ) }
}

@ main → i {
    ? < ( nurl_argc ) 3 { ^ 2 } {}
    ?? ( check ( nurl_argv 1 ) ( nurl_str_to_int ( nurl_argv 2 ) ) ) {
        T same → { ^ ? same 0 1 }
        F e → { ( nurl_eprintln ( string_data e ) ) ^ 1 }
    }
}
