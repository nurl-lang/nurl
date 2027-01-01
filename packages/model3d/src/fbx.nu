// model3d/fbx.nu — FBX files, 7.0 to 7.7, binary and ASCII, read into a scene.
//
//   ( fbx_read bytes around )    → !Scene String
//
// Lengths become metres and the axes glTF's. A mesh's geometric transform goes
// into its points, so every model is one node (two where it does not take its
// parent's scale the plain way); a camera and a light, which look along other
// axes in FBX, stand on a node of their own below it. A take starts at 0.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/hashmap.nu`
$ `deps/vmath/src/vmath.nu`
$ `deps/scene3d/src/scene3d.nu`
$ `files.nu`
$ `fbx_tree.nu`
$ `fbx_objects.nu`
$ `fbx_curves.nu`
$ `fbx_keys.nu`
$ `fbx_poly.nu`
$ `fbx_geometry.nu`
$ `fbx_textures.nu`
$ `fbx_material.nu`
$ `fbx_nodes.nu`

// A geometry that is in the scene, with one list of materials and one
// geometric transform.
: FbMade { i geometry ( Vec i ) materials Aff place i mesh ( Vec FbCluster ) clusters ( Vec FbChannel ) channels }

: FbWork {
    ( Vec FbMade ) made
    ( HashMap i i ) by_geometry  // the last one made of a geometry
    ( Vec i ) before  // …and the one before it
    ( HashMap i i ) materials  // the first of `worn` of a material object
    ( Vec FbWorn ) worn
}

// A material in the scene, and which set of coordinates each name its textures
// ask for meant on the mesh it was made for. `next`: the same material for
// another answer, -1 for none.
: FbWorn { i number ( Vec String ) asked ( Vec i ) sets i next }

@ fbx_read ( Slice u ) bytes Around around → !Scene String {
    : ~ FbState e ( fb_state bytes )
    : ~ Scene sc ( scene_new `` )
    : FbDoc d ( fb_parse bytes e )
    // bounded: where the model lies, once
    ? ( fb_bad e ) {} { ( __read ( fb_file d ) ( mem_dup around ) sc e ) }
    ? ( fb_bad e ) { ^ @ !Scene String { F ( model_error `FBX` ( string_data . e why ) ) } } {}
    ^ @ !Scene String { T sc }
}

@ __from_blender FbDoc d → b {
    : i h ( fb_child d 0 `FBXHeaderExtension` )
    : String a ( fb_text d ( fb_child d h `Creator` ) 0 )
    : String b ( fb_text d ( fb_child d 0 `Creator` ) 0 )
    ^ | ( string_contains a `Blender` ) ( string_contains b `Blender` )
}

