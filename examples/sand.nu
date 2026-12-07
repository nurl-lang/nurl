// sand.nu — Interaktiivinen Falling Sand -simulaatio
//
// Verkko ja kehyspuskuri ovat Vec-taulukoita (vec_at / vec_put): rajat
// tarkistetaan, ei raakoja osoittimia, ja muisti vapautuu itsestään.
// Ikkuna ja hiiri tulevat moduulista stdlib/ext/canvas.nu.

$ `stdlib/core/vec.nu`
$ `stdlib/ext/canvas.nu`

: i W 320
: i H 180
: i FPS 60

// Hiekan väri (Kullanvärinen keltainen, 0xFFEEDD88)
: i COL_SAND 4293844360
// Taustan väri (Musta, 0xFF000000)
: i COL_BG 4278190080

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

// 1. INPUT: Piirretään hiekkaa hiirellä — pieni "sivellin" (5x5 neliö
// hiiren ympärille)
@ spray ( Vec i ) grid i mx i my → v {
    : ~ i dy - 0 2
    ~ <= dy 2 {
        : ~ i dx - 0 2
        ~ <= dx 2 {
            : i px + mx dx
            : i py + my dy

            // Varmistetaan, että pysytään ruudulla
            ? & & & >= px 0 < px W >= py 0 < py H {
                // Lisätään hiekkaa satunnaisesti (spray-efekti)
                ? == % ( rand_next ) 3 0 {
                    ( vec_put [i] grid + * py W px 1 )
                } {}
            } {}
            = dx + dx 1
        }
        = dy + dy 1
    }
}

// 2. FYSIIKKA: Päivitetään hiekanjyvät
// TÄRKEÄÄ: Hiekka pitää käydä läpi ALHAALTA YLÖS, jottei sama
// jyvä putoa koko ruudun mitalta yhden framen aikana!
@ fall ( Vec i ) grid → v {
    : ~ i y - H 2
    ~ >= y 0 {
        : ~ i x 0
        ~ < x W {
            : i src_idx + * y W x

            // Jos solussa on hiekkaa...
            ? == ( vec_at [i] grid src_idx ) 1 {
                : i down_idx + * + y 1 W x

                // Vaihtoehto A: Suoraan alla on tyhjää
                ? == ( vec_at [i] grid down_idx ) 0 {
                    ( vec_put [i] grid down_idx 1 )
                    ( vec_put [i] grid src_idx 0 )
                } {
                    // Vaihtoehto B: Alla on varattu, kokeillaan viistoon
                    // Tarkistetaan, ollaanko reunalla ja onko tilaa
                    : b can_l & > x 0 == ( vec_at [i] grid - down_idx 1 ) 0
                    : b can_r & < x - W 1 == ( vec_at [i] grid + down_idx 1 ) 0

                    ? & can_l can_r {
                        // Molemmat vapaana: valitaan suunta satunnaisesti
                        // ettei hiekka kasaudu luonnottomasti vain toiselle puolelle
                        ? == % ( rand_next ) 2 0 {
                            ( vec_put [i] grid - down_idx 1 1 )
                        } {
                            ( vec_put [i] grid + down_idx 1 1 )
                        }
                        ( vec_put [i] grid src_idx 0 )
                    } {
                        // Vain toinen vapaana
                        ? can_l {
                            ( vec_put [i] grid - down_idx 1 1 )
                            ( vec_put [i] grid src_idx 0 )
                        } {
                            ? can_r {
                                ( vec_put [i] grid + down_idx 1 1 )
                                ( vec_put [i] grid src_idx 0 )
                            } {}
                        }
                    }
                }
            } {}
            = x + x 1
        }
        = y - y 1
    }
}

// 3. PIIRTO: Siirretään grid framebufferiin
@ paint ( Vec i ) grid ( Vec i ) fb → v {
    : i total_px ( vec_len [i] grid )
    : ~ i idx 0
    ~ < idx total_px {
        ( vec_put [i] fb idx ? == ( vec_at [i] grid idx ) 1 COL_SAND COL_BG )
        = idx + idx 1
    }
}

@ main → i {
    // Simulaatioverkko: 0 = tyhjä, 1 = hiekka
    : ( Vec i ) grid ( zeros * W H )

    : ( Vec i ) fb ( canvas_open W H )
    : i frame_ms / 1000 FPS

    ~ ! ( canvas_should_close ) {
        : i mx ( canvas_mouse_x )
        : i my ( canvas_mouse_y )
        ? ( canvas_mouse_btn ) { ( spray grid mx my ) } {}
        ( fall grid )
        ( paint grid fb )

        ( canvas_present fb )
        ( canvas_sleep frame_ms )
    }

    ( canvas_close )
    ^ 0
}
