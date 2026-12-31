// model3d/usd_mesh.nu — a UsdGeomMesh as polygons with attributes, which faces
// wear which material, and the basic shapes.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `deps/vmath/src/vmath.nu`
$ `deps/scene3d/src/scene3d.nu`
$ `fbx_poly.nu`
$ `usd_subdiv.nu`
$ `usd_names.nu`
$ `usd_layer.nu`
$ `usd_value.nu`
$ `usd_stage.nu`
$ `usd_prim.nu`

// (a list between two samples is worked out; one that is there is read as it is)
@ us_f32s_at inout UsStage s UsAttr a f t → ( Vec f32 ) {
    ? < . a layer 0 { ^ ( vec_new [f32] ) } {}
    ? ( us_between a t ) {
        : ( Vec f ) v ( us_nums_at s a t )
        // bounded: half as many bytes as were asked for
        : ( Vec f32 ) out ( vec_with_cap [f32] ( vec_len [f] v ) )
        ~ x v { ( vec_push [f32] out # f32 x ) }
        ^ out
    } {}
    ^ ( us_f32s ( us_layer_bytes s . a layer ) ( vec_at [UsLayer] . s layers . a layer ) ( us_field_at a t ) . s state )
}

@ us_i32s_at inout UsStage s UsPrim p i name f t → ( Vec i32 ) {
    : UsAttr a ( us_attr s p name )
    ? < . a layer 0 { ^ ( vec_new [i32] ) } {}
    ^ ( us_i32s ( us_layer_bytes s . a layer ) ( vec_at [UsLayer] . s layers . a layer ) ( us_field_at a t ) . s state )
}

@ __by i word i or → PolyBy {
    : i w ? == word 0 or word
    ^ ? == w US_CONSTANT @ PolyBy { ByAll } ? == w US_UNIFORM @ PolyBy { ByFace } ? == w US_FACE_VARYING @ PolyBy { ByCorner } ? == w US_VARYING @ PolyBy { ByLine } @ PolyBy { ByPoint }
}

// A primvar as an attribute of `width` numbers, of the `have` its type has.
@ us_primvar inout UsStage s UsPrim p i name i or i have i width f t → PolyAttr {
    : UsAttr a ( us_attr s p name )
    ? | == name 0 ! ( us_has a ) { ^ ( poly_none ) } {}
    : ~ ( Vec f32 ) v ( us_f32s_at s a t )
    ? == 0 ( vec_len [f32] v ) { ^ ( poly_none ) } {}
    ? != have width { = v ( __cut v have width ) } {}
    : String ixn ( us_text . s names name )
    ( string_push_str ixn `:indices` )
    : ( Vec i32 ) ix ( us_i32s_at s p ( us_name . s names ( string_bytes ixn ) ) t )
    ^ ( poly_attr ( __by ( us_prop_word s p name US_INTERPOLATION ) or ) v ix )
}

// The first `to` of every `from` numbers, 1 for those there are not.
@ __cut ( Vec f32 ) v i from i to → ( Vec f32 ) {
    : i n / ( vec_len [f32] v ) from
    // bounded: no more numbers than were read, or half as many again
    : ( Vec f32 ) out ( vec_with_cap [f32] * n to )
    : ~ i k 0
    ~ < k n {
        : ~ i j 0
        ~ < j to { ( vec_push [f32] out ? < j from ( vec_at [f32] v + * k from j ) # f32 1.0 ) = j + j 1 }
        = k + k 1
    }
    ^ out
}

// Is a type one of coordinates in a picture, and of how many numbers? 0: no.
@ __uv_width UsStage s i type → i {
    : String t ( us_text . s names type )
    ? | ( string_starts_with t `texCoord2` ) ( string_starts_with t `float2[` ) { ^ 2 } {}
    ? ( string_starts_with t `texCoord3` ) { ^ 3 } {}
    ^ 0
}

// The mesh's coordinates by name; name 0 asks for the usual ones, but not
// `other`.
@ us_uv inout UsStage s UsPrim p i name i other f t → PolyAttr {
    : ~ i pick 0
    ? != name 0 {
        : ~ String full ( string_from `primvars:` )
        ( string_append full ( us_text . s names name ) )
        = pick ( us_name . s names ( string_bytes full ) )
    } {
        : ( Vec i ) all ( us_props_like s p `primvars:` )
        ~ x all {
            : String xn ( us_text . s names x )
            ? & > ( __uv_width s ( us_prop_type s p x ) ) 0 != x other {
                ? | == pick 0 != 0 ( nurl_str_eq ( string_data xn ) `primvars:st` ) { = pick x } {}
            } {}
        }
    }
    ? == pick 0 { ^ ( poly_none ) } {}
    : i have ( __uv_width s ( us_prop_type s p pick ) )
    : PolyAttr a ( us_primvar s p pick US_CONSTANT ? == have 0 2 have 2 t )
    : ( Slice f32 ) v ( slice_from_vec [f32] . a val )
    : ~ i k 1
    ~ < k ( slice_len [f32] v ) { ( slice_put [f32] v k # f32 - 1.0 # f ( slice_at [f32] v k ) ) = k + k 2 }
    ^ a
}

// The colours of a mesh that wears no material, or one that asks for them.
@ us_colors inout UsStage s UsPrim p Poly m f t → PolyAttr {
    : PolyAttr c ( us_primvar s p US_PRIMVARS_DISPLAY_COLOR US_CONSTANT 3 4 t )
    ? ( poly_has c ) {} { ^ ( poly_none ) }
    : PolyAttr o ( us_primvar s p US_PRIMVARS_DISPLAY_OPACITY US_CONSTANT 1 1 t )
    ? & ( poly_has o ) ( us_stage_may s ( vec_len [i32] . m corner ) 16 ) { ^ ( poly_with_alpha m c o ) } {}
    ^ c
}

// The one colour of a basic shape; none where it has none.
@ us_one_color inout UsStage s UsPrim p f t → ( Vec f32 ) {
    : ( Vec f32 ) c . ( us_primvar s p US_PRIMVARS_DISPLAY_COLOR US_CONSTANT 3 4 t ) val
    : ( Vec f32 ) o . ( us_primvar s p US_PRIMVARS_DISPLAY_OPACITY US_CONSTANT 1 1 t ) val
    : ( Vec f32 ) out ( vec_new [f32] )
    ? < ( vec_len [f32] c ) 4 { ^ out } {}
    ( vec_extend_range [f32] out c 0 3 )
    ( vec_push [f32] out ?? ( vec_get [f32] o 0 ) { T x → x F → # f32 1.0 } )
    ^ out
}

// `smooth`: the normals are to be made, as the file has none.
: UsCage { Poly m b smooth }

// How many steps of subdivision a Catmull-Clark surface gets: fewer the more
// faces it has, `most` at most.
@ us_steps i faces i most → i {
    : i n ? <= faces 6000 2 ? <= faces 100000 1 0
    ^ ? < n most n most
}

// The creases, the corners and the border rule of a subdivision surface.
@ us_sharp inout UsStage s UsPrim p f t → Sharp {
    : ~ Sharp o ( sharp_none )
    = . o tight != ( us_token_at s p US_INTERPOLATE_BOUNDARY t ) US_EDGE_ONLY
    : ( Vec i32 ) ix ( us_i32s_at s p US_CREASE_INDICES t )
    : ( Vec i32 ) len ( us_i32s_at s p US_CREASE_LENGTHS t )
    : ( Vec f32 ) by ( us_f32s_at s ( us_attr s p US_CREASE_SHARPNESSES ) t )
    // (one number a crease, or one for each of its edges)
    : b each > ( vec_len [f32] by ) ( vec_len [i32] len )
    : ~ i at 0
    : ~ i edge 0
    : ~ i k 0
    ~ < k ( vec_len [i32] len ) {
        : i n # i ( vec_at [i32] len k )
        : ~ i j 0
        ~ & < + j 1 n < + + at j 1 ( vec_len [i32] ix ) {
            : f b0 ?? ( vec_get [f32] by ? each edge k ) { T x → # f x F → 0.0 }
            : i pa # i ( vec_at [i32] ix + at j )
            : i pb # i ( vec_at [i32] ix + + at j 1 )
            ? & > b0 0.0 & >= pa 0 >= pb 0 { ( sharp_edge o pa pb b0 ) } {}
            = edge + edge 1
            = j + j 1
        }
        = at + at ? & > n 0 < n 1000000000 n 0
        = k + k 1
    }
    : ( Vec i32 ) ci ( us_i32s_at s p US_CORNER_INDICES t )
    : ( Vec f32 ) cb ( us_f32s_at s ( us_attr s p US_CORNER_SHARPNESSES ) t )
    = k 0
    ~ & < k ( vec_len [i32] ci ) < k ( vec_len [f32] cb ) {
        ? > # f ( vec_at [f32] cb k ) 0.0 { ( sharp_point o # i ( vec_at [i32] ci k ) # f ( vec_at [f32] cb k ) ) } {}
        = k + k 1
    }
    ^ o
}

// The mesh at t, lengths times `unit`. Without normals a subdivision surface is
// to be smooth, any other mesh has the normals of its faces.
@ us_cage inout UsStage s UsPrim p i set0 i set1 b color f t f unit → UsCage {
    : ~ Poly m ( poly_new )
    = . m pos ( us_f32s_at s ( us_attr s p US_POINTS ) t )
    : ( Vec i32 ) counts ( us_i32s_at s p US_FACE_VERTEX_COUNTS t )
    = . m corner ( us_i32s_at s p US_FACE_VERTEX_INDICES t )
    // bounded: as many as were read
    : ( Vec i32 ) start ( vec_with_cap [i32] + 1 ( vec_len [i32] counts ) )
    : ~ i at 0
    ( vec_push [i32] start # i32 0 )
    : i nc ( vec_len [i32] . m corner )
    ~ c counts {
        // (what is wrong shows in poly_problem)
        = at + at ? & >= # i c 0 <= # i c nc # i c + nc 1
        ( vec_push [i32] start # i32 ? > at nc + nc 1 at )
        ? > at nc { = at + nc 1 } {}
    }
    = . m start start
    = . m place ( aff_trs ( v3_zero ) ( quat_one ) ( v3_all unit ) )
    = . m flip == ( us_token_at s p US_ORIENTATION t ) US_LEFT_HANDED
    : ~ b smooth F
    ? == 0 ( nurl_str_len ( poly_problem m ) ) {
        : i scheme ( us_token_at s p US_SUBDIVISION_SCHEME t )
        : PolyAttr n1 ( us_primvar s p US_PRIMVARS_NORMALS US_CONSTANT 3 3 t )
        = . m nrm ? ( poly_has n1 ) n1 ( us_primvar s p US_NORMALS US_VERTEX 3 3 t )
        ? ( poly_has . m nrm ) {} { ? == scheme US_NONE { = . m nrm ( poly_flat_normals m ) ? . m flip { ( __turned . . m nrm val ) } {} } { = smooth T } }
        = . m uv ( us_uv s p set0 0 t )
        ? != set1 0 { = . m uv1 ( us_uv s p set1 0 t ) } {}
        ? color { = . m col ( us_colors s p m t ) } {}
        // the faces that are holes go nowhere
        : ~ ( Vec i32 ) holes ( us_i32s_at s p US_HOLE_INDICES t )
        ? & == scheme US_CATMULL_CLARK == ( us_token_at s p US_INTERPOLATE_BOUNDARY t ) US_NONE {
            : Sharp folds ( us_sharp s p t )
            ( vec_extend [i32] holes ( poly_border_faces m folds ) )
        } {}
        ? > ( vec_len [i32] holes ) 0 {
            // bounded: one a face, fewer than its corners
            : ( Vec i32 ) part ( vec_zeroed [i32] ( poly_faces m ) )
            ~ h holes { : b _s ( vec_set [i32] part # i h # i32 -1 ) }
            = . m part part
        } {}
    } {}
    ^ @ UsCage { m smooth }
}

@ __turned ( Vec f32 ) v → v {
    : ~ i k 0
    ~ < k ( vec_len [f32] v ) { ( vec_put [f32] v k - # f32 0.0 ( vec_at [f32] v k ) ) = k + k 1 }
}

// The faces listed go to part `number`.
@ us_subset inout Poly m ( Vec i32 ) faces i number → v {
    // bounded: one a face, fewer than its corners
    ? == 0 ( vec_len [i32] . m part ) { = . m part ( vec_zeroed [i32] ( poly_faces m ) ) } {}
    ~ x faces {
        ?? ( vec_get [i32] . m part # i x ) { T was → { ? >= # i was 0 { ( vec_put [i32] . m part # i x # i32 number ) } {} } F → {} }
    }
}

// ── basic shapes ──

: i US_ROUND 48

// A shape's part in its own units, F where the type is none. They stand along
// their axis, Z unless told.
@ us_shape inout UsStage s UsPrim p i type f t → ?Part {
    : String tn ( us_text . s names type )
    : f r ( us_number s p US_RADIUS t ? ( __called tn `Capsule` ) 0.5 1.0 )
    : f h ( us_number s p US_HEIGHT t ? ( __called tn `Capsule` ) 1.0 2.0 )
    : i r0 ( us_name_of . s names `radiusBottom` )
    : i r1 ( us_name_of . s names `radiusTop` )
    : i axis ( us_token_at s p US_AXIS t )
    // from standing up to standing along the axis
    : Quat q ? == axis US_T_X ( quat_euler ( v3 0.0 0.0 -90.0 ) 0 ) ? == axis US_T_Y ( quat_one ) ( quat_euler ( v3 90.0 0.0 0.0 ) 0 )
    : f lo ( us_number s p r0 t ? ( __called tn `Capsule` ) 0.5 1.0 )
    : f hi ( us_number s p r1 t ? ( __called tn `Capsule` ) 0.5 1.0 )
    ? == type US_T_CUBE { ^ @ ?Part { T ( shape_box ( v3_all ( us_number s p US_SIZE t 2.0 ) ) ) } } {}
    ? == type US_T_SPHERE { ^ @ ?Part { T ( __turned_part ( shape_sphere r US_ROUND ) ( quat_euler ( v3 90.0 0.0 0.0 ) 0 ) 0.0 ) } } {}
    ? == type US_T_CYLINDER { ^ @ ?Part { T ( __turned_part ( shape_cylinder r h US_ROUND ) q * -0.5 h ) } } {}
    ? == type US_T_CONE { ^ @ ?Part { T ( __turned_part ( shape_cone r 0.0 h US_ROUND ) q * -0.5 h ) } } {}
    ? == type US_T_PLANE {
        ^ @ ?Part { T ( __turned_part ( shape_plane ( us_number s p US_WIDTH t 2.0 ) ( us_number s p US_LENGTH t 2.0 ) 1 ) q 0.0 ) }
    } {}
    ? == type US_T_CAPSULE { ^ @ ?Part { T ( __turned_part ( __capsule r r h ) q 0.0 ) } } {}
    ? ( __named tn `Cylinder_1` ) { ^ @ ?Part { T ( __turned_part ( shape_cone lo hi h US_ROUND ) q * -0.5 h ) } } {}
    ? ( __named tn `Capsule_1` ) { ^ @ ?Part { T ( __turned_part ( __capsule lo hi h ) q 0.0 ) } } {}
    ^ @ ?Part { F }
}

@ __named String a s b → b { ^ != 0 ( nurl_str_eq ( string_data a ) b ) }

@ __called String a s head → b { ^ ( string_starts_with a head ) }

@ __turned_part Part p Quat q f lift → Part {
    : ~ Part o ( part_new -1 )
    ( part_join o p ( aff_mul ( aff_trs ( v3_zero ) q ( v3_all 1.0 ) ) ( aff_move ( v3 0.0 lift 0.0 ) ) ) )
    ^ o
}

@ __capsule f lo f hi f h → Part {
    : ( Vec V2 ) line ( vec_new [V2] )
    : i n / US_ROUND 4
    : ~ i k 0
    ~ <= k n {
        : f a * 1.5707963267948966 / # f k # f n
        ( vec_push [V2] line ( v2 * lo ( float_sin a ) - * -0.5 h * lo ( float_cos a ) ) )
        = k + k 1
    }
    = k 0
    ~ <= k n {
        : f a * 1.5707963267948966 / # f k # f n
        ( vec_push [V2] line ( v2 * hi ( float_cos a ) + * 0.5 h * hi ( float_sin a ) ) )
        = k + k 1
    }
    ^ ( shape_lathe line US_ROUND )
}

// Lengths of a part times `unit`.
@ part_scaled inout Part p f unit → v {
    ? == unit 1.0 { ^ } {}
    : ( Slice f32 ) v ( slice_from_vec [f32] . p pos )
    : ~ i k 0
    ~ < k ( slice_len [f32] v ) { ( slice_put [f32] v k # f32 * unit # f ( slice_at [f32] v k ) ) = k + k 1 }
}