@ __read FbFile w Around around inout Scene sc inout FbState e → v {
    : FbSpace sp ( fb_space w )
    : f ticks ( fb_ticks . w d )
    // the models
    : ( Vec FbNode ) all ( vec_new [FbNode] )
    : ( Vec i ) number ( vec_new [i] )
    : i no ( fb_objects w )
    : ~ i k 0
    ~ < k no {
        ? ( fb_is_kind w k @ FbKind { FbModel } ) {
            ( vec_push [i] number ( vec_len [FbNode] all ) )
            ( vec_push [FbNode] all ( fb_node w k ) )
        } { ( vec_push [i] number -1 ) }
        = k + k 1
    }
    : i n ( vec_len [FbNode] all )
    = k 0
    ~ < k n {
        : ~ FbNode x ( vec_at [FbNode] all k )
        = . x parent ( __parent w . x object number k )
        ( vec_put [FbNode] all k x )
        = k + k 1
    }
    // the takes
    : ( Vec FbTake ) takes ( vec_new [FbTake] )
    = k 0
    ~ < k no {
        ? & ( fb_is_kind w k @ FbKind { FbStack } ) ! ( fb_bad e ) { ( vec_push [FbTake] takes ( fb_take w k ticks e ) ) } {}
        = k + k 1
    }
    ? ( fb_bad e ) { ^ } {}
    // each model's place in the scene's list
    // bounded: one for each model of the file
    : ( Vec b ) moves ( vec_with_cap [b] n )
    ~ x all {
        : ~ b m F
        ~ a takes { ? >= ( fb_track_of a . x object FB_SIZE ) 0 { = m T } {} }
        ( vec_push [b] moves m )
    }
    : ~ i at 0
    = k 0
    ~ < k n {
        : ~ FbNode x ( vec_at [FbNode] all k )
        ? ( fb_needs_helper all k moves ) { = . x helper at = at + at 1 } {}
        = . x node at
        = at + at 1
        ( vec_put [FbNode] all k x )
        = k + k 1
    }
    : ~ FbLook look @ FbLook { ( tex_pool ) around ( __from_blender . w d ) ( vec_new [String] ) ( vec_new [String] ) }
    : FbWork work @ FbWork { ( vec_new [FbMade] ) ( map_new [i i] ) ( vec_new [i] ) ( map_new [i i] ) ( vec_new [FbWorn] ) }
    : ?FbTake rest @ ?FbTake { F }
    : ( Vec i ) made ( vec_new [i] )
    = k 0
    ~ < k n {
        : FbNode x ( vec_at [FbNode] all k )
        : String name ( fb_name w . x object )
        : i above ? < . x parent 0 -1 . ( vec_at [FbNode] all . x parent ) node
        ? >= . x helper 0 {
            // bounded: one name of an object, which the file writes in more
            : ~ String hn ( string_clone name )
            ( string_push_str hn `.scale` )
            : i _h ( scene_node sc ( __node_of ( string_data hn ) above ( nothing ) ( fb_helper_at all k rest 0.0 . sp unit ) ) )
        } {}
        : i mk ( __mesh_of w . x object work look sp sc e )
        ( vec_push [i] made mk )
        ? ( fb_bad e ) { ^ } {}
        : ~ SceneNode nd ( __node_of ( string_data name ) ? >= . x helper 0 . x helper above ( nothing ) ( fb_node_at all k rest 0.0 sp ) )
        ? >= mk 0 { = . nd mesh . ( vec_at [FbMade] . work made mk ) mesh } {}
        = . nd hidden == 0 ( fb_i w ( fb_obj w . x object ) `Visibility` 1 )
        : i _n ( scene_node sc nd )
        = k + k 1
    }
    // what needs all nodes: skins, cameras and lights
    = k 0
    ~ < k n {
        : FbNode x ( vec_at [FbNode] all k )
        : i mk ( vec_at [i] made k )
        ? >= mk 0 { ( __skin_of ( vec_at [FbMade] . work made mk ) . x node all number sp sc e ) } {}
        ( __attribute_of w . x object . x node sp . look blender sc )
        = k + k 1
    }
    ~ a takes {
        ( __anim_of a all made . work made sp sc . e ask )
        ? . . e ask over { ( fb_fail e KEYS_OVER ) ^ } {}
    }
    ( tex_tell_missing . look pool sc )
}

// The model a model hangs under, in the list of models.
@ __parent FbFile w i object ( Vec i ) number i self → i {
    : i n ( fb_outs w object )
    : ~ i k 0
    ~ < k n {
        : FbConn c ( fb_out w object k )
        ? & < . c prop 0 ( fb_is_kind w . c dst @ FbKind { FbModel } ) {
            : i p ( vec_at [i] number . c dst )
            ^ ? == p self -1 p
        } {}
        = k + k 1
    }
    ^ -1
}

@ __node_of s name i parent What what Trs r → SceneNode {
    : ~ SceneNode n ( scene_node_new name parent what )
    = . n t . r t
    = . n r . r r
    = . n s . r s
    ^ n
}

// ── meshes ──

@ __uv_names FbDoc d i rec → ( Vec String ) {
    : ( Vec String ) out ( vec_new [String] )
    : ~ i r ( fb_named d ( fb_first d rec ) `LayerElementUV` )
    ~ >= r 0 {
        ( vec_push [String] out ( fb_text d ( fb_child d r `Name` ) 0 ) )
        = r ( fb_named d ( fb_next d r ) `LayerElementUV` )
    }
    ^ out
}

@ __same_list ( Vec i ) a ( Vec i ) b → b { ^ ( vec_eq [i] a b \ i x i y → b { ^ == x y } ) }

@ __same_place Aff a Aff b → b {
    ^ == 0.0 + + + ( v3_dist . a x . b x ) ( v3_dist . a y . b y ) ( v3_dist . a z . b z ) ( v3_dist . a t . b t )
}

// The mesh a model shows, as a number in `work`'s list; -1 for none.
// Among so many of a geometry's meshes one with the same materials and place is looked for;
// beyond them a model gets a mesh of its own.
: i VARIANT_MOST 256

