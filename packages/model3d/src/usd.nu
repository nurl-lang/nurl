// model3d/usd.nu — USD files (usda, usdc, usdz) read into a scene.
//
//   ( usd_read bytes around )                 → !Scene String
//   ( usd_read_steps bytes around steps )     → !Scene String
//       with at most that many steps of subdivision for the meshes that are told
//       to be Catmull-Clark surfaces (usd_read: 2); 0 gives their cages, which a
//       mesh that says nothing of a scheme always is
//
// Lengths become metres and up becomes +Y. The scene stands as it does at the
// stage's start; what moves is one animation that begins there. Every prim with
// a place is a node of the same name; guides and proxies are left out. A mesh
// that many instances show is in the scene once.

$ `stdlib/core/vec.nu`
$ `stdlib/std/cmp.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/hashmap.nu`
$ `stdlib/std/hash_keyed.nu`
$ `deps/vmath/src/vmath.nu`
$ `deps/scene3d/src/scene3d.nu`
$ `files.nu`
$ `fbx_poly.nu`
$ `fbx_keys.nu`
$ `budget.nu`
$ `fbx_textures.nu`
$ `usd_names.nu`
$ `usd_layer.nu`
$ `usd_files.nu`
$ `usd_stage.nu`
$ `usd_prim.nu`
$ `usd_look.nu`
$ `usd_mesh.nu`
$ `usd_skel.nu`

: i US_PRIMS_MOST 1000000

// What a prim takes over from those above it.
: UsAbove {
    i node  // -1: the root
    i material  // the path of the one it wears, 0 for none
    b holds  // …and it stays, whatever is said below
    b apart  // inside an instance
    i skeleton
    i anim
    ( Vec i ) shapes  // names of an animation's blend shapes
}

// A mesh waiting for its skeleton.
: UsBound { i node i mesh i skeleton UsTies ties }

// A mesh that is in the scene: its shapes, where they are the animation's to
// move, and its points over time.
: UsMade { i mesh ( Vec UsBlend ) blends UsTies ties ( Vec f ) times }

// A mesh with weights of its own, and the one whose parts it has.
: UsShaped { i mesh i from }

// A part of a mesh that shows both its sides.
: UsBoth { i mesh i part }

: UsBuild {
    UsStage s
    UsLooks looks
    UsClock clock
    Aff axes  // from the file's axes to the scene's
    b same
    ( Vec i ) seen
    i mark
    ( HashMap String i ) meshes  // what a mesh is made of → its number in `made`
    ( Vec UsMade ) made
    ( Vec UsBones ) bones
    ( Vec UsBound ) bound
    ( Vec Motion ) motions
    ( Vec b ) one_sided  // by material: something that shows one side wears it
    ( Vec UsBoth ) both
    ( Vec UsShaped ) shaped
    ( Vec UsCoarse ) coarse  // the surfaces that are still to be made
    i prims  // how many may still be visited
    i steps  // of subdivision, at most
}

@ usd_read ( Slice u ) bytes Around around → !Scene String { ^ ( usd_read_steps bytes around 2 ) }

@ usd_read_steps ( Slice u ) bytes Around around i steps → !Scene String {
    : ~ Scene sc ( scene_new `` )
    // bounded: where the model lies, once
    : UsStage st ( us_stage bytes ( mem_dup around ) )
    // bounded: one reason
    : ~ String why ( string_clone . . st state why )
    ? > ( string_len why ) 0 {} { = why ( __read st steps sc ) }
    ? > ( string_len why ) 0 { ^ @ !Scene String { F ( model_error `USD` ( string_data why ) ) } } {}
    ^ @ !Scene String { T sc }
}

@ __read sink UsStage st i steps inout Scene sc → String {
    : i up ( us_layer_word_of st US_UP_AXIS )
    : f mpu ( us_layer_number st 0 US_METERS_PER_UNIT 0.01 )
    : f unit ? & > mpu 1.0e-12 < mpu 1.0e12 mpu 0.01
    : f start ( us_layer_number st 0 US_START_TIME_CODE 0.0 )
    : Aff axes ? == up US_T_Z ( aff_trs ( v3_zero ) ( quat_euler ( v3 -90.0 0.0 0.0 ) 0 ) ( v3_all 1.0 ) ) ( aff_one )
    : ~ UsBuild b @ UsBuild {
        st ( us_looks ) @ UsClock { start ( us_rate st 0 ) unit } axes != up US_T_Z
        ( vec_new [i] ) 0 ( map_new [String i] ) ( vec_new [UsMade] ) ( vec_new [UsBones] ) ( vec_new [UsBound] ) ( vec_new [Motion] )
        ( vec_new [b] ) ( vec_new [UsBoth] ) ( vec_new [UsShaped] ) ( vec_new [UsCoarse] ) US_PRIMS_MOST steps
    }
    = . . b s start start
    : UsPrim root ( us_prim_at . b s US_ROOT )
    : UsAbove none @ UsAbove { -1 0 F F 0 0 ( vec_new [i] ) }
    ( __below b root none sc )
    ( __tie b 0 sc )
    ? ( us_bad . . b s state ) {} { ( __refine b sc ) }
    ( __sides b sc )
    ( tex_tell_missing . . b looks pool sc )
    // bounded: the motions once more, whose keys were asked for
    ? > ( vec_len [Motion] . b motions ) 0 { : i _a ( scene_anim sc @ Anim { ( string_from `animation` ) ( vec_clone [Motion] . b motions ) } ) } {}
    // bounded: one reason
    ^ ( string_clone . . . b s state why )
}

@ us_layer_word_of UsStage st i name → i {
    : UsLayer l ( vec_at [UsLayer] . st layers 0 )
    : i k ( us_spec_field l 0 name )
    ? < k 0 { ^ 0 } {}
    : UsField fd ( vec_at [UsField] . l fields k )
    ? . l crate { ^ ( us_rep_name l . fd rep ) } {}
    // (only the two words that matter)
    : ( Slice u ) t ( us_layer_bytes st 0 )
    ^ ? == 90 ( slice_byte t + . fd rep 1 ) US_T_Z US_T_Y
}

@ __below inout UsBuild b UsPrim p UsAbove above inout Scene sc → v {
    = . b mark + . b mark 1
    : ( Vec i ) kids ( us_kids . b s p . b seen . b mark )
    ~ k kids {
        ? | ( us_bad . . b s state ) < . b prims 0 { ^ } {}
        ( __prim b ( us_kid . b s p k . above apart ) above sc )
    }
}

@ __is_place i type → b {
    ^ ! | | | | == type US_T_MATERIAL == type US_T_SHADER == type US_T_NODE_GRAPH == type US_T_GEOM_SUBSET | == type US_T_SKEL_ANIMATION == type US_T_BLEND_SHAPE
}

