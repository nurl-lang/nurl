// starfield.nu — 3D Warp Speed Starfield with Motion Blur
// NURL Canvas demo.
//
// Tähtien koordinaatit ja kehyspuskuri ovat Vec-taulukoita (vec_at /
// vec_put): rajat tarkistetaan, ei raakoja osoittimia, ja muisti
// vapautuu itsestään. Ikkuna tulee moduulista stdlib/ext/canvas.nu.

$ `stdlib/core/vec.nu`
$ `stdlib/ext/canvas.nu`

// Suurempi resoluutio ja 60 FPS
: i W 640
: i H 360
: i FPS 60
: i NUM_STARS 1000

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

// 1. MOTION BLUR
// Koko ruudun mustaamisen sijaan himmennetään kaikkia pikseleitä.
@ fade ( Vec i ) fb → v {
    : i total_px ( vec_len [i] fb )
    : ~ i px_idx 0
    ~ < px_idx total_px {
        : i old ( vec_at [i] fb px_idx )
        // Maskataan 0x00FEFEFE (16711422) jotta kanavat eivät vuoda yli
        // ja jaetaan kahdella (bitti kerrallaan oikealle).
        : i masked & old 16711422
        : i faded / masked 2
        // Palautetaan läpinäkymätön alpha (0xFF000000 = 4278190080)
        ( vec_put [i] fb px_idx | 4278190080 faded )
        = px_idx + px_idx 1
    }
}

// 3. Tähtien päivitys ja piirto
@ fly ( Vec i ) stars_x ( Vec i ) stars_y ( Vec i ) stars_z ( Vec i ) fb i speed → v {
    : ~ i i 0
    ~ < i NUM_STARS {
        // Tähti liikkuu kameraa kohti
        ( vec_put [i] stars_z i - ( vec_at [i] stars_z i ) speed )

        // Jos tähti ohittaa kameran, nollataan se kauas taakse
        ? <= ( vec_at [i] stars_z i ) 0 {
            ( vec_put [i] stars_z i 1000 )
            ( vec_put [i] stars_x i - % ( rand_next ) 4000 2000 )
            ( vec_put [i] stars_y i - % ( rand_next ) 4000 2000 )
        } {}

        // 3D -> 2D projektio (FOV-kerroin 300)
        : i z ( vec_at [i] stars_z i )
        : i sx + / W 2 / * ( vec_at [i] stars_x i ) 300 z
        : i sy + / H 2 / * ( vec_at [i] stars_y i ) 300 z

        // Piirretään pikseli vain, jos se on ruudun sisällä
        ? & & >= sx 0 < sx W & >= sy 0 < sy H {
            // Mitä lähempänä (pienempi z), sen kirkkaampi (0-255)
            : i intensity - 255 / * z 255 1000

            // Generoidaan tähdille vähän väriä indeksin mukaan
            : i c_mod % i 3
            // Sinertävä
            : i r ? == c_mod 1 / intensity 2 intensity
            // Kellertävä / normaali
            : i g ? == c_mod 1 / intensity 2 intensity
            // Valkoinen
            : i b ? == c_mod 2 / intensity 2 intensity

            // ARGB-pakkaus: 0xFF000000 | (r<<16) | (g<<8) | b
            : i color | 4278190080 | | * r 65536 * g 256 b

            ( vec_put [i] fb + * sy W sx color )
        } {}

        = i + i 1
    }
}

@ main → i {
    // Taulukot tähtien 3D-koordinaateille
    : ( Vec i ) stars_x ( zeros NUM_STARS )
    : ( Vec i ) stars_y ( zeros NUM_STARS )
    : ( Vec i ) stars_z ( zeros NUM_STARS )

    // Alustetaan tähdet satunnaisiin paikkoihin
    : ~ i init_idx 0
    ~ < init_idx NUM_STARS {
        // Arvotaan X ja Y väliltä -2000 ... 2000
        ( vec_put [i] stars_x init_idx - % ( rand_next ) 4000 2000 )
        ( vec_put [i] stars_y init_idx - % ( rand_next ) 4000 2000 )
        // Arvotaan Z (syvyys) väliltä 1 ... 1000
        ( vec_put [i] stars_z init_idx + 1 % ( rand_next ) 1000 )
        = init_idx + init_idx 1
    }

    : ( Vec i ) fb ( canvas_open W H )
    : i frame_ms / 1000 FPS
    : ~ i t 0

    ~ ! ( canvas_should_close ) {
        ( fade fb )

        // 2. Sykkivä vauhti "warp-moottorille" (kolmioaalto)
        : i cycle % t 100
        : i speed + 5 ? < cycle 50 cycle - 100 cycle

        ( fly stars_x stars_y stars_z fb speed )

        ( canvas_present fb )
        ( canvas_sleep frame_ms )
        = t + t 1
    }

    ( canvas_close )
    ^ 0
}
