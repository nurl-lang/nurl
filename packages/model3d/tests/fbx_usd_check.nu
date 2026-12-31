// tests/fbx_usd_check.nu — the fixtures of tests/fixtures read back. The numbers
// for places, sizes and areas are those of independent readers: ufbx for FBX,
// OpenUSD's own library for USD.

$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/deflate.nu`
$ `deps/image/src/image.nu`
$ `deps/scene3d/src/scene3d.nu`
$ `src/files.nu`
$ `src/fbx.nu`
$ `src/usd.nu`
$ `src/usd_write.nu`

: ~ i g_fail 0

@ ok s what b good → v {
    ? good { ( nurl_print `ok   ` ) } { ( nurl_print `FAIL ` ) = g_fail + g_fail 1 }
    ( nurl_println what )
}

@ near f a f b f eps → b { ^ < ( float_abs - a b ) eps }

@ near3 V3 a V3 b f eps → b { ^ < ( v3_dist a b ) eps }

@ bytes_of s path → ( Vec u ) { ^ ?? ( read_file_bytes path ) { T b → b F _ → ( vec_new [u] ) } }

@ load s path s dir i steps → Scene {
    : ( Vec u ) b ( bytes_of path )
    : ( Slice u ) v ( slice_from_vec [u] b )
    ^ ?? ? != 0 ( nurl_str_ends path `.fbx` ) ( fbx_read v ( around_dir dir ) ) ( usd_read_steps v ( around_dir dir ) steps ) {
        T sc → {
            ( ok ( nurl_str_cat `the scene is whole: ` path ) == 0 ( string_len ( scene_problem sc ) ) )
            sc
        }
        F why → { ( ok ( nurl_str_cat3 path ` ` ( string_data why ) ) F ) ( scene_new `` ) }
    }
}

// All that is seen at a moment: how many triangles, the box around them, and
// their middle weighed by area. Nodes named Ball and Post are left out.
: Seen { i n Box3 box V3 mid f area }

@ __add inout Seen s Part p Aff w → v {
    : ~ i t 0
    ~ < t ( part_triangles p ) {
        : V3 a ( aff_point w ( at3 . p pos # i ( vec_at [u32] . p idx * 3 t ) ) )
        : V3 b ( aff_point w ( at3 . p pos # i ( vec_at [u32] . p idx + * 3 t 1 ) ) )
        : V3 c ( aff_point w ( at3 . p pos # i ( vec_at [u32] . p idx + * 3 t 2 ) ) )
        : f ar * 0.5 ( v3_len ( v3_cross ( v3_sub b a ) ( v3_sub c a ) ) )
        = . s box ( box3_grow ( box3_grow ( box3_grow . s box a ) b ) c )
        = . s mid ( v3_mad . s mid ( v3_add ( v3_add a b ) c ) / ar 3.0 )
        = . s area + . s area ar
        = . s n + . s n 1
        = t + t 1
    }
}

@ seen Scene sc i anim f t → Seen { ^ ( __seen sc anim t F ) }

@ seen_all Scene sc i anim f t → Seen { ^ ( __seen sc anim t T ) }

@ __seen Scene sc i anim f t b all → Seen {
    : ~ Seen s @ Seen { 0 ( box3_none ) ( v3_zero ) 0.0 }
    : Pose p ( pose_at sc anim t )
    : ~ i k 0
    ~ < k ( vec_len [SceneNode] . sc nodes ) {
        : SceneNode n ( vec_at [SceneNode] . sc nodes k )
        : s name ( string_data . n name )
        ? & & >= . n mesh 0 ! ( vec_at [b] . p hidden k ) | all & == 0 ( nurl_str_eq name `Ball` ) == 0 ( nurl_str_eq name `Post` ) {
            : ~ i j 0
            ~ < j ( vec_len [Part] . ( vec_at [Mesh] . sc meshes . n mesh ) parts ) {
                ( __add s ( pose_part sc p k j ) ? >= . n skin 0 ( aff_one ) ( vec_at [Aff] . p world k ) )
                = j + j 1
            }
        } {}
        = k + k 1
    }
    ~ c . sc scatters {
        : i many ( scatter_len c )
        : ~ i j 0
        ~ < j many {
            : Aff w ? < . c parent 0 ( scatter_at c j ) ( aff_mul ( vec_at [Aff] . p world . c parent ) ( scatter_at c j ) )
            ~ q . ( vec_at [Mesh] . sc meshes . c mesh ) parts { ( __add s q w ) }
            = j + j 1
        }
    }
    = . s mid ( v3_scale . s mid / 1.0 ( f_max 1.0e-30 . s area ) )
    ^ s
}

@ stands s what Scene sc i anim f t i n V3 lo V3 hi V3 mid f eps b all → v {
    : Seen x ( __seen sc anim t all )
    : b good & & & == . x n n ( near3 . . x box lo lo eps ) ( near3 . . x box hi hi eps ) ( near3 . x mid mid eps )
    ( ok what good )
    ? good {} {
        : ~ String o ( string_from `     ` )
        ( string_push_int o . x n )
        : ( Vec V3 ) all ( vec_new [V3] )
        ( vec_push [V3] all . . x box lo ) ( vec_push [V3] all . . x box hi ) ( vec_push [V3] all . x mid )
        ~ q all { ( string_push_str o ` (` ) ( string_push_float o . q x ) ( string_push_char o 32 ) ( string_push_float o . q y ) ( string_push_char o 32 ) ( string_push_float o . q z ) ( string_push_char o 41 ) }
        ( nurl_println ( string_data o ) )
    }
}

@ world Scene sc s name i anim f t → Aff {
    : Pose p ( pose_at sc anim t )
    ^ ?? ( vec_get [Aff] . p world ( scene_find sc name ) ) { T m → m F → ( aff_one ) }
}

// ── FBX ──

@ fbx_nodes s path → v {
    : Scene sc ( load path `tests/fixtures` 0 )
    ( stands `the whole chain of a transform, at rest` sc -1 0.0 12 ( v3 -1.027241 1.395178 2.475876 ) ( v3 1.754071 3.755178 4.199514 ) ( v3 0.363415 2.575178 3.337695 ) 1.0e-5 F )
    ( stands `…and its scale moving` sc 0 1.6 12 ( v3 -1.388007 0.772518 2.275847 ) ( v3 2.189945 4.507470 4.455708 ) ( v3 0.400969 2.639994 3.365777 ) 1.0e-4 F )
    : Aff m0 ( world sc `mover` 0 0.5 )
    : Aff m1 ( world sc `mover` 0 1.6 )
    : Aff m2 ( world sc `mover` 0 3.5 )
    ( ok `curves: weights, a straight way, a step` & & ( near3 . m0 t ( v3 0.80122261 0.07 0.0 ) 1.0e-3 ) ( near3 . m1 t ( v3 0.7 0.07 0.0 ) 1.0e-3 ) ( near3 . m2 t ( v3 0.5 0.07 0.0 ) 1.0e-3 ) )
    ( ok `slopes the reader works out` & & ( near3 . m0 x ( v3 0.555570399 0.0 -0.831469501 ) 2.0e-3 ) ( near3 . m1 x ( v3 0.638633225 0.0 -0.769511276 ) 2.0e-3 ) ( near3 . m2 x ( v3 0.995184658 0.0 -0.098017836 ) 2.0e-3 ) )
    // (the scale of the matrix is ufbx's: its unit is in there)
    ( ok `a scale handed down along the child's axes` ( near3 ( v3_unit . ( world sc `apart` 0 1.6 ) x ) ( v3_unit ( v3 -0.000602711269 0.0162018781 0.00781894401 ) ) 1.0e-5 ) )
    ( ok `…and one not handed down` ( near3 . ( world sc `alone` 0 1.6 ) t ( v3 1.31698239 2.02742388 3.55466136 ) 1.0e-5 ) )
    : Material p ( vec_at [Material] . sc materials 0 )
    ( ok `Phong: a picture inside the file, factors` & & & == . . p base_tex tex 0 ( near3 . p base ( v3_all 0.5 ) 1.0e-6 ) ( near3 . p emit ( v3 0.25 0.0 0.0 ) 1.0e-6 ) ( near . p spec 0.5 1.0e-6 ) )
    ( ok `…moved the way FBX moves pictures` & ( near . . p base_tex su 2.0 1.0e-9 ) ( near . . p base_tex ov -1.0 1.0e-9 ) )
    : Texture t ( vec_at [Texture] . sc textures 0 )
    ( ok `…4 x 2 pixels, red on top` & & == . . t img width 4 == . . t img height 2 == 255 ( image_get . t img 0 0 0 ) )
    : Material q ( vec_at [Material] . sc materials 1 )
    ( ok `Stingray by its names` & & == . q metallic 1.0 ( near . q rough 0.25 1.0e-6 ) ( near3 . q base ( v3 0.9 0.8 0.7 ) 1.0e-6 ) )
    : Camera c ( vec_at [Camera] . sc cameras 0 )
    ( ok `a camera: focal length, film, planes` & & ( near . c yfov 0.927295 1.0e-5 ) ( near . c aspect 2.0 1.0e-9 ) ( near . c near 0.1 1.0e-9 ) )
    ( ok `…looks along its node's +X` ( near3 ( v3_neg . ( vec_at [Aff] . ( pose_at sc -1 0.0 ) world - ( vec_len [SceneNode] . sc nodes ) 2 ) z ) ( v3 0.0 0.0 -1.0 ) 1.0e-6 ) )
    : Light l ( vec_at [Light] . sc lights 0 )
    ( ok `a spot light` & & ?? . l kind { Spot → T _ → F } ( near . l power 2.5 1.0e-6 ) ( near . l outer 0.523599 1.0e-5 ) )
}

@ fbx_skin s path → v {
    : Scene sc ( load path `tests/fixtures` 0 )
    ( stands `a skin and a blend shape in inches, +Z up` sc -1 0.0 20 ( v3 -0.0254 0.0 -0.0127 ) ( v3 0.0254 0.0508 0.0127 ) ( v3 -0.000197 0.027588 0.000796 ) 1.0e-3 F )
    ( stands `…bent` sc 0 1.6 20 ( v3 -0.03302 0.0 -0.0127 ) ( v3 0.03302 0.045327 0.028081 ) ( v3 -0.000514 0.021738 0.008927 ) 1.0e-3 F )
    : Part p ( vec_at [Part] . ( vec_at [Mesh] . sc meshes 0 ) parts 0 )
    ( ok `normals out of smoothing: the ends are flat, the sides are not` == ( part_vertices p ) 20 )
}

// ── USD ──

@ usd_scene s path → Scene {
    : Scene sc ( load path `tests/fixtures/usd` 0 )
    ( stands `what composes, at the start` sc -1 0.0 26 ( v3 -0.699957 -0.133802 -0.7 ) ( v3 1.0 1.8 0.5 ) ( v3 0.073496 0.343913 -0.253595 ) 1.0e-3 F )
    ( stands `…a little later` sc 0 0.25 26 ( v3 -0.699957 -0.133802 -0.7 ) ( v3 1.0 1.8 0.5 ) ( v3 0.075325 0.360847 -0.237571 ) 1.0e-3 F )
    ( stands `…near the end` sc 0 0.9 26 ( v3 -0.699957 -0.133802 -0.7 ) ( v3 1.0 1.8 0.5 ) ( v3 0.079291 0.396888 -0.233515 ) 1.0e-3 F )
    ^ sc
}

@ usd_main → v {
    : Scene sc ( usd_scene `tests/fixtures/usd/main.usda` )
    : i a . ( vec_at [SceneNode] . sc nodes + 1 ( scene_find sc `InstanceA` ) ) mesh
    : i b0 . ( vec_at [SceneNode] . sc nodes + 1 ( scene_find sc `InstanceB` ) ) mesh
    ( ok `two instances show one mesh` & >= a 0 == a b0 )
    ( ok `a guide is left out` < ( scene_find sc `Guide` ) 0 )
    : ~ i paint -1
    : ~ i paints 0
    : ~ i k 0
    ~ < k ( vec_len [Material] . sc materials ) { ? != 0 ( nurl_str_eq ( string_data . ( vec_at [Material] . sc materials k ) name ) `Paint` ) { = paint k = paints + paints 1 } {} = k + k 1 }
    // (Glass, Paint, and the colours of meshes that show one side, or both)
    ( ok `a material of a referenced file, once` & == paints 1 == ( vec_len [Material] . sc materials ) 4 )
    : Material p ( vec_at [Material] . sc materials paint )
    ( ok `…its colour from its interface` ( near3 . p base ( v3 0.1 0.2 0.3 ) 1.0e-6 ) )
    : Texture t ( vec_at [Texture] . sc textures . . p mr_tex tex )
    // (blue is 255 below: metalness 0.5 of it; roughness 0.35 everywhere)
    ( ok `…roughness a number, metalness half of a channel` & & == 89 ( image_get . t img 0 0 1 ) == 0 ( image_get . t img 0 0 2 ) == 128 ( image_get . t img 0 1 2 ) )
    ( ok `…its wrapping` & ?? . t wrap_u { Clamp → T _ → F } ?? . t wrap_v { Mirror → T _ → F } )
    // u = 0, v = 0 below is (0.25, 0.5); u goes to +v, v to -u
    ( ok `…its place in the picture` & & ( near . . p mr_tex su 2.0 1.0e-9 ) ( near . . p mr_tex sv 3.0 1.0e-9 ) ( near . . p mr_tex rot -1.5707963 1.0e-6 ) )
    ( ok `…and where the corner goes` & ( near . . p mr_tex ou -2.75 1.0e-6 ) ( near . . p mr_tex ov 0.5 1.0e-6 ) )
    : Camera c ( vec_at [Camera] . sc cameras 0 )
    ( ok `a camera` & & ( near . c yfov 0.4710899 1.0e-6 ) ( near . c near 0.1 1.0e-9 ) ( near . c focus 4.0 1.0e-6 ) )
    : Light w ( vec_at [Light] . sc lights 0 )
    ( ok `a window of light: exposure, size in metres` & & ( near . w power 20.0 1.0e-9 ) ( near . w w 1.0 1.0e-6 ) ( near . w h 2.0 1.0e-6 ) )
    : Light l ( vec_at [Light] . sc lights 1 )
    // 100 of radiance from a ball of half a metre
    ( ok `a ball of light with a cone` & ( near . l power 78.539816 1.0e-4 ) ( near . l outer 0.785398 1.0e-5 ) )
    ( ok `colours by face, and how clear` == ( vec_len [f32] . ( vec_at [Part] . ( vec_at [Mesh] . sc meshes 0 ) parts 0 ) col ) * 4 ( part_vertices ( vec_at [Part] . ( vec_at [Mesh] . sc meshes 0 ) parts 0 ) ) )
    // written and read again
    ?? ( usdz_bytes sc ) {
        F why → { ( ok ( string_data why ) F ) }
        T z → {
            : i head + + 30 ( slice_u16_le ( slice_from_vec [u] z ) 26 ) ( slice_u16_le ( slice_from_vec [u] z ) 28 )
            ( ok `usdz: the files begin at 64ths` == 0 % head 64 )
            ?? ( usd_read_steps ( slice_from_vec [u] z ) ( around_none ) 0 ) {
                F why → { ( ok ( string_data why ) F ) }
                T again → {
                    ( ok `usdz read again: as whole` & == 0 ( string_len ( scene_problem again ) ) == ( vec_len [Texture] . again textures ) ( vec_len [Texture] . sc textures ) )
                    ( ok `…with its cameras and lights` & == 1 ( vec_len [Camera] . again cameras ) ( near . ( vec_at [Light] . again lights 1 ) power 78.539816 1.0e-3 ) )
                    // (the ball and the post have other names now, so all is counted)
                    : ( Vec f ) when ( vec_new [f] )
                    ( vec_push [f] when 0.0 ) ( vec_push [f] when 0.25 ) ( vec_push [f] when 0.9 )
                    ~ t when {
                        : Seen x ( seen_all sc 0 t )
                        ( stands `…and all of it where it was` again 0 t . x n . . x box lo . . x box hi . x mid 1.0e-4 T )
                    }
                }
            }
        }
    }
}

