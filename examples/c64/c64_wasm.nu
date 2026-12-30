// examples/c64/c64_wasm.nu — WebAssembly browser front-end for the C64.
//
// Shares the emulator engine in core.nu and drives it from the
// playground's canvas FFI. The three C64 ROMs (KERNAL / BASIC / CHARGEN)
// and the live keyboard-matrix state are pulled from host-provided import
// functions that c64demo.html wires up. One `run_one_frame` runs per
// displayed frame; `canvas_sleep` is the Asyncify yield back to the
// browser.
//
// Build (in the API container / via nurl_build_wasm): POST the combined
// source (core.nu + this file) to /build_wasm at -O2.

$ `examples/c64/core.nu`

// ── The canvas (stdlib/ext/canvas.nu) — same API as the Game Boy demo ──
$ `stdlib/ext/canvas.nu`

// ── Host imports wired up by c64demo.html ──
// bank: 0 = KERNAL (8K), 1 = BASIC (8K), 2 = CHARGEN (4K).
& `canvas` @ host_rom_byte i bank i idx → i
// Keyboard matrix: returns the row bitmask for column `col` (bit set = key down).
& `canvas` @ host_kb_col i col → i
// RESTORE key (wired to the NMI line, not the matrix): 1 while held.
& `canvas` @ host_restore → i
// A queued .prg to autostart: host_prg_pending returns its length once
// (clearing the queue), then host_prg_byte serves its bytes.
& `canvas` @ host_prg_pending → i

& `canvas` @ host_prg_byte i idx → i
// Hand this frame's SID samples (packed-stereo i64 ring) to Web Audio.
& `canvas` @ host_audio i ptr i nsamples → v
// A queued .d64 disk image: host_disk_pending returns its length once
// (clearing the queue), then host_disk_byte serves its bytes.
& `canvas` @ host_disk_pending → i

& `canvas` @ host_disk_byte i idx → i

// ── C64 16-colour palette (Pepto) → ARGB 0xAARRGGBB (host swaps R/B) ──
@ pal_argb i c → i {
    ?? & c 0x0F {
        0 → ^ 0xFF000000
        1 → ^ 0xFFFFFFFF
        2 → ^ 0xFF68372B
        3 → ^ 0xFF70A4B2
        4 → ^ 0xFF6F3D86
        5 → ^ 0xFF588D43
        6 → ^ 0xFF352879
        7 → ^ 0xFFB8C76F
        8 → ^ 0xFF6F4F25
        9 → ^ 0xFF433900
        10 → ^ 0xFF9A6759
        11 → ^ 0xFF444444
        12 → ^ 0xFF6C6C6C
        13 → ^ 0xFF9AD284
        14 → ^ 0xFF6C5EB5
        15 → ^ 0xFF959595
        _ → ^ 0xFF000000
    }
}

// Copy the 384x272 colour-index framebuffer into the canvas surface (one
// i64 per pixel; the low 32 bits carry the ARGB value).
@ blit inout C64 m ( Vec i ) fb → v {
    : ( Slice u ) src ( slice_prefix [u] . m fb 104448 )
    : ( Slice i ) dst ( slice_prefix [i] ( slice_from_vec [i] fb ) 104448 )
    : ~ i i 0
    ~ < i 104448 {
        ( slice_put [i] dst i ( pal_argb ( slice_byte src i ) ) )
        = i + i 1
    }
}

// A fixed-size ROM bank from the host.
// SAFETY: the host call takes and gives numbers only; the bytes go into a
// Vec of this function's own.
unsafe @ pull_rom i bank i n → ( Vec u ) {
    : ( Vec u ) buf ( vec_with_cap [u] n )
    : ~ i i 0
    ~ < i n { ( vec_push [u] buf # u ( host_rom_byte bank i ) ) = i + i 1 }
    ^ buf
}

// The .prg the page has queued, empty when there is none.
// SAFETY: as pull_rom.
unsafe @ pull_prg → ( Vec u ) {
    : i n ( host_prg_pending )
    : ( Vec u ) buf ( vec_new [u] )
    : ~ i i 0
    ~ < i n { ( vec_push [u] buf # u ( host_prg_byte i ) ) = i + i 1 }
    ^ buf
}

// The .d64 the page has queued, empty when there is none.
// SAFETY: as pull_rom.
unsafe @ pull_disk → ( Vec u ) {
    : i n ( host_disk_pending )
    : ( Vec u ) buf ( vec_new [u] )
    : ~ i i 0
    ~ < i n { ( vec_push [u] buf # u ( host_disk_byte i ) ) = i + i 1 }
    ^ buf
}

// The keyboard matrix and the RESTORE key as they are now.
// SAFETY: both host calls take and give numbers only; the matrix is written
// through a checked slice.
unsafe @ keys_poll inout C64 m → v {
    : ~ i col 0
    ~ < col 8 { ( put . m kb col ( host_kb_col col ) ) = col + col 1 }
    = g_restore & ( host_restore ) 1
}

// Hand this frame's SID samples to Web Audio.
// SAFETY: the host reads n samples from the address during this call and
// keeps nothing; n is cut to the ring here and `m` is borrowed for the call,
// so all of them lie in a live buffer. A JS host takes a sample block by
// address only.
unsafe @ audio_drain inout C64 m → v {
    : i cap ( slice_len [i] . m audio )
    : i n ? > g_audio_len cap cap ? < g_audio_len 0 0 g_audio_len
    ( host_audio # i ( slice_data [i] . m audio ) n )
    = g_audio_len 0
}

@ main → i {
    : C64Mem mem ( c64_memory )
    : ~ C64 m ( c64_on mem )
    // Load the three ROMs from the host, then cold-boot.
    ( load_kernal m ( slice_from_vec [u] ( pull_rom 0 8192 ) ) )
    ( load_basic m ( slice_from_vec [u] ( pull_rom 1 8192 ) ) )
    ( load_chargen m ( slice_from_vec [u] ( pull_rom 2 4096 ) ) )
    ( c64_boot m )

    : ( Vec i ) fb ( canvas_open 384 272 )
    : ~ i running 1
    ~ != running 0 {
        ( keys_poll m )
        // A .prg queued by the host? Pull it in and autostart it.
        : ( Vec u ) prg ( pull_prg )
        ? > ( vec_len [u] prg ) 0 { ( prg_autostart m ( slice_from_vec [u] prg ) ) } {}
        // A .d64 queued by the host? Attach it (drive 8) and autostart.
        : ( Vec u ) d64 ( pull_disk )
        ? > ( vec_len [u] d64 ) 0 {
            ( disk_attach m ( slice_from_vec [u] d64 ) )
            ( disk_autostart m )
        } {}
        ( run_one_frame m )  // also rasterises the frame (framebuffer + collisions)
        ( blit m fb )
        ( canvas_present fb )
        ( audio_drain m )
        ( canvas_sleep 20 )
        ? ( canvas_should_close ) { = running 0 } {}
    }
    ^ 0
}
