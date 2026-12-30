// examples/gameboy/gb_wasm.nu — WebAssembly browser front-end.
//
// Shares the emulator engine in core.nu and drives it from the
// playground's canvas FFI. The ROM bytes and the live joypad state are
// pulled from two small host-provided import modules ("rom", "joypad")
// that gameboydemo.html wires up. One `run_one_frame` runs per displayed
// frame; `canvas_sleep` is the Asyncify yield back to the browser.
//
// Build (in the API container):  POST this source to /build_wasm.

$ `examples/gameboy/core.nu`

// ── The canvas (stdlib/ext/canvas.nu) — same API as the native SDL one ──
$ `stdlib/ext/canvas.nu`

// ── Host imports wired up by gameboydemo.html ──
& `canvas` @ host_rom_size → i  // ROM length in bytes
& `canvas` @ host_rom_byte i idx → i  // ROM[idx]
& `canvas` @ host_joypad → i  // button bitmask (see g_joyp)
& `canvas` @ host_audio i ptr i nsamples → v  // drain APU ring → Web Audio

// GB shade (0=white..3=black) → ARGB8888 0xAARRGGBB (host swaps R/B).
@ shade_argb i s → i {
    ?? s {
        0 → ^ 0xFFFFFFFF
        1 → ^ 0xFFAAAAAA
        2 → ^ 0xFF555555
        3 → ^ 0xFF000000
        _ → ^ 0xFF000000
    }
}

// Copy the 160×144 GB framebuffer into the canvas surface (one i64 per
// pixel; the low 32 bits carry the ARGB value).
@ blit inout Gb m ( Vec i ) fb → v {
    : ( Slice u ) src ( slice_prefix [u] . m fb 23040 )
    : ( Slice i ) dst ( slice_prefix [i] ( slice_from_vec [i] fb ) 23040 )
    : ~ i i 0
    ~ < i 23040 {
        ( slice_put [i] dst i ( shade_argb ( slice_byte src i ) ) )
        = i + i 1
    }
}

// The ROM the page has selected, empty when there is none.
// SAFETY: both host calls take and give numbers only; the bytes go into a
// Vec of this function's own.
unsafe @ rom_pull → ( Vec u ) {
    : i n ( host_rom_size )
    : ( Vec u ) rom ( vec_new [u] )
    : ~ i i 0
    ~ < i n { ( vec_push [u] rom # u ( host_rom_byte i ) ) = i + i 1 }
    ^ rom
}

// SAFETY: the host call takes nothing and gives a number.
unsafe @ joypad_poll → v { = g_joyp & ( host_joypad ) 255 }

// Hand this frame's samples to Web Audio.
// SAFETY: the host reads n samples from the address during this call and
// keeps nothing; n is cut to the ring here and `m` is borrowed for the call,
// so all of them lie in a live buffer. A JS host takes a sample block by
// address only.
unsafe @ audio_drain inout Gb m → v {
    : i cap ( slice_len [i] . m audio )
    : i n ? > g_audio_len cap cap ? < g_audio_len 0 0 g_audio_len
    ( host_audio # i ( slice_data [i] . m audio ) n )
    = g_audio_len 0
}

@ main → i {
    // Pull the selected ROM from the host and boot it (cart_load copies it).
    : ( Vec u ) rom ( rom_pull )
    ? <= ( vec_len [u] rom ) 1 { ^ 1 } {}
    : GbMem mem ( gb_memory ( vec_len [u] rom ) )
    : ~ Gb m ( cart_load mem ( slice_from_vec [u] rom ) )

    : ( Vec i ) fb ( canvas_open 160 144 )
    : ~ i running 1
    ~ != running 0 {
        ( joypad_poll )
        ( run_one_frame m )
        ( blit m fb )
        ( canvas_present fb )
        ( audio_drain m )
        ( canvas_sleep 16 )
        ? ( canvas_should_close ) { = running 0 } {}
    }
    ^ 0
}
