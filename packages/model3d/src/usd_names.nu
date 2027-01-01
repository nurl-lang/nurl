// model3d/usd_names.nu — the names and the paths of a USD stage as numbers, the
// same in every layer: two names are one when their numbers are.
//
// 0 is no name and no path. The names that readers ask for have fixed numbers,
// the US_ constants. A path is its parent's number and its last name; a
// variant's last name is `{set=choice}`, a property's stands behind a dot.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/hashmap.nu`
$ `textscan.nu`
$ `stdlib/std/hash_keyed.nu`

: i US_DEFAULT 1
: i US_TIME_SAMPLES 2
: i US_CONNECTION_PATHS 3
: i US_TARGET_PATHS 4
: i US_INTERPOLATION 5
: i US_ELEMENT_SIZE 6
: i US_REFERENCES 7
: i US_PAYLOAD 8
: i US_INHERIT_PATHS 9
: i US_SPECIALIZES 10
: i US_VARIANT_SELECTION 11
: i US_VARIANT_SET_NAMES 12
: i US_API_SCHEMAS 13
: i US_INSTANCEABLE 14
: i US_ACTIVE 15
: i US_SUB_LAYERS 16
: i US_SUB_LAYER_OFFSETS 17
: i US_DEFAULT_PRIM 18
: i US_METERS_PER_UNIT 19
: i US_UP_AXIS 20
: i US_TIME_CODES_PER_SECOND 21
: i US_FRAMES_PER_SECOND 22
: i US_START_TIME_CODE 23
: i US_END_TIME_CODE 24
: i US_SPECIFIER 25
: i US_TYPE_NAME 26
: i US_PRIM_CHILDREN 27
: i US_PROPERTIES 28
: i US_WEIGHT 29
: i US_UNAUTHORED_VALUES_INDEX 30
: i US_T_MESH 31
: i US_T_XFORM 32
: i US_T_SCOPE 33
: i US_T_MATERIAL 34
: i US_T_SHADER 35
: i US_T_NODE_GRAPH 36
: i US_T_GEOM_SUBSET 37
: i US_T_SKEL_ROOT 38
: i US_T_SKELETON 39
: i US_T_SKEL_ANIMATION 40
: i US_T_BLEND_SHAPE 41
: i US_T_CAMERA 42
: i US_T_POINT_INSTANCER 43
: i US_T_CUBE 44
: i US_T_SPHERE 45
: i US_T_CYLINDER 46
: i US_T_CONE 47
: i US_T_CAPSULE 48
: i US_T_PLANE 49
: i US_T_DISTANT_LIGHT 50
: i US_T_SPHERE_LIGHT 51
: i US_T_RECT_LIGHT 52
: i US_T_DISK_LIGHT 53
: i US_T_CYLINDER_LIGHT 54
: i US_T_DOME_LIGHT 55
: i US_T_DOME_LIGHT_1 56
: i US_T_POINTS 57
: i US_T_BASIS_CURVES 58
: i US_POINTS 59
: i US_FACE_VERTEX_COUNTS 60
: i US_FACE_VERTEX_INDICES 61
: i US_NORMALS 62
: i US_PRIMVARS_NORMALS 63
: i US_PRIMVARS_NORMALS_INDICES 64
: i US_ORIENTATION 65
: i US_HOLE_INDICES 66
: i US_SUBDIVISION_SCHEME 67
: i US_DOUBLE_SIDED 68
: i US_PRIMVARS_DISPLAY_COLOR 69
: i US_PRIMVARS_DISPLAY_COLOR_INDICES 70
: i US_PRIMVARS_DISPLAY_OPACITY 71
: i US_PRIMVARS_DISPLAY_OPACITY_INDICES 72
: i US_CREASE_INDICES 73
: i US_CREASE_LENGTHS 74
: i US_CREASE_SHARPNESSES 75
: i US_CORNER_INDICES 76
: i US_CORNER_SHARPNESSES 77
: i US_INTERPOLATE_BOUNDARY 78
: i US_XFORM_OP_ORDER 79
: i US_VISIBILITY 80
: i US_PURPOSE 81
: i US_MATERIAL_BINDING 82
: i US_MATERIAL_BINDING_PREVIEW 83
: i US_MATERIAL_BINDING_FULL 84
: i US_FAMILY_NAME 85
: i US_ELEMENT_TYPE 86
: i US_INDICES 87
: i US_SIZE 88
: i US_RADIUS 89
: i US_HEIGHT 90
: i US_LENGTH 91
: i US_AXIS 92
: i US_WIDTH 93
: i US_PROTO_INDICES 94
: i US_PROTOTYPES 95
: i US_POSITIONS 96
: i US_ORIENTATIONS 97
: i US_ORIENTATIONSF 98
: i US_SCALES 99
: i US_INVISIBLE_IDS 100
: i US_IDS 101
: i US_INACTIVE_IDS 102
: i US_FOCAL_LENGTH 103
: i US_HORIZONTAL_APERTURE 104
: i US_VERTICAL_APERTURE 105
: i US_HORIZONTAL_APERTURE_OFFSET 106
: i US_VERTICAL_APERTURE_OFFSET 107
: i US_CLIPPING_RANGE 108
: i US_PROJECTION 109
: i US_F_STOP 110
: i US_FOCUS_DISTANCE 111
: i US_SKEL_SKELETON 112
: i US_SKEL_ANIMATION_SOURCE 113
: i US_SKEL_JOINTS 114
: i US_SKEL_BLEND_SHAPES 115
: i US_SKEL_BLEND_SHAPE_TARGETS 116
: i US_PRIMVARS_SKEL_JOINT_INDICES 117
: i US_PRIMVARS_SKEL_JOINT_WEIGHTS 118
: i US_PRIMVARS_SKEL_GEOM_BIND_TRANSFORM 119
: i US_JOINTS 120
: i US_BIND_TRANSFORMS 121
: i US_REST_TRANSFORMS 122
: i US_TRANSLATIONS 123
: i US_ROTATIONS 124
: i US_BLEND_SHAPES 125
: i US_BLEND_SHAPE_WEIGHTS 126
: i US_OFFSETS 127
: i US_NORMAL_OFFSETS 128
: i US_POINT_INDICES 129
: i US_OUTPUTS_SURFACE 130
: i US_OUTPUTS_MTLX_SURFACE 131
: i US_INFO_ID 132
: i US_INPUTS_FILE 133
: i US_INPUTS_ST 134
: i US_INPUTS_VARNAME 135
: i US_INPUTS_WRAP_S 136
: i US_INPUTS_WRAP_T 137
: i US_INPUTS_SCALE 138
: i US_INPUTS_BIAS 139
: i US_INPUTS_SOURCE_COLOR_SPACE 140
: i US_INPUTS_IN 141
: i US_INPUTS_ROTATION 142
: i US_INPUTS_TRANSLATION 143
: i US_INPUTS_FALLBACK 144
: i US_INPUTS_DIFFUSE_COLOR 145
: i US_INPUTS_EMISSIVE_COLOR 146
: i US_INPUTS_USE_SPECULAR_WORKFLOW 147
: i US_INPUTS_SPECULAR_COLOR 148
: i US_INPUTS_METALLIC 149
: i US_INPUTS_ROUGHNESS 150
: i US_INPUTS_CLEARCOAT 151
: i US_INPUTS_CLEARCOAT_ROUGHNESS 152
: i US_INPUTS_OPACITY 153
: i US_INPUTS_OPACITY_THRESHOLD 154
: i US_INPUTS_IOR 155
: i US_INPUTS_NORMAL 156
: i US_INPUTS_OCCLUSION 157
: i US_NONE 158
: i US_LEFT_HANDED 159
: i US_CONSTANT 160
: i US_UNIFORM 161
: i US_VERTEX 162
: i US_VARYING 163
: i US_FACE_VARYING 164
: i US_INVISIBLE 165
: i US_GUIDE 166
: i US_PROXY 167
: i US_ORTHOGRAPHIC 168
: i US_T_X 169
: i US_T_Y 170
: i US_T_Z 171
: i US_HELD 172
: i US_T_USD_PREVIEW_SURFACE 173
: i US_T_USD_UVTEXTURE 174
: i US_T_USD_TRANSFORM2D 175
: i US_TRUE 176
: i US_BIND_MATERIAL_AS 177
: i US_STRONGER_THAN_DESCENDANTS 178
: i US_RAW 179
: i US_BLACK 180
: i US_CLAMP 181
: i US_MIRROR 182
: i US_REPEAT 183
: i US_USE_METADATA 184
: i US_S_RGB 185
: i US_INPUTS_COLOR 186
: i US_INPUTS_INTENSITY 187
: i US_INPUTS_EXPOSURE 188
: i US_INPUTS_NORMALIZE 189
: i US_INPUTS_ENABLE_COLOR_TEMPERATURE 190
: i US_INPUTS_COLOR_TEMPERATURE 191
: i US_INPUTS_ANGLE 192
: i US_INPUTS_RADIUS 193
: i US_INPUTS_WIDTH 194
: i US_INPUTS_HEIGHT 195
: i US_INPUTS_LENGTH 196
: i US_INPUTS_TEXTURE_FILE 197
: i US_INPUTS_SHAPING_CONE_ANGLE 198
: i US_INPUTS_SHAPING_CONE_SOFTNESS 199
: i US_COLOR 200
: i US_INTENSITY 201
: i US_EXPOSURE 202
: i US_NORMALIZE 203
: i US_ANGLE 204
: i US_TEXTURE_FILE 205
: i US_CATMULL_CLARK 206
: i US_EDGE_ONLY 207

