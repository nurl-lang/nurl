// pathtrace/sky.nu — what is behind everything, as pictures round about, and a
// table to pick the bright places by.
//
// `whole` is the sky as light falls from it, clouds and all; `clear` what lies behind
// the clouds, which a ray from the eye walks through itself. A sky that is computed is
// made again whenever the sun, the clouds or the eye have moved.

$ `stdlib/core/vec.nu`
$ `deps/gpukit/src/checked.nu`
$ `deps/scene3d/src/scene.nu`
$ `bake.nu`
$ `air.nu`
$ `night.nu`

// What the sun gives above the air, W/m² by channel in this package's measure.
: f SUN_IRRADIANCE 20.0

: SkyMap {
    i w
    i h
    GkBuf whole  // r g b of a pixel, then its share of the light times the number of pixels
    GkBuf clear
    GkBuf keep
    GkBuf other
    GkBuf table  // of the air
    GkBBuf noise  // of the clouds
    GkBuf weather
    GkBuf shade
    GkBuf cp
    f sum
    V3 sun_dir
    V3 sun_power
    f sun_size
    V3 up  // mean radiance of the clear sky above
    b clouds
    b made
    Sky was
    V3 eye
}

@ sky_map_new GpuKit kit → SkyMap {
    ^ @ SkyMap {
        0 0 ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 ) ( gk_bbuf_new kit 16 ) ( gk_dbuf_new kit 4 GK_F32 ) ( gk_dbuf_new kit 4 GK_F32 ) ( gk_dbuf_new kit 36 GK_F32 )
        0.0 ( v3 0.0 1.0 0.0 ) ( v3_zero ) 0.00465 ( v3_zero ) F F ( sky_color ( v3_zero ) ) ( v3_zero )
    }
}

@ __same3 V3 a V3 b f eps → b { ^ <= ( v3_dist a b ) eps }

@ __same_sky Sky a Sky b → b {
    : Clouds x . a clouds
    : Clouds y . b clouds
    ^ & & & & ( __same3 . a sun . b sun 0.0 ) ( __same3 . a color . b color 0.0 ) & == . a haze . b haze == . a sun_gain . b sun_gain & == . a gain . b gain == . a turn . b turn
    & & & & == . x cover . y cover == . x base . y base & == . x top . y top == . x density . y density & == . x size . y size ( __same3 . x move . y move 0.0 )
    & & == . a stars . b stars == . a aurora . b aurora == . a aurora_time . b aurora_time
}

// `b` is a buffer of n numbers from here on, what it holds aside.
@ __buf_size GpuKit kit inout GkBuf b i n → v {
    ? & ( gk_buf_ok b ) == . b n n {} { = b ( gk_dbuf_new kit n GK_F32 ) }
}