@ __mesh_of FbFile w i object FbWork work inout FbLook look FbSpace sp inout Scene sc inout FbState e → i {
    : i g ( fb_in_of w object @ FbKind { FbGeometry } )
    ? < g 0 { ^ -1 } {}
    : i rec . ( fb_obj w g ) rec
    ? < ( fb_child . w d rec `PolygonVertexIndex` ) 0 { ^ -1 } {}
    : FbObj o ( fb_obj w object )
    : V3 gt ( fb_v3 w o `GeometricTranslation` ( v3_zero ) )
    : V3 gr ( fb_v3 w o `GeometricRotation` ( v3_zero ) )
    : V3 gs ( fb_v3 w o `GeometricScaling` ( v3_all 1.0 ) )
    : f u . sp unit
    : Aff inner ( aff_trs gt ( quat_euler gr 0 ) gs )
    : Aff place @ Aff { ( v3_scale . inner x u ) ( v3_scale . inner y u ) ( v3_scale . inner z u ) ( v3_scale . inner t u ) }
    : ( Vec i ) mats ( fb_all_in w object @ FbKind { FbMaterial } )
    : i last ( _fb_get . work by_geometry g )
    : ~ i was last
    : ~ i steps 0
    ~ & >= was 0 < steps VARIANT_MOST {
        : FbMade m ( vec_at [FbMade] . work made was )
        ? & ( __same_list . m materials mats ) ( __same_place . m place place ) { ^ was } {}
        = was ( vec_at [i] . work before was )
        = steps + steps 1
    }
    : i slots ( vec_len [i] mats )
    : ~ Poly poly ( fb_polygons . w d rec slots e )
    ? ( fb_bad e ) { ^ -1 } {}
    = . poly place place
    = . look uv_names ( __uv_names . w d rec )
    // bounded: a slot is a connection of the file
    : ( Vec i ) numbers ( vec_with_cap [i] slots )
    ~ m mats { ( vec_push [i] numbers ( __material_of w m work look sc ) ) }
    : i np / ( vec_len [f32] . poly pos ) 3
    : ( Vec FbCluster ) clusters ( fb_clusters w g e )
    : ( Vec FbChannel ) channels ( fb_channels w g . look blender e )
    : ~ Mesh mesh ( mesh_new ( string_data ( __mesh_name w g object ) ) )
    : PolyFrom from ( poly_from )
    ( poly_parts poly . mesh parts from )
    : Bonds bonds ( bonds_new ? > ( vec_len [FbCluster] clusters ) 0 np 0 )
    : ~ i j 0
    ~ < j ( vec_len [FbCluster] clusters ) {
        : FbCluster c ( vec_at [FbCluster] clusters j )
        : ~ i x 0
        ~ & < x ( vec_len [i32] . c point ) < x ( vec_len [f] . c weight ) {
            : i pt # i ( vec_at [i32] . c point x )
            ? & >= pt 0 < pt np { ( bonds_add bonds pt j ( vec_at [f] . c weight x ) ) } {}
            = x + x 1
        }
        = j + j 1
    }
    = j 0
    : i nb ( vec_len [FbCluster] clusters )
    ~ < j ( vec_len [Part] . mesh parts ) {
        : i mat ?? ( vec_get [i] numbers ( vec_at [i] . from of j ) ) { T x → x F → -1 }
        : ( Vec i32 ) point ( vec_at [( Vec i32 )] . from points j )
        : b _u ( vec_update [Part] . mesh parts j \ inout Part p → v {
            = . p material mat
            ? > nb 0 { ( bonds_into bonds p point nb ) } {}
        } )
        = j + j 1
    }
    ( __shapes_into w channels from np place mesh e )
    ? ( fb_bad e ) { ^ -1 } {}
    : i number ( vec_len [FbMade] . work made )
    ( vec_push [FbMade] . work made @ FbMade { g mats place ( scene_mesh sc mesh ) clusters channels } )
    ( vec_push [i] . work before last )
    : ?i _o ( map_set [i i] . work by_geometry g number \ i x → i { ^ ( hash_untrusted_int x ) } \ i x i y → b { ^ == x y } )
    ^ number
}

@ __mesh_name FbFile w i geometry i object → String {
    : String a ( fb_name w geometry )
    ^ ? > ( string_len a ) 0 a ( fb_name w object )
}