: UsNames {
    ( Vec String ) text
    ( Vec i ) slot  // open addressing: a name's number, 0 for free
    ( Vec i ) above  // of a path: its parent
    ( Vec i ) last  // …and twice the number of its last name, one more for a property
    ( Vec i ) deep  // …and how many names it has
    ( HashMap i i ) path
}

@ us_names → UsNames {
    // bounded: 1024
    : ~ UsNames n @ UsNames { ( vec_new [String] ) ( vec_zeroed [i] 1024 ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( map_new [i i] ) }
    ( vec_push [String] . n text ( string_new ) )
    ( __fixed n `default timeSamples connectionPaths targetPaths interpolation elementSize references payload inheritPaths` )
    ( __fixed n `specializes variantSelection variantSetNames apiSchemas instanceable active subLayers subLayerOffsets` )
    ( __fixed n `defaultPrim metersPerUnit upAxis timeCodesPerSecond framesPerSecond startTimeCode endTimeCode specifier` )
    ( __fixed n `typeName primChildren properties weight unauthoredValuesIndex Mesh Xform Scope Material Shader NodeGraph` )
    ( __fixed n `GeomSubset SkelRoot Skeleton SkelAnimation BlendShape Camera PointInstancer Cube Sphere Cylinder Cone Capsule` )
    ( __fixed n `Plane DistantLight SphereLight RectLight DiskLight CylinderLight DomeLight DomeLight_1 Points BasisCurves` )
    ( __fixed n `points faceVertexCounts faceVertexIndices normals primvars:normals primvars:normals:indices orientation` )
    ( __fixed n `holeIndices subdivisionScheme doubleSided primvars:displayColor primvars:displayColor:indices` )
    ( __fixed n `primvars:displayOpacity primvars:displayOpacity:indices creaseIndices creaseLengths creaseSharpnesses` )
    ( __fixed n `cornerIndices cornerSharpnesses interpolateBoundary xformOpOrder visibility purpose material:binding` )
    ( __fixed n `material:binding:preview material:binding:full familyName elementType indices size radius height length axis` )
    ( __fixed n `width protoIndices prototypes positions orientations orientationsf scales invisibleIds ids inactiveIds` )
    ( __fixed n `focalLength horizontalAperture verticalAperture horizontalApertureOffset verticalApertureOffset clippingRange` )
    ( __fixed n `projection fStop focusDistance skel:skeleton skel:animationSource skel:joints skel:blendShapes` )
    ( __fixed n `skel:blendShapeTargets primvars:skel:jointIndices primvars:skel:jointWeights primvars:skel:geomBindTransform` )
    ( __fixed n `joints bindTransforms restTransforms translations rotations blendShapes blendShapeWeights offsets normalOffsets` )
    ( __fixed n `pointIndices outputs:surface outputs:mtlx:surface info:id inputs:file inputs:st inputs:varname inputs:wrapS` )
    ( __fixed n `inputs:wrapT inputs:scale inputs:bias inputs:sourceColorSpace inputs:in inputs:rotation inputs:translation` )
    ( __fixed n `inputs:fallback inputs:diffuseColor inputs:emissiveColor inputs:useSpecularWorkflow inputs:specularColor` )
    ( __fixed n `inputs:metallic inputs:roughness inputs:clearcoat inputs:clearcoatRoughness inputs:opacity` )
    ( __fixed n `inputs:opacityThreshold inputs:ior inputs:normal inputs:occlusion none leftHanded constant uniform vertex` )
    ( __fixed n `varying faceVarying invisible guide proxy orthographic X Y Z held UsdPreviewSurface UsdUVTexture UsdTransform2d` )
    ( __fixed n `true bindMaterialAs strongerThanDescendants raw black clamp mirror repeat useMetadata sRGB inputs:color` )
    ( __fixed n `inputs:intensity inputs:exposure inputs:normalize inputs:enableColorTemperature inputs:colorTemperature` )
    ( __fixed n `inputs:angle inputs:radius inputs:width inputs:height inputs:length inputs:texture:file` )
    ( __fixed n `inputs:shaping:cone:angle inputs:shaping:cone:softness color intensity exposure normalize angle texture:file` )
    ( __fixed n `catmullClark edgeOnly` )
    // path 0 is none, path 1 the root
    ( vec_push [i] . n above 0 ) ( vec_push [i] . n last 0 ) ( vec_push [i] . n deep 0 )
    ( vec_push [i] . n above 0 ) ( vec_push [i] . n last 0 ) ( vec_push [i] . n deep 0 )
    ^ n
}

: i US_ROOT 1

@ __fixed inout UsNames n s words → v {
    : ( Vec String ) w ( string_split ( string_from words ) ` ` )
    ~ x w { : i _k ( us_name n ( string_bytes x ) ) }
}

// A name's number; 0 where nobody has said it.
@ us_name_said UsNames n ( Slice u ) name → i {
    ? == 0 ( slice_len [u] name ) { ^ 0 } {}
    : i mask - ( vec_len [i] . n slot ) 1
    : ~ i h & ( hash_untrusted_bytes name ) mask
    ~ T {
        : i k ( vec_at [i] . n slot h )
        ? | == k 0 ( slice_bytes_eq ( string_bytes ( vec_at [String] . n text k ) ) name ) { ^ k } {}
        = h & + h 1 mask
    }
    ^ 0
}

// A name's number, a new one for a new name.
@ us_name inout UsNames n ( Slice u ) name → i {
    ? == 0 ( slice_len [u] name ) { ^ 0 } {}
    ? > * 2 ( vec_len [String] . n text ) ( vec_len [i] . n slot ) { ( __more_slots n ) } {}
    : i mask - ( vec_len [i] . n slot ) 1
    : ~ i h & ( hash_untrusted_bytes name ) mask
    ~ T {
        : i k ( vec_at [i] . n slot h )
        ? == k 0 {
            : i new ( vec_len [String] . n text )
            ( vec_push [String] . n text ( string_from_slice name 0 ( slice_len [u] name ) ) )
            ( vec_put [i] . n slot h new )
            ^ new
        } {}
        ? ( slice_bytes_eq ( string_bytes ( vec_at [String] . n text k ) ) name ) { ^ k } {}
        = h & + h 1 mask
    }
    ^ 0
}

@ us_name_of inout UsNames n s text → i { ^ ( us_name n ( slice_of_str text ) ) }

@ __more_slots inout UsNames n → v {
    : i size * 2 ( vec_len [i] . n slot )
    // bounded: two or four for each name of the file
    : ( Vec i ) slot ( vec_zeroed [i] size )
    : ~ i k 1
    ~ < k ( vec_len [String] . n text ) {
        : ~ i h & ( hash_untrusted_bytes ( string_bytes ( vec_at [String] . n text k ) ) ) - size 1
        ~ != 0 ( vec_at [i] slot h ) { = h & + h 1 - size 1 }
        ( vec_put [i] slot h k )
        = k + k 1
    }
    = . n slot slot
}

// …as what a thing in a scene is called.
// bounded: one name; what it is kept for asks for it
@ us_text_name UsNames n i name → String { ^ ( _tx_name ( string_bytes ( us_text n name ) ) ) }

@ us_text_len UsNames n i name → i { ^ ? & > name 0 < name ( vec_len [String] . n text ) ( string_len ( vec_at [String] . n text name ) ) 0 }

@ us_text UsNames n i name → String {
    // bounded: one name, to look at it
    ^ ? & > name 0 < name ( vec_len [String] . n text ) ( string_clone ( vec_at [String] . n text name ) ) ( string_new )
}

// ── paths ──

: i US_DEEP 400

@ __path_step inout UsNames n i parent i last → i {
    : i key | << parent 32 last
    ?? ( map_get [i i] . n path key \ i x → i { ^ ( hash_untrusted_int x ) } \ i x i y → b { ^ == x y } ) { T v → { ^ v } F → {} }
    ? >= ( vec_at [i] . n deep parent ) US_DEEP { ^ 0 } {}
    : i k ( vec_len [i] . n above )
    ( vec_push [i] . n above parent )
    ( vec_push [i] . n last last )
    ( vec_push [i] . n deep + 1 ( vec_at [i] . n deep parent ) )
    : ?i _o ( map_set [i i] . n path key k \ i x → i { ^ ( hash_untrusted_int x ) } \ i x i y → b { ^ == x y } )
    ^ k
}

// The path of a prim or a variant inside another, 0 where either is none.
@ us_child inout UsNames n i parent i name → i { ^ ? | == parent 0 == name 0 0 ( __path_step n parent * 2 name ) }

@ us_property inout UsNames n i parent i name → i { ^ ? | == parent 0 == name 0 0 ( __path_step n parent + 1 * 2 name ) }

@ us_above UsNames n i path → i { ^ ( vec_at [i] . n above path ) }

@ us_last UsNames n i path → i { ^ >> ( vec_at [i] . n last path ) 1 }

@ us_is_property UsNames n i path → b { ^ == 1 & 1 ( vec_at [i] . n last path ) }

// Is the last name a variant's?
@ us_is_variant UsNames n i path → b {
    ? | <= path 1 ( us_is_property n path ) { ^ F } {}
    ^ == 123 ( string_get ( vec_at [String] . n text ( us_last n path ) ) 0 )
}

// The path without the variants it goes through.
@ us_plain inout UsNames n i path → i {
    ? <= path 1 { ^ path } {}
    : i up ( us_plain n ( us_above n path ) )
    ? ( us_is_variant n path ) { ^ up } {}
    ^ ( __path_step n up ( vec_at [i] . n last path ) )
}

// `path` with `from`, which it starts with, exchanged for `to`; 0 where it does
// not start with it.
@ us_moved inout UsNames n i path i from i to → i {
    ? == path from { ^ to } {}
    ? <= path 1 { ^ 0 } {}
    : i up ( us_moved n ( us_above n path ) from to )
    ^ ? == up 0 0 ( __path_step n up ( vec_at [i] . n last path ) )
}

@ us_path_text UsNames n i path → String {
    ? <= path 1 { ^ ( string_from ? == path 1 `/` `` ) } {}
    : ~ String o ( us_path_text n ( us_above n path ) )
    : String t ( us_text n ( us_last n path ) )
    ? ( us_is_property n path ) { ( string_push_char o 46 ) } { ? | | == 1 ( us_above n path ) ( us_is_variant n path ) ( us_is_variant n ( us_above n path ) ) {} { ( string_push_char o 47 ) } }
    ( string_append o t )
    ^ o
}

// A path as it is written: `/A/B`, `/A{set=choice}B.prop`, `../B`, `.prop`,
// told from `here`. 0 for one that is none.
@ us_path inout UsNames n ( Slice u ) text i here → i {
    : i len ( slice_len [u] text )
    : ~ i at 0
    : ~ i p here
    ? == ( slice_byte text 0 ) 47 { = p US_ROOT = at 1 } {}
    ? == len 0 { ^ 0 } {}
    ~ < at len {
        : i c ( slice_byte text at )
        ? == c 47 { = at + at 1 } {
            ? == c 123 {
                : i end ( _slice_index_byte text at len 125 )
                ? >= end len { ^ 0 } {}
                = p ( us_child n p ( us_name n ( slice_window [u] text at - + end 1 at ) ) )
                = at + end 1
            } {
                ? & == c 46 == ( slice_byte text + at 1 ) 46 {
                    = p ? > p 1 ( us_above n p ) 0
                    = at + at 2
                } {
                    : b prop == c 46
                    ? prop { = at + at 1 } {}
                    : i from at
                    ~ & < at len & & != ( slice_byte text at ) 47 != ( slice_byte text at ) 123 & != ( slice_byte text at ) 46 != ( slice_byte text at ) 91 { = at + at 1 }
                    : i name ( us_name n ( slice_window [u] text from - at from ) )
                    ? prop { ? == name 0 { ^ ? == from len p 0 } {} ^ ( us_property n p name ) } {}
                    ? == name 0 { ^ 0 } {}
                    = p ( us_child n p name )
                }
            }
        }
        ? == p 0 { ^ 0 } {}
    }
    ^ p
}