@ __f3 ( Vec f32 ) v i k → V3 { ^ @ V3 { # f ( vec_at [f32] v k ) # f ( vec_at [f32] v + k 1 ) # f ( vec_at [f32] v + k 2 ) } }

// The air's extinction and what is left of sunlight at height h, as in air.nu.
@ sun_left f h f mu f haze → V3 {
    : f re 6360000.0
    : f r + re h
    ? & < mu 0.0 > + - * re re * r r * * r r * mu mu 0.0 { ^ ( v3_zero ) } {}
    : f len - ( float_sqrt + - * 6460000.0 6460000.0 * r r * * r r * mu mu ) * r mu
    : ~ V3 t ( v3_zero )
    : ~ f prev 0.0
    : ~ i k 0
    ~ < k 40 {
        : f x / + # f k 1.0 40.0
        : f e * len * x x
        : f ds - e prev
        : f m + prev * 0.5 ds
        = prev e
        : f a - ( float_sqrt + + * m m * r r * 2.0 * r * mu m ) re
        : f ry ( float_exp / - 0.0 a 8000.0 )
        : f mi * haze ( float_exp / - 0.0 a 1200.0 )
        : f oz ( f_max 0.0 - 1.0 / ( float_abs - a 25000.0 ) 15000.0 )
        : V3 ext ( v3_add ( v3_scale ( v3 0.000005802 0.000013558 0.0000331 ) ry ) ( v3_add ( v3_all * 0.00000444 mi ) ( v3_scale ( v3 0.00000065 0.000001881 0.000000085 ) oz ) ) )
        = t ( v3_mad t ext ds )
        = k + k 1
    }
    ^ @ V3 { ( float_exp - 0.0 . t x ) ( float_exp - 0.0 . t y ) ( float_exp - 0.0 . t z ) }
}

// Ready for a frame seen from `eye`. F on a device error.
@ sky_map_ready GpuKit kit inout SkyMap m Sky s V3 eye → b {
    // (a hundred metres of the way make no other sky)
    ? & & . m made ( __same_sky s . m was ) ( __same3 eye . m eye 100.0 ) { ^ T } {}
    = . m was ( mem_dup s )
    = . m eye eye
    = . m made T
    ? . s physical {} { ^ ( __sky_picture kit m s ) }
    ^ ( __sky_physical kit m s eye )
}

@ __sky_picture GpuKit kit inout SkyMap m Sky s → b {
    : b pic & & > . s w 0 > . s h 0 >= ( vec_len [f32] . s picture ) * 3 * . s w . s h
    : i w ? pic . s w 32
    : i h ? pic . s h 16
    : ( Vec f32 ) px ( vec_with_cap [f32] * 4 * w h )
    : i shift ? pic # i ( float_round * / . s turn 6.283185307179586 # f w ) 0
    : ~ i y 0
    ~ < y h {
        : ~ i x 0
        ~ < x w {
            : i sx % + % - x shift w w w
            ( put3w px ? pic ( v3_scale ( at3 . s picture + * y w sx ) . s gain ) . s color 0.0 )
            = x + x 1
        }
        = y + y 1
    }
    = . m w w
    = . m h h
    = . m clouds F
    = . m sun_power ( v3_zero )
    ? ( __weights kit m px ) {} { ^ F }
    // (nothing stands before a picture: both are one)
    = . m clear ( mem_dup . m whole )
    ^ T
}

// The shares of the pixels, their table, and all of it to the device.
@ __weights GpuKit kit inout SkyMap m ( Vec f32 ) px → b {
    : i w . m w
    : i h . m h
    : i n * w h
    : ( Vec f ) weight ( vec_with_cap [f] n )
    : ~ i y 0
    ~ < y h {
        : f st ( float_sin * 3.141592653589793 / + # f y 0.5 # f h )
        : ~ i x 0
        ~ < x w { ( vec_push [f] weight * st ( f_max 0.0 ( luminance ( __f3 px * 4 + * y w x ) ) ) ) = x + x 1 }
        = y + y 1
    }
    // (each place also gets a little of the light of all: one that a coarse picture
    // shows as black is still looked at)
    : ~ f all 0.0
    ~ x weight { = all + all x }
    : ~ i k 0
    ~ < k n { ( vec_put [f] weight k + ( vec_at [f] weight k ) / * 0.02 all # f n ) = k + k 1 }
    : Alias a ( alias_new weight )
    = k 0
    ~ < k n {
        ? > . a sum 0.0 { ( vec_put [f32] px + * 4 k 3 # f32 / * ( vec_at [f] weight k ) # f n . a sum ) } {}
        = k + k 1
    }
    : ( Vec f32 ) other ( vec_with_cap [f32] n )
    ~ o . a other { ( vec_push [f32] other # f32 # f # i o ) }
    = . m sum . a sum
    ( __buf_size kit . m whole * 4 n )
    ( __buf_size kit . m keep n )
    ( __buf_size kit . m other n )
    ^ & & ( gk_dbuf_upload_bytes kit . m whole ( gpu_bytes_f32 ( slice_from_vec [f32] px ) ) )
    ( gk_dbuf_upload_bytes kit . m keep ( gpu_bytes_f32 ( slice_from_vec [f32] . a keep ) ) )
    ( gk_dbuf_upload_bytes kit . m other ( gpu_bytes_f32 ( slice_from_vec [f32] other ) ) )
}

@ _ran inout GkCall c b good → b {
    ? & ! good != 0 ( nurl_str_len ( gk_checked_error c ) ) { ( nurl_eprintln ( gk_checked_error c ) ) } {}
    ^ good
}

@ __joined s a s b → String { : ~ String o ( string_from a ) ( string_push_str o b ) ^ o }

@ __sky_physical GpuKit kit inout SkyMap m Sky s V3 eye → b {
    : i w 512
    : i h 256
    : i n * w h
    : f gain * SUN_IRRADIANCE . s sun_gain
    : f eh ( f_clamp . eye y 1.0 50000.0 )
    = . m w w
    = . m h h
    = . m sun_dir . s sun
    = . m sun_power ( v3_scale ( sun_left eh . . s sun y . s haze ) gain )
    = . m sun_size 0.00465
    ( __buf_size kit . m table 4096 )
    // (a clear sky that is the whole one's own buffer is a picture's)
    = . m clear ( gk_dbuf_new kit * 4 n GK_F32 )
    = . m whole ( gk_dbuf_new kit * 4 n GK_F32 )
    : ~ GkCall c1 ( gk_call_new )
    ( gk_call_dev c1 `out` . m table ) ( gk_call_f64 c1 `haze` . s haze )
    ? ( _ran c1 ( gk_run_checked_dev kit c1 `sky_table` ( string_data ( __joined ( _air_src ) ( _air_table_src ) ) ) 4 256 ) ) {} { ^ F }
    : ~ GkCall c2 ( gk_call_new )
    ( gk_call_dev_in c2 `tab` . m table ) ( gk_call_dev c2 `out` . m clear )
    ( gk_call_f64 c2 `haze` . s haze ) ( gk_call_f64 c2 `gain` gain ) ( gk_call_f64 c2 `eye_h` eh )
    ( gk_call_f64 c2 `sun_x` . . s sun x ) ( gk_call_f64 c2 `sun_y` . . s sun y ) ( gk_call_f64 c2 `sun_z` . . s sun z )
    ( gk_call_i64 c2 `sky_w` w ) ( gk_call_i64 c2 `sky_h` h )
    ? ( _ran c2 ( gk_run_checked_dev kit c2 `sky_clear` ( string_data ( __joined ( _air_src ) ( _air_sky_src ) ) ) / n 256 256 ) ) {} { ^ F }
    : ( Vec f ) seen ( vec_zeroed [f] * 4 n )
    ? ( gk_dbuf_download kit . m clear seen ) {} { ^ F }
    // the light from above, by the cosine
    : ~ V3 up ( v3_zero )
    : ~ f all 0.0
    : ~ i y 0
    ~ < y / h 2 {
        : f th * 3.141592653589793 / + # f y 0.5 # f h
        : f a * ( float_sin th ) ( float_cos th )
        : ~ i x 0
        ~ < x w {
            : i k * 4 + * y w x
            = up ( v3_mad up @ V3 { ( vec_at [f] seen k ) ( vec_at [f] seen + k 1 ) ( vec_at [f] seen + k 2 ) } a )
            = all + all a
            = x + x 1
        }
        = y + y 1
    }
    = . m up ( v3_scale up / 1.0 all )
    : Clouds cl . s clouds
    = . m clouds & > . cl cover 0.0 > . cl top . cl base
    : V3 su ( v3_scale ( sun_left ( f_max 0.0 . cl base ) . . s sun y . s haze ) gain )
    : V3 dn ( v3_scale ( v3_add ( v3_scale su ( f_max 0.0 . . s sun y ) ) ( v3_scale . m up 3.141592653589793 ) ) 0.05 )
    : ( Vec f32 ) cp ( vec_with_cap [f32] 36 )
    ( put4 cp ? . m clouds . cl cover 0.0 . cl base . cl top . cl density )
    ( put4 cp ( f_max 100.0 . cl size ) . . cl move x . . cl move y . . cl move z )
    ( put4 cp . eye x . eye z 14000.0 0.0 )
    ( put3w cp . s sun 0.0 ) ( put3w cp su 0.0 ) ( put3w cp . m up 0.0 ) ( put3w cp dn 0.0 ) ( put3w cp eye 0.0 )
    : b dark < . . s sun y -0.03
    ( put4 cp ? dark . s stars 0.0 ? dark . s aurora 0.0 . s aurora_time 0.0 )
    ? ( gk_dbuf_upload_bytes kit . m cp ( gpu_bytes_f32 ( slice_from_vec [f32] cp ) ) ) {} { ^ F }
    ? . m clouds {
        ? < ( gk_bbuf_len . m noise ) 8388608 {
            = . m noise ( gk_bbuf_new kit 8388608 )
            : ~ GkCall c3 ( gk_call_new )
            ( gk_call_bytes c3 `out` . m noise ) ( gk_call_i64 c3 `seed` . cl seed )
            ? ( _ran c3 ( gk_run_checked_dev kit c3 `cloud_noise` ( string_data ( __joined ( _tiles_src ) ( _cloud_noise_src ) ) ) 8192 256 ) ) {} { ^ F }
            = . m weather ( gk_dbuf_new kit 4194304 GK_F32 )
            : ~ GkCall c6 ( gk_call_new )
            ( gk_call_dev c6 `out` . m weather ) ( gk_call_i64 c6 `seed` + . cl seed 77 )
            ? ( _ran c6 ( gk_run_checked_dev kit c6 `cloud_weather` ( string_data ( __joined ( _tiles_src ) ( _weather_src ) ) ) 4096 256 ) ) {} { ^ F }
        } {}
        ( __buf_size kit . m shade * * 256 256 24 )
        : ~ GkCall c4 ( gk_call_new )
        ( gk_call_bytes_in c4 `cn` . m noise ) ( gk_call_dev_in c4 `cw` . m weather ) ( gk_call_dev_in c4 `cp` . m cp ) ( gk_call_dev c4 `out` . m shade )
        ? ( _ran c4 ( gk_run_checked_dev kit c4 `cloud_shade` ( string_data ( __joined ( _cloud_src ) ( _cloud_shadow_src ) ) ) * 256 24 256 ) ) {} { ^ F }
    } {}
    : ~ GkCall c5 ( gk_call_new )
    ( gk_call_bytes_in c5 `cn` . m noise ) ( gk_call_dev_in c5 `cw` . m weather ) ( gk_call_dev_in c5 `cp` . m cp ) ( gk_call_dev_in c5 `cs` . m shade )
    ( gk_call_dev_in c5 `clear` . m clear ) ( gk_call_dev c5 `out` . m whole ) ( gk_call_i64 c5 `sky_w` w ) ( gk_call_i64 c5 `sky_h` h )
    : ~ String src ( __joined ( _cloud_src ) ( _hg_src ) )
    ( string_push_str src ( _cloud_walk_src ) )
    ( string_push_str src ( _h32_src ) )
    ( string_push_str src `float n_star = LD(cp, 32); float n_aur = LD(cp, 33); float n_time = LD(cp, 34);
` )
    ( string_push_str src ( _night_src ) )
    ( string_push_str src ( _sky_whole_src ) )
    ? ( _ran c5 ( gk_run_checked_dev kit c5 `sky_whole` ( string_data src ) / n 256 256 ) ) {} { ^ F }
    ? ( gk_dbuf_download kit . m whole seen ) {} { ^ F }
    : ( Vec f32 ) px ( vec_with_cap [f32] * 4 n )
    ~ x seen { ( vec_push [f32] px # f32 x ) }
    ^ ( __weights kit m px )
}
