// tests/check.nu — every format on small models made here: what is read is what
// was written, what a file says is what the scene has, and what is broken is
// refused with a reason.
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/encode.nu`
$ `src/model3d.nu`
$ `tests/same.nu`

: ~ i g_fail 0

@ ok s what b good → v {
    ? good { ( nurl_print `ok   ` ) } { ( nurl_print `FAIL ` ) = g_fail + g_fail 1 }
    ( nurl_println what )
}

@ near f a f b f eps → b { ^ < ( float_abs - a b ) eps }

@ near3 V3 a V3 b f eps → b { ^ < ( v3_dist a b ) eps }

// Nothing, and what was found where there should be nothing.
@ none String w → b {
    ? == 0 ( string_len w ) { ^ T } {}
    ( nurl_print `     ` ) ( nurl_println ( string_data w ) )
    ^ F
}

@ empty_scene → Scene { ^ ( scene_new `empty` ) }

@ got ! Scene String r → Scene {
    ?? r {
        T sc → { ^ ( mem_dup sc ) }
        F e → { ( nurl_print `     ` ) ( nurl_println ( string_data e ) ) ^ ( empty_scene ) }
    }
}

@ refused s what ! Scene String r s because → v {
    ?? r {
        T _ → { ( ok what F ) }
        F e → {
            : b right ( string_contains e because )
            ? right {} { ( nurl_print `     ` ) ( nurl_println ( string_data e ) ) }
            ( ok what right )
        }
    }
}

@ around_files ModelFiles w → Around {
    : ( Vec SideFile ) all ( mem_dup . w beside )
    ^ @ Around { \ s name → ?( Vec u ) {
            ~ f all { ? != 0 ( nurl_str_eq ( string_data . f name ) name ) { ^ @ ?( Vec u ) { T ( vec_clone [u] . f bytes ) } } {} }
            ^ @ ?( Vec u ) { F }
        } }
}

// The scene through a format and back.
@ through Scene sc s ext → Scene {
    ?? ( model_write sc ext `model` ) {
        T w → { ^ ( got ( model_read ( slice_from_vec [u] . w own ) ext ( around_files w ) ) ) }
        F e → { ( nurl_print `     ` ) ( nurl_println ( string_data e ) ) ^ ( empty_scene ) }
    }
}

@ read_text s text s ext → !Scene String { ^ ( model_read ( slice_of_str text ) ext ( around_none ) ) }

@ part0 Scene sc i mesh i part → Part {
    ?? ( vec_get [Mesh] . sc meshes mesh ) {
        T m → { ?? ( vec_get [Part] . m parts part ) { T p → { ^ ( mem_dup p ) } F → {} } }
        F → {}
    }
    ^ ( part_new -1 )
}

@ world_box Scene sc → Box3 {
    : Pose pose ( pose_at sc -1 0.0 )
    : ( Vec FlatPart ) all ( _flat_parts sc pose )
    : ~ Box3 b2 ( box3_none )
    ~ f all { = b2 ( box3_join b2 ( part_box ( _flat_part sc pose f ) ) ) }
    ^ b2
}

@ checker i n i channels → Image {
    : Image im ( image_new n n channels )
    : ~ i k 0
    ~ < k ( vec_len [u] . im data ) { ( vec_put [u] . im data k # u & * k 37 255 ) = k + k 1 }
    ^ im
}

// ── a scene with something of everything ──

@ rich → Scene {
    : ~ Scene sc ( scene_new `rich` )
    : i tex ( scene_texture sc ( texture_new `paint` ( checker 8 4 ) T ) )
    : ~ Texture rough ( texture_new `rough` ( checker 4 3 ) F )
    = . rough wrap_u @ Wrap { Clamp }
    = . rough wrap_v @ Wrap { Mirror }
    = . rough nearest T
    : i rt ( scene_texture sc rough )
    : ~ Material a ( material_new `painted` ( v3 0.8 0.4 0.2 ) 0.25 0.75 )
    = . a base_tex @ TexRef { tex 0 2.0 3.0 0.5 0.25 0.3 }
    = . a mr_tex ( tex_ref rt )
    = . a emit ( v3 4.0 2.0 1.0 )
    = . a two_sided T
    = . a coat 0.5
    = . a coat_rough 0.125
    = . a sheen ( v3 0.1 0.2 0.3 )
    = . a aniso -0.5
    : i ma ( scene_material sc a )
    : ~ Material g ( material_glass `glass` ( v3 0.9 0.5 0.7 ) 0.1 )
    = . g ior 1.45
    = . g spec 0.5
    : i mg ( scene_material sc g )
    : ~ Material u2 ( material_new `plain "quoted"` ( v3 0.0 1.0 0.0 ) 0.0 1.0 )
    = . u2 unlit T
    = . u2 mode @ AlphaMode { Mask }
    = . u2 cutoff 0.25
    : i mu ( scene_material sc u2 )
    : ~ Part ball ( shape_sphere 1.0 16 )
    = . ball material ma
    ( part_make_tangents ball )
    : ~ Part box ( shape_box ( v3 1.0 2.0 3.0 ) )
    = . box material mg
    : ~ Mesh both ( mesh_new `both` )
    ( vec_push [Part] . both parts ball )
    ( vec_push [Part] . both parts box )
    : i m0 ( scene_mesh sc both )
    // points with colours
    : ~ Part dots ( part_new mu )
    : ~ i k 0
    ~ < k 5 {
        ( push3 . dots pos ( v3 # f k 0.1 * 0.3 # f k ) )
        ( push3 . dots col ( v3 0.25 0.5 0.75 ) )
        ( vec_push [f32] . dots col # f32 1.0 )
        = k + k 1
    }
    : i m1 ( scene_mesh sc ( mesh_of_part `dots` dots mu ) )
    // a strip bent by two joints and a target
    : ~ Part cloth ( shape_plane 1.0 1.0 2 )
    : i n ( part_vertices cloth )
    = k 0
    ~ < k n {
        ( vec_push [i32] . cloth joints # i32 0 ) ( vec_push [i32] . cloth joints # i32 1 ) ( vec_push [i32] . cloth joints # i32 0 ) ( vec_push [i32] . cloth joints # i32 0 )
        ( vec_push [f32] . cloth weights # f32 0.75 ) ( vec_push [f32] . cloth weights # f32 0.25 ) ( vec_push [f32] . cloth weights # f32 0.0 ) ( vec_push [f32] . cloth weights # f32 0.0 )
        = k + k 1
    }
    : Morph lift @ Morph { ( string_from `lift` ) ( vec_zeroed [f32] * 3 n ) ( vec_new [f32] ) }
    = k 0
    ~ < k n { ( vec_put [f32] . lift pos + * 3 k 1 # f32 0.5 ) = k + k 1 }
    ( vec_push [Morph] . cloth morphs lift )
    : ~ Mesh mc ( mesh_of_part `cloth` cloth ma )
    ( vec_push [f] . mc weights 0.0 )
    : i m2 ( scene_mesh sc mc )
    : i top ( scene_put sc `top` ( mesh_at m0 ) ( v3 1.0 2.0 3.0 ) )
    : ~ SceneNode child ( scene_node_new `child` top ( mesh_at m1 ) )
    = . child r ( quat_axis ( v3 0.0 0.0 1.0 ) 0.5 )
    = . child s ( v3 2.0 2.0 2.0 )
    : i ch ( scene_node sc child )
    : i j0 ( scene_node sc ( scene_node_new `joint 0` -1 ( nothing ) ) )
    : ~ SceneNode jn ( scene_node_new `joint 1` j0 ( nothing ) )
    = . jn t ( v3 0.0 0.5 0.0 )
    : i j1 ( scene_node sc jn )
    : Skin sk @ Skin { ( string_from `bones` ) ( vec_new [i] ) ( vec_new [f32] ) j0 }
    ( vec_push [i] . sk joints j0 ) ( vec_push [i] . sk joints j1 )
    = k 0
    ~ < k 2 { ( push3 . sk bind ( v3 1.0 0.0 0.0 ) ) ( push3 . sk bind ( v3 0.0 1.0 0.0 ) ) ( push3 . sk bind ( v3 0.0 0.0 1.0 ) ) ( push3 . sk bind ( v3 0.0 * -0.5 # f k 0.0 ) ) = k + k 1 }
    : i s0 ( scene_skin sc sk )
    : ~ What w ( mesh_at m2 )
    = . w skin s0
    : i cn ( scene_node sc ( scene_node_new `cloth` -1 w ) )
    // cameras and lights
    : ~ Camera cam ( camera_new `eye` 0.7 )
    = . cam aspect 1.5
    = . cam far 100.0
    = . cam lens 0.01
    = . cam focus 4.0
    = . cam blades 6
    : i c0 ( scene_camera sc cam )
    : i _c ( scene_put_as sc `eye` ( camera_at c0 ) ( aff_look ( v3 0.0 1.0 5.0 ) ( v3_zero ) ( v3 0.0 1.0 0.0 ) ) )
    : ~ Light spot ( light_new `spot` @ LightKind { Spot } ( v3 1.0 0.5 0.25 ) 40.0 )
    = . spot inner 0.2
    = . spot outer 0.6
    = . spot size 0.05
    : i l0 ( scene_light sc spot )
    : i _l ( scene_put sc `lamp` ( light_at l0 ) ( v3 0.0 3.0 0.0 ) )
    // moving
    : Anim an @ Anim { ( string_from `dance` ) ( vec_new [Motion] ) }
    : Motion place @ Motion { ch @ Moves { Place } @ Between { Linear } ( vec_new [f] ) ( vec_new [f] ) }
    ( vec_push [f] . place times 0.0 ) ( vec_push [f] . place times 0.5 ) ( vec_push [f] . place times 2.0 )
    = k 0
    ~ < k 9 { ( vec_push [f] . place values * 0.25 # f k ) = k + k 1 }
    : Motion turn @ Motion { ch @ Moves { Turn } @ Between { Step } ( vec_new [f] ) ( vec_new [f] ) }
    ( vec_push [f] . turn times 0.0 ) ( vec_push [f] . turn times 1.0 )
    = k 0
    ~ < k 2 { ( vec_push [f] . turn values 0.0 ) ( vec_push [f] . turn values # f k ) ( vec_push [f] . turn values 0.0 ) ( vec_push [f] . turn values - 1.0 # f k ) = k + k 1 }
    : Motion shape @ Motion { cn @ Moves { Shape } @ Between { Cubic } ( vec_new [f] ) ( vec_new [f] ) }
    ( vec_push [f] . shape times 0.0 ) ( vec_push [f] . shape times 1.0 )
    = k 0
    ~ < k 6 { ( vec_push [f] . shape values * 0.125 # f k ) = k + k 1 }
    ( vec_push [Motion] . an motions place ) ( vec_push [Motion] . an motions turn ) ( vec_push [Motion] . an motions shape )
    : i _a ( scene_anim sc an )
    // many in one
    : ~ Scatter crowd ( scatter_new `crowd` m1 )
    = . crowd parent top
    ( scatter_push crowd ( aff_move ( v3 1.0 0.0 0.0 ) ) )
    ( scatter_push crowd ( aff_trs ( v3 0.0 1.0 0.0 ) ( quat_axis ( v3 0.0 1.0 0.0 ) 1.0 ) ( v3 1.0 2.0 1.0 ) ) )
    : i _s ( scene_scatter sc crowd )
    ^ sc
}

@ check_gltf → v {
    : Scene sc ( rich )
    ( ok `the scene made here is sound` ( none ( scene_problem sc ) ) )
    // (what stands in many places is a node of the file)
    : Scene a ( through sc `glb` )
    ( ok `GLB: a node more, for the crowd` == ( vec_len [SceneNode] . a nodes ) + 1 ( vec_len [SceneNode] . sc nodes ) )
    : Scene b2 ( through a `glb` )
    : ~ Scene c ( mem_dup a )
    ( ok `GLB: geometry, materials, nodes, skins and animations come back` ( none ( scene_differs ( without_last a ) ( mem_dup sc ) 1.0e-6 ) ) )
    ( ok `glTF with files beside it, too` ( none ( scene_differs a ( through sc `gltf` ) 1.0e-6 ) ) )
    ? > ( vec_len [Camera] . a cameras ) 0 {
        : Camera cam ( vec_at [Camera] . a cameras 0 )
        ( ok `the camera, with its lens` & & ( near . cam yfov 0.7 1.0e-9 ) ( near . cam lens 0.01 1.0e-9 ) == . cam blades 6 )
        : Light l ( vec_at [Light] . a lights 0 )
        ( ok `the light, with its size` & & ( near . l power 40.0 1.0e-9 ) ( near . l outer 0.6 1.0e-9 ) ( near . l size 0.05 1.0e-9 ) )
        : Texture t ( vec_at [Texture] . a textures 1 )
        : Texture t0 ( vec_at [Texture] . sc textures 1 )
        : b clamp ?? . t wrap_u { Clamp → T _ → F }
        ( ok `the texture's pixels and how it is read` & & clamp . t nearest ( slice_bytes_eq ( slice_from_vec [u] . . t img data ) ( slice_from_vec [u] . . t0 img data ) ) )
        : Scatter s0 ( vec_at [Scatter] . a scatters 0 )
        : Aff at ( scatter_at s0 1 )
        ( ok `instances` & == ( scatter_len s0 ) 2 ( near3 . at t ( v3 0.0 1.0 0.0 ) 1.0e-6 ) )
    } { ( ok `the scene has its cameras` F ) }
    // a transform that no node of the format can have
    : ~ Scene lean ( scene_new `lean` )
    : i m ( scene_mesh lean ( mesh_of_part `box` ( shape_box ( v3_all 1.0 ) ) -1 ) )
    : Aff shear @ Aff { ( v3 1.0 0.0 0.0 ) ( v3 0.7 1.0 0.2 ) ( v3 0.0 -0.4 2.0 ) ( v3 5.0 6.0 7.0 ) }
    : i n0 ( scene_put_as lean `lean` ( mesh_at m ) shear )
    : Aff back ( vec_at [Aff] . ( pose_at ( through lean `glb` ) -1 0.0 ) world n0 )
    ( ok `shear is kept, by two nodes` & & & ( near3 . back x . shear x 1.0e-9 ) ( near3 . back y . shear y 1.0e-9 ) ( near3 . back z . shear z 1.0e-9 ) ( near3 . back t . shear t 1.0e-9 ) )
    : ~ Scene lit ( scene_new `lit` )
    : i q ( scene_light lit ( light_new `panel` @ LightKind { Quad } ( v3_all 1.0 ) 3.0 ) )
    : i _q ( scene_put lit `panel` ( light_at q ) ( v3 0.0 2.0 0.0 ) )
    : Scene lb ( through lit `glb` )
    ( ok `a rectangular light becomes a surface that shines` & == 1 ( vec_len [Mesh] . lb meshes ) ( near . . ( vec_at [Material] . lb materials 0 ) emit x 3.0 1.0e-9 ) )
    : i _n + ( vec_len [SceneNode] . c nodes ) ( vec_len [SceneNode] . b2 nodes )
}

