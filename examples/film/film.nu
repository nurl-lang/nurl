// film.nu — the film: 77 seconds, 60 frames a second, 1080 × 1920.
//
//   film <first> <last>          raw RGB frames on standard output
//   film at <frame> <frame> …    only these frames
//
// The sound is made by sound.nu, the narrator by voice.nu, from the same
// timeline.txt this program reads its cues from.

$ `kit.nu`
$ `s_open.nu`
$ `s_error.nu`
$ `s_cert.nu`
$ `s_race.nu`
$ `s_runs.nu`
$ `s_reveal.nu`
$ `s_end.nu`

: f FPS 60.0

// SAFETY: c, tmp and p are W × H, and main has loaded everything.
raw @ scene Cv c Cv tmp * Pen p f t f shutter i frame i sub → v {
    ? < t 5.75 { ( hall c t shutter frame ) ( hall_type c p t ) ^ } {}
    ? < t 13.85 { ( name c p t sub ) ^ } {}
    ? < t 23.95 { ( mistake c p t frame ) ^ } {}
    ? < t 37.85 { ( certificate c p t frame ) ^ } {}
    ? < t 48.25 { ( race c p t frame ) ^ } {}
    ? < t 55.0 { ( runs c p t frame ) ^ } {}
    ? < t 66.2 { ( reveal c tmp p t frame ) ^ } {}
    ( ending c p t sub )
}
// The source scrolls by; when it stops, the middle row is line `You are inside`.
// SAFETY: main has loaded the grid.
raw @ slip_row i n → i { ^ + - ( find_line `// You are inside this program.` ) 30 / - n SLIP 6 }
// What is done to the finished picture: the slips that give the secret away.
// SAFETY: c and tmp are W × H, and main has loaded everything.
raw @ slip Cv c Cv tmp f t i n → v {
    : f h ( cue `b2` 4 )
    ? & > t h < t + h 0.95 {
        : f k * ( ramp h + h 0.10 t ) - 1.0 ( ramp + h 0.70 + h 0.95 t )
        ( codeify c 1 0 H k ( slip_row n ) 3.4 0.10 )
        ? | < t + h 0.14 > t + h 0.78 { ( tear c tmp 0.8 / n 3 ) } {}
    } {}
    : f a ( cue `c1` 17 )
    ? & > t a < t + a 0.45 { ( tear c tmp * 0.9 ( hit t a 0.4 ) / n 3 ) } {}
}
// ─────────────────────────────────────────────────────────────────

// You are inside this program.

// ─────────────────────────────────────────────────────────────────

// How far the scene steps back behind the caption.
@ scrim f t → f {
    ? < t 13.85 { ^ 0.0 } {}
    ? & > t 55.0 < t 57.3 { ^ 0.97 } {}
    ? < t 62.65 { ^ 0.9 } {}
    ^ 0.0
}
// How many moments a frame is made of: more while things move fast.
@ moments f t → i {
    ? | < t 5.75 & > t 55.0 < t 66.2 { ^ 1 } {}
    ? | & > t 9.0 < t 13.9 > t 74.5 { ^ 2 } {}
    ^ 4
}

// SAFETY: c, acc and p are W × H, out holds their pixels, and main has loaded
// everything.
raw @ frame_at Cv c Cv acc * Pen p i n * u out → b {
    : f t / # f n FPS
    : f shutter / 0.5 FPS
    : i m ( moments t )
    ? == m 1 { ( scene c acc p t shutter n 0 ) } {
        ( cv_clear acc )
        : ~ i k 0
        ~ < k m { ( scene c acc p + t * shutter / # f k # f m shutter n k ) ( cv_add acc c / 1.0 # f m ) = k + k 1 }
        ( cv_copy c acc )
    }
    ( slip c acc t n )
    ( captions c p t 372.0 ? > t ENDT 0.0 1.0 ( scrim t ) )
    ( bloom c 0.055 )
    ( grade c out n 0.16 2.2 )
    ( keep out n )
    ^ ( put_frame out * 3 * W H )
}

// SAFETY: everything is made here, in the order it is needed and W × H in
// size, and lasts as long as the program.
unsafe @ main → i {
    ( fx_init W H )
    = g_u5 # s ( font_load `assets/ui500.ttf` ) = g_u6 # s ( font_load `assets/ui600.ttf` )
    = g_u8 # s ( font_load `assets/ui800.ttf` ) = g_m5 # s ( font_load `assets/jbm500.ttf` )
    = g_m8 # s ( font_load `assets/jbm800.ttf` )
    ( timeline_load `timeline.txt` )
    ( grid_load `assets/source.txt` )
    ( keep_open )
    : Cv c ( cv_new W H ) : Cv acc ( cv_new W H )
    : *Pen p ( pen_new W H )
    : *u out # *u ( nurl_alloc * 3 * W H )
    : i n ( nurl_argc )
    ? < n 3 { ( nurl_eprintln `usage: film <first> <last> | film at <frame> …` ) ^ 2 } {}
    ? ( same ( nurl_argv 1 ) `at` ) {
        : ~ i k 2
        ~ < k n { ? ( frame_at c acc p ( nurl_str_to_int ( nurl_argv k ) ) out ) {} { ^ 1 } = k + k 1 }
        ^ 0
    } {}
    : ~ i f ( nurl_str_to_int ( nurl_argv 1 ) )
    : i last ( nurl_str_to_int ( nurl_argv 2 ) )
    ~ <= f last { ? ( frame_at c acc p f out ) {} { ^ 1 } = f + f 1 }
    ^ 0
}