@ __prim inout UsBuild b UsPrim p UsAbove above inout Scene sc → v {
    = . b prims - . b prims 1
    ? < . b prims 0 { ( us_stage_fail . b s `it unfolds to more than a million prims` ) ^ } {}
    ? | == . p index 0 < ( us_defined . b s p ) 1 { ^ } {}
    ? == 0.0 ( us_meta_number . b s p US_ACTIVE 1.0 ) { ^ } {}
    : i type ( us_type . b s p )
    ? ( __is_place type ) {} { ^ }
    // (a skeleton is a guide by its purpose, and moves what is none)
    : i purpose ( us_token_at . b s p US_PURPOSE 0.0 )
    ? & != type US_T_SKELETON | == purpose US_GUIDE == purpose US_PROXY { ^ } {}
    : f t0 . . b clock start
    // the node
    // (a prim without a type, or a Scope, has no place of its own whatever it says)
    : UsXform x ? | == type 0 == type US_T_SCOPE @ UsXform { ( vec_new [UsOp] ) F } ( us_xform . b s p )
    : b top | < . above node 0 . x reset
    : i node ( vec_len [SceneNode] . sc nodes )
    : String name ( us_text_name . . b s names ( us_last . . b s names . p path ) )
    // (a prim that others are made of has its name each time)
    ? ( us_stage_may . b s + 300 ( _tx_name_room ( string_len name ) ) 1 ) {} { ^ }
    : ~ SceneNode nd ( scene_node_new ( string_data name ) ? top -1 . above node ( nothing ) )
    ( node_place nd ( __stands b x top t0 ) )
    = . nd hidden == ( us_token_at . b s p US_VISIBILITY t0 ) US_INVISIBLE
    : i _n ( scene_node sc nd )
    ( __moves b x top node sc )
    // what it hands down
    : UsIndex ix ( vec_at [UsIndex] . . b s indexes . p index )
    : b instance & != 0.0 ( us_meta_number . b s p US_INSTANCEABLE 0.0 ) > ( vec_len [UsArc] . ix arcs ) 0
    // bounded: what one prim hands down, while those under it are visited
    : ~ UsAbove here ( mem_dup above )
    = . here node node
    ? instance { = . here apart T } {}
    ? . above holds {} {
        : i m ( __binding b p )
        ? != m 0 {
            = . here material m
            = . here holds == ( us_prop_word . b s p US_MATERIAL_BINDING US_BIND_MATERIAL_AS ) US_STRONGER_THAN_DESCENDANTS
        } {}
    }
    : ( Vec i ) sk ( us_targets . b s p US_SKEL_SKELETON )
    ? > ( vec_len [i] sk ) 0 { = . here skeleton ( vec_at [i] sk 0 ) } {}
    : ( Vec i ) an ( us_targets . b s p US_SKEL_ANIMATION_SOURCE )
    ? > ( vec_len [i] an ) 0 { = . here anim ( vec_at [i] an 0 ) } {}
    // (what moves a skeleton moves the shapes of the meshes it wears, too)
    ? > ( vec_len [i] sk ) 0 {
        : ( Vec i ) own ( us_targets . b s ( us_prim_at . b s . here skeleton ) US_SKEL_ANIMATION_SOURCE )
        ? > ( vec_len [i] own ) 0 { = . here anim ( vec_at [i] own 0 ) } {}
    } {}
    // what it shows
    ? | == type US_T_MESH == type US_T_POINTS { ( __mesh b p == type US_T_POINTS here node sc ) } {
        ? == type US_T_POINT_INSTANCER { ( __instancer b p here node sc ) ^ } {
            ? == type US_T_SKELETON {
                ( vec_push [UsBones] . b bones ( us_skeleton . b s p . here anim node . b clock sc . b motions ) )
            } {
                ? == type US_T_CAMERA { ( __camera b p node sc ) } {
                    ?? ( us_shape . b s p type t0 ) {
                        T q → { ( __shape b p q here node sc ) }
                        F → { ( __light b p type node sc ) }
                    }
                }
            }
        }
    }
    ( __below b p here sc )
}

// The material the prim itself is given, 0 for none.
@ __binding inout UsBuild b UsPrim p → i {
    : ~ ( Vec i ) t ( us_targets . b s p US_MATERIAL_BINDING_PREVIEW )
    ? == 0 ( vec_len [i] t ) { = t ( us_targets . b s p US_MATERIAL_BINDING ) } {}
    ? == 0 ( vec_len [i] t ) { = t ( us_targets . b s p US_MATERIAL_BINDING_FULL ) } {}
    ^ ? > ( vec_len [i] t ) 0 ( vec_at [i] t 0 ) 0
}

// ── places ──

@ __stands inout UsBuild b UsXform x b top f t → Aff {
    : ~ Aff m ( us_place_at . b s x t )
    = . m t ( v3_scale . m t . . b clock unit )
    ^ ? & top ! . b same ( aff_mul . b axes m ) m
}

@ __moves inout UsBuild b UsXform x b top i node inout Scene sc → v {
    : ( Vec f ) codes ( vec_new [f] )
    ( us_xform_times x codes )
    ? == 0 ( vec_len [f] codes ) { ^ } {}
    // bounded: as many times as the prim's samples, which were asked for
    : ( Vec f ) when ( vec_with_cap [f] ( vec_len [f] codes ) )
    ~ c codes { ( vec_push [f] when ( us_seconds . b clock c ) ) }
    : SceneNode nd ( vec_at [SceneNode] . sc nodes node )
    : Trs rest @ Trs { . nd t . nd r . nd s }
    : UsClock c . b clock
    : ~ Budget room ( us_stage_lend . b s )
    : i lent . room left
    : ( Vec Motion ) out ( vec_new [Motion] )
    ( keys_of_node node rest when room out \ f sec → Trs { ^ ( aff_split ( __stands b x top + . c start * sec . c rate ) ) } )
    ( us_stage_back . b s lent room KEYS_OVER )
    ( vec_extend [Motion] . b motions out )
}

// ── meshes ──

// A mesh is what it is made of: every place that says something about it
// besides where it stands (and when, if it says something for times), the materials it wears, and the shapes that move it.
@ __mesh_key inout UsBuild b UsPrim p b cloud ( Vec UsWorn ) worn i anim → String {
    : ~ String key ( string_from ? cloud `cloud ` `` )
    : UsIndex ix ( vec_at [UsIndex] . . b s indexes . p index )
    : ~ i k . p from
    ~ < k ( vec_len [UsSite] . ix sites ) {
        : UsSite a ( vec_at [UsSite] . ix sites k )
        : UsLayer l ( vec_at [UsLayer] . . b s layers . a layer )
        : i told ( us_told . b s . a layer . a spec )
        : b says | != 0 & told US_SAYS >= . ( vec_at [UsSpec] . l specs . a spec ) kid 0
        : b timed != 0 & told US_TIMED
        ? says { ( string_push_int key . a layer ) ( string_push_char key 58 ) ( string_push_int key . a spec ) ( string_push_char key 32 ) } {}
        ? & timed | != . a off 0.0 != . a scale 1.0 { ( string_push_char key 64 ) ( string_push_float key . a off ) ( string_push_char key 42 ) ( string_push_float key . a scale ) ( string_push_char key 32 ) } {}
        = k + k 1
    }
    ~ w worn { ( string_push_char key 109 ) ( string_push_int key . w number ) }
    ( string_push_char key 97 ) ( string_push_int key anim )
    ? cloud {} { ( us_blends_key . b s p key ) }
    ^ key
}

