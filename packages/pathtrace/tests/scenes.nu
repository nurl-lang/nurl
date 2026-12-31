// tests/scenes.nu [backend] — what a scene's parts do to the light, by numbers that
// are known: a lamp's fall-off, a shadow, smoke's transmission, a splat's opacity,
// glass and leaves, water, a map of the sky, moments, and one picture twice.
$ `stdlib/core/io.nu`
$ `src/pathtrace.nu`

: ~ i g_fail 0

@ ok s what b good f got → v {
    ( nurl_print ? good `ok   ` `FAIL ` ) ( nurl_print what ) ( nurl_print `: ` ) ( nurl_println ( nurl_str_float got ) )
    ? good {} { = g_fail + g_fail 1 }
}

@ near f a f b f eps → b { ^ <= ( float_abs - a b ) eps }

@ eye inout Scene sc V3 from V3 to f fov → i {
    : i c ( scene_camera sc ( camera_new `cam` fov ) )
    ^ ( scene_put_as sc `cam` ( camera_at c ) ( aff_look from to ( v3_basis_x ( v3_unit ( v3_sub from to ) ) ) ) )
}

// The mean green of the middle 8 × 8 pixels of 32 × 32.
@ middle GpuKit kit Scene sc i cam i spp i depth → f {
    : ~ Render r ?? ( render_new kit sc 32 32 ) { T v → v F why → { ( nurl_eprintln ( string_data why ) ) ^ -1.0 } }
    = . r max_depth depth
    ? ( render_add r sc ( pose_at sc -1 0.0 ) cam spp ) {} { ^ -1.0 }
    : ( Vec f ) v ( film_numbers r )
    : ~ f s 0.0
    : ~ i y 12
    ~ < y 20 { : ~ i x 12 ~ < x 20 { : i k * 16 + * y 32 x = s + s / ( vec_at [f] v + k 1 ) ( vec_at [f] v + k 3 ) = x + x 1 } = y + y 1 }
    ^ / s 64.0
}

@ white → Material { : ~ Material m ( material_new `white` ( v3_all 1.0 ) 0.0 1.0 ) = . m spec 0.0 ^ m }

@ floor_scene → Scene {
    : ~ Scene sc ( scene_new `floor` )
    : i m ( scene_material sc ( white ) )
    : i p ( scene_mesh sc ( mesh_of_part `p` ( shape_plane 200.0 200.0 1 ) m ) )
    : i _p ( scene_put sc `p` ( mesh_at p ) ( v3_zero ) )
    ^ sc
}

@ lamps GpuKit kit i spp → v {
    // a lamp of 10 candela 2 m over a white floor: E = 10 / 4, L = E / π
    : ~ Scene a ( floor_scene )
    : i l ( scene_light a ( light_new `l` @ LightKind { Point } ( v3_all 1.0 ) 10.0 ) )
    : i _l ( scene_put a `l` ( light_at l ) ( v3 0.0 2.0 0.0 ) )
    : i c ( eye a ( v3 0.0 20.0 0.0 ) ( v3_zero ) 0.01 )
    : f x ( middle kit a c spp 2 )
    ( ok `a lamp two metres up` ( near x 0.7957747 0.01 ) x )
    // a shining square 1 × 1 one metre up, radiance 5: the form factor of a parallel
    // square over a point, 4 · (2/2π) · (a / √(1+a²)) · atan(a / √(1+a²)), a = 1/2
    : ~ Scene b ( floor_scene )
    : i ql ( scene_light b ( light_new `q` @ LightKind { Quad } ( v3_all 1.0 ) 5.0 ) )
    : i _q ( scene_put_as b `q` ( light_at ql ) ( aff_look ( v3 0.0 1.0 0.0 ) ( v3_zero ) ( v3 0.0 0.0 1.0 ) ) )
    : i cb ( eye b ( v3 0.0 0.9 0.0 ) ( v3_zero ) 0.01 )
    : f y ( middle kit b cb spp 2 )
    ( ok `a panel over a floor` ( near y 1.197 0.02 ) y )
    // the same square as a mesh that shines: found by the lamp's table and by chance
    : ~ Scene d ( floor_scene )
    : i sm ( scene_material d ( material_light `s` ( v3_all 5.0 ) ) )
    : i sq ( scene_mesh d ( mesh_of_part `s` ( shape_plane 1.0 1.0 1 ) sm ) )
    : i _s ( scene_put_as d `s` ( mesh_at sq ) ( aff_trs ( v3 0.0 1.0 0.0 ) ( quat_axis ( v3 1.0 0.0 0.0 ) 3.141592653589793 ) ( v3_all 1.0 ) ) )
    : i cd ( eye d ( v3 0.0 0.9 0.0 ) ( v3_zero ) 0.01 )
    : f z ( middle kit d cd spp 2 )
    ( ok `a shining mesh gives the same` ( near z 1.197 0.02 ) z )
    // the sun, 20 at right angles, E · cos 60°
    : ~ Scene e ( floor_scene )
    : i sl ( scene_light e ( light_new `sun` @ LightKind { Sun } ( v3_all 1.0 ) 20.0 ) )
    : i _u ( scene_put_as e `sun` ( light_at sl ) ( aff_look ( v3 0.0 0.5 0.8660254 ) ( v3_zero ) ( v3 0.0 1.0 0.0 ) ) )
    : i ce ( eye e ( v3 0.0 20.0 0.0 ) ( v3_zero ) 0.01 )
    : f w ( middle kit e ce spp 2 )
    ( ok `the sun at 30 degrees` ( near w 3.1831 0.02 ) w )
}

