// examples/north/north.nu — "The North", a film of about a minute: night, dawn, forest,
// flight, autumn, fire, snow and night again. Land, plants, weather, fire, light and
// sound all come from numbers in this file.
//
//   north film OUT.mp4 [WIDTH HEIGHT PATHS]      the whole film
//   north shot K OUT.mp4 [WIDTH HEIGHT PATHS [SECONDS]]   one shot of it, 1 … 8
//   north still K T OUT.png [WIDTH HEIGHT PATHS] one picture, T seconds into shot K
//
// From the package's directory:  nurl examples/north/north.nu north && ./north film north.mp4

$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/float.nu`
$ `deps/image/src/image.nu`
$ `deps/worldgen/src/worldgen.nu`
$ `src/studio.nu`
$ `src/living.nu`
$ `src/sound.nu`

: i SHOTS 8

@ seconds_of i k → f { ^ ?? k { 1 → 8.0 2 → 8.0 3 → 9.0 4 → 10.0 5 → 8.0 6 → 9.0 7 → 7.0 _ → 9.0 } }

@ sun_at f height f around → V3 {
    : f h * 0.017453292519943295 height
    : f a * 0.017453292519943295 around
    ^ ( v3 * ( float_cos h ) ( float_sin a ) ( float_sin h ) - 0.0 * ( float_cos h ) ( float_cos a ) )
}

// The direction from a to b, degrees, 0 at -Z, 90 at +X.
@ heading V3 a V3 b → f { ^ / ( float_atan2 - . b x . a x - . a z . b z ) 0.017453292519943295 }

// ── a place to film in ──

: Stage { Scene scene World world i cam }

@ stage_new GpuKit kit Plan p ( @ ( Vec V3 ) World ) way Wild wild → Stage {
    : World w ( world_new kit p )
    : ~ Scene sc ( scene_new `north` )
    ( world_ground_into sc kit w )
    : ( Vec V3 ) marks ( way w )
    : Census _c ( world_life_into sc kit w marks wild )
    : i c ( scene_camera sc ( camera_new `camera` 0.7 ) )
    : i cam ( scene_put sc `camera` ( camera_at c ) ( v3_zero ) )
    ^ @ Stage { sc w cam }
}

// (every shot's look starts from this one)
@ north_look inout Look l → v { = . l smooth 2.2 = . l grain 0.009 }

@ look_from inout Scene sc i cam V3 from V3 to f fov f lens f focus → v {
    ( scene_aim sc cam from to )
    ( scene_lens sc cam * 0.017453292519943295 fov lens focus )
}

@ water_time inout Scene sc f t f wave f length → v {
    ? == 0 ( vec_len [Ground] . sc grounds ) { ^ } {}
    : ~ Ground g ( mem_dup ( vec_at [Ground] . sc grounds 0 ) )
    = . . g wet time t
    = . . g wet wave wave
    = . . g wet length length
    ( vec_put [Ground] . sc grounds 0 g )
}

@ one_place V3 p → ( Vec V3 ) { : ( Vec V3 ) v ( vec_new [V3] ) ( vec_push [V3] v p ) ^ v }

// What a shot is made with: the studio takes it, or one picture is drawn of it.
: Order { b still f at String out f only }  // `only`: of a shot, seconds; 0: all of it

@ __done ! v String r → b { ^ ?? r { T _ → T F why → { ( nurl_eprintln ( string_data why ) ) F } } }

@ film_or_still inout Studio st Order o inout Scene sc i k ( @ i inout Scene inout Look f ) each → b {
    ? . o still {
        ?? ( studio_still . st shot sc . o at each ) {
            T im → { ^ ?? ( write_file_bytes ( string_data . o out ) ( png_encode im ) ) { T _ → T F _ → F } }
            F why → { ( nurl_eprintln ( string_data why ) ) ^ F }
        }
    } {}
    ^ ( __done ( studio_shot st sc ? > . o only 0.0 . o only ( seconds_of k ) each ) )
}

// ── the shots ──

// 1. Northern lights over a lake that hardly stirs.
@ shot_night GpuKit kit inout Studio st Order o → b {
    : ~ Plan p ( plan_new 7 )
    = . p autumn 0.8
    : Stage pl ( stage_new kit p \ World w → ( Vec V3 ) { ^ ( one_place . ( world_find_lake w 0 ) eye ) } ( wild_new ) )
    : View v ( world_find_lake . pl world 0 )
    : i cam . pl cam
    : ~ Scene sc ( mem_dup . pl scene )
    = . sc sky ( sky_physical ( sun_at -19.0 20.0 ) 1.0 )
    = . . sc sky aurora 1.0
    : V3 ahead ( v3_unit ( v3_sub . v at . v eye ) )
    ^ ( film_or_still st o sc 1 \ inout Scene s inout Look l f t → i {
        ( north_look l )
        = . . s sky aurora_time + 24.0 * 1.6 t
        = . . s sky aurora + 0.7 * 0.5 ( ease_in_out / t 8.0 )
        ( water_time s t 0.0022 2.4 )
        : V3 from ( v3_add . v eye ( v3_mad ( v3 0.0 + 0.6 * 0.10 t 0.0 ) ahead * 0.5 t ) )
        ( look_from s cam from ( v3_add from ( v3 . ahead x + 0.20 * 0.004 t . ahead z ) ) 62.0 0.0 10.0 )
        = . l exposure -2.5
        = . l contrast 1.25
        ^ cam
    } )
}

// 2. The sun comes up through the mist of the same lake, an hour in eight seconds.
@ shot_dawn GpuKit kit inout Studio st Order o → b {
    : ~ Plan p ( plan_new 1 )
    : Stage pl ( stage_new kit p \ World w → ( Vec V3 ) { ^ ( one_place . ( world_find_lake w 3 ) eye ) } ( wild_new ) )
    : View v ( world_find_lake . pl world 3 )
    : i cam . pl cam
    : ~ Scene sc ( mem_dup . pl scene )
    : f h ( heading . v eye . v at )
    : f level ( world_surface . pl world . . v eye x . . v eye z )
    = . sc sky ( sky_physical ( sun_at 2.0 + h 26.0 ) 2.2 )
    = . . . sc sky clouds cover 0.42
    = . . . sc sky clouds base 1500.0
    = . . sc sky mist @ Mist { 0.004 level 9.0 ( v3_all 0.96 ) 0.72 }
    = . . sc sky wind ( v2 1.5 0.5 )
    : V3 ahead ( v3_unit ( v3_sub . v at . v eye ) )
    : V3 side ( v3_unit ( v3_cross ahead ( v3 0.0 1.0 0.0 ) ) )
    ^ ( film_or_still st o sc 2 \ inout Scene s inout Look l f t → i {
        ( north_look l )
        : f x ( ease_in_out / t 8.0 )
        = . . s sky sun ( sun_at + 3.0 * 14.0 / t 8.0 + + h 24.0 * 5.0 / t 8.0 )
        = . . . s sky clouds move ( v3 * 90.0 t 0.0 * 40.0 t )
        = . . . s sky mist density * 0.005 - 1.0 * 0.55 x
        = . . s sky wind_time t
        ( water_time s * 0.8 t 0.004 3.0 )
        : V3 from ( v3_add . v eye ( v3_mad ( v3 0.0 0.8 0.0 ) side - * 0.7 t 2.8 ) )
        ( look_from s cam from ( v3_add from ( v3 . ahead x 0.06 . ahead z ) ) 48.0 0.0 10.0 )
        = . l exposure 0.25
        = . l warmth 0.22
        ^ cam
    } )
}

// 3. Into the forest in the morning, at the height of one's eyes.
@ shot_forest GpuKit kit inout Studio st Order o → b {
    : ~ Plan p ( plan_new 7 )
    = . p autumn 0.45
    : ~ Wild wi ( wild_new )
    = . wi clear 1.6
    = . wi near 32.0
    : ( @ ( Vec V3 ) World ) way \ World w → ( Vec V3 ) {
        : View v ( world_find_clearing w 3 )
        : V3 d ( v3_unit ( v3_sub . v at . v eye ) )
        : ( Vec V3 ) m ( vec_new [V3] )
        : ~ i k 0
        ~ < k 12 { : V3 q ( v3_mad . v eye d * 1.2 # f k ) ( vec_push [V3] m ( v3 . q x + 1.55 ( world_height w . q x . q z ) . q z ) ) = k + k 1 }
        ^ m
    }
    : Stage pl ( stage_new kit p way wi )
    : ( Vec V3 ) line ( way . pl world )
    : i cam . pl cam
    : ~ Scene sc ( mem_dup . pl scene )
    : V3 a ( vec_at [V3] line 0 )
    : V3 b0 ( vec_at [V3] line 11 )
    : f h ( heading a b0 )
    = . sc sky ( sky_physical ( sun_at 23.0 - h 21.0 ) 1.6 )
    = . . . sc sky clouds cover 0.1
    = . . sc sky mist @ Mist { 0.0042 . a y 16.0 ( v3_all 0.98 ) 0.78 }
    = . . sc sky wind ( v2 3.5 1.5 )
    : V3 d ( v3_unit ( v3_sub b0 a ) )
    ^ ( film_or_still st o sc 3 \ inout Scene s inout Look l f t → i {
        ( north_look l )
        = . . s sky wind_time t
        : f x * 0.62 t
        : f gx + . a x * . d x x
        : f gz + . a z * . d z x
        // (the ground's small ups and downs are taken out by a person's knees)
        : f gy + 1.5 ( f_lerp . a y . b0 y / x 13.2 )
        : V3 from ( v3 gx + - gy 1.5 * 0.018 ( float_sin * 3.6 t ) gz )
        : f turn - * 0.05 t 0.2
        : V3 to ( v3_add from ( v3 + . d x * . d z turn + -0.02 * 0.012 t - . d z * . d x turn ) )
        ( look_from s cam from to 56.0 0.006 5.5 )
        = . l exposure 0.45
        = . l warmth 0.18
        ^ cam
    } )
}

// 4. A flight along a river, up to a ridge.
@ shot_flight GpuKit kit inout Studio st Order o → b {
    : ~ Plan p ( plan_new 1 )
    : ( @ ( Vec V3 ) World ) way \ World w → ( Vec V3 ) {
        : View r ( world_find_ridge w 0 )
        : V3 d ( v3_unit ( v3 - . . r at x . . r eye x 0.0 - . . r at z . . r eye z ) )
        : ( Vec V3 ) m ( vec_new [V3] )
        : ~ i k 0
        ~ < k 6 { ( vec_push [V3] m ( v3_mad . r eye d * 190.0 # f k ) ) = k + k 1 }
        ^ ( world_path w m 55.0 260.0 )
    }
    : ~ Wild wi ( wild_new )
    = . wi near 25.0
    = . wi low 60.0
    = . wi full 12.0
    : Stage pl ( stage_new kit p way wi )
    : ( Vec V3 ) line ( way . pl world )
    : i cam . pl cam
    : ~ Scene sc ( mem_dup . pl scene )
    : f h ( heading ( path_at line 0.0 ) ( path_at line 1.0 ) )
    = . sc sky ( sky_physical ( sun_at 27.0 + h 62.0 ) 1.5 )
    = . . . sc sky clouds cover 0.4
    = . . . sc sky clouds base 1700.0
    = . . sc sky wind ( v2 5.0 2.0 )
    ^ ( film_or_still st o sc 4 \ inout Scene s inout Look l f t → i {
        ( north_look l )
        : f x / + 0.35 ( f_lerp t * 10.0 ( ease_in_out / t 10.0 ) 0.35 ) 12.0
        : V3 from ( path_at line * 0.92 x )
        : V3 way_on ( path_at line ( f_min 1.0 + 0.16 * 0.92 x ) )
        // (the eye follows the land's falls only halfway)
        : V3 to ( v3 . way_on x ( f_lerp . from y . way_on y 0.45 ) . way_on z )
        = . . s sky wind_time t
        = . . . s sky clouds move ( v3 * 45.0 t 0.0 * 20.0 t )
        ( water_time s t 0.012 4.0 )
        ( look_from s cam from ( v3_add to ( v3 0.0 -6.0 0.0 ) ) 58.0 0.0 10.0 )
        = . l exposure 0.1
        ^ cam
    } )
}

// 5. Low over the water in autumn.
@ shot_autumn GpuKit kit inout Studio st Order o → b {
    : ~ Plan p ( plan_new 7 )
    = . p autumn 1.0
    : Stage pl ( stage_new kit p \ World w → ( Vec V3 ) { ^ ( one_place . ( world_find_lake w 1 ) eye ) } ( wild_new ) )
    : View v ( world_find_lake . pl world 1 )
    : i cam . pl cam
    : ~ Scene sc ( mem_dup . pl scene )
    : f h ( heading . v eye . v at )
    : f level ( world_surface . pl world . . v eye x . . v eye z )
    = . sc sky ( sky_physical ( sun_at 13.0 - h 72.0 ) 1.7 )
    = . . . sc sky clouds cover 0.34
    = . . sc sky wind ( v2 4.0 1.0 )
    : ~ Shower leaves ( shower_new kit sc @ Falling { Leaves } 260 ( v3 22.0 9.0 22.0 ) ( v3 3.0 0.0 1.0 ) )
    : V3 ahead ( v3_unit ( v3 - . . v at x . . v eye x 0.0 - . . v at z . . v eye z ) )
    ^ ( film_or_still st o sc 5 \ inout Scene s inout Look l f t → i {
        ( north_look l )
        : V3 q ( v3_mad . v eye ahead * 5.5 t )
        : V3 from ( v3 . q x ( f_max + level 1.1 + 1.2 ( world_surface . pl world . q x . q z ) ) . q z )
        ? ( shower_at leaves s from t ) {} { ^ -1 }
        = . . s sky wind_time t
        = . . . s sky clouds move ( v3 * 30.0 t 0.0 * 12.0 t )
        ( water_time s t 0.0045 2.6 )
        ( look_from s cam from ( v3_add from ( v3 . ahead x 0.07 . ahead z ) ) 52.0 0.0 10.0 )
        = . l exposure 0.2
        = . l saturation 1.32
        ^ cam
    } )
}

// 6. A fire on the shore when the day has gone.
@ shot_fire GpuKit kit inout Studio st Order o → b {
    : ~ Plan p ( plan_new 7 )
    = . p autumn 0.8
    : Stage pl ( stage_new kit p \ World w → ( Vec V3 ) { ^ ( one_place . ( world_find_lake w 0 ) eye ) } ( wild_new ) )
    : View v ( world_find_lake . pl world 0 )
    : i cam . pl cam
    : ~ Scene sc ( mem_dup . pl scene )
    : V3 ahead ( v3_unit ( v3 - . . v at x . . v eye x 0.0 - . . v at z . . v eye z ) )
    : V3 q ( v3_mad . v eye ahead 1.2 )
    : V3 at ( v3 . q x ( world_height . pl world . q x . q z ) . q z )
    = . sc sky ( sky_physical ( sun_at -8.4 + ( heading . v eye . v at ) 14.0 ) 2.4 )
    = . . . sc sky clouds cover 0.3
    = . . sc sky wind ( v2 1.5 0.5 )
    : ~ Hearth fire ( hearth_new kit sc at 1.15 3 )
    ^ ( film_or_still st o sc 6 \ inout Scene s inout Look l f t → i {
        ( north_look l )
        ? ( hearth_at fire s t ) {} { ^ -1 }
        = . . s sky wind_time t
        = . . s sky sun ( sun_at - -8.2 * 0.06 t + ( heading . v eye . v at ) 14.0 )
        ( water_time s t 0.003 2.4 )
        : f a + 0.42 * -0.055 t
        : V3 back ( v3 - * . ahead x ( float_cos a ) * . ahead z ( float_sin a ) 0.0 + * . ahead z ( float_cos a ) * . ahead x ( float_sin a ) )
        : V3 g ( v3_mad at back - * 0.05 t 4.6 )
        : V3 from ( v3 . g x ( f_max + . at y 0.95 + 0.6 ( world_height . pl world . g x . g z ) ) . g z )
        ( look_from s cam from ( v3_add at ( v3 0.0 0.85 0.0 ) ) 44.0 0.018 ( v3_dist from ( v3_add at ( v3 0.0 0.5 0.0 ) ) ) )
        = . l exposure -1.7
        = . l bloom 0.03
        = . l saturation 1.0
        = . l warmth 0.15
        ^ cam
    } )
}

// 7. Snow falls between the pines.
@ shot_snow GpuKit kit inout Studio st Order o → b {
    : ~ Plan p ( plan_new 3 )
    = . p snow -1000.0
    = . p autumn 0.9
    : ~ Wild wi ( wild_new )
    = . wi clear 5.0
    = . wi low 0.0
    : Stage pl ( stage_new kit p \ World w → ( Vec V3 ) { ^ ( one_place . ( world_find_clearing w 1 ) eye ) } wi )
    : View v ( world_find_clearing . pl world 1 )
    : i cam . pl cam
    : ~ Scene sc ( mem_dup . pl scene )
    : f h ( heading . v eye . v at )
    = . sc sky ( sky_physical ( sun_at 9.0 + h 30.0 ) 5.0 )
    = . . . sc sky clouds cover 0.62
    = . . sc sky mist @ Mist { 0.006 . . v eye y 60.0 ( v3 0.95 0.96 0.98 ) 0.5 }
    = . . sc sky wind ( v2 2.5 1.0 )
    : ~ Shower snow ( shower_new kit sc @ Falling { Snow } 260000 ( v3 15.0 8.0 15.0 ) ( v3 1.3 0.0 0.5 ) )
    // (large flakes, a little larger than life)
    = . . snow drift small 0.009
    = . . snow drift large 0.026
    : V3 ahead ( v3_unit ( v3_sub . v at . v eye ) )
    : V3 side ( v3_unit ( v3_cross ahead ( v3 0.0 1.0 0.0 ) ) )
    ^ ( film_or_still st o sc 7 \ inout Scene s inout Look l f t → i {
        ( north_look l )
        : V3 q ( v3_mad ( v3_mad . v eye side 0.9 ) ahead * 0.45 t )
        : V3 from ( v3 . q x + 0.35 ( f_max . . v eye y + 1.3 ( world_height . pl world . q x . q z ) ) . q z )
        ? ( shower_at snow s from t ) {} { ^ -1 }
        = . . s sky wind_time t
        ( look_from s cam from ( v3_add from ( v3 . ahead x + 0.02 * 0.006 t . ahead z ) ) 54.0 0.01 7.0 )
        = . l exposure 0.45
        = . l warmth -0.12
        = . l saturation 1.05
        ^ cam
    } )
}

// 8. Night again, and who made it: four letters of gold on the shore.
@ letter inout Part p s way f x0 → v {
    // strokes on a field 2 wide and 3 high: pairs of digits, `/` between the strokes
    : ( Slice u ) w ( slice_of_str way )
    : ~ ( Vec V3 ) line ( vec_new [V3] )
    : ~ i k 0
    ~ <= k ( slice_len [u] w ) {
        ? | == k ( slice_len [u] w ) == 47 ( slice_byte w ? < k ( slice_len [u] w ) k 0 ) {
            : Part t ( shape_tube line \ i _j → f { ^ 0.26 } 48 )
            ( part_join p t ( aff_one ) )
            ~ q line { : Part b ( shape_sphere 0.26 48 ) ( part_join p b ( aff_move q ) ) }
            = line ( vec_new [V3] )
            = k + k 1
        } {
            ( vec_push [V3] line ( v3 + x0 * 0.25 # f - ( slice_byte w k ) 48 * 0.375 # f - ( slice_byte w + k 1 ) 48 0.0 ) )
            = k + k 2
        }
    }
}

@ shot_end GpuKit kit inout Studio st Order o → b {
    : ~ Plan p ( plan_new 7 )
    = . p autumn 0.8
    : Stage pl ( stage_new kit p \ World w → ( Vec V3 ) { ^ ( one_place . ( world_find_lake w 0 ) eye ) } ( wild_new ) )
    : View v ( world_find_lake . pl world 0 )
    : i cam . pl cam
    : ~ Scene sc ( mem_dup . pl scene )
    : V3 ahead ( v3_unit ( v3 - . . v at x . . v eye x 0.0 - . . v at z . . v eye z ) )
    : ~ Part word ( part_new -1 )
    ( letter word `0008/0880/8088` 0.0 )
    ( letter word `0802/0210/1020/2060/6070/7082/8288` 3.0 )
    ( letter word `0008/0858/5887/8785/8554/5404/5480` 6.0 )
    ( letter word `0800/0080` 9.0 )
    : i gold ( scene_material sc ( material_new `gold` ( v3 1.0 0.70 0.30 ) 1.0 0.16 ) )
    : i mesh ( scene_mesh sc ( mesh_of_part `NURL` word gold ) )
    : f level ( world_surface . pl world . . v eye x . . v eye z )
    : V3 side ( v3_unit ( v3_cross ahead ( v3 0.0 1.0 0.0 ) ) )
    : V3 mid ( v3_mad ( v3 . . v eye x + level 0.12 . . v eye z ) ahead 15.0 )
    : V3 z ( v3_neg ahead )
    : i _w ( scene_put_as sc `NURL` ( mesh_at mesh ) @ Aff { side ( v3 0.0 1.0 0.0 ) z ( v3_mad mid side -5.5 ) } )
    = . sc sky ( sky_physical ( sun_at -17.0 20.0 ) 1.0 )
    // a warm light from the shore, so that the gold is gold
    : i lamp ( scene_light sc ( light_new `lamp` @ LightKind { Point } ( v3 1.0 0.62 0.3 ) 0.0022 ) )
    : i _l ( scene_put sc `lamp` ( light_at lamp ) ( v3_add ( v3_mad . v eye side 6.0 ) ( v3 0.0 2.5 0.0 ) ) )
    ^ ( film_or_still st o sc 8 \ inout Scene s inout Look l f t → i {
        ( north_look l )
        = . . s sky aurora + 0.8 * 0.4 ( ease_in_out / t 9.0 )
        = . . s sky aurora_time + 60.0 * 1.6 t
        ( water_time s t 0.002 2.4 )
        : V3 from ( v3_add . v eye ( v3_mad ( v3 0.0 + 0.4 * 0.06 t 0.0 ) ahead * -0.35 t ) )
        ( look_from s cam from ( v3_mad ( v3_add mid ( v3 0.0 + 3.4 * 0.12 t 0.0 ) ) ahead 4.0 ) 50.0 0.0 10.0 )
        = . l exposure -2.4
        = . l contrast 1.25
        = . l bloom 0.05
        ^ cam
    } )
}

@ shot i k GpuKit kit inout Studio st Order o → b {
    ^ ?? k {
        1 → ( shot_night kit st o )
        2 → ( shot_dawn kit st o )
        3 → ( shot_forest kit st o )
        4 → ( shot_flight kit st o )
        5 → ( shot_autumn kit st o )
        6 → ( shot_fire kit st o )
        7 → ( shot_snow kit st o )
        8 → ( shot_end kit st o )
        _ → F
    }
}

// ── the sound ──

@ begins i k → f { : ~ f t 0.0 : ~ i j 1 ~ < j k { = t + t ( seconds_of j ) = j + j 1 } ^ t }

@ sound_of_all → ( Vec f ) {
    : f all ( begins + SHOTS 1 )
    : ~ Mix m ( mix_new all )
    ( sound_wind m 1 0.0 all 0.16 )
    ( sound_wind m 2 ( begins 4 ) ( begins 5 ) 0.4 )
    ( sound_wind m 3 ( begins 7 ) ( begins 8 ) 0.32 )
    ( sound_leaves m 4 ( begins 3 ) ( begins 6 ) 0.22 )
    ( sound_stream m 5 ( begins 2 ) ( begins 3 ) 0.10 )
    ( sound_stream m 6 ( begins 4 ) ( begins 5 ) 0.13 )
    ( sound_stream m 7 ( begins 5 ) ( begins 6 ) 0.12 )
    ( sound_fire m 8 ( begins 6 ) ( begins 7 ) 0.55 )
    : ~ i k 0
    ~ < k 22 {
        : f t + ( begins 2 ) * 0.95 # f k
        ? < t - ( begins 4 ) 1.0 { ( sound_bird m + 40 % * k 7 5 + t ( rand_between 71 k 0.0 0.5 ) ( rand_between 72 k 0.06 0.22 ) ( rand_between 73 k -0.9 0.9 ) ) } {}
        = k + k 1
    }
    // eight chords, one for each shot: D minor, B flat, F, C, D minor, G minor, B flat, D
    : [f root [f | 146.832 116.541 174.614 130.813 146.832 97.999 116.541 146.832]
    : [i kind [i | 0 1 1 1 0 0 1 1]
    = k 0
    ~ < k SHOTS {
        : f t ( f_max 0.0 - ( begins + k 1 ) 1.2 )
        : f d + 2.6 ( seconds_of + k 1 )
        : f r . root k
        : f third ( float_pow 2.0 / ? == . kind k 0 3.0 4.0 12.0 )
        ( note_pad m t d * 0.5 r 0.13 0.0 )
        ( note_pad m t d r 0.09 -0.4 )
        ( note_pad m t d * r third 0.065 0.45 )
        ( note_pad m t d * r 1.49831 0.07 0.1 )
        ( note_pad m t d * r 2.24492 0.035 -0.2 )
        // a few single notes over them
        : ~ i j 0
        ~ < j 5 {
            : f step ?? j { 0 → 3.0 1 → 2.99661 2 → 4.0 3 → 4.48985 _ → * 2.0 third }
            ( note_key m + + ( begins + k 1 ) 0.8 * 1.35 # f j 4.5 * r step 0.075 ( rand_between 81 + * 8 k j -0.5 0.5 ) )
            = j + j 1
        }
        = k + k 1
    }
    ( mix_room m 0.34 3.6 )
    ( mix_ends m 1.5 4.0 )
    ^ ( mix_out m )
}

@ number i k f other → f { ^ ? > ( nurl_argv_count ) k ?? ( float_parse ( nurl_argv_get k ) ) { T x → x F _ → other } other }

@ sizes i from → Shot {
    : ~ Shot s ( shot_new )
    = . s width # i ( number from 1920.0 )
    = . s height # i ( number + from 1 1080.0 )
    = . s paths # i ( number + from 2 72.0 )
    = . s depth 7
    = . s moments 3
    = . s crf 17.0
    ^ s
}

@ main → i {
    ? < ( nurl_argv_count ) 3 { ( nurl_eprintln `north film OUT.mp4 | shot K OUT.mp4 | still K T OUT.png   [WIDTH HEIGHT PATHS [SECONDS]]` ) ^ 2 } {}
    : s what ( nurl_argv_get 1 )
    : f which ? != 0 ( nurl_str_eq what `film` ) 1.0 ( number 2 0.0 )
    ? & & >= which 1.0 <= which # f SHOTS == which ( float_floor which ) {} { ( nurl_eprintln `north: a shot is 1 to 8` ) ^ 2 }
    : GpuKit kit ( gk_open_best )
    ? != 0 ( nurl_str_eq what `still` ) {
        : ~ Studio st @ Studio { ( GpuKit_share kit ) ( sizes 5 ) ( vec_new [VidFilm] ) ( string_new ) 0 0.0 T }
        : Order o @ Order { T ( number 3 0.0 ) ( string_from ( nurl_argv_get 4 ) ) 0.0 }
        ^ ? ( shot # i ( number 2 1.0 ) kit st o ) 0 1
    } {}
    : b all != 0 ( nurl_str_eq what `film` )
    : s out ( nurl_argv_get ? all 2 3 )
    : ~ Studio st ?? ( studio_open out ( sizes ? all 3 4 ) ? all SOUND_RATE 0 ) { T v → v F why → { ( nurl_eprintln ( string_data why ) ) ^ 1 } }
    ? all { ? ( __done ( studio_sound st ( sound_of_all ) ) ) {} { ^ 1 } } {}
    : Order o @ Order { F 0.0 ( string_new ) ? all 0.0 ( number 7 0.0 ) }
    : ~ i k ? all 1 # i ( number 2 1.0 )
    : i last ? all SHOTS k
    ~ <= k last {
        ( nurl_eprint `shot ` ) ( nurl_eprintln ( nurl_str_int k ) )
        ? ( shot k kit st o ) {} { ^ 1 }
        = k + k 1
    }
    ^ ?? ( studio_close st ) { T n → { ( nurl_print ( nurl_str_int n ) ) ( nurl_println ` pictures` ) 0 } F why → { ( nurl_eprintln ( string_data why ) ) 1 } }
}