@ __mesh inout UsBuild b UsPrim p b cloud UsAbove here i node inout Scene sc → v {
    : f t0 . . b clock start
    // its own material, then those of the sets of faces
    : ( Vec UsWorn ) worn ( vec_new [UsWorn] )
    ( vec_push [UsWorn] worn ( us_material . b s . b looks . here material sc ) )
    : ( Vec UsPrim ) sets ( vec_new [UsPrim] )
    = . b mark + . b mark 1
    : ( Vec i ) kids ( us_kids . b s p . b seen . b mark )
    ~ k kids {
        : UsPrim q ( us_kid . b s p k . here apart )
        ? & != . q index 0 == ( us_type . b s q ) US_T_GEOM_SUBSET {
            : i m ( __binding b q )
            ? & != m 0 ! . here holds {
                ( vec_push [UsPrim] sets q )
                ( vec_push [UsWorn] worn ( us_material . b s . b looks m sc ) )
            } {}
        } {}
    }
    : String key ( __mesh_key b p cloud worn . here anim )
    : i had ( _us_find_text . b meshes key )
    : i number ? >= had 0 had ? cloud ( __make_cloud b p worn sc ) ( __make_mesh b p here worn sets sc )
    ? | < number 0 ( us_bad . . b s state ) { ^ } {}
    ? < had 0 { ( _us_keep_text . b meshes key number ) } {}
    : UsMade made ( vec_at [UsMade] . b made number )
    : ~ SceneNode nd ( vec_at [SceneNode] . sc nodes node )
    = . nd mesh . made mesh
    ( vec_put [SceneNode] . sc nodes node nd )
    ? & > . . made ties n 0 != . here skeleton 0 { ( vec_push [UsBound] . b bound @ UsBound { node . made mesh . here skeleton . made ties } ) } {}
    ( __shapes_move b made . here anim node sc )
    ( __points_move b made node )
}

// A material for a mesh that wears none but has a colour.
@ __bare inout UsBuild b inout Scene sc → i {
    : String key ( string_from `bare` )
    : i had ( _us_find_text . b meshes key )
    ? >= had 0 { ^ had } {}
    : i k ( scene_material sc ( material_new `displayColor` ( v3_all 1.0 ) 0.0 0.5 ) )
    ( _us_keep_text . b meshes key k )
    ^ k
}

@ __make_mesh inout UsBuild b UsPrim p UsAbove here ( Vec UsWorn ) worn ( Vec UsPrim ) sets inout Scene sc → i {
    : f t0 . . b clock start
    : f unit . . b clock unit
    : ~ b color F
    ~ w worn { ? | . w color < . w number 0 { = color T } {} }
    : ( Vec i ) groups ( vec_new [i] )
    : ( Vec UsSets ) sets_of ( __sets_of worn groups )
    : UsSets first ( vec_at [UsSets] sets_of 0 )
    : ~ UsCage cage ( us_cage . b s p . first set0 . first set1 color t0 unit )
    : s bad ( poly_problem . cage m )
    // (a mesh that is wrong is left out, as USD's own viewers do; the rest is good)
    ? | != 0 ( nurl_str_len bad ) ( us_bad . . b s state ) { ^ -1 } {}
    // (what is worked out for its corners: places, normals, two sets of coordinates, colours, joints)
    ? ( us_stage_may . b s ( vec_len [i32] . . cage m corner ) 112 ) {} { ^ -1 }
    : i np / ( vec_len [f32] . . cage m pos ) 3
    : ~ i k 0
    ~ < k ( vec_len [UsPrim] sets ) {
        ( us_subset . cage m ( us_i32s_at . b s ( vec_at [UsPrim] sets k ) US_INDICES t0 ) + k 1 )
        = k + k 1
    }
    : b colored ( poly_has . . cage m col )
    // the mesh once more for each further pair of sets that its materials name
    : i ng ( vec_len [UsSets] sets_of )
    // bounded: one for each pair of sets that the materials name
    : ( Vec Poly ) cages ( vec_with_cap [Poly] ng )
    : ~ i g 1
    ~ < g ng {
        ? ( us_stage_may . b s ( vec_len [i32] . . cage m corner ) 32 ) {} { ^ -1 }
        : UsSets z ( vec_at [UsSets] sets_of g )
        // bounded: asked for just now
        : ~ Poly q ( mem_dup . cage m )
        = . q uv ( us_uv . b s p . z set0 0 t0 )
        = . q uv1 ? != . z set1 0 ( us_uv . b s p . z set1 0 t0 ) ( poly_none )
        ( __only q groups g )
        ( vec_push [Poly] cages q )
        = g + g 1
    }
    ? > ng 1 { ( __only . cage m groups 0 ) } {}
    : b _f ( vec_insert [Poly] cages 0 . cage m )
    : UsDress dress @ UsDress { worn colored ( us_flag . b s p US_DOUBLE_SIDED F ) }
    : ~ Mesh mesh ( mesh_new ( string_data ( us_text_name . . b s names ( us_last . . b s names . p path ) ) ) )
    // a surface that is told to be one, and that nothing bends, waits: how fine it
    // gets is known when all of them are (a mesh that names no scheme is what its
    // polygons are)
    : b still & & ! ( us_animated ( us_attr . b s p US_POINTS ) ) ! ( us_has ( us_attr . b s p US_PRIMVARS_SKEL_JOINT_INDICES ) ) ! ( us_has ( us_attr . b s p US_SKEL_BLEND_SHAPES ) )
    : i steps ? & still == ( us_token_at . b s p US_SUBDIVISION_SCHEME t0 ) US_CATMULL_CLARK ( us_steps ( poly_faces ( vec_at [Poly] cages 0 ) ) . b steps ) 0
    ? > steps 0 {
        : i number ( scene_mesh sc mesh )
        ( vec_push [UsCoarse] . b coarse @ UsCoarse { number cages . cage smooth ( us_sharp . b s p t0 ) steps dress } )
        ( vec_push [UsMade] . b made @ UsMade { number ( vec_new [UsBlend] ) ( us_ties_none ) ( vec_new [f] ) } )
        ^ - ( vec_len [UsMade] . b made ) 1
    } {}
    : PolyFrom from ( poly_from )
    ~ q cages { ( poly_parts q . mesh parts from ) }
    ( __dressed b dress . cage smooth ( vec_len [Mesh] . sc meshes ) from mesh sc )
    ^ ( __made b p np from . ( vec_at [Poly] cages 0 ) place mesh sc )
}

