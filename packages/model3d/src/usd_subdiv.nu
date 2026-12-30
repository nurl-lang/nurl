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

// One step. `sharp` becomes that of the finer mesh. New points stand in this
// order: the old ones, one for each edge, one for each face.
@ __step Poly m inout Sharp sharp → Poly {
    : ( Slice f32 ) pos ( slice_from_vec [f32] . m pos )
    : ( Slice i32 ) co ( slice_from_vec [i32] . m corner )
    : ( Slice i32 ) st ( slice_from_vec [i32] . m start )
    : i np / ( slice_len [f32] pos ) 3
    : i nf ( poly_faces m )
    : i nc # i ( slice_at [i32] st nf )
    // edges: the one from each corner to the next, its points and its faces
    : ( HashMap i i ) names ( map_with_cap [i i] nc \ i x → i { ^ ( hash_untrusted_int x ) } )
    : ( Vec i32 ) edge_of ( vec_zeroed [i32] nc )
    : ( Vec i32 ) ea ( vec_new [i32] )
    : ( Vec i32 ) eb ( vec_new [i32] )
    : ( Vec i32 ) faces ( vec_new [i32] )
    : ( Vec V3 ) mids ( vec_new [V3] )  // the sum of its faces' middles
    : ( Vec V3 ) middle ( vec_with_cap [V3] nf )
    : ~ i fc 0
    ~ < fc nf {
        : i a # i ( slice_at [i32] st fc )
        : i z # i ( slice_at [i32] st + fc 1 )
        : ~ V3 c ( v3_zero )
        : ~ i k a
        ~ < k z { = c ( v3_add c ( __p3 pos # i ( slice_at [i32] co k ) ) ) = k + k 1 }
        = c ? > z a ( v3_scale c / 1.0 # f - z a ) c
        ( vec_push [V3] middle c )
        = k a
        ~ < k z {
            : i p # i ( slice_at [i32] co k )
            : i q # i ( slice_at [i32] co ? < + k 1 z + k 1 a )
            : i key ( __edge_key p q )
            : ~ i e ( __find names key )
            ? < e 0 {
                = e ( vec_len [i32] ea )
                ( __keep names key e )
                ( vec_push [i32] ea # i32 p )
                ( vec_push [i32] eb # i32 q )
                ( vec_push [i32] faces # i32 0 )
                ( vec_push [V3] mids ( v3_zero ) )
            } {}
            ( vec_put [i32] edge_of k # i32 e )
            ( vec_put [i32] faces e + ( vec_at [i32] faces e ) # i32 1 )
            ( vec_put [V3] mids e ( v3_add ( vec_at [V3] mids e ) c ) )
            = k + k 1
        }
        = fc + fc 1
    }
    : i ne ( vec_len [i32] ea )
    // what each point needs: its edges and faces, and its sharp edges
    : ( Vec V3 ) around ( vec_zeroed [V3] np )  // the middles of its faces
    : ( Vec i32 ) many ( vec_zeroed [i32] np )
    : ( Vec V3 ) ends ( vec_zeroed [V3] np )  // the other ends of its edges
    : ( Vec i32 ) edges ( vec_zeroed [i32] np )
    : ( Vec V3 ) along ( vec_zeroed [V3] np )  // …of its sharp ones
    : ( Vec i32 ) folds ( vec_zeroed [i32] np )
    : ( Vec f ) fold_by ( vec_zeroed [f] np )
    : ( Vec b ) border ( vec_zeroed [b] np )
    = fc 0
    ~ < fc nf {
        : ~ i k # i ( slice_at [i32] st fc )
        : i z # i ( slice_at [i32] st + fc 1 )
        ~ < k z {
            : i p # i ( slice_at [i32] co k )
            ( vec_put [V3] around p ( v3_add ( vec_at [V3] around p ) ( vec_at [V3] middle fc ) ) )
            ( vec_put [i32] many p + ( vec_at [i32] many p ) # i32 1 )
            = k + k 1
        }
        = fc + fc 1
    }
    : ( Vec f32 ) out ( vec_zeroed [f32] * 3 + + np ne nf )
    : Sharp next ( sharp_none )
    : ~ i e 0
    ~ < e ne {
        : i a # i ( vec_at [i32] ea e )
        : i b0 # i ( vec_at [i32] eb e )
        : V3 pa ( __p3 pos a )
        : V3 pb ( __p3 pos b0 )
        : b rim != # i ( vec_at [i32] faces e ) 2
        : f told ( __sharp_at . sharp edge . sharp edge_by ( __edge_key a b0 ) )
        : f by ? rim 10.0 told
        : V3 half ( v3_scale ( v3_add pa pb ) 0.5 )
        : V3 soft ? rim half ( v3_scale ( v3_add ( v3_add pa pb ) ( vec_at [V3] mids e ) ) 0.25 )
        ( put3 out + np e ( v3_lerp soft half ( f_clamp by 0.0 1.0 ) ) )
        ( __end_at ends edges a pb ) ( __end_at ends edges b0 pa )
        ? > by 0.0 {
            ( __end_at along folds a pb ) ( __end_at along folds b0 pa )
            ( vec_put [f] fold_by a + by ( vec_at [f] fold_by a ) )
            ( vec_put [f] fold_by b0 + by ( vec_at [f] fold_by b0 ) )
        } {}
        ? rim { ( vec_put [b] border a T ) ( vec_put [b] border b0 T ) } {}
        // what is left of its sharpness goes to both halves
        ? > told 0.0 {
            : f left ? >= told 10.0 10.0 - told 1.0
            ? > left 0.0 { ( sharp_edge next a + np e left ) ( sharp_edge next + np e b0 left ) } {}
        } {}
        = e + e 1
    }
    : ~ i p 0
    ~ < p np {
        : V3 at ( __p3 pos p )
        : i n # i ( vec_at [i32] many p )
        : i en # i ( vec_at [i32] edges p )
        : i fo # i ( vec_at [i32] folds p )
        : f told ( __sharp_at . sharp point . sharp point_by p )
        : ~ V3 to at
        ? & > n 0 > en 0 {
            // (Q + 2R + (n - 3) P) / n, R the middle of its edges' middles
            : f nn # f n
            : V3 q ( v3_scale ( vec_at [V3] around p ) / 1.0 nn )
            : V3 r ( v3_scale ( v3_add ( v3_scale ( vec_at [V3] ends p ) / 1.0 # f en ) at ) 0.5 )
            : V3 soft ( v3_scale ( v3_add ( v3_add q ( v3_scale r 2.0 ) ) ( v3_scale at - nn 3.0 ) ) / 1.0 nn )
            : V3 fold ( v3_mad ( v3_scale at 0.75 ) ( vec_at [V3] along p ) 0.125 )
            : b corner | > fo 2 & & ( vec_at [b] border p ) == n 1 . sharp tight
            : f by ? > fo 0 / ( vec_at [f] fold_by p ) # f fo 0.0
            = to ? < fo 2 soft ( v3_lerp soft ? corner at fold ( f_clamp by 0.0 1.0 ) )
            = to ( v3_lerp to at ( f_clamp told 0.0 1.0 ) )
        } {}
        ( put3 out p to )
        ? > told 0.0 { : f left ? >= told 10.0 10.0 - told 1.0 ? > left 0.0 { ( sharp_point next p left ) } {} } {}
        = p + p 1
    }
    = fc 0
    ~ < fc nf { ( put3 out + + np ne fc ( vec_at [V3] middle fc ) ) = fc + fc 1 }
    // the finer faces: a corner, the edge after it, the middle, the edge before
    : ( Vec i32 ) corner ( vec_with_cap [i32] * 4 nc )
    : ( Vec i32 ) start ( vec_with_cap [i32] + 1 nc )
    : ( Vec i32 ) parent ( vec_with_cap [i32] nc )
    ( vec_push [i32] start # i32 0 )
    = fc 0
    ~ < fc nf {
        : i a # i ( slice_at [i32] st fc )
        : i z # i ( slice_at [i32] st + fc 1 )
        : ~ i k a
        ~ < k z {
            ( vec_push [i32] corner ( slice_at [i32] co k ) )
            ( vec_push [i32] corner + # i32 np ( vec_at [i32] edge_of k ) )
            ( vec_push [i32] corner # i32 + + np ne fc )
            ( vec_push [i32] corner + # i32 np ( vec_at [i32] edge_of ? > k a - k 1 - z 1 ) )
            ( vec_push [i32] start # i32 ( vec_len [i32] corner ) )
            ( vec_push [i32] parent # i32 fc )
            = k + k 1
        }
        = fc + fc 1
    }
    : ~ Poly fine ( poly_new )
    = . fine pos out
    = . fine corner corner
    = . fine start start
    = . fine place . m place
    = . fine flip . m flip
    ? > ( vec_len [i32] . m part ) 0 {
        : ( Vec i32 ) part ( vec_with_cap [i32] ( vec_len [i32] parent ) )
        ~ x parent { ( vec_push [i32] part ( vec_at [i32] . m part # i x ) ) }
        = . fine part part
    } {}
    = . fine uv ( __finer . m uv 2 m parent )
    = . fine uv1 ( __finer . m uv1 2 m parent )
    = . fine col ( __finer . m col 4 m parent )
    = . next tight . sharp tight
    = sharp next
    ^ fine
}

@ __end_at ( Vec V3 ) sum ( Vec i32 ) count i p V3 x → v {
    ( vec_put [V3] sum p ( v3_add ( vec_at [V3] sum p ) x ) )
    ( vec_put [i32] count p + ( vec_at [i32] count p ) # i32 1 )
}

// An attribute on the finer faces, straight across each old one.
@ __finer PolyAttr a i width Poly m ( Vec i32 ) parent → PolyAttr {
    ?? . a by {
        ByNone → { ^ ( poly_none ) }
        ByAll → { ^ ( poly_attr . a by ( vec_clone [f32] . a val ) ( vec_clone [i32] . a ix ) ) }
        ByFace → {
            : ( Vec i32 ) ix ( vec_with_cap [i32] ( vec_len [i32] parent ) )
            ~ x parent { ( vec_push [i32] ix ? == 0 ( vec_len [i32] . a ix ) x ?? ( vec_get [i32] . a ix # i x ) { T y → y F → # i32 -1 } ) }
            ^ ( poly_attr . a by ( vec_clone [f32] . a val ) ix )
        }
        _ → {}
    }
    : b points == # i . a by 1
    : i nf ( poly_faces m )
    : ( Slice i32 ) co ( slice_from_vec [i32] . m corner )
    : ( Slice i32 ) st ( slice_from_vec [i32] . m start )
    : ( Vec f32 ) out ( vec_with_cap [f32] * * 4 width ( vec_len [i32] parent ) )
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

// The mesh after `steps` steps. It has to be one that poly_problem finds nothing
// wrong with.
@ poly_subdivided Poly m Sharp sharp0 i steps → Poly {
    : ~ Poly x ( mem_dup m )
    : ~ Sharp sharp ( mem_dup sharp0 )
    : ~ i k 0
    ~ < k steps { = x ( __step x sharp ) = k + k 1 }
    ^ x
}
