// pathtrace/film.nu — light into a picture.
//
//   : Image im ( film_image r ( look_new ) )       one picture
//
//   : ~ Finish f ( finish_new r )                   a film: what is left of the noise
//   : Image im ( finish_image f r look k )          is smoothed over time, too

$ `stdlib/core/vec.nu`
$ `deps/vmath/src/color.nu`
$ `deps/image/src/core.nu`
$ `render.nu`
$ `finish.nu`
$ `stdlib/std/sort.nu`

: Look {
    f exposure  // stops
    f contrast
    f saturation
    f warmth  // -1 … 1: towards blue, towards orange
    f bloom  // the share of the light the lens spreads
    f vignette
    f grain
    f smooth  // 0: the film as it is; about 4 takes the noise away
}

@ look_new → Look { ^ @ Look { 0.0 1.35 1.25 0.0 0.035 0.25 0.012 4.0 } }

@ film_numbers Render r → ( Vec f ) {
    : ( Vec f ) v ( vec_zeroed [f] * 16 * . r width . r height )
    : b _d ( gk_dbuf_download . r kit . r film v )
    ^ v
}

// The exposure, in stops, that puts the picture's middle brightness at a grey card's:
// the mean of the logarithms over tiles of the picture, the darkest and the brightest
// tenth aside.
@ film_exposure Render r → f {
    : i side 16
    : i w / + . r width - side 1 side
    : i h / + . r height - side 1 side
    : i n * w h
    : GkBuf tiles ( gk_dbuf_new . r kit n GK_F32 )
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `film` . r film ) ( gk_call_dev c `out` tiles ) ( __size c r ) ( gk_call_i64 c `side` side ) ( gk_call_i64 c `tw` w ) ( gk_call_i64 c `th` h )
    ? ( __go . r kit c `film_tiles` ( _fin_tiles_src ) n ) {} { ^ 0.0 }
    : ( Vec f ) v ( vec_zeroed [f] n )
    ? ( gk_dbuf_download . r kit tiles v ) {} { ^ 0.0 }
    ( sort_by [f] v \ f a f b → i { ^ ? < a b -1 ? > a b 1 0 } )
    : ~ f sum 0.0
    : i lo / n 10
    : i hi - n lo
    : ~ i k lo
    ~ < k hi { = sum + sum ( vec_at [f] v k ) = k + k 1 }
    ^ ? > hi lo - -2.473931188 / sum # f - hi lo 0.0
}

// What is kept from frame to frame.
: Finish {
    GkBuf c0
    GkBuf c1
    GkBuf g0
    GkBuf a0
    GkBuf n0
    GkBuf n1
    GkBuf hc
    GkBuf hg
    GkBuf q0
    GkBuf q1
    GkBuf q2
    GkBuf q3
    GkBuf cam
    GkBuf out
    ( Vec f32 ) was  // the camera of the frame before; empty: there is none
}

@ finish_new Render r → Finish {
    : GpuKit k . r kit
    : i n * . r width . r height
    : i q * 4 * / + . r width 3 4 / + . r height 3 4
    ^ @ Finish {
        ( gk_dbuf_new k * 4 n GK_F32 ) ( gk_dbuf_new k * 4 n GK_F32 ) ( gk_dbuf_new k * 4 n GK_F32 ) ( gk_dbuf_new k * 4 n GK_F32 )
        ( gk_dbuf_new k n GK_F32 ) ( gk_dbuf_new k n GK_F32 ) ( gk_dbuf_new k * 4 n GK_F32 ) ( gk_dbuf_new k * 4 n GK_F32 )
        ( gk_dbuf_new k q GK_F32 ) ( gk_dbuf_new k q GK_F32 ) ( gk_dbuf_new k q GK_F32 ) ( gk_dbuf_new k q GK_F32 )
        ( gk_dbuf_new k 32 GK_F32 ) ( gk_dbuf_new k / + * 3 n 3 4 GK_F32 ) ( vec_new [f32] )
    }
}

@ __size inout GkCall c Render r → v { ( gk_call_i64 c `width` . r width ) ( gk_call_i64 c `height` . r height ) }

@ __go GpuKit kit inout GkCall c s name s src i n → b {
    ^ ( _ran c ( gk_run_checked_dev kit c name src / + n 255 256 256 ) )
}

@ __smooth GpuKit kit Render r Finish f GkBuf from GkBuf to i gap f strength → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `src` from ) ( gk_call_dev_in c `g0` . f g0 ) ( gk_call_dev_in c `a0` . f a0 ) ( gk_call_dev c `dst` to )
    ( __size c r ) ( gk_call_i64 c `gap` gap ) ( gk_call_f64 c `strength` strength )
    ^ ( __go kit c `film_smooth` ( _fin_smooth_src ) * . r width . r height )
}

@ __blur GpuKit kit Render r GkBuf from GkBuf to i across f sigma → b {
    : i w / + . r width 3 4
    : i h / + . r height 3 4
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `src` from ) ( gk_call_dev c `dst` to ) ( gk_call_i64 c `width` w ) ( gk_call_i64 c `height` h )
    ( gk_call_i64 c `across` across ) ( gk_call_f64 c `sigma` sigma )
    ^ ( __go kit c `film_blur` ( _fin_blur_src ) * w h )
}