// The material as the scene has it. Which set of coordinates a texture is read by
// is told by name, so meshes that have their sets in another order may need it
// once more.
@ __material_of FbFile w i material FbWork work inout FbLook look inout Scene sc → i {
    : i first ( _fb_get . work materials material )
    : ~ i at first
    : ~ i last -1
    ~ >= at 0 {
        : FbWorn x ( vec_at [FbWorn] . work worn at )
        : ~ b same T
        : ~ i j 0
        ~ < j ( vec_len [String] . x asked ) {
            ? != ( vec_at [i] . x sets j ) ( fb_set_of look ( vec_at [String] . x asked j ) ) { = same F } {}
            = j + j 1
        }
        ? same { ^ . x number } {}
        = last at
        = at . x next
    }
    ( vec_clear [String] . look asked )
    : i number ( scene_material sc ( fb_material w material look sc ) )
    : ( Vec i ) sets ( vec_new [i] )
    ~ q . look asked { ( vec_push [i] sets ( fb_set_of look q ) ) }
    : i k ( vec_len [FbWorn] . work worn )
    // bounded: the names of sets that one material asks for
    ( vec_push [FbWorn] . work worn @ FbWorn { number ( vec_clone [String] . look asked ) sets -1 } )
    ? < first 0 { ( _fb_put . work materials material k ) } {
        : ~ FbWorn x ( vec_at [FbWorn] . work worn last )
        = . x next k
        ( vec_put [FbWorn] . work worn last x )
    }
    ^ number
}

// The blend shapes of all channels, one after the other, as morph targets.
@ __shapes_into FbFile w ( Vec FbChannel ) channels PolyFrom from i np Aff place inout Mesh mesh inout FbState e → v {
    ~ c channels {
        ( shape_weights . c full . c percent . mesh weights )
        : ~ i k 0
        ~ < k ( vec_len [i] . c shapes ) {
            : i s ( vec_at [i] . c shapes k )
            : ( Vec f32 ) dp ( fb_shape . w d s np `Vertices` . c share e )
            : ( Vec f32 ) dn ( fb_shape . w d s np `Normals` . c share e )
            : ~ i j 0
            ~ < j ( vec_len [Part] . mesh parts ) {
                : ( Vec i32 ) point ( vec_at [( Vec i32 )] . from points j )
                ? & ( fb_may e ( vec_len [i32] point ) 24 ) ( fb_may e ( _tx_name_room ( string_len ( vec_at [String] . c names k ) ) ) 1 ) {} { ^ }
                : Morph m @ Morph {
                    // bounded: asked for on the line above
                    ( _tx_name ( string_bytes ( vec_at [String] . c names k ) ) ) ( poly_deltas dp point place )
                    ? == ( vec_len [f32] dn ) 0 ( vec_new [f32] ) ( poly_normal_deltas dn point . ( vec_at [Part] . mesh parts j ) nrm place )
                }
                ( vec_push [Morph] . ( vec_at [Part] . mesh parts j ) morphs m )
                = j + j 1
            }
            = k + k 1
        }
    }
}

// ── skins ──

@ __skin_of FbMade m i node ( Vec FbNode ) all ( Vec i ) number FbSpace sp inout Scene sc inout FbState e → v {
    : i n ( vec_len [FbCluster] . m clusters )
    ? == n 0 { ^ } {}
    // (each mesh that is worn has a skeleton of its own)
    ? ( fb_may e + n 1 56 ) {} { ^ }
    // bounded: asked for just now
    : ( Vec i ) joints ( vec_with_cap [i] + n 1 )
    // bounded: asked for just now
    : ( Vec f32 ) bind ( vec_with_cap [f32] * 12 + n 1 )
    ~ c . m clusters {
        ( vec_push [i] joints . ( vec_at [FbNode] all ( vec_at [i] number . c bone ) ) node )
        ( __push_aff bind . c bind . sp unit )
    }
    // the last joint is the mesh's own node, for the points no bone holds
    ( vec_push [i] joints node )
    ( __push_aff bind ( aff_one ) 1.0 )
    : ~ SceneNode nd ( vec_at [SceneNode] . sc nodes node )
    // bounded: the name of a node of the file, once for each skin, which has asked for more
    = . nd skin ( scene_skin sc @ Skin { ( string_clone . nd name ) joints bind -1 } )
    ( vec_put [SceneNode] . sc nodes node nd )
}

@ __push_aff ( Vec f32 ) v Aff m f unit → v { ( push3 v . m x ) ( push3 v . m y ) ( push3 v . m z ) ( push3 v ( v3_scale . m t unit ) ) }