// A cloud of points: a part without triangles.
@ __make_cloud inout UsBuild b UsPrim p ( Vec UsWorn ) worn inout Scene sc → i {
    : f t0 . . b clock start
    : f unit . . b clock unit
    : ~ Poly m ( poly_new )
    = . m pos ( us_f32s_at . b s ( us_attr . b s p US_POINTS ) t0 )
    : i np / ( vec_len [f32] . m pos ) 3
    ? | | == np 0 != ( vec_len [f32] . m pos ) * 3 np ! ( us_stage_may . b s np 64 ) { ^ -1 } {}
    = . m place ( aff_trs ( v3_zero ) ( quat_one ) ( v3_all unit ) )
    : UsWorn w ( vec_at [UsWorn] worn 0 )
    : ~ Part q ( part_new -1 )
    ( vec_extend [f32] . q pos . m pos )
    ( part_scaled q unit )
    : PolyAttr nrm ( us_primvar . b s p US_NORMALS US_VERTEX 3 3 t0 )
    ? ( poly_has nrm ) { = . q nrm ( poly_by_points nrm 3 np ) } {}
    ? | . w color < . w number 0 {
        : PolyAttr c ( us_primvar . b s p US_PRIMVARS_DISPLAY_COLOR US_CONSTANT 3 4 t0 )
        ? ( poly_has c ) {
            = . q col ( poly_by_points c 4 np )
            : PolyAttr o ( us_primvar . b s p US_PRIMVARS_DISPLAY_OPACITY US_CONSTANT 1 1 t0 )
            ? ( poly_has o ) {
                : ( Vec f32 ) a ( poly_by_points o 1 np )
                : ~ i k 0
                ~ < k np { ( vec_put [f32] . q col + * 4 k 3 ( vec_at [f32] a k ) ) = k + k 1 }
            } {}
        } {}
    } {}
    : b colored > ( vec_len [f32] . q col ) 0
    : ~ Mesh mesh ( mesh_new ( string_data ( us_text_name . . b s names ( us_last . . b s names . p path ) ) ) )
    ( vec_push [Part] . mesh parts q )
    : PolyFrom from ( poly_from )
    // bounded: asked for just now, with the cloud
    : ( Vec i32 ) point ( vec_with_cap [i32] np )
    : ~ i k 0
    ~ < k np { ( vec_push [i32] point # i32 k ) = k + k 1 }
    ( vec_push [( Vec i32 )] . from points point )
    ( vec_push [i] . from of 0 )
    // bounded: the materials of one cloud
    ( __dressed b @ UsDress { ( vec_clone [UsWorn] worn ) colored ( us_flag . b s p US_DOUBLE_SIDED F ) } F ( vec_len [Mesh] . sc meshes ) from mesh sc )
    ^ ( __made b p np from . m place mesh sc )
}

// What a mesh wears: its own material and those of its sets of faces; whether it
// has colours, and shows both sides.
: UsDress { ( Vec UsWorn ) worn b colored b two }

// Mesh `mesh` of the scene, which is empty until the surfaces are made.
: UsCoarse { i mesh ( Vec Poly ) cages b smooth Sharp sharp i steps UsDress dress }

// Only the faces that wear a material of group g stay.
@ __only Poly q ( Vec i ) groups i g → v {
    : ~ i k 0
    ~ < k ( vec_len [i32] . q part ) {
        : i x # i ( vec_at [i32] . q part k )
        ? & >= x 0 != g ( vec_at [i] groups ? >= x 0 x 0 ) { ( vec_put [i32] . q part k # i32 -1 ) } {}
        = k + k 1
    }
}

// The parts' materials, and what goes with them; `smooth`: their normals are made.
@ __dressed inout UsBuild b UsDress dress b smooth i number PolyFrom from inout Mesh mesh inout Scene sc → v {
    : ~ i k 0
    ~ < k ( vec_len [Part] . mesh parts ) {
        : UsWorn w ( vec_at [UsWorn] . dress worn ( vec_at [i] . from of k ) )
        : i mat ? >= . w number 0 . w number ? . dress colored ( __bare b sc ) -1
        ( __shows b . dress two number k mat )
        // (a material that does not ask for the mesh's colours has its own)
        : b plain & >= . w number 0 ! . w color
        : b _u ( vec_update [Part] . mesh parts k \ inout Part q → v {
            = . q material mat
            ? smooth { ( part_make_normals q ) } {}
            ? plain { = . q col ( vec_new [f32] ) } {}
        } )
        = k + k 1
    }
}

// The mesh in the scene, with what bends it.
@ __made inout UsBuild b UsPrim p i np PolyFrom from Aff place sink Mesh mesh0 inout Scene sc → i {
    : ~ Mesh mesh mesh0
    : UsTies ties ( us_ties . b s p np . . b clock start )
    : ( Vec UsBlend ) blends ( us_blends . b s p np )
    ? > . ties n 0 {
        : ~ i k 0
        ~ < k ( vec_len [Part] . mesh parts ) {
            : ( Vec i32 ) point ( vec_at [( Vec i32 )] . from points k )
            : b _u ( vec_update [Part] . mesh parts k \ inout Part q → v { ( bonds_into . ties bonds q point 0 ) } )
            = k + k 1
        }
    } {}
    ( us_blends_into . b s blends from place . mesh parts )
    : i targets ( us_blend_steps blends )
    : ~ i k 0
    ~ < k targets { ( vec_push [f] . mesh weights 0.0 ) = k + k 1 }
    : ( Vec f ) times ? & == targets 0 == . ties n 0 ( __points_into b p from place mesh ) ( vec_new [f] )
    ( vec_push [UsMade] . b made @ UsMade { ( scene_mesh sc mesh ) blends ties times } )
    ^ - ( vec_len [UsMade] . b made ) 1
}

// ── surfaces ──

// How many bytes a corner of a refined face takes, about. All of them together
// may take 64 MB, and 16 bytes for each byte of the layers.
: i US_FINE 16
: i US_FINE_ROOM 67108864
: i US_FINE_MOST 16

// The Catmull-Clark surfaces, each as fine as it wants to be, or all of them a
// step coarser, or two, where they would take more than the files allow.
@ __refine inout UsBuild b inout Scene sc → v {
    : ~ i room US_FINE_ROOM
    : ~ i k 0
    ~ < k ( vec_len [UsLayer] . . b s layers ) { = room + room * US_FINE_MOST ( slice_len [u] ( us_layer_bytes . b s k ) ) = k + k 1 }
    : ~ i most 2
    ~ & > most 0 > ( __fine_corners b most ) / room US_FINE { = most - most 1 }
    = k 0
    ~ < k ( vec_len [UsCoarse] . b coarse ) {
        : UsCoarse c ( vec_at [UsCoarse] . b coarse k )
        : i steps ? < . c steps most . c steps most
        : ~ Mesh mesh ( mesh_new ( string_data . ( vec_at [Mesh] . sc meshes . c mesh ) name ) )
        : PolyFrom from ( poly_from )
        ~ q . c cages {
            ? == steps 0 { ( poly_parts q . mesh parts from ) } {
                // (a surface has normals of its own, whatever the file says)
                : ~ Poly m ( poly_subdivided q . c sharp steps )
                = . m nrm ( poly_none )
                ( poly_parts m . mesh parts from )
            }
        }
        ( __dressed b . c dress | > steps 0 . c smooth . c mesh from mesh sc )
        ( vec_put [Mesh] . sc meshes . c mesh mesh )
        = k + k 1
    }
}

// The corners that all surfaces have after up to `most` steps. (A point that no corner is at
// costs as much as eight of them: it goes along at every step.)
@ __fine_corners UsBuild b i most → i {
    : ~ i n 0
    ~ c . b coarse {
        : i steps ? < . c steps most . c steps most
        ? > steps 0 { ~ q . c cages {
                : i nc ( vec_len [i32] . q corner )
                = n + + n << nc * 2 steps * 8 ( max_i 0 - / ( vec_len [f32] . q pos ) 3 nc )
            } } {}
    }
    ^ n
}

// The two sets of coordinates that some of a mesh's materials are read by.
: UsSets { i set0 i set1 }

@ __agree i a i b0 → b { ^ | | == a 0 == b0 0 == a b0 }

// The sets that the materials need, as few pairs as hold them all, at least one;
// into `of` goes which pair each material has.
@ __sets_of ( Vec UsWorn ) worn ( Vec i ) of → ( Vec UsSets ) {
    : ( Vec UsSets ) out ( vec_new [UsSets] )
    ( vec_push [UsSets] out @ UsSets { 0 0 } )
    ~ w worn {
        : ~ i g 0
        ~ & < g ( vec_len [UsSets] out ) ! & ( __agree . w set0 . ( vec_at [UsSets] out g ) set0 ) ( __agree . w set1 . ( vec_at [UsSets] out g ) set1 ) { = g + g 1 }
        ? == g ( vec_len [UsSets] out ) { ( vec_push [UsSets] out @ UsSets { . w set0 . w set1 } ) } {
            : UsSets z ( vec_at [UsSets] out g )
            ( vec_put [UsSets] out g @ UsSets { ? == . z set0 0 . w set0 . z set0 ? == . z set1 0 . w set1 . z set1 } )
        }
        ( vec_push [i] of g )
    }
    ^ out
}

// ── sides ──

// A part shows one side or both, whatever else wears its material.
@ __shows inout UsBuild b b two i mesh i part i material → v {
    ? < material 0 { ^ } {}
    ? two { ( vec_push [UsBoth] . b both @ UsBoth { mesh part } ) ^ } {}
    ~ <= ( vec_len [b] . b one_sided ) material { ( vec_push [b] . b one_sided F ) }
    ( vec_put [b] . b one_sided material T )
}

// The materials of what shows both sides: as they are where nothing else wears
// them, else one more of each.
@ __sides inout UsBuild b inout Scene sc → v {
    : ( HashMap i i ) other ( map_new [i i] )
    ~ x . b both {
        : ( Vec Part ) parts . ( vec_at [Mesh] . sc meshes . x mesh ) parts
        : ~ Part p ( vec_at [Part] parts . x part )
        : i mat . p material
        : ~ i to ( _us_find other mat )
        ? < to 0 {
            // bounded: one for each material
            : ~ Material m ( mem_dup ( vec_at [Material] . sc materials mat ) )
            = . m two_sided T
            ? ? < mat ( vec_len [b] . b one_sided ) ( vec_at [b] . b one_sided mat ) F {
                = to ( scene_material sc m )
            } {
                ( vec_put [Material] . sc materials mat m )
                = to mat
            }
            ( _us_keep other mat to )
        } {}
        ? != to mat { = . p material to ( vec_put [Part] parts . x part p ) } {}
    }
    // (what has another's parts wears what that one does)
    ~ x . b shaped {
        : ( Vec Part ) from . ( vec_at [Mesh] . sc meshes . x from ) parts
        : ~ ( Vec Part ) to . ( vec_at [Mesh] . sc meshes . x mesh ) parts
        : ~ i k 0
        ~ < k ( vec_len [Part] to ) {
            : i wears . ( vec_at [Part] from k ) material
            : b _u ( vec_update [Part] to k \ inout Part q → v { = . q material wears } )
            = k + k 1
        }
    }
}

// Points that move from sample to sample: each further sample is a morph
// target, there in full at its time, so that between two the points go straight.
// The times come back; none for a mesh that stands still, or that has another
// number of points at some time.
@ __points_into inout UsBuild b UsPrim p PolyFrom from Aff place inout Mesh mesh → ( Vec f ) {
    : ( Vec f ) none ( vec_new [f] )
    : UsAttr a ( us_attr . b s p US_POINTS )
    : i n ( vec_len [f] . a t )
    ? < n 2 { ^ none } {}
    : ( Vec f32 ) base ( us_f32s_at . b s a . . b clock start )
    : i len ( vec_len [f32] base )
    ? ( us_stage_may . b s * n len 8 ) {} { ^ none }
    // bounded: asked for just now
    : ( Vec f ) times ( vec_with_cap [f] n )
    // (many files say at every moment where points are that stay there)
    : ~ b still T
    : ~ i k 0
    ~ < k n {
        : ( Vec f32 ) v ( us_f32s_at . b s a ( vec_at [f] . a t k ) )
        ? != ( vec_len [f32] v ) len { ( __no_morphs mesh ) ^ none } {}
        : ~ i j 0
        ~ < j len {
            : f32 d - ( vec_at [f32] v j ) ( vec_at [f32] base j )
            ? != d # f32 0.0 { = still F } {}
            ( vec_put [f32] v j d )
            = j + j 1
        }
        = j 0
        ~ < j ( vec_len [Part] . mesh parts ) {
            ( vec_push [Morph] . ( vec_at [Part] . mesh parts j ) morphs @ Morph { ( string_from `points` ) ( poly_deltas v ( vec_at [( Vec i32 )] . from points j ) place ) ( vec_new [f32] ) } )
            = j + j 1
        }
        ( vec_push [f] times ( us_seconds . b clock ( vec_at [f] . a t k ) ) )
        ( vec_push [f] . mesh weights 0.0 )
        = k + k 1
    }
    ? still { ( __no_morphs mesh ) ^ none } {}
    ^ times
}

@ __no_morphs inout Mesh mesh → v {
    ( vec_clear [f] . mesh weights )
    ~ q . mesh parts { ( vec_clear [Morph] . q morphs ) }
}

@ __points_move inout UsBuild b UsMade made i node → v {
    : i n ( vec_len [f] . made times )
    ? | < n 2 ! ( us_stage_may . b s * n n 8 ) { ^ } {}
    // bounded: asked for just now
    : ( Vec f ) v ( vec_zeroed [f] * n n )
    : ~ i k 0
    ~ < k n { ( vec_put [f] v + * k n k 1.0 ) = k + k 1 }
    // bounded: asked for just now
    ( vec_push [Motion] . b motions @ Motion { node @ Moves { Shape } @ Between { Linear } ( vec_clone [f] . made times ) v } )
}

// The weights of blend shapes, at the start and over time.
@ __shapes_move inout UsBuild b UsMade made i anim i node inout Scene sc → v {
    : i steps ( us_blend_steps . made blends )
    ? | == steps 0 == anim 0 { ^ } {}
    : UsPrim a ( us_prim_at . b s anim )
    : ( Vec i ) names ( us_words_of . b s ( us_attr . b s a US_BLEND_SHAPES ) 0.0 )
    : ( Vec i ) mine ( vec_new [i] )
    ~ x . made blends { ( vec_push [i] mine . x name ) }
    : ( Vec i ) at ( us_places mine names )
    : UsAttr w ( us_attr . b s a US_BLEND_SHAPE_WEIGHTS )
    ? ( us_has w ) {} { ^ }
    : ~ SceneNode nd ( vec_at [SceneNode] . sc nodes node )
    = . nd weights ( us_blend_weights . made blends at ( us_nums_at . b s w . . b clock start ) )
    ( vec_put [SceneNode] . sc nodes node nd )
    ? ( us_animated w ) {
        : ( Vec f ) when ( vec_new [f] )
        ~ c . w t { ( vec_push [f] when ( us_seconds . b clock c ) ) }
        : UsClock c . b clock
        : ~ Budget room ( us_stage_lend . b s )
        : i lent . room left
        : ( Vec Motion ) out ( vec_new [Motion] )
        ( keys_of_weights node steps when room out \ f sec → ( Vec f ) { ^ ( us_blend_weights . made blends at ( us_nums_at . b s w + . c start * sec . c rate ) ) } )
        ( us_stage_back . b s lent room KEYS_OVER )
        ( vec_extend [Motion] . b motions out )
    } {}
}

// Meshes to their skeletons, which are all there now: those of number `first` on.
@ __tie inout UsBuild b i first inout Scene sc → v {
    : ( HashMap i i ) rigs ( map_new [i i] )
    : ~ i k 0
    ~ x . b bones { ( _us_keep rigs . x path k ) = k + k 1 }
    // (a mesh that stands many times on one skeleton wears one skin)
    : ( HashMap i i ) worn ( map_new [i i] )
    : ~ i at first
    ~ < at ( vec_len [UsBound] . b bound ) {
        : UsBound m ( vec_at [UsBound] . b bound at )
        = at + at 1
        : i rig ( _us_find rigs . m skeleton )
        ? >= rig 0 {
            : i pair | << rig 32 . m mesh
            : ~ SceneNode nd ( vec_at [SceneNode] . sc nodes . m node )
            : ~ i skin ( _us_find worn pair )
            ? < skin 0 {
                : UsBones x ( vec_at [UsBones] . b bones rig )
                ? ( us_stage_may . b s + 1 ( us_skin_joints . m ties x ) 104 ) {} { ^ }
                = skin ( us_skin . m ties x ( string_data . nd name ) . . b clock unit sc )
                ( _us_keep worn pair skin )
            } {}
            = . nd skin skin
            ( vec_put [SceneNode] . sc nodes . m node nd )
        } {}
    }
}

@ __shape inout UsBuild b UsPrim p Part q UsAbove here i node inout Scene sc → v {
    // bounded: one shape of a fixed number of corners
    : ~ Part o ( mem_dup q )
    ( part_scaled o . . b clock unit )
    : UsWorn w ( us_material . b s . b looks . here material sc )
    : ~ i mat . w number
    ? | < mat 0 . w color {
        : ( Vec f32 ) c ( us_one_color . b s p . . b clock start )
        ? == ( vec_len [f32] c ) 4 {
            : i n ( part_vertices o )
            : ~ i k 0
            ~ < k n { ( vec_extend [f32] . o col c ) = k + k 1 }
            ? < mat 0 { = mat ( __bare b sc ) } {}
        } {}
    } {}
    : ~ SceneNode nd ( vec_at [SceneNode] . sc nodes node )
    ( __shows b ( us_flag . b s p US_DOUBLE_SIDED F ) ( vec_len [Mesh] . sc meshes ) 0 mat )
    = . nd mesh ( scene_mesh sc ( mesh_of_part ( string_data . nd name ) o mat ) )
    ( vec_put [SceneNode] . sc nodes node nd )
}

// ── instances ──

// A mesh inside a prototype, or a crowd in it, and where it is there.
: UsPiece { i mesh Aff at }

@ __instancer inout UsBuild b UsPrim p UsAbove here i node inout Scene sc → v {
    : f t0 . . b clock start
    : f unit . . b clock unit
    : ( Vec i ) protos ( us_targets . b s p US_PROTOTYPES )
    : ( Vec i32 ) which ( us_i32s_at . b s p US_PROTO_INDICES t0 )
    : ( Vec f ) pos ( us_nums_at . b s ( us_attr . b s p US_POSITIONS ) t0 )
    : UsAttr of ( us_attr . b s p US_ORIENTATIONSF )
    : ( Vec f ) turn ( us_quats_at . b s ? ( us_has of ) of ( us_attr . b s p US_ORIENTATIONS ) t0 )
    : ( Vec f ) size ( us_nums_at . b s ( us_attr . b s p US_SCALES ) t0 )
    : ( Vec i ) unseen ( us_ints_at . b s ( us_attr . b s p US_INVISIBLE_IDS ) t0 )
    : i n ( vec_len [i32] which )
    ? | == n 0 < ( vec_len [f] pos ) * 3 n { ^ } {}
    // (an instance is told by its id, or by its number)
    : ( HashMap i i ) gone ( map_new [i i] )
    ~ x unseen { ( _fb_put gone x 1 ) }
    : b some > ( vec_len [i] unseen ) 0
    : ( Vec i ) ids ? some ( us_ints_at . b s ( us_attr . b s p US_IDS ) t0 ) ( vec_new [i] )
    : ~ i k 0
    // the instances of each prototype, one prototype after the other
    : i np ( vec_len [i] protos )
    // bounded: one for each prototype that is named
    : ( Vec i ) upto ( vec_zeroed [i] + np 1 )
    ~ x which { ? & >= # i x 0 < # i x np { ( vec_put [i] upto + # i x 1 + 1 ( vec_at [i] upto + # i x 1 ) ) } {} }
    ~ < k np { ( vec_put [i] upto + k 1 + ( vec_at [i] upto k ) ( vec_at [i] upto + k 1 ) ) = k + k 1 }
    // bounded: one for each prototype that is named
    : ( Vec i ) fill ( vec_clone [i] upto )
    // bounded: one for each instance, whose number was read and asked for
    : ( Vec i ) mine ( vec_zeroed [i] ( vec_at [i] upto np ) )
    = k 0
    ~ < k n {
        : i x # i ( vec_at [i32] which k )
        ? & >= x 0 < x np { ( vec_put [i] mine ( vec_at [i] fill x ) k ) ( vec_put [i] fill x + ( vec_at [i] fill x ) 1 ) } {}
        = k + k 1
    }
    = k 0
    ~ < k np {
        : ( Vec UsPiece ) pieces ( __pieces b ( vec_at [i] protos k ) here sc )
        ~ q pieces {
            ? ( us_stage_may . b s + 200 ( _tx_name_room ( string_len . ( vec_at [SceneNode] . sc nodes node ) name ) ) 1 ) {} { ^ }
            : ~ Scatter crowd ( scatter_new ( string_data . ( vec_at [SceneNode] . sc nodes node ) name ) . q mesh )
            = . crowd parent node
            : ~ i m ( vec_at [i] upto k )
            ~ < m ( vec_at [i] upto + k 1 ) {
                {
                    : i j ( vec_at [i] mine m )
                    : i id ? == ( vec_len [i] ids ) n ( vec_at [i] ids j ) j
                    ? & some >= ( _fb_get gone id ) 0 {} {
                        ? ( us_stage_may . b s 1 48 ) {} { ^ }
                        : V3 at ( v3_scale @ V3 { ( vec_at [f] pos * 3 j ) ( vec_at [f] pos + * 3 j 1 ) ( vec_at [f] pos + * 3 j 2 ) } unit )
                        : Quat r ? >= ( vec_len [f] turn ) * 4 + j 1 ( quat_unit ( _quat_from turn * 4 j ) ) ( quat_one )
                        : V3 z ? >= ( vec_len [f] size ) * 3 + j 1 @ V3 { ( vec_at [f] size * 3 j ) ( vec_at [f] size + * 3 j 1 ) ( vec_at [f] size + * 3 j 2 ) } ( v3_all 1.0 )
                        ( scatter_push crowd ( aff_mul ( aff_trs at r z ) . q at ) )
                    }
                }
                = m + m 1
            }
            ? > ( scatter_len crowd ) 0 { : i _s ( scene_scatter sc crowd ) } {}
        }
        = k + k 1
    }
}

// The mesh of a node as its weights shape it: one of a crowd has no weights of its
// own, so a mesh of the same parts gets them; one for all that are shaped alike.
@ __as_shaped inout UsBuild b SceneNode nd inout Scene sc → i {
    ? == 0 ( vec_len [f] . nd weights ) { ^ . nd mesh } {}
    : ( Vec f ) was . ( vec_at [Mesh] . sc meshes . nd mesh ) weights
    : ~ b same == ( vec_len [f] was ) ( vec_len [f] . nd weights )
    : ~ i k 0
    ~ & same < k ( vec_len [f] . nd weights ) { = same == ( vec_at [f] was k ) ( vec_at [f] . nd weights k ) = k + k 1 }
    ? same { ^ . nd mesh } {}
    : ~ String key ( string_from `shaped ` )
    ( string_push_int key . nd mesh )
    ~ x . nd weights { ( string_push_char key 32 ) ( string_push_float key x ) }
    : i had ( _us_find_text . b meshes key )
    ? >= had 0 { ^ had } {}
    : ~ i numbers 0
    ~ p . ( vec_at [Mesh] . sc meshes . nd mesh ) parts {
        = numbers + + + numbers * 24 ( part_vertices p ) ( vec_len [u32] . p idx ) + ( vec_len [f32] . p uv1 ) ( vec_len [f32] . p col )
        ~ t . p morphs { = numbers + + numbers / ( _tx_name_room ( string_len . t name ) ) 4 + ( vec_len [f32] . t pos ) ( vec_len [f32] . t nrm ) }
    }
    ? ( us_stage_may . b s numbers 4 ) {} { ^ . nd mesh }
    // bounded: asked for just now
    : ~ Mesh m ( mem_dup ( vec_at [Mesh] . sc meshes . nd mesh ) )
    // bounded: asked for just now
    = . m weights ( vec_clone [f] . nd weights )
    : i to ( scene_mesh sc m )
    ( vec_push [UsShaped] . b shaped @ UsShaped { to . nd mesh } )
    ( _us_keep_text . b meshes key to )
    ^ to
}

// A node's mesh as its skeleton holds it at the start, told from where nodes without a parent
// stand: one of a crowd has no skeleton of its own. -1: there is no room for it.
@ __as_worn inout UsBuild b i node Pose at inout Scene sc → i {
    : SceneNode nd ( vec_at [SceneNode] . sc nodes node )
    : Mesh src ( vec_at [Mesh] . sc meshes . nd mesh )
    : ~ i numbers 0
    ~ p . src parts { = numbers + + + numbers * 24 ( part_vertices p ) ( vec_len [u32] . p idx ) + ( vec_len [f32] . p uv1 ) ( vec_len [f32] . p col ) }
    ? ( us_stage_may . b s numbers 4 ) {} { ^ -1 }
    : ~ Mesh m ( mesh_new ( string_data . src name ) )
    : ~ i k 0
    ~ < k ( vec_len [Part] . src parts ) {
        : ~ Part p ( pose_part sc at node k )
        = . p joints ( vec_new [i32] )
        = . p weights ( vec_new [f32] )
        ( vec_push [Part] . m parts p )
        = k + k 1
    }
    : i to ( scene_mesh sc m )
    ( vec_push [UsShaped] . b shaped @ UsShaped { to . nd mesh } )
    ^ to
}

// The meshes of a prototype, told from its own root (whose place counts too).
// It is read into the scene as any prim is, and its nodes taken away again.
@ __pieces inout UsBuild b i path UsAbove here inout Scene sc → ( Vec UsPiece ) {
    : ( Vec UsPiece ) out ( vec_new [UsPiece] )
    : i first ( vec_len [SceneNode] . sc nodes )
    : i crowds ( vec_len [Scatter] . sc scatters )
    : i motions ( vec_len [Motion] . b motions )
    : i bones ( vec_len [UsBones] . b bones )
    : i bound ( vec_len [UsBound] . b bound )
    : i skins ( vec_len [Skin] . sc skins )
    : b same . b same
    // bounded: what one prim hands down, while those under it are visited
    : ~ UsAbove from ( mem_dup here )
    // (told from the instancer: the axes stay the file's)
    = . from node -1
    = . b same T
    ( __prim b ( us_prim_at . b s path ) from sc )
    = . b same same
    : i n - ( vec_len [SceneNode] . sc nodes ) first
    ( __tie b bound sc )
    : b worn > ( vec_len [Skin] . sc skins ) skins
    ? & worn ! ( us_stage_may . b s ( vec_len [SceneNode] . sc nodes ) 128 ) { ^ out } {}
    : Pose at ( pose_at ? worn sc ( scene_new `` ) -1 0.0 )
    // bounded: one for each node, which has asked for more
    : ( Vec Aff ) world ( vec_with_cap [Aff] n )
    // bounded: one for each node, which has asked for more
    : ( Vec b ) unseen ( vec_with_cap [b] n )  // it, or what it hangs under
    : ~ i k 0
    ~ < k n {
        // (parents come before what hangs under them)
        : SceneNode nd ( vec_at [SceneNode] . sc nodes + first k )
        : Aff m ( node_local nd )
        : i up - . nd parent first
        : Aff w ? & >= up 0 < up k ( aff_mul ( vec_at [Aff] world up ) m ) m
        ( vec_push [Aff] world w )
        : b dark | . nd hidden ? & >= up 0 < up k ( vec_at [b] unseen up ) F
        ( vec_push [b] unseen dark )
        ? & >= . nd mesh 0 ! dark {
            : i held ? >= . nd skin 0 ( __as_worn b + first k at sc ) -1
            ( vec_push [UsPiece] out ? >= held 0 @ UsPiece { held ( aff_one ) } @ UsPiece { ( __as_shaped b nd sc ) w } )
        } {}
        = k + k 1
    }
    = k crowds
    ~ < k ( vec_len [Scatter] . sc scatters ) {
        : Scatter c ( vec_at [Scatter] . sc scatters k )
        : i up - . c parent first
        : Aff w ? & >= up 0 < up n ( vec_at [Aff] world up ) ( aff_one )
        : i m ( scatter_len c )
        ? ( us_stage_may . b s m 112 ) {} { ^ out }
        : ~ i j ? ? & >= up 0 < up n ( vec_at [b] unseen up ) F m 0
        ~ < j m { ( vec_push [UsPiece] out @ UsPiece { . c mesh ( aff_mul w ( scatter_at c j ) ) } ) = j + j 1 }
        = k + k 1
    }
    : b _a ( vec_truncate [SceneNode] . sc nodes first )
    : b _b ( vec_truncate [Scatter] . sc scatters crowds )
    : b _c ( vec_truncate [Motion] . b motions motions )
    : b _d ( vec_truncate [UsBones] . b bones bones )
    : b _e ( vec_truncate [UsBound] . b bound bound )
    : b _f ( vec_truncate [Skin] . sc skins skins )
    ^ out
}

// ── cameras ──

@ __camera inout UsBuild b UsPrim p i node inout Scene sc → v {
    : f t . . b clock start
    : f unit . . b clock unit
    : f long ( f_max 1.0e-6 ( us_number . b s p US_FOCAL_LENGTH t 50.0 ) )
    : f wide ( f_max 1.0e-6 ( us_number . b s p US_HORIZONTAL_APERTURE t 20.955 ) )
    : f high ( f_max 1.0e-6 ( us_number . b s p US_VERTICAL_APERTURE t 15.2908 ) )
    : ~ SceneNode nd ( vec_at [SceneNode] . sc nodes node )
    : ~ Camera c ( camera_new ( string_data . nd name ) * 2.0 ( float_atan2 * 0.5 high long ) )
    = . c aspect / wide high
    : ( Vec f ) clip ( us_nums_at . b s ( us_attr . b s p US_CLIPPING_RANGE ) t )
    ? == ( vec_len [f] clip ) 2 {
        = . c near ( f_max 1.0e-9 * unit ( vec_at [f] clip 0 ) )
        = . c far ( f_max 0.0 * unit ( vec_at [f] clip 1 ) )
    } { = . c near unit = . c far * 1000000.0 unit }
    // (film and lens are told in tenths of a unit)
    ? == ( us_token_at . b s p US_PROJECTION t ) US_ORTHOGRAPHIC { = . c half_height * 0.05 * high unit } {}
    : f stop ( us_number . b s p US_F_STOP t 0.0 )
    ? > stop 0.0 { = . c lens / * 0.05 * long unit stop } {}
    : f focus ( us_number . b s p US_FOCUS_DISTANCE t 0.0 )
    ? > focus 0.0 { = . c focus * focus unit } {}
    = . nd camera ( scene_camera sc c )
    ( vec_put [SceneNode] . sc nodes node nd )
}

// ── lights ──

// An input of a light under its name of today or the one before.
@ __input inout UsBuild b UsPrim p i name i old f or → f {
    ^ ( us_number . b s p name . . b clock start ( us_number . b s p old . . b clock start or ) )
}

@ __light inout UsBuild b UsPrim p i type i node inout Scene sc → v {
    : b dome | == type US_T_DOME_LIGHT == type US_T_DOME_LIGHT_1
    ? | dome | | == type US_T_DISTANT_LIGHT == type US_T_SPHERE_LIGHT | | == type US_T_RECT_LIGHT == type US_T_DISK_LIGHT == type US_T_CYLINDER_LIGHT {} { ^ }
    : f t . . b clock start
    : f unit . . b clock unit
    : f gain * ( __input b p US_INPUTS_INTENSITY US_INTENSITY ? == type US_T_DISTANT_LIGHT 50000.0 1.0 ) ( float_pow 2.0 ( f_clamp ( __input b p US_INPUTS_EXPOSURE US_EXPOSURE 0.0 ) -100.0 100.0 ) )
    : UsAttr ca ( us_attr . b s p US_INPUTS_COLOR )
    : ~ V3 color ( _us_color ( us_nums_at . b s ? ( us_has ca ) ca ( us_attr . b s p US_COLOR ) t ) ( v3_all 1.0 ) )
    ? != 0.0 ( us_number . b s p US_INPUTS_ENABLE_COLOR_TEMPERATURE t 0.0 ) {
        = color ( v3_mul color ( blackbody ( us_number . b s p US_INPUTS_COLOR_TEMPERATURE t 6500.0 ) ) )
    } {}
    ? dome { ( __dome b p ( v3_scale color gain ) sc ) ^ } {}
    : b share != 0.0 ( __input b p US_INPUTS_NORMALIZE US_NORMALIZE 0.0 )
    : f r ( f_max 0.0 ( __input b p US_INPUTS_RADIUS US_RADIUS 0.5 ) )
    : f w ( f_max 0.0 ( __input b p US_INPUTS_WIDTH US_WIDTH 1.0 ) )
    : f h ( f_max 0.0 ( __input b p US_INPUTS_HEIGHT US_HEIGHT 1.0 ) )
    : f len ( f_max 0.0 ( __input b p US_INPUTS_LENGTH US_LENGTH 1.0 ) )
    : ~ SceneNode nd ( vec_at [SceneNode] . sc nodes node )
    : ~ Light l ( light_new ( string_data . nd name ) @ LightKind { Point } color gain )
    ?? type {
        US_T_DISTANT_LIGHT → {
            // what comes from a disk of that angle in the sky
            : f half * 0.008726646259971648 ( f_clamp ( __input b p US_INPUTS_ANGLE US_ANGLE 0.53 ) 0.0 180.0 )
            : f sn ( float_sin half )
            = . l kind @ LightKind { Sun }
            = . l size half
            ? | share == half 0.0 {} { = . l power * gain * PI * sn sn }
        }
        US_T_RECT_LIGHT | US_T_DISK_LIGHT → {
            : b disk == type US_T_DISK_LIGHT
            : f side * r 1.7724538509055159
            = . l kind @ LightKind { Quad }
            = . l w * unit ? disk side w
            = . l h * unit ? disk side h
            ? share { = . l power / gain ( f_max 1.0e-12 ? disk * PI * r r * w h ) } {}
        }
        _ → {
            // candela: the radiance times what is seen of the surface
            : b tube == type US_T_CYLINDER_LIGHT
            : f seen ? tube * * 2.0 r len * PI * r r
            : f all ? tube * * * 2.0 PI r len * 4.0 * PI * r r
            : f ru * r unit
            = . l size ru
            = . l power * gain ? share / seen ( f_max 1.0e-12 all ) * seen * unit unit
        }
    }
    : UsAttr cone ( us_attr . b s p US_INPUTS_SHAPING_CONE_ANGLE )
    : f angle ( us_number . b s p US_INPUTS_SHAPING_CONE_ANGLE t 90.0 )
    ? & & ( us_has cone ) < angle 90.0 == # i . l kind 1 {
        = . l kind @ LightKind { Spot }
        = . l outer * 0.017453292519943295 ( f_max 0.01 angle )
        = . l inner * . l outer - 1.0 ( f_clamp ( us_number . b s p US_INPUTS_SHAPING_CONE_SOFTNESS t 0.0 ) 0.0 1.0 )
    } {}
    = . nd light ( scene_light sc l )
    ( vec_put [SceneNode] . sc nodes node nd )
}

// A dome is the sky: its picture where there is one, else its colour.
@ __dome inout UsBuild b UsPrim p V3 color inout Scene sc → v {
    : UsAttr fa ( us_attr . b s p US_INPUTS_TEXTURE_FILE )
    : i source ( us_picture . b s . b looks p ? ( us_has fa ) US_INPUTS_TEXTURE_FILE US_TEXTURE_FILE )
    : ~ Sky sky ( sky_color color )
    ? ( tex_there . . b looks pool source ) {
        ?? . ( vec_at [TexSource] . . . b looks pool sources source ) img {
            T im → {
                : i n * . im width . im height
                ? ( us_stage_may . b s n 24 ) {
                    // bounded: asked for just now
                    : ( Vec f32 ) pic ( vec_with_cap [f32] * 3 n )
                    // bounded: 256
                    : ( Vec f32 ) lin ( vec_with_cap [f32] 256 )
                    : ~ i k 0
                    ~ < k 256 { ( vec_push [f32] lin # f32 ( srgb_to_linear / # f k 255.0 ) ) = k + k 1 }
                    : i ch . im channels
                    = k 0
                    ~ < k n {
                        : i at * k ch
                        ( vec_push [f32] pic # f32 * . color x # f ( vec_at [f32] lin # i ( vec_at [u] . im data at ) ) )
                        ( vec_push [f32] pic # f32 * . color y # f ( vec_at [f32] lin # i ( vec_at [u] . im data ? < ch 3 at + at 1 ) ) )
                        ( vec_push [f32] pic # f32 * . color z # f ( vec_at [f32] lin # i ( vec_at [u] . im data ? < ch 3 at + at 2 ) ) )
                        = k + k 1
                    }
                    = . sky w . im width
                    = . sky h . im height
                    = . sky picture pic
                } {}
            }
            F → {}
        }
    } {}
    = . sc sky sky
}
