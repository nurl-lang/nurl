// model3d/threemf.nu — 3MF, read.
//
//   ( threemf_read bytes ) → ! Scene String
//
// Every object is a mesh, every item to be built and every component a node.
// The nodes stand under one that turns the file's frame (z up, in its unit) to
// the scene's (y up, metres), so that the numbers of a mesh stay the file's.
// Base materials, with their metallic display properties, are materials;
// groups of colours are colours of vertices; groups of texture coordinates are
// materials with a texture. Parts of a model kept in files of their own (the
// production extension) are read with it.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/dict.nu`
$ `stdlib/ext/zip.nu`
$ `deps/vmath/src/vmath.nu`
$ `deps/scene3d/src/scene3d.nu`
$ `files.nu`
$ `pics.nu`
$ `textscan.nu`
$ `budget.nu`
$ `xmlscan.nu`

// What a triangle's `pid` names. `kind`: 1 materials (`count` of them, `first`
// the scene's number of the first), 2 colours (r g b a each), 3 places in a texture (u v
// each, `first` its material), 4 mixtures: for each a place (`nums`) in the
// group `first`, the one of its parts that shows most.
: TmfGroup { i kind i first i count ( Vec f32 ) nums }

: TmfPiece { i object Aff at }

// An object: its mesh in the scene (-1: none) or the objects it is made of.
: TmfObject { String name i mesh ( Vec TmfPiece ) pieces ( Vec String ) paths }

: Tmf {
    ZipArchive zip
    ( Vec TmfObject ) objects
    ( Dict i ) object_of  // `path id`
    ( Vec TmfPiece ) items
    ( Dict i ) open  // the models read so far
    b built  // the root says what is to be built, if only nothing
    Budget ask  // what the package may still unfold to
}

// More nodes than this no package unfolds to.
: i TMF_MOST 200000

// Its parts are packed: they may unfold to 64 MB whatever the package holds.
: i TMF_LEAST 67108864

: s TMF_OVER `it unfolds to far more than the file holds`

@ __fail s why → !Scene String { ^ @ !Scene String { F ( model_error `3MF` why ) } }

// A path inside the package, without the slash it may begin with.
@ __inside ( Slice u ) p → String {
    : i skip ? == ( slice_byte p 0 ) 47 1 0
    ^ ( string_from_slice p skip - ( slice_len [u] p ) skip )
}

// A file of the package, unless it unfolds to more than any text or picture does
// (100 times its packed size, and 16 MB).
@ __part_of ZipArchive z s name → ?( Vec u ) {
    : i k ( zip_find z name )
    ? < k 0 { ^ @ ?( Vec u ) { F } } {}
    : i whole ?? ( zip_size_at z k ) { T n → n F → 0 }
    : i packed ?? ( zip_csize_at z k ) { T n → n F → 0 }
    ? | < whole 0 > whole + 16777216 * 100 packed { ^ @ ?( Vec u ) { F } } {}
    ^ ?? ( zip_extract z k ) { T v → @ ?( Vec u ) { T v } F _ → @ ?( Vec u ) { F } }
}

@ __ends ( Slice u ) t s with → b {
    : i n ( slice_len [u] t )
    : i m ( nurl_str_len with )
    ^ & >= n m ( _tx_is t - n m with )
}

