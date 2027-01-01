// model3d/fbx_objects.nu — the objects of an FBX file, what they are connected
// to, and their properties: an object's own, or its kind's template.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/hashmap.nu`
$ `stdlib/std/hash_keyed.nu`
$ `deps/vmath/src/vmath.nu`
$ `fbx_tree.nu`

: | FbKind { FbRoot FbModel FbGeometry FbMaterial FbTexture FbLayered FbVideo FbAttribute FbDeformer FbStack FbLayer FbCurveNode FbCurve FbOther }

// `list`: the record that holds the object's Properties70, -1 for none.
: FbObj { i rec i id FbKind kind i list i template }

// `prop`: the record of the connection when it goes to a property of `dst`, -1
// when it goes to the object itself.
: FbConn { i src i dst i prop }

: FbFile {
    FbDoc d
    ( Vec FbObj ) objs  // 0 is the root of the scene
    ( Vec FbConn ) conns
    ( Vec i ) to_at  // where in `to` the connections into object k start
    ( Vec i ) to
    ( Vec i ) from_at  // …and in `from` those out of it
    ( Vec i ) from
    ( HashMap i i ) defaults  // a template's property by the hash of its name
    FbObj settings
}

@ fb_kind_of FbDoc d i rec → FbKind {
    ? ( fb_name_is d rec `Model` ) { ^ @ FbKind { FbModel } } {}
    ? ( fb_name_is d rec `Geometry` ) { ^ @ FbKind { FbGeometry } } {}
    ? ( fb_name_is d rec `Material` ) { ^ @ FbKind { FbMaterial } } {}
    ? ( fb_name_is d rec `Texture` ) { ^ @ FbKind { FbTexture } } {}
    ? ( fb_name_is d rec `LayeredTexture` ) { ^ @ FbKind { FbLayered } } {}
    ? ( fb_name_is d rec `Video` ) { ^ @ FbKind { FbVideo } } {}
    ? ( fb_name_is d rec `NodeAttribute` ) { ^ @ FbKind { FbAttribute } } {}
    ? ( fb_name_is d rec `Deformer` ) { ^ @ FbKind { FbDeformer } } {}
    ? ( fb_name_is d rec `AnimationStack` ) { ^ @ FbKind { FbStack } } {}
    ? ( fb_name_is d rec `AnimationLayer` ) { ^ @ FbKind { FbLayer } } {}
    ? ( fb_name_is d rec `AnimationCurveNode` ) { ^ @ FbKind { FbCurveNode } } {}
    ? ( fb_name_is d rec `AnimationCurve` ) { ^ @ FbKind { FbCurve } } {}
    ^ @ FbKind { FbOther }
}

@ __hash_name ( Slice u ) name i template → i { ^ ( hash_mix + * template 0x9E3779B97F4A7C1 ( hash_bytes name ) ) }

@ _fb_get ( HashMap i i ) m i key → i {
    ^ ?? ( map_get [i i] m key \ i x → i { ^ ( hash_untrusted_int x ) } \ i x i y → b { ^ == x y } ) { T v → v F → -1 }
}

@ _fb_put ( HashMap i i ) m i key i v → v {
    ? >= ( _fb_get m key ) 0 { ^ } {}
    : ?i _o ( map_set [i i] m key v \ i x → i { ^ ( hash_untrusted_int x ) } \ i x i y → b { ^ == x y } )
}

