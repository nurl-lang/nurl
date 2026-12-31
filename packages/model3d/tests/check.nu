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

// The scene, or a failure with its reason.
@ got ! Scene String r → Scene {
    ?? r {
        T sc → { ^ ( mem_dup sc ) }
        F e → { ( ok ( string_data e ) F ) ^ ( empty_scene ) }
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
        F e → { ( ok ( string_data e ) F ) ^ ( empty_scene ) }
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

// …its last node, which a crowd may hang under, taken away.
@ without_last Scene a → Scene {
    : ~ Scene c ( mem_dup a )
    : i last - ( vec_len [SceneNode] . c nodes ) 1
    : SceneNode n ( vec_at [SceneNode] . a nodes last )
    : ( Vec Scatter ) crowds ( vec_new [Scatter] )
    ~ s0 . a scatters {
        : ~ Scatter x ( mem_dup s0 )
        ? == . x parent last {
            = . x parent . n parent
            = . x at ( vec_new [f32] )
            : ~ i k 0
            ~ < k ( scatter_len s0 ) { ( scatter_push x ( aff_mul ( node_local n ) ( scatter_at s0 k ) ) ) = k + k 1 }
        } {}
        ( vec_push [Scatter] crowds x )
    }
    = . c scatters crowds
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
    // more corners than a table begins with
    : ~ Scene ball ( scene_new `ball` )
    : i _n ( scene_put ball `ball` ( mesh_at ( scene_mesh ball ( mesh_of_part `ball` ( shape_sphere 1.0 24 ) -1 ) ) ) ( v3_zero ) )
    : Scene round ( through ball `stl` )
    ?? ( stl_write_text round ) {
        T v → {
            : Part q ( part0 ( got ( model_read ( slice_from_vec [u] v ) `stl` ( around_none ) ) ) 0 0 )
            : Part p ( part0 round 0 0 )
            ( ok `as text, corners at one place are one vertex, however many` & > ( part_vertices p ) 200 & == ( part_vertices q ) ( part_vertices p ) ( same_f32 . q pos . p pos 0.0 ) )
        }
        F _ → { ( ok `a ball is written as text` F ) }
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

// ── what a careless reader or writer gets wrong ──

@ bytes_of s text → ( Vec u ) { ^ ( slice_to_vec [u] ( slice_of_str text ) ) }

@ beside ( Vec SideFile ) all s name ( Vec u ) bytes → v { ( vec_push [SideFile] all @ SideFile { ( string_from name ) ( vec_clone [u] bytes ) } ) }

// A picture of w × h pixels, each number of a pixel the next of `values`, over
// and over.
@ painted i w i h i channels ( Vec i ) values → ( Vec u ) {
    : Image im ( image_new w h channels )
    : ~ i k 0
    ~ < k ( vec_len [u] . im data ) { ( vec_put [u] . im data k # u ( vec_at [i] values % k ( vec_len [i] values ) ) ) = k + k 1 }
    ^ ( png_encode im )
}

@ ints s text → ( Vec i ) {
    : ( Vec i ) out ( vec_new [i] )
    : ( Slice u ) t ( slice_of_str text )
    : ~ i at 0
    ~ < at ( slice_len [u] t ) { ( vec_push [i] out ( _tx_int t at ) ) = at + at 1 }
    ^ out
}

@ read_with s text s ext ( Vec SideFile ) all → !Scene String {
    ^ ( model_read ( slice_of_str text ) ext ( around_files @ ModelFiles { ( vec_new [u] ) ( mem_dup all ) } ) )
}

@ material0 Scene sc i k → Material {
    ^ ?? ( vec_get [Material] . sc materials k ) { T m → ( mem_dup m ) F → ( material_new `none` ( v3_zero ) -1.0 -1.0 ) }
}

// Channel c of pixel k of a texture; -1 where there is none.
@ pixel Scene sc i tex i k i c → i {
    ^ ?? ( vec_get [Texture] . sc textures tex ) {
        T t → ?? ( vec_get [u] . . t img data + * k . . t img channels c ) { T x → # i x F → -1 }
        F → -1
    }
}

@ is_clamped Scene sc i tex → b {
    ^ ?? ( vec_get [Texture] . sc textures tex ) { T t → ?? . t wrap_u { Clamp → T _ → F } F → F }
}

// Does a texture without pixels say so?
@ tells Scene sc s what → b {
    ~ t . sc textures { ? & == 0 . . t img width ( string_contains . t name what ) { ^ T } {} }
    ^ F
}

@ gltf_of s rest → String {
    : ~ String o ( string_from `{"asset":{"version":"2.0"},` )
    ( string_push_str o rest )
    ( string_push_str o `}` )
    ^ o
}

@ check_room → v {
    // a picture under sixty names is one; under sixty views that lie over one
    // another it unfolds to too much
    : ( Vec i ) flat ( ints `7` )
    : ( Vec u ) png ( painted 2000 2000 4 flat )
    : ~ String same ( string_new )
    : ~ String views ( string_new )
    : ~ String images ( string_new )
    : ~ String texs ( string_new )
    : ~ String mats ( string_new )
    : ~ String outside ( string_new )
    : ~ i k 0
    ~ < k 60 {
        ? > k 0 { ( string_push_str same `,` ) ( string_push_str views `,` ) ( string_push_str images `,` ) ( string_push_str texs `,` ) ( string_push_str mats `,` ) ( string_push_str outside `,` ) } {}
        ( string_push_str same `{"bufferView":0}` )
        ( string_push_str images `{"bufferView":` ) ( string_push_int images k ) ( string_push_str images `}` )
        ( string_push_str views `{"buffer":0,"byteLength":` ) ( string_push_int views ( vec_len [u] png ) ) ( string_push_str views `}` )
        ( string_push_str texs `{"source":` ) ( string_push_int texs k ) ( string_push_str texs `}` )
        ( string_push_str mats `{"pbrMetallicRoughness":{"baseColorTexture":{"index":` ) ( string_push_int mats k ) ( string_push_str mats `}}}` )
        ( string_push_str outside `{"uri":"` ) ( string_push_int outside k ) ( string_push_str outside `.png"}` )
        = k + k 1
    }
    : ~ String rest ( string_from `"bufferViews":[` )
    ( string_append rest views ) ( string_push_str rest `],"textures":[` ) ( string_append rest texs ) ( string_push_str rest `],"materials":[` ) ( string_append rest mats ) ( string_push_str rest `],"images":[` )
    : ~ String one ( string_clone rest )
    ( string_append one same ) ( string_push_str one `]` )
    : Scene sc ( got ( read_text ( string_data ( with_buffer png ( string_data one ) ) ) `gltf` ) )
    ( ok `one picture under sixty names is one texture` & == 1 ( vec_len [Texture] . sc textures ) == 60 ( vec_len [Material] . sc materials ) )
    : ~ String many ( string_clone rest )
    ( string_append many images ) ( string_push_str many `]` )
    ( refused `a picture in sixty views is refused` ( read_text ( string_data ( with_buffer png ( string_data many ) ) ) `gltf` ) `its pictures` )
    // …and in sixty files that are the same
    : ( Vec SideFile ) all ( vec_new [SideFile] )
    = k 0
    ~ < k 60 {
        : ~ String n ( string_new )
        ( string_push_int n k ) ( string_push_str n `.png` )
        ( beside all ( string_data n ) png )
        = k + k 1
    }
    : ~ String files ( string_from `"textures":[` )
    ( string_append files texs ) ( string_push_str files `],"materials":[` ) ( string_append files mats ) ( string_push_str files `],"images":[` ) ( string_append files outside ) ( string_push_str files `]` )
    ( refused `a picture in sixty files that are one is refused` ( read_with ( string_data ( gltf_of ( string_data files ) ) ) `gltf` all ) `its pictures` )
    // an OBJ that asks for it so has one of them
    : ~ String mtl ( string_new )
    : ~ String obj ( string_from `mtllib m.mtl\nv 0 0 0\n` )
    = k 0
    ~ < k 60 { ( string_push_str mtl `newmtl m` ) ( string_push_int mtl k ) ( string_push_str mtl `\nmap_Kd ` ) ( string_push_int mtl k ) ( string_push_str mtl `.png\n` ) = k + k 1 }
    ( beside all `m.mtl` ( slice_to_vec [u] ( string_bytes mtl ) ) )
    : Scene os ( got ( read_with ( string_data obj ) `obj` all ) )
    ( ok `the same bytes are one picture for an OBJ, too` & == 1 ( vec_len [Texture] . os textures ) == 60 ( vec_len [Material] . os materials ) )
    // two thin pictures do not make a large one
    : ( Vec SideFile ) thin ( vec_new [SideFile] )
    ( beside thin `a.png` ( painted 20000 1 3 ( ints `200` ) ) )
    ( beside thin `b.png` ( painted 1 20000 3 ( ints `100` ) ) )
    ( beside thin `m.mtl` ( bytes_of `newmtl m\nmap_Pr a.png\nmap_Pm b.png\nmap_Kd a.png\nmap_d b.png\n` ) )
    : Scene ts ( got ( read_with `mtllib m.mtl\nv 0 0 0\n` `obj` thin ) )
    ( ok `pictures that would unfold to 20000 × 20000 are not joined, and that is said` & ( tells ts `joined` ) >= . . ( material0 ts 0 ) base_tex tex 0 )
    ( refused `…nor for a material of specular colours` ( read_with ( string_data ( gltf_of `"images":[{"uri":"a.png"},{"uri":"b.png"}],"textures":[{"source":0},{"source":1}],"materials":[{"extensions":{"KHR_materials_pbrSpecularGlossiness":{"diffuseTexture":{"index":0},"specularGlossinessTexture":{"index":1}}}}]` ) ) `gltf` thin ) `its pictures` )
    // packed zeros: 64 KB of them in 1057 bytes
    : ( Vec u ) zeros ( vec_zeroed [u] 1057 )
    ( vec_put [u] zeros 0 # u 160 )
    ( ok `packed zeros are read` & ( packed_views zeros 1 ) ! ( packed_views zeros 1000 ) )
}

// Is a file read that has `n` views of the same packed bytes?
@ packed_views ( Vec u ) bin i n → b {
    : ~ String t ( string_from `"bufferViews":[` )
    : ~ i k 0
    ~ < k n {
        ? > k 0 { ( string_push_str t `,` ) } {}
        ( string_push_str t `{"buffer":0,"byteLength":65536,"extensions":{"EXT_meshopt_compression":{"buffer":0,"byteLength":1057,"byteStride":4,"count":16384,"mode":"ATTRIBUTES"}}}` )
        = k + k 1
    }
    ( string_push_str t `]` )
    ?? ( read_text ( string_data ( with_buffer bin ( string_data t ) ) ) `gltf` ) {
        T _ → { ^ T }
        F e → { ? | > n 1 ( string_contains e `unfolds` ) {} { ( nurl_println ( string_data e ) ) } ^ F }
    }
}

@ check_draco → v {
    // one triangle whose positions are told as directions are, two numbers
    // each, and normals that are predicted from them
    : ( Vec i ) codes ( ints `68 82 65 67 79 2 2 1 1 0 0  0 3 1 0 1 0 0 1 7 255 1 1  1 255 0 0 2 0 9 3 0 0 1 9 3 0 1 3 3  254 0 1 1 2 3 4 5 6  6 3 0 1 0 0 0 0 0 0 255 0 0 0 127 0 0 0 255 1 1` )
    : ( Vec u ) bin ( vec_new [u] )
    ~ c codes { ( vec_push [u] bin # u c ) }
    : ~ String t ( string_from `"bufferViews":[{"buffer":0,"byteLength":` )
    ( string_push_int t ( vec_len [u] bin ) )
    ( string_push_str t `}],"accessors":[{"componentType":5126,"count":3,"type":"VEC3"}],"meshes":[{"primitives":[{"attributes":{"POSITION":0},"extensions":{"KHR_draco_mesh_compression":{"bufferView":0,"attributes":{"POSITION":0}}}}]}]` )
    ( refused `positions that are no three numbers are none to go by` ( read_text ( string_data ( with_buffer bin ( string_data t ) ) ) `gltf` ) `positions to go by` )
}

@ gloss_of s more ( Vec SideFile ) all → Scene {
    : ~ String t ( string_from `"images":[{"uri":"d.png"},{"uri":"s.png"},{"uri":"mr.png"}],"samplers":[{"magFilter":9728,"wrapS":33071}],"textures":[{"source":0,"sampler":0},{"source":1,"sampler":0},{"source":2}],"materials":[{"pbrMetallicRoughness":{"metallicRoughnessTexture":{"index":2}},"extensions":{"KHR_materials_pbrSpecularGlossiness":{` )
    ( string_push_str t more )
    ( string_push_str t `}}}]` )
    ^ ( got ( read_with ( string_data ( gltf_of ( string_data t ) ) ) `gltf` all ) )
}

// Is there a texture without a picture whose name says that?
@ names_lost Scene sc s part → b {
    ~ t . sc textures { ? & == 0 . . t img width ( string_contains . t name part ) { ^ T } {} }
    ^ F
}

@ check_gloss → v {
    : ( Vec SideFile ) all ( vec_new [SideFile] )
    // grey and its coverage: seen through on the left
    ( beside all `d.png` ( painted 2 1 2 ( ints `128 0 128 255` ) ) )
    ( beside all `s.png` ( painted 2 1 4 ( ints `255 255 255 255 0 0 0 0` ) ) )
    ( beside all `mr.png` ( painted 1 1 3 ( ints `0 9 9` ) ) )
    : Scene plain ( gloss_of `"glossinessFactor":0.25` all )
    : Material m ( material0 plain 0 )
    ( ok `a gloss without a picture is one roughness, whatever stands beside it` & < . . m mr_tex tex 0 ( near . m rough 0.75 1.0e-9 ) )
    : Scene both ( gloss_of `"diffuseTexture":{"index":0},"specularGlossinessTexture":{"index":1}` all )
    : Material b2 ( material0 both 0 )
    : i base . . b2 base_tex tex
    : i mr . . b2 mr_tex tex
    ( ok `the coverage of a picture of two channels is kept` & == 0 ( pixel both base 0 3 ) == 255 ( pixel both base 1 3 ) )
    ( ok `a mirror on the left, a rough thing on the right` & & == 255 ( pixel both mr 0 2 ) == 0 ( pixel both mr 0 1 ) & == 0 ( pixel both mr 1 2 ) == 255 ( pixel both mr 1 1 ) )
    ? >= mr 0 {
        ( ok `what is baked is read as its sources were` & & . ( vec_at [Texture] . both textures base ) nearest . ( vec_at [Texture] . both textures mr ) nearest ( is_clamped both mr ) )
    } { ( ok `what is baked is read as its sources were` F ) }
    : Scene mixed ( got ( read_with ( string_data ( gltf_of `"images":[{"uri":"d.png"},{"uri":"s.png"}],"samplers":[{"magFilter":9728},{"magFilter":9729}],"textures":[{"source":0,"sampler":0},{"source":1,"sampler":1}],"materials":[{"extensions":{"KHR_materials_pbrSpecularGlossiness":{"diffuseTexture":{"index":0},"specularGlossinessTexture":{"index":1}}}}]` ) ) `gltf` all ) )
    : i mixed_base . . ( material0 mixed 0 ) base_tex tex
    ( ok `of two that are read in two ways smoothly wins, and it is said` & & >= mixed_base 0 ! . ( vec_at [Texture] . mixed textures mixed_base ) nearest ( names_lost mixed `pixel by pixel` ) )
    // the second picture lies half a width further on, or twice over
    : Scene moved ( gloss_of `"diffuseTexture":{"index":2},"specularGlossinessTexture":{"index":2,"extensions":{"KHR_texture_transform":{"offset":[0.5,0]}}}` all )
    ( ok `one that lies elsewhere is taken from there` >= . . ( material0 moved 0 ) mr_tex tex 0 )
    : ( Vec SideFile ) wide ( vec_new [SideFile] )
    ( beside wide `d.png` ( painted 2 1 3 ( ints `255 255 255 255 255 255` ) ) )
    ( beside wide `s.png` ( painted 2 1 4 ( ints `255 255 255 255 0 0 0 0` ) ) )
    : String repeats ( string_from `"images":[{"uri":"d.png"},{"uri":"s.png"}],"textures":[{"source":0},{"source":1}],"materials":[{"extensions":{"KHR_materials_pbrSpecularGlossiness":{"diffuseTexture":{"index":0},"specularGlossinessTexture":{"index":1,"extensions":{"KHR_texture_transform":{HOW}}}}}}]` )
    : Scene half ( got ( read_with ( string_data ( gltf_of ( string_data ( string_replace repeats `HOW` `"offset":[0.5,0]` ) ) ) ) `gltf` wide ) )
    : i hm . . ( material0 half 0 ) mr_tex tex
    ( ok `…half a width further on, left and right change places` & == 0 ( pixel half hm 0 2 ) == 255 ( pixel half hm 1 2 ) )
    : Scene twice ( got ( read_with ( string_data ( gltf_of ( string_data ( string_replace repeats `HOW` `"scale":[2,1]` ) ) ) ) `gltf` wide ) )
    : i tm . . ( material0 twice 0 ) mr_tex tex
    ( ok `…twice over, it is there twice` & & == 255 ( pixel twice tm 0 2 ) == 0 ( pixel twice tm 1 2 ) & == 255 ( pixel twice tm 2 2 ) == 0 ( pixel twice tm 3 2 ) )
    : Scene askew ( got ( read_with ( string_data ( gltf_of ( string_data ( string_replace repeats `HOW` `"rotation":0.5` ) ) ) ) `gltf` wide ) )
    // an eighth of a turn, and as much larger as the way across
    ( vec_clear [SideFile] wide )
    ( beside wide `d.png` ( painted 2 2 3 ( ints `255 255 255 255 255 255 255 255 255 255 255 255` ) ) )
    ( beside wide `s.png` ( painted 2 2 4 ( ints `0 0 0 255 0 0 0 0 0 0 0 0 0 0 0 255` ) ) )
    : Scene cross ( got ( read_with ( string_data ( gltf_of ( string_data ( string_replace repeats `HOW` `"scale":[1.4142135623730951,1.4142135623730951],"rotation":-0.7853981633974483` ) ) ) ) `gltf` wide ) )
    : i xm . . ( material0 cross 0 ) mr_tex tex
    : ~ i rough 0
    : ~ i even 0
    ? >= xm 0 {
        : Image x . ( vec_at [Texture] . cross textures xm ) img
        ~ < even * . x width . x height { = rough + rough ( pixel cross xm even 1 ) = even + even 1 }
    } {}
    ( ok `…across, a pattern is still there, half and half` & > even 4 == * 2 rough * 255 even )
    ( ok `…askew, no one picture says both, and that is said` & ( tells askew `does not lie` ) < . . ( material0 askew 0 ) mr_tex tex 0 )
}

// Three corners with a set of coordinates for each of 0, 1 and 2, all u's of a
// set its number.
@ check_sets → v {
    : ( Vec u ) bin ( vec_new [u] )
    : ( Vec i ) xs ( ints `0 0 0 1 0 0 0 1 0  0 0 0 0 0 0  1 0 1 0 1 0  2 0 2 0 2 0` )
    ~ x xs { ( vec_push_word_u8 bin ( f32_to_bits # f32 # f x ) 4 F ) }
    : String t ( string_from `"images":[{"uri":"p.png"}],"textures":[{"source":0}],"materials":[{"extensions":{EXT}}],"bufferViews":[{"buffer":0,"byteLength":36},{"buffer":0,"byteOffset":36,"byteLength":24},{"buffer":0,"byteOffset":60,"byteLength":24},{"buffer":0,"byteOffset":84,"byteLength":24}],"accessors":[{"bufferView":0,"componentType":5126,"count":3,"type":"VEC3"},{"bufferView":1,"componentType":5126,"count":3,"type":"VEC2"},{"bufferView":2,"componentType":5126,"count":3,"type":"VEC2"},{"bufferView":3,"componentType":5126,"count":3,"type":"VEC2"}],"meshes":[{"primitives":[{"material":0,"attributes":{"POSITION":0,"TEXCOORD_0":1,"TEXCOORD_1":2,"TEXCOORD_2":3}}]}]` )
    : ( Vec String ) kinds ( vec_new [String] )
    ( vec_push [String] kinds ( string_from `"KHR_materials_transmission":{"transmissionTexture":{"index":0,"texCoord":2}}` ) )
    ( vec_push [String] kinds ( string_from `"KHR_materials_pbrSpecularGlossiness":{"diffuseTexture":{"index":0,"texCoord":2}}` ) )
    ( vec_push [String] kinds ( string_from `"KHR_materials_pbrSpecularGlossiness":{"specularGlossinessTexture":{"index":0,"texCoord":0,"extensions":{"KHR_texture_transform":{"texCoord":2}}}}` ) )
    : ( Vec SideFile ) all ( vec_new [SideFile] )
    ( beside all `p.png` ( painted 1 1 3 ( ints `9` ) ) )
    : ~ i good 0
    ~ k kinds {
        : String whole ( with_buffer bin ( string_data ( string_replace t `EXT` ( string_data k ) ) ) )
        : Part p ( part0 ( got ( read_with ( string_data whole ) `gltf` all ) ) 0 0 )
        ? == ( vec_len [f32] . p uv1 ) 6 { ? ( near # f ( vec_at [f32] . p uv1 0 ) 2.0 1.0e-9 ) { = good + good 1 } {} } {}
    }
    ( ok `a texture of an extension has the third set, if it asks for it` == good 3 )
}

@ one_triangle → Part {
    : ~ Part p ( part_new -1 )
    ( push3 . p pos ( v3 0.0 0.0 0.0 ) ) ( push3 . p pos ( v3 1.0 0.0 0.0 ) ) ( push3 . p pos ( v3 0.0 1.0 0.0 ) )
    ( vec_push [u32] . p idx # u32 0 ) ( vec_push [u32] . p idx # u32 1 ) ( vec_push [u32] . p idx # u32 2 )
    ^ p
}

@ check_shapes → v {
    // one of a crowd is bent as its mesh says
    : ~ Scene sc ( scene_new `` )
    : ~ Part p ( one_triangle )
    : Morph far @ Morph { ( string_from `far` ) ( vec_zeroed [f32] 9 ) ( vec_new [f32] ) }
    ( vec_put [f32] . far pos 0 # f32 -5.0 )
    ( vec_push [Morph] . p morphs far )
    : ~ Mesh m ( mesh_of_part `t` p -1 )
    ( vec_push [f] . m weights 1.0 )
    : i k ( scene_mesh sc ( mem_dup m ) )
    : ~ Scatter s ( scatter_new `crowd` k )
    ( scatter_push s ( aff_one ) )
    : i _s ( scene_scatter sc s )
    ( ok `one of a crowd has the shape of its mesh` & ( near . . ( world_box sc ) lo x -5.0 1.0e-6 ) ( near . . ( world_box ( through sc `obj` ) ) lo x -5.0 1.0e-6 ) )
    ( ok `targets that are put in are told of` & ( string_contains ( model_lost sc `obj` ) `morph` ) ! ( string_contains ( model_lost sc `glb` ) `morph` ) )
    // weights that move leave a leaning node alone
    : ~ Scene lean ( scene_new `lean` )
    : i lm ( scene_mesh lean ( mem_dup m ) )
    : Aff shear @ Aff { ( v3 1.0 0.0 0.0 ) ( v3 0.7 1.0 0.2 ) ( v3 0.0 -0.4 2.0 ) ( v3 5.0 6.0 7.0 ) }
    : i n0 ( scene_put_as lean `lean` ( mesh_at lm ) shear )
    : Motion breathes @ Motion { n0 @ Moves { Shape } @ Between { Linear } ( vec_new [f] ) ( vec_new [f] ) }
    ( vec_push [f] . breathes times 0.0 ) ( vec_push [f] . breathes times 1.0 ) ( vec_push [f] . breathes values 0.0 ) ( vec_push [f] . breathes values 1.0 )
    : Anim an @ Anim { ( string_from `a` ) ( vec_new [Motion] ) }
    ( vec_push [Motion] . an motions breathes )
    : i _a ( scene_anim lean an )
    : Scene kept ( through lean `glb` )
    : Aff back ( vec_at [Aff] . ( pose_at kept -1 0.0 ) world n0 )
    ( ok `a node whose weights alone move keeps its shear` & ( near3 . back y . shear y 1.0e-9 ) == 1 ( vec_len [Anim] . kept anims ) )
    // what scene_differs has to see
    : Scene a ( rich )
    : ~ Scene other ( rich )
    ( vec_put [i32] . ( vec_at [Part] . ( vec_at [Mesh] . other meshes 2 ) parts 0 ) joints 1 # i32 0 )
    ( ok `another joint is a difference` > ( string_len ( scene_differs a other 1.0e-6 ) ) 0 )
    : ~ Scene bare ( rich )
    : ~ i bn 0
    ~ < bn ( vec_len [SceneNode] . bare nodes ) {
        : ~ SceneNode q ( mem_dup ( vec_at [SceneNode] . bare nodes bn ) )
        = . q skin -1
        ( vec_put [SceneNode] . bare nodes bn q )
        = bn + bn 1
    }
    ( ok `a node without its skin is a difference` > ( string_len ( scene_differs a bare 1.0e-6 ) ) 0 )
    : ~ Scene slow ( rich )
    : ( Vec Motion ) mo . ( vec_at [Anim] . slow anims 0 ) motions
    : Motion st ( vec_at [Motion] mo 1 )
    ( vec_put [Motion] mo 1 @ Motion { . st node @ Moves { Turn } @ Between { Linear } ( vec_clone [f] . st times ) ( vec_clone [f] . st values ) } )
    ( ok `another way between keys is a difference` > ( string_len ( scene_differs a slow 1.0e-6 ) ) 0 )
    : ~ i change 0
    ~ < change 16 {
        : ~ Scene x ( rich )
        : i ink ? < change 2 2 0
        : ~ Material p ( mem_dup ( vec_at [Material] . x materials ink ) )
        : ~ Camera eye ( mem_dup ( vec_at [Camera] . x cameras 0 ) )
        : ~ Light lamp ( mem_dup ( vec_at [Light] . x lights 0 ) )
        : ( Vec f32 ) at . ( vec_at [Scatter] . x scatters 0 ) at
        ? == change 0 { = . p mode @ AlphaMode { Opaque } } {}
        ? == change 1 { = . p cutoff 0.5 } {}
        ? == change 2 { = . p two_sided F } {}
        ? == change 3 { = . p coat_rough 0.0 } {}
        ? == change 4 { = . . p base_tex sv 1.0 } {}
        ? == change 5 { = . . p base_tex ou 0.0 } {}
        ? == change 6 { = . . p base_tex ov 0.0 } {}
        ? == change 7 { = . eye aspect 0.0 } {}
        ? == change 8 { = . eye far 0.0 } {}
        ? == change 9 { = . eye focus 10.0 } {}
        ? == change 10 { = . lamp color ( v3_all 1.0 ) } {}
        ? == change 11 { = . lamp inner 0.0 } {}
        // (a stretch of the first of the crowd, a turn of the second)
        ? == change 12 { ( vec_put [f32] at 4 # f32 2.0 ) } {}
        ? == change 13 { ( vec_put [f32] at 14 # f32 0.0 ) } {}
        ? == change 14 { = . eye blades 0 } {}
        ? == change 15 { = . lamp outer 0.7 } {}
        ( vec_put [Material] . x materials ink p )
        ( vec_put [Camera] . x cameras 0 eye )
        ( vec_put [Light] . x lights 0 lamp )
        ? == 0 ( string_len ( scene_differs a x 1.0e-6 ) ) { ( nurl_println ( nurl_str_int change ) ) ( ok `one thing that is changed is a difference` F ) } {}
        = change + change 1
    }
    ( ok `the scene itself is none` ( none ( scene_differs a ( rich ) 1.0e-6 ) ) )
}

@ obj_with s obj s mtl → Scene {
    : ( Vec SideFile ) all ( vec_new [SideFile] )
    ( beside all `a.png` ( painted 2 1 3 ( ints `10 10 10 200 200 200` ) ) )
    ( beside all `b.png` ( painted 2 1 3 ( ints `30 30 30 90 90 90` ) ) )
    ( beside all `c.png` ( painted 2 1 3 ( ints `250 0 0 0 250 0` ) ) )
    ( beside all `m.mtl` ( bytes_of mtl ) )
    ^ ( got ( read_with obj `obj` all ) )
}

@ check_mtl → v {
    : s use `mtllib m.mtl\nv 0 0 0\nv 1 0 0\nv 0 1 0\nusemtl m\nf 1 2 3\n`
    : Scene two ( obj_with use `newmtl m\nmap_Kd c.png\nnewmtl n\nmap_Kd -clamp on c.png\n` )
    ( ok `a map held at its edges holds no other` & ! ( is_clamped two . . ( material0 two 0 ) base_tex tex ) ( is_clamped two . . ( material0 two 1 ) base_tex tex ) )
    : Scene late ( obj_with `v 0 0 0\nv 1 0 0\nv 0 1 0\nusemtl m\nf 1 2 3\nmtllib m.mtl\n` `newmtl m\nKd 1 0 0\n` )
    ( ok `a library after its use says what the material is` & == 1 ( vec_len [Material] . late materials ) & == 0 . ( part0 late 0 0 ) material ( near3 . ( material0 late 0 ) base ( v3 1.0 0.0 0.0 ) 1.0e-9 ) )
    : Material dark ( material0 ( obj_with use `newmtl m\nKe 0 0 0\nmap_Ke c.png\n` ) 0 )
    : Material lit ( material0 ( obj_with use `newmtl m\nmap_Ke c.png\n` ) 0 )
    ( ok `a light of nothing is none, one not told is the picture's` & ( near3 . dark emit ( v3_zero ) 1.0e-9 ) ( near3 . lit emit ( v3_all 1.0 ) 1.0e-9 ) )
    : Material dull ( material0 ( obj_with use `newmtl m\nPm 0\nmap_Pm a.png\n` ) 0 )
    : Material metal ( material0 ( obj_with use `newmtl m\nmap_Pm a.png\n` ) 0 )
    ( ok `a metalness of nothing is none, one not told is the picture's` & == 0.0 . dull metallic == 1.0 . metal metallic )
    : Scene lies ( obj_with use `newmtl m\nmap_Pr -s 2 1 1 a.png\nmap_Pm b.png\n` )
    : i j . . ( material0 lies 0 ) mr_tex tex
    ( ok `maps that lie differently are joined where they lie` & & == 10 ( pixel lies j 0 1 ) == 200 ( pixel lies j 1 1 ) & & == 10 ( pixel lies j 2 1 ) == 30 ( pixel lies j 0 2 ) & == 30 ( pixel lies j 1 2 ) == 90 ( pixel lies j 2 2 ) )
    : Scene apart ( obj_with use `newmtl m\nPr 0.25\nmap_Pr -s 1.5 1 1 a.png\nmap_Pm b.png\n` )
    ( ok `…and left out, and named, where no one picture says both` & & ( tells apart `joined` ) < . . ( material0 apart 0 ) mr_tex tex 0 == 0.25 . ( material0 apart 0 ) rough )
    : Scene held ( obj_with use `newmtl m\nmap_Pr -clamp on a.png\nmap_Kd -clamp on c.png\nmap_d -clamp on b.png\n` )
    ( ok `joined pictures are held at their edges as their sources are` & ( is_clamped held . . ( material0 held 0 ) mr_tex tex ) ( is_clamped held . . ( material0 held 0 ) base_tex tex ) )
}

@ side_named ModelFiles w s name → b { ~ f . w beside { ? != 0 ( nurl_str_eq ( string_data . f name ) name ) { ^ T } {} } ^ F }

// Two groups in turn, under an object of a long name: two meshes, however often.
@ check_obj_turns → v {
    : ~ String o ( string_from `v 0 0 0\nv 1 0 0\nv 0 1 0\no ` )
    : ~ i k 0
    ~ < k 1000 { ( string_push_char o 110 ) = k + k 1 }
    ( string_push_char o 10 )
    = k 0
    ~ < k 10000 { ( string_push_str o `g a\nf 1 2 3\ng b\nf 1 2 3\n` ) = k + k 1 }
    ( ok `a name used again takes nothing more` == 2 ( vec_len [Mesh] . ( got ( read_text ( string_data o ) `obj` ) ) meshes ) )
}

@ check_obj_more → v {
    // the same quad, that turns inwards, before and after its places
    : s places `v 0 0 0\nv 0.2 0.2 0\nv 1 0 0\nv 0 1 0\nv 0 0 1\n`
    : ~ String before ( string_from `f 1 2 3 4\nf 1 2 3 5 4\n` )
    ( string_push_str before places )
    : ~ String after ( string_from places )
    ( string_push_str after `f 1 2 3 4\nf 1 2 3 5 4\n` )
    : Part pb ( part0 ( got ( read_text ( string_data before ) `obj` ) ) 0 0 )
    : Part pa ( part0 ( got ( read_text ( string_data after ) `obj` ) ) 0 0 )
    ( ok `faces before their places are cut as after them` & == 5 ( part_triangles pb ) & ( same_f32 . pa pos . pb pos 0.0 ) ( vec_eq [u32] . pa idx . pb idx \ u32 x u32 y → b { ^ == x y } ) )
    ( refused `a coordinate that is not there is no corner without one` ( read_text `v 0 0 0\nv 1 0 0\nv 0 1 0\nvt 0 0\nf 1/-2 2/-2 3/-2\n` `obj` ) `not there` )
    // points
    : Scene sc ( got ( read_text `v 0 0 0\nv 1 0 0\nv 2 0 0\no one\nusemtl red\np 1 2\nf 1 2 3\no two\nusemtl blue\np 3\n` `obj` ) )
    ( ok `points are of their object and their material` & & == 2 ( vec_len [Mesh] . sc meshes ) == 2 ( part_vertices ( part0 sc 0 0 ) ) & == 0 . ( part0 sc 0 0 ) material == 1 . ( part0 sc 1 0 ) material )
    : Scene back ( through sc `obj` )
    ( ok `…when they are written, too` & == 0 . ( part0 back 0 0 ) material == 1 . ( part0 back 1 0 ) material )
    // two walls that meet, rounded, of one material and of two
    : s walls `v 0 0 0\nv 0 1 0\nv 1 0 0\nv 0 0 1\ns 1\nf 1 3 2\nMTLf 1 2 4\n`
    : Part one ( part0 ( got ( read_text ( string_data ( string_replace ( string_from walls ) `MTL` `` ) ) `obj` ) ) 0 0 )
    : Scene split ( got ( read_text ( string_data ( string_replace ( string_from walls ) `MTL` `usemtl other\n` ) ) `obj` ) )
    ( ok `a smoothing group goes on across materials` & & == 2 ( vec_len [Part] . ( vec_at [Mesh] . split meshes 0 ) parts ) ( near3 ( at3 . one nrm 0 ) ( at3 . ( part0 split 0 0 ) nrm 0 ) 1.0e-7 ) ( near3 ( at3 . one nrm 0 ) ( at3 . ( part0 split 0 1 ) nrm 0 ) 1.0e-7 ) )
    // one place with a hundred coordinates, and with the first of them again
    : ~ String fan ( string_from places )
    : ~ i k 0
    ~ < k 100 { ( string_push_str fan `vt 0.` ) ( string_push_int fan + 100 k ) ( string_push_str fan ` 0\n` ) = k + k 1 }
    = k 1
    ~ <= k 100 { ( string_push_str fan `f 1/` ) ( string_push_int fan k ) ( string_push_str fan ` 2 3\n` ) = k + k 1 }
    ( string_push_str fan `f 1/1 2 3\n` )
    : Part many ( part0 ( got ( read_text ( string_data fan ) `obj` ) ) 0 0 )
    ( ok `a place of very many corners is not looked through to its end` & == 101 ( part_triangles many ) & == 103 ( part_vertices many ) ( near # f ( vec_at [f32] . many uv * 2 # i ( vec_at [u32] . many idx 300 ) ) 0.1 1.0e-7 ) )
    // two models in one folder have pictures of their own
    ?? ( model_write ( rich ) `obj` `chair` ) {
        T w → { ( ok `a picture's file begins with its model's name` & ( side_named w `chair_textures/paint.png` ) ! ( side_named w `paint.png` ) ) }
        F e → { ( ok ( string_data e ) F ) }
    }
    ?? ( model_write ( rich ) `usda` `chair` ) {
        T w → { ( ok `…and stands in a folder of its own beside a USD text` & ( side_named w `chair_textures/0.png` ) ( string_contains ( _tx_string ( slice_from_vec [u] . w own ) ) `@chair_textures/0.png@` ) ) }
        F e → { ( ok ( string_data e ) F ) }
    }
}

@ check_ply_more → v {
    : Part p ( part0 ( got ( read_text `ply\nformat ascii 1.0\nelement vertex 1\nproperty float x\nproperty float y\nproperty float z\nproperty uchar red\nproperty float green\nproperty ushort blue\nend_header\n0 0 0 255 1 65535\n` `ply` ) ) 0 0 )
    ( ok `every colour is of its own kind of number` & == 4 ( vec_len [f32] . p col ) & ( near # f ( vec_at [f32] . p col 1 ) 1.0 1.0e-6 ) ( near # f ( vec_at [f32] . p col 2 ) 1.0 1.0e-6 ) )
    : Part q ( part0 ( got ( read_text `ply\nformat ascii 1.0\nelement face 1\nproperty list uchar int vertex_indices\nelement tristrips 1\nproperty list int int vertex_indices\nelement vertex 4\nproperty float x\nproperty float y\nproperty float z\nend_header\n3 0 1 2\n3 0 2 3\n0 0 0\n1 0 0\n1 1 0\n0 1 0\n` `ply` ) ) 0 0 )
    ( ok `faces and strips before the vertices are both read` & == 2 ( part_triangles q ) & == 1 # i ( vec_at [u32] . q idx 1 ) == 3 # i ( vec_at [u32] . q idx 5 ) )
    // a hundred coordinates at one vertex, and the first of them again
    : ~ String t ( string_from `ply\nformat ascii 1.0\nelement vertex 3\nproperty float x\nproperty float y\nproperty float z\nelement face 101\nproperty list uchar int vertex_indices\nproperty list uchar float texcoord\nend_header\n0 0 0\n1 0 0\n0 1 0\n` )
    : ~ i k 0
    ~ < k 101 { ( string_push_str t `3 0 1 2 6 ` ) ( string_push_int t % k 100 ) ( string_push_str t ` 0 0 0 0 0\n` ) = k + k 1 }
    : Part many ( part0 ( got ( read_text ( string_data t ) `ply` ) ) 0 0 )
    ( ok `a vertex of very many coordinates is not looked through to its end` & == 101 ( part_triangles many ) == 103 ( part_vertices many ) )
}

@ check_splats_more → v {
    // the fourth degree turns as the others do
    : ~ Splats s @ Splats { ( string_from `s` ) 4 ( vec_new [f32] ) ( vec_new [f32] ) ( vec_new [f32] ) ( vec_new [f32] ) ( vec_new [f32] ) }
    ( push3 . s pos ( v3 1.0 2.0 3.0 ) ) ( push3 . s size ( v3_all 0.1 ) )
    ( vec_push [f32] . s rot # f32 0.0 ) ( vec_push [f32] . s rot # f32 0.0 ) ( vec_push [f32] . s rot # f32 0.0 ) ( vec_push [f32] . s rot # f32 1.0 )
    ( vec_push [f32] . s alpha # f32 0.5 )
    : ~ i j 0
    ~ < j 75 { ( vec_push [f32] . s sh # f32 * 0.02 # f - % * j 7 23 11 ) = j + j 1 }
    : ~ Splats r ( mem_dup s )
    : Aff third ( aff_trs ( v3_zero ) ( quat_axis ( v3 1.0 2.0 3.0 ) 2.0943951023931953 ) ( v3_all 1.0 ) )
    ( _splats_move r third )
    : ~ f moved 0.0
    : ~ f before 0.0
    : ~ f after 0.0
    = j 48
    ~ < j 75 {
        : f x # f ( vec_at [f32] . s sh j )
        : f y # f ( vec_at [f32] . r sh j )
        = moved + moved ( float_abs - x y )
        = before + before * x x
        = after + after * y y
        = j + j 1
    }
    ( _splats_move r third ) ( _splats_move r third )
    ( ok `the fourth degree is turned, and three thirds of a turn are none` & & > moved 0.1 ( near before after 1.0e-6 ) ( same_f32 . s sh . r sh 1.0e-5 ) )
    // half a turn about z changes the sign of what is odd in x and y: all of m = ±1, ±3
    : ~ Splats h ( mem_dup s )
    ( _splats_move h ( aff_trs ( v3_zero ) ( quat_axis ( v3 0.0 0.0 1.0 ) 3.141592653589793 ) ( v3_all 1.0 ) ) )
    : ~ b odd T
    = j 0
    ~ < j 9 {
        : f x # f ( vec_at [f32] . s sh + 48 * 3 j )
        ? ( near # f ( vec_at [f32] . h sh + 48 * 3 j ) ? == 1 % j 2 - 0.0 x x 1.0e-6 ) {} { = odd F }
        = j + j 1
    }
    ( ok `…half a turn changes what is odd, and nothing else` odd )
    // numbers that are missing are said, wherever the splats stand
    : ~ Scene sc ( scene_new `` )
    : i k ( scene_splats sc @ Splats { ( string_new ) 0 ( vec_clone [f32] . s pos ) ( vec_new [f32] ) ( vec_new [f32] ) ( vec_new [f32] ) ( vec_new [f32] ) } )
    : i _n ( scene_put sc `s` ( splats_at k ) ( v3 1.0 0.0 0.0 ) )
    ?? ( splat_write sc ) { T _ → { ( ok `splats without their numbers are not written` F ) } F e → { ( ok `splats without their numbers are not written` ( string_contains e `not every number for every one of them` ) ) } }
    ?? ( splat_write_ply sc ) { T _ → { ( ok `…nor as PLY` F ) } F e → { ( ok `…nor as PLY` ( string_contains e `not every number for every one of them` ) ) } }
    : Scene fine ( _splat_scene s )
    ( ok `colours by direction are told of where they are lost` & ( string_contains ( model_lost fine `splat` ) `direction` ) == 0 ( string_len ( model_lost fine `ply` ) ) )
}

@ check_stl_more → v {
    // two facets, the second of them red as VisCAM says it, the first with bits
    // that are no colour
    : ( Vec u ) v ( vec_zeroed [u] 184 )
    : ( Slice u ) b2 ( slice_from_vec [u] v )
    ( slice_put_u32_le b2 80 2 )
    ( slice_put_u32_le b2 + 84 24 ( f32_to_bits # f32 1.0 ) ) ( slice_put_u32_le b2 + 84 40 ( f32_to_bits # f32 1.0 ) )
    ( slice_put_u32_le b2 + 134 24 ( f32_to_bits # f32 1.0 ) ) ( slice_put_u32_le b2 + 134 44 ( f32_to_bits # f32 1.0 ) )
    ( slice_put [u] b2 + 84 48 # u 31 )
    ( slice_put [u] b2 + 134 49 # u 252 )
    : Part p ( part0 ( got ( model_read b2 `stl` ( around_none ) ) ) 0 0 )
    ? == 24 ( vec_len [f32] . p col ) {
        : i a # i ( vec_at [u32] . p idx 0 )
        : i c # i ( vec_at [u32] . p idx 3 )
        ( ok `a facet that is marked has its colour, one that is not has none` & ( near3 @ V3 { # f ( vec_at [f32] . p col * 4 a ) # f ( vec_at [f32] . p col + * 4 a 1 ) # f ( vec_at [f32] . p col + * 4 a 2 ) } ( v3_all 1.0 ) 1.0e-9 ) ( near3 @ V3 { # f ( vec_at [f32] . p col * 4 c ) # f ( vec_at [f32] . p col + * 4 c 1 ) # f ( vec_at [f32] . p col + * 4 c 2 ) } ( v3 1.0 0.0 0.0 ) 1.0e-9 ) )
    } { ( ok `a facet that is marked has its colour, one that is not has none` F ) }
}

@ package s model s name → ( Vec u ) {
    : Zip z ( zip_new )
    ?? ( zip_add z `_rels/.rels` ( bytes_of ( string_data ( string_replace ( string_from `<Relationships><Relationship Target="/NAME" Type="x/3dmodel"/></Relationships>` ) `NAME` ( string_data ( string_replace ( string_from name ) `&` `&amp;` ) ) ) ) ) ) { T _ → {} F _ → {} }
    ?? ( zip_add z name ( bytes_of model ) ) { T _ → {} F _ → {} }
    ^ ( zip_finish z )
}

@ read_package s model → !Scene String { : ( Vec u ) v ( package model `3D/3dmodel.model` ) ^ ( model_read ( slice_from_vec [u] v ) `3mf` ( around_none ) ) }

@ check_3mf_more → v {
    : s mesh `<mesh><vertices><vertex x="X0" y="0" z="0"/><vertex x="1" y="0" z="0"/><vertex x="0" y="1" z="0"/></vertices><triangles><triangle v1="0" v2="1" v3="2"/></triangles></mesh></object>`
    : String solid ( string_from `<model unit="meter"><resources><object id="1">` )
    : ~ String good ( string_replace solid `none` `` )
    ( string_push_str good ( string_data ( string_replace ( string_from mesh ) `X0` `0` ) ) )
    : ~ String built ( string_clone good )
    ( string_push_str built `</resources><build><item objectid="1"/></build></model>` )
    : ( Vec u ) odd ( package ( string_data built ) `3D/a&b.model` )
    ( ok `a part whose name has an entity in it is found` == 1 ( vec_len [Mesh] . ( got ( model_read ( slice_from_vec [u] odd ) `3mf` ( around_none ) ) ) meshes ) )
    // built of nothing is not the same as not saying
    : ~ String nothing_built ( string_clone good )
    ( string_push_str nothing_built `</resources><build/></model>` )
    : ~ String silent ( string_clone good )
    ( string_push_str silent `</resources></model>` )
    ( ok `an empty build shows nothing, none at all shows what there is` & ( box3_is_none ( world_box ( got ( read_package ( string_data nothing_built ) ) ) ) ) ! ( box3_is_none ( world_box ( got ( read_package ( string_data silent ) ) ) ) ) )
    : ~ Scene unseen ( scene_new `` )
    : i um ( scene_mesh unseen ( mesh_of_part `t` ( one_triangle ) -1 ) )
    : ~ SceneNode un ( scene_node_new `t` -1 ( mesh_at um ) )
    = . un hidden T
    : i _u ( scene_node unseen un )
    ( ok `what is hidden stays so` ( box3_is_none ( world_box ( through unseen `3mf` ) ) ) )
    : ~ String far ( string_from `<model><resources><object id="1">` )
    ( string_push_str far ( string_data ( string_replace ( string_from mesh ) `X0` `1e39` ) ) )
    ( string_push_str far `</resources></model>` )
    ( refused `a place that 32 bits cannot hold` ( read_package ( string_data far ) ) `finite` )
    // two thousand times two thousand
    : ~ String bomb ( string_clone good )
    : ~ i level 2
    ~ < level 4 {
        ( string_push_str bomb `<object id="` ) ( string_push_int bomb level ) ( string_push_str bomb `"><components>` )
        : ~ i k 0
        ~ < k 2000 { ( string_push_str bomb `<component objectid="` ) ( string_push_int bomb - level 1 ) ( string_push_str bomb `"/>` ) = k + k 1 }
        ( string_push_str bomb `</components></object>` )
        = level + level 1
    }
    ( string_push_str bomb `</resources><build><item objectid="3"/></build></model>` )
    ( refused `components that unfold to millions` ( read_package ( string_data bomb ) ) `200000` )
    // a long name on very many nodes, and a long path that every object is known by
    : ~ String named ( string_from `<model><resources><object id="1" name="` )
    : ~ i q 0
    ~ < q 1000 { ( string_push_char named 110 ) = q + q 1 }
    ( string_push_str named `">` )
    ( string_push_str named ( string_data ( string_replace ( string_from mesh ) `X0` `0` ) ) )
    ( string_push_str named `<object id="2"><components>` )
    = q 0
    ~ < q 400 { ( string_push_str named `<component objectid="1"/>` ) = q + q 1 }
    ( string_push_str named `</components></object></resources><build>` )
    = q 0
    ~ < q 400 { ( string_push_str named `<item objectid="2"/>` ) = q + q 1 }
    ( string_push_str named `</build></model>` )
    ( refused `a name of a thousand letters on 160,000 nodes` ( read_package ( string_data named ) ) `far more` )
    : ~ String path ( string_from `3D/` )
    = q 0
    ~ < q 60000 { ( string_push_char path 112 ) = q + q 1 }
    : ~ String known ( string_from `<model><resources>` )
    = q 0
    ~ < q 5000 { ( string_push_str known `<object id="` ) ( string_push_int known q ) ( string_push_str known `"/>` ) = q + q 1 }
    ( string_push_str known `</resources></model>` )
    : ( Vec u ) deep ( package ( string_data known ) ( string_data path ) )
    ( refused `a path of 60,000 letters for 5,000 objects` ( model_read ( slice_from_vec [u] deep ) `3mf` ( around_none ) ) `far more` )
    // a hundred colours at one vertex, and the first of them again
    : ~ String dots ( string_from `<model unit="meter"><resources><colorgroup id="9">` )
    : ~ i k 0
    ~ < k 100 { ( string_push_str dots `<color color="#1020` ) ( string_push_int dots + 10 % k 90 ) ( string_push_str dots `"/>` ) = k + k 1 }
    ( string_push_str dots `</colorgroup><object id="1"><mesh><vertices><vertex x="0" y="0" z="0"/><vertex x="1" y="0" z="0"/><vertex x="0" y="1" z="0"/></vertices><triangles>` )
    = k 0
    ~ < k 101 { ( string_push_str dots `<triangle v1="0" v2="1" v3="2" pid="9" p1="` ) ( string_push_int dots % k 100 ) ( string_push_str dots `" p2="0" p3="0"/>` ) = k + k 1 }
    ( string_push_str dots `</triangles></mesh></object></resources></model>` )
    : Part many ( part0 ( got ( read_package ( string_data dots ) ) ) 0 0 )
    ( ok `a vertex of very many colours is not looked through to its end` & == 101 ( part_triangles many ) == 103 ( part_vertices many ) )
    // colours stand on their material
    : ~ Scene dyed ( scene_new `` )
    : ~ Material glassy ( material_new `red` ( v3 1.0 0.0 0.0 ) 0.0 1.0 )
    = . glassy alpha 0.4
    = . glassy mode @ AlphaMode { Blend }
    : ~ Part white ( one_triangle )
    : ~ i c 0
    ~ < c 12 { ( vec_push [f32] . white col # f32 1.0 ) = c + c 1 }
    : i gm ( scene_material dyed glassy )
    : i wm ( scene_mesh dyed ( mesh_of_part `t` white gm ) )
    : i _w ( scene_put dyed `t` ( mesh_at wm ) ( v3_zero ) )
    : Part red ( part0 ( through dyed `3mf` ) 0 0 )
    ( ok `a part's colours are written with its material's` & == 12 ( vec_len [f32] . red col ) & & ( near # f ( vec_at [f32] . red col 0 ) 1.0 1.0e-6 ) ( near # f ( vec_at [f32] . red col 1 ) 0.0 1.0e-6 ) ( near # f ( vec_at [f32] . red col 3 ) 0.4 1.0e-6 ) )
}

// The Collada file of these tests with one thing in it said otherwise.
@ dae_but s from s to → Scene {
    : String t ( dae_text `Y_UP` )
    ? ( string_contains t from ) {} { ( ok from F ) }
    ^ ( got ( read_text ( string_data ( string_replace t from to ) ) `dae` ) )
}

@ dae_picture s init → Scene {
    : ( Vec SideFile ) all ( vec_new [SideFile] )
    ( beside all `tex.png` ( painted 1 1 3 ( ints `9` ) ) )
    ( beside all `a&amp;b.png` ( painted 1 1 3 ( ints `9` ) ) )
    : ~ String t ( string_replace ( dae_text `Y_UP` ) `<color>1 0.5 0 1</color>` `<texture texture="pic" texcoord="UV"/>` )
    : ~ String im ( string_from `</asset><library_images><image id="pic"><init_from>` )
    ( string_push_str im init ) ( string_push_str im `</init_from></image></library_images>` )
    = t ( string_replace t `</asset>` ( string_data im ) )
    ^ ( got ( read_with ( string_data t ) `dae` all ) )
}

@ has_picture Scene sc → b { ^ >= . . ( material0 sc 0 ) base_tex tex 0 }

@ check_xml → v {
    ( ok `a text in pieces is one` & ( has_picture ( dae_picture `te<!-- x -->x.<![CDATA[png]]>` ) ) ( has_picture ( dae_picture `<![CDATA[tex]]>.p&#110;g` ) ) )
    ( ok `what CDATA says is meant as it stands` & ( has_picture ( dae_picture `<![CDATA[a&amp;b.png]]>` ) ) ! ( has_picture ( dae_picture `a&amp;b.png` ) ) )
    : Scene sc ( dae_but `<geometry id="g"` `<geometry id="&#103;"` )
    ( ok `a name is the same however it is written` == 2 ( part_triangles ( part0 sc 0 0 ) ) )
    : Scene quoted ( dae_but `<node id="b" sid="bone"` `<node id="b" sid="b&#x6f;ne" extra="&quot;&apos;"` )
    ( ok `…a joint's, too` == 1 ( vec_len [Skin] . quoted skins ) )
}

@ motion_of Scene sc s node i what → Motion {
    : i n ( scene_find sc node )
    ~ a . sc anims { ~ m . a motions { ? & == . m node n == what / ( motion_kind m ) 3 { ^ ( mem_dup m ) } {} } }
    ^ @ Motion { -1 @ Moves { Place } @ Between { Step } ( vec_new [f] ) ( vec_new [f] ) }
}

@ x_at Scene sc s node f t → f {
    : i n ( scene_find sc node )
    ? < n 0 { ^ -999.0 } {}
    ^ . . ( vec_at [Aff] . ( pose_at sc 0 t ) world n ) t x
}

@ check_dae_more → v {
    // what is seen through
    : s shiny `<shininess><float>6</float></shininess>`
    : Material gone ( material0 ( dae_but shiny `<transparent opaque="A_ONE"><color>1 1 1 0</color></transparent><transparency><float>1</float></transparency>` ) 0 )
    : Material solid ( material0 ( dae_but shiny `<transparent opaque="A_ONE"><color>1 1 1 1</color></transparent><transparency><float>0</float></transparency>` ) 0 )
    ( ok `a colour that lets all through is not to be seen` & & == 0.0 . gone alpha ?? . gone mode { Blend → T _ → F } == 1.0 . solid alpha )
    // a source asked for a thousand times is read once, and one kind of input is
    // one
    : ~ String again ( string_from `<input semantic="NORMAL" source="#n" offset="1"/>` )
    : ~ i k 0
    ~ < k 1000 { ( string_push_str again `<input semantic="NORMAL" source="#n" offset="1"/>` ) = k + k 1 }
    : Scene many ( dae_but `<input semantic="NORMAL" source="#n" offset="1"/>` ( string_data again ) )
    ( ok `an input said a thousand times is one` & == 4 ( part_vertices ( part0 many 0 0 ) ) ( near3 ( at3 . ( part0 many 0 0 ) nrm 0 ) ( v3 0.0 0.0 1.0 ) 1.0e-9 ) )
    ( ok `sets of coordinates go by their numbers` ( check_dae_sets ) )
    // a square with a square hole, then with two
    : s poly `<polylist material="s" count="1"><input semantic="VERTEX" source="#v" offset="0"/><input semantic="NORMAL" source="#n" offset="1"/><vcount>4</vcount><p>0 0 1 0 2 0 3 0</p></polylist>`
    : s list `<float_array id="pa" count="12">0 0 0 200 0 0 200 100 0 0 100 0</float_array><technique_common><accessor source="#pa" count="4" stride="3"/>`
    : ~ String holed ( string_replace ( dae_text `Y_UP` ) poly `<polygons count="1"><input semantic="VERTEX" source="#v" offset="0"/><ph><p>0 1 2 3</p><h>4 5 6 7</h><h>8 11 10 9</h></ph></polygons>` )
    = holed ( string_replace holed list `<float_array id="pa" count="36">0 0 0 200 0 0 200 100 0 0 100 0 20 20 0 60 20 0 60 80 0 20 80 0 100 40 0 150 40 0 150 60 0 100 60 0</float_array><technique_common><accessor source="#pa" count="12" stride="3"/>` )
    = holed ( string_replace holed `<vertex_weights count="4">` `<vertex_weights count="0">` )
    : Part ring ( part0 ( got ( read_text ( string_data holed ) `dae` ) ) 0 0 )
    ( ok `a polygon keeps its holes` & == 14 ( part_triangles ring ) ( near ( area_of ring ) - - 20000.0 2400.0 1000.0 1.0e-6 ) )
    // half on a joint that is ten up, half on none
    : ~ String half ( string_replace ( dae_text `Y_UP` ) `<v>0 0 0 0 0 0 0 0</v>` `<v>0 0 -1 0 0 0 0 0 0 0</v>` )
    = half ( string_replace half `<vcount>1 1 1 1</vcount>` `<vcount>2 1 1 1</vcount>` )
    : Scene hs ( got ( read_text ( string_data half ) `dae` ) )
    : i worn ( scene_find hs `worn` )
    ? >= worn 0 {
        : Part bent ( pose_part hs ( pose_at hs -1 0.0 ) worn 0 )
        // (the joint lifts by 50 of the file's hundredths)
        ( ok `what no joint moves stays where it was bound` & ( near . ( at3 . bent pos 0 ) y 0.25 1.0e-6 ) ( near . ( at3 . bent pos 1 ) y 0.5 1.0e-6 ) )
    } { ( ok `what no joint moves stays where it was bound` F ) }
    ( refused `a controller of itself` ( read_text ( string_data ( string_replace ( dae_text `Y_UP` ) `<skin source="#g">` `<skin source="#k">` ) ) `dae` ) `controllers` )
    // two that stand for one
    : Scene twins ( dae_but `<node id="b" sid="bone"` `<node id="other"><instance_node url="#spin"/></node><node id="b" sid="bone"` )
    : ~ i turned 0
    ~ a . twins anims { ~ m . a motions { ? == 1 / ( motion_kind m ) 3 { = turned + turned 1 } {} } }
    ( ok `every node that stands for a moving one moves` == turned 2 )
    // only part of a list is the keys
    : ~ String part ( string_replace ( dae_text `Y_UP` ) `<float_array count="2">0 2</float_array>` `<float_array count="4">99 0 2 77</float_array><technique_common><accessor offset="1" count="2" stride="1"><param name="TIME" type="float"/></accessor></technique_common>` )
    = part ( string_replace part `<float_array count="2">0 180</float_array>` `<float_array count="4">0 5 180 5</float_array><technique_common><accessor count="2" stride="2"><param name="ANGLE" type="float"/><param type="float"/></accessor></technique_common>` )
    : Scene ps ( got ( read_text ( string_data part ) `dae` ) )
    : Motion turn ( motion_of ps `spin` 1 )
    : i nt ( vec_len [f] . turn times )
    ( ok `keys are read as their accessors show them` & > nt 1 ( near ? > nt 0 ( vec_at [f] . turn times - nt 1 ) 0.0 2.0 1.0e-9 ) )
    // a step, then a straight way
    : ~ String steps ( string_replace ( dae_text `Y_UP` ) `<float_array count="2">0 2</float_array>` `<float_array count="3">0 1 2</float_array>` )
    = steps ( string_replace steps `<float_array count="2">0 180</float_array>` `<float_array count="3">0 1000 2000</float_array>` )
    = steps ( string_replace steps `<Name_array count="2">LINEAR LINEAR</Name_array>` `<Name_array count="3">STEP LINEAR LINEAR</Name_array>` )
    = steps ( string_replace steps `spin/rz.ANGLE` `spin/tr.X` )
    = steps ( string_replace steps `<translate>0 0 100</translate>` `<translate sid="tr">0 0 100</translate>` )
    : Scene st ( got ( read_text ( string_data steps ) `dae` ) )
    ( ok `a value stays until it steps, though others go straight` & & ( near ( x_at st `spin` 0.5 ) 0.0 1.0e-6 ) ( near ( x_at st `spin` 0.999 ) 0.0 1.0e-6 ) & ( near ( x_at st `spin` 1.0 ) 10.0 1.0e-6 ) ( near ( x_at st `spin` 1.5 ) 15.0 1.0e-6 ) )
    : Scene sg ( through st `glb` )
    ( ok `…as GLB, too` & ( near ( x_at sg `spin` 0.999 ) 0.0 1.0e-6 ) ( near ( x_at sg `spin` 1.5 ) 15.0 1.0e-6 ) )
}

@ area_of Part p → f {
    : ~ f area 0.0
    : ~ i t 0
    ~ < t ( part_triangles p ) {
        : V3 a ( at3 . p pos # i ( vec_at [u32] . p idx * 3 t ) )
        = area + area * 0.5 . ( v3_cross ( v3_sub ( at3 . p pos # i ( vec_at [u32] . p idx + * 3 t 1 ) ) a ) ( v3_sub ( at3 . p pos # i ( vec_at [u32] . p idx + * 3 t 2 ) ) a ) ) z
        = t + t 1
    }
    ^ area
}

// Coordinates of set 1 before those of set 0, and a material bound to set 1 in
// one place and to none in another.
@ check_dae_sets → b {
    : ~ String t ( string_replace ( dae_text `Y_UP` ) `<input semantic="NORMAL" source="#n" offset="1"/>` `<input semantic="TEXCOORD" source="#u1" offset="1" set="1"/><input semantic="TEXCOORD" source="#u0" offset="1" set="0"/>` )
    = t ( string_replace t `<vertices id="v">` `<source id="u0"><float_array count="2">0.25 0</float_array><technique_common><accessor count="1" stride="2"/></technique_common></source><source id="u1"><float_array count="2">0.75 0</float_array><technique_common><accessor count="1" stride="2"/></technique_common></source><vertices id="v">` )
    = t ( string_replace t `<color>1 0.5 0 1</color>` `<texture texture="pic" texcoord="UV"/>` )
    = t ( string_replace t `</asset>` `</asset><library_images><image id="pic"><init_from>tex.png</init_from></image></library_images>` )
    = t ( string_replace t `<node id="b" sid="bone"` `<node id="again"><instance_geometry url="#g"><bind_material><technique_common><instance_material symbol="s" target="#m"><bind_vertex_input semantic="UV" input_semantic="TEXCOORD" input_set="1"/></instance_material></technique_common></bind_material></instance_geometry></node><node id="b" sid="bone"` )
    : ( Vec SideFile ) all ( vec_new [SideFile] )
    ( beside all `tex.png` ( painted 1 1 3 ( ints `9` ) ) )
    : Scene sc ( got ( read_with ( string_data t ) `dae` all ) )
    : i a ( scene_find sc `spin` )
    : i b2 ( scene_find sc `again` )
    ? | < a 0 < b2 0 { ^ F } {}
    : Part p ( part0 sc . ( vec_at [SceneNode] . sc nodes a ) mesh 0 )
    : Part q ( part0 sc . ( vec_at [SceneNode] . sc nodes b2 ) mesh 0 )
    ? | == 0 ( vec_len [f32] . p uv ) == 0 ( vec_len [f32] . p uv1 ) { ^ F } {}
    : b sets & ( near # f ( vec_at [f32] . p uv 0 ) 0.25 1.0e-9 ) ( near # f ( vec_at [f32] . p uv1 0 ) 0.75 1.0e-9 )
    ^ & & sets == 0 . . ( material0 sc . p material ) base_tex set == 1 . . ( material0 sc . q material ) base_tex set
}

@ check_lost → v {
    : ~ Scene sc ( scene_new `` )
    : ~ Part p ( one_triangle )
    : ~ i k 0
    ~ < k 12 { ( vec_push [f32] . p col # f32 ? == k 7 0.5 1.0 ) = k + k 1 }
    = k 0
    ~ < k 6 { ( vec_push [f32] . p uv # f32 0.0 ) = k + k 1 }
    : i m ( scene_mesh sc ( mesh_of_part `t` p -1 ) )
    : i _n ( scene_put sc `t` ( mesh_at m ) ( v3_zero ) )
    ( ok `colours that let light through are told of for an OBJ` & ( string_contains ( model_lost sc `obj` ) `light through` ) == 0 ( string_len ( model_lost sc `ply` ) ) )
    ( ok `coordinates are told of for an STL` & ( string_contains ( model_lost sc `stl` ) `texture coordinates` ) ! ( string_contains ( model_lost sc `obj` ) `coordinates` ) )
    = . sc sky ( sky_color ( v3 0.1 0.2 0.3 ) )
    ( ok `a sky of one colour is kept by USD` & == 0 ( string_len ( model_lost sc `usda` ) ) ( string_contains ( model_lost sc `glb` ) `sky` ) )
    = . sc sky ( sky_physical ( v3 0.0 1.0 0.0 ) 2.0 )
    ( ok `…one with a sun is not` ( string_contains ( model_lost sc `usda` ) `sky` ) )
}

// ── sets, names, what is lost, and work that has an end ──

// The scene that a Collada file has whose inputs are `inputs` (sets 0, 1 and 2
// are #u0, #u1 and #u2, all u's of a set 0.25 times its number and one), with a
// picture on its colour by the name A and on its glow by the name B, bound so.
@ dae_sets s inputs s bound → Scene {
    : ~ String t ( string_replace ( dae_text `Y_UP` ) `<input semantic="NORMAL" source="#n" offset="1"/>` inputs )
    : ~ String sources ( string_new )
    : ~ i k 0
    ~ < k 3 {
        ( string_push_str sources `<source id="u` ) ( string_push_int sources k ) ( string_push_str sources `"><float_array>` ) ( string_push_float sources * 0.25 # f + k 1 )
        ( string_push_str sources ` 0</float_array><technique_common><accessor count="1" stride="2"/></technique_common></source>` )
        = k + k 1
    }
    ( string_push_str sources `<vertices id="v">` )
    = t ( string_replace t `<vertices id="v">` ( string_data sources ) )
    = t ( string_replace t `<color>1 0.5 0 1</color></diffuse>` `<texture texture="pic" texcoord="A"/></diffuse><emission><texture texture="pic" texcoord="B"/></emission>` )
    = t ( string_replace t `</asset>` `</asset><library_images><image id="pic"><init_from>tex.png</init_from></image></library_images>` )
    : ~ String by ( string_from `<instance_material symbol="s" target="#m">` )
    ( string_push_str by bound ) ( string_push_str by `</instance_material>` )
    = t ( string_replace t `<instance_material symbol="s" target="#m"/>` ( string_data by ) )
    : ( Vec SideFile ) all ( vec_new [SideFile] )
    ( beside all `tex.png` ( painted 1 1 3 ( ints `9` ) ) )
    ^ ( got ( read_with ( string_data t ) `dae` all ) )
}

// The u that a texture of part 0 reads.
@ u_read Scene sc TexRef r → f {
    : Part p ( part0 sc 0 0 )
    ^ ?? ( vec_get [f32] ? == . r set 1 . p uv1 . p uv 0 ) { T x → # f x F → -1.0 }
}

@ reads Scene sc f a f b2 → b {
    : Material m ( material0 sc 0 )
    ^ & ( near ( u_read sc . m base_tex ) a 1.0e-9 ) ( near ( u_read sc . m emit_tex ) b2 1.0e-9 )
}

@ check_sets_more → v {
    : s three `<input semantic="TEXCOORD" source="#u2" offset="1" set="2"/><input semantic="TEXCOORD" source="#u0" offset="1" set="0"/><input semantic="TEXCOORD" source="#u1" offset="1" set="1"/>`
    : ~ i good 0
    : ~ i a 0
    ~ < a 3 {
        : ~ i b2 0
        ~ < b2 3 {
            : ~ String by ( string_from `<bind_vertex_input semantic="C" input_semantic="TEXCOORD" input_set="0"/><bind_vertex_input semantic="B" input_semantic="TEXCOORD" input_set="` )
            ( string_push_int by b2 )
            ( string_push_str by `"/><bind_vertex_input semantic="A" input_semantic="TEXCOORD" input_set="` )
            ( string_push_int by a ) ( string_push_str by `"/>` )
            ? ( reads ( dae_sets three ( string_data by ) ) * 0.25 # f + a 1 * 0.25 # f + b2 1 ) { = good + good 1 } {}
            = b2 + b2 1
        }
        = a + a 1
    }
    ( ok `any two of three sets, in any order` == good 9 )
    : Part two ( part0 ( dae_sets `<input semantic="TEXCOORD" source="#u0" offset="1"/><input semantic="TEXCOORD" source="#u1" offset="1"/>` `` ) 0 0 )
    ( ok `two sets without numbers are two` & & > ( vec_len [f32] . two uv ) 0 > ( vec_len [f32] . two uv1 ) 0 & ( near # f ( vec_at [f32] . two uv 0 ) 0.25 1.0e-9 ) ( near # f ( vec_at [f32] . two uv1 0 ) 0.5 1.0e-9 ) )
    // materials of one effect have their own names
    : Scene many ( dae_but `<material id="m" name="orange &amp; more"><instance_effect url="#e"/></material>` `<material id="m2" name="second"><instance_effect url="#e"/></material><material id="m" name="first"><instance_effect url="#e"/></material>` )
    ( ok `a material keeps its name` != 0 ( nurl_str_eq ( string_data . ( material0 many 0 ) name ) `first` ) )
}

@ check_libraries → v {
    // one picture asked for by a hundred libraries, one library a hundred times
    : ( Vec SideFile ) all ( vec_new [SideFile] )
    ( beside all `p.png` ( painted 2 2 3 ( ints `1 2 3` ) ) )
    : ~ String t ( string_new )
    : ~ i k 0
    ~ < k 100 {
        : ~ String n ( string_from `l` )
        ( string_push_int n % k 50 ) ( string_push_str n `.mtl` )
        ( string_push_str t `mtllib ` ) ( string_append t n ) ( string_push_char t 10 )
        : ~ String lib ( string_from `newmtl m` )
        ( string_push_int lib k ) ( string_push_str lib `\nmap_Kd p.png\n` )
        ? < k 50 { ( beside all ( string_data n ) ( slice_to_vec [u] ( string_bytes lib ) ) ) } {}
        = k + k 1
    }
    ( string_push_str t `v 0 0 0\n` )
    : Scene sc ( got ( read_with ( string_data t ) `obj` all ) )
    ( ok `all libraries of a file share their pictures` & == 50 ( vec_len [Material] . sc materials ) == 1 ( vec_len [Texture] . sc textures ) )
}

@ check_coverage → v {
    : s use `mtllib m.mtl\nv 0 0 0\nv 1 0 0\nv 0 1 0\nusemtl m\nf 1 2 3\n`
    : ( Vec SideFile ) all ( vec_new [SideFile] )
    ( beside all `full.png` ( painted 2 1 4 ( ints `10 200 30 255 250 20 30 255` ) ) )
    ( beside all `grey.png` ( painted 2 1 4 ( ints `0 0 0 255 200 200 200 255` ) ) )
    ( beside all `m.mtl` ( bytes_of `newmtl m\nmap_Kd full.png\nmap_d full.png\nnewmtl g\nmap_Kd grey.png\nmap_d grey.png\nnewmtl h\nmap_Kd full.png\nmap_d grey.png\n` ) )
    : Scene sc ( got ( read_with use `obj` all ) )
    : ~ i solid 0
    : ~ i k 0
    ~ < k 2 {
        : Material m ( material0 sc k )
        ? & ?? . m mode { Opaque → T _ → F } == 255 ( pixel sc . . m base_tex tex 0 3 ) { = solid + solid 1 } {}
        = k + k 1
    }
    ( ok `a picture that says all is there is not read for its red` == solid 2 )
    ( ok `…a grey one apart is a picture of coverage` & == 0 ( pixel sc . . ( material0 sc 2 ) base_tex tex 0 3 ) == 200 ( pixel sc . . ( material0 sc 2 ) base_tex tex 1 3 ) )
}

// The scene through files whose model is called `name`.
@ through_as Scene sc s ext s name → Scene {
    ?? ( model_write sc ext name ) {
        T w → { ^ ( got ( model_read ( slice_from_vec [u] . w own ) ext ( strict_files w ) ) ) }
        F e → { ( ok ( string_data e ) F ) ^ ( empty_scene ) }
    }
}

// …as a folder gives them: no name that leads out of it.
@ strict_files ModelFiles w → Around {
    : Around loose ( around_files w )
    ^ @ Around { \ s name → ?( Vec u ) { ^ ? ( _name_stays_inside name ) ( around_open loose name ) @ ?( Vec u ) { F } } }
}

@ check_names → v {
    : ( Vec String ) names ( vec_new [String] )
    : ( Vec String ) stems ( vec_new [String] )
    ( vec_push [String] names ( string_from `a:b` ) ) ( vec_push [String] names ( string_from `-s 2` ) ) ( vec_push [String] names ( string_from ` x ` ) ) ( vec_push [String] names ( string_from `50%3A @"` ) ) ( vec_push [String] names ( string_from `..` ) ) ( vec_push [String] names ( string_from `a%3Ab` ) )
    : ~ i good 0
    ~ n names {
        ( vec_push [String] stems ( _beside_stem ( string_data n ) ) )
        : ~ i k 0
        ~ < k 3 {
            : s ext ? == k 0 `gltf` ? == k 1 `obj` `usda`
            : Scene back ( through_as ( rich ) ext ( string_data n ) )
            : ~ i pictures 0
            : ~ i gone 0
            ~ t . back textures { ? > . . t img width 0 { = pictures + pictures 1 } { = gone + gone 1 } }
            ? & >= pictures 2 == gone 0 { = good + good 1 } { ( nurl_print `     ` ) ( nurl_print ext ) ( nurl_print ` ` ) ( nurl_println ( string_data n ) ) }
            = k + k 1
        }
    }
    ( ok `what a model of any name writes is read` == good 18 )
    ( ok `no two names become one` ! ( string_eq ( vec_at [String] stems 0 ) ( vec_at [String] stems 5 ) ) )
    // models `a` and `a_b`, whose pictures are `b_c` and `c`
    ( ok `pictures of two models never have one name` ! ( share_a_name ( one_picture_as `b_c` `a` ) ( one_picture_as `c` `a_b` ) ) )
    ( ok `…nor those of an OBJ and a USD text of one name` ( side_named ( one_picture_as `0` `a` ) `a_textures/t0.png` ) )
}

@ one_picture_as s texture s model → ModelFiles {
    : ~ Scene sc ( scene_new `` )
    : i t ( scene_texture sc ( texture_new texture ( checker 2 3 ) T ) )
    : ~ Material m ( material_new `m` ( v3_all 1.0 ) 0.0 1.0 )
    = . m base_tex ( tex_ref t )
    : i _m ( scene_material sc m )
    ^ ?? ( model_write sc `obj` model ) { T w → ( mem_dup w ) F _ → @ ModelFiles { ( vec_new [u] ) ( vec_new [SideFile] ) } }
}

@ share_a_name ModelFiles a ModelFiles b2 → b { ~ f . a beside { ? ( side_named b2 ( string_data . f name ) ) { ^ T } {} } ^ F }

@ says Scene sc s ext s what → b {
    ? ( string_contains ( model_lost sc ext ) what ) { ^ T } {}
    ( nurl_print `     ` ) ( nurl_print ext ) ( nurl_print `: ` ) ( nurl_println what )
    ^ F
}

@ check_lost_more → v {
    : ~ Scene sc ( scene_new `` )
    : ~ Texture mirror ( texture_new `m` ( checker 2 3 ) T )
    = . mirror wrap_u @ Wrap { Mirror }
    = . mirror nearest T
    : i t ( scene_texture sc mirror )
    : i shade ( scene_texture sc ( texture_new `s` ( checker 2 3 ) F ) )
    : ~ Material m ( material_new `all` ( v3_all 1.0 ) 0.0 1.0 )
    = . m base_tex @ TexRef { t 0 1.0 1.0 0.0 0.0 0.5 }
    = . m occ_tex ( tex_ref shade )
    = . m mode @ AlphaMode { Mask }
    = . m transmit 0.5
    = . m absorb ( v3 1.0 0.0 0.0 )
    = . m two_sided T
    = . m unlit T
    = . m sheen ( v3_all 0.5 )
    = . m emit ( v3_all 1.0 )
    : i mk ( scene_material sc m )
    : i mesh ( scene_mesh sc ( mesh_of_part `t` ( one_triangle ) mk ) )
    : i _n ( scene_put sc `t` ( mesh_at mesh ) ( v3_zero ) )
    ( ok `what an OBJ leaves out of a material` & & & ( says sc `obj` `turned` ) ( says sc `obj` `mirror` ) & ( says sc `obj` `cut-out` ) ( says sc `obj` `part of the light` ) & & ( says sc `obj` `inside` ) ( says sc `obj` `shade` ) & ( says sc `obj` `both sides` ) & ( says sc `obj` `without light` ) ( says sc `obj` `pixel by pixel` ) )
    ( ok `…a 3MF` & & & ( says sc `3mf` `let light through` ) ( says sc `3mf` `both sides` ) & ( says sc `3mf` `cut-out` ) ( says sc `3mf` `that shine` ) & ( says sc `3mf` `inside` ) ( says sc `3mf` `sheen` ) )
    ( ok `…a USD` & & ( says sc `usda` `less there` ) ( says sc `usda` `inside` ) & & ( says sc `usda` `sheen` ) ! ( string_contains ( model_lost sc `usda` ) `both sides` ) ! ( string_contains ( model_lost sc `usda` ) `cut-out` ) )
    ( ok `…and a GLB nothing` == 0 ( string_len ( model_lost sc `glb` ) ) )
    : i dots ( scene_mesh sc ( mesh_of_part `dots` ( part_pick_points ) -1 ) )
    : ~ SceneNode n2 ( scene_node_new `dots` -1 ( mesh_at dots ) )
    = . n2 hidden T
    : i _d ( scene_node sc n2 )
    : ~ Scene dim ( scene_new `` )
    : ~ Texture spots ( texture_new `s` ( checker 2 3 ) F )
    = . spots nearest T
    : ~ Material shaded ( material_new `m` ( v3_all 1.0 ) 0.0 1.0 )
    = . shaded occ_tex ( tex_ref ( scene_texture dim spots ) )
    : i dm ( scene_material dim shaded )
    : i _s ( scene_put dim `t` ( mesh_at ( scene_mesh dim ( mesh_of_part `t` ( one_triangle ) dm ) ) ) ( v3_zero ) )
    ( ok `a picture of shade is shown pixel by pixel, too` & ( says dim `usda` `pixel by pixel` ) ! ( string_contains ( model_lost dim `obj` ) `pixel by pixel` ) )
    ( ok `points beside a mesh, and what is hidden` & ( says sc `ply` `clouds of points` ) ( says sc `obj` `hidden` ) )
    // one that is plain loses nothing
    : Scene plain ( got ( read_text `v 0 0 0\nv 1 0 0\nv 0 1 0\nusemtl m\nf 1 2 3\n` `obj` ) )
    ( ok `a plain mesh loses nothing` & == 0 ( string_len ( model_lost plain `obj` ) ) & == 0 ( string_len ( model_lost plain `3mf` ) ) == 0 ( string_len ( model_lost plain `usda` ) ) )
}

@ part_pick_points → Part { : ~ Part p ( one_triangle ) ( vec_clear [u32] . p idx ) ^ p }

@ same_box Box3 a Box3 b2 f eps → b { ^ & ( near3 . a lo . b2 lo eps ) ( near3 . a hi . b2 hi eps ) }

@ check_visits → v {
    // an accessor of four thousand members that eight thousand primitives name
    : ~ String t ( string_from `"accessors":[{` )
    : ~ i k 0
    ~ < k 4000 { ( string_push_str t `"k` ) ( string_push_int t k ) ( string_push_str t `":0,` ) = k + k 1 }
    ( string_push_str t `"componentType":5126,"count":1,"type":"VEC3"}],"meshes":[{"primitives":[` )
    = k 0
    ~ < k 8000 { ? > k 0 { ( string_push_char t 44 ) } {} ( string_push_str t `{"mode":0,"attributes":{"POSITION":0}}` ) = k + k 1 }
    ( string_push_str t `]}]` )
    ( refused `a value of many members is not looked through without end` ( read_text ( string_data ( gltf_of ( string_data t ) ) ) `gltf` ) `unfolds` )
}

@ check_bounds → v {
    : Scene a ( rich )
    ( ok `the box of all is that of its parts` ( same_box ( _flat_box a ( pose_at a -1 0.0 ) ) ( world_box a ) 1.0e-9 ) )
    // many turned nodes, stretched and mirrored ones among them
    : ~ Scene sc ( scene_new `` )
    : i m ( scene_mesh sc ( mesh_of_part `ball` ( shape_ico 1.0 2 ) -1 ) )
    : ~ i k 0
    ~ < k 60 {
        : f x # f k
        : i _n ( scene_put_as sc `n` ( mesh_at m ) ( aff_trs ( v3 * 0.1 x ( float_sin x ) ( float_cos * 2.0 x ) ) ( quat_axis ( v3 1.0 ( float_sin x ) 0.3 ) ? == 0 % k 3 0.0 x ) ( v3 ? == 0 % k 5 -1.0 1.0 1.0 + 1.0 ( float_sin * 3.0 x ) ) ) )
        = k + k 1
    }
    ( ok `…however its nodes are turned` ( same_box ( _flat_box sc ( pose_at sc -1 0.0 ) ) ( world_box sc ) 1.0e-9 ) )
}

@ box_at Scene sc i anim f t → Box3 {
    : Pose pose ( pose_at sc anim t )
    : ( Vec FlatPart ) all ( _flat_parts sc pose )
    : ~ Box3 b2 ( box3_none )
    ~ f all { = b2 ( box3_join b2 ( part_box ( _flat_part sc pose f ) ) ) }
    ^ b2
}

// A motion from `a` at 0 to `b2` at 1.
@ moves_to i node Moves what ( Vec f ) a ( Vec f ) b2 → Anim {
    : ( Vec f ) times ( vec_new [f] )
    ( vec_push [f] times 0.0 ) ( vec_push [f] times 1.0 )
    : ( Vec f ) values ( vec_clone [f] a )
    ( vec_extend [f] values b2 )
    : ( Vec Motion ) all ( vec_new [Motion] )
    ( vec_push [Motion] all @ Motion { node what @ Between { Linear } times values } )
    ^ @ Anim { ( string_from `a` ) all }
}

@ floats s text → ( Vec f ) { : ( Vec f ) o ( vec_new [f] ) : ( Vec i ) v ( ints text ) ~ x v { ( vec_push [f] o # f x ) } ^ o }

// A mesh that is half on a joint and half on none; the joint is one up.
@ half_worn → Scene {
    : ~ Scene sc ( scene_new `half` )
    : ~ Part held ( one_triangle )
    : ~ i k 0
    ~ < k 12 { ( vec_push [i32] . held joints # i32 0 ) ( vec_push [f32] . held weights # f32 ? == 0 % k 4 1.0 0.0 ) = k + k 1 }
    : ~ Part loose ( one_triangle )
    : Morph far @ Morph { ( string_from `far` ) ( vec_zeroed [f32] 9 ) ( vec_new [f32] ) }
    ( vec_put [f32] . far pos 0 # f32 -5.0 )
    ( vec_push [Morph] . loose morphs far )
    : ~ Mesh m ( mesh_of_part `both` held -1 )
    ( vec_push [Part] . m parts loose )
    ( vec_push [f] . m weights 0.0 )
    : i mesh ( scene_mesh sc m )
    : i bone ( scene_put_as sc `bone` ( nothing ) ( aff_trs ( v3 0.0 9.0 0.0 ) ( quat_one ) ( v3_all 1.0 ) ) )
    : ( Vec i ) joints ( vec_new [i] )
    ( vec_push [i] joints bone )
    : i skin ( scene_skin sc @ Skin { ( string_from `s` ) joints ( vec_new [f32] ) bone } )
    : ~ SceneNode n ( scene_node_new `worn` -1 ( mesh_at mesh ) )
    = . n skin skin
    : i node ( scene_node sc n )
    : i _a ( scene_anim sc ( moves_to node @ Moves { Shape } ( floats `0` ) ( floats `1` ) ) )
    ^ sc
}

@ check_edges → v {
    // a skin that holds half of a mesh
    : Scene half ( half_worn )
    : Scene back ( through half `glb` )
    : Box3 a ( box_at half 0 1.0 )
    ( ok `half of a mesh follows its joint, the other half stays` & ( near3 . a lo ( v3 -5.0 0.0 0.0 ) 1.0e-6 ) ( near3 . a hi ( v3 1.0 10.0 0.0 ) 1.0e-6 ) )
    ( ok `…in a GLB, too, and it still bends` ( same_box a ( box_at back 0 1.0 ) 1.0e-6 ) )
    ( ok `…also at rest` ( same_box ( world_box half ) ( world_box back ) 1.0e-6 ) )
    // a node placed by a matrix, and turned
    : ~ Scene put ( scene_new `put` )
    : i pm ( scene_mesh put ( mesh_of_part `t` ( one_triangle ) -1 ) )
    : i pn ( scene_put_as put `it` ( mesh_at pm ) ( aff_trs ( v3 5.0 6.0 7.0 ) ( quat_one ) ( v3 2.0 3.0 4.0 ) ) )
    : i _p ( scene_anim put ( moves_to pn @ Moves { Turn } ( floats `0 0 0 1` ) ( floats `0 0 1 0` ) ) )
    ( ok `what a motion leaves alone stays as the node's matrix has it` & ( same_box ( box_at put 0 1.0 ) ( box_at ( through put `glb` ) 0 1.0 ) 1.0e-5 ) ( same_box ( box_at put 0 1.0 ) ( box_at ( through put `usdz` ) 0 1.0 ) 1.0e-5 ) )
    // a vertex named a million times, with 128 targets
    : ~ String t ( string_from `"accessors":[{"componentType":5126,"count":1,"type":"VEC3"},{"componentType":5125,"count":1000000,"type":"SCALAR"}],"meshes":[{"primitives":[{"mode":0,"attributes":{"POSITION":0},"indices":1,"targets":[{"POSITION":0}` )
    : ~ i k 1
    ~ < k 128 { ( string_push_str t `,{"POSITION":0}` ) = k + k 1 }
    ( string_push_str t `]}]}]` )
    ( refused `one point a million times over, with all that it has` ( read_text ( string_data ( gltf_of ( string_data t ) ) ) `gltf` ) `unfolds` )
    // a million points of ten attributes in a stream of 4 kB
    : ( Vec u ) bin ( vec_new [u] )
    : ( Vec i ) head ( ints `68 82 65 67 79 2 2 1 0 0 0 1 192 132 61 1 0 0 0 1 10` )
    ~ c head { ( vec_push [u] bin # u c ) }
    = k 0
    ~ < k 10 { ( vec_push [u] bin # u 4 ) ( vec_push [u] bin # u 5 ) ( vec_push [u] bin # u 16 ) ( vec_push [u] bin # u 0 ) ( vec_push [u] bin # u k ) = k + k 1 }
    = k 0
    ~ < k 10 { ( vec_push [u] bin # u 1 ) = k + k 1 }
    ~ < ( vec_len [u] bin ) 4096 { ( vec_push [u] bin # u 0 ) }
    ( refused `Draco: attributes that unfold to far more than the file` ( read_text ( string_data ( with_buffer bin `"bufferViews":[{"buffer":0,"byteLength":4096}],"accessors":[{"componentType":5126,"count":1000000,"type":"VEC3"}],"meshes":[{"primitives":[{"attributes":{"POSITION":0},"extensions":{"KHR_draco_mesh_compression":{"bufferView":0,"attributes":{"POSITION":0}}}}]}]` ) ) `gltf` ) `unfolds` )
    // a hundred thousand triangles that touch nothing, and 255 times where they
    // are cut open
    : ( Vec u ) cut ( vec_new [u] )
    : ( Vec i ) front ( ints `68 82 65 67 79 2 2 1 1 0 0 0 224 167 18 160 141 6 255 160 141 6 0 0 252 164 2` )
    ~ c front { ( vec_push [u] cut # u c ) }
    = k 0
    ~ < k 37500 { ( vec_push [u] cut # u 255 ) = k + k 1 }
    = k 0
    // (a hundred thousand times no, as rANS writes it: no triangle lies inside)
    : ( Vec u ) no ( vec_new [u] )
    : ~ i state 4096
    ~ < k 100000 {
        ? >= state 1044480 { ( vec_push [u] no # u & state 255 ) = state >> state 8 } {}
        = state + + * 256 / state 255 % state 255 1
        = k + k 1
    }
    = state | - state 4096 << 2 22
    ( vec_push [u] cut # u 255 ) ( vec_push [u] cut # u | 128 & + 3 ( vec_len [u] no ) 127 ) ( vec_push [u] cut # u >> + 3 ( vec_len [u] no ) 7 )
    ( vec_extend [u] cut no )
    ( vec_push [u] cut # u & state 255 ) ( vec_push [u] cut # u & >> state 8 255 ) ( vec_push [u] cut # u >> state 16 )
    = k 0
    ~ < k 255 { ( vec_push [u] cut # u 255 ) ( vec_push [u] cut # u 0 ) = k + k 1 }
    ~ < ( vec_len [u] cut ) 40000 { ( vec_push [u] cut # u 0 ) }
    ( refused `Draco: seams that unfold to far more than the file` ( read_text ( string_data ( with_buffer cut `"bufferViews":[{"buffer":0,"byteLength":40000}],"accessors":[{"componentType":5126,"count":300000,"type":"VEC3"}],"meshes":[{"primitives":[{"attributes":{"POSITION":0},"extensions":{"KHR_draco_mesh_compression":{"bufferView":0,"attributes":{"POSITION":0}}}}]}]` ) ) `gltf` ) `unfolds` )
    // a hundred million triangles in 400 kB that is nothing but noughts
    : s big `"bufferViews":[{"buffer":0,"byteLength":400000}],"accessors":[{"componentType":5126,"count":3,"type":"VEC3"}],"meshes":[{"primitives":[{"attributes":{"POSITION":0},"extensions":{"KHR_draco_mesh_compression":{"bufferView":0,"attributes":{"POSITION":0}}}}]}]`
    : ~ i coder 0
    ~ < coder 2 {
        : ( Vec u ) huge ( vec_new [u] )
        : ( Vec i ) begins ? == coder 1 ( ints `68 82 65 67 79 2 2 1 1 0 0 2 128 198 134 143 1 128 194 215 47 0 128 194 215 47 0 0` ) ( ints `68 82 65 67 79 2 2 1 0 0 0 128 194 215 47 3 0` )
        ~ c begins { ( vec_push [u] huge # u c ) }
        ~ < ( vec_len [u] huge ) 400000 { ( vec_push [u] huge # u 0 ) }
        ( refused ? == coder 1 `Draco: triangles that unfold to far more than the file` `…one after the other, too` ( read_text ( string_data ( with_buffer huge big ) ) `gltf` ) `unfolds` )
        = coder + coder 1
    }
    ( refused `a face that names vertex 0` ( read_text `v 0 0 0\nv 1 0 0\nv 0 1 0\nf 0 1 2\n` `obj` ) `counted from 1` )
    ( refused `a point that names vertex 0` ( read_text `v 0 0 0\nv 1 0 0\nv 0 1 0\np 1 0 2\n` `obj` ) `counted from 1` )
    // heights 0 128 255: at a held edge the slope is up, where the picture goes on it is down
    : ~ i held 0
    ~ < held 2 {
        : ( Vec SideFile ) steps ( vec_new [SideFile] )
        ( beside steps `m.mtl` ( slice_to_vec [u] ( slice_of_str ? == held 1 `newmtl m\nmap_Bump -clamp on h.png\n` `newmtl m\nmap_Bump h.png\n` ) ) )
        ( beside steps `h.png` ( painted 3 1 1 ( ints `0 128 255` ) ) )
        : Scene hills ( got ( read_with `mtllib m.mtl\nv 0 0 0\nv 1 0 0\nv 0 1 0\nusemtl m\nf 1 2 3\n` `obj` steps ) )
        : i left ( pixel hills . . ( material0 hills 0 ) nrm_tex tex 0 0 )
        ( ok ? == held 1 `heights that are held at the edge rise from it` `…and that go on fall towards it` ? == held 1 & >= left 0 < left 100 > left 150 )
        = held + held 1
    }
    // one picture that repeats and one that is held at its edges
    : s use `mtllib m.mtl\nv 0 0 0\nv 1 0 0\nv 0 1 0\nusemtl m\nf 1 2 3\n`
    ( ok `pictures that go on differently are not one` ( tells ( obj_with use `newmtl m\nmap_Kd c.png\nmap_d -clamp on b.png\n` ) `joined` ) )
    : ( Vec SideFile ) all ( vec_new [SideFile] )
    ( beside all `d.png` ( painted 2 1 3 ( ints `255 255 255 255 255 255` ) ) )
    ( beside all `s.png` ( painted 2 1 4 ( ints `255 255 255 255 0 0 0 0` ) ) )
    : Scene gloss ( got ( read_with ( string_data ( gltf_of `"images":[{"uri":"d.png"},{"uri":"s.png"}],"samplers":[{"wrapS":33071}],"textures":[{"source":0},{"source":1,"sampler":0}],"materials":[{"extensions":{"KHR_materials_pbrSpecularGlossiness":{"diffuseTexture":{"index":0},"specularGlossinessTexture":{"index":1}}}}]` ) ) `gltf` all ) )
    ( ok `…nor for a gloss` & ( tells gloss `does not lie` ) < . . ( material0 gloss 0 ) mr_tex tex 0 )
    : TexRef r . ( material0 ( obj_with use `newmtl m\nmap_Kd -s 2 c.png\n` ) 0 ) base_tex
    ( ok `a scale of one number is for u alone` & & == 2.0 . r su == 1.0 . r sv == 0.0 . r ov )
    // text that begins with the mark of UTF-8, and a face before its corners
    : ~ String o ( string_new )
    ( string_push_char o 239 ) ( string_push_char o 187 ) ( string_push_char o 191 )
    ( string_push_str o `v 0 0 0\nf 1 2 3\nv 1 0 0\nv 0 1 0\n` )
    ( ok `the first line is counted behind the mark of UTF-8` == 1 ( part_triangles ( part0 ( got ( read_text ( string_data o ) `obj` ) ) 0 0 ) ) )
    ( refused `a corner by a number and a half` ( read_text `ply\nformat ascii 1.0\nelement vertex 3\nproperty float x\nproperty float y\nproperty float z\nelement face 1\nproperty list uchar int vertex_indices\nend_header\n0 0 0\n1 0 0\n0 1 0\n3 0 1.5 2\n` `ply` ) `whole` )
}

@ check_told → v {
    // a normal map that is turned by tangents the coordinates do not give
    : ~ Scene sc ( scene_new `told` )
    : i tex ( scene_texture sc ( texture_new `bumps` ( checker 4 3 ) F ) )
    : ~ Material m ( material_new `m` ( v3_all 0.5 ) 0.0 0.5 )
    = . m nrm_tex ( tex_ref tex )
    = . m nrm_scale 0.25
    : i mat ( scene_material sc m )
    : ~ Part p ( shape_box ( v3_all 1.0 ) )
    = . p material mat
    ( part_make_tangents p )
    : i _n ( scene_put sc `it` ( mesh_at ( scene_mesh sc ( mesh_of_part `it` ( mem_dup p ) mat ) ) ) ( v3_zero ) )
    ( ok `tangents that follow from the coordinates are not lost` & ! ( string_contains ( model_lost sc `obj` ) `tangents` ) ! ( string_contains ( model_lost sc `usda` ) `tangents` ) )
    ( vec_put [f32] . p tan 3 # f32 - 0.0 # f ( vec_at [f32] . p tan 3 ) )
    : i _o ( scene_put sc `other` ( mesh_at ( scene_mesh sc ( mesh_of_part `other` p mat ) ) ) ( v3_zero ) )
    ( ok `…and others are, which is said` & & ( string_contains ( model_lost sc `obj` ) `1 parts with tangents` ) ( string_contains ( model_lost sc `usda` ) `1 parts with tangents` ) ! ( string_contains ( model_lost sc `glb` ) `tangents` ) )
    ( ok `USD: how strong a normal map is` ( near . ( material0 ( through sc `usdz` ) 0 ) nrm_scale 0.25 1.0e-6 ) )
    : ~ Scene smooth ( mem_dup sc )
    : ~ Material none0 ( material0 sc 0 )
    = . none0 nrm_scale 0.0
    ( vec_put [Material] . smooth materials 0 none0 )
    ( ok `…and one of no strength stays so` == 0.0 . ( material0 ( through smooth `usdz` ) 0 ) nrm_scale )
    : Scene dots ( got ( read_text `ply\nformat ascii 1.0\nelement vertex 1\nproperty float x\nproperty float y\nproperty float z\nproperty float nx\nproperty float ny\nproperty float nz\nend_header\n0 0 0 0 0 1\n` `ply` ) )
    ( ok `a cloud's normals have no place in an OBJ, and that is said` & ( string_contains ( model_lost dots `obj` ) `clouds of points with normals` ) ! ( string_contains ( model_lost ( rich ) `obj` ) `clouds of points with normals` ) )
}

@ check_dae_edges → v {
    : Scene named ( dae_but `<Name_array count="1">bone</Name_array>` `<Name_array count="2">unused bone</Name_array><technique_common><accessor count="1" stride="2"><param type="name"/><param name="JOINT" type="name"/></accessor></technique_common>` )
    ( ok `a joint's name is in the column that is shown` == 1 ( vec_len [Skin] . named skins ) )
    : Scene wide ( dae_but `<float_array id="pa" count="12">0 0 0 200 0 0 200 100 0 0 100 0</float_array><technique_common><accessor source="#pa" count="4" stride="3"/>` `<float_array id="pa" count="16">99 0 0 0 99 200 0 0 99 200 100 0 99 0 100 0</float_array><technique_common><accessor source="#pa" count="4" stride="4"><param type="float"/><param name="X" type="float"/><param name="Y" type="float"/><param name="Z" type="float"/></accessor>` )
    ( ok `…and so are a place's numbers` ( same_box ( world_box wide ) ( world_box ( got ( read_text ( string_data ( dae_text `Y_UP` ) ) `dae` ) ) ) 1.0e-9 ) )
    // twenty thousand joints by their ids
    : ~ String many ( string_from `<IDREF_array count="20000">` )
    : ~ i k 0
    ~ < k 20000 { ( string_push_str many `b ` ) = k + k 1 }
    ( string_push_str many `</IDREF_array>` )
    : ~ String t ( string_replace ( dae_text `Y_UP` ) `<Name_array count="1">bone</Name_array>` ( string_data many ) )
    = t ( string_replace t `<node id="b" sid="bone"` `<node id="b"` )
    : Scene ids ( got ( read_text ( string_data t ) `dae` ) )
    ( ok `however many joints there are, an id finds its node` & == 1 ( vec_len [Skin] . ids skins ) != ( scene_find ids `bone` ) -1 )
    // one long list of keys, named by many channels
    : ~ String keys ( string_from `<float_array count="100000">` )
    = k 0
    ~ < k 100000 { ( string_push_str keys `0 ` ) = k + k 1 }
    ( string_push_str keys `</float_array>` )
    : ~ String channels ( string_new )
    = k 0
    ~ < k 400 { ( string_push_str channels `<channel source="#a" target="spin/rz.ANGLE"/>` ) = k + k 1 }
    = t ( string_replace ( dae_text `Y_UP` ) `<float_array count="2">0 2</float_array>` ( string_data keys ) )
    = t ( string_replace t `<channel source="#a" target="spin/rz.ANGLE"/>` ( string_data channels ) )
    ( refused `one sampler for very many channels` ( read_text ( string_data t ) `dae` ) `unfolds` )
    // …or one with very much in it that says nothing
    : ~ String empty ( string_from `<source id="t">` )
    = k 0
    ~ < k 100000 { ( string_push_str empty `<e/>` ) = k + k 1 }
    = t ( string_replace ( dae_text `Y_UP` ) `<source id="t">` ( string_data empty ) )
    = t ( string_replace t `<channel source="#a" target="spin/rz.ANGLE"/>` ( string_data channels ) )
    // twelve hundred skins of ten thousand joints, each with materials of its own
    : s once `<instance_controller url="#k"><skeleton>#b</skeleton></instance_controller>`
    : ~ String worn ( string_new )
    : ~ String joints ( string_from `<source id="kj"><Name_array count="10000">bone` )
    = k 1
    ~ < k 10000 { ( string_push_str joints ` bone` ) = k + k 1 }
    ( string_push_str joints `</Name_array></source>` )
    = k 0
    ~ < k 1200 {
        ( string_push_str worn `<instance_controller url="#k"><skeleton>#b</skeleton><bind_material><technique_common><instance_material symbol="s` ) ( string_push_int worn k )
        ( string_push_str worn `" target="#m"/></technique_common></bind_material></instance_controller>` )
        = k + k 1
    }
    : ~ String skins ( string_replace ( dae_text `Y_UP` ) once ( string_data worn ) )
    = skins ( string_replace skins `<source id="kj"><Name_array count="1">bone</Name_array></source>` ( string_data joints ) )
    ( refused `one skin of very many joints for very many things` ( read_text ( string_data skins ) `dae` ) `unfolds` )
    ( refused `one source of very many elements for very many channels` ( read_text ( string_data t ) `dae` ) `unfolds` )
    // two thousand times a corner of two thousand places
    : ~ String corners ( string_new )
    : ~ String places ( string_new )
    = k 0
    ~ < k 2000 { ( string_push_str corners `<input semantic="VERTEX" source="#v" offset="0"/>` ) ( string_push_str places `<input semantic="POSITION" source="#p"/>` ) = k + k 1 }
    = t ( string_replace ( dae_text `Y_UP` ) `<input semantic="VERTEX" source="#v" offset="0"/>` ( string_data corners ) )
    = t ( string_replace t `<input semantic="POSITION" source="#p"/>` ( string_data places ) )
    ( refused `corners of very many places` ( read_text ( string_data t ) `dae` ) `unfolds` )
    // a thing with its bone, and the same once more, five further on
    = t ( string_replace ( dae_text `Y_UP` ) `</node><node id="b"` `</node><node id="rig" name="rig"><node id="b"` )
    = t ( string_replace t `</node></visual_scene>` `</node></node><node name="two"><translate>500 0 0</translate><instance_node url="#rig"/></node></visual_scene>` )
    : Scene rigs ( got ( read_text ( string_data t ) `dae` ) )
    : Box3 all ( world_box rigs )
    ( ok `each skin goes with the bones it stands beside` & & == 2 ( vec_len [Skin] . rigs skins ) ( near . . all lo x 0.0 1.0e-6 ) ( near . . all hi x 7.0 1.0e-6 ) )
    // a thing beside neither, that names the second's skeleton
    = t ( string_replace ( dae_text `Y_UP` ) `<node id="b"` `<node id="one" name="one"><node id="b"` )
    = t ( string_replace t `<translate>0 50 0</translate></node>` `<translate>0 50 0</translate></node></node><node id="two" name="two"><translate>500 0 0</translate><instance_node url="#b"/></node>` )
    ( ok `a skin goes with the skeleton it names` ( near . . ( world_box ( got ( read_text ( string_data ( string_replace t `<skeleton>#b<` `<skeleton>#two<` ) ) `dae` ) ) ) hi x 7.0 1.0e-6 ) )
    // (two skeletons are named, the nearer one last)
    ( ok `…and with the nearer of two` ( near . . ( world_box ( got ( read_text ( string_data ( string_replace ( string_replace t `<node id="w"` `<node id="group"><node id="w"` ) `<skeleton>#b</skeleton></instance_controller></node>` `<skeleton>#one</skeleton><skeleton>#two</skeleton></instance_controller></node></node>` ) ) `dae` ) ) ) hi x 2.0 1.0e-6 ) )
    ( ok `…and with the other where it names that` ( near . . ( world_box ( got ( read_text ( string_data ( string_replace t `<skeleton>#b<` `<skeleton>#one<` ) ) `dae` ) ) ) hi x 2.0 1.0e-6 ) )
    ( ok `a number of a letter may begin with zeros` & >= ( scene_find ( dae_but `<node id="w" name="worn">` `<node id="w" name="left&#0000000000110;">` ) `leftn` ) 0 >= ( scene_find ( dae_but `<node id="w" name="worn">` `<node id="w" name="left&#x000000000006E;">` ) `leftn` ) 0 )
    // a byte that marks nothing
    : ~ String name ( string_from `left` )
    ( string_push_char name 127 ) ( string_push_str name `right` )
    ( ok `a name with a DEL in it is whole` >= ( scene_find ( dae_but `<node id="w" name="worn">` `<node id="w" name="left&#127;right">` ) ( string_data name ) ) 0 )
}

// What a file picks out by number or by name.
@ check_picked → v {
    ( refused `a scene to show that is not there` ( read_text `{"asset":{"version":"2.0"},"nodes":[{"name":"a"}],"scene":1,"scenes":[{"nodes":[0]}]}` `gltf` ) `the scene it shows` )
    : Scene crowd ( got ( read_text `{"asset":{"version":"2.0"},"accessors":[{"componentType":5126,"count":3,"type":"VEC3"},{"componentType":5123,"count":2,"type":"SCALAR"}],"meshes":[{"primitives":[{"attributes":{"POSITION":0}}]}],"nodes":[{"mesh":0,"extensions":{"EXT_mesh_gpu_instancing":{"attributes":{"_ID":1}}}}],"scenes":[{"nodes":[0]}]}` `gltf` ) )
    ( ok `a crowd that says only who each one is` & == 1 ( vec_len [Scatter] . crowd scatters ) == 2 ( scatter_len ( vec_at [Scatter] . crowd scatters 0 ) ) )
    : ~ ( Vec u ) marked ( vec_new [u] )
    ( vec_push [u] marked # u 239 ) ( vec_push [u] marked # u 187 ) ( vec_push [u] marked # u 191 )
    ( vec_extend [u] marked ( slice_to_vec [u] ( slice_of_str `v 0 0 0\nv 1 0 0\nv 0 1 0\nf 1 2 3\n` ) ) )
    ( ok `an OBJ behind the mark of UTF-8 is known without its name` != 0 ( nurl_str_eq ( model_kind ( slice_from_vec [u] marked ) `` ) `OBJ` ) )
    // (the comparison that the ways through the formats are judged by sees a texture that is another one)
    : ~ Material m ( material_new `m` ( v3_all 1.0 ) 0.0 1.0 )
    = . . m base_tex tex 0
    : ~ Material o ( mem_dup m )
    ( ok `the same picture is the same` == 0 ( nurl_str_len ( material_differs m o 1.0e-6 ) ) )
    = . . o base_tex tex 1
    ( ok `another picture is not` != 0 ( nurl_str_len ( material_differs m o 1.0e-6 ) ) )
    = . . o base_tex tex 0
    = . . o base_tex set 1
    ( ok `nor other coordinates` != 0 ( nurl_str_len ( material_differs m o 1.0e-6 ) ) )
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
    ( check_room )
    ( check_draco )
    ( check_gloss )
    ( check_sets )
    ( check_shapes )
    ( check_mtl )
    ( check_obj_more )
    ( check_obj_turns )
    ( check_ply_more )
    ( check_splats_more )
    ( check_stl_more )
    ( check_3mf_more )
    ( check_xml )
    ( check_dae_more )
    ( check_lost )
    ( check_sets_more )
    ( check_libraries )
    ( check_coverage )
    ( check_names )
    ( check_lost_more )
    ( check_bounds )
    ( check_visits )
    ( check_edges )
    ( check_told )
    ( check_dae_edges )
    ( check_picked )
    ? == g_fail 0 { ( nurl_println `all good` ) ^ 0 } {}
    ( nurl_println `something failed` )
    ^ 1
}