@ threemf_read ( Slice u ) bytes → !Scene String {
    // bounded: the file once more
    ?? ( zip_open ( slice_to_vec [u] bytes ) ) {
        F _ → { ^ ( __fail `it is no ZIP archive that can be read` ) }
        T z → {
            : ~ String root ( string_from `3D/3dmodel.model` )
            ?? ( __part_of z `_rels/.rels` ) {
                T v → {
                    : ( Slice u ) b ( slice_from_vec [u] v )
                    : ~ XmTag x ( _xm_start )
                    ~ > ( _xm_next b x ) 0 {
                        ? & == . x kind XM_OPEN ( _xm_is b x `Relationship` ) {
                            ? ( __ends ( _xm_attr b x `Type` ) `/3dmodel` ) { = root ( __inside ( string_bytes ( _xm_text ( _xm_attr b x `Target` ) ) ) ) } {}
                        } {}
                    }
                }
                F → {}
            }
            : ~ Tmf m @ Tmf { z ( vec_new [TmfObject] ) ( dict_new [i] ) ( vec_new [TmfPiece] ) ( dict_new [i] ) F ( budget_from TMF_LEAST ( slice_len [u] bytes ) ) }
            : ~ Scene sc ( scene_new `` )
            : ~ Pics pics ( _pics_of ( slice_len [u] bytes ) )
            : ~ f unit 0.001
            : String why ( __model m sc pics root unit T )
            ? > ( string_len why ) 0 { ^ ( __fail ( string_data why ) ) } {}
            // the models that this one takes objects from, each once
            : ~ i k 0
            ~ < k ( vec_len [TmfObject] . m objects ) {
                : TmfObject o ( vec_at [TmfObject] . m objects k )
                // bounded: the paths of one object, which the file writes
                : ( Vec String ) paths ( mem_dup . o paths )
                ~ p paths {
                    ? & > ( string_len p ) 0 ! ( dict_has [i] . m open ( string_data p ) ) {
                        : ~ f same unit
                        : String w ( __model m sc pics p same F )
                        ? > ( string_len w ) 0 { ^ ( __fail ( string_data w ) ) } {}
                    } {}
                }
                = k + k 1
            }
            : String bad ( __link m sc unit )
            ? > ( string_len bad ) 0 { ^ ( __fail ( string_data bad ) ) } {}
            ^ @ !Scene String { T sc }
        }
    }
}

@ __unit ( Slice u ) t → f {
    ? ( _tx_eq t `micron` ) { ^ 1.0e-6 } {}
    ? ( _tx_eq t `centimeter` ) { ^ 0.01 } {}
    ? ( _tx_eq t `inch` ) { ^ 0.0254 } {}
    ? ( _tx_eq t `foot` ) { ^ 0.3048 } {}
    ? ( _tx_eq t `meter` ) { ^ 1.0 } {}
    ^ 0.001
}

@ __int ( Slice u ) t i or → i {
    : ~ i at 0
    : i v ( _tx_int t at )
    ^ ? == at 0 or v
}

// (one that a 32-bit float cannot hold is none)
@ __num ( Slice u ) t TxTens ten f or → f {
    : ~ i at 0
    : f v ( _tx_num t ten at )
    ^ ? == 0.0 * 0.0 # f # f32 v v or
}

// Twelve numbers, three a row: where the axes go, and the origin.
@ __place ( Slice u ) t TxTens ten → Aff {
    ? == 0 ( slice_len [u] t ) { ^ ( aff_one ) } {}
    : ~ i at 0
    // bounded: twelve
    : ( Vec f ) v ( vec_with_cap [f] 12 )
    : ~ i k 0
    ~ < k 12 {
        : f x ( _tx_num t ten at )
        ? == 0.0 * 0.0 x {} { ^ ( aff_one ) }
        ( vec_push [f] v x )
        = k + k 1
    }
    ^ @ Aff {
        @ V3 { ( vec_at [f] v 0 ) ( vec_at [f] v 1 ) ( vec_at [f] v 2 ) } @ V3 { ( vec_at [f] v 3 ) ( vec_at [f] v 4 ) ( vec_at [f] v 5 ) }
        @ V3 { ( vec_at [f] v 6 ) ( vec_at [f] v 7 ) ( vec_at [f] v 8 ) } @ V3 { ( vec_at [f] v 9 ) ( vec_at [f] v 10 ) ( vec_at [f] v 11 ) }
    }
}

@ __hex i c → i {
    ? ( _tx_digit c ) { ^ - c 48 } {}
    : i l | c 32
    ^ ? & >= l 97 <= l 102 - l 87 0
}

