// tests/furnace.nu — energy: in a room that shines evenly with 1 a surface that
// takes nothing away gives back 1, and none gives back more. Every material is
// seen through the whole ball: its mean over the middle of the picture.
$ `stdlib/core/io.nu`
$ `src/pathtrace.nu`

: ~ i g_fail 0

@ mean_of GpuKit kit Material m i depth i spp → f {
    : ~ Scene sc ( scene_new `furnace` )
    : i mk ( scene_material sc m )
    : i ball ( scene_mesh sc ( mesh_of_part `ball` ( shape_sphere 1.0 256 ) mk ) )
    : i _b ( scene_put sc `ball` ( mesh_at ball ) ( v3_zero ) )
    : i cam ( scene_camera sc ( camera_new `cam` 0.3 ) )
    : i cn ( scene_put sc `cam` ( camera_at cam ) ( v3 0.0 0.0 10.0 ) )
    = . sc sky ( sky_color ( v3_all 1.0 ) )
    : ~ Render r ?? ( render_new kit sc 64 64 ) { T v → v F why → { ( nurl_eprintln ( string_data why ) ) ^ -1.0 } }
    = . r max_depth depth
    ? ( render_add r sc ( pose_at sc -1 0.0 ) cn spp ) {} { ^ -1.0 }
    : ( Vec f ) v ( film_numbers r )
    : ~ f sum 0.0
    : ~ f n 0.0
    : ~ i y 0
    ~ < y 64 {
        : ~ i x 0
        ~ < x 64 {
            : f dx - # f x 31.5
            : f dy - # f y 31.5
            ? < + * dx dx * dy dy 324.0 {
                : i k * 16 + * y 64 x
                = sum + sum / ( vec_at [f] v + k 1 ) ( vec_at [f] v + k 3 )
                = n + n 1.0
            } {}
            = x + x 1
        }
        = y + y 1
    }
    ^ / sum n
}

@ expect GpuKit kit s name Material m f lo f hi → v {
    : f x ( mean_of kit m 32 ? != 0 ( nurl_str_eq ( gk_backend kit ) `cuda` ) 512 64 )
    : b good & >= x lo <= x hi
    ( nurl_print ? good `ok   ` `FAIL ` ) ( nurl_print name ) ( nurl_print `: ` ) ( nurl_println ( nurl_str_float x ) )
    ? good {} { = g_fail + g_fail 1 }
}

@ main → i {
    : GpuKit kit ( gk_open_best )
    ? ( gk_ok kit ) {} { ( nurl_println `no device` ) ^ 1 }
    ? & > ( nurl_argv_count ) 1 == 0 ( nurl_str_eq ( nurl_argv_get 1 ) ( gk_backend kit ) ) { ( nurl_println `no device` ) ^ 1 } {}
    : V3 one ( v3_all 1.0 )
    : ~ Material pure ( material_new `` one 0.0 1.0 )
    = . pure spec 0.0
    ( expect kit `diffuse` pure 0.995 1.003 )
    ( expect kit `metal, smooth` ( material_new `` one 1.0 0.05 ) 0.995 1.003 )
    ( expect kit `metal, rough 0.5` ( material_new `` one 1.0 0.5 ) 0.99 1.003 )
    ( expect kit `metal, rough 1` ( material_new `` one 1.0 1.0 ) 0.99 1.003 )
    ( expect kit `plastic, rough 0.3` ( material_new `` one 0.0 0.3 ) 0.99 1.003 )
    ( expect kit `plastic, rough 1` ( material_new `` one 0.0 1.0 ) 0.99 1.003 )
    ( expect kit `glass` ( material_glass `` one 0.0 ) 0.995 1.003 )
    ( expect kit `glass, rough 0.2` ( material_glass `` one 0.2 ) 0.95 1.003 )
    ( expect kit `glass, rough 0.4` ( material_glass `` one 0.4 ) 0.95 1.003 )
    ( expect kit `glass, rough 0.7` ( material_glass `` one 0.7 ) 0.95 1.003 )
    ( expect kit `glass, rough 1.0` ( material_glass `` one 1.0 ) 0.95 1.003 )
    : ~ Material pane ( material_glass `` one 0.0 )
    = . pane thin T
    ( expect kit `thin glass` pane 0.995 1.003 )
    : ~ Material leaf ( material_new `` one 0.0 1.0 )
    = . leaf through 0.5
    = . leaf spec 0.0
    ( expect kit `leaf` leaf 0.995 1.003 )
    : ~ Material coat ( material_new `` one 0.0 0.6 )
    = . coat coat 1.0
    = . coat coat_rough 0.1
    ( expect kit `coated` coat 0.95 1.003 )
    : ~ Material brushed ( material_new `` one 1.0 0.4 )
    = . brushed aniso 0.8
    ( expect kit `brushed metal` brushed 0.95 1.003 )
    ^ ? == g_fail 0 0 1
}