// The picture of the film as it stands; `frame` numbers the grain. A device error
// gives a picture of no size.
@ finish_image inout Finish f Render r Look l i frame → Image {
    : GpuKit kit . r kit
    : i n * . r width . r height
    : Image none ( image_new 0 0 3 )
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `film` . r film ) ( gk_call_dev c `c0` . f c0 ) ( gk_call_dev c `g0` . f g0 ) ( gk_call_dev c `a0` . f a0 ) ( __size c r )
    ( gk_call_f64 c `unit` * 1.1 ( float_pow 2.0 . l exposure ) )
    ? ( __go kit c `film_split` ( _fin_split_src ) n ) {} { ^ none }
    // the frame before
    : b use & == ( vec_len [f32] . f was ) 16 > . l smooth 0.0
    : ( Vec f32 ) cams ( vec_with_cap [f32] 32 )
    ( vec_extend [f32] cams . r eye_words )
    ( vec_extend [f32] cams ? use . f was . r eye_words )
    ? ( gk_dbuf_upload_bytes kit . f cam ( gpu_bytes_f32 ( slice_from_vec [f32] cams ) ) ) {} { ^ none }
    : ~ GkCall t ( gk_call_new )
    ( gk_call_dev_in t `c0` . f c0 ) ( gk_call_dev_in t `g0` . f g0 ) ( gk_call_dev_in t `a0` . f a0 ) ( gk_call_dev_in t `hc` . f hc ) ( gk_call_dev_in t `hg` . f hg ) ( gk_call_dev_in t `hn` . f n0 )
    ( gk_call_dev_in t `cam` . f cam ) ( gk_call_dev t `c1` . f c1 ) ( gk_call_dev t `n1` . f n1 ) ( __size t r ) ( gk_call_i64 t `use` ? use 1 0 )
    ? ( __go kit t `film_time` ( _fin_time_src ) n ) {} { ^ none }
    ? & & ( gk_dbuf_copy kit . f hc . f c1 ) ( gk_dbuf_copy kit . f hg . f g0 ) ( gk_dbuf_copy kit . f n0 . f n1 ) {} { ^ none }
    = . f was ( vec_clone [f32] . r eye_words )
    // five rounds: c1 → c0 → c1 …
    ? > . l smooth 0.0 {
        : ~ i k 0
        ~ < k 5 {
            : b even == % k 2 0
            ? ( __smooth kit r f ? even . f c1 . f c0 ? even . f c0 . f c1 << 1 k . l smooth ) {} { ^ none }
            = k + k 1
        }
    } { ? ( gk_dbuf_copy kit . f c0 . f c1 ) {} { ^ none } }
    // what the lens spreads, near and far
    : ~ GkCall q ( gk_call_new )
    ( gk_call_dev_in q `src` . f c0 ) ( gk_call_dev_in q `a0` . f a0 ) ( gk_call_dev q `dst` . f q0 ) ( __size q r )
    ? ( __go kit q `film_quarter` ( _fin_quarter_src ) n ) {} { ^ none }
    : f u / # f . r height 1080.0
    : b glow & & & & & ( __blur kit r . f q0 . f q3 1 * 1.6 u ) ( __blur kit r . f q3 . f q1 0 * 1.6 u )
    ( __blur kit r . f q1 . f q3 1 * 6.0 u ) ( __blur kit r . f q3 . f q2 0 * 6.0 u )
    ( __blur kit r . f q2 . f q0 1 * 22.0 u ) ( __blur kit r . f q0 . f q3 0 * 22.0 u )
    ? glow {} { ^ none }
    : ~ GkCall o ( gk_call_new )
    ( gk_call_dev_in o `src` . f c0 ) ( gk_call_dev_in o `a0` . f a0 ) ( gk_call_dev_in o `b1` . f q1 ) ( gk_call_dev_in o `b2` . f q2 ) ( gk_call_dev_in o `b3` . f q3 )
    ( gk_call_bytes o `out` ( gk_bbuf_of . f out 0 * 4 . . f out n ) ) ( __size o r ) ( gk_call_i64 o `frame` frame )
    ( gk_call_f64 o `bloom` . l bloom ) ( gk_call_f64 o `vignette` . l vignette )
    ( gk_call_f64 o `warm_r` ( float_pow 2.0 * 0.35 . l warmth ) ) ( gk_call_f64 o `warm_b` ( float_pow 2.0 * -0.35 . l warmth ) )
    ( gk_call_f64 o `contrast` . l contrast ) ( gk_call_f64 o `saturation` . l saturation ) ( gk_call_f64 o `grain` . l grain )
    ? ( __go kit o `film_tone` ( _fin_tone_src ) n ) {} { ^ none }
    : ( Vec u ) px ( vec_zeroed [u] * 4 . . f out n )
    ? ( gk_dbuf_download_bytes kit . f out ( slice_from_vec [u] px ) ) {} { ^ none }
    : b _t ( vec_truncate [u] px * 3 n )
    ^ ( image_of . r width . r height 3 px )
}

@ film_image Render r Look l → Image {
    : ~ Finish f ( finish_new r )
    ^ ( finish_image f r l 0 )
}