@ smooth → v {
    : s cube `#usda 1.0\ndef Mesh "Cube" {\nuniform token subdivisionScheme = "catmullClark"\nint[] faceVertexCounts = [4, 4, 4, 4, 4, 4]\nint[] faceVertexIndices = [0, 1, 3, 2, 2, 3, 5, 4, 4, 5, 7, 6, 6, 7, 1, 0, 1, 7, 5, 3, 6, 0, 2, 4]\npoint3f[] points = [(-1, -1, 1), (1, -1, 1), (-1, 1, 1), (1, 1, 1), (-1, 1, -1), (1, 1, -1), (-1, -1, -1), (1, -1, -1)]\n`
    ?? ( usd_read_steps ( slice_of_str ( nurl_str_cat cube `}` ) ) ( around_none ) 1 ) {
        F why → { ( ok ( string_data why ) F ) }
        T sc → {
            : Part p ( vec_at [Part] . ( vec_at [Mesh] . sc meshes 0 ) parts 0 )
            : V3 v ( at3 . p pos 0 )
            // (a unit is a centimetre: 5/9 and 3/4 of one)
            ( ok `one step of a cube: 48 triangles, corners at 5/9` & == 48 ( part_triangles p ) ( near ( float_abs . v x ) 0.0055555 1.0e-6 ) )
            ( ok `…faces in the middle where they were` ( near . . ( part_box p ) hi x 0.01 1.0e-7 ) )
        }
    }
    : String sharp ( string_from cube )
    ( string_push_str sharp `int[] creaseIndices = [0, 1, 3, 2, 0]\nint[] creaseLengths = [5]\nfloat[] creaseSharpnesses = [10]\n}` )
    ?? ( usd_read_steps ( string_bytes sharp ) ( around_none ) 2 ) {
        F why → { ( ok ( string_data why ) F ) }
        T sc → {
            // the front's rim is a curve of its own: its corners go to 5/8 first
            : Box3 b ( part_box ( vec_at [Part] . ( vec_at [Mesh] . sc meshes 0 ) parts 0 ) )
            ( ok `a crease stays in its plane` ( near . . b hi z 0.01 1.0e-7 ) )
        }
    }
}

// ── what is wrong ──

@ refused s what ( Slice u ) bytes b fbx → v {
    : !Scene String r ? fbx ( fbx_read bytes ( around_none ) ) ( usd_read bytes ( around_none ) )
    ( ok what ?? r { T _ → F F why → > ( string_len why ) 5 } )
}

@ damaged → v {
    : ( Vec u ) f ( bytes_of `tests/fixtures/nodes_7400.fbx` )
    ( refused `FBX: nothing` ( slice_of_str `` ) T )
    ( refused `FBX: some text` ( slice_of_str `hello` ) T )
    ( refused `FBX: cut in half` ( slice_window [u] ( slice_from_vec [u] f ) 0 / ( vec_len [u] f ) 2 ) T )
    ( refused `FBX: an array of four thousand million` ( slice_of_str `Objects: {\nGeometry: 1, "", "Mesh" {\nVertices: *4000000000 {\na: 1\n}\n}\n}` ) T )
    : ( Vec u ) c ( bytes_of `tests/fixtures/usd/flat_08.usdc` )
    ( refused `USD: nothing` ( slice_of_str `` ) F )
    ( refused `USD: a crate without its end` ( slice_window [u] ( slice_from_vec [u] c ) 0 - ( vec_len [u] c ) 100 ) F )
    ( refused `USD: a brace is missing` ( slice_of_str `#usda 1.0\ndef Xform "a" {` ) F )
    ( refused `USD: a text is not closed` ( slice_of_str `#usda 1.0\ndef Xform "a {` ) F )
    // prims that refer to those above them, and layers to themselves, end
    ?? ( usd_read ( slice_of_str `#usda 1.0\ndef Xform "a" { def Xform "b" ( references = </a> ) {} }` ) ( around_none ) ) {
        T sc → { ( ok `USD: a reference to the prim above ends` == 2 ( vec_len [SceneNode] . sc nodes ) ) }
        F _ → { ( ok `USD: a reference to the prim above ends` F ) }
    }
    // ten prims that each hold the next ten times over: far more than a million
    : ~ String many ( string_from `#usda 1.0\n` )
    : ~ i k 0
    ~ < k 10 {
        ( string_push_str many `def Xform "p` ) ( string_push_int many k ) ( string_push_str many `" {\n` )
        : ~ i j 0
        ~ < j 10 {
            ( string_push_str many `def Xform "k` ) ( string_push_int many j ) ( string_push_str many `" ( references = </p` ) ( string_push_int many + k 1 ) ( string_push_str many `> ) {}\n` )
            = j + j 1
        }
        ( string_push_str many `}\n` )
        = k + k 1
    }
    ( string_push_str many `def Xform "p10" {}` )
    ( refused `USD: a scene that unfolds without end` ( string_bytes many ) F )
}

// ── small files made here ──

// A file beside the model.
: Beside { String name ( Vec u ) bytes }

@ beside ( Vec Beside ) all → Around {
    ^ @ Around { \ s name → ?( Vec u ) {
            ~ x all { ? != 0 ( nurl_str_eq ( string_data . x name ) name ) { ^ @ ?( Vec u ) { T ( vec_clone [u] . x bytes ) } } {} }
            ^ @ ?( Vec u ) { F }
        } }
}

@ put_text ( Vec Beside ) into s name s text → v { ( vec_push [Beside] into @ Beside { ( string_from name ) ( slice_to_vec [u] ( slice_of_str text ) ) } ) }

