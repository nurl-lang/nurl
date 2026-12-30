// examples/gameboy/tests/core_test.nu — the Game Boy core against short
// ROMs and the states the test ROMs do not reach.
//
// Run:  ./nurl.sh examples/gameboy/tests/core_test.nu /tmp/t && /tmp/t
// Prints one line per case; exits 0 when all of them hold.

$ `examples/gameboy/core.nu`

: ~ i g_failed 0

@ check s name b ok → v {
    ( nurl_print ? ok `ok   ` `FAIL ` ) ( nurl_print name ) ( nurl_print `\n` )
    ? ok {} { = g_failed + g_failed 1 }
}

@ main → i {
    // No header, no code: the ROM is all zero and has no mapper.
    : ( Vec u ) none ( vec_new [u] )
    : GbMem mem ( gb_memory 0 )
    : ~ Gb m ( cart_load mem ( slice_from_vec [u] none ) )
    ( run_one_frame m )
    ( check `an empty ROM runs a frame` == 1 g_frames )
    ( check `and has no mapper` == 0 g_mbc )

    // With the LCD off the line is 0 and STAT reports mode 0.
    ( pw m 0xFF41 0x83 ) ( pw m 0xFF44 77 )
    ( wr8 m 0xFF40 0x11 )
    ( clock m 4 )
    ( check `LCD off: LY is 0` == 0 ( rd8 m 0xFF44 ) )
    ( check `LCD off: STAT mode is 0` == 0x80 ( rd8 m 0xFF41 ) )

    // MBC5, the largest bank numbers: the ROM's wrap at its size, the
    // RAM's all exist.
    : ( Vec u ) rom ( vec_zeroed [u] 0x10000 )
    ( vec_put [u] rom 0x147 # u 0x1B )
    ( vec_put [u] rom 0xC123 # u 0x5A )
    : GbMem mem5 ( gb_memory 0x10000 )
    : ~ Gb c ( cart_load mem5 ( slice_from_vec [u] rom ) )
    ( wr8 c 0x2000 0xFF ) ( wr8 c 0x3000 1 )
    ( check `a ROM bank past the end wraps` == 0x5A ( rd8 c 0x4123 ) )
    ( wr8 c 0x0000 0x0A ) ( wr8 c 0x4000 0xFF )
    ( wr8 c 0xBFFF 0x77 )
    ( check `the last byte of the last RAM bank` == 0x77 ( rd8 c 0xBFFF ) )
    ( wr8 c 0x4000 0 )
    ( check `is not in the first one` == 0 ( rd8 c 0xBFFF ) )
    ^ g_failed
}
