// model3d/usd_subdiv.nu — Catmull and Clark's subdivision of a mesh of polygons:
// each step cuts a face into one four-sided face for each of its corners and
// moves the points towards the smooth surface. Creases stay as sharp as they are
// told for as many steps, borders are curves of their own points.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/hashmap.nu`
$ `stdlib/std/hash_keyed.nu`
$ `deps/vmath/src/vmath.nu`
$ `fbx_poly.nu`

// How sharp an edge is (by its two points) and a point; 10 is for good. `tight`:
// a border's point with one face stays where it is.
: Sharp { ( HashMap i i ) edge ( Vec f ) edge_by ( HashMap i i ) point ( Vec f ) point_by b tight }

@ sharp_none → Sharp { ^ @ Sharp { ( map_new [i i] ) ( vec_new [f] ) ( map_new [i i] ) ( vec_new [f] ) T } }

@ __find ( HashMap i i ) m i key → i {
    ^ ?? ( map_get [i i] m key \ i x → i { ^ ( hash_untrusted_int x ) } \ i x i y → b { ^ == x y } ) { T v → v F → -1 }
}

@ __keep ( HashMap i i ) m i key i v → v {
    : ?i _o ( map_set [i i] m key v \ i x → i { ^ ( hash_untrusted_int x ) } \ i x i y → b { ^ == x y } )
}

inline @ __edge_key i a i b → i { ^ ? < a b | << a 32 b | << b 32 a }

@ sharp_edge Sharp s i a i b0 f by → v {
    ( __keep . s edge ( __edge_key a b0 ) ( vec_len [f] . s edge_by ) )
    ( vec_push [f] . s edge_by by )
}

@ sharp_point Sharp s i p f by → v {
    ( __keep . s point p ( vec_len [f] . s point_by ) )
    ( vec_push [f] . s point_by by )
}

@ __sharp_at ( HashMap i i ) m ( Vec f ) by i key → f { : i k ( __find m key ) ^ ? < k 0 0.0 ( vec_at [f] by k ) }