@ through GpuKit kit i spp → v {
    // a metre of smoke that only takes, extinction 0.7, before a sky of 1
    : ~ Scene a ( scene_new `smoke` )
    : ~ Volume v @ Volume { ( string_from `v` ) 4 4 4 ( v3_all 1.0 ) ( vec_new [f32] ) ( vec_new [f32] ) ( v3_zero ) ( v3_all 0.7 ) 0.0 0.0 }
    : ~ i k 0
    ~ < k 64 { ( vec_push [f32] . v density # f32 1.0 ) = k + k 1 }
    : i vk ( scene_volume a v )
    : i _v ( scene_put a `v` ( volume_at vk ) ( v3 -0.5 -0.5 -0.5 ) )
    = . a sky ( sky_color ( v3_all 1.0 ) )
    : i c ( eye a ( v3 0.0 0.0 5.0 ) ( v3_zero ) 0.02 )
    : f x ( middle kit a c * 8 spp 2 )
    // (at the box's faces the numbers fade to 0 over half a place: 0.9375 m of it)
    ( ok `a metre of smoke` ( near x ( float_exp * -0.7 0.9375 ) 0.015 ) x )
    // smoke that only scatters, in a sky that is the same all round, is not seen
    : ~ Volume w ( mem_dup ( vec_at [Volume] . a volumes vk ) )
    = . w scatter ( v3_all 3.0 )
    = . w absorb ( v3_zero )
    ( vec_put [Volume] . a volumes vk w )
    : f y ( middle kit a c * 2 spp 64 )
    ( ok `white smoke in an even light` ( near y 1.0 0.01 ) y )
    // one splat, opacity 0.6, black, before the same sky
    : ~ Scene s ( scene_new `splat` )
    : ~ Splats sp @ Splats { ( string_from `s` ) 0 ( vec_new [f32] ) ( vec_new [f32] ) ( vec_new [f32] ) ( vec_new [f32] ) ( vec_new [f32] ) }
    ( push3 . sp pos ( v3_zero ) ) ( push3 . sp size ( v3 0.5 0.5 0.1 ) )
    ( vec_push [f32] . sp rot # f32 0.0 ) ( vec_push [f32] . sp rot # f32 0.0 ) ( vec_push [f32] . sp rot # f32 0.0 ) ( vec_push [f32] . sp rot # f32 1.0 )
    ( vec_push [f32] . sp alpha # f32 0.6 )
    ( push3 . sp sh ( v3_all -1.7724539 ) )
    : i sk ( scene_splats s sp )
    : i _s ( scene_put s `s` ( splats_at sk ) ( v3_zero ) )
    = . s sky ( sky_color ( v3_all 1.0 ) )
    : i cs ( eye s ( v3 0.0 0.0 5.0 ) ( v3_zero ) 0.002 )
    : f z ( middle kit s cs * 4 spp 4 )
    ( ok `a splat hides six tenths` ( near z 0.4 0.02 ) z )
}

@ worlds GpuKit kit i spp → v {
    // flat land under an even sky: white gives back all of it
    : ~ Scene a ( scene_new `land` )
    : i m ( scene_material a ( white ) )
    : ~ Ground g ( ground_new `g` 33 33 4.0 )
    ( vec_push [i] . g layers m )
    : i _g ( scene_ground a g )
    = . a sky ( sky_color ( v3_all 1.0 ) )
    : i c ( eye a ( v3 0.0 30.0 0.0 ) ( v3 1.0 0.0 1.0 ) 0.01 )
    : f x ( middle kit a c * 4 spp 2 )
    // (land has patches of its own, a little darker and lighter)
    ( ok `flat land` & > x 0.6 < x 1.4 x )
    // the height a ray meets: a slope of 1 in 2
    : ~ Scene b ( scene_new `slope` )
    : i mb ( scene_material b ( white ) )
    : ~ Ground h ( ground_new `h` 65 65 1.0 )
    : ~ i k 0
    ~ < k * 65 65 { ( vec_put [f32] . h height k # f32 * 0.5 # f % k 65 ) = k + k 1 }
    ( vec_push [i] . h layers mb )
    : i _h ( scene_ground b h )
    = . b sky ( sky_color ( v3_all 1.0 ) )
    : i cb ( eye b ( v3 0.0 50.0 0.0 ) ( v3_zero ) 0.0005 )
    : ~ Render r ?? ( render_new kit b 32 32 ) { T v → v F _ → { ( ok `a slope` F 0.0 ) ^ } }
    ? ( render_add r b ( pose_at b -1 0.0 ) cb 4 ) {} { ( ok `a slope` F 0.0 ) ^ }
    : ( Vec f ) v ( film_numbers r )
    : i at * 16 + * 16 32 16
    : f z / ( vec_at [f] v + at 11 ) ( vec_at [f] v + at 12 )
    // at x = 0 the land is 32 · 0.5 high
    ( ok `a ray down on a slope` ( near z 34.0 0.02 ) z )
    // two films of one scene are one film
    : ~ Render q ?? ( render_new kit b 32 32 ) { T v2 → v2 F _ → { ( ok `twice` F 0.0 ) ^ } }
    ? ( render_add q b ( pose_at b -1 0.0 ) cb 4 ) {} { ( ok `twice` F 0.0 ) ^ }
    : ( Vec f ) v3_ ( film_numbers q )
    : ~ f d 0.0
    = k 0
    ~ < k ( vec_len [f] v ) { = d + d ( float_abs - ( vec_at [f] v k ) ( vec_at [f] v3_ k ) ) = k + k 1 }
    ( ok `the same scene twice is the same film` == d 0.0 d )
}

@ boxed f nx → Volume {
    : i n # i nx
    : ~ Volume v @ Volume { ( string_from `v` ) n n n ( v3_all 1.0 ) ( vec_new [f32] ) ( vec_new [f32] ) ( v3_zero ) ( v3_all 2.0 ) 0.0 0.0 }
    : ~ i k 0
    ~ < k * n * n n { ( vec_push [f32] . v density # f32 1.0 ) = k + k 1 }
    ^ v
}

@ of_film Render r → f {
    : ( Vec f ) v ( film_numbers r )
    : ~ f sum 0.0
    : ~ f n 0.0
    : ~ i k 0
    ~ < k ( vec_len [f] v ) { = sum + sum ( vec_at [f] v k ) = n + n ( vec_at [f] v + k 3 ) = k + k 16 }
    ^ / sum ( f_max 1.0 n )
}

@ edges GpuKit kit i spp → v {
    // from the middle of a ball of glass that lets a tenth through a metre
    : ~ Scene a ( scene_new `glass` )
    : ~ Material g ( material_glass `g` ( v3_all 0.1 ) 0.0 )
    = . g ior 1.0
    : i mg ( scene_material a g )
    : i _b ( scene_put a `ball` ( mesh_at ( scene_mesh a ( mesh_of_part `ball` ( shape_sphere 1.0 96 ) mg ) ) ) ( v3_zero ) )
    = . a sky ( sky_color ( v3_all 1.0 ) )
    : i c ( eye a ( v3_zero ) ( v3 0.0 0.0 -1.0 ) 0.02 )
    : f x ( middle kit a c * 2 spp 4 )
    ( ok `a metre of glass, seen from inside` ( near x 0.1 0.004 ) x )
    // the same glass where a picture lets nothing through at its side: the way there dims
    : ~ Material shut ( material_glass `s` ( v3_all 0.1 ) 1.0 )
    = . shut ior 1.0
    = . shut transmit_tex ( tex_ref ( scene_texture a ( texture_new `shut` ( image_new 2 2 3 ) F ) ) )
    ( vec_put [Material] . a materials mg shut )
    : f y ( middle kit a c * 2 spp 2 )
    ( ok `glass that a picture shuts, seen from inside` < y 0.11 y )
    // from the middle of a long bar, by a mirror of its own side: half is left a metre
    : ~ Scene bar ( scene_new `bar` )
    : i mb ( scene_material bar ( material_glass `b` ( v3_all 0.5 ) 0.0 ) )
    : i _bar ( scene_put bar `bar` ( mesh_at ( scene_mesh bar ( mesh_of_part `bar` ( shape_box ( v3 10.0 2.0 2.0 ) ) mb ) ) ) ( v3_zero ) )
    = . bar sky ( sky_color ( v3_all 1.0 ) )
    : i cbar ( eye bar ( v3_zero ) ( v3 0.8660254 0.0 -0.5 ) 0.002 )
    : f far_ ( middle kit bar cbar * 2 spp 8 )
    // (5.77 m to the end, of which 4 % is thrown back there; inside glass of 1.5 the
    // same light is 1.5 · 1.5 times as dense)
    ( ok `glass seen from inside, by its own mirror` ( near far_ 0.0396 0.0025 ) far_ )
    // a lamp of less than nothing takes nothing away
    : ~ Scene l ( floor_scene )
    : i _l ( scene_put l `lamp` ( light_at ( scene_light l ( light_new `lamp` @ LightKind { Point } ( v3_all 1.0 ) 10.0 ) ) ) ( v3 0.0 2.0 0.0 ) )
    : i cl ( eye l ( v3 0.0 4.0 0.001 ) ( v3_zero ) 0.01 )
    : f one ( middle kit l cl * 2 spp 2 )
    : i _m ( scene_put l `none` ( light_at ( scene_light l ( light_new `none` @ LightKind { Point } ( v3_all 1.0 ) -9.0 ) ) ) ( v3 90.0 90.0 0.0 ) )
    : f two ( middle kit l cl * 2 spp 2 )
    ( ok `a lamp of less than nothing` & > one 0.0 ( near / two one 1.0 0.02 ) / two one )
    // smoke that is another size in the same film, and a picture of one pixel
    : ~ Scene v ( scene_new `sizes` )
    : i vk ( scene_volume v ( boxed 8.0 ) )
    : i _v ( scene_put v `v` ( volume_at vk ) ( v3 -0.5 -0.5 -0.5 ) )
    = . v sky ( sky_color ( v3_all 1.0 ) )
    : i cv ( eye v ( v3 0.0 0.0 5.0 ) ( v3_zero ) 0.02 )
    : ~ Render r ?? ( render_new kit v 1 1 ) { T q → q F _ → { ( ok `one pixel` F 0.0 ) ^ } }
    : b first ( render_add r v ( pose_at v -1 0.0 ) cv * 4 spp )
    : f before ( of_film r )
    ( ok `a picture of one pixel` == 1 ( image_width ( film_image r ( look_new ) ) ) before )
    ( vec_put [Volume] . v volumes vk ( boxed 16.0 ) )
    : b again ( render_add r v ( pose_at v -1 0.0 ) cv * 4 spp )
    : f both ( of_film r )
    ( ok `smoke that changes its size while the shutter is open` & & first again ( near both before 0.03 ) both )
    // what render_new has not seen, and what stands nowhere
    : i late ( scene_mesh v ( mesh_of_part `late` ( shape_box ( v3_all 1.0 ) ) -1 ) )
    : i ln ( scene_put v `late` ( mesh_at late ) ( v3_zero ) )
    ( ok `a mesh that came later is refused` ! ( render_add r v ( pose_at v -1 0.0 ) cv 1 ) 0.0 )
    : ~ Scene w ( floor_scene )
    : i ball ( scene_put w `far` ( mesh_at ( scene_mesh w ( mesh_of_part `far` ( shape_box ( v3_all 1.0 ) ) -1 ) ) ) ( v3 / 0.0 0.0 0.0 0.0 ) )
    = . w sky ( sky_color ( v3_all 1.0 ) )
    : i cw ( eye w ( v3 0.0 4.0 0.001 ) ( v3_zero ) 0.01 )
    : f lit ( middle kit w cw spp 2 )
    ( ok `a thing that stands at no number is not drawn` > lit 0.0 lit )
    // two films by one renderer have noise of their own
    : ~ Render t ?? ( render_new kit w 16 16 ) { T q → q F _ → { ( ok `noise` F 0.0 ) ^ } }
    : b _1 ( render_add t w ( pose_at w -1 0.0 ) cw 1 )
    : ( Vec f ) n1 ( film_numbers t )
    : b _2 ( render_begin t )
    : b _3 ( render_add t w ( pose_at w -1 0.0 ) cw 1 )
    : ( Vec f ) n2 ( film_numbers t )
    : ~ f d 0.0
    : ~ i k 0
    ~ < k ( vec_len [f] n1 ) { = d + d ( float_abs - ( vec_at [f] n1 k ) ( vec_at [f] n2 k ) ) = k + k 1 }
    ( ok `the next film has noise of its own` > d 0.0 d )
}

@ main → i {
    : GpuKit kit ( gk_open_best )
    ? ( gk_ok kit ) {} { ( nurl_println `no device` ) ^ 1 }
    ? & > ( nurl_argv_count ) 1 == 0 ( nurl_str_eq ( nurl_argv_get 1 ) ( gk_backend kit ) ) { ( nurl_println `no device` ) ^ 1 } {}
    : i spp ? != 0 ( nurl_str_eq ( gk_backend kit ) `cuda` ) 256 64
    ( lamps kit spp )
    ( through kit spp )
    ( edges kit spp )
    ( worlds kit spp )
    ^ ? == g_fail 0 0 1
}