@ fb_file sink FbDoc d → FbFile {
    : ( Vec FbObj ) objs ( vec_new [FbObj] )
    : ( Vec FbConn ) conns ( vec_new [FbConn] )
    : ( HashMap i i ) defaults ( map_new [i i] )
    : ( HashMap i i ) by_id ( map_new [i i] )
    : ( HashMap i i ) types ( map_new [i i] )
    // the templates
    : ~ i t ( fb_named d ( fb_first d ( fb_child d 0 `Definitions` ) ) `ObjectType` )
    ~ >= t 0 {
        : i list ( fb_child d ( fb_child d t `PropertyTemplate` ) `Properties70` )
        ? >= list 0 {
            ( _fb_put types ( hash_bytes ( fb_bytes d t 0 ) ) t )
            : ~ i p ( fb_named d ( fb_first d list ) `P` )
            ~ >= p 0 {
                ( _fb_put defaults ( __hash_name ( fb_bytes d p 0 ) t ) p )
                = p ( fb_named d ( fb_next d p ) `P` )
            }
        } {}
        = t ( fb_named d ( fb_next d t ) `ObjectType` )
    }
    // the objects
    ( vec_push [FbObj] objs @ FbObj { -1 0 @ FbKind { FbRoot } -1 -1 } )
    ( _fb_put by_id 0 0 )
    : ~ i o ( fb_first d ( fb_child d 0 `Objects` ) )
    ~ >= o 0 {
        ? == . ( fb_prop d o 0 ) kind 73 {
            : i id ( fb_int d o 0 0 )
            : FbRec r ( vec_at [FbRec] . d recs o )
            ( _fb_put by_id id ( vec_len [FbObj] objs ) )
            ( vec_push [FbObj] objs @ FbObj {
                o id ( fb_kind_of d o ) ( fb_child d o `Properties70` )
                ( _fb_get types ( hash_bytes ( slice_window [u] . d src . r name . r name_len ) ) )
            } )
        } {}
        = o ( fb_next d o )
    }
    // the connections
    : ~ i c ( fb_named d ( fb_first d ( fb_child d 0 `Connections` ) ) `C` )
    ~ >= c 0 {
        : b op ( fb_is d c 0 `OP` )
        ? | op ( fb_is d c 0 `OO` ) {
            : i src ( _fb_get by_id ( fb_int d c 1 -1 ) )
            : i dst ( _fb_get by_id ( fb_int d c 2 -1 ) )
            ? & > src 0 >= dst 0 { ( vec_push [FbConn] conns @ FbConn { src dst ? op c -1 } ) } {}
        } {}
        = c ( fb_named d ( fb_next d c ) `C` )
    }
    : i n ( vec_len [FbObj] objs )
    // bounded: one for each object of the file
    : ( Vec i ) to_at ( vec_zeroed [i] + n 1 )
    // bounded: one for each object of the file
    : ( Vec i ) from_at ( vec_zeroed [i] + n 1 )
    : ( Vec i ) to ( __sorted conns to_at n T )
    : ( Vec i ) from ( __sorted conns from_at n F )
    : i set ( fb_child d 0 `GlobalSettings` )
    ^ @ FbFile { d objs conns to_at to from_at from defaults @ FbObj { set 0 @ FbKind { FbOther } ( fb_child d set `Properties70` ) -1 } }
}

// The connections by one of their ends, in the file's order for each; `at` is
// filled with where each object's start.
@ __sorted ( Vec FbConn ) conns ( Vec i ) at i n b by_dst → ( Vec i ) {
    : i m ( vec_len [FbConn] conns )
    : ~ i k 0
    ~ < k m {
        : FbConn c ( vec_at [FbConn] conns k )
        : i e ? by_dst . c dst . c src
        ( vec_put [i] at + e 1 + 1 ( vec_at [i] at + e 1 ) )
        = k + k 1
    }
    = k 0
    ~ < k n { ( vec_put [i] at + k 1 + ( vec_at [i] at k ) ( vec_at [i] at + k 1 ) ) = k + k 1 }
    // bounded: one for each object of the file
    : ( Vec i ) fill ( vec_clone [i] at )
    // bounded: one for each connection of the file
    : ( Vec i ) out ( vec_zeroed [i] m )
    = k 0
    ~ < k m {
        : FbConn c ( vec_at [FbConn] conns k )
        : i e ? by_dst . c dst . c src
        ( vec_put [i] out ( vec_at [i] fill e ) k )
        ( vec_put [i] fill e + 1 ( vec_at [i] fill e ) )
        = k + k 1
    }
    ^ out
}

// ── connections ──

@ fb_obj FbFile w i o → FbObj { ^ ( vec_at [FbObj] . w objs o ) }

@ fb_objects FbFile w → i { ^ ( vec_len [FbObj] . w objs ) }

