// model3d/fbx_geometry.nu — an FBX Geometry as polygons with attributes, its
// skin clusters and its blend shapes.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/hashmap.nu`
$ `stdlib/std/hash_keyed.nu`
$ `deps/vmath/src/vmath.nu`
$ `deps/scene3d/src/scene3d.nu`
$ `fbx_tree.nu`
$ `fbx_objects.nu`
$ `fbx_poly.nu`
$ `fbx_curves.nu`

// ── polygons ──

// The polygons of a Geometry; `slots` is how many materials its node has.
@ fb_polygons FbDoc d i rec i slots inout FbState e → Poly {
    : ~ Poly m ( poly_new )
    = . m pos ( fb_f32s d ( fb_child d rec `Vertices` ) e )
    : ( Vec i32 ) pvi ( fb_i32s d ( fb_child d rec `PolygonVertexIndex` ) e )
    : i nc ( vec_len [i32] pvi )
    ? | ( fb_bad e ) == nc 0 { ^ m } {}
    // (what is worked out for its corners: places, normals, tangents, two sets of coordinates, colours, joints)
    ? ( fb_may e nc 112 ) {} { ^ m }
    // the last corner of a face is written as -1 - its point
    : ( Slice i32 ) pv ( slice_from_vec [i32] pvi )
    // bounded: asked for with its corners
    : ( Vec i32 ) start ( vec_with_cap [i32] / nc 3 )
    ( vec_push [i32] start # i32 0 )
    : ~ i k 0
    ~ < k nc {
        : i x # i ( slice_at [i32] pv k )
        ? < x 0 { ( slice_put [i32] pv k # i32 - -1 x ) ( vec_push [i32] start # i32 + k 1 ) } {}
        = k + k 1
    }
    ? != nc # i ( vec_at [i32] start - ( vec_len [i32] start ) 1 ) { ( vec_push [i32] start # i32 nc ) } {}
    = . m corner pvi
    = . m start start
    : i np / ( vec_len [f32] . m pos ) 3
    : i nf ( poly_faces m )
    : s bad ( poly_problem m )
    ? != 0 ( nurl_str_len bad ) { ( fb_fail e bad ) ^ m } {}
    : i first ( fb_first d rec )
    = . m nrm ( __layer d ( fb_named d first `LayerElementNormal` ) `Normals` `NormalsIndex` `NormalIndex` 3 np nc nf F e )
    : ~ i luv ( fb_named d first `LayerElementUV` )
    = . m uv ( __layer d luv `UV` `UVIndex` `UVIndex` 2 np nc nf T e )
    ? >= luv 0 { = luv ( fb_named d ( fb_next d luv ) `LayerElementUV` ) } {}
    = . m uv1 ( __layer d luv `UV` `UVIndex` `UVIndex` 2 np nc nf T e )
    = . m col ( __layer d ( fb_named d first `LayerElementColor` ) `Colors` `ColorIndex` `ColorsIndex` 4 np nc nf F e )
    ? ( poly_has . m nrm ) { = . m tan ( __tangents d first np nc nf m e ) } { ( __make_normals d first m e ) }
    ? > slots 1 { = . m part ( __slots d ( fb_named d first `LayerElementMaterial` ) nf slots e ) } {}
    ^ m
}

@ __by FbDoc d i rec → i {
    : i r ( fb_child d rec `MappingInformationType` )
    ? ( fb_is d r 0 `ByPolygonVertex` ) { ^ 2 } {}
    ? | ( fb_is d r 0 `ByVertice` ) ( fb_is d r 0 `ByVertex` ) { ^ 1 } {}
    ? | ( fb_is d r 0 `ByPolygon` ) ( fb_is d r 0 `ByFace` ) { ^ 3 } {}
    ? ( fb_is d r 0 `AllSame` ) { ^ 4 } {}
    ? ( fb_is d r 0 `ByEdge` ) { ^ 5 } {}
    ^ 0
}

@ _poly_by i k → PolyBy {
    ^ ?? k { 1 → @ PolyBy { ByPoint } 2 → @ PolyBy { ByCorner } 3 → @ PolyBy { ByFace } 4 → @ PolyBy { ByAll } _ → @ PolyBy { ByNone } }
}

// One layer of values. `up`: v runs upwards in the file.
@ __layer FbDoc d i rec s values s index s index2 i width i np i nc i nf b up inout FbState e → PolyAttr {
    ? < rec 0 { ^ ( poly_none ) } {}
    : ~ i by ( __by d rec )
    : ( Vec f32 ) val ( fb_f32s d ( fb_child d rec values ) e )
    : i ir0 ( fb_child d rec index )
    : i ir ? < ir0 0 ( fb_child d rec index2 ) ir0
    : ( Vec i32 ) ix ? ( fb_is d ( fb_child d rec `ReferenceInformationType` ) 0 `Direct` ) ( vec_new [i32] ) ( fb_i32s d ir e )
    : i n ? > ( vec_len [i32] ix ) 0 ( vec_len [i32] ix ) / ( vec_len [f32] val ) width
    // (some write "by polygon" and mean its corners)
    ? & == by 3 & == n nc != nf nc { = by 2 } {}
    ? | == by 0 | == by 5 == ( vec_len [f32] val ) 0 { ^ ( poly_none ) } {}
    ? up {
        : ( Slice f32 ) v ( slice_from_vec [f32] val )
        : ~ i k 1
        ~ < k ( slice_len [f32] v ) { ( slice_put [f32] v k # f32 - 1.0 # f ( slice_at [f32] v k ) ) = k + k 2 }
    } {}
    ^ ( poly_attr ( _poly_by by ) val ix )
}

// Tangents with the side the third axis is on, where normals, tangents and
// binormals are written the same way.
@ __tangents FbDoc d i first i np i nc i nf Poly m inout FbState e → PolyAttr {
    : i rt ( fb_named d first `LayerElementTangent` )
    : i rb ( fb_named d first `LayerElementBinormal` )
    ? | < rt 0 < rb 0 { ^ ( poly_none ) } {}
    : PolyAttr t ( __layer d rt `Tangents` `TangentsIndex` `TangentIndex` 3 np nc nf F e )
    : PolyAttr b ( __layer d rb `Binormals` `BinormalsIndex` `BinormalIndex` 3 np nc nf F e )
    : i n ( vec_len [f32] . t val )
    ? | | | == n 0 != n ( vec_len [f32] . b val ) != n ( vec_len [f32] . . m nrm val )
    | | != # i . t by # i . b by != # i . t by # i . . m nrm by | | > ( vec_len [i32] . t ix ) 0 > ( vec_len [i32] . b ix ) 0 > ( vec_len [i32] . . m nrm ix ) 0 { ^ ( poly_none ) } {}
    // bounded: as many as its normals, which were asked for
    : ( Vec f32 ) out ( vec_with_cap [f32] * 4 / n 3 )
    : ~ i k 0
    ~ < k / n 3 {
        : V3 x ( at3 . t val k )
        ( push3 out x )
        ( vec_push [f32] out # f32 ? < ( v3_dot ( v3_cross ( at3 . . m nrm val k ) x ) ( at3 . b val k ) ) 0.0 -1.0 1.0 )
        = k + k 1
    }
    ^ ( poly_attr . t by out ( vec_new [i32] ) )
}

// The material slot of every face.
@ __slots FbDoc d i rec i nf i slots inout FbState e → ( Vec i32 ) {
    // bounded: one a face, asked for with its corners
    : ( Vec i32 ) out ( vec_zeroed [i32] nf )
    ? < rec 0 { ^ out } {}
    : ( Vec i32 ) x ( fb_i32s d ( fb_child d rec `Materials` ) e )
    : i by ( __by d rec )
    : i n ( vec_len [i32] x )
    : ~ i k 0
    ~ < k nf {
        : i at ? == by 3 k 0
        : i s ? < at n # i ( vec_at [i32] x at ) 0
        ( vec_put [i32] out k # i32 ? & >= s 0 < s slots s 0 )
        = k + k 1
    }
    ^ out
}

// ── normals from smoothing ──

@ __root ( Slice i32 ) up i k → i {
    : ~ i x k
    ~ != x # i ( slice_at [i32] up x ) {
        ( slice_put [i32] up x ( slice_at [i32] up # i ( slice_at [i32] up x ) ) )
        = x # i ( slice_at [i32] up x )
    }
    ^ x
}

@ __join ( Slice i32 ) up i a i b → v {
    : i x ( __root up a )
    : i y ( __root up b )
    ? < x y { ( slice_put [i32] up y # i32 x ) } { ( slice_put [i32] up x # i32 y ) }
}

// Normals for a mesh that has none: corners of one point share theirs across
// the edges that the file calls smooth, by edge or by the faces' groups. With
// no word about smoothing the mesh is faceted.
@ __make_normals FbDoc d i first inout Poly m inout FbState e → v {
    : i rec ( fb_named d first `LayerElementSmoothing` )
    : i by ( __by d rec )
    : ( Vec i ) sm ( fb_ints d ( fb_child d rec `Smoothing` ) e )
    : i ns ( vec_len [i] sm )
    : ~ b any F
    ~ x sm { ? != x 0 { = any T } {} }
    ? | ! any & != by 3 != by 5 { = . m nrm ( poly_flat_normals m ) ^ } {}
    : i nc ( vec_len [i32] . m corner )
    : i nf ( poly_faces m )
    : ( Slice i32 ) co ( slice_from_vec [i32] . m corner )
    : ( Slice i32 ) st ( slice_from_vec [i32] . m start )
    // bounded: asked for with its corners
    : ( Vec i32 ) sets ( vec_with_cap [i32] nc )
    // bounded: asked for with its corners
    : ( Vec i32 ) face_of ( vec_zeroed [i32] nc )
    // bounded: asked for with its corners
    : ( Vec i32 ) after ( vec_zeroed [i32] nc )
    : ~ i k 0
    ~ < k nc { ( vec_push [i32] sets # i32 k ) = k + k 1 }
    : ~ i fc 0
    ~ < fc nf {
        : i a # i ( slice_at [i32] st fc )
        : i z # i ( slice_at [i32] st + fc 1 )
        : ~ i c a
        ~ < c z {
            ( vec_put [i32] face_of c # i32 fc )
            ( vec_put [i32] after c # i32 ? < + c 1 z + c 1 a )
            = c + c 1
        }
        = fc + fc 1
    }
    : ( Slice i32 ) up ( slice_from_vec [i32] sets )
    // the edges that are smooth, by their two points
    : ( HashMap i i ) soft ( map_new [i i] )
    ? == by 5 {
        : ( Vec i ) edges ( fb_ints d ( fb_named d first `Edges` ) e )
        = k 0
        ~ & < k ( vec_len [i] edges ) < k ns {
            : i c ( vec_at [i] edges k )
            ? & & >= c 0 < c nc != 0 ( vec_at [i] sm k ) { ( _fb_put soft ( __edge co ( vec_at [i32] after c ) c ) 1 ) } {}
            = k + k 1
        }
    } {}
    // the corner that first had each edge
    : ( HashMap i i ) seen ( map_new [i i] )
    = k 0
    ~ < k nc {
        : i key ( __edge co ( vec_at [i32] after k ) k )
        : i o ( _fb_get seen key )
        ? < o 0 { ( _fb_put seen key k ) } {
            : b smooth ? == by 5 >= ( _fb_get soft key ) 0 {
                : i ga ?? ( vec_get [i] sm # i ( vec_at [i32] face_of k ) ) { T x → x F → 0 }
                : i gb ?? ( vec_get [i] sm # i ( vec_at [i32] face_of o ) ) { T x → x F → 0 }
                != 0 & ga gb
            }
            ? smooth {
                : i ka # i ( vec_at [i32] after k )
                : i oa # i ( vec_at [i32] after o )
                ? == ( slice_at [i32] co k ) ( slice_at [i32] co o ) { ( __join up k o ) ( __join up ka oa ) } { ( __join up k oa ) ( __join up ka o ) }
            } {}
        }
        = k + k 1
    }
    : PolyAttr flat ( poly_flat_normals m )
    // bounded: asked for with its corners
    : ( Vec V3 ) sum ( vec_zeroed [V3] nc )
    // bounded: asked for with its corners
    : ( Vec i32 ) ix ( vec_with_cap [i32] nc )
    = k 0
    ~ < k nc {
        : i r ( __root up k )
        ( vec_push [i32] ix # i32 r )
        ( vec_put [V3] sum r ( v3_add ( vec_at [V3] sum r ) ( at3 . flat val # i ( vec_at [i32] face_of k ) ) ) )
        = k + k 1
    }
    // bounded: asked for with its corners
    : ( Vec f32 ) val ( vec_with_cap [f32] * 3 nc )
    ~ x sum { ( push3 val ( v3_unit x ) ) }
    = . m nrm ( poly_attr @ PolyBy { ByCorner } val ix )
}

@ __edge ( Slice i32 ) corner i32 after i c → i {
    : i a # i ( slice_at [i32] corner c )
    : i b # i ( slice_at [i32] corner # i after )
    ^ ? < a b | << a 32 b | << b 32 a
}

// ── skins ──

// The bone (an object) of each cluster, what takes the mesh node's space to the
// bone's, and which points it holds how strongly.
: FbCluster { i bone Aff bind ( Vec i32 ) point ( Vec f ) weight }

@ _aff_of16 ( Vec f ) v → Aff {
    ? < ( vec_len [f] v ) 16 { ^ ( aff_one ) } {}
    ^ @ Aff {
        @ V3 { ( vec_at [f] v 0 ) ( vec_at [f] v 1 ) ( vec_at [f] v 2 ) }
        @ V3 { ( vec_at [f] v 4 ) ( vec_at [f] v 5 ) ( vec_at [f] v 6 ) }
        @ V3 { ( vec_at [f] v 8 ) ( vec_at [f] v 9 ) ( vec_at [f] v 10 ) }
        @ V3 { ( vec_at [f] v 12 ) ( vec_at [f] v 13 ) ( vec_at [f] v 14 ) }
    }
}

@ fb_clusters FbFile w i geometry inout FbState e → ( Vec FbCluster ) {
    : ( Vec FbCluster ) out ( vec_new [FbCluster] )
    : ( Vec i ) defs ( fb_all_in w geometry @ FbKind { FbDeformer } )
    ~ s defs {
        ? ( fb_class_is w s `Skin` ) {
            : ( Vec i ) cl ( fb_all_in w s @ FbKind { FbDeformer } )
            ~ c cl {
                : i bone ( fb_in_of w c @ FbKind { FbModel } )
                : i rec . ( fb_obj w c ) rec
                ? >= bone 0 {
                    : ( Vec i32 ) p ( fb_i32s . w d ( fb_child . w d rec `Indexes` ) e )
                    : ( Vec f ) g ( fb_floats . w d ( fb_child . w d rec `Weights` ) e )
                    : ( Vec f ) t ( fb_floats . w d ( fb_child . w d rec `Transform` ) e )
                    ( vec_push [FbCluster] out @ FbCluster { bone ( _aff_of16 t ) p g } )
                } {}
            }
        } {}
    }
    ^ out
}

// ── blend shapes ──

// A channel's shapes, at how many per cent each is there in full, and at how
// many it stands. `share`: of a shape's change for each of the points it names
// (Blender writes these where others write the per cents), empty for all of it.
// What moves it is the property `prop` of the object `channel`; a shape is the
// record that holds its points.
: FbChannel { i channel i prop ( Vec i ) shapes ( Vec String ) names ( Vec f ) full f percent ( Vec f ) share }

@ fb_channels FbFile w i geometry b blender inout FbState e → ( Vec FbChannel ) {
    : ( Vec FbChannel ) out ( vec_new [FbChannel] )
    : ( Vec i ) defs ( fb_all_in w geometry @ FbKind { FbDeformer } )
    ~ s defs {
        ? ( fb_class_is w s `BlendShape` ) {
            : ( Vec i ) ch ( fb_all_in w s @ FbKind { FbDeformer } )
            ~ c ch {
                : ( Vec i ) sh ( fb_all_in w c @ FbKind { FbGeometry } )
                : ( Vec f ) full0 ( fb_floats . w d ( fb_child . w d . ( fb_obj w c ) rec `FullWeights` ) e )
                : i n ( vec_len [i] sh )
                ? > n 1000 { ( fb_fail e `more than 1000 shapes in one channel` ) ^ out } {}
                : i crec . ( fb_obj w c ) rec
                : f percent ( fb_f w ( fb_obj w c ) `DeformPercent` ( fb_num . w d ( fb_child . w d crec `DeformPercent` ) 0 0.0 ) )
                : b shares & blender == n 1
                // in the order of their weights
                : ( Vec i ) shapes ( vec_new [i] )
                : ( Vec String ) names ( vec_new [String] )
                : ( Vec f ) full ( vec_new [f] )
                : ~ i k 0
                ~ < k n {
                    : f x ? shares 100.0 ?? ( vec_get [f] full0 k ) { T v → v F → 100.0 }
                    : ~ i at ( vec_len [f] full )
                    ~ & > at 0 > ( vec_at [f] full - at 1 ) x { = at - at 1 }
                    : b _a ( vec_insert [f] full at x )
                    : b _b ( vec_insert [i] shapes at . ( fb_obj w ( vec_at [i] sh k ) ) rec )
                    : b _c ( vec_insert [String] names at ( fb_name w ? == n 1 c ( vec_at [i] sh k ) ) )
                    = k + k 1
                }
                ? > n 0 { ( vec_push [FbChannel] out @ FbChannel { c FB_PERCENT shapes names full percent ? shares full0 ( vec_new [f] ) } ) } {}
            }
        } {}
    }
    // shapes the geometry holds itself, which 7.1 files have
    : FbObj go ( fb_obj w geometry )
    : ~ i r ( fb_named . w d ( fb_first . w d . go rec ) `Shape` )
    : ~ i k 0
    ~ >= r 0 {
        ? >= k FB_SHAPES_MOST { ( fb_fail e `more shapes in one geometry than are told apart` ) ^ out } {}
        : String name ( fb_text . w d r 0 )
        : ( Vec i ) shapes ( vec_new [i] )
        ( vec_push [i] shapes r )
        : ( Vec f ) full ( vec_new [f] )
        ( vec_push [f] full 100.0 )
        : f percent ( fb_f w go ( string_data name ) 0.0 )
        : ( Vec String ) names ( vec_new [String] )
        ( vec_push [String] names name )
        ( vec_push [FbChannel] out @ FbChannel { geometry + FB_SHAPES k shapes names full percent ( vec_new [f] ) } )
        = r ( fb_named . w d ( fb_next . w d r ) `Shape` )
        = k + k 1
    }
    ^ out
}

// A shape's changes of positions and of normals, three numbers for each point.
@ fb_shape FbDoc d i rec i np s which ( Vec f ) share inout FbState e → ( Vec f32 ) {
    : ( Vec i32 ) ix ( fb_i32s d ( fb_child d rec `Indexes` ) e )
    : ( Vec f32 ) v ( fb_f32s d ( fb_child d rec which ) e )
    ? != ( vec_len [f32] v ) * 3 ( vec_len [i32] ix ) { ^ ( vec_new [f32] ) } {}
    ? ( fb_may e np 48 ) {} { ^ ( vec_new [f32] ) }
    // bounded: asked for just now
    : ( Vec f32 ) out ( vec_zeroed [f32] * 3 np )
    : i ns ( vec_len [f] share )
    : ~ i k 0
    ~ < k ( vec_len [i32] ix ) {
        : i p # i ( vec_at [i32] ix k )
        ? & >= p 0 < p np { ( put3 out p ( v3_scale ( at3 v k ) ? > ns k * 0.01 ( vec_at [f] share k ) 1.0 ) ) } {}
        = k + k 1
    }
    ^ out
}
