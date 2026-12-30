// tests/fbx_usd_check.nu — the fixtures of tests/fixtures read back. The numbers
// for places, sizes and areas are those of independent readers: ufbx for FBX,
// OpenUSD's own library for USD.

$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/fs.nu`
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

@ seen Scene sc i anim f t → Seen {
    : ~ Seen s @ Seen { 0 ( box3_none ) ( v3_zero ) 0.0 }
    : Pose p ( pose_at sc anim t )
    : ~ i k 0
    ~ < k ( vec_len [SceneNode] . sc nodes ) {
        : SceneNode n ( vec_at [SceneNode] . sc nodes k )
        : s name ( string_data . n name )
        ? & & >= . n mesh 0 ! ( vec_at [b] . p hidden k ) & == 0 ( nurl_str_eq name `Ball` ) == 0 ( nurl_str_eq name `Post` ) {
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

@ stands s what Scene sc i anim f t i n V3 lo V3 hi V3 mid f eps → v {
    : Seen x ( seen sc anim t )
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
    ( stands `the whole chain of a transform, at rest` sc -1 0.0 12 ( v3 -1.027241 1.395178 2.475876 ) ( v3 1.754071 3.755178 4.199514 ) ( v3 0.363415 2.575178 3.337695 ) 1.0e-5 )
    ( stands `…and its scale moving` sc 0 1.6 12 ( v3 -1.388007 0.772518 2.275847 ) ( v3 2.189945 4.507470 4.455708 ) ( v3 0.400969 2.639994 3.365777 ) 1.0e-4 )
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
    ( stands `a skin and a blend shape in inches, +Z up` sc -1 0.0 20 ( v3 -0.0254 0.0 -0.0127 ) ( v3 0.0254 0.0508 0.0127 ) ( v3 -0.000197 0.027588 0.000796 ) 1.0e-3 )
    ( stands `…bent` sc 0 1.6 20 ( v3 -0.03302 0.0 -0.0127 ) ( v3 0.03302 0.045327 0.028081 ) ( v3 -0.000514 0.021738 0.008927 ) 1.0e-3 )
    : Part p ( vec_at [Part] . ( vec_at [Mesh] . sc meshes 0 ) parts 0 )
    ( ok `normals out of smoothing: the ends are flat, the sides are not` == ( part_vertices p ) 20 )
}

// ── USD ──

@ usd_scene s path → Scene {
    : Scene sc ( load path `tests/fixtures/usd` 0 )
    ( stands `what composes, at the start` sc -1 0.0 26 ( v3 -0.699957 -0.133802 -0.7 ) ( v3 1.0 1.8 0.5 ) ( v3 0.073496 0.343913 -0.253595 ) 1.0e-3 )
    ( stands `…a little later` sc 0 0.25 26 ( v3 -0.699957 -0.133802 -0.7 ) ( v3 1.0 1.8 0.5 ) ( v3 0.075325 0.360847 -0.237571 ) 1.0e-3 )
    ( stands `…near the end` sc 0 0.9 26 ( v3 -0.699957 -0.133802 -0.7 ) ( v3 1.0 1.8 0.5 ) ( v3 0.079291 0.396888 -0.233515 ) 1.0e-3 )
    ^ sc
}

@ usd_main → v {
    : Scene sc ( usd_scene `tests/fixtures/usd/main.usda` )
    : i a . ( vec_at [SceneNode] . sc nodes + 1 ( scene_find sc `InstanceA` ) ) mesh
    : i b0 . ( vec_at [SceneNode] . sc nodes + 1 ( scene_find sc `InstanceB` ) ) mesh
    ( ok `two instances show one mesh` & >= a 0 == a b0 )
    ( ok `a guide is left out` < ( scene_find sc `Guide` ) 0 )
    : ~ i paint -1
    : ~ i k 0
    ~ < k ( vec_len [Material] . sc materials ) { ? != 0 ( nurl_str_eq ( string_data . ( vec_at [Material] . sc materials k ) name ) `Paint` ) { = paint k } {} = k + k 1 }
    ( ok `a material of a referenced file, once` & >= paint 0 == ( vec_len [Material] . sc materials ) 3 )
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
                    : Seen x ( seen sc 0 0.9 )
                    ( ok `usdz read again: as whole` & == 0 ( string_len ( scene_problem again ) ) == ( vec_len [Texture] . again textures ) ( vec_len [Texture] . sc textures ) )
                    ( ok `…with its cameras and lights` & == 1 ( vec_len [Camera] . again cameras ) ( near . ( vec_at [Light] . again lights 1 ) power 78.539816 1.0e-3 ) )
                    // (the ball and the post have other names now, so all is counted there)
                    : Seen y ( seen again 0 0.9 )
                    ( ok `…and nothing lost` > . y n . x n )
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

@ main → i {
    ( fbx_nodes `tests/fixtures/nodes_7400.fbx` )
    ( fbx_nodes `tests/fixtures/nodes_7700.fbx` )
    ( fbx_nodes `tests/fixtures/nodes_ascii.fbx` )
    ( fbx_skin `tests/fixtures/skin_7400.fbx` )
    ( fbx_skin `tests/fixtures/skin_ascii.fbx` )
    ( usd_main )
    : Scene _c ( usd_scene `tests/fixtures/usd/flat_08.usdc` )
    ( smooth )
    ( damaged )
    ^ ? > g_fail 0 1 0
}
