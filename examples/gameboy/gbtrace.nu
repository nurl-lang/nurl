// examples/gameboy/gbtrace.nu — diagnostic front-end for the GB emulator.
// Lock-step / fingerprint / state-injection harness used to debug game
// divergence against a reference emulator (pyboy). Not part of the demo.
//
//   gb <rom> --fp <nf>                 per-frame WRAM/VRAM/OAM + IO fingerprint
//   gb <rom> --inject <state.bin>      load reference state, run 1 frame, dump
//   gb <rom> --injfree <state> <nf>    load state, free-run nf frames, dump each
//   gb <rom> --trace <fromframe> <ns>  per-instruction trace from a frame

$ `examples/gameboy/core.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/ext/env.nu`

@ ls_hexd i n → i { ^ + ? < n 10 48 87 n }

@ ls_pushhex2 String s i b → v {
    ( string_push_char s ( ls_hexd & >> b 4 15 ) )
    ( string_push_char s ( ls_hexd & b 15 ) )
}

@ ls_pushhex4 String s i w → v {
    ( ls_pushhex2 s & >> w 8 255 )
    ( ls_pushhex2 s & w 255 )
}

@ ls_pushhex8 String s i w → v {
    ( ls_pushhex4 s & >> w 16 0xFFFF )
    ( ls_pushhex4 s & w 0xFFFF )
}

@ mem_sum inout Gb m i lo i hi → i {
    : ~ i s 0
    : ~ i a lo
    ~ < a hi { = s + s ( pb m a ) = a + a 1 }
    ^ s
}

// One full LCD frame of T-cycles, advancing CPU + timer + PPU + IRQs.
@ run_full_frame inout Gb m → v {
    : ~ i cyc 0
    ~ < cyc 70224 { = cyc + cyc ( cpu_advance m ) }
}

@ fp_run s rompath i nf → i {
    : !( Vec u ) IoErr rr ( read_file_bytes rompath )
    : ( Vec u ) rom ?? rr {
        F _ → { ( nurl_print `cannot read ROM\n` ) ^ 2 }
        T r → r
    }
    : GbMem mem ( gb_memory ( vec_len [u] rom ) )
    : ~ Gb m ( cart_load mem ( slice_from_vec [u] rom ) )
    : ~ i fi 0
    ~ < fi nf {
        ( run_one_frame m )
        : String ln ( string_with_cap 128 )
        ( string_push_str ln `F` ) ( string_push_int ln fi )
        ( string_push_str ln ` LCDC=` ) ( ls_pushhex2 ln ( pb m 0xFF40 ) )
        ( string_push_str ln ` LY=` ) ( ls_pushhex2 ln ( pb m 0xFF44 ) )
        ( string_push_str ln ` IF=` ) ( ls_pushhex2 ln ( pb m 0xFF0F ) )
        ( string_push_str ln ` IE=` ) ( ls_pushhex2 ln ( pb m 0xFFFF ) )
        ( string_push_str ln ` WRAM=` ) ( ls_pushhex8 ln ( mem_sum m 0xC000 0xE000 ) )
        ( string_push_str ln ` VRAM=` ) ( ls_pushhex8 ln ( mem_sum m 0x8000 0xA000 ) )
        ( string_push_str ln ` OAM=` ) ( ls_pushhex8 ln ( mem_sum m 0xFE00 0xFEA0 ) )
        ( string_push_char ln 10 ) ( nurl_print ( string_data ln ) )
        = fi + fi 1
    }
    ^ 0
}

// The k-th 16-bit field of a state file.
@ st16 ( Slice u ) st i k → i { ^ ( slice_u16_le st * k 2 ) }

// A state file: fifteen 16-bit fields, then the memory from 0x8000 up. The
// fields are cut to the widths the machine keeps them in.
: i STATE_BYTES 32798