@ fb_is_kind FbFile w i o FbKind kind → b { ^ == # i . ( vec_at [FbObj] . w objs o ) kind # i kind }

// How many connections end in object o, and the k-th of them.
@ fb_ins FbFile w i o → i { ^ - ( vec_at [i] . w to_at + o 1 ) ( vec_at [i] . w to_at o ) }

@ fb_in FbFile w i o i k → FbConn { ^ ( vec_at [FbConn] . w conns ( vec_at [i] . w to + ( vec_at [i] . w to_at o ) k ) ) }

@ fb_outs FbFile w i o → i { ^ - ( vec_at [i] . w from_at + o 1 ) ( vec_at [i] . w from_at o ) }

@ fb_out FbFile w i o i k → FbConn { ^ ( vec_at [FbConn] . w conns ( vec_at [i] . w from + ( vec_at [i] . w from_at o ) k ) ) }

// The first object of a kind connected to o, -1 for none.
@ fb_in_of FbFile w i o FbKind kind → i {
    : i n ( fb_ins w o )
    : ~ i k 0
    ~ < k n {
        : FbConn c ( fb_in w o k )
        ? ( fb_is_kind w . c src kind ) { ^ . c src } {}
        = k + k 1
    }
    ^ -1
}

@ fb_all_in FbFile w i o FbKind kind → ( Vec i ) {
    : ( Vec i ) out ( vec_new [i] )
    : i n ( fb_ins w o )
    : ~ i k 0
    ~ < k n {
        : FbConn c ( fb_in w o k )
        ? ( fb_is_kind w . c src kind ) { ( vec_push [i] out . c src ) } {}
        = k + k 1
    }
    ^ out
}

// The name of the property a connection goes to, empty for none.
@ fb_conn_prop FbFile w FbConn c → ( Slice u ) { ^ ( fb_bytes . w d ? < . c prop 0 0 . c prop 3 ) }

// An object's class, its third property: "Mesh", "LimbNode", "Skin", ….
@ fb_class_is FbFile w i o s class → b { ^ ( fb_is . w d . ( fb_obj w o ) rec 2 class ) }

// bounded: one name of the file
@ fb_name FbFile w i o → String { ^ ( _tx_name ( string_bytes ( fb_object_name . w d . ( fb_obj w o ) rec ) ) ) }

// ── properties ──

// The record of a property: the object's own, else the template's, else -1.
@ fb_find FbFile w FbObj o s name → i {
    : i own ( fb_find_own w o name )
    ? | >= own 0 < . o template 0 { ^ own } {}
    : ( Slice u ) want ( slice_of_str name )
    : i r ( _fb_get . w defaults ( __hash_name want . o template ) )
    ^ ? & >= r 0 ( slice_bytes_eq ( fb_bytes . w d r 0 ) want ) r -1
}

// (of two with one name the last counts)
@ fb_find_own FbFile w FbObj o s name → i {
    : ( Slice u ) want ( slice_of_str name )
    : ~ i r ( fb_first . w d . o list )
    : ~ i found -1
    ~ >= r 0 {
        ? ( slice_bytes_eq ( fb_bytes . w d r 0 ) want ) { = found r } {}
        = r ( fb_next . w d r )
    }
    ^ found
}

@ fb_has FbFile w FbObj o s name → b { ^ >= ( fb_find w o name ) 0 }

@ fb_f FbFile w FbObj o s name f or → f { ^ ( fb_num . w d ( fb_find w o name ) 4 or ) }

@ fb_i FbFile w FbObj o s name i or → i { ^ ( fb_int . w d ( fb_find w o name ) 4 or ) }

@ fb_v3 FbFile w FbObj o s name V3 or → V3 { ^ ( fb_v3_at w ( fb_find w o name ) or ) }

@ fb_v3_at FbFile w i r V3 or → V3 {
    ? | < r 0 < ( fb_nprops . w d r ) 7 { ^ or } {}
    ^ @ V3 { ( fb_num . w d r 4 . or x ) ( fb_num . w d r 5 . or y ) ( fb_num . w d r 6 . or z ) }
}