// ── cameras and lights ──

@ __attribute_of FbFile w i object i node FbSpace sp b blender inout Scene sc → v {
    : i a ( fb_in_of w object @ FbKind { FbAttribute } )
    ? < a 0 { ^ } {}
    : FbObj o ( fb_obj w a )
    : String name ( fb_name w object )
    ? ( fb_class_is w a `Camera` ) {
        : i c ( scene_camera sc ( __camera w o ( string_data name ) sp blender ) )
        // (it looks along +X)
        : i _n ( scene_node sc ( __node_of ( string_data name ) node ( camera_at c ) @ Trs { ( v3_zero ) ( quat_euler ( v3 0.0 -90.0 0.0 ) 0 ) ( v3_all 1.0 ) } ) )
    } {}
    ? ( fb_class_is w a `Light` ) {
        : i l ( scene_light sc ( __light w o ( string_data name ) ) )
        // (it shines along -Y)
        : i _n ( scene_node sc ( __node_of ( string_data name ) node ( light_at l ) @ Trs { ( v3_zero ) ( quat_euler ( v3 -90.0 0.0 0.0 ) 0 ) ( v3_all 1.0 ) } ) )
    } {}
}

@ __half_tan f deg → f { ^ ( float_tan * ( f_clamp deg 0.01 179.0 ) 0.008726646259971648 ) }

@ __camera FbFile w FbObj o s name FbSpace sp b blender → Camera {
    : f film_w ( f_max 1.0e-6 ( fb_f w o `FilmWidth` 0.816 ) )
    : f film_h ( f_max 1.0e-6 * ( fb_f w o `FilmHeight` 0.612 ) ( fb_f w o `FilmSqueezeRatio` 1.0 ) )
    : f aw ( fb_f w o `AspectWidth` ( fb_f w o `AspectW` 0.0 ) )
    : f ah ( fb_f w o `AspectHeight` ( fb_f w o `AspectH` 0.0 ) )
    : i am ( fb_i w o `AspectRatioMode` 0 )
    : f film / film_w film_h
    : f aspect ? & > aw 0.0 > ah 0.0 ? == am 3 / 1.0 ah ? == am 4 aw / aw ah film
    // which way of the film the picture fills
    : i fit0 ( fb_i w o `GateFit` 0 )
    : i fit ? == fit0 3 ? > aspect film 2 1 ? == fit0 4 ? < aspect film 2 1 fit0
    : f gate_h ? == fit 2 / film_w aspect film_h
    : i mode ( fb_i w o `ApertureMode` 2 )
    : f fov ( fb_f w o `FieldOfView` 25.114999771118164 )
    : f tan_y ? == mode 0 ( __half_tan ( fb_f w o `FieldOfViewY` 40.0 ) )
    ? == mode 1 / ( __half_tan fov ) aspect
    ? == mode 2 ( __half_tan fov )
    / * 12.7 gate_h ( f_max 0.01 ( fb_f w o `FocalLength` 34.89 ) )
    : ~ Camera c ( camera_new name * 2.0 ( float_atan2 tan_y 1.0 ) )
    = . c aspect aspect
    = . c near ( f_max 1.0e-6 * . sp unit ( fb_f w o `NearPlane` 10.0 ) )
    = . c far ( f_max 0.0 * . sp unit ( fb_f w o `FarPlane` 4000.0 ) )
    ? == 1 ( fb_i w o `CameraProjectionType` 0 ) {
        // (the zoom counts thirty units; Blender's file has it in units of its own)
        : f across * ( fb_f w o `OrthoZoom` 1.0 ) ? blender 1.0 * 30.0 . sp unit
        = . c half_height ( f_max 1.0e-9 * 0.5 ? == fit 2 / across aspect across )
    } {}
    = . c focus ( f_max 1.0e-6 * . sp unit ( fb_f w o `FocusDistance` 200.0 ) )
    ^ c
}