@ inject_apply inout Gb m ( Slice u ) st i nframes → i {
    ? < ( slice_len [u] st ) STATE_BYTES { ( nurl_print `state file is too short\n` ) ^ 2 } {}
    = ra & ( st16 st 0 ) 255 = rf & ( st16 st 1 ) 255
    = rb & ( st16 st 2 ) 255 = rc & ( st16 st 3 ) 255
    = rd & ( st16 st 4 ) 255 = re & ( st16 st 5 ) 255
    = rh & ( st16 st 6 ) 255 = rl & ( st16 st 7 ) 255
    = sp ( st16 st 8 ) = pc ( st16 st 9 ) = g_div ( st16 st 10 )
    = g_rombank & ( st16 st 11 ) 0x1FF = g_rambank & ( st16 st 12 ) 0x0F
    = g_ram_en ( st16 st 13 ) = g_mode ( st16 st 14 )
    = g_ime 1 = g_halt 0 = g_dot 0
    : ~ i i 0x8000
    ~ < i 0x10000 { ( pw m i ( slice_byte st + 30 - i 0x8000 ) ) = i + i 1 }
    : ~ i fr 0
    ~ < fr nframes {
        ( run_full_frame m )
        ? > nframes 1 {
            : String fl ( string_with_cap 64 )
            ( string_push_str fl `f` ) ( string_push_int fl fr )
            ( string_push_str fl ` W=` ) ( ls_pushhex8 fl ( mem_sum m 0xC000 0xDF00 ) )
            ( string_push_str fl ` V=` ) ( ls_pushhex8 fl ( mem_sum m 0x8000 0xA000 ) )
            ( string_push_str fl ` O=` ) ( ls_pushhex8 fl ( mem_sum m 0xFE00 0xFEA0 ) )
            ( string_push_char fl 10 ) ( nurl_print ( string_data fl ) )
        } {}
        = fr + fr 1
    }
    : String ln ( string_with_cap 160 )
    ( string_push_str ln `A=` ) ( ls_pushhex2 ln ra ) ( ls_pushhex2 ln rf )
    ( string_push_str ln ` BC=` ) ( ls_pushhex2 ln rb ) ( ls_pushhex2 ln rc )
    ( string_push_str ln ` HL=` ) ( ls_pushhex2 ln rh ) ( ls_pushhex2 ln rl )
    ( string_push_str ln ` SP=` ) ( ls_pushhex4 ln sp )
    ( string_push_str ln ` PC=` ) ( ls_pushhex4 ln pc )
    ( string_push_str ln ` WRAM=` ) ( ls_pushhex8 ln ( mem_sum m 0xC000 0xE000 ) )
    ( string_push_str ln ` VRAM=` ) ( ls_pushhex8 ln ( mem_sum m 0x8000 0xA000 ) )
    ( string_push_str ln ` OAM=` ) ( ls_pushhex8 ln ( mem_sum m 0xFE00 0xFEA0 ) )
    ( string_push_char ln 10 ) ( nurl_print ( string_data ln ) )
    ( string_clear ln )
    : ~ i a 0xC000
    ~ < a 0xE000 {
        ( ls_pushhex2 ln ( pb m a ) )
        = a + a 1
        ? == 0 & a 63 { ( nurl_print ( string_data ln ) ) ( string_clear ln ) } {}
    }
    ( string_push_char ln 10 ) ( nurl_print ( string_data ln ) )
    ^ 0
}

@ inject_run s rompath s statepath i nframes → i {
    : !( Vec u ) IoErr rr ( read_file_bytes rompath )
    : ( Vec u ) rom ?? rr {
        F _ → { ( nurl_print `cannot read ROM\n` ) ^ 2 }
        T r → r
    }
    : GbMem mem ( gb_memory ( vec_len [u] rom ) )
    : ~ Gb m ( cart_load mem ( slice_from_vec [u] rom ) )
    : !( Vec u ) IoErr sr ( read_file_bytes statepath )
    ?? sr {
        F _ → { ( nurl_print `cannot read state\n` ) ^ 2 }
        T st → { ^ ( inject_apply m ( slice_from_vec [u] st ) nframes ) }
    }
}