// #RRGGBB or #RRGGBBAA, as light.
@ __colour ( Slice u ) t ( Vec f32 ) out → v {
    : ~ i c 0
    ~ < c 4 {
        : i at + 1 * 2 c
        : f x ? & == c 3 < ( slice_len [u] t ) 9 1.0 / # f + * 16 ( __hex ( slice_byte t at ) ) ( __hex ( slice_byte t + at 1 ) ) 255.0
        ( vec_push [f32] out # f32 ? == c 3 x ( srgb_to_linear x ) )
        = c + c 1
    }
}

@ __key String path ( Slice u ) id → String {
    // bounded: what it is kept for asks for it
    : ~ String k ( string_clone path )
    ( string_push_char k 32 )
    ( string_push_window k id 0 ( slice_len [u] id ) )
    ^ k
}

// One model file: its objects, and, of the root's, what is to be built.
@ __model inout Tmf m inout Scene sc inout Pics pics String path inout f unit b is_root → String {
    : b _o ( dict_set [i] . m open ( string_data path ) 1 )
    ?? ( __part_of . m zip ( string_data path ) ) {
        F → {
            : ~ String w ( string_from `the package has no readable ` )
            ( string_append w path )
            ^ w
        }
        T v → {
            // (names in a package may share its bytes: each part counts by what it unfolds to, which is more than
            // the scene that is made of it)
            ? ( budget_take . m ask ( vec_len [u] v ) ) {} { ^ ( string_from TMF_OVER ) }
            ^ ( __xml m sc pics path unit is_root ( slice_from_vec [u] v ) )
        }
    }
}

// The mesh being read: corners, and for each triangle its group and three
// places in it.
: TmfMesh { ( Vec f32 ) pos ( Vec u32 ) idx ( Vec i32 ) props }

@ __xml inout Tmf m inout Scene sc inout Pics pics String path inout f unit b is_root ( Slice u ) b → String {
    : TxTens ten ( _tx_tens )
    : ~ XmTag x ( _xm_start )
    : ~ ( Dict i ) group_of ( dict_new [i] )
    : ~ ( Vec TmfGroup ) groups ( vec_new [TmfGroup] )
    : ~ ( Dict i ) metal ( dict_new [i] )  // display properties: where theirs begin in `shine`
    : ~ ( Vec f ) shine ( vec_new [f] )
    : ~ ( Dict i ) pictures ( dict_new [i] )
    : ZipArchive zip ( ZipArchive_share . m zip )
    : Around inside @ Around { \ s name → ?( Vec u ) {
            : String own ( __inside ( slice_of_str name ) )
            ^ ( __part_of zip ( string_data own ) )
        } }
    : ~ i group -1
    : ~ i shine_at -1
    : ~ i object -1
    : ~ i opid -1
    : ~ i opindex 0
    : ~ TmfMesh g @ TmfMesh { ( vec_new [f32] ) ( vec_new [u32] ) ( vec_new [i32] ) }
    : ~ b seen F
    : ~ i layer 0
    : ~ String mixed ( string_new )
    ~ > ( _xm_next b x ) 0 {
        : i kind . x kind
        ? == kind XM_OPEN {
            ? ( _xm_is b x `vertex` ) {
                : f px ( __num ( _xm_attr b x `x` ) ten ( float_nan ) )
                : f py ( __num ( _xm_attr b x `y` ) ten ( float_nan ) )
                : f pz ( __num ( _xm_attr b x `z` ) ten ( float_nan ) )
                ? == 0.0 * 0.0 + + px py pz {} { ^ ( string_from `a vertex without three finite numbers` ) }
                ( vec_push [f32] . g pos # f32 px ) ( vec_push [f32] . g pos # f32 py ) ( vec_push [f32] . g pos # f32 pz )
            } ? ( _xm_is b x `triangle` ) {
                : i a ( __int ( _xm_attr b x `v1` ) -1 )
                : i b2 ( __int ( _xm_attr b x `v2` ) -1 )
                : i c ( __int ( _xm_attr b x `v3` ) -1 )
                : i n / ( vec_len [f32] . g pos ) 3
                ? | | | < a 0 >= a n | < b2 0 >= b2 n | < c 0 >= c n { ^ ( string_from `a triangle names a vertex that is not there` ) } {}
                ( vec_push [u32] . g idx # u32 a ) ( vec_push [u32] . g idx # u32 b2 ) ( vec_push [u32] . g idx # u32 c )
                : ( Slice u ) pid ( _xm_attr b x `pid` )
                : i own ? > ( slice_len [u] pid ) 0 ?? ( dict_get_bytes [i] group_of pid ) { T v → v F → -1 } opid
                : i p1 ( __int ( _xm_attr b x `p1` ) -1 )
                // (a triangle that says no place has the object's)
                ? | >= own 0 > ( vec_len [i32] . g props ) 0 {
                    ~ < ( vec_len [i32] . g props ) * 4 - / ( vec_len [u32] . g idx ) 3 1 { ( vec_push [i32] . g props # i32 -1 ) }
                    : ~ i q1 ? >= p1 0 p1 opindex
                    : ~ i q2 ( __int ( _xm_attr b x `p2` ) q1 )
                    : ~ i q3 ( __int ( _xm_attr b x `p3` ) q1 )
                    : ~ i of ? < p1 0 opid own
                    ?? ( vec_get [TmfGroup] groups of ) {
                        T q → {
                            ? == . q kind 4 { = of . q first = q1 ( __through q q1 ) = q2 ( __through q q2 ) = q3 ( __through q q3 ) } {}
                        }
                        F → {}
                    }
                    ( vec_push [i32] . g props # i32 of )
                    ( vec_push [i32] . g props # i32 ( __held q1 ) ) ( vec_push [i32] . g props # i32 ( __held q2 ) ) ( vec_push [i32] . g props # i32 ( __held q3 ) )
                } {}
            } ? ( _xm_is b x `object` ) {
                = object ( vec_len [TmfObject] . m objects )
                // bounded: an object that the file writes, once each
                ( vec_push [TmfObject] . m objects @ TmfObject { ( _tx_name ( string_bytes ( _xm_text ( _xm_attr b x `name` ) ) ) ) -1 ( vec_new [TmfPiece] ) ( vec_new [String] ) } )
                // (it is known by its part's name, too, which may be long)
                ? ( budget_take . m ask + 64 + ( string_len path ) ( slice_len [u] ( _xm_attr b x `id` ) ) ) {} { ^ ( string_from TMF_OVER ) }
                : b _s ( dict_set [i] . m object_of ( string_data ( __key path ( _xm_attr b x `id` ) ) ) object )
                = opid ?? ( dict_get_bytes [i] group_of ( _xm_attr b x `pid` ) ) { T v → v F → -1 }
                = opindex ( __int ( _xm_attr b x `pindex` ) 0 )
                = g @ TmfMesh { ( vec_new [f32] ) ( vec_new [u32] ) ( vec_new [i32] ) }
            } ? | ( _xm_is b x `component` ) ( _xm_is b x `item` ) {
                : b item ( _xm_is b x `item` )
                : ( Slice u ) p ( _xm_attr b x `path` )
                // bounded: one path, to look it up
                : String from ? > ( slice_len [u] p ) 0 ( __inside ( string_bytes ( _xm_text p ) ) ) ( string_clone path )
                : String key ( __key from ( _xm_attr b x `objectid` ) )
                // an object of another file is known by name until that is read
                : ~ i to -1
                ?? ( dict_get [i] . m object_of ( string_data key ) ) { T v → { = to v } F → {} }
                ? < to 0 {
                    = to ( vec_len [TmfObject] . m objects )
                    ? > ( slice_len [u] p ) 0 {
                        // (its place in the list is taken; what it is made of is the one named)
                        // bounded: a path and a number that the file writes, or `__xml` has asked for them
                        ( vec_push [TmfObject] . m objects @ TmfObject { ( string_clone key ) -2 ( vec_new [TmfPiece] ) ( vec_new [String] ) } )
                        ( vec_push [String] . ( vec_at [TmfObject] . m objects to ) paths from )
                    } { ^ ( string_from `it is made of an object that is not there` ) }
                } {}
                : TmfPiece piece @ TmfPiece { to ( __place ( _xm_attr b x `transform` ) ten ) }
                ? item {
                    ? is_root { ( vec_push [TmfPiece] . m items piece ) } {}
                } {
                    ? < object 0 { ^ ( string_from `a component of no object` ) } {}
                    ( vec_push [TmfPiece] . ( vec_at [TmfObject] . m objects object ) pieces piece )
                }
            } ? ( _xm_is b x `basematerials` ) {
                = group ( __group group_of groups ( _xm_attr b x `id` ) 1 ( vec_len [Material] . sc materials ) )
                = shine_at ?? ( dict_get_bytes [i] metal ( _xm_attr b x `displaypropertiesid` ) ) { T v → v F → -1 }
            } ? ( _xm_is b x `base` ) {
                ? >= group 0 {
                    : ( Vec f32 ) c ( vec_new [f32] )
                    ( __colour ( _xm_attr b x `displaycolor` ) c )
                    // bounded: a name that the file writes, once each
                    : ~ Material mt ( material_new ( string_data ( _tx_name ( string_bytes ( _xm_text ( _xm_attr b x `name` ) ) ) ) ) ( at3 c 0 ) 0.0 0.5 )
                    = . mt alpha # f ( vec_at [f32] c 3 )
                    ? < . mt alpha 1.0 { = . mt mode @ AlphaMode { Blend } } {}
                    : TmfGroup q ( vec_at [TmfGroup] groups group )
                    : i at + shine_at * 2 . q count
                    ? & >= shine_at 0 < + at 1 ( vec_len [f] shine ) { = . mt metallic ( vec_at [f] shine at ) = . mt rough ( vec_at [f] shine + at 1 ) } {}
                    : i _k ( scene_material sc mt )
                    ( vec_put [TmfGroup] groups group @ TmfGroup { 1 . q first + . q count 1 ( vec_new [f32] ) } )
                } {}
            } ? ( _xm_is b x `pbmetallicdisplayproperties` ) {
                : b _s ( dict_set_bytes [i] metal ( _xm_attr b x `id` ) ( vec_len [f] shine ) )
            } ? ( _xm_is b x `pbmetallic` ) {
                ( vec_push [f] shine ( f_clamp ( __num ( _xm_attr b x `metallicness` ) ten 0.0 ) 0.0 1.0 ) )
                ( vec_push [f] shine ( f_clamp ( __num ( _xm_attr b x `roughness` ) ten 1.0 ) 0.0 1.0 ) )
            } ? ( _xm_is b x `colorgroup` ) { = group ( __group group_of groups ( _xm_attr b x `id` ) 2 -1 ) } ? ( _xm_is b x `color` ) {
                ? >= group 0 { ( __colour ( _xm_attr b x `color` ) . ( vec_at [TmfGroup] groups group ) nums ) } {}
            } ? ( _xm_is b x `texture2d` ) {
                : String file ( _xm_text ( _xm_attr b x `path` ) )
                : i t ( _pics_texture pics sc inside ( string_data file ) T )
                // bounded: a name that the file writes, once each
                : ~ Material mt ( material_new ( string_data ( _tx_name ( string_bytes ( _base_name ( string_data file ) ) ) ) ) ( v3_all 1.0 ) 0.0 0.5 )
                = . mt base_tex ( tex_ref t )
                : i k ( scene_material sc mt )
                : b _s ( dict_set_bytes [i] pictures ( _xm_attr b x `id` ) k )
            } ? ( _xm_is b x `texture2dgroup` ) {
                : i mt ?? ( dict_get_bytes [i] pictures ( _xm_attr b x `texid` ) ) { T v → v F → -1 }
                = group ( __group group_of groups ( _xm_attr b x `id` ) 3 mt )
            } ? ( _xm_is b x `tex2coord` ) {
                ? >= group 0 {
                    : ( Vec f32 ) into . ( vec_at [TmfGroup] groups group ) nums
                    ( vec_push [f32] into # f32 ( __num ( _xm_attr b x `u` ) ten 0.0 ) )
                    ( vec_push [f32] into # f32 - 1.0 ( __num ( _xm_attr b x `v` ) ten 0.0 ) )

                } {}
            } ? ( _xm_is b x `multiproperties` ) {
                // of several layers a picture says most, then colours
                : ( Slice u ) pids ( _xm_attr b x `pids` )
                : ~ i best -1
                : ~ i rank 0
                : ~ i k 0
                : ~ i at 0
                ~ < at ( slice_len [u] pids ) {
                    : ( Slice u ) w ( _tx_word pids at )
                    ? == 0 ( slice_len [u] w ) { break } {}
                    : i q ?? ( dict_get_bytes [i] group_of w ) { T v → v F → -1 }
                    : i r ?? ( vec_get [TmfGroup] groups q ) { T y → ? == . y kind 4 0 . y kind F → 0 }
                    ? > r rank { = rank r = best q = layer k } {}
                    = k + k 1
                }
                = group ( __group group_of groups ( _xm_attr b x `id` ) 4 best )
            } ? ( _xm_is b x `multi` ) {
                ? >= group 0 { ( vec_push [f32] . ( vec_at [TmfGroup] groups group ) nums # f32 ( __nth ( _xm_attr b x `pindices` ) layer ) ) } {}
            } ? ( _xm_is b x `compositematerials` ) {
                = group ( __group group_of groups ( _xm_attr b x `id` ) 4 ?? ( dict_get_bytes [i] group_of ( _xm_attr b x `matid` ) ) { T v → v F → -1 } )
                // bounded: one attribute, one at a time
                = mixed ( _tx_string ( _xm_attr b x `matindices` ) )
            } ? ( _xm_is b x `composite` ) {
                ? >= group 0 {
                    // the material there is most of
                    : ( Slice u ) values ( _xm_attr b x `values` )
                    : ~ i best 0
                    : ~ f most -1.0
                    : ~ i k 0
                    : ~ i at 0
                    ~ T {
                        : f v ( _tx_num values ten at )
                        ? == v v {} { break }
                        ? > v most { = most v = best k } {}
                        = k + k 1
                    }
                    ( vec_push [f32] . ( vec_at [TmfGroup] groups group ) nums # f32 ( __nth ( string_bytes mixed ) best ) )
                } {}
            } ? ( _xm_is b x `model` ) {
                = seen T
                ? is_root { = unit ( __unit ( _xm_attr b x `unit` ) ) } {}
            } ? & is_root ( _xm_is b x `build` ) { = . m built T } {}
        } ? & == kind XM_CLOSE ( _xm_is b x `mesh` ) {
            ? & >= object 0 > ( vec_len [u32] . g idx ) 0 {
                : TmfObject o ( vec_at [TmfObject] . m objects object )
                ? > ( vec_len [i32] . g props ) 0 { ~ < ( vec_len [i32] . g props ) * 4 / ( vec_len [u32] . g idx ) 3 { ( vec_push [i32] . g props # i32 -1 ) } } {}
                : ~ Mesh made ( mesh_new ( string_data . o name ) )
                ( __parts g groups made )
                : i k ( scene_mesh sc made )
                // bounded: an object once for each of its meshes, as the file writes them
                ( vec_put [TmfObject] . m objects object @ TmfObject { ( string_clone . o name ) k ( mem_dup . o pieces ) ( mem_dup . o paths ) } )
            } {}
        } ? & == kind XM_CLOSE | | ( _xm_is b x `basematerials` ) ( _xm_is b x `colorgroup` ) | ( _xm_is b x `texture2dgroup` ) | ( _xm_is b x `multiproperties` ) ( _xm_is b x `compositematerials` ) { = group -1 } {}
    }
    ? | < . x kind 0 ! seen { ^ ( string_from `its model is not XML that can be read` ) } {}
    ^ ( string_new )
}

// Whole number k of a list of them.
@ __nth ( Slice u ) t i k → i {
    : ~ i at 0
    : ~ i v 0
    : ~ i j 0
    ~ <= j k { = v ( _tx_int t at ) = j + j 1 }
    ^ ( __held v )
}

// The place that place p of a mixture stands for.
@ __through TmfGroup q i p → i { ^ ?? ( vec_get [f32] . q nums p ) { T x → # i x F → -1 } }

inline @ __held i v → i { ^ ? | < v 0 > v 2147483647 -1 v }

@ __group inout ( Dict i ) of ( Vec TmfGroup ) groups ( Slice u ) id i kind i first → i {
    : i k ( vec_len [TmfGroup] groups )
    ( vec_push [TmfGroup] groups @ TmfGroup { kind first 0 ( vec_new [f32] ) } )
    : b _s ( dict_set_bytes [i] of id k )
    ^ k
}

// How many places a group has.
@ __size_of TmfGroup q → i { ^ ? == . q kind 1 . q count / ( vec_len [f32] . q nums ) ? == . q kind 2 4 2 }

// The triangles by what they are made of: a part for each material, one for
// what has colours at its corners. (A vertex may be named with any number of
// colours: its last 64 are looked through, past them it gets a new one.)
@ __parts TmfMesh g ( Vec TmfGroup ) groups inout Mesh made → v {
    : i nt / ( vec_len [u32] . g idx ) 3
    ? == 0 ( vec_len [i32] . g props ) {
        : ~ Part p ( part_new -1 )
        // bounded: as many as the file writes
        = . p pos ( vec_clone [f32] . g pos )
        // bounded: as many as the file writes
        = . p idx ( vec_clone [u32] . g idx )
        ( vec_push [Part] . made parts p )
        ^
    } {}
    : i nv / ( vec_len [f32] . g pos ) 3
    // for each vertex of the file the last one made of it, + 1
    // bounded: one a vertex of the file
    : ( Vec i32 ) head ( vec_zeroed [i32] nv )
    : ~ ( Vec i ) seen ( vec_new [i] )  // part, group, place, number, next
    : ~ ( Dict i ) part_of ( dict_new [i] )
    : ~ i last_key -2
    : ~ i at -1
    : ~ i t 0
    ~ < t nt {
        : ~ i pid # i ( vec_at [i32] . g props * 4 t )
        : ~ i p1 # i ( vec_at [i32] . g props + * 4 t 1 )
        : ~ i kind 0
        : ~ i mat -1
        ? >= pid 0 {
            : TmfGroup q ( vec_at [TmfGroup] groups pid )
            = kind . q kind
            ? | < p1 0 >= p1 ( __size_of q ) { = kind 0 } {}
            ? == kind 1 { = mat + . q first p1 } {}
            ? == kind 3 { = mat . q first } {}
        } {}
        : i key + * 4 + mat 1 kind
        ? != key last_key {
            : ~ String w ( string_new )
            ( string_push_int w key )
            = at ?? ( dict_get [i] part_of ( string_data w ) ) { T v → v F → -1 }
            ? < at 0 {
                = at ( vec_len [Part] . made parts )
                ( vec_push [Part] . made parts ( part_new mat ) )
                : b _s ( dict_set [i] part_of ( string_data w ) at )
            } {}
            = last_key key
        } {}
        : Part p ( vec_at [Part] . made parts at )
        : ~ i c 0
        ~ < c 3 {
            : i v # i ( vec_at [u32] . g idx + * 3 t c )
            : ~ i place ? >= kind 2 # i ( vec_at [i32] . g props + + * 4 t 1 c ) 0
            : i grp ? >= kind 2 pid -1
            ? >= kind 2 { ? | < place 0 >= place ( __size_of ( vec_at [TmfGroup] groups pid ) ) { = place p1 } {} } {}
            : ~ i s0 - # i ( vec_at [i32] head v ) 1
            : ~ i is -1
            : ~ i looks 64
            ~ & >= s0 0 < is 0 {
                = looks - looks 1
                ? < looks 0 { break } {}
                ? & & == ( vec_at [i] seen * 5 s0 ) at == ( vec_at [i] seen + * 5 s0 1 ) grp == ( vec_at [i] seen + * 5 s0 2 ) place { = is ( vec_at [i] seen + * 5 s0 3 ) } { = s0 - ( vec_at [i] seen + * 5 s0 4 ) 1 }
            }
            ? < is 0 {
                = is ( part_vertices p )
                ( push3 . p pos ( at3 . g pos v ) )
                ? >= kind 2 {
                    : ( Vec f32 ) nums . ( vec_at [TmfGroup] groups pid ) nums
                    : i wide ? == kind 2 4 2
                    : ~ i j 0
                    ~ < j wide { ( vec_push [f32] ? == kind 2 . p col . p uv ( vec_at [f32] nums + * wide place j ) ) = j + j 1 }
                } {}
                ( vec_push [i] seen at ) ( vec_push [i] seen grp ) ( vec_push [i] seen place ) ( vec_push [i] seen is ) ( vec_push [i] seen # i ( vec_at [i32] head v ) )
                ( vec_put [i32] head v # i32 / ( vec_len [i] seen ) 5 )
            } {}
            ( vec_push [u32] . p idx # u32 is )
            = c + c 1
        }
        = t + t 1
    }
}

// ── nodes ──

// The object that object k is: one that stands for another by its name is that.
@ __real Tmf m i k → i {
    : TmfObject o ( vec_at [TmfObject] . m objects k )
    ? != . o mesh -2 { ^ k } {}
    ^ ?? ( dict_get [i] . m object_of ( string_data . o name ) ) { T v → ? == v k -1 v F → -1 }
}

@ __link inout Tmf m inout Scene sc f unit → String {
    // y up, and z towards the viewer: (x, y, z) stands at (x, z, -y)
    : Aff turn @ Aff { @ V3 { unit 0.0 0.0 } @ V3 { 0.0 0.0 - 0.0 unit } @ V3 { 0.0 unit 0.0 } ( v3_zero ) }
    : i root ( scene_put_as sc `3MF` ( nothing ) turn )
    : ~ ( Vec TmfPiece ) todo ( vec_new [TmfPiece] )
    : ~ ( Vec i ) above ( vec_new [i] )
    : ~ ( Vec i ) depth ( vec_new [i] )
    // (a file without a build shows its objects; an empty one is of nothing)
    ? ! . m built {
        : ~ i k 0
        ~ < k ( vec_len [TmfObject] . m objects ) {
            ? >= . ( vec_at [TmfObject] . m objects k ) mesh 0 { ( vec_push [TmfPiece] todo @ TmfPiece { k ( aff_one ) } ) ( vec_push [i] above root ) ( vec_push [i] depth 0 ) } {}
            = k + k 1
        }
    } { ~ q . m items { ( vec_push [TmfPiece] todo q ) ( vec_push [i] above root ) ( vec_push [i] depth 0 ) } }
    : s many `its components unfold to more than 200000 things`
    ? > ( vec_len [TmfPiece] todo ) TMF_MOST { ^ ( string_from many ) } {}
    : ~ i at 0
    ~ < at ( vec_len [TmfPiece] todo ) {
        : TmfPiece q ( vec_at [TmfPiece] todo at )
        : i d ( vec_at [i] depth at )
        ? > d 64 { ^ ( string_from `components inside each other without end` ) } {}
        : i k ( __real m . q object )
        ? < k 0 { ^ ( string_from `it is made of an object that is not there` ) } {}
        : TmfObject o ( vec_at [TmfObject] . m objects k )
        // (a node is some 300 bytes, and its name)
        ? ( budget_take . m ask + 300 ( _tx_name_room ( string_len . o name ) ) ) {} { ^ ( string_from TMF_OVER ) }
        : ~ SceneNode n ( scene_node_new ( string_data . o name ) ( vec_at [i] above at ) ( mesh_at . o mesh ) )
        ? < . o mesh 0 { = . n mesh -1 } {}
        = . n m . q at
        = . n trs F
        : Trs t ( aff_split . q at )
        = . n t . t t
        = . n r . t r
        = . n s . t s
        : i me ( scene_node sc n )
        ? > ( vec_len [TmfPiece] . o pieces ) - TMF_MOST ( vec_len [TmfPiece] todo ) { ^ ( string_from many ) } {}
        ~ c . o pieces { ( vec_push [TmfPiece] todo c ) ( vec_push [i] above me ) ( vec_push [i] depth + d 1 ) }
        = at + at 1
    }
    ^ ( string_new )
}
