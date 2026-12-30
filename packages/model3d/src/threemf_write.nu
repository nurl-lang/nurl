// model3d/threemf_write.nu — a scene as 3MF.
//
//   ( threemf_write scene ) → ! ( Vec u ) String
//
// The unit is the metre and z is up. Every mesh is an object once, and an item
// to be built for each node or place that shows it; a mesh that a skin or
// weights of its own bend is an object of its own. A material is a base
// material with its metalness and roughness; a part with colours has a group of
// them. The format is for solids: points, pictures, cameras, lights and
// animations stay out.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/dict.nu`
$ `stdlib/ext/zip.nu`
$ `deps/vmath/src/vmath.nu`
$ `deps/scene3d/src/scene3d.nu`
$ `files.nu`
$ `flat.nu`
$ `textscan.nu`
$ `xmlscan.nu`

@ __hex2 String o f x → v {
    : i v ? == x x # i ( float_round * 255.0 ( f_clamp x 0.0 1.0 ) ) 0
    : i hi >> v 4
    : i lo & v 15
    ( string_push_char o ? < hi 10 + 48 hi + 55 hi )
    ( string_push_char o ? < lo 10 + 48 lo + 55 lo )
}

@ __rgba String o V3 c f a → v {
    ( string_push_char o 35 )
    ( __hex2 o ( linear_to_srgb ( f_max 0.0 . c x ) ) ) ( __hex2 o ( linear_to_srgb ( f_max 0.0 . c y ) ) ) ( __hex2 o ( linear_to_srgb ( f_max 0.0 . c z ) ) ) ( __hex2 o a )
}

@ __q String o s key i v → v { ( string_push_str o key ) ( string_push_int o v ) ( string_push_char o 34 ) }

@ __nums String o Aff m → v {
    ( string_push_str o ` transform="` )
    : ( Vec V3 ) c ( vec_new [V3] )
    ( vec_push [V3] c . m x ) ( vec_push [V3] c . m y ) ( vec_push [V3] c . m z ) ( vec_push [V3] c . m t )
    : ~ b first T
    ~ v c {
        ? first {} { ( string_push_char o 32 ) }
        = first F
        ( string_push_float o . v x ) ( string_push_char o 32 ) ( string_push_float o . v y ) ( string_push_char o 32 ) ( string_push_float o . v z )
    }
    ( string_push_char o 34 )
}

// How much of a material covers what is behind it: all of one that is opaque.
@ __cover Material m → f { ^ ?? . m mode { Opaque → 1.0 _ → . m alpha } }