@ trace_run s rompath i fromf i nsteps → i {
    : !( Vec u ) IoErr rr ( read_file_bytes rompath )
    : ( Vec u ) rom ?? rr {
        F _ → { ( nurl_print `cannot read ROM\n` ) ^ 2 }
        T r → r
    }
    : GbMem mem ( gb_memory ( vec_len [u] rom ) )
    : ~ Gb m ( cart_load mem ( slice_from_vec [u] rom ) )
    ~ < g_frames fromf { ( run_one_frame m ) }
    : ~ i k 0
    ~ < k nsteps {
        : String ln ( string_with_cap 96 )
        ( string_push_str ln `B` ) ( ls_pushhex2 ln g_rombank )
        ( string_push_str ln ` PC=` ) ( ls_pushhex4 ln pc )
        ( string_push_str ln ` OP=` ) ( ls_pushhex2 ln ( rd8 m pc ) )
        ( string_push_str ln ` AF=` ) ( ls_pushhex2 ln ra ) ( ls_pushhex2 ln rf )
        ( string_push_str ln ` BC=` ) ( ls_pushhex2 ln rb ) ( ls_pushhex2 ln rc )
        ( string_push_str ln ` DE=` ) ( ls_pushhex2 ln rd ) ( ls_pushhex2 ln re )
        ( string_push_str ln ` HL=` ) ( ls_pushhex2 ln rh ) ( ls_pushhex2 ln rl )
        ( string_push_str ln ` SP=` ) ( ls_pushhex4 ln sp )
        ( string_push_char ln 10 ) ( nurl_print ( string_data ln ) )
        // Drive the REAL execution path. The previous hand-rolled
        // step/tick_timer/tick_ppu sequence here was a stale copy of an
        // older cpu_advance — it diverged (HALT never woke), so traces
        // didn't reflect actual emulator behaviour.
        ( cpu_advance m )
        = k + k 1
    }
    ^ 0
}

@ main → i {
    : ( Vec String ) args ( env_args_list )
    ? < ( vec_len [String] args ) 4 {
        ( nurl_print `usage: gbtrace <rom> --fp|--inject|--injfree|--trace <arg> [arg2]\n` )
        ^ 2
    } {}
    : ~ s path ``
    : ~ s mode ``
    ?? ( vec_get [String] args 1 ) { T a → = path ( string_data a ) F _ → {} }
    ?? ( vec_get [String] args 2 ) { T a → = mode ( string_data a ) F _ → {} }
    ? ( nurl_str_eq mode `--fp` ) {
        : ~ i nf 200
        ?? ( vec_get [String] args 3 ) { T b → = nf ( nurl_str_to_int ( string_data b ) ) F _ → {} }
        ^ ( fp_run path nf )
    } {}
    ? ( nurl_str_eq mode `--inject` ) {
        : ~ s sp ``
        ?? ( vec_get [String] args 3 ) { T b → = sp ( string_data b ) F _ → {} }
        ^ ( inject_run path sp 1 )
    } {}
    ? ( nurl_str_eq mode `--injfree` ) {
        : ~ s sp ``
        : ~ i nf 1
        ?? ( vec_get [String] args 3 ) { T b → = sp ( string_data b ) F _ → {} }
        ?? ( vec_get [String] args 4 ) { T b → = nf ( nurl_str_to_int ( string_data b ) ) F _ → {} }
        ^ ( inject_run path sp nf )
    } {}
    ? ( nurl_str_eq mode `--trace` ) {
        : ~ i ff 0
        : ~ i ns 100
        ?? ( vec_get [String] args 3 ) { T b → = ff ( nurl_str_to_int ( string_data b ) ) F _ → {} }
        ?? ( vec_get [String] args 4 ) { T b → = ns ( nurl_str_to_int ( string_data b ) ) F _ → {} }
        ^ ( trace_run path ff ns )
    } {}
    ( nurl_print `unknown mode\n` )
    ^ 2
}