@ __light FbFile w FbObj o s name → Light {
    : i type ( fb_i w o `LightType` 0 )
    : LightKind kind ?? type { 1 → @ LightKind { Sun } 2 → @ LightKind { Spot } 3 → @ LightKind { Quad } _ → @ LightKind { Point } }
    // (a hundred per cent is one)
    : ~ Light l ( light_new name kind ( v3_max ( v3_zero ) ( fb_v3 w o `Color` ( v3_all 1.0 ) ) ) ( f_max 0.0 * 0.01 ( fb_f w o `Intensity` 100.0 ) ) )
    : f outer ( fb_f w o `OuterAngle` ( fb_f w o `Cone angle` 45.0 ) )
    : f inner ( fb_f w o `InnerAngle` ( fb_f w o `HotSpot` outer ) )
    = . l outer * ( f_clamp outer 0.0 179.0 ) 0.008726646259971648
    = . l inner ( f_min . l outer * ( f_max inner 0.0 ) 0.008726646259971648 )
    ^ l
}

// ── animation ──

@ __anim_of FbTake a ( Vec FbNode ) all ( Vec i ) made ( Vec FbMade ) meshes FbSpace sp inout Scene sc inout Budget room → v {
    : ( Vec Motion ) out ( vec_new [Motion] )
    : ?FbTake take @ ?FbTake { T a }
    : f t0 . a start
    : ~ i k 0
    ~ < k ( vec_len [FbNode] all ) {
        : FbNode x ( vec_at [FbNode] all k )
        : ( Vec f ) t ( vec_new [f] )
        ? ( fb_node_times all k a room t ) {
            // (what no curve moves stands in one place: one moment tells it)
            // bounded: one moment
            : ( Vec f ) when ? > ( vec_len [f] t ) 0 ( __from_start t a ) ( vec_zeroed [f] 1 )
            : SceneNode nd ( vec_at [SceneNode] . sc nodes . x node )
            ( keys_of_node . x node @ Trs { . nd t . nd r . nd s } when room out \ f s → Trs { ^ ( fb_node_at all k take + s t0 sp ) } )
            ? >= . x helper 0 {
                : SceneNode hd ( vec_at [SceneNode] . sc nodes . x helper )
                ( keys_of_node . x helper @ Trs { . hd t . hd r . hd s } when room out \ f s → Trs { ^ ( fb_helper_at all k take + s t0 . sp unit ) } )
            } {}
        } {}
        : i mk ( vec_at [i] made k )
        ? >= mk 0 {
            : ( Vec FbChannel ) ch . ( vec_at [FbMade] meshes mk ) channels
            : ( Vec f ) tw ( vec_new [f] )
            : ~ i targets 0
            : ~ b told F
            ~ c ch { = told | told ( fb_is_told a . c channel . c prop ) ( fb_times_of a . c channel . c prop room tw ) = targets + targets ( vec_len [i] . c shapes ) }
            ? told {
                // (a channel no curve moves stays as it is)
                : ( Vec f ) rest . ( vec_at [Mesh] . sc meshes . ( vec_at [FbMade] meshes mk ) mesh ) weights
                // bounded: one moment
                ( keys_of_weights . x node targets ? > ( vec_len [f] tw ) 0 ( __from_start tw a ) ( vec_zeroed [f] 1 ) room out \ f s → ( Vec f ) { ^ ( __weights_at a ch rest + s t0 ) } )
            } {}
        } {}
        ? . room over { ^ } {}
        = k + k 1
    }
    // bounded: the name of a take of the file
    ? > ( vec_len [Motion] out ) 0 { : i _a ( scene_anim sc @ Anim { ( string_clone . a name ) out } ) } {}
}

@ __weights_at FbTake a ( Vec FbChannel ) channels ( Vec f ) rest f t → ( Vec f ) {
    // bounded: the weights at one moment, a temporary
    : ( Vec f ) out ( vec_with_cap [f] ( vec_len [f] rest ) )
    ~ c channels {
        ? < ( fb_track_of a . c channel . c prop ) 0 {
            : i n ( vec_len [i] . c shapes )
            : ~ i k 0
            ~ < k n { ( vec_push [f] out ( vec_at [f] rest ( vec_len [f] out ) ) ) = k + k 1 }
        } { ( shape_weights . c full . ( fb_value_at a . c channel . c prop t ( v3_zero ) ) x out ) }
    }
    ^ out
}

// Times counted from the take's start, its start and end among them.
@ __from_start ( Vec f ) t FbTake a → ( Vec f ) {
    // bounded: the times that were asked for, and two
    : ( Vec f ) out ( vec_with_cap [f] + 2 ( vec_len [f] t ) )
    ( vec_push [f] out 0.0 )
    ~ x t { ( vec_push [f] out - x . a start ) }
    ? > . a end . a start { ( vec_push [f] out - . a end . a start ) } {}
    ^ out
}