// A grey picture whose pixels `at` gives.
@ put_grey ( Vec Beside ) into s name i w i h ( @ i i i ) at → v {
    : ~ ( Vec u ) d ( vec_with_cap [u] * w h )
    : ~ i y 0
    ~ < y h { : ~ i x 0 ~ < x w { ( vec_push [u] d # u ( at x y ) ) = x + x 1 } = y + y 1 }
    ( vec_push [Beside] into @ Beside { ( string_from name ) ( png_encode ( image_of w h 1 d ) ) } )
}

@ mended ! Scene String r s what → Scene {
    ?? r {
        T sc → { ? > ( string_len ( scene_problem sc ) ) 0 { ( ok what F ) } {} ^ sc }
        F why → { ( ok ( nurl_str_cat3 what `: ` ( string_data why ) ) F ) ^ ( scene_new `` ) }
    }
}

@ fbx_text s objects s conns → String {
    : ~ String t ( string_from `; FBX 7.5.0 project file\nFBXHeaderExtension:  {\nFBXHeaderVersion: 1003\nFBXVersion: 7500\n}\nGlobalSettings:  {\nProperties70:  {\nP: "UnitScaleFactor", "double", "", "A", 100\n}\n}\nObjects:  {\n` )
    ( string_push_str t objects )
    ( string_push_str t `}\nConnections:  {\n` )
    ( string_push_str t conns )
    ( string_push_str t `}\n` )
    ^ t
}

@ fbx_of s what s objects s conns ( Vec Beside ) files → Scene { ^ ( mended ( fbx_read ( string_bytes ( fbx_text objects conns ) ) ( beside files ) ) what ) }

@ usda_text s body → String {
    : ~ String t ( string_from `#usda 1.0\n` )
    ( string_push_str t body )
    ^ t
}

@ usd_of s what s text ( Vec Beside ) files i steps → Scene { ^ ( mended ( usd_read_steps ( string_bytes ( usda_text text ) ) ( beside files ) steps ) what ) }

@ no_files → ( Vec Beside ) { ^ ( vec_new [Beside] ) }

@ node_of Scene sc s name → SceneNode { : i k ( scene_find sc name ) ^ ? < k 0 ( scene_node_new `` -1 ( nothing ) ) ( vec_at [SceneNode] . sc nodes k ) }

@ part_of Scene sc s node i k → Part {
    : i m . ( node_of sc node ) mesh
    ? < m 0 { ( ok ( nurl_str_cat `a mesh at ` node ) F ) ^ ( part_new -1 ) } {}
    ^ ?? ( vec_get [Part] . ( vec_at [Mesh] . sc meshes m ) parts k ) { T p → p F → ( part_new -1 ) }
}

@ material_of Scene sc s node i k → Material {
    ^ ?? ( vec_get [Material] . sc materials . ( part_of sc node k ) material ) { T m → m F → ( material_new `none` ( v3_zero ) 0.0 0.0 ) }
}

// Is there a texture of that name without a pixel?
@ tells_missing Scene sc s name → b {
    ~ t . sc textures { ? & == 0 . . t img width != 0 ( nurl_str_eq ( string_data . t name ) name ) { ^ T } {} }
    ^ F
}

@ is_opaque Material m → b { ^ ?? . m mode { Opaque → T _ → F } }

// ── FBX: layers of animation ──

@ stack_of s layer_props → String {
    : ~ String o ( string_from `Model: 100, "Model::it", "Null" {\n}\nAnimationStack: 500, "AnimStack::take", "" {\nProperties70:  {\nP: "LocalStop", "KTime", "", "A", 46186158000\n}\n}\nAnimationLayer: 501, "AnimLayer::base", "" {\n}\nAnimationLayer: 502, "AnimLayer::over", "" {\nProperties70:  {\n` )
    ( string_push_str o layer_props )
    ( string_push_str o `}\n}\nAnimationCurveNode: 510, "AnimCurveNode::S", "" {\nProperties70:  {\nP: "d|X", "Number", "", "A", 2\nP: "d|Y", "Number", "", "A", 3\nP: "d|Z", "Number", "", "A", 1\n}\n}\nAnimationCurveNode: 511, "AnimCurveNode::S", "" {\nProperties70:  {\nP: "d|X", "Number", "", "A", -1\nP: "d|Y", "Number", "", "A", 4\nP: "d|Z", "Number", "", "A", 1\n}\n}\n` )
    ^ o
}

@ size_with s what s layer_props → V3 {
    : Scene sc ( fbx_of what ( string_data ( stack_of layer_props ) ) `C: "OO", 100, 0\nC: "OO", 501, 500\nC: "OO", 502, 500\nC: "OO", 510, 501\nC: "OO", 511, 502\nC: "OP", 510, 100, "Lcl Scaling"\nC: "OP", 511, 100, "Lcl Scaling"\n` ( no_files ) )
    : Aff m ( world sc `it` 0 0.5 )
    ^ @ V3 { . . m x x . . m y y . . m z z }
}

@ fbx_layers → v {
    ( ok `a layer that mirrors does so in full` ( near3 ( size_with `an additive layer` `` ) ( v3 -2.0 12.0 1.0 ) 1.0e-9 ) )
    ( ok `…also where it takes the place of the one below` ( near3 ( size_with `a layer over the other` `P: "BlendMode", "enum", "", "", 2\n` ) ( v3 -1.0 4.0 1.0 ) 1.0e-9 ) )
    ( ok `…and half of it half as strong` ( near3 ( size_with `half a layer` `P: "Weight", "Number", "", "A", 50\n` ) ( v3 -2.0 6.0 1.0 ) 1.0e-9 ) )
    ( ok `a muted layer says nothing` ( near3 ( size_with `a muted layer` `P: "Mute", "bool", "", "", 1\n` ) ( v3 2.0 3.0 1.0 ) 1.0e-9 ) )
    ( ok `a soloed layer speaks alone` ( near3 ( size_with `a soloed layer` `P: "Solo", "bool", "", "", 1\n` ) ( v3 -1.0 4.0 1.0 ) 1.0e-9 ) )
}

: s TRIANGLE `Geometry: 10, "Geometry::tri", "Mesh" {\nVertices: *9 {\na: 0,0,0,1,0,0,0,1,0\n}\nPolygonVertexIndex: *3 {\na: 0,1,-3\n}\n`

@ fbx_constant → v {
    // a number instead of a curve, for a place and for a shape
    : ~ String o ( string_from TRIANGLE )
    ( string_push_str o `Shape: "up" {\nIndexes: *1 {\na: 2\n}\nVertices: *3 {\na: 0,1,0\n}\n}\n}\nModel: 100, "Model::it", "Mesh" {\n}\nAnimationStack: 500, "AnimStack::take", "" {\nProperties70:  {\nP: "LocalStop", "KTime", "", "A", 46186158000\n}\n}\nAnimationLayer: 501, "AnimLayer::base", "" {\n}\nAnimationCurveNode: 510, "AnimCurveNode::T", "" {\nProperties70:  {\nP: "d|X", "Number", "", "A", 7\n}\n}\nAnimationCurveNode: 511, "AnimCurveNode::up", "" {\nProperties70:  {\nP: "d|up", "Number", "", "A", 50\n}\n}\n` )
    : Scene sc ( fbx_of `numbers without curves` ( string_data o ) `C: "OO", 100, 0\nC: "OO", 10, 100\nC: "OO", 501, 500\nC: "OO", 510, 501\nC: "OO", 511, 501\nC: "OP", 510, 100, "Lcl Translation"\nC: "OP", 511, 10, "up"\n` ( no_files ) )
    ( ok `a take that only says where something stands puts it there` ( near3 . ( world sc `it` 0 0.5 ) t ( v3 7.0 0.0 0.0 ) 1.0e-9 ) )
    : Pose p ( pose_at sc 0 0.5 )
    ( ok `…and a shape that is half there all the time` ( near . ( at3 . ( pose_part sc p 0 0 ) pos 2 ) y 1.5 1.0e-6 ) )
}

@ fbx_too_many → v {
    // 3000 shapes, one of them moved by 20 000 keys: 60 million numbers
    : ~ String o ( string_from TRIANGLE )
    : ~ i k 0
    ~ < k 3000 { ( string_push_str o `Shape: "s` ) ( string_push_int o k ) ( string_push_str o `" {\nIndexes: *1 {\na: 0\n}\nVertices: *3 {\na: 0,0,1\n}\n}\n` ) = k + k 1 }
    ( string_push_str o `}\nModel: 100, "Model::it", "Mesh" {\n}\nAnimationStack: 500, "AnimStack::take", "" {\n}\nAnimationLayer: 501, "AnimLayer::base", "" {\n}\nAnimationCurveNode: 511, "AnimCurveNode::s0", "" {\n}\nAnimationCurve: 512, "AnimCurve::", "" {\nKeyTime: *20000 {\na: 0` )
    = k 1
    ~ < k 20000 { ( string_push_char o 44 ) ( string_push_int o * k 46186158 ) = k + k 1 }
    ( string_push_str o `\n}\nKeyValueFloat: *20000 {\na: 0` )
    = k 1
    ~ < k 20000 { ( string_push_str o `,1` ) = k + k 1 }
    ( string_push_str o `\n}\n}\n` )
    : String t ( fbx_text ( string_data o ) `C: "OO", 100, 0\nC: "OO", 10, 100\nC: "OO", 501, 500\nC: "OO", 511, 501\nC: "OP", 511, 10, "s0"\nC: "OP", 512, 511, "d|s0"\n` )
    ( ok `FBX: keys times shapes, far more than the file` ?? ( fbx_read ( string_bytes t ) ( around_none ) ) { T _ → F F why → ( string_contains why `animation` ) } )
    // the same said by the maker of keys, and by a curve that starts over for ever
    : ~ KeyRoom few @ KeyRoom { 100 F }
    : ( Vec f ) times ( vec_new [f] )
    ( vec_push [f] times 0.0 ) ( vec_push [f] times 1.0 ) ( vec_push [f] times 2.0 )
    : Keys q ( keys_make times 50 F few \ f x → ( Vec f ) { ^ ( vec_zeroed [f] 50 ) } )
    ( ok `no room for keys is no empty animation` & . few over == 0 ( vec_len [f] . q t ) )
    : String again ( fbx_text `Model: 100, "Model::it", "Null" {\n}\nAnimationStack: 500, "AnimStack::take", "" {\nProperties70:  {\nP: "LocalStop", "KTime", "", "A", 461861580000000000\n}\n}\nAnimationLayer: 501, "AnimLayer::base", "" {\n}\nAnimationCurveNode: 510, "AnimCurveNode::T", "" {\n}\nAnimationCurve: 512, "AnimCurve::", "" {\nKeyTime: *2 {\na: 0,46186158\n}\nKeyValueFloat: *2 {\na: 0,1\n}\nPost-Extrapolation:  {\nType: "R"\nRepetition: -1\n}\n}\n` `C: "OO", 100, 0\nC: "OO", 501, 500\nC: "OO", 510, 501\nC: "OP", 510, 100, "Lcl Translation"\nC: "OP", 512, 510, "d|X"\n` )
    ( ok `FBX: a millisecond over and over for months` ?? ( fbx_read ( string_bytes again ) ( around_none ) ) { T _ → F F why → ( string_contains why `animation` ) } )
}

@ fbx_shape_normals → v {
    // turned by a quarter about X and stretched: the normal goes from up the old Z
    // to the old X
    : ~ String o ( string_from TRIANGLE )
    ( string_push_str o `LayerElementNormal: 0 {\nMappingInformationType: "AllSame"\nReferenceInformationType: "Direct"\nNormals: *3 {\na: 0,0,1\n}\n}\nShape: "bent" {\nIndexes: *1 {\na: 0\n}\nVertices: *3 {\na: 0,0,0\n}\nNormals: *3 {\na: 1,0,-0.5\n}\n}\n}\nModel: 100, "Model::it", "Mesh" {\nProperties70:  {\nP: "GeometricRotation", "Vector3D", "Vector", "", 90, 0, 0\nP: "GeometricScaling", "Vector3D", "Vector", "", 2, 1, 1\n}\n}\n` )
    : Scene sc ( fbx_of `a shape under a geometric turn` ( string_data o ) `C: "OO", 100, 0\nC: "OO", 10, 100\n` ( no_files ) )
    : Part p ( part_of sc `it` 0 )
    : Morph m ( vec_at [Morph] . p morphs 0 )
    // (0 0 1) + (1 0 -½), across a surface twice as wide: (½ 0 ½), and Z is now -Y
    ( ok `a shape's normals turn with the mesh` & ( near3 ( at3 . p nrm 0 ) ( v3 0.0 -1.0 0.0 ) 1.0e-6 ) ( near3 ( v3_unit ( v3_add ( at3 . p nrm 0 ) ( at3 . m nrm 0 ) ) ) ( v3_unit ( v3 0.5 -0.5 0.0 ) ) 1.0e-6 ) )
}

// ── FBX: materials ──

// One triangle that wears material 30, which has these properties, textures and
// connections to them.
@ worn_fbx s what s props s textures s conns ( Vec Beside ) files → Scene {
    : ~ String o ( string_from TRIANGLE )
    ( string_push_str o `}\nModel: 100, "Model::it", "Mesh" {\n}\nMaterial: 30, "Material::stuff", "" {\nShadingModel: "phong"\nProperties70:  {\n` )
    ( string_push_str o props )
    ( string_push_str o `}\n}\n` )
    ( string_push_str o textures )
    : ~ String c ( string_from `C: "OO", 100, 0\nC: "OO", 10, 100\nC: "OO", 30, 100\n` )
    ( string_push_str c conns )
    ^ ( fbx_of what ( string_data o ) ( string_data c ) files )
}

@ pixel Scene sc i tex i x i y i c → i {
    ^ ?? ( vec_get [Texture] . sc textures tex ) { T t → ? & < x . . t img width < y . . t img height ( image_get . t img x y c ) -1 F → -1 }
}

@ fbx_materials → v {
    : ( Vec Beside ) files ( no_files )
    ( put_grey files `ramp.png` 4 1 \ i x i y → i { ^ * 10 + x 1 } )
    ( put_grey files `ramp2.png` 4 1 \ i x i y → i { ^ * 20 + x 1 } )
    ( put_grey files `columns.png` 256 256 \ i x i y → i { ^ ? == 0 % x 2 255 0 } )
    ( put_grey files `full.png` 8 8 \ i x i y → i { ^ 255 } )
    ( put_text files `broken.png` `this is no picture at all, only a text` )
    : s shader `P: "Maya|base_color", "Vector3D", "Vector", "", 0.5, 0.5, 0.5\nP: "Maya|metallic", "double", "Number", "", 0.25\n`
    : s two `C: "OP", 40, 30, "Maya|TEX_roughness_map"\nC: "OP", 41, 30, "Maya|TEX_metallic_map"\n`
    // the metalness lies a quarter further on: its pixel 3 is at the roughness's 0
    : Scene a ( worn_fbx `two places` shader `Texture: 40, "Texture::r", "" {\nRelativeFilename: "ramp.png"\n}\nTexture: 41, "Texture::m", "" {\nRelativeFilename: "ramp2.png"\nProperties70:  {\nP: "Translation", "Vector", "", "A", 0.25, 0, 0\n}\n}\n` two files )
    : Material ma ( material_of a `it` 0 )
    ( ok `two pictures that lie apart, in one` & & == 10 ( pixel a . . ma mr_tex tex 0 0 1 ) == 80 ( pixel a . . ma mr_tex tex 0 0 2 ) == 20 ( pixel a . . ma mr_tex tex 1 0 2 ) )
    // (scaled by a half: twice as often)
    : Scene t ( worn_fbx `two tiles` shader `Texture: 40, "Texture::r", "" {\nRelativeFilename: "ramp.png"\n}\nTexture: 41, "Texture::m", "" {\nRelativeFilename: "ramp2.png"\nProperties70:  {\nP: "Scaling", "Vector", "", "A", 0.5, 1, 1\n}\n}\n` two files )
    : Material mt ( material_of t `it` 0 )
    ( ok `…and of two sizes` & & == 40 ( pixel t . . mt mr_tex tex 7 0 1 ) == 20 ( pixel t . . mt mr_tex tex 4 0 2 ) == 40 ( pixel t . . mt mr_tex tex 1 0 2 ) )
    : Scene n ( worn_fbx `no tile` shader `Texture: 40, "Texture::r", "" {\nRelativeFilename: "ramp.png"\n}\nTexture: 41, "Texture::m", "" {\nRelativeFilename: "ramp2.png"\nProperties70:  {\nP: "Scaling", "Vector", "", "A", 0.7, 1, 1\n}\n}\n` two files )
    : Material mn ( material_of n `it` 0 )
    ( ok `what no tile holds is left out and named` & & >= . . mn mr_tex tex 0 ( near . mn metallic 0.25 1.0e-9 ) ( tells_missing n `ramp2.png` ) )
    // coverage
    : s see `C: "OP", 40, 30, "TransparentColor"\n`
    : Scene gone ( worn_fbx `a picture that is not there` `P: "Opacity", "double", "Number", "", 0.4\n` `Texture: 40, "Texture::o", "" {\nRelativeFilename: "nowhere.png"\n}\n` see files )
    ( ok `opacity stays where its picture is not there` & ( near . ( material_of gone `it` 0 ) alpha 0.4 1.0e-9 ) ! ( is_opaque ( material_of gone `it` 0 ) ) )
    ( ok `…and the scene names the picture` ( tells_missing gone `nowhere.png` ) )
    : Scene torn ( worn_fbx `a picture that cannot be read` `P: "Opacity", "double", "Number", "", 0.4\n` `Texture: 40, "Texture::o", "" {\nRelativeFilename: "broken.png"\n}\n` see files )
    ( ok `…also one that cannot be read` & ( near . ( material_of torn `it` 0 ) alpha 0.4 1.0e-9 ) ( tells_missing torn `broken.png` ) )
    : Scene zero ( worn_fbx `a 0 beside a picture` `P: "Opacity", "double", "Number", "", 0\n` `Texture: 40, "Texture::o", "" {\nRelativeFilename: "nowhere.png"\n}\n` see files )
    ( ok `…but a 0 beside a picture says nothing` ( is_opaque ( material_of zero `it` 0 ) ) )
    : Scene none ( worn_fbx `no opacity` `P: "Opacity", "double", "Number", "", 0\n` `` `` files )
    ( ok `an opacity of 0 is one` & == 0.0 . ( material_of none `it` 0 ) alpha ! ( is_opaque ( material_of none `it` 0 ) ) )
    // (white means see-through here)
    : Scene thin ( worn_fbx `columns` `` `Texture: 40, "Texture::o", "" {\nRelativeFilename: "columns.png"\n}\n` see files )
    : Material mc ( material_of thin `it` 0 )
    ( ok `every other column of 256 is seen` & & ! ( is_opaque mc ) == 0 ( pixel thin . . mc base_tex tex 0 0 3 ) == 255 ( pixel thin . . mc base_tex tex 1 0 3 ) )
    : ~ TexPool pool ( tex_pool )
    ~ x files { : i _s ( tex_add pool . x name @ ?( Vec u ) { T ( vec_clone [u] . x bytes ) } ) }
    // (…also where the pixels that are looked at first are the full ones)
    ( ok `a channel is full only when all of it is` & == 1 ( tex_alpha pool ( tex_channel ( tex_known pool ( string_from `columns.png` ) ) 0 ) ) == 0 ( tex_alpha pool ( tex_channel ( tex_known pool ( string_from `full.png` ) ) 0 ) ) )
}

@ bytes_shown Scene sc → i {
    : ~ i n 0
    ~ t . sc textures { = n + n ( vec_len [u] . . t img data ) }
    ^ n
}

@ made_pictures → v {
    // 24 materials that ask for one flat picture of 2048 x 2048 in 24 ways
    : ( Vec Beside ) files ( no_files )
    ( put_grey files `flat.png` 2048 2048 \ i x i y → i { ^ 200 } )
    : ~ String t ( string_from `( metersPerUnit = 1 )\n` )
    : ~ i k 0
    ~ < k 24 {
        ( string_push_str t `def Material "M` ) ( string_push_int t k )
        ( string_push_str t `" { token outputs:surface.connect = <S.outputs:surface>\ndef Shader "S" { uniform token info:id = "UsdPreviewSurface"\nfloat inputs:roughness.connect = <../T.outputs:r>\nfloat inputs:metallic = ` )
        ( string_push_float t * 0.04 # f k )
        ( string_push_str t `\n}\ndef Shader "T" { uniform token info:id = "UsdUVTexture"\nasset inputs:file = @flat.png@\nfloat4 inputs:scale = (` )
        ( string_push_float t - 1.0 * 0.02 # f k )
        ( string_push_str t `, 1, 1, 1)\n}\n}\ndef Mesh "m` ) ( string_push_int t k ) ( string_push_str t `" { rel material:binding = </M` ) ( string_push_int t k ) ( string_push_str t `>\n` )
        ( string_push_str t QUADS ) ( string_push_str t `}\n` )
        = k + k 1
    }
    : Scene sc ( usd_of `one picture, many materials` ( string_data t ) files 0 )
    : i most + 67108864 * 1032 ( vec_len [u] . ( vec_at [Beside] files 0 ) bytes )
    ( ok `pictures that are made take no more than the file unpacked` & <= ( bytes_shown sc ) most > ( bytes_shown sc ) 12582912 )
    ( ok `…and the rest is told of` ( tells_missing sc `flat.png` ) )
    // the same pixels, asked for in other words, and the same file by another name
    : ( Vec Beside ) two ( no_files )
    ( put_grey two `a.png` 4 1 \ i x i y → i { ^ ? < x 2 0 255 } )
    ( vec_push [Beside] two @ Beside { ( string_from `b.png` ) ( vec_clone [u] . ( vec_at [Beside] two 0 ) bytes ) } )
    : ~ TexPool p ( tex_pool )
    : ~ Scene s2 ( scene_new `` )
    : i a ( tex_add p ( string_from `a.png` ) @ ?( Vec u ) { T ( vec_clone [u] . ( vec_at [Beside] two 0 ) bytes ) } )
    : i b0 ( tex_add p ( string_from `b.png` ) @ ?( Vec u ) { T ( vec_clone [u] . ( vec_at [Beside] two 1 ) bytes ) } )
    : TexChannel full ( tex_channel_of 1.0 )
    : ~ TexChannel g ( tex_channel a 0 )
    : i t1 ( tex_mix p s2 full g full full 3 F ( tex_way ) )
    // (0 and 255 stay what they are: 255 · 1.5 is 255 too)
    = . g scale 1.5
    : i t2 ( tex_mix p s2 full g full full 3 F ( tex_way ) )
    ( ok `one picture by two names, and what comes out the same, is one` & & == a b0 >= t1 0 & == t1 t2 == 1 ( vec_len [Texture] . s2 textures ) )
}

// A PNG of one pixel whose data goes on for 8 MB.
@ bomb → ( Vec u ) {
    : ( Vec u ) small ( png_encode ( image_new 1 1 1 ) )
    : ( Vec u ) z ( deflate ( vec_zeroed [u] 8388608 ) )
    : ( Vec u ) out ( vec_new [u] )
    ( vec_extend_range [u] out small 0 33 )
    : ( Vec u ) body ( vec_new [u] )
    ( bytes_extend_str body `IDAT` )
    ( vec_push [u] body # u 120 ) ( vec_push [u] body # u 156 )
    ( vec_extend [u] body z )
    : i n - ( vec_len [u] body ) 4
    ( bytes_push_u32_be out # u32 n )
    ( vec_extend [u] out body )
    ( bytes_push_u32_be out # u32 ( crc32 body ) )
    ( vec_extend_range [u] out small - ( vec_len [u] small ) 12 12 )
    ^ out
}

@ pictures → v {
    : ~ TexPool p ( tex_pool )
    : i k ( tex_add p ( string_from `bomb` ) @ ?( Vec u ) { T ( bomb ) } )
    ( ok `a picture that unfolds to far more than it shows` ! ( tex_there p k ) )
    : i g ( tex_add p ( string_from `one` ) @ ?( Vec u ) { T ( png_encode ( image_new 1 1 1 ) ) } )
    ( ok `…and one that does not` ( tex_there p g ) )
}

@ fbx_sets → v {
    // one material, and three meshes with its two sets of coordinates in two orders
    : s ring `LayerElementUV: `
    : ~ String o ( string_new )
    : ~ i k 0
    ~ < k 3 {
        ( string_push_str o `Geometry: 1` ) ( string_push_int o k ) ( string_push_str o `, "Geometry::g", "Mesh" {\nVertices: *9 {\na: 0,0,0,1,0,0,0,1,0\n}\nPolygonVertexIndex: *3 {\na: 0,1,-3\n}\n` )
        : ~ i j 0
        ~ < j 2 {
            ( string_push_str o ring ) ( string_push_int o j ) ( string_push_str o ` {\nName: "` )
            ( string_push_char o ? == == j 0 == k 1 66 65 )
            ( string_push_str o `"\nMappingInformationType: "ByPolygonVertex"\nReferenceInformationType: "Direct"\nUV: *6 {\na: 0,0,1,0,0,1\n}\n}\n` )
            = j + j 1
        }
        ( string_push_str o `}\nModel: 10` ) ( string_push_int o k ) ( string_push_str o `, "Model::m` ) ( string_push_int o k ) ( string_push_str o `", "Mesh" {\n}\n` )
        = k + k 1
    }
    ( string_push_str o `Material: 30, "Material::stuff", "" {\n}\nTexture: 40, "Texture::t", "" {\nRelativeFilename: "ramp.png"\nProperties70:  {\nP: "UVSet", "KString", "", "", "B"\n}\n}\n` )
    : ( Vec Beside ) files ( no_files )
    ( put_grey files `ramp.png` 4 1 \ i x i y → i { ^ * 10 + x 1 } )
    : Scene sc ( fbx_of `two orders of coordinates` ( string_data o ) `C: "OO", 100, 0\nC: "OO", 101, 0\nC: "OO", 102, 0\nC: "OO", 10, 100\nC: "OO", 11, 101\nC: "OO", 12, 102\nC: "OO", 30, 100\nC: "OO", 30, 101\nC: "OO", 30, 102\nC: "OP", 40, 30, "DiffuseColor"\n` files )
    ( ok `coordinates by their name, whatever their order` & == 1 . . ( material_of sc `m0` 0 ) base_tex set == 0 . . ( material_of sc `m1` 0 ) base_tex set )
    ( ok `…and no material more than that takes` & == ( vec_len [Material] . sc materials ) 2 == . ( part_of sc `m0` 0 ) material . ( part_of sc `m2` 0 ) material )
}

// ── USD: layers ──

@ usd_layers → v {
    : ( Vec Beside ) files ( no_files )
    ( put_text files `asset.usda` `#usda 1.0\ndef Xform "A" { def Xform "inside" {} }` )
    ( put_text files `weak.usda` `#usda 1.0
def Xform "A" { double3 xformOp:translate.timeSamples = {0: (0, 0, 0), 1: (100, 0, 0)}
uniform token[] xformOpOrder = ["xformOp:translate"]
}
def Xform "B" ( references = </A> ) {}
def Xform "C" ( references = </A> (offset = 3; scale = 2) ) {}
def Xform "P" ( prepend references = @asset.usda@</A> ) {}
def Xform "Q" ( prepend references = @asset.usda@</A> ) {}
def "R" { rel gone = </A>
rel first = [</A>, </B>, </C>]
rel last = [</A>, </B>, </C>]
rel more = [</A>, </B>, </C>]
rel nothing = [</A>, </B>]
}` )
    : s root `( metersPerUnit = 0.01
startTimeCode = 0
timeCodesPerSecond = 24
subLayers = [@weak.usda@ (offset = 10; scale = 2)] )
over "P" ( delete references = @./asset.usda@</A> ) {}
over "R" { delete rel gone = </A>
prepend rel first = </B>
append rel last = </B>
add rel more = [</B>, </Q>]
rel nothing = []
}`
    : String whole ( usda_text root )
    : ~ UsStage st ( us_stage ( string_bytes whole ) ( beside files ) )
    : UsPrim r ( us_prim_at st ( us_path . st names ( slice_of_str `/R` ) US_ROOT ) )
    ( ok `a target that a stronger layer takes out is gone` == 0 ( vec_len [i] ( us_targets st r ( us_name_of . st names `gone` ) ) ) )
    ( ok `…and one put in front stands there once` ( is_list st r `first` `/B /A /C` ) )
    ( ok `…or behind` ( is_list st r `last` `/A /C /B` ) )
    ( ok `…or is added only where it is new` ( is_list st r `more` `/A /B /C /Q` ) )
    ( ok `…and an empty list is one` == 0 ( vec_len [i] ( us_targets st r ( us_name_of . st names `nothing` ) ) ) )
    : Scene sc ( usd_of `layers` root files 0 )
    ( ok `a reference taken out by another layer's name for its file` & < . ( node_of sc `inside` ) parent - ( vec_len [SceneNode] . sc nodes ) 1 == 1 ( nodes_named sc `inside` ) )
    // the samples of /A are at 10 and 12 of the stage's time
    ( ok `a layer's time counts once inside it` & ( near . . ( world sc `A` 0 / 11.0 24.0 ) t x 0.5 1.0e-6 ) ( near . . ( world sc `B` 0 / 11.0 24.0 ) t x 0.5 1.0e-6 ) )
    ( ok `…and with what the reference says` & ( near . . ( world sc `C` 0 / 25.0 24.0 ) t x 0.5 1.0e-6 ) ( near . . ( world sc `C` 0 1.0 ) t x 0.25 1.0e-6 ) )
}

@ nodes_named Scene sc s name → i {
    : ~ i n 0
    ~ x . sc nodes { ? != 0 ( nurl_str_eq ( string_data . x name ) name ) { = n + n 1 } {} }
    ^ n
}

@ is_list inout UsStage st UsPrim p s rel s want → b {
    : ( Vec i ) t ( us_targets st p ( us_name_of . st names rel ) )
    : ( Vec String ) w ( string_split ( string_from want ) ` ` )
    ? != ( vec_len [i] t ) ( vec_len [String] w ) { ^ F } {}
    : ~ i k 0
    ~ < k ( vec_len [i] t ) {
        ? != ( vec_at [i] t k ) ( us_path . st names ( string_bytes ( vec_at [String] w k ) ) US_ROOT ) { ^ F } {}
        = k + k 1
    }
    ^ T
}

@ usd_long_lists → v {
    // as many as are allowed, all taken out; one more is an error
    : ~ String some ( string_from `#usda 1.0\ndef Xform "x" ( inherits = [` )
    : ~ String gone ( string_from `( subLayers = [@w.usda@] )\nover "x" ( delete inherits = [` )
    : ~ i k 0
    ~ < k 2000 {
        ( string_push_str some `</c` ) ( string_push_int some k ) ( string_push_str some `>, ` )
        ( string_push_str gone `</c` ) ( string_push_int gone k ) ( string_push_str gone `>, ` )
        = k + k 1
    }
    : ~ String over ( string_clone some )
    ( string_push_str over `</c2000>] ) {}\nclass "c0" { def Xform "from" {} }` )
    ( string_push_str some `] ) {}\nclass "c0" { def Xform "from" {} }` )
    ( string_push_str gone `] ) {}` )
    ( refused `USD: more references than are followed` ( string_bytes over ) F )
    : ( Vec Beside ) files ( no_files )
    ( put_text files `w.usda` ( string_data some ) )
    ( ok `a long list can be taken out` == 1 ( vec_len [SceneNode] . ( usd_of `a long list` ( string_data gone ) files 0 ) nodes ) )
}

// ── USD: over time ──

@ usd_times → v {
    : Scene sc ( usd_of `samples` `( metersPerUnit = 1
startTimeCode = 5
endTimeCode = 10
timeCodesPerSecond = 1 )
def Xform "mixed" { double3 xformOp:translate.timeSamples = {10: (10, 0, 0), 0: (0, 0, 0), 7: (99, 0, 0), 5: (50, 0, 0), 7: (70, 0, 0)}
uniform token[] xformOpOrder = ["xformOp:translate"]
}
def Mesh "moving" { int[] faceVertexCounts = [3]
int[] faceVertexIndices = [0, 1, 2]
point3f[] points.timeSamples = {0: [(0, 0, 0), (1, 0, 0), (0, 1, 0)], 10: [(0, 0, 4), (1, 0, 4), (0, 1, 4)]}
uniform token subdivisionScheme = "none"
}
def Mesh "resting" { int[] faceVertexCounts = [3]
int[] faceVertexIndices = [0, 1, 2]
point3f[] points.timeSamples = {0: [(0, 0, 0), (1, 0, 0), (0, 1, 0)], 10: [(0, 0, 0), (1, 0, 0), (0, 1, 0)]}
}
def SkelRoot "body" ( prepend apiSchemas = ["SkelBindingAPI"] ) { rel skel:skeleton = </body/bones>
def Skeleton "bones" { uniform token[] joints = ["a", "b", "c"]
uniform matrix4d[] bindTransforms = [( (1, 0, 0, 0), (0, 1, 0, 0), (0, 0, 1, 0), (0, 0, 0, 1) ), ( (1, 0, 0, 0), (0, 1, 0, 0), (0, 0, 1, 0), (0, 0, 0, 1) ), ( (1, 0, 0, 0), (0, 1, 0, 0), (0, 0, 1, 0), (0, 0, 0, 1) )]
uniform matrix4d[] restTransforms = [( (1, 0, 0, 0), (0, 1, 0, 0), (0, 0, 1, 0), (10, 0, 0, 1) ), ( (1, 0, 0, 0), (0, 1, 0, 0), (0, 0, 1, 0), (20, 0, 0, 1) ), ( (1, 0, 0, 0), (0, 1, 0, 0), (0, 0, 1, 0), (30, 0, 0, 1) )]
}
def Mesh "skin" ( prepend apiSchemas = ["SkelBindingAPI"] ) { int[] faceVertexCounts = [3]
int[] faceVertexIndices = [0, 1, 2]
point3f[] points = [(0, 0, 0), (1, 0, 0), (0, 1, 0)]
uniform token subdivisionScheme = "none"
int[] primvars:skel:jointIndices.timeSamples = {0: [0, 0, 0], 10: [2, 2, 2]}
float[] primvars:skel:jointWeights = [1, 1, 0] ( interpolation = "vertex" )
}
}` ( no_files ) 0 )
    ( ok `samples in any order, the later of two at one time` & & ( near . . ( world sc `mixed` 0 0.0 ) t x 50.0 1.0e-6 ) ( near . . ( world sc `mixed` 0 2.0 ) t x 70.0 1.0e-6 ) ( near . . ( world sc `mixed` 0 5.0 ) t x 10.0 1.0e-6 ) )
    ( ok `points at the start, between two samples` ( near . . ( part_box ( part_of sc `moving` 0 ) ) hi z 2.0 1.0e-6 ) )
    : Part q ( pose_part sc ( pose_at sc -1 0.0 ) ( scene_find sc `skin` ) 0 )
    ( ok `points that only seem to move` & == 0 ( vec_len [Morph] . ( part_of sc `resting` 0 ) morphs ) == 2 ( vec_len [Morph] . ( part_of sc `moving` 0 ) morphs ) )
    ( ok `the numbers of joints are not mixed` ( near . ( at3 . q pos 0 ) x 10.0 1.0e-5 ) )
    // (what no joint holds goes with the skeleton, which stands at 0)
    ( ok `a point no joint holds, by the skeleton's own joints` & ( near3 ( at3 . q pos 2 ) ( v3 0.0 1.0 0.0 ) 1.0e-6 ) & >= ( vec_at [i32] . q joints 8 ) # i32 0 == # f ( vec_at [f32] . q weights 8 ) 1.0 )
}

// ── USD: meshes ──

: s QUADS `int[] faceVertexCounts = [4, 4]\nint[] faceVertexIndices = [0, 1, 4, 3, 1, 2, 5, 4]\npoint3f[] points = [(0, 0, 0), (1, 0, 0), (2, 0, 0), (0, 1, 0), (1, 1, 0), (2, 1, 0)]\n`

@ paint_text s name s set → String {
    : ~ String o ( string_from `def Material "` )
    ( string_push_str o name ) ( string_push_str o `" { token outputs:surface.connect = <Surface.outputs:surface>\ndef Shader "Surface" { uniform token info:id = "UsdPreviewSurface"\ncolor3f inputs:diffuseColor.connect = <../Tex.outputs:rgb>\n}\ndef Shader "Tex" { uniform token info:id = "UsdUVTexture"\nasset inputs:file = @ramp.png@\nfloat2 inputs:st.connect = <../Read.outputs:result>\n}\ndef Shader "Read" { uniform token info:id = "UsdPrimvarReader_float2"\nstring inputs:varname = "` )
    ( string_push_str o set )
    ( string_push_str o `"\n}\n}\n` )
    ^ o
}

@ usd_meshes → v {
    : ( Vec Beside ) files ( no_files )
    ( put_grey files `ramp.png` 4 1 \ i x i y → i { ^ * 10 + x 1 } )
    : ~ String t ( string_from `( metersPerUnit = 1 )\n` )
    ( string_append t ( paint_text `One` `st` ) )
    ( string_append t ( paint_text `Two` `detail` ) )
    ( string_push_str t `def Mesh "two" { ` ) ( string_push_str t QUADS )
    ( string_push_str t `uniform token subdivisionScheme = "none"
texCoord2f[] primvars:st = [(0.25, 0.25)] ( interpolation = "constant" )
texCoord2f[] primvars:detail = [(0.75, 0.75)] ( interpolation = "constant" )
def GeomSubset "a" { int[] indices = [0]
rel material:binding = </One>
}
def GeomSubset "b" { int[] indices = [1]
rel material:binding = </Two>
}
}
def Mesh "both" { uniform bool doubleSided = 1
rel material:binding = </One>
` )
    ( string_push_str t QUADS )
    ( string_push_str t `}\ndef Mesh "clear" { color3f[] primvars:displayColor = [(1, 0.5, 0)]
float[] primvars:displayOpacity = [0, 0.1, 0.2, 0.3, 0.4, 0.5] ( interpolation = "vertex" )
uniform token subdivisionScheme = "none"
` )
    ( string_push_str t QUADS )
    ( string_push_str t `}\ndef Mesh "faces" { color3f[] primvars:displayColor = [(1, 0, 0), (0, 1, 0)] ( interpolation = "uniform" )
float[] primvars:displayOpacity = [0.25, 0.5] ( interpolation = "vertex" )
int[] primvars:displayOpacity:indices = [0, 1, 0, 1, 0, 1]
uniform token subdivisionScheme = "none"
` )
    ( string_push_str t QUADS ) ( string_push_str t `}\n` )
    : Scene sc ( usd_of `meshes` ( string_data t ) files 0 )
    : Part a ( part_of sc `two` 0 )
    : Part b0 ( part_of sc `two` 1 )
    ( ok `each part has the coordinates its material names` & & & == 0 . . ( material_of sc `two` 0 ) base_tex set == 0 . . ( material_of sc `two` 1 ) base_tex set
    == # f ( vec_at [f32] . a uv 0 ) 0.25 == # f ( vec_at [f32] . b0 uv 0 ) 0.75 )
    ( ok `a mesh that shows both sides leaves the others alone` & & ! . ( material_of sc `two` 0 ) two_sided . ( material_of sc `both` 0 ) two_sided >= . . ( material_of sc `both` 0 ) base_tex tex 0 )
    : Part c ( part_of sc `clear` 0 )
    ( ok `one colour, and how clear by point` & == 6 ( part_vertices c ) ( near ( clear_at c ( v3 2.0 1.0 0.0 ) ) 0.5 1.0e-6 ) )
    : Part d ( part_of sc `faces` 0 )
    ( ok `colours by face, and how clear by a list of points` & == 8 ( part_vertices d ) & ( near ( clear_at d ( v3 0.0 0.0 0.0 ) ) 0.25 1.0e-6 ) ( near ( clear_at d ( v3 0.0 1.0 0.0 ) ) 0.5 1.0e-6 ) )
}

// How much is there at a place of a part.
@ clear_at Part p V3 at → f {
    : ~ i k 0
    ~ < k ( part_vertices p ) {
        ? & ( near3 ( at3 . p pos k ) at 1.0e-6 ) == ( vec_len [f32] . p col ) * 4 ( part_vertices p ) { ^ # f ( vec_at [f32] . p col + * 4 k 3 ) } {}
        = k + k 1
    }
    ^ -1.0
}

: s CUBE `int[] faceVertexCounts = [4, 4, 4, 4, 4, 4]\nint[] faceVertexIndices = [0, 1, 3, 2, 2, 3, 5, 4, 4, 5, 7, 6, 6, 7, 1, 0, 1, 7, 5, 3, 6, 0, 2, 4]\npoint3f[] points = [(-1, -1, 1), (1, -1, 1), (-1, 1, 1), (1, 1, 1), (-1, 1, -1), (1, 1, -1), (-1, -1, -1), (1, -1, -1)]\n`

@ usd_surfaces → v {
    : ~ String t ( string_from `( metersPerUnit = 1 )\ndef Mesh "quiet" { uniform token subdivisionScheme = "catmullClark"\n` )
    ( string_push_str t CUBE )
    // (u = x and v = y at every point)
    ( string_push_str t `texCoord2f[] primvars:st = [(-1, -1), (1, -1), (-1, 1), (1, 1), (-1, 1), (1, 1), (-1, -1), (1, -1)] ( interpolation = "vertex" )
}
def Mesh "line" { uniform token subdivisionScheme = "catmullClark"
` )
    ( string_push_str t CUBE )
    ( string_push_str t `texCoord2f[] primvars:st = [(-1, -1), (1, -1), (-1, 1), (1, 1), (-1, 1), (1, 1), (-1, -1), (1, -1)] ( interpolation = "varying" )
}
def Mesh "normals" { uniform token subdivisionScheme = "catmullClark"
normal3f[] normals = [(1, 0, 0)] ( interpolation = "constant" )
` )
    ( string_push_str t CUBE )
    ( string_push_str t `}\ndef Mesh "none" { uniform token subdivisionScheme = "none"\n` )
    ( string_push_str t CUBE ) ( string_push_str t `}\ndef Mesh "silent" {\n` )
    ( string_push_str t CUBE ) ( string_push_str t `}\n` )
    : Scene sc ( usd_of `surfaces` ( string_data t ) ( no_files ) 1 )
    : Part q ( part_of sc `quiet` 0 )
    ( ok `a mesh that is told to be a surface is made one` & == 48 ( part_triangles q ) == 12 ( part_triangles ( part_of sc `none` 0 ) ) )
    ( ok `…and one that names no scheme is what its polygons are` == 12 ( part_triangles ( part_of sc `silent` 0 ) ) )
    : ~ f worst 0.0
    : ~ f least 1.0
    : ~ i k 0
    ~ < k ( part_vertices q ) {
        : V3 p ( at3 . q pos k )
        = worst ( f_max worst + ( float_abs - . p x # f ( vec_at [f32] . q uv * 2 k ) ) ( float_abs - . p y - 1.0 # f ( vec_at [f32] . q uv + * 2 k 1 ) ) )
        = least ( f_min least ( v3_len p ) )
        = k + k 1
    }
    ( ok `what is told by vertex goes the way the points go` & < worst 1.0e-6 & > ( part_vertices q ) 20 < least 0.97 )
    : Part l ( part_of sc `line` 0 )
    : ~ f edge 0.0
    = k 0
    ~ < k ( part_vertices l ) { = edge ( f_max edge # f ( vec_at [f32] . l uv * 2 k ) ) = k + k 1 }
    ( ok `…and what varies goes straight across the old face` == edge 1.0 )
    : Part n ( part_of sc `normals` 0 )
    ( ok `normals do not keep a surface from being smooth` & == 48 ( part_triangles n ) > ( v3_dot ( at3 . n nrm 0 ) ( v3_unit ( at3 . n pos 0 ) ) ) 0.9 )
}

// `n` meshes of 6000 quads each, all on the same four points: little text for many
// corners. How many triangles each of them has when it is read; 0: not all alike.
@ heaps_of i n → i {
    : ~ String t ( string_from `( metersPerUnit = 1 )\n` )
    : ~ String heap ( string_from `uniform token subdivisionScheme = "catmullClark"\npoint3f[] points = [(0, 0, 0), (1, 0, 0), (1, 1, 0), (0, 1, 0)]\nint[] faceVertexCounts = [4` )
    : ~ i k 1
    ~ < k 6000 { ( string_push_str heap `,4` ) = k + k 1 }
    ( string_push_str heap `]\nint[] faceVertexIndices = [0,1,2,3` )
    = k 1
    ~ < k 6000 { ( string_push_str heap `,0,1,2,3` ) = k + k 1 }
    ( string_push_str heap `]\n}\n` )
    = k 0
    ~ < k n { ( string_push_str t `def Mesh "m` ) ( string_push_int t k ) ( string_push_str t `" { ` ) ( string_append t heap ) = k + k 1 }
    : Scene sc ( usd_of `many surfaces` ( string_data t ) ( no_files ) 2 )
    ? != ( vec_len [Mesh] . sc meshes ) n { ^ 0 } {}
    : i first ( part_triangles ( vec_at [Part] . ( vec_at [Mesh] . sc meshes 0 ) parts 0 ) )
    ~ m . sc meshes { ? != first ( part_triangles ( vec_at [Part] . m parts 0 ) ) { ^ 0 } {} }
    ^ first
}

@ usd_heaps → v {
    ( ok `a few surfaces are as fine as they come` == * 6000 32 ( heaps_of 4 ) )
    ( ok `…and more than there is room for all a step coarser` == * 6000 8 ( heaps_of 20 ) )
}

@ usd_clouds → v {
    : Scene sc ( usd_of `points` `( metersPerUnit = 0.5 )
def Points "cloud" { point3f[] points.timeSamples = {0: [(0, 0, 0), (2, 0, 0)], 24: [(0, 0, 0), (2, 4, 0)]}
color3f[] primvars:displayColor = [(1, 0, 0), (0, 1, 0)] ( interpolation = "vertex" )
float[] primvars:displayOpacity = [0.5]
normal3f[] normals = [(0, 0, 1), (0, 1, 0)]
}` ( no_files ) 2 )
    : Part p ( part_of sc `cloud` 0 )
    ( ok `a cloud of points` & & & == 2 ( part_vertices p ) == 0 ( part_triangles p ) ( near3 ( at3 . p pos 1 ) ( v3 1.0 0.0 0.0 ) 1.0e-6 ) ( near3 ( at3 . p nrm 1 ) ( v3 0.0 1.0 0.0 ) 1.0e-6 ) )
    ( ok `…with its colours` & == 8 ( vec_len [f32] . p col ) & == # f ( vec_at [f32] . p col 5 ) 1.0 == # f ( vec_at [f32] . p col 7 ) 0.5 )
    ( ok `…that moves` ( near3 ( at3 . ( pose_part sc ( pose_at sc 0 0.5 ) ( scene_find sc `cloud` ) 0 ) pos 1 ) ( v3 1.0 1.0 0.0 ) 1.0e-6 ) )
}

@ usd_instances → v {
    : Scene sc ( usd_of `instances` `( metersPerUnit = 1 )
def PointInstancer "crowd" { rel prototypes = [</crowd/box>, </crowd/dark>]
int[] protoIndices = [0, 0, 0, 1]
point3f[] positions = [(0, 0, 0), (1, 0, 0), (2, 0, 0), (3, 0, 0)]
int64[] ids = [9007199254740993, 9007199254740992, -9223372036854775807, 4]
int64[] invisibleIds = [9007199254740993]
def Cube "box" {}
def Xform "dark" { token visibility = "invisible"
def Cube "unseen" {}
def PointInstancer "more" { rel prototypes = [</crowd/box>]
int[] protoIndices = [0]
point3f[] positions = [(0, 0, 0)]
}
}
}` ( no_files ) 0 )
    ( ok `an id of 64 bits hides one instance` & == 1 ( vec_len [Scatter] . sc scatters ) == 2 ( scatter_len ( vec_at [Scatter] . sc scatters 0 ) ) )
    ( ok `…and what hangs under something unseen is not shown` ( near . . ( scatter_at ( vec_at [Scatter] . sc scatters 0 ) 0 ) t x 1.0 1.0e-6 ) )
}

@ usd_reviewed → v {
    // nine squares, three by three, of which nothing is made at the border
    : s nine `def Mesh "nine" { uniform token subdivisionScheme = "catmullClark"
int[] faceVertexCounts = [4, 4, 4, 4, 4, 4, 4, 4, 4]
int[] faceVertexIndices = [0, 1, 5, 4, 1, 2, 6, 5, 2, 3, 7, 6, 4, 5, 9, 8, 5, 6, 10, 9, 6, 7, 11, 10, 8, 9, 13, 12, 9, 10, 14, 13, 10, 11, 15, 14]
point3f[] points = [(0, 0, 0), (1, 0, 0), (2, 0, 0), (3, 0, 0), (0, 1, 0), (1, 1, 0), (2, 1, 0), (3, 1, 0), (0, 2, 0), (1, 2, 0), (2, 2, 0), (3, 2, 0), (0, 3, 0), (1, 3, 0), (2, 3, 0), (3, 3, 0)]
uniform token interpolateBoundary = "`
    : ( Vec Beside ) files ( no_files )
    : ~ i steps 0
    ~ <= steps 2 {
        : Box3 b0 . ( seen ( usd_of `open` ( string_data ( string_replace ( string_from `( metersPerUnit = 1 )\nWHATnone"\n}\n` ) `WHAT` nine ) ) files steps ) -1 0.0 ) box
        ( ok `with no border made, the squares at the border are not shown` & ( near3 . b0 lo ( v3 1.0 1.0 0.0 ) 1.0e-6 ) ( near3 . b0 hi ( v3 2.0 2.0 0.0 ) 1.0e-6 ) )
        : Box3 b1 . ( seen ( usd_of `held` ( string_data ( string_replace ( string_from `( metersPerUnit = 1 )\nWHATedgeAndCorner"\n}\n` ) `WHAT` nine ) ) files steps ) -1 0.0 ) box
        ( ok `…and with corners held all are` & ( near3 . b1 lo ( v3_zero ) 1.0e-6 ) ( near3 . b1 hi ( v3 3.0 3.0 0.0 ) 1.0e-6 ) )
        = steps + steps 1
    }
    // a shade that is a picture's number times 0 and 1 more
    ( put_grey files `black.png` 1 1 \ i x i y → i { ^ 0 } )
    : ~ String t ( string_from `( metersPerUnit = 1 )
def Material "Shade" { token outputs:surface.connect = <S.outputs:surface>
def Shader "S" { uniform token info:id = "UsdPreviewSurface"
float inputs:occlusion.connect = <../D.outputs:r>
}
def Shader "D" { uniform token info:id = "UsdUVTexture"
asset inputs:file = @black.png@
token inputs:sourceColorSpace = "raw"
float4 inputs:scale = (0, 1, 1, 1)
float4 inputs:bias = (1, 0, 0, 0)
float2 inputs:st.connect = <../Read.outputs:result>
}
def Shader "Read" { uniform token info:id = "UsdPrimvarReader_float2"
string inputs:varname = "st"
}
}
def Mesh "m" { rel material:binding = </Shade>
uniform token subdivisionScheme = "none"
` )
    ( string_push_str t QUADS ) ( string_push_str t `}\n` )
    : Scene shade ( usd_of `shade` ( string_data t ) files 0 )
    ( ok `what is added to a shade's numbers is seen` == 255 ( pixel shade . . ( material_of shade `m` 0 ) occ_tex tex 0 0 0 ) )
    // one of a crowd that a blend shape bends
    : ~ String bent ( string_from `( metersPerUnit = 1 )
def PointInstancer "crowd" { rel prototypes = [</crowd/p>]
int[] protoIndices = [0, 0]
point3f[] positions = [(0, 0, 0), (9, 0, 0)]
def SkelRoot "p" {
def SkelAnimation "a" { uniform token[] blendShapes = ["up"]
float[] blendShapeWeights = [1]
}
def Skeleton "sk" { uniform token[] joints = []
rel skel:animationSource = </crowd/p/a>
}
def Mesh "m" { uniform token subdivisionScheme = "none"
uniform bool doubleSided = 1
rel material:binding = </Paint>
uniform token[] skel:blendShapes = ["up"]
rel skel:blendShapeTargets = </crowd/p/m/up>
rel skel:skeleton = </crowd/p/sk>
` )
    ( string_push_str bent QUADS )
    ( string_push_str bent `def BlendShape "up" { uniform vector3f[] offsets = [(0, 0, 5)]\nuniform int[] pointIndices = [0]\n}\n}\n}\n}
def PointInstancer "more" { rel prototypes = [</crowd/p>]
int[] protoIndices = [0]
point3f[] positions = [(0, 9, 0)]
}
def Material "Paint" { token outputs:surface.connect = <S.outputs:surface>
def Shader "S" { uniform token info:id = "UsdPreviewSurface"
}
}
def Mesh "single" { rel material:binding = </Paint>
uniform token subdivisionScheme = "none"
` )
    ( string_push_str bent QUADS )
    ( string_push_str bent `}\n` )
    : Scene crowd ( usd_of `bent` ( string_data bent ) files 0 )
    : ~ f much 0.0
    ~ c . crowd scatters { ~ x . ( vec_at [Mesh] . crowd meshes . c mesh ) weights { = much + much x } }
    ( ok `one of a crowd is bent as its first is` & == 2 ( vec_len [Scatter] . crowd scatters ) ( near much 2.0 1.0e-6 ) )
    ? == 2 ( vec_len [Scatter] . crowd scatters ) {
        : i m0 . ( vec_at [Scatter] . crowd scatters 0 ) mesh
        ( ok `…and one mesh does for two crowds` == m0 . ( vec_at [Scatter] . crowd scatters 1 ) mesh )
        : i mat . ( vec_at [Part] . ( vec_at [Mesh] . crowd meshes m0 ) parts 0 ) material
        ( ok `…that shows both its sides, as told` . ( vec_at [Material] . crowd materials mat ) two_sided )
        ( ok `…while what wears the same paint shows one` ! . ( material_of crowd `single` 0 ) two_sided )
    } {}
    // a chequered cover that lies askew over a plain colour
    ( put_grey files `plain.png` 2 2 \ i x i y → i { ^ 200 } )
    ( put_grey files `chess.png` 2 2 \ i x i y → i { ^ * 255 & + x y 1 } )
    : ~ String askew ( string_from `( metersPerUnit = 1 )
def Material "Net" { token outputs:surface.connect = <S.outputs:surface>
def Shader "S" { uniform token info:id = "UsdPreviewSurface"
color3f inputs:diffuseColor.connect = <../C.outputs:rgb>
float inputs:opacity.connect = <../O.outputs:r>
}
def Shader "C" { uniform token info:id = "UsdUVTexture"
asset inputs:file = @plain.png@
token inputs:sourceColorSpace = "raw"
token inputs:wrapS = "repeat"
token inputs:wrapT = "repeat"
float2 inputs:st.connect = <../Read.outputs:result>
}
def Shader "O" { uniform token info:id = "UsdUVTexture"
asset inputs:file = @chess.png@
token inputs:sourceColorSpace = "raw"
token inputs:wrapS = "repeat"
token inputs:wrapT = "repeat"
float2 inputs:st.connect = <../Turn.outputs:result>
}
def Shader "Turn" { uniform token info:id = "UsdTransform2d"
float2 inputs:in.connect = <../Read.outputs:result>
float inputs:rotation = 45
float2 inputs:scale = (1.4142135623730951, 1.4142135623730951)
float2 inputs:translation = (0.125, 0.125)
}
def Shader "Read" { uniform token info:id = "UsdPrimvarReader_float2"
string inputs:varname = "st"
}
}
def Mesh "m" { rel material:binding = </Net>
uniform token subdivisionScheme = "none"
` )
    ( string_push_str askew QUADS ) ( string_push_str askew `}\n` )
    : Scene net ( usd_of `net` ( string_data askew ) files 0 )
    : i nt . . ( material_of net `m` 0 ) base_tex tex
    ? >= nt 0 {
        : Image im . ( vec_at [Texture] . net textures nt ) img
        : ~ i clear 0
        : ~ i full 0
        : ~ i q 0
        ~ < q * . im width . im height {
            : i a ( pixel net nt % q . im width / q . im width 3 )
            ? == a 0 { = clear + clear 1 } {}
            ? == a 255 { = full + full 1 } {}
            = q + q 1
        }
        ( ok `a cover that lies askew keeps its holes` & > clear 0 > full 0 )
    } { ( ok `a cover that lies askew keeps its holes` F ) }
    // two motions of one node: the later one is what a pose shows
    : ~ Scene two ( scene_new `two` )
    : i it ( scene_put two `it` ( mesh_at ( scene_mesh two ( mesh_of_part `it` ( shape_box ( v3_all 1.0 ) ) -1 ) ) ) ( v3_zero ) )
    : Anim an @ Anim { ( string_from `an` ) ( vec_new [Motion] ) }
    : ~ i k 1
    ~ < k 3 {
        : Motion m @ Motion { it @ Moves { Place } @ Between { Linear } ( vec_new [f] ) ( vec_new [f] ) }
        ( vec_push [f] . m times 0.0 ) ( vec_push [f] . m times 1.0 )
        : ~ i j 0
        ~ < j 2 { ( vec_push [f] . m values # f k ) ( vec_push [f] . m values 0.0 ) ( vec_push [f] . m values 0.0 ) = j + j 1 }
        ( vec_push [Motion] . an motions m )
        = k + k 1
    }
    : i _a ( scene_anim two an )
    ( ok `of two motions the later one is written` & ( near . . . ( seen two 0 0.5 ) box hi x 2.5 1.0e-6 ) ( near . . . ( seen ( again two `two motions` ) 0 0.5 ) box hi x 2.5 1.0e-5 ) )
}

@ usd_looks → v {
    : ( Vec Beside ) files ( no_files )
    ( put_grey files `ramp.png` 4 1 \ i x i y → i { ^ * 10 + x 1 } )
    : s read `def Shader "Read" { uniform token info:id = "UsdPrimvarReader_float2"\nstring inputs:varname = "st"\n}\n`
    : ~ String t ( string_from `( metersPerUnit = 1 )
def Material "Packed" { token outputs:surface.connect = <Surface.outputs:surface>
def Shader "Surface" { uniform token info:id = "UsdPreviewSurface"
float inputs:roughness.connect = <../R.outputs:r>
float inputs:metallic.connect = <../M.outputs:r>
float inputs:opacity.connect = <../O.outputs:r>
}
def Shader "R" { uniform token info:id = "UsdUVTexture"
asset inputs:file = @ramp.png@
float2 inputs:st.connect = <../Read.outputs:result>
}
def Shader "M" { uniform token info:id = "UsdUVTexture"
asset inputs:file = @ramp.png@
float2 inputs:st.connect = <../Twice.outputs:result>
}
def Shader "O" { uniform token info:id = "UsdUVTexture"
asset inputs:file = @nowhere.png@
float4 inputs:fallback = (0.5, 0, 0, 1)
}
def Shader "Twice" { uniform token info:id = "UsdTransform2d"
float2 inputs:in.connect = <../Read.outputs:result>
float2 inputs:scale = (2, 1)
}
` )
    ( string_push_str t read )
    ( string_push_str t `}\ndef Mesh "m" { rel material:binding = </Packed>\nuniform token subdivisionScheme = "none"\n` )
    ( string_push_str t QUADS ) ( string_push_str t `}\n` )
    : Scene sc ( usd_of `looks` ( string_data t ) files 0 )
    : Material m ( material_of sc `m` 0 )
    ( ok `USD: two pictures of two sizes in one` & & == 8 . . ( vec_at [Texture] . sc textures . . m mr_tex tex ) img width == 40 ( pixel sc . . m mr_tex tex 7 0 1 ) == 10 ( pixel sc . . m mr_tex tex 4 0 2 ) )
    ( ok `…and one that is not there is told, and replaced` & ( tells_missing sc `nowhere.png` ) ( near . m alpha 0.5 1.0e-9 ) )
}

// ── USD: written ──

// The scene written, and read again.
@ again Scene sc s what → Scene {
    ?? ( usdz_bytes sc ) {
        T z → { ^ ( mended ( usd_read_steps ( slice_from_vec [u] z ) ( around_none ) 0 ) what ) }
        F why → { ( ok ( nurl_str_cat3 what `: ` ( string_data why ) ) F ) ^ ( scene_new `` ) }
    }
}

// Nodes 0 … n - 1, each under the one before (`flat`: all under the first).
@ many_nodes i n b flat → Scene {
    : ~ Scene sc ( scene_new `many` )
    : i m ( scene_mesh sc ( mesh_of_part `box` ( shape_box ( v3_all 1.0 ) ) -1 ) )
    : ~ i k 0
    ~ < k n {
        : ~ SceneNode x ( scene_node_new ( string_data ( string_from_int k ) ) ? flat ? == k 0 -1 0 - k 1 ( nothing ) )
        ? == k - n 1 { = . x mesh m } {}
        : i _n ( scene_node sc x )
        = k + k 1
    }
    ^ sc
}

@ string_from_int i k → String { : ~ String o ( string_from `n` ) ( string_push_int o k ) ^ o }

@ written → v {
    ( ok `USD: nodes deeper than are written` ?? ( usda_write ( many_nodes 302 F ) `textures/` ) { T _ → F F why → ( string_contains why `300` ) } )
    : Scene deep ( again ( many_nodes 301 F ) `301 nodes deep` )
    ( ok `…and as deep as are` == 12 . ( seen deep -1 0.0 ) n )
    : Scene wide ( again ( many_nodes 3000 T ) `3000 nodes beside each other` )
    : ~ b order >= ( vec_len [SceneNode] . wide nodes ) 3001
    : ~ i k 0
    ~ & order < k 3000 {
        // (the first is the stage's own)
        = order != 0 ( nurl_str_eq ( string_data . ( vec_at [SceneNode] . wide nodes + k 1 ) name ) ( string_data ( string_from_int k ) ) )
        = k + k 1
    }
    ( ok `nodes keep their order` order )
    // four shapes that step: numbers, no rotation
    : ~ Scene sc ( scene_new `steps` )
    : ~ Part p ( shape_box ( v3_all 1.0 ) )
    = k 0
    ~ < k 4 { ( vec_push [Morph] . p morphs @ Morph { ( string_from_int k ) ( vec_zeroed [f32] ( vec_len [f32] . p pos ) ) ( vec_new [f32] ) } ) = k + k 1 }
    ( put3 . ( vec_at [Morph] . p morphs 1 ) pos 0 ( v3 0.0 0.0 5.0 ) )
    : i node ( scene_node sc ( scene_node_new `it` -1 ( mesh_at ( scene_mesh sc ( mesh_of_part `box` p -1 ) ) ) ) )
    : ( Vec Motion ) ms ( vec_new [Motion] )
    : ( Vec f ) tm ( vec_new [f] )
    ( vec_push [f] tm 0.0 ) ( vec_push [f] tm 1.0 )
    : ( Vec f ) v ( vec_new [f] )
    = k 0
    ~ < k 8 { ( vec_push [f] v ? < k 4 0.0 ? < k 6 1.0 0.0 ) = k + k 1 }
    ( vec_push [Motion] ms @ Motion { node @ Moves { Shape } @ Between { Step } tm v } )
    : i _a ( scene_anim sc @ Anim { ( string_from `a` ) ms } )
    ?? ( usda_write sc `textures/` ) {
        T text → { ( ok `the weights of four shapes are no rotation` & ( string_contains text `: [1, 1, 0, 0]` ) ( string_contains text `: [0, 0, 0, 0]` ) ) }
        F why → { ( ok ( string_data why ) F ) }
    }
    ( written_colours )
    ( written_arc )
    ( written_cloud )
    ( written_crowd )
}

@ written_colours → v {
    : ~ Scene sc ( scene_new `colours` )
    : ~ Material red ( material_new `red` ( v3 1.0 0.5 0.25 ) 0.0 0.5 )
    : ~ Material glass ( material_new `glass` ( v3_all 1.0 ) 0.0 0.5 )
    = . glass mode @ AlphaMode { Blend }
    = . glass alpha 0.5
    : i m0 ( scene_material sc red )
    : i m1 ( scene_material sc glass )
    : ~ i k 0
    ~ < k 3 {
        : ~ Part p ( shape_box ( v3_all 1.0 ) )
        ? < k 2 { : ~ i j 0 ~ < j * 4 ( part_vertices p ) { ( vec_push [f32] . p col # f32 0.5 ) = j + j 1 } } {}
        : i _n ( scene_node sc ( scene_node_new ( string_data ( string_from_int k ) ) -1 ( mesh_at ( scene_mesh sc ( mesh_of_part `box` p ? == k 1 m1 m0 ) ) ) ) )
        = k + k 1
    }
    : Scene b0 ( again sc `colours` )
    : i first ( _first_shown b0 `n0` )
    : i second ( _first_shown b0 `n1` )
    : i third ( _first_shown b0 `n2` )
    : V3 c0 ( shown_colour b0 first )
    ( ok `a mesh's colours times its material's` ( near3 c0 ( v3 0.5 0.25 0.125 ) 1.0e-6 ) )
    ( ok `…and how much is there` & ( near ( shown_alpha b0 second ) 0.25 1.0e-6 ) ( near ( shown_alpha b0 third ) 1.0 1.0e-6 ) )
    ( ok `…while a mesh without keeps the material` ( near3 ( shown_colour b0 third ) ( v3 1.0 0.5 0.25 ) 1.0e-6 ) )
}

// The first node at or below the one of that name that shows a mesh.
@ _first_shown Scene sc s name → i {
    : ~ i k ( scene_find sc name )
    ~ & >= k 0 < k ( vec_len [SceneNode] . sc nodes ) { ? >= . ( vec_at [SceneNode] . sc nodes k ) mesh 0 { ^ k } {} = k + k 1 }
    ^ -1
}

@ __first_part Scene sc i node → Part { ^ ? < node 0 ( part_new -1 ) ( vec_at [Part] . ( vec_at [Mesh] . sc meshes . ( vec_at [SceneNode] . sc nodes node ) mesh ) parts 0 ) }

@ shown_colour Scene sc i node → V3 {
    : Part p ( __first_part sc node )
    : V3 base ?? ( vec_get [Material] . sc materials . p material ) { T m → . m base F → ( v3_zero ) }
    ^ ? < ( vec_len [f32] . p col ) 4 base ( v3_mul base @ V3 { # f ( vec_at [f32] . p col 0 ) # f ( vec_at [f32] . p col 1 ) # f ( vec_at [f32] . p col 2 ) } )
}

// (nothing of an opaque material is missing)
@ shown_alpha Scene sc i node → f {
    : Part p ( __first_part sc node )
    ^ ?? ( vec_get [Material] . sc materials . p material ) {
        T m → ? ( is_opaque m ) 1.0 * . m alpha ? < ( vec_len [f32] . p col ) 4 1.0 # f ( vec_at [f32] . p col 3 )
        F → 0.0
    }
}

@ written_cloud → v {
    : ~ Scene sc ( scene_new `cloud` )
    : ~ Part p ( part_new -1 )
    ( push3 . p pos ( v3 1.0 2.0 3.0 ) ) ( push3 . p pos ( v3 4.0 5.0 6.0 ) )
    : ~ i k 0
    ~ < k 8 { ( vec_push [f32] . p col # f32 * 0.125 # f k ) = k + k 1 }
    : i m ( scene_mesh sc ( mesh_of_part `dots` p -1 ) )
    : i _n ( scene_node sc ( scene_node_new `n0` -1 ( mesh_at m ) ) )
    : Scene b0 ( again sc `a cloud` )
    : Part q ( __first_part b0 ( _first_shown b0 `n0` ) )
    ( ok `points without faces are written, and read` & & == 2 ( part_vertices q ) == 0 ( part_triangles q ) ( near3 ( at3 . q pos 1 ) ( v3 4.0 5.0 6.0 ) 1.0e-6 ) )
    ( ok `…in their colours` & == 8 ( vec_len [f32] . q col ) == # f ( vec_at [f32] . q col 7 ) 0.875 )
}

@ written_crowd → v {
    // two of a mesh whose one shape is half there
    : ~ Scene sc ( scene_new `crowd` )
    : ~ Part p ( shape_box ( v3_all 1.0 ) )
    : ( Vec f32 ) up ( vec_new [f32] )
    : ~ i k 0
    ~ < k ( part_vertices p ) { ( push3 up ( v3 0.0 4.0 0.0 ) ) = k + k 1 }
    ( vec_push [Morph] . p morphs @ Morph { ( string_from `up` ) up ( vec_new [f32] ) } )
    : ~ Mesh m ( mesh_of_part `box` p -1 )
    ( vec_push [f] . m weights 0.5 )
    : ~ Scatter c ( scatter_new `two` ( scene_mesh sc m ) )
    ( scatter_push c ( aff_move ( v3 0.0 0.0 0.0 ) ) )
    ( scatter_push c ( aff_move ( v3 3.0 0.0 0.0 ) ) )
    : i _s ( scene_scatter sc c )
    : Seen x ( seen ( again sc `a crowd` ) -1 0.0 )
    ( ok `a crowd of a bent mesh is written bent` & == 24 . x n & ( near3 . . x box lo ( v3 -0.5 1.5 -0.5 ) 1.0e-6 ) ( near3 . . x box hi ( v3 3.5 2.5 0.5 ) 1.0e-6 ) )
}

@ written_arc → v {
    // a joint a metre out on an arm that is no joint and turns a quarter in a second
    : ~ Scene sc ( scene_new `arc` )
    : i arm ( scene_node sc ( scene_node_new `arm` -1 ( nothing ) ) )
    : ~ SceneNode hand ( scene_node_new `hand` arm ( nothing ) )
    = . hand t ( v3 1.0 0.0 0.0 )
    : i joint ( scene_node sc hand )
    : ~ Part p ( shape_box ( v3_all 0.1 ) )
    : ~ i k 0
    ~ < k * 4 ( part_vertices p ) { ( vec_push [i32] . p joints # i32 0 ) ( vec_push [f32] . p weights ? == 0 % k 4 # f32 1.0 # f32 0.0 ) = k + k 1 }
    : ( Vec i ) joints ( vec_new [i] )
    ( vec_push [i] joints joint )
    : ~ SceneNode skin ( scene_node_new `skin` -1 ( mesh_at ( scene_mesh sc ( mesh_of_part `box` p -1 ) ) ) )
    = . skin skin ( scene_skin sc @ Skin { ( string_from `skin` ) joints ( vec_new [f32] ) -1 } )
    : i _s ( scene_node sc skin )
    : ( Vec Motion ) ms ( vec_new [Motion] )
    : ( Vec f ) tm ( vec_new [f] )
    ( vec_push [f] tm 0.0 ) ( vec_push [f] tm 1.0 )
    : ( Vec f ) v ( vec_new [f] )
    : Quat q ( quat_axis ( v3 0.0 0.0 1.0 ) 1.5707963267948966 )
    ( vec_push [f] v 0.0 ) ( vec_push [f] v 0.0 ) ( vec_push [f] v 0.0 ) ( vec_push [f] v 1.0 )
    ( vec_push [f] v . q x ) ( vec_push [f] v . q y ) ( vec_push [f] v . q z ) ( vec_push [f] v . q w )
    ( vec_push [Motion] ms @ Motion { arm @ Moves { Turn } @ Between { Linear } tm v } )
    : i _a ( scene_anim sc @ Anim { ( string_from `a` ) ms } )
    : Scene b0 ( again sc `an arc` )
    : ~ f worst 0.0
    = k 0
    ~ < k 21 {
        : f x / # f k 20.0
        = worst ( f_max worst ( v3_dist ( box3_mid . ( seen sc 0 x ) box ) ( box3_mid . ( seen b0 0 x ) box ) ) )
        = k + k 1
    }
    ( ok `a joint carried round keeps to its arc` < worst 1.0e-3 )
}

// ── what is rare ──

@ layered s what s below s above → Quat {
    : ~ String o ( string_from `Model: 100, "Model::it", "Null" {\n}\nAnimationStack: 500, "AnimStack::take", "" {\nProperties70:  {\nP: "LocalStop", "KTime", "", "A", 46186158000\n}\n}\nAnimationLayer: 501, "AnimLayer::base", "" {\n}\nAnimationLayer: 502, "AnimLayer::a", "" {\nProperties70:  {\n` )
    ( string_push_str o below )
    ( string_push_str o `}\n}\nAnimationLayer: 503, "AnimLayer::b", "" {\nProperties70:  {\n` )
    ( string_push_str o above )
    ( string_push_str o `}\n}\nAnimationCurveNode: 510, "AnimCurveNode::R", "" {\n}\nAnimationCurveNode: 511, "AnimCurveNode::R", "" {\nProperties70:  {\nP: "d|X", "Number", "", "A", 90\n}\n}\nAnimationCurveNode: 512, "AnimCurveNode::R", "" {\nProperties70:  {\nP: "d|Y", "Number", "", "A", 90\n}\n}\n` )
    : Scene sc ( fbx_of what ( string_data o ) `C: "OO", 100, 0\nC: "OO", 501, 500\nC: "OO", 502, 500\nC: "OO", 503, 500\nC: "OO", 510, 501\nC: "OO", 511, 502\nC: "OO", 512, 503\nC: "OP", 510, 100, "Lcl Rotation"\nC: "OP", 511, 100, "Lcl Rotation"\nC: "OP", 512, 100, "Lcl Rotation"\n` ( no_files ) )
    ^ . ( aff_split ( world sc `it` 0 0.5 ) ) r
}

@ fbx_edges → v {
    : V3 up ( v3 0.0 1.0 0.0 )
    : s by_channel `P: "RotationAccumulationMode", "enum", "", "", 1\n`
    ( ok `angles that a layer adds are added to angles, whatever is below` ( near3 ( quat_rotate ( layered `a layer of angles over one of turns` `` by_channel ) up ) ( v3 1.0 0.0 0.0 ) 1.0e-6 ) )
    ( ok `…and turns are put after turns` ( near3 ( quat_rotate ( layered `two layers of turns` `` `` ) up ) ( v3 0.0 0.0 1.0 ) 1.0e-6 ) )
    // the angles of a turn, in every order, those that hide an axis among them
    : ~ b same T
    : ~ i order 0
    ~ < order 6 {
        : ~ i k 0
        ~ < k 125 {
            : V3 deg ( v3 * 90.0 # f - % k 5 2 + * 45.0 # f - % / k 5 5 2 ? == 0 % k 2 0.0 3.0 * 71.0 # f - / k 25 2 )
            : Quat q ( quat_euler deg order )
            : Quat r ( quat_euler ( quat_degrees q order ) order )
            ? > ( float_abs ( quat_dot q r ) ) 0.99999999 {} { = same F }
            = k + k 1
        }
        = order + order 1
    }
    ( ok `a turn is told in angles, and they make it again` same )
    // one curve that moves 600 models in 600 layers
    : ~ String o ( string_from `AnimationStack: 500, "AnimStack::take", "" {\n}\nAnimationCurveNode: 510, "AnimCurveNode::T", "" {\n}\n` )
    : ~ String c ( string_new )
    : ~ i k 0
    ~ < k 600 {
        ( string_push_str o `Model: ` ) ( string_push_int o + 1000 k ) ( string_push_str o `, "Model::m", "Null" {\n}\nAnimationLayer: ` ) ( string_push_int o + 2000 k ) ( string_push_str o `, "AnimLayer::l", "" {\n}\n` )
        ( string_push_str c `C: "OO", ` ) ( string_push_int c + 1000 k ) ( string_push_str c `, 0\nC: "OO", ` ) ( string_push_int c + 2000 k ) ( string_push_str c `, 500\nC: "OO", 510, ` ) ( string_push_int c + 2000 k )
        ( string_push_str c `\nC: "OP", 510, ` ) ( string_push_int c + 1000 k ) ( string_push_str c `, "Lcl Translation"\n` )
        = k + k 1
    }
    : String t ( fbx_text ( string_data o ) ( string_data c ) )
    ( ok `FBX: one curve for all models in all layers` ?? ( fbx_read ( string_bytes t ) ( around_none ) ) { T _ → F F why → ( string_contains why `shared` ) } )
    // one triangle that wears the last of six materials
    = o ( string_from TRIANGLE )
    ( string_push_str o `LayerElementMaterial: 0 {\nMappingInformationType: "AllSame"\nReferenceInformationType: "IndexToDirect"\nMaterials: *1 {\na: 5\n}\n}\n}\nModel: 100, "Model::it", "Mesh" {\n}\n` )
    = c ( string_from `C: "OO", 100, 0\nC: "OO", 10, 100\n` )
    = k 0
    ~ < k 6 {
        ( string_push_str o `Material: ` ) ( string_push_int o + 30 k ) ( string_push_str o `, "Material::m` ) ( string_push_int o k ) ( string_push_str o `", "" {\n}\n` )
        ( string_push_str c `C: "OO", ` ) ( string_push_int c + 30 k ) ( string_push_str c `, 100\n` )
        = k + k 1
    }
    : Scene sc ( fbx_of `more materials than faces` ( string_data o ) ( string_data c ) ( no_files ) )
    ( ok `a face keeps its material, though there are more of those than faces` & == 1 ( part_triangles ( part_of sc `it` 0 ) ) ( string_contains . ( material_of sc `it` 0 ) name `m5` ) )
}

@ usd_crowds → v {
    // one million points held the same way by a hundred thousand joints
    : ~ String t ( string_from `( metersPerUnit = 1 )\ndef Points "dust" ( prepend apiSchemas = ["SkelBindingAPI"] ) { point3f[] points = [(0, 0, 0)` )
    : ~ i k 1
    ~ < k 100000 { ( string_push_str t `, (0, 0, 0)` ) = k + k 1 }
    ( string_push_str t `]\nint[] primvars:skel:jointIndices = [0` )
    = k 1
    ~ < k 100000 { ( string_push_str t `, 0` ) = k + k 1 }
    ( string_push_str t `] ( interpolation = "constant" )\nfloat[] primvars:skel:jointWeights = [0` )
    = k 1
    ~ < k 100000 { ( string_push_str t `, 0` ) = k + k 1 }
    ( string_push_str t `] ( interpolation = "constant" )\n}\ndef PointInstancer "many" { rel prototypes = [</p0>` )
    = k 1
    ~ < k 10000 { ( string_push_str t `, </p` ) ( string_push_int t k ) ( string_push_str t `>` ) = k + k 1 }
    ( string_push_str t `]\nint[] protoIndices = [7, 9999, 7, 10000, -1` )
    = k 5
    ~ < k 100000 { ( string_push_str t `, 10000` ) = k + k 1 }
    ( string_push_str t `]\npoint3f[] positions = [(0, 0, 0), (1, 0, 0), (2, 0, 0)` )
    = k 3
    ~ < k 100000 { ( string_push_str t `, (0, 0, 0)` ) = k + k 1 }
    ( string_push_str t `]\n}\ndef Cube "p7" {}\ndef Cube "p9999" {}\n` )
    : Scene sc ( usd_of `very many` ( string_data t ) ( no_files ) 0 )
    ( ok `100,000 points by 100,000 joints that are all of them alike` == 100000 ( part_vertices ( part_of sc `dust` 0 ) ) )
    : ~ i n 0
    ~ s0 . sc scatters { = n + n ( scatter_len s0 ) }
    ( ok `10,000 prototypes: each instance is of its own` & & == n 3 == 2 ( vec_len [Scatter] . sc scatters ) ( near . . ( scatter_at ( vec_at [Scatter] . sc scatters 0 ) 1 ) t x 2.0 1.0e-6 ) )
}

// A chain of n joints one above the other, and a mesh on the last of them.
@ long_chain i n → Scene {
    : ~ Scene sc ( scene_new `chain` )
    : ( Vec i ) joints ( vec_new [i] )
    : ( Vec f32 ) bind ( vec_new [f32] )
    : ~ i k 0
    ~ < k n {
        : ~ SceneNode x ( scene_node_new ( string_data ( string_from_int k ) ) - k 1 ( nothing ) )
        = . x t ( v3 0.0 ? == k 0 5.0 0.0 0.0 )
        ( vec_push [i] joints ( scene_node sc x ) )
        ( push3 bind ( v3 1.0 0.0 0.0 ) ) ( push3 bind ( v3 0.0 1.0 0.0 ) ) ( push3 bind ( v3 0.0 0.0 1.0 ) ) ( push3 bind ( v3_zero ) )
        = k + k 1
    }
    : ~ Part p ( shape_box ( v3_all 1.0 ) )
    = k 0
    ~ < k * 4 ( part_vertices p ) { ( vec_push [i32] . p joints # i32 - n 1 ) ( vec_push [f32] . p weights # f32 ? == 0 % k 4 1.0 0.0 ) = k + k 1 }
    : i skin ( scene_skin sc @ Skin { ( string_from `s` ) joints bind 0 } )
    : ~ SceneNode w ( scene_node_new `worn` -1 ( mesh_at ( scene_mesh sc ( mesh_of_part `worn` p -1 ) ) ) )
    = . w skin skin
    : i _w ( scene_node sc w )
    ^ sc
}

// Is what follows `head`, up to a bracket, a list of ones?
@ all_ones String text s head → b {
    ?? ( string_index_of text head ) {
        T at → {
            : i from + at ( nurl_str_len head )
            : ~ i k from
            : ~ i ones 0
            ~ & < k ( string_len text ) != ( string_get text k ) 93 {
                : i c ( string_get text k )
                ? == c 49 { = ones + ones 1 } ? | == c 44 <= c 32 {} { ^ F }
                = k + k 1
            }
            ^ > ones 0
        }
        F → { ^ F }
    }
}

@ usd_told → v {
    : Scene back ( again ( long_chain 290 ) `290 joints` )
    : Box3 b0 . ( seen back -1 0.0 ) box
    ( ok `a chain of 290 joints is whole` & ( near . . b0 lo y 4.5 1.0e-5 ) ( near . . b0 hi y 5.5 1.0e-5 ) )
    // colours of a mesh whose material is partly there, and all of it is
    : ~ Scene sc ( scene_new `tint` )
    : ~ Material m ( material_new `m` ( v3_all 0.5 ) 0.0 0.5 )
    = . m mode @ AlphaMode { Mask }
    = . m cutoff 0.5
    : i mat ( scene_material sc m )
    : ~ Part p ( shape_box ( v3_all 1.0 ) )
    : ~ i k 0
    ~ < k * 4 ( part_vertices p ) { ( vec_push [f32] . p col # f32 1.0 ) = k + k 1 }
    : i _n ( scene_put sc `it` ( mesh_at ( scene_mesh sc ( mesh_of_part `it` p mat ) ) ) ( v3_zero ) )
    ?? ( usda_write sc `textures/` ) {
        T text → { ( ok `a mesh that says nothing of how much is there is all there` ? ( string_contains text `displayOpacity = [` ) ( all_ones text `displayOpacity = [` ) ( string_contains text `inputs:fallback = 1` ) ) }
        F why → { ( ok ( string_data why ) F ) }
    }
}

@ usd_edges → v {
    // what is added to a colour
    : ( Vec Beside ) files ( no_files )
    ( put_grey files `black.png` 1 1 \ i x i y → i { ^ 0 } )
    ( put_grey files `half.png` 1 1 \ i x i y → i { ^ 128 } )
    : s light `def Material "Light" { token outputs:surface.connect = <S.outputs:surface>
def Shader "S" { uniform token info:id = "UsdPreviewSurface"
color3f inputs:diffuseColor.connect = <../D.outputs:rgb>
color3f inputs:emissiveColor.connect = <../E.outputs:rgb>
}
def Shader "D" { uniform token info:id = "UsdUVTexture"
asset inputs:file = @black.png@
token inputs:sourceColorSpace = "raw"
float4 inputs:bias = (0.5, 0, 0, 0)
float2 inputs:st.connect = <../Read.outputs:result>
}
def Shader "E" { uniform token info:id = "UsdUVTexture"
asset inputs:file = @half.png@
token inputs:sourceColorSpace = "sRGB"
float4 inputs:scale = (4, 1, 1, 1)
float4 inputs:bias = (0, 0.25, 0, 0)
float2 inputs:st.connect = <../Read.outputs:result>
}
def Shader "Read" { uniform token info:id = "UsdPrimvarReader_float2"
string inputs:varname = "st"
}
}
`
    : ~ String t ( string_from `( metersPerUnit = 1 )\n` )
    ( string_push_str t light )
    ( string_push_str t `def Mesh "m" { rel material:binding = </Light>\nuniform token subdivisionScheme = "none"\n` )
    ( string_push_str t QUADS ) ( string_push_str t `}\n` )
    : Scene sc ( usd_of `bias` ( string_data t ) files 0 )
    : Material m ( material_of sc `m` 0 )
    ( ok `what is added to a picture's numbers is seen` & & == 128 ( pixel sc . . m base_tex tex 0 0 0 ) == 0 ( pixel sc . . m base_tex tex 0 0 1 ) ( near3 . m base ( v3_all 1.0 ) 1.0e-9 ) )
    // (128 is a light of 0.2159: 4 times it, and it and a quarter)
    : f r * . . m emit x ( srgb_to_linear / # f ( pixel sc . . m emit_tex tex 0 0 0 ) 255.0 )
    : f g * . . m emit y ( srgb_to_linear / # f ( pixel sc . . m emit_tex tex 0 0 1 ) 255.0 )
    ( ok `…as light, and once` & ( near r 0.8634 0.01 ) ( near g 0.4659 0.004 ) )
    // a material for times, seen from two; and what a mesh says after much else
    : ~ String far ( string_from `( metersPerUnit = 1
startTimeCode = 10 )
def Scope "paints" { def Material "M" { token outputs:surface.connect = <S.outputs:surface>
def Shader "S" { uniform token info:id = "UsdPreviewSurface"
float inputs:roughness.timeSamples = {0: 0.25, 10: 1}
}
} }
def "early" ( references = </paints> ) {}
def "late" ( references = </paints> (offset = 10) ) {}
def Mesh "a" { rel material:binding = </early/M>
` )
    ( string_push_str far QUADS )
    ( string_push_str far `}\ndef Mesh "b" { rel material:binding = </late/M>\n` )
    : ~ i k 0
    ~ < k 60 { ( string_push_str far `custom int more` ) ( string_push_int far k ) ( string_push_str far ` = 1\n` ) = k + k 1 }
    ( string_push_str far QUADS )
    ( string_push_str far `}\n` )
    : Scene when ( usd_of `a material for times` ( string_data far ) ( no_files ) 0 )
    ( ok `a material is what it is at the start, there where it is` & ( near . ( material_of when `a` 0 ) rough 1.0 1.0e-6 ) ( near . ( material_of when `b` 0 ) rough 0.25 1.0e-6 ) )
    ( ok `a mesh is found behind sixty other things it says` > ( part_triangles ( part_of when `b` 0 ) ) 0 )
    // one class, at two times and as two things
    : Scene twice ( usd_of `one mesh, two times` `( metersPerUnit = 1
startTimeCode = 5
endTimeCode = 20
timeCodesPerSecond = 1 )
def Mesh "moving" { int[] faceVertexCounts = [3]
int[] faceVertexIndices = [0, 1, 2]
point3f[] points.timeSamples = {0: [(0, 0, 0), (1, 0, 0), (0, 1, 0)], 10: [(0, 0, 4), (1, 0, 4), (0, 1, 4)]}
uniform token subdivisionScheme = "none"
}
def "now" ( references = </moving> ) {}
def "late" ( references = </moving> (offset = 10) ) {}
class "shape" { int[] faceVertexCounts = [3]
int[] faceVertexIndices = [0, 1, 2]
point3f[] points = [(0, 0, 0), (1, 0, 0), (0, 1, 0)]
uniform token subdivisionScheme = "none"
}
def Points "dots" ( inherits = </shape> ) {}
def Mesh "sheet" ( inherits = </shape> ) {}
` ( no_files ) 0 )
    ( ok `one mesh at two times is two` & ( near . . ( part_box ( part_of twice `now` 0 ) ) hi z 2.0 1.0e-6 ) ( near . . ( part_box ( part_of twice `late` 0 ) ) hi z 0.0 1.0e-6 ) )
    ( ok `…and at one time it is one` == . ( node_of twice `now` ) mesh . ( node_of twice `moving` ) mesh )
    ( ok `points and a mesh of one class are two things` & == 0 ( part_triangles ( part_of twice `dots` 0 ) ) == 1 ( part_triangles ( part_of twice `sheet` 0 ) ) )
}

// Layers and references deeper than are followed are said, not left out; and pictures that
// lie in a folder `textures`.
@ depths → v {
    : ( Vec Beside ) files ( vec_new [Beside] )
    : ~ i k 1
    ~ < k 70 {
        : ~ String t ( string_from `#usda 1.0\n( subLayers = [@l` )
        ( string_push_int t + k 1 ) ( string_push_str t `.usda@] )\n` )
        : ~ String n ( string_from `l` )
        ( string_push_int n k ) ( string_push_str n `.usda` )
        ( put_text files ( string_data n ) ( string_data t ) )
        = k + k 1
    }
    ( put_text files `l70.usda` `#usda 1.0\ndef Mesh "m" {}\n` )
    ( ok `USD: layers too deep in each other are said` ?? ( usd_read ( slice_of_str `#usda 1.0\n( subLayers = [@l1.usda@] )\n` ) ( beside files ) ) { T _ → F F why → ( string_contains why `64 deep` ) } )
    : ~ String chain ( string_from `#usda 1.0\n` )
    = k 0
    ~ < k 260 {
        ( string_push_str chain `class "c` ) ( string_push_int chain k ) ( string_push_str chain `" ( references = </c` ) ( string_push_int chain + k 1 ) ( string_push_str chain `> ) {}\n` )
        = k + k 1
    }
    ( string_push_str chain `class "c260" { def Mesh "m" {} }\ndef "seen" ( references = </c0> ) {}\n` )
    ( ok `USD: references too deep in each other are said` ?? ( usd_read ( string_bytes chain ) ( beside files ) ) { T _ → F F why → ( string_contains why `200 deep` ) } )
    ( put_text files `textures/leaf.png` `x` )
    ( ok `a picture by its bare name is found in textures` ?? ( tex_open ( beside files ) ( string_from `leaf.png` ) ) { T b → == 1 ( vec_len [u] b ) F → F } )
}

// A crowd of a thing that a skeleton holds, and shapes that differ where they are composed.
@ held → v {
    : ( Vec Beside ) files ( vec_new [Beside] )
    : s tri `uniform token subdivisionScheme = "none"\nint[] faceVertexCounts = [3]\nint[] faceVertexIndices = [0, 1, 2]\npoint3f[] points = [(0, 0, 0), (1, 0, 0), (0, 1, 0)]\n`
    : ~ String t ( string_from `( metersPerUnit = 1 )
def PointInstancer "crowd" { rel prototypes = [</crowd/p>]
int[] protoIndices = [0, 0]
point3f[] positions = [(0, 0, 0), (9, 0, 0)]
def SkelRoot "p" {
def Skeleton "sk" { uniform token[] joints = ["j"]
uniform matrix4d[] bindTransforms = [((1, 0, 0, 0), (0, 1, 0, 0), (0, 0, 1, 0), (0, 0, 0, 1))]
uniform matrix4d[] restTransforms = [((1, 0, 0, 0), (0, 1, 0, 0), (0, 0, 1, 0), (0, 0, 7, 1))]
}
def Mesh "m" ( prepend apiSchemas = ["SkelBindingAPI"] ) { rel skel:skeleton = </crowd/p/sk>
int[] primvars:skel:jointIndices = [0] ( interpolation = "constant"
elementSize = 1 )
float[] primvars:skel:jointWeights = [1] ( interpolation = "constant"
elementSize = 1 )
` )
    ( string_push_str t tri ) ( string_push_str t `} } }\n` )
    : Scene crowd ( usd_of `held` ( string_data t ) files 0 )
    : Seen all ( seen_all crowd -1 0.0 )
    ( ok `USD: one of a crowd stands as its skeleton holds it` & ( near . . . all box lo z 7.0 1.0e-6 ) ( near . . . all box hi z 7.0 1.0e-6 ) )
    ( ok `…and the skeleton is gone with the prototype` == 0 ( vec_len [Skin] . crowd skins ) )
    : ~ String u ( string_from `( metersPerUnit = 1 )
class SkelRoot "Proto" {
def SkelAnimation "a" { uniform token[] blendShapes = ["up"]
float[] blendShapeWeights = [1]
}
def Skeleton "sk" { uniform token[] joints = []
rel skel:animationSource = </Proto/a>
}
def BlendShape "B" { uniform vector3f[] offsets = [(0, 0, 5)]
uniform int[] pointIndices = [0]
}
def Mesh "m" { uniform token[] skel:blendShapes = ["up"]
rel skel:blendShapeTargets = </Proto/B>
rel skel:skeleton = </Proto/sk>
` )
    ( string_push_str u tri )
    ( string_push_str u `} }\ndef "A" ( references = </Proto> ) {}\ndef "C" ( references = </Proto> ) { over "B" { uniform vector3f[] offsets = [(0, 0, 50)] } }\n` )
    : Scene two ( usd_of `two` ( string_data u ) files 0 )
    : ~ f most 0.0
    : ~ f least 1.0e9
    ~ m . two meshes { ~ p . m parts { ~ o . p morphs { ~ x . o pos { ? > x 0.0 { = most ( f_max most # f x ) = least ( f_min least # f x ) } {} } } } }
    ( ok `USD: a shape that is another one there makes another mesh` & ( near most 50.0 1.0e-6 ) ( near least 5.0 1.0e-6 ) )
}

@ main → i {
    ( depths )
    ( held )
    ( fbx_nodes `tests/fixtures/nodes_7400.fbx` )
    ( fbx_nodes `tests/fixtures/nodes_7700.fbx` )
    ( fbx_nodes `tests/fixtures/nodes_ascii.fbx` )
    ( fbx_skin `tests/fixtures/skin_7400.fbx` )
    ( fbx_skin `tests/fixtures/skin_ascii.fbx` )
    ( usd_main )
    : Scene _c ( usd_scene `tests/fixtures/usd/flat_08.usdc` )
    ( smooth )
    ( damaged )
    ( fbx_layers )
    ( fbx_constant )
    ( fbx_too_many )
    ( fbx_shape_normals )
    ( fbx_materials )
    ( fbx_sets )
    ( pictures )
    ( usd_layers )
    ( usd_long_lists )
    ( usd_times )
    ( usd_meshes )
    ( usd_surfaces )
    ( usd_heaps )
    ( usd_clouds )
    ( usd_instances )
    ( usd_looks )
    ( usd_reviewed )
    ( made_pictures )
    ( written )
    ( fbx_edges )
    ( usd_edges )
    ( usd_crowds )
    ( usd_told )
    ^ ? > g_fail 0 1 0
}