// The object with the parts `parts`, under the number `id`; groups of colours
// before it, numbered from `id` + 1: a part's own times its material's, which a
// triangle with colours cannot name beside them. How many numbers it took.
@ __object String o i id String name ( Vec Part ) parts ( Vec Material ) mats TxTens t → i {
    : ~ i next + id 1
    : ~ ( Vec i ) colours ( vec_new [i] )
    ~ p parts {
        ? & > ( vec_len [f32] . p col ) 0 > ( vec_len [u32] . p idx ) 0 {
            ( string_push_str o `<m:colorgroup id="` ) ( string_push_int o next ) ( string_push_str o `">` )
            : ~ V3 base ( v3_all 1.0 )
            : ~ f cover 1.0
            ?? ( vec_get [Material] mats . p material ) { T m → { = base . m base = cover ( __cover m ) } F → {} }
            : ~ i k 0
            ~ < k ( part_vertices p ) {
                ( string_push_str o `<m:color color="` )
                ( __rgba o @ V3 { * . base x # f ( vec_at [f32] . p col * 4 k ) * . base y # f ( vec_at [f32] . p col + * 4 k 1 ) * . base z # f ( vec_at [f32] . p col + * 4 k 2 ) } * cover # f ( vec_at [f32] . p col + * 4 k 3 ) )
                ( string_push_str o `"/>` )
                = k + k 1
            }
            ( string_push_str o `</m:colorgroup>\n` )
            ( vec_push [i] colours next )
            = next + next 1
        } { ( vec_push [i] colours -1 ) }
    }
    ( __q o `<object id="` id )
    ( string_push_str o ` type="model"` )
    ? > ( string_len name ) 0 { ( string_push_str o ` name="` ) ( _xm_put o name ) ( string_push_char o 34 ) } {}
    ( string_push_str o `><mesh><vertices>\n` )
    ~ p parts {
        ? > ( vec_len [u32] . p idx ) 0 {
            : ~ i k 0
            ~ < k ( part_vertices p ) {
                ( string_push_str o `<vertex x="` ) ( _tx_push_f32 o ( vec_at [f32] . p pos * 3 k ) t )
                ( string_push_str o `" y="` ) ( _tx_push_f32 o ( vec_at [f32] . p pos + * 3 k 1 ) t )
                ( string_push_str o `" z="` ) ( _tx_push_f32 o ( vec_at [f32] . p pos + * 3 k 2 ) t )
                ( string_push_str o `"/>\n` )
                = k + k 1
            }
        } {}
    }
    ( string_push_str o `</vertices><triangles>\n` )
    : ~ i base 0
    : ~ i j 0
    ~ p parts {
        : i group ( vec_at [i] colours j )
        : ~ i k 0
        ~ < k ( part_triangles p ) {
            : i a # i ( vec_at [u32] . p idx * 3 k )
            : i b2 # i ( vec_at [u32] . p idx + * 3 k 1 )
            : i c # i ( vec_at [u32] . p idx + * 3 k 2 )
            ( __q o `<triangle v1="` + base a ) ( __q o ` v2="` + base b2 ) ( __q o ` v3="` + base c )
            ? >= group 0 { ( __q o ` pid="` group ) ( __q o ` p1="` a ) ( __q o ` p2="` b2 ) ( __q o ` p3="` c ) } {
                ? >= . p material 0 { ( __q o ` pid="1" p1="` . p material ) } {}
            }
            ( string_push_str o `/>\n` )
            = k + k 1
        }
        ? > ( vec_len [u32] . p idx ) 0 { = base + base ( part_vertices p ) } {}
        = j + j 1
    }
    ( string_push_str o `</triangles></mesh></object>\n` )
    ^ - next id
}

@ __bends Mesh m → b {
    ~ p . m parts { ? | > ( vec_len [Morph] . p morphs ) 0 > ( vec_len [i32] . p joints ) 0 { ^ T } {} }
    ^ F
}

@ __solid Mesh m → b {
    ~ p . m parts { ? > ( vec_len [u32] . p idx ) 0 { ^ T } {} }
    ^ F
}

@ threemf_write Scene sc → !( Vec u ) String {
    : String wrong ( scene_problem sc )
    ? > ( string_len wrong ) 0 { ^ @ !( Vec u ) String { F ( model_error `3MF` ( string_data wrong ) ) } } {}
    ? ( _is_wild sc ) { ^ @ !( Vec u ) String { F ( model_error `3MF` `a vertex that is not finite` ) } } {}
    : TxTens t ( _tx_tens )
    : ~ String o ( string_from `<?xml version="1.0" encoding="UTF-8"?>\n<model unit="meter" xml:lang="en-US" xmlns="http://schemas.microsoft.com/3dmanufacturing/core/2015/02" xmlns:m="http://schemas.microsoft.com/3dmanufacturing/material/2015/02">\n<metadata name="Application">NURL model3d</metadata>\n<resources>\n` )
    // number 1 is the materials', 2 what they shine like
    ? > ( vec_len [Material] . sc materials ) 0 {
        ( string_push_str o `<m:pbmetallicdisplayproperties id="2">` )
        ~ m . sc materials {
            ( string_push_str o `<m:pbmetallic name="` ) ( _xm_put o . m name )
            ( string_push_str o `" metallicness="` ) ( string_push_float o ( f_clamp . m metallic 0.0 1.0 ) )
            ( string_push_str o `" roughness="` ) ( string_push_float o ( f_clamp . m rough 0.0 1.0 ) )
            ( string_push_str o `"/>` )
        }
        ( string_push_str o `</m:pbmetallicdisplayproperties>\n<basematerials id="1" displaypropertiesid="2">` )
        : ~ i k 1
        ~ m . sc materials {
            ( string_push_str o `<base name="` )
            ? > ( string_len . m name ) 0 { ( _xm_put o . m name ) } { ( string_push_str o `material ` ) ( string_push_int o k ) }
            ( string_push_str o `" displaycolor="` ) ( __rgba o . m base ( __cover m ) )
            ( string_push_str o `"/>` )
            = k + k 1
        }
        ( string_push_str o `</basematerials>\n` )
    } {}
    : ~ i id 3
    : ~ String build ( string_from `<build>\n` )
    : ~ ( Vec i ) object_of ( vec_new [i] )
    ~ m . sc meshes {
        ? | ( __bends m ) ! ( __solid m ) { ( vec_push [i] object_of -1 ) } {
            ( vec_push [i] object_of id )
            = id + id ( __object o id . m name . m parts . sc materials t )
        }
    }
    : Pose pose ( pose_at sc -1 0.0 )
    // (x, y, z) of the scene is (x, -z, y) of the file
    : Aff up @ Aff { @ V3 { 1.0 0.0 0.0 } @ V3 { 0.0 0.0 1.0 } @ V3 { 0.0 -1.0 0.0 } ( v3_zero ) }
    : ( Vec FlatPart ) all ( _flat_parts sc pose )
    ~ f all {
        // (an object is all parts of a mesh: once for the first of them)
        ? == . f part 0 {
            : Mesh m ( vec_at [Mesh] . sc meshes . f mesh )
            : ~ i ob ( vec_at [i] object_of . f mesh )
            ? & < ob 0 ( __solid m ) {
                : ~ ( Vec Part ) bent ( vec_new [Part] )
                : ~ i j 0
                ~ < j ( vec_len [Part] . m parts ) {
                    ( vec_push [Part] bent ( _flat_part sc pose @ FlatPart { . f node . f mesh j ( aff_one ) ( string_new ) } ) )
                    = j + j 1
                }
                = ob id
                = id + id ( __object o id . f name bent . sc materials t )
            } {}
            ? >= ob 0 {
                ( __q build `<item objectid="` ob )
                ( __nums build ( aff_mul up . f at ) )
                ( string_push_str build `/>\n` )
            } {}
        } {}
    }
    ( string_push_str o `</resources>\n` )
    ( string_append o build )
    ( string_push_str o `</build>\n</model>\n` )
    : Zip z ( zip_new )
    : ~ b good T
    = good & good ( __add z `[Content_Types].xml` ( slice_of_str `<?xml version="1.0" encoding="UTF-8"?>\n<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="model" ContentType="application/vnd.ms-package.3dmanufacturing-3dmodel+xml"/></Types>\n` ) )
    = good & good ( __add z `_rels/.rels` ( slice_of_str `<?xml version="1.0" encoding="UTF-8"?>\n<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Target="/3D/3dmodel.model" Id="rel0" Type="http://schemas.microsoft.com/3dmanufacturing/2013/01/3dmodel"/></Relationships>\n` ) )
    = good & good ( __add z `3D/3dmodel.model` ( string_bytes o ) )
    ? good {} { ^ @ !( Vec u ) String { F ( model_error `3MF` `more than a ZIP archive holds` ) } }
    ^ @ !( Vec u ) String { T ( zip_finish z ) }
}

@ __add Zip z s name ( Slice u ) data → b { ^ ?? ( zip_add z name ( slice_to_vec [u] data ) ) { T _ → T F _ → F } }