@ without_last Scene a → Scene {
    : ~ Scene c ( mem_dup a )
    : ?SceneNode _p ( vec_pop [SceneNode] . c nodes )
    ^ c
}

// A glTF text with its buffer in it.
@ with_buffer ( Vec u ) bin s rest → String {
    : ~ String o ( string_from `{"asset":{"version":"2.0"},"buffers":[{"byteLength":` )
    ( string_push_int o ( vec_len [u] bin ) )
    ( string_push_str o `,"uri":"data:application/octet-stream;base64,` )
    ( string_append o ( b64_encode_vec bin ) )
    ( string_push_str o `"}],` )
    ( string_push_str o rest )
    ( string_push_str o `}` )
    ^ o
}

@ check_accessors → v {
    // five corners, 12 bytes apart: three signed shorts and a normalised u v
    : ( Vec u ) bin ( vec_new [u] )
    : ( Vec i ) xs ( vec_new [i] )
    ( vec_push [i] xs 0 ) ( vec_push [i] xs 0 ) ( vec_push [i] xs 2 ) ( vec_push [i] xs 0 ) ( vec_push [i] xs 0 ) ( vec_push [i] xs 2 ) ( vec_push [i] xs 2 ) ( vec_push [i] xs 2 ) ( vec_push [i] xs -4 ) ( vec_push [i] xs 0 )
    : ~ i k 0
    ~ < k 5 {
        ( vec_push_word_u8 bin & ( vec_at [i] xs * 2 k ) 65535 2 F ) ( vec_push_word_u8 bin & ( vec_at [i] xs + * 2 k 1 ) 65535 2 F ) ( vec_push_word_u8 bin 0 2 F )
        ( vec_push_word_u8 bin 0 2 F )
        ( vec_push_word_u8 bin * 13107 k 2 F ) ( vec_push_word_u8 bin 65535 2 F )
        = k + k 1
    }
    // 60: which one a sparse accessor replaces, 64: with what
    ( vec_push_word_u8 bin 3 4 F )
    ( vec_push_word_u8 bin 9 2 F ) ( vec_push_word_u8 bin 9 2 F ) ( vec_push_word_u8 bin 9 2 F ) ( vec_push_word_u8 bin 0 2 F )
    : String t ( with_buffer bin `"extensionsUsed":["KHR_mesh_quantization"],"extensionsRequired":["KHR_mesh_quantization"],"bufferViews":[{"buffer":0,"byteLength":60,"byteStride":12},{"buffer":0,"byteOffset":60,"byteLength":12}],"accessors":[{"bufferView":0,"componentType":5122,"count":5,"type":"VEC3","sparse":{"count":1,"indices":{"bufferView":1,"componentType":5121},"values":{"bufferView":1,"byteOffset":4}}},{"bufferView":0,"byteOffset":8,"componentType":5123,"normalized":true,"count":5,"type":"VEC2"}],"meshes":[{"primitives":[{"mode":5,"attributes":{"POSITION":0,"TEXCOORD_0":1}},{"mode":6,"attributes":{"POSITION":0}},{"mode":0,"attributes":{"POSITION":0}},{"mode":1,"attributes":{"POSITION":0}}]}],"nodes":[{"mesh":0},{"mesh":0}],"scenes":[{"nodes":[0]}]` )
    : Scene sc ( got ( read_text ( string_data t ) `gltf` ) )
    : Part strip ( part0 sc 0 0 )
    ( ok `a strip of five corners is three triangles` & == ( part_triangles strip ) 3 == ( part_vertices strip ) 5 )
    ? >= ( vec_len [u32] . strip idx ) 6 {
        ( ok `every other one turned round` & == # i ( vec_at [u32] . strip idx 3 ) 1 == # i ( vec_at [u32] . strip idx 4 ) 3 )
        ( ok `interleaved signed shorts` ( near3 ( at3 . strip pos 4 ) ( v3 -4.0 0.0 0.0 ) 0.0001 ) )
        ( ok `a sparse accessor replaces one` ( near3 ( at3 . strip pos 3 ) ( v3 9.0 9.0 9.0 ) 0.0001 ) )
        ( ok `normalised numbers go from 0 to 1` & ( near # f ( vec_at [f32] . strip uv 6 ) 0.6 1.0e-6 ) ( near # f ( vec_at [f32] . strip uv 7 ) 1.0 1.0e-6 ) )
    } {}
    ( ok `a fan` == ( part_triangles ( part0 sc 0 1 ) ) 3 )
    ( ok `points have no triangles, lines are left out` & == ( part_triangles ( part0 sc 0 2 ) ) 0 == 3 ( vec_len [Part] . ( vec_at [Mesh] . sc meshes 0 ) parts ) )
    ( ok `a node outside the scene is hidden` & ! . ( vec_at [SceneNode] . sc nodes 0 ) hidden . ( vec_at [SceneNode] . sc nodes 1 ) hidden )
    ( refused `an extension that is needed and not known is named` ( read_text `{"asset":{"version":"2.0"},"extensionsRequired":["ACME_cheese"]}` `gltf` ) `ACME_cheese` )
    ( refused `nodes in a ring` ( read_text `{"asset":{"version":"2.0"},"nodes":[{"children":[1]},{"children":[0]}]}` `gltf` ) `ancestors` )
    ( refused `an accessor past its view` ( read_text `{"asset":{"version":"2.0"},"buffers":[{"byteLength":4,"uri":"data:;base64,AAAAAA=="}],"bufferViews":[{"buffer":0,"byteLength":4}],"accessors":[{"bufferView":0,"componentType":5126,"count":400000000,"type":"VEC3"}],"meshes":[{"primitives":[{"attributes":{"POSITION":0}}]}]}` `gltf` ) `past its bufferView` )
    ( refused `a turn of an instance that has two numbers` ( read_text `{"asset":{"version":"2.0"},"accessors":[{"componentType":5126,"count":4,"type":"VEC2"},{"componentType":5126,"count":4,"type":"VEC3"}],"meshes":[{"primitives":[{"attributes":{"POSITION":1}}]}],"nodes":[{"mesh":0,"extensions":{"EXT_mesh_gpu_instancing":{"attributes":{"TRANSLATION":0}}}}]}` `gltf` ) `size it should have` )
    ( refused `zeros without end` ( read_text `{"asset":{"version":"2.0"},"accessors":[{"componentType":5126,"count":400000000,"type":"VEC3"}],"meshes":[{"primitives":[{"attributes":{"POSITION":0}}]}]}` `gltf` ) `unfolds` )
}

@ check_obj → v {
    : Scene sc ( got ( read_text `# a U, a quad and a triangle\no first\nv 0 0 0 1 0 0\nv 3 0 0 0 1 0\nv 3 3 0 0 0 1\nv 2 3 0 1 1 1\nv 2 1 0 1 1 1\nv 1 1 0 1 1 1\nv 1 3 0 1 1 1\nv 0 3 0 1 1 1\nvt 0 0\nvt 1 0\nvt 1 1\nusemtl red\nf -8 -7 -6 -5 -4 -3 -2 -1\ng second\nusemtl blue\nf 1/1 2/2 3/3 \\\n8/1\ns 1\nf 1//  2 3\n` `obj` ) )
    : Part p ( part0 sc 0 0 )
    ( ok `OBJ: a polygon of eight corners is six triangles` == ( part_triangles p ) 6 )
    : ~ f area 0.0
    : ~ i t 0
    ~ < t ( part_triangles p ) {
        : V3 a ( at3 . p pos # i ( vec_at [u32] . p idx * 3 t ) )
        : V3 b2 ( at3 . p pos # i ( vec_at [u32] . p idx + * 3 t 1 ) )
        : V3 c ( at3 . p pos # i ( vec_at [u32] . p idx + * 3 t 2 ) )
        = area + area * 0.5 . ( v3_cross ( v3_sub b2 a ) ( v3_sub c a ) ) z
        = t + t 1
    }
    ( ok `…that cover it and nothing else, though it turns inwards` ( near area 7.0 1.0e-6 ) )
    ( ok `colours of vertices, from sRGB` & == ( vec_len [f32] . p col ) 32 ( near # f ( vec_at [f32] . p col 0 ) 1.0 1.0e-6 ) )
    ( ok `a group is a mesh, a material a part` & == ( vec_len [Mesh] . sc meshes ) 2 == ( vec_len [Material] . sc materials ) 2 )
    : Part q ( part0 sc 1 0 )
    ( ok `a line that goes on, and corners of every kind` & == ( part_triangles q ) 3 == ( vec_len [f32] . q uv ) * 2 ( part_vertices q ) )
    ( ok `a smoothing group makes normals` & == ( vec_len [f32] . q nrm ) * 3 ( part_vertices q ) ( near3 ( at3 . q nrm 0 ) ( v3 0.0 0.0 1.0 ) 1.0e-6 ) )
    ( refused `a corner that is not there` ( read_text `v 0 0 0\nv 1 0 0\nf 1 2 3\n` `obj` ) `line 3` )
    : Scene once ( through ( rich ) `obj` )
    ( ok `what is written reads back, every number` ( none ( scene_differs once ( through once `obj` ) 1.0e-6 ) ) )
    : Box3 a ( world_box ( rich ) )
    : Box3 b2 ( world_box once )
    ( ok `a scene stands where it stood` & ( near3 . a lo . b2 lo 1.0e-5 ) ( near3 . a hi . b2 hi 1.0e-5 ) )
}

@ check_stl → v {
    : ~ Scene sc ( scene_new `` )
    : i m ( scene_mesh sc ( mesh_of_part `ball` ( shape_ico 1.0 2 ) -1 ) )
    : i _n ( scene_put sc `ball` ( mesh_at m ) ( v3_zero ) )
    : Part p ( part0 sc 0 0 )
    ?? ( stl_write sc ) {
        T v → {
            // a header that begins as a text does
            : ( Slice u ) t ( slice_of_str `solid as a rock, facet ` )
            : i _c ( slice_copy [u] ( slice_from_vec [u] v ) t )
            : Scene back ( got ( model_read ( slice_from_vec [u] v ) `stl` ( around_none ) ) )
            : Part q ( part0 back 0 0 )
            ( ok `STL: a binary file that begins with 'solid'` == ( part_triangles q ) ( part_triangles p ) )
            : ( Vec i ) places ( part_same_places p )
            : ~ i own 0
            : ~ i k 0
            ~ < k ( vec_len [i] places ) { ? == ( vec_at [i] places k ) k { = own + own 1 } {} = k + k 1 }
            ( ok `corners at one place are one vertex` == ( part_vertices q ) own )
            : b _t ( vec_truncate [u] v 500 )
            ( refused `a file cut short` ( model_read ( slice_from_vec [u] v ) `stl` ( around_none ) ) `STL` )
        }
        F _ → { ( ok `STL is written` F ) }
    }
    : Scene bin ( through sc `stl` )
    ?? ( stl_write_text bin ) {
        T v → {
            : Scene back ( got ( model_read ( slice_from_vec [u] v ) `stl` ( around_none ) ) )
            ( ok `as text, every number` ( same_f32 . ( part0 back 0 0 ) pos . ( part0 bin 0 0 ) pos 0.0 ) )
        }
        F _ → { ( ok `STL is written as text` F ) }
    }
}

@ check_ply → v {
    : Scene sc ( got ( read_text `ply\nformat ascii 1.0\ncomment faces first, y before x\nelement face 2\nproperty uchar what\nproperty list uchar int vertex_indices\nelement vertex 5\nproperty uchar red\nproperty float y\nproperty double x\nproperty uchar green\nproperty short z\nproperty uchar blue\nend_header\n7 4 0 1 2 3\n7 3 0 1 4\n255 0 0 0 0 0\n255 0 2 0 0 0\n255 2 2 0 0 0\n255 2 0 0 0 0\n0 1.5 1 255 -3 0\n` `ply` ) )
    : Part p ( part0 sc 0 0 )
    ( ok `PLY: faces before vertices, properties in any order` & == ( part_triangles p ) 3 ( near3 ( at3 . p pos 4 ) ( v3 1.0 1.5 -3.0 ) 1.0e-6 ) )
    ( ok `colours` & == ( vec_len [f32] . p col ) 20 ( near # f ( vec_at [f32] . p col 17 ) 1.0 1.0e-6 ) )
    // the high byte first
    : ( Vec u ) v ( bytes_from_str `ply\nformat binary_big_endian 1.0\nelement vertex 1\nproperty float x\nproperty short y\nproperty float z\nend_header\n` )
    ( bytes_push_f32_be v # f32 1.5 ) ( bytes_push_u16_be v # u16 65534 ) ( bytes_push_f32_be v # f32 -0.25 )
    : Scene big ( got ( model_read ( slice_from_vec [u] v ) `` ( around_none ) ) )
    ( ok `big-endian, and points without faces` & == 0 ( part_triangles ( part0 big 0 0 ) ) ( near3 ( at3 . ( part0 big 0 0 ) pos 0 ) ( v3 1.5 -2.0 -0.25 ) 1.0e-9 ) )
    : Scene once ( through ( rich ) `ply` )
    ( ok `what is written reads back, every number` ( none ( scene_differs once ( through once `ply` ) 1.0e-6 ) ) )
    ( refused `more vertices than there are bytes` ( read_text `ply\nformat binary_little_endian 1.0\nelement vertex 2000000000\nproperty float x\nproperty float y\nproperty float z\nend_header\nabc` `ply` ) `ends before` )
}

@ check_splats → v {
    : ~ Splats s @ Splats { ( string_from `s` ) 3 ( vec_new [f32] ) ( vec_new [f32] ) ( vec_new [f32] ) ( vec_new [f32] ) ( vec_new [f32] ) }
    : ~ i k 0
    ~ < k 7 {
        ( push3 . s pos ( v3 # f k * 0.5 # f k -1.0 ) )
        ( push3 . s size ( v3 0.1 0.2 0.05 ) )
        : Quat q ( quat_axis ( v3 1.0 # f k 0.5 ) 0.7 )
        ( vec_push [f32] . s rot # f32 . q x ) ( vec_push [f32] . s rot # f32 . q y ) ( vec_push [f32] . s rot # f32 . q z ) ( vec_push [f32] . s rot # f32 . q w )
        ( vec_push [f32] . s alpha # f32 0.5 )
        : ~ i j 0
        ~ < j 48 { ( vec_push [f32] . s sh # f32 * 0.02 # f - % + * j 7 * k 5 23 11 ) = j + j 1 }
        = k + k 1
    }
    : Scene sc ( _splat_scene s )
    : Scene back ( through sc `ply` )
    ? == 1 ( vec_len [Splats] . back splats ) {
        : Splats t ( vec_at [Splats] . back splats 0 )
        ( ok `splats through PLY` & & & ( same_f32 . s pos . t pos 0.0 ) ( same_f32 . s sh . t sh 0.0 ) ( same_f32 . s size . t size 1.0e-7 ) ( same_f32 . s rot . t rot 1.0e-6 ) )
        // three thirds of a turn are none
        : ~ Splats r ( mem_dup s )
        : Aff third ( aff_trs ( v3_zero ) ( quat_axis ( v3 1.0 2.0 3.0 ) 2.0943951023931953 ) ( v3_all 1.0 ) )
        ( _splats_move r third )
        // what is linear in the direction turns as a vector does: -y, z, -x
        : V3 v0 @ V3 { - 0.0 # f ( vec_at [f32] . s sh 9 ) - 0.0 # f ( vec_at [f32] . s sh 3 ) # f ( vec_at [f32] . s sh 6 ) }
        : V3 v1 @ V3 { - 0.0 # f ( vec_at [f32] . r sh 9 ) - 0.0 # f ( vec_at [f32] . r sh 3 ) # f ( vec_at [f32] . r sh 6 ) }
        ( ok `turned splats keep their colours towards what they faced` ( near3 v1 ( aff_dir third v0 ) 1.0e-6 ) )
        ( _splats_move r third ) ( _splats_move r third )
        ( ok `…of every degree` & ( same_f32 . s sh . r sh 1.0e-5 ) ( same_f32 . s pos . r pos 1.0e-5 ) )
    } { ( ok `splats through PLY` F ) }
    : Scene small ( through sc `splat` )
    ? == 1 ( vec_len [Splats] . small splats ) {
        : Splats t ( vec_at [Splats] . small splats 0 )
        ( ok `splats through .splat` & & ( same_f32 . s pos . t pos 0.0 ) ( same_f32 . s size . t size 0.0 ) ( same_f32 . s rot . t rot 0.01 ) )
    } { ( ok `splats through .splat` F ) }
}

@ check_3mf → v {
    : ~ Scene sc ( scene_new `` )
    : i red ( scene_material sc ( material_new `red <&>` ( v3 1.0 0.0 0.0 ) 0.5 0.25 ) )
    : i blue ( scene_material sc ( material_new `blue` ( v3 0.0 0.0 1.0 ) 0.0 1.0 ) )
    : ~ Mesh both ( mesh_new `both` )
    : ~ Part a ( shape_box ( v3 1.0 2.0 3.0 ) )
    = . a material red
    : ~ Part c ( shape_ico 0.5 1 )
    = . c material blue
    ( vec_push [Part] . both parts a ) ( vec_push [Part] . both parts c )
    : i m ( scene_mesh sc both )
    : i _a ( scene_put sc `a` ( mesh_at m ) ( v3 0.0 0.0 0.0 ) )
    : i _b ( scene_put sc `b` ( mesh_at m ) ( v3 10.0 1.0 0.0 ) )
    : Scene once ( through sc `3mf` )
    ( ok `3MF: one object, built twice` & == 1 ( vec_len [Mesh] . once meshes ) == 3 ( vec_len [SceneNode] . once nodes ) )
    ( ok `its materials, with metal and roughness` & == 2 ( vec_len [Material] . once materials ) & ( near . ( vec_at [Material] . once materials 0 ) metallic 0.5 1.0e-9 ) ( string_contains . ( vec_at [Material] . once materials 0 ) name `<&>` ) )
    : Box3 b1 ( world_box sc )
    : Box3 b2 ( world_box once )
    ( ok `z up in the file, y up again here` & ( near3 . b1 lo . b2 lo 1.0e-6 ) ( near3 . b1 hi . b2 hi 1.0e-6 ) )
    ( ok `what is written reads back, every number` ( none ( scene_differs once ( through once `3mf` ) 1.0e-9 ) ) )
    // a colour that is no number is written as none, a place that is none is not
    : Scene odd ( got ( read_text `ply\nformat ascii 1.0\nelement vertex 3\nproperty float x\nproperty float y\nproperty float z\nproperty float red\nproperty float green\nproperty float blue\nelement face 1\nproperty list uchar int vertex_indices\nend_header\n0 0 0 nan 1 1\n1 0 0 1 1 1\n0 1 0 1 1 inf\n3 0 1 2\n` `ply` ) )
    ( ok `colours that are no numbers` == 1 ( part_triangles ( part0 ( through odd `3mf` ) 0 0 ) ) )
    : Scene lost ( got ( read_text `ply\nformat ascii 1.0\nelement vertex 1\nproperty float x\nproperty float y\nproperty float z\nend_header\nnan 0 0\n` `ply` ) )
    ?? ( threemf_write lost ) { T _ → { ( ok `a place that is no number is not written` F ) } F e → { ( ok `a place that is no number is not written` ( string_contains e `finite` ) ) } }
    ( refused `a package of nothing` ( read_text `PK\t` `3mf` ) `not a model` )
}

@ dae_text s up → String {
    : ~ String o ( string_from `<?xml version="1.0"?><!-- a box's front --><COLLADA version="1.4.1"><asset><unit meter="0.01" name="centimeter"/><up_axis>` )
    ( string_push_str o up )
    ( string_push_str o `</up_axis></asset><library_effects><effect id="e"><profile_COMMON><technique sid="c"><phong><diffuse><color>1 0.5 0 1</color></diffuse><shininess><float>6</float></shininess></phong></technique></profile_COMMON></effect></library_effects><library_materials><material id="m" name="orange &amp; more"><instance_effect url="#e"/></material></library_materials>` )
    ( string_push_str o `<library_geometries><geometry id="g" name="front"><mesh><source id="p"><float_array id="pa" count="12">0 0 0 200 0 0 200 100 0 0 100 0</float_array><technique_common><accessor source="#pa" count="4" stride="3"/></technique_common></source><source id="n"><float_array id="na" count="3">0 0 1</float_array><technique_common><accessor source="#na" count="1" stride="3"/></technique_common></source><vertices id="v"><input semantic="POSITION" source="#p"/></vertices><polylist material="s" count="1"><input semantic="VERTEX" source="#v" offset="0"/><input semantic="NORMAL" source="#n" offset="1"/><vcount>4</vcount><p>0 0 1 0 2 0 3 0</p></polylist></mesh></geometry></library_geometries>` )
    ( string_push_str o `<library_controllers><controller id="k"><skin source="#g"><bind_shape_matrix>1 0 0 0 0 1 0 0 0 0 1 0 0 0 0 1</bind_shape_matrix><source id="kj"><Name_array count="1">bone</Name_array></source><source id="kb"><float_array count="16">1 0 0 0 0 1 0 0 0 0 1 0 0 0 0 1</float_array></source><source id="kw"><float_array count="1">1</float_array></source><joints><input semantic="JOINT" source="#kj"/><input semantic="INV_BIND_MATRIX" source="#kb"/></joints><vertex_weights count="4"><input semantic="JOINT" source="#kj" offset="0"/><input semantic="WEIGHT" source="#kw" offset="1"/><vcount>1 1 1 1</vcount><v>0 0 0 0 0 0 0 0</v></vertex_weights></skin></controller></library_controllers>` )
    ( string_push_str o `<library_animations><animation><source id="t"><float_array count="2">0 2</float_array></source><source id="o"><float_array count="2">0 180</float_array></source><source id="i"><Name_array count="2">LINEAR LINEAR</Name_array></source><sampler id="a"><input semantic="INPUT" source="#t"/><input semantic="OUTPUT" source="#o"/><input semantic="INTERPOLATION" source="#i"/></sampler><channel source="#a" target="spin/rz.ANGLE"/></animation></library_animations>` )
    ( string_push_str o `<library_visual_scenes><visual_scene id="s" name="shop"><node id="spin" name="spin"><translate>0 0 100</translate><rotate sid="rz">0 0 1 0</rotate><scale>1 1 2</scale><instance_geometry url="#g"><bind_material><technique_common><instance_material symbol="s" target="#m"/></technique_common></bind_material></instance_geometry></node><node id="b" sid="bone" name="bone" type="JOINT"><translate>0 50 0</translate></node><node id="w" name="worn"><instance_controller url="#k"><skeleton>#b</skeleton></instance_controller></node></visual_scene></library_visual_scenes><scene><instance_visual_scene url="#s"/></scene></COLLADA>` )
    ^ o
}

@ check_dae → v {
    : Scene sc ( got ( read_text ( string_data ( dae_text `Z_UP` ) ) `dae` ) )
    : Part p ( part0 sc 0 0 )
    ( ok `Collada: a polygon with a normal for all` & & == ( part_triangles p ) 2 == ( part_vertices p ) 4 ( near3 ( at3 . p nrm 3 ) ( v3 0.0 0.0 1.0 ) 1.0e-9 ) )
    ? > ( vec_len [Material] . sc materials ) 0 {
        : Material m ( vec_at [Material] . sc materials 0 )
        ( ok `its material` & & ( near . m rough 0.5 1.0e-9 ) ( near . . m base y 0.5 1.0e-9 ) != 0 ( nurl_str_eq ( string_data . m name ) `orange & more` ) )
    } { ( ok `its material` F ) }
    : i spin ( scene_find sc `spin` )
    ? >= spin 0 {
        // the file's x, y and z are x, -z and y here, a hundredth as long
        : Aff w ( vec_at [Aff] . ( pose_at sc -1 0.0 ) world spin )
        ( ok `z up, in centimetres` ( near3 ( aff_point w ( v3 200.0 100.0 0.0 ) ) ( v3 2.0 1.0 -1.0 ) 1.0e-9 ) )
        : Aff half ( vec_at [Aff] . ( pose_at sc 0 1.0 ) world spin )
        ( ok `half of the way, a quarter of a turn` ( near3 ( aff_point half ( v3 200.0 0.0 0.0 ) ) ( v3 0.0 1.0 -2.0 ) 1.0e-6 ) )
        ( ok `all of the way` ( near3 ( aff_point ( vec_at [Aff] . ( pose_at sc 0 2.0 ) world spin ) ( v3 200.0 0.0 0.0 ) ) ( v3 -2.0 1.0 0.0 ) 1.0e-6 ) )
    } { ( ok `its nodes` F ) }
    : i worn ( scene_find sc `worn` )
    ? & >= worn 0 == 1 ( vec_len [Skin] . sc skins ) {
        : Pose pose ( pose_at sc -1 0.0 )
        ( ok `a skin follows its joint` ( near3 ( at3 . ( pose_part sc pose worn 0 ) pos 1 ) ( v3 2.0 0.0 -0.5 ) 1.0e-6 ) )
    } { ( ok `a skin follows its joint` F ) }
    : Scene glb ( through sc `glb` )
    : Box3 a ( world_box sc )
    : Box3 b2 ( world_box glb )
    ( ok `the same as GLB` & & ( near3 . a lo . b2 lo 1.0e-5 ) ( near3 . a hi . b2 hi 1.0e-5 ) == ( vec_len [Anim] . glb anims ) 1 )
    ( refused `an element that is never closed` ( read_text `<COLLADA><asset>` `dae` ) `XML` )
}

@ kind_is s text s ext s want → b { ^ != 0 ( nurl_str_eq ( model_kind ( slice_of_str text ) ext ) want ) }

@ check_front → v {
    ( ok `a file is what its bytes say, whatever its extension` & & ( kind_is `ply\nformat` `obj` `PLY` ) ( kind_is ` {"asset":{}}` `stl` `glTF` ) ( kind_is `<?xml version="1.0"?><COLLADA/>` `` `Collada` ) )
    ( ok `the extension decides where they say nothing` & ( kind_is `# nothing yet` `obj` `OBJ` ) ( kind_is `# hello\nv 1 2 3` `txt` `OBJ` ) )
    ( refused `nothing at all` ( read_text `` `obj` ) `empty` )
    ( refused `something else` ( read_text `Dear Sir or Madam` `txt` ) `known kind` )
    : b safe & & ! ( _name_stays_inside `../secret` ) ! ( _name_stays_inside `/etc/passwd` ) ( _name_stays_inside `textures/wood.png` )
    ( ok `a model names no files outside its folder` safe )
    ( ok `what a format cannot hold is said` & ( string_contains ( model_lost ( rich ) `stl` ) `cameras` ) == 0 ( string_len ( model_lost ( rich ) `glb` ) ) )
    ?? ( model_write ( rich ) `xyz` `m` ) { T _ → { ( ok `an extension that is not known` F ) } F e → { ( ok `an extension that is not known` ( string_contains e `xyz` ) ) } }
}

@ main → i {
    ( check_front )
    ( check_gltf )
    ( check_accessors )
    ( check_obj )
    ( check_stl )
    ( check_ply )
    ( check_splats )
    ( check_3mf )
    ( check_dae )
    ? == g_fail 0 { ( nurl_println `all good` ) ^ 0 } {}
    ( nurl_println `something failed` )
    ^ 1
}
