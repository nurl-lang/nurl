// doomfire.nu — Classic Doom Fire Effect
//
// Lämpöpuskuri, paletti ja kehyspuskuri ovat Vec-taulukoita (vec_at /
// vec_put): rajat tarkistetaan, ei raakoja osoittimia, ja muisti
// vapautuu itsestään. Ikkuna tulee moduulista stdlib/ext/canvas.nu.

$ `stdlib/core/vec.nu`
$ `stdlib/ext/canvas.nu`

: i W 320
: i H 180
: i FPS 60

// ─── Satunnaisluvut: C-standardin esimerkki-rand(), 0..32767 ───
: ~ i RNG 1

@ rand_next → i {
    = RNG & + * RNG 1103515245 12345 2147483647
    ^ % / RNG 65536 32768
}

// N nollaa sisältävä Vec.
@ zeros i n → ( Vec i ) {
    : ~ ( Vec i ) v ( vec_new [i] )
    ( vec_reserve [i] v n )
    : ~ i k 0
    ~ < k n { ( vec_push [i] v 0 ) = k + k 1 }
    ^ v
}

// Luodaan 37 värin paletti (mustasta punaiseen, keltaiseen ja valkoiseen)
@ palette → ( Vec i ) {
    : ( Vec i ) pal ( zeros 37 )
    : ~ i p 0
    ~ < p 37 {
        : ~ i r 0 : ~ i g 0 : ~ i b 0

        ? < p 13 {
            = r * p 21
        } {
            ? < p 25 {
                = r 255
                = g * - p 12 21
            } {
                = r 255
                = g 255
                = b * - p 24 21
            }
        }

        // Estetään ylivuodot varotoimena
        ? > r 255 { = r 255 } {}
        ? > g 255 { = g 255 } {}
        ? > b 255 { = b 255 } {}

        // Pakataan NURLin ARGB-muotoon: 0xFF000000 | R<<16 | G<<8 | B
        ( vec_put [i] pal p | 4278190080 | | * r 65536 * g 256 b )
        = p + p 1
    }
    ^ pal
}

// Liekkialgoritmi: alimmalle riville maksimilämpö (36), ja lämpö
// levitetään alhaalta ylöspäin
@ burn ( Vec i ) fire → v {
    : i bottom_offset * - H 1 W
    : ~ i bx 0
    ~ < bx W {
        ( vec_put [i] fire + bottom_offset bx 36 )
        = bx + bx 1
    }

    : ~ i x 0
    ~ < x W {
        : ~ i y 1
        ~ < y H {
            : i src + * y W x
            : i pixel ( vec_at [i] fire src )

            ? == pixel 0 {
                // Jos pikseli on musta, yläpuolikin pysyy mustana
                ( vec_put [i] fire - src W 0 )
            } {
                // Arvotaan tuulen sivuttaissiirtymä (0-2) ja lämmön hiipuminen (0-1)
                : i r % ( rand_next ) 3
                : i heat - pixel & r 1

                // X-koordinaatti johon liekki siirtyy: x - r + 1
                : i dst_x + - x r 1

                // Kohdeindeksi muistissa
                : i dst + - - src W r 1

                // Varmistetaan ettei liekki kiedo ruudun reunojen yli
                ? & >= dst_x 0 < dst_x W {
                    ( vec_put [i] fire dst heat )
                } {}
            }
            = y + y 1
        }
        = x + x 1
    }
}

// Piirretään liekkipuskuri ruudulle paletin läpi: luetaan lämpötila ->
// haetaan väri -> kirjoitetaan ruudulle
@ paint ( Vec i ) fire ( Vec i ) pal ( Vec i ) fb → v {
    : i total_px ( vec_len [i] fire )
    : ~ i idx 0
    ~ < idx total_px {
        ( vec_put [i] fb idx ( vec_at [i] pal ( vec_at [i] fire idx ) ) )
        = idx + idx 1
    }
}

@ main → i {
    // Lämpöpuskuri (0 = musta, 36 = valkoinen/kuumin)
    : ( Vec i ) fire ( zeros * W H )
    : ( Vec i ) pal ( palette )

    : ( Vec i ) fb ( canvas_open W H )
    : i frame_ms / 1000 FPS

    ~ ! ( canvas_should_close ) {
        ( burn fire )
        ( paint fire pal fb )
        ( canvas_present fb )
        ( canvas_sleep frame_ms )
    }

    ( canvas_close )
    ^ 0
}
