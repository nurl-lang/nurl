// gb.nu — the Game Boy in the film, for the picture and for the sound. The
// emulator (examples/gameboy) is part of these programs; here it plays
// Tobu Tobu Girl with the same buttons every time. All of it is checked code.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/fs.nu`
$ `../gameboy/core.nu` gb

: i GB_FIRST 2130  // a stretch of play in which the screen does not blink
: i GB_PIX 23040  // 160 × 144

// What is pressed before frame `k`: through the menus, then left and right.
@ gb_buttons i k → i {
    ? < k 860 { ^ ? & > k 60 < % k 50 5 128 0 } {}
    ? <= k 905 { ^ ? & < k 905 < % k 30 6 16 0 } {}
    ^ | ? < % k 84 40 1 2 ? < % k 26 7 16 0
}

// Plays up to frame `GB_FIRST` and `count` frames on: each one's picture (a
// shade 0 to 3 a pixel) goes to `pictures`, its sound (left in the low 16
// bits, right in the next) to `sound`. F: the game's file is not there.
@ gb_play i count inout ( Vec u ) pictures inout ( Vec i ) sound → b {
    : !( Vec u ) IoErr file ( read_file_bytes `../../nurlapi/static/gameboy_roms/tobu.gb` )
    : ( Vec u ) rom ?? file { T r → r F e → { ( nurl_eprintln `cannot read tobu.gb` ) ^ F } }
    : gb::GbMem mem ( gb::gb_memory ( vec_len [u] rom ) )
    : ~ gb::Gb m ( gb::cart_load mem ( slice_from_vec [u] rom ) )
    : ~ i k 0
    ~ < k + GB_FIRST count {
        = gb::g_joyp ( gb_buttons k )
        ( gb::run_one_frame m )
        ? >= k GB_FIRST {
            : ~ i j 0
            ~ < j gb::g_audio_len { ( vec_push [i] sound ( slice_at [i] . m audio j ) ) = j + j 1 }
        } {}
        = gb::g_audio_len 0
        = k + k 1
        ? >= k GB_FIRST {
            : ~ i j 0
            ~ < j GB_PIX { ( vec_push [u] pictures ( slice_at [u] . m fb j ) ) = j + j 1 }
        } {}
    }
    ^ T
}