inline @ __p3 ( Slice f32 ) v i k → V3 {
    ^ @ V3 { # f ( slice_at [f32] v * 3 k ) # f ( slice_at [f32] v + * 3 k 1 ) # f ( slice_at [f32] v + * 3 k 2 ) }
}

// What a step needs to know of a mesh, whatever lies on its points: its edges by
// their two points, the edge from each corner to the next, how many faces each
// edge has and how sharp it is; and of each point how many faces, edges and
// sharp edges it has, how sharp those are together, and whether it is told to
// be sharp itself.
: Weave {
    i points
    ( Vec i32 ) ea
    ( Vec i32 ) eb
    ( Vec i32 ) edge_of
    ( Vec i32 ) faces
    ( Vec f ) by
    ( Vec i32 ) many
    ( Vec i32 ) edges
    ( Vec i32 ) folds
    ( Vec f ) fold_by
    ( Vec b ) border
    ( Vec f ) told
    b tight
}

@ __one_more ( Vec i32 ) count i p → v { ( vec_put [i32] count p + ( vec_at [i32] count p ) # i32 1 ) }

// The weave of m; `next` becomes the sharpness of the finer mesh, whose points
// stand in this order: the old ones, one for each edge, one for each face.
@ __weave Poly m Sharp sharp Sharp next → Weave {
    : ( Slice i32 ) co ( slice_from_vec [i32] . m corner )
    : ( Slice i32 ) st ( slice_from_vec [i32] . m start )
    : i np / ( vec_len [f32] . m pos ) 3
    : i nf ( poly_faces m )
    : i nc # i ( slice_at [i32] st nf )
    : ( HashMap i i ) names ( map_with_cap [i i] nc \ i x → i { ^ ( hash_untrusted_int x ) } )
    : Weave w @ Weave {
        // bounded: one a corner of a mesh whose finer one __refine has found room for
        np ( vec_new [i32] ) ( vec_new [i32] ) ( vec_zeroed [i32] nc ) ( vec_new [i32] ) ( vec_new [f] )
        // bounded: one a point of such a mesh
        ( vec_zeroed [i32] np ) ( vec_zeroed [i32] np ) ( vec_zeroed [i32] np ) ( vec_zeroed [f] np ) ( vec_zeroed [b] np ) ( vec_with_cap [f] np )
        . sharp tight
    }
    : ~ i fc 0
    ~ < fc nf {
        : i a # i ( slice_at [i32] st fc )
        : i z # i ( slice_at [i32] st + fc 1 )
        : ~ i k a
        ~ < k z {
            : i p # i ( slice_at [i32] co k )
            : i q # i ( slice_at [i32] co ? < + k 1 z + k 1 a )
            : i key ( __edge_key p q )
            : ~ i e ( __find names key )
            ? < e 0 {
                = e ( vec_len [i32] . w ea )
                ( __keep names key e )
                ( vec_push [i32] . w ea # i32 p )
                ( vec_push [i32] . w eb # i32 q )
                ( vec_push [i32] . w faces # i32 0 )
            } {}
            ( vec_put [i32] . w edge_of k # i32 e )
            ( __one_more . w faces e )
            ( __one_more . w many p )
            = k + k 1
        }
        = fc + fc 1
    }
    : i ne ( vec_len [i32] . w ea )
    : ~ i e 0
    ~ < e ne {
        : i a # i ( vec_at [i32] . w ea e )
        : i b0 # i ( vec_at [i32] . w eb e )
        : b rim != # i ( vec_at [i32] . w faces e ) 2
        : f told ( __sharp_at . sharp edge . sharp edge_by ( __edge_key a b0 ) )
        : f by ? rim 10.0 told
        ( vec_push [f] . w by by )
        ( __one_more . w edges a ) ( __one_more . w edges b0 )
        ? > by 0.0 {
            ( __one_more . w folds a ) ( __one_more . w folds b0 )
            ( vec_put [f] . w fold_by a + by ( vec_at [f] . w fold_by a ) )
            ( vec_put [f] . w fold_by b0 + by ( vec_at [f] . w fold_by b0 ) )
        } {}
        ? rim { ( vec_put [b] . w border a T ) ( vec_put [b] . w border b0 T ) } {}
        // what is left of its sharpness goes to both halves
        ? > told 0.0 {
            : f left ? >= told 10.0 10.0 - told 1.0
            ? > left 0.0 { ( sharp_edge next a + np e left ) ( sharp_edge next + np e b0 left ) } {}
        } {}
        = e + e 1
    }
    : ~ i p 0
    ~ < p np {
        : f told ( __sharp_at . sharp point . sharp point_by p )
        ( vec_push [f] . w told told )
        ? > told 0.0 { : f left ? >= told 10.0 10.0 - told 1.0 ? > left 0.0 { ( sharp_point next p left ) } {} } {}
        = p + p 1
    }
    ^ w
}

// What lies on the points, three numbers each, on those of the finer mesh.
@ __woven Poly m Weave w ( Vec f32 ) on → ( Vec f32 ) {
    : ( Slice f32 ) pos ( slice_from_vec [f32] on )
    : ( Slice i32 ) co ( slice_from_vec [i32] . m corner )
    : ( Slice i32 ) st ( slice_from_vec [i32] . m start )
    : i np . w points
    : i nf ( poly_faces m )
    : i ne ( vec_len [i32] . w ea )
    // bounded: the finer mesh, which __refine has found room for
    : ( Vec f32 ) out ( vec_zeroed [f32] * 3 + + np ne nf )
    // bounded: one an edge of such a mesh
    : ( Vec V3 ) mids ( vec_zeroed [V3] ne )  // the sum of its faces' middles
    // bounded: one a point of such a mesh
    : ( Vec V3 ) around ( vec_zeroed [V3] np )  // …of a point's faces
    // bounded: one a point of such a mesh
    : ( Vec V3 ) ends ( vec_zeroed [V3] np )  // the other ends of its edges
    // bounded: one a point of such a mesh
    : ( Vec V3 ) along ( vec_zeroed [V3] np )  // …of its sharp ones
    : ~ i fc 0
    ~ < fc nf {
        : i a # i ( slice_at [i32] st fc )
        : i z # i ( slice_at [i32] st + fc 1 )
        : ~ V3 c ( v3_zero )
        : ~ i k a
        ~ < k z { = c ( v3_add c ( __p3 pos # i ( slice_at [i32] co k ) ) ) = k + k 1 }
        = c ? > z a ( v3_scale c / 1.0 # f - z a ) c
        ( put3 out + + np ne fc c )
        = k a
        ~ < k z {
            ( __sum_at mids # i ( vec_at [i32] . w edge_of k ) c )
            ( __sum_at around # i ( slice_at [i32] co k ) c )
            = k + k 1
        }
        = fc + fc 1
    }
    : ~ i e 0
    ~ < e ne {
        : i a # i ( vec_at [i32] . w ea e )
        : i b0 # i ( vec_at [i32] . w eb e )
        : V3 pa ( __p3 pos a )
        : V3 pb ( __p3 pos b0 )
        : f by ( vec_at [f] . w by e )
        : V3 half ( v3_scale ( v3_add pa pb ) 0.5 )
        : V3 soft ? != # i ( vec_at [i32] . w faces e ) 2 half ( v3_scale ( v3_add ( v3_add pa pb ) ( vec_at [V3] mids e ) ) 0.25 )
        ( put3 out + np e ( v3_lerp soft half ( f_clamp by 0.0 1.0 ) ) )
        ( __sum_at ends a pb ) ( __sum_at ends b0 pa )
        ? > by 0.0 { ( __sum_at along a pb ) ( __sum_at along b0 pa ) } {}
        = e + e 1
    }
    : ~ i p 0
    ~ < p np {
        : V3 at ( __p3 pos p )
        : i n # i ( vec_at [i32] . w many p )
        : i en # i ( vec_at [i32] . w edges p )
        : i fo # i ( vec_at [i32] . w folds p )
        : ~ V3 to at
        ? & > n 0 > en 0 {
            // (Q + 2R + (n - 3) P) / n, R the middle of its edges' middles
            : f nn # f n
            : V3 q ( v3_scale ( vec_at [V3] around p ) / 1.0 nn )
            : V3 r ( v3_scale ( v3_add ( v3_scale ( vec_at [V3] ends p ) / 1.0 # f en ) at ) 0.5 )
            : V3 soft ( v3_scale ( v3_add ( v3_add q ( v3_scale r 2.0 ) ) ( v3_scale at - nn 3.0 ) ) / 1.0 nn )
            : V3 fold ( v3_mad ( v3_scale at 0.75 ) ( vec_at [V3] along p ) 0.125 )
            : b corner | > fo 2 & & ( vec_at [b] . w border p ) == n 1 . w tight
            : f by ? > fo 0 / ( vec_at [f] . w fold_by p ) # f fo 0.0
            = to ? < fo 2 soft ( v3_lerp soft ? corner at fold ( f_clamp by 0.0 1.0 ) )
            = to ( v3_lerp to at ( f_clamp ( vec_at [f] . w told p ) 0.0 1.0 ) )
        } {}
        ( put3 out p to )
        = p + p 1
    }
    ^ out
}

// An attribute by point goes the way the points go, three of its numbers at a
// time.
@ __woven_attr PolyAttr a i width Poly m Weave w → PolyAttr {
    : ( Vec f32 ) v ( poly_by_points a width . w points )
    : i n + . w points + ( vec_len [i32] . w ea ) ( poly_faces m )
    // bounded: the finer mesh, which __refine has found room for
    : ( Vec f32 ) out ( vec_zeroed [f32] * n width )
    : ~ i from 0
    ~ < from width {
        : i some ? < - width from 3 - width from 3
        // bounded: one a point of such a mesh
        : ( Vec f32 ) three ( vec_zeroed [f32] * 3 . w points )
        : ~ i j 0
        ~ < j some {
            : ~ i p 0
            ~ < p . w points { ( vec_put [f32] three + * 3 p j ( vec_at [f32] v + + * width p from j ) ) = p + p 1 }
            = j + j 1
        }
        : ( Vec f32 ) moved ( __woven m w three )
        = j 0
        ~ < j some {
            : ~ i p 0
            ~ < p n { ( vec_put [f32] out + + * width p from j ( vec_at [f32] moved + * 3 p j ) ) = p + p 1 }
            = j + j 1
        }
        = from + from 3
    }
    ^ ( poly_attr . a by out ( vec_new [i32] ) )
}

// One step. `sharp` becomes that of the finer mesh.
@ __step Poly m inout Sharp sharp → Poly {
    : ( Slice i32 ) co ( slice_from_vec [i32] . m corner )
    : ( Slice i32 ) st ( slice_from_vec [i32] . m start )
    : i nf ( poly_faces m )
    : i nc # i ( slice_at [i32] st nf )
    : Sharp next ( sharp_none )
    : Weave w ( __weave m sharp next )
    : i np . w points
    : i ne ( vec_len [i32] . w ea )
    // the finer faces: a corner, the edge after it, the middle, the edge before
    // bounded: the finer mesh, which __refine has found room for
    : ( Vec i32 ) corner ( vec_with_cap [i32] * 4 nc )
    // bounded: the finer mesh, which __refine has found room for
    : ( Vec i32 ) start ( vec_with_cap [i32] + 1 nc )
    // bounded: the finer mesh, which __refine has found room for
    : ( Vec i32 ) parent ( vec_with_cap [i32] nc )
    ( vec_push [i32] start # i32 0 )
    : ~ i fc 0
    ~ < fc nf {
        : i a # i ( slice_at [i32] st fc )
        : i z # i ( slice_at [i32] st + fc 1 )
        : ~ i k a
        ~ < k z {
            ( vec_push [i32] corner ( slice_at [i32] co k ) )
            ( vec_push [i32] corner + # i32 np ( vec_at [i32] . w edge_of k ) )
            ( vec_push [i32] corner # i32 + + np ne fc )
            ( vec_push [i32] corner + # i32 np ( vec_at [i32] . w edge_of ? > k a - k 1 - z 1 ) )
            ( vec_push [i32] start # i32 ( vec_len [i32] corner ) )
            ( vec_push [i32] parent # i32 fc )
            = k + k 1
        }
        = fc + fc 1
    }
    : ~ Poly fine ( poly_new )
    = . fine pos ( __woven m w . m pos )
    = . fine corner corner
    = . fine start start
    = . fine place . m place
    = . fine flip . m flip
    ? > ( vec_len [i32] . m part ) 0 {
        // bounded: the finer mesh, which __refine has found room for
        : ( Vec i32 ) part ( vec_with_cap [i32] ( vec_len [i32] parent ) )
        ~ x parent { ( vec_push [i32] part ( vec_at [i32] . m part # i x ) ) }
        = . fine part part
    } {}
    = . fine uv ( __finer . m uv 2 m w parent )
    = . fine uv1 ( __finer . m uv1 2 m w parent )
    = . fine col ( __finer . m col 4 m w parent )
    = . next tight . sharp tight
    = sharp next
    ^ fine
}

@ __sum_at ( Vec V3 ) sum i p V3 x → v { ( vec_put [V3] sum p ( v3_add ( vec_at [V3] sum p ) x ) ) }

// An attribute on the finer faces: by point as the points go, else straight
// across each old face.
@ __finer PolyAttr a i width Poly m Weave w ( Vec i32 ) parent → PolyAttr {
    ?? . a by {
        ByPoint → { ^ ( __woven_attr a width m w ) }
        ByNone → { ^ ( poly_none ) }
        // bounded: the values and places that were read from the file
        ByAll → { ^ ( poly_attr . a by ( vec_clone [f32] . a val ) ( vec_clone [i32] . a ix ) ) }
        ByFace → {
            // bounded: the finer mesh, which __refine has found room for
            : ( Vec i32 ) ix ( vec_with_cap [i32] ( vec_len [i32] parent ) )
            ~ x parent { ( vec_push [i32] ix ? == 0 ( vec_len [i32] . a ix ) x ?? ( vec_get [i32] . a ix # i x ) { T y → y F → # i32 -1 } ) }
            // bounded: the values that were read from the file
            ^ ( poly_attr . a by ( vec_clone [f32] . a val ) ix )
        }
        _ → {}
    }
    : b points ?? . a by { ByLine → T _ → F }
    : i nf ( poly_faces m )
    : ( Slice i32 ) co ( slice_from_vec [i32] . m corner )
    : ( Slice i32 ) st ( slice_from_vec [i32] . m start )
    // bounded: the finer mesh, which __refine has found room for
    : ( Vec f32 ) out ( vec_with_cap [f32] * * 4 width ( vec_len [i32] parent ) )
    // bounded: four at most
    : ( Vec f ) mid ( vec_zeroed [f] width )
    : ~ i fc 0
    ~ < fc nf {
        : i a0 # i ( slice_at [i32] st fc )
        : i z # i ( slice_at [i32] st + fc 1 )
        : ~ i j 0
        ~ < j width {
            : ~ f sum 0.0
            : ~ i k a0
            ~ < k z { = sum + sum ( __value a width ? points # i ( slice_at [i32] co k ) k j ) = k + k 1 }
            ( vec_put [f] mid j ? > z a0 / sum # f - z a0 0.0 )
            = j + j 1
        }
        : ~ i k a0
        ~ < k z {
            : i kn ? < + k 1 z + k 1 a0
            : i kp ? > k a0 - k 1 - z 1
            : i e ? points # i ( slice_at [i32] co k ) k
            : i en ? points # i ( slice_at [i32] co kn ) kn
            : i ep ? points # i ( slice_at [i32] co kp ) kp
            = j 0
            ~ < j width { ( vec_push [f32] out # f32 ( __value a width e j ) ) = j + j 1 }
            = j 0
            ~ < j width { ( vec_push [f32] out # f32 * 0.5 + ( __value a width e j ) ( __value a width en j ) ) = j + j 1 }
            = j 0
            ~ < j width { ( vec_push [f32] out # f32 ( vec_at [f] mid j ) ) = j + j 1 }
            = j 0
            ~ < j width { ( vec_push [f32] out # f32 * 0.5 + ( __value a width ep j ) ( __value a width e j ) ) = j + j 1 }
            = k + k 1
        }
        = fc + fc 1
    }
    ^ ( poly_attr @ PolyBy { ByCorner } out ( vec_new [i32] ) )
}

@ __value PolyAttr a i width i element i j → f {
    : i e ? == 0 ( vec_len [i32] . a ix ) element ?? ( vec_get [i32] . a ix element ) { T x → # i x F → -1 }
    ? < e 0 { ^ 0.0 } {}
    ^ ?? ( vec_get [f32] . a val + * e width j ) { T x → # f x F → 0.0 }
}

// The faces of m that its surface leaves out where nothing is made of its border:
// those with a point on an open edge that is not told to be sharp for good.
// They still shape the faces beside them.
@ poly_border_faces Poly m Sharp sharp → ( Vec i32 ) {
    : ( Slice i32 ) co ( slice_from_vec [i32] . m corner )
    : ( Slice i32 ) st ( slice_from_vec [i32] . m start )
    : i nf ( poly_faces m )
    : ( HashMap i i ) names ( map_with_cap [i i] ( slice_len [i32] co ) \ i x → i { ^ ( hash_untrusted_int x ) } )
    : ( Vec i ) keys ( vec_new [i] )
    : ( Vec i32 ) faces ( vec_new [i32] )
    : ~ i fc 0
    ~ < fc nf {
        : i a # i ( slice_at [i32] st fc )
        : i z # i ( slice_at [i32] st + fc 1 )
        : ~ i k a
        ~ < k z {
            : i key ( __edge_key # i ( slice_at [i32] co k ) # i ( slice_at [i32] co ? < + k 1 z + k 1 a ) )
            : i e ( __find names key )
            ? < e 0 { ( __keep names key ( vec_len [i] keys ) ) ( vec_push [i] keys key ) ( vec_push [i32] faces # i32 1 ) } { ( __one_more faces e ) }
            = k + k 1
        }
        = fc + fc 1
    }
    // bounded: one a point of the mesh
    : ( Vec b ) open ( vec_zeroed [b] / ( vec_len [f32] . m pos ) 3 )
    : ~ i e 0
    ~ key keys {
        ? & == # i ( vec_at [i32] faces e ) 1 < ( __sharp_at . sharp edge . sharp edge_by key ) 10.0 {
            ( vec_put [b] open >> key 32 T ) ( vec_put [b] open & key 4294967295 T )
        } {}
        = e + e 1
    }
    : ( Vec i32 ) out ( vec_new [i32] )
    = fc 0
    ~ < fc nf {
        : ~ b at F
        : ~ i k # i ( slice_at [i32] st fc )
        ~ < k # i ( slice_at [i32] st + fc 1 ) { ? ( vec_at [b] open # i ( slice_at [i32] co k ) ) { = at T } {} = k + k 1 }
        ? at { ( vec_push [i32] out # i32 fc ) } {}
        = fc + fc 1
    }
    ^ out
}

// The mesh after `steps` steps. It has to be one that poly_problem finds nothing
// wrong with.
@ poly_subdivided Poly m Sharp sharp0 i steps → Poly {
    // bounded: the mesh, while it is made finer
    : ~ Poly x ( mem_dup m )
    // bounded: what the file writes of its edges
    : ~ Sharp sharp ( mem_dup sharp0 )
    : ~ i k 0
    ~ < k steps { = x ( __step x sharp ) = k + k 1 }
    ^ x
}
