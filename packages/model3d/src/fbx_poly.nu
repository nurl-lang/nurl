// model3d/fbx_poly.nu — a mesh of polygons, with numbers at its points, its
// corners, its faces or all over, made into parts of triangles. FBX and USD
// both hold meshes this way.
//
// A vertex of a part is one point with one value of each attribute, so a point
// is cut in two only where the faces around it disagree.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/sort.nu`
$ `deps/vmath/src/vmath.nu`
$ `deps/scene3d/src/scene3d.nu`

// ByLine: by point too, but a subdivision takes it straight across the old face
// where ByPoint goes the way the points go.
: | PolyBy { ByNone ByPoint ByCorner ByFace ByAll ByLine }

// `val` has `width` numbers a value; `ix`, where it is not empty, says which
// value each point, corner or face has. A number that names no value reads 0.
: PolyAttr { PolyBy by ( Vec f32 ) val ( Vec i32 ) ix }

@ poly_none → PolyAttr { ^ @ PolyAttr { @ PolyBy { ByNone } ( vec_new [f32] ) ( vec_new [i32] ) } }

@ poly_attr PolyBy by sink ( Vec f32 ) val sink ( Vec i32 ) ix → PolyAttr { ^ @ PolyAttr { by val ix } }

@ poly_has PolyAttr a → b { ^ ?? . a by { ByNone → F _ → > ( vec_len [f32] . a val ) 0 } }

// Face k has the corners start[k] … start[k + 1] - 1. `part` says which part a
// face goes to, -1 for none; empty: all go to part 0.
: Poly {
    ( Vec f32 ) pos
    ( Vec i32 ) start
    ( Vec i32 ) corner
    ( Vec i32 ) part
    PolyAttr nrm
    PolyAttr tan
    PolyAttr uv
    PolyAttr uv1
    PolyAttr col
    Aff place  // what the points are moved by
    b flip  // the front is where the corners run clockwise
}

@ poly_new → Poly {
    ^ @ Poly {
        ( vec_new [f32] ) ( vec_new [i32] ) ( vec_new [i32] ) ( vec_new [i32] )
        ( poly_none ) ( poly_none ) ( poly_none ) ( poly_none ) ( poly_none ) ( aff_one ) F
    }
}

@ poly_faces Poly m → i { : i n ( vec_len [i32] . m start ) ^ ? > n 0 - n 1 0 }

// What is known of each part that was made: the point every vertex came from,
// and which `part` of the faces it is.
: PolyFrom { ( Vec ( Vec i32 ) ) points ( Vec i ) of }

@ poly_from → PolyFrom { ^ @ PolyFrom { ( vec_new [( Vec i32 )] ) ( vec_new [i] ) } }

// Why the mesh cannot be read, "" when it can.
@ poly_problem Poly m → s {
    : i np / ( vec_len [f32] . m pos ) 3
    : i nc ( vec_len [i32] . m corner )
    : i nf ( poly_faces m )
    ? != 0 % ( vec_len [f32] . m pos ) 3 { ^ `points are three numbers each` } {}
    ? & > ( vec_len [i32] . m part ) 0 != ( vec_len [i32] . m part ) nf { ^ `not a material for every face` } {}
    : ( Slice i32 ) co ( slice_from_vec [i32] . m corner )
    : ( Slice i32 ) st ( slice_from_vec [i32] . m start )
    : ~ i bad 0
    : ~ i k 0
    ~ < k nc { : i x # i ( slice_at [i32] co k ) ? | < x 0 >= x np { = bad 1 } {} = k + k 1 }
    ? != bad 0 { ^ `a face names a point that is not there` } {}
    = k 0
    ~ < k nf { ? > ( slice_at [i32] st k ) ( slice_at [i32] st + k 1 ) { = bad 1 } {} = k + k 1 }
    ? | != bad 0 & > nf 0 | != # i ( slice_at [i32] st 0 ) 0 > # i ( slice_at [i32] st nf ) nc { ^ `faces with more corners than there are` } {}
    ^ ``
}

// ── attributes ──

// An attribute's lists as views, for the loops over corners.
: AttrView { i by i n ( Slice f32 ) val ( Slice i32 ) ix }

@ __view PolyAttr a i width → AttrView {
    : i by ? ( poly_has a ) ?? . a by { ByNone → 0 ByPoint → 1 ByCorner → 2 ByFace → 3 ByAll → 4 ByLine → 1 } 0
    ^ @ AttrView { by / ( vec_len [f32] . a val ) width ( slice_from_vec [f32] . a val ) ( slice_from_vec [i32] . a ix ) }
}

// Which value a corner of a face has; -1 for none.
inline @ __elem AttrView a i point i corner i face → i {
    : i e ? == . a by 1 point ? == . a by 2 corner ? == . a by 3 face 0
    : i nx ( slice_len [i32] . a ix )
    ? == nx 0 { ^ ? < e . a n e -1 } {}
    ? >= e nx { ^ -1 } {}
    : i x # i ( slice_at [i32] . a ix e )
    ^ ? & >= x 0 < x . a n x -1
}

// The value each point has, one after the other, of an attribute by point.
@ poly_by_points PolyAttr a i width i points → ( Vec f32 ) {
    : AttrView v ( __view a width )
    // bounded: one value a point, whose places were asked for: twice as many bytes at most
    : ( Vec f32 ) out ( vec_zeroed [f32] * points width )
    : ~ i p 0
    ~ < p points {
        : i e ( __elem v p 0 0 )
        ? >= e 0 { : ~ i j 0 ~ < j width { ( vec_put [f32] out + * p width j ( slice_at [f32] . v val + * e width j ) ) = j + j 1 } } {}
        = p + p 1
    }
    ^ out
}

// The colours `c`, four numbers each, with `o`, one number each, as the fourth.
@ poly_with_alpha Poly m PolyAttr c PolyAttr o → PolyAttr {
    : AttrView cv ( __view c 4 )
    : AttrView ov ( __view o 1 )
    : i n / ( vec_len [f32] . c val ) 4
    : b all == . ov by 4
    ? | all & & == . cv by . ov by == . ov n n & == 0 ( slice_len [i32] . cv ix ) == 0 ( slice_len [i32] . ov ix ) {
        // bounded: as many as were asked for
        : ( Vec f32 ) val ( vec_clone [f32] . c val )
        : i first ( __elem ov 0 0 0 )
        : ~ i k 0
        ~ < k n {
            : i e ? all first k
            ? >= e 0 { ( vec_put [f32] val + * 4 k 3 ( slice_at [f32] . ov val e ) ) } {}
            = k + k 1
        }
        // bounded: as many as were asked for
        ^ ( poly_attr . c by val ( vec_clone [i32] . c ix ) )
    } {}
    // told by different things: for every corner what it has of each
    : i nf ( poly_faces m )
    // bounded: asked for with the corners
    : ( Vec f32 ) out ( vec_zeroed [f32] * 4 ( vec_len [i32] . m corner ) )
    : ~ i fc 0
    ~ < fc nf {
        : ~ i k # i ( vec_at [i32] . m start fc )
        : i z # i ( vec_at [i32] . m start + fc 1 )
        ~ < k z {
            : i p # i ( vec_at [i32] . m corner k )
            : i ec ( __elem cv p k fc )
            : i eo ( __elem ov p k fc )
            : ~ i j 0
            ~ < j 3 { ? >= ec 0 { ( vec_put [f32] out + * 4 k j ( slice_at [f32] . cv val + * 4 ec j ) ) } {} = j + j 1 }
            ( vec_put [f32] out + * 4 k 3 ? >= eo 0 ( slice_at [f32] . ov val eo ) # f32 1.0 )
            = k + k 1
        }
        = fc + fc 1
    }
    ^ ( poly_attr @ PolyBy { ByCorner } out ( vec_new [i32] ) )
}

@ __same_values ( Slice f32 ) v i a i b i width → b {
    ? | < a 0 < b 0 { ^ F } {}
    : ~ i k 0
    ~ < k width {
        ? != ( slice_at [f32] v + * a width k ) ( slice_at [f32] v + * b width k ) { ^ F } {}
        = k + k 1
    }
    ^ T
}

inline @ __same AttrView a i width i p i c0 i f0 i c1 i f1 → b {
    ? | == . a by 0 == . a by 4 { ^ T } {}
    : i x ( __elem a p c0 f0 )
    : i y ( __elem a p c1 f1 )
    ? == x y { ^ T } {}
    ^ ( __same_values . a val x y width )
}

// The attribute's values for the vertices whose first corners are listed.
@ __gather AttrView a i width ( Slice i32 ) corner ( Slice i32 ) vc ( Slice i32 ) vf → ( Vec f32 ) {
    : i n ( slice_len [i32] vc )
    ? == . a by 0 { ^ ( vec_new [f32] ) } {}
    // bounded: asked for with the corners: no more vertices than those
    : ( Vec f32 ) out ( vec_zeroed [f32] * n width )
    : ( Slice f32 ) o ( slice_from_vec [f32] out )
    : ( Slice f32 ) v . a val
    : ~ i k 0
    ~ < k n {
        : i c # i ( slice_at [i32] vc k )
        : i e ( __elem a # i ( slice_at [i32] corner c ) c # i ( slice_at [i32] vf k ) )
        ? >= e 0 {
            : ~ i j 0
            ~ < j width { ( slice_put [f32] o + * k width j ( slice_at [f32] v + * e width j ) ) = j + j 1 }
        } {}
        = k + k 1
    }
    ^ out
}

// ── polygons into triangles ──

@ __corner_at ( Slice f32 ) pos ( Slice i32 ) corner i c → V3 {
    : i p * 3 # i ( slice_at [i32] corner c )
    ^ @ V3 { # f ( slice_at [f32] pos p ) # f ( slice_at [f32] pos + p 1 ) # f ( slice_at [f32] pos + p 2 ) }
}

// The normal of the face with the corners from … to - 1, as long as twice its
// area (Newell).
@ __face_normal ( Slice f32 ) pos ( Slice i32 ) corner i from i to → V3 {
    : V3 o ( __corner_at pos corner from )
    : ~ V3 n ( v3_zero )
    : ~ V3 a ( v3_zero )
    : ~ i c + from 1
    ~ < c to {
        : V3 b ( v3_sub ( __corner_at pos corner c ) o )
        = n ( v3_add n ( v3_cross a b ) )
        = a b
        = c + c 1
    }
    ^ n
}

// A normal for every face, for a mesh that is to look faceted.
@ poly_flat_normals Poly m → PolyAttr {
    : i nf ( poly_faces m )
    : ( Slice f32 ) pos ( slice_from_vec [f32] . m pos )
    : ( Slice i32 ) co ( slice_from_vec [i32] . m corner )
    : ( Slice i32 ) st ( slice_from_vec [i32] . m start )
    // bounded: asked for with the corners: no more faces than those
    : ( Vec f32 ) out ( vec_with_cap [f32] * 3 nf )
    : ~ i k 0
    ~ < k nf {
        : i a # i ( slice_at [i32] st k )
        : i b # i ( slice_at [i32] st + k 1 )
        ( push3 out ? > b a ( v3_unit ( __face_normal pos co a b ) ) ( v3 0.0 1.0 0.0 ) )
        = k + k 1
    }
    ^ ( poly_attr @ PolyBy { ByFace } out ( vec_new [i32] ) )
}

// ── the parts ──

// How many vertices of one point are looked through for one that is the same.
: i SAME_POINT_MOST 128

// The faces' slots by numbers of their own, `slot` for each number what it was,
// where the slots go further than there are faces; else nothing.
@ __few_parts ( Vec i32 ) part i nf ( Vec i ) slot → ( Vec i32 ) {
    : ( Vec i32 ) out ( vec_new [i32] )
    : ~ b far F
    ~ x part { ? > # i x nf { = far T } {} }
    ? far {} { ^ out }
    // bounded: one a face
    : ( Vec i ) all ( vec_with_cap [i] ( vec_len [i32] part ) )
    ~ x part { ? >= # i x 0 { ( vec_push [i] all # i x ) } {} }
    ( sort_by [i] all \ i a i b0 → i { ^ - a b0 } )
    ~ x all { ? & > ( vec_len [i] slot ) 0 == x ( vec_at [i] slot - ( vec_len [i] slot ) 1 ) {} { ( vec_push [i] slot x ) } }
    ~ x part {
        : ~ i lo 0
        : ~ i hi ( vec_len [i] slot )
        ~ < + lo 1 hi {
            : i mid / + lo hi 2
            ? <= ( vec_at [i] slot mid ) # i x { = lo mid } { = hi mid }
        }
        ( vec_push [i32] out ? < # i x 0 # i32 -1 # i32 lo )
    }
    ^ out
}

// The mesh's parts, added to `into`.
@ poly_parts Poly m ( Vec Part ) into PolyFrom out → v {
    : i nf ( poly_faces m )
    : i np / ( vec_len [f32] . m pos ) 3
    : ( Slice f32 ) pos ( slice_from_vec [f32] . m pos )
    : ( Slice i32 ) corner ( slice_from_vec [i32] . m corner )
    : ( Slice i32 ) start ( slice_from_vec [i32] . m start )
    : ( Vec i ) slot ( vec_new [i] )
    : ( Vec i32 ) told ( __few_parts . m part nf slot )
    : ( Slice i32 ) of ( slice_from_vec [i32] ? > ( vec_len [i] slot ) 0 told . m part )
    : i no ( slice_len [i32] of )
    // the faces of each part, one part after the other
    : ~ i parts 1
    : ~ i k 0
    ~ < k no { : i x # i ( slice_at [i32] of k ) ? >= x parts { = parts + x 1 } {} = k + k 1 }
    // bounded: no more parts than faces, or than the slots of the model
    : ( Vec i ) upto ( vec_zeroed [i] + parts 1 )
    = k 0
    ~ < k nf {
        : i x ? > no 0 # i ( slice_at [i32] of k ) 0
        ? & >= x 0 < x parts { ( vec_put [i] upto + x 1 + 1 ( vec_at [i] upto + x 1 ) ) } {}
        = k + k 1
    }
    = k 0
    ~ < k parts { ( vec_put [i] upto + k 1 + ( vec_at [i] upto k ) ( vec_at [i] upto + k 1 ) ) = k + k 1 }
    // bounded: as many again
    : ( Vec i ) fill ( vec_clone [i] upto )
    // bounded: one a face
    : ( Vec i32 ) order ( vec_zeroed [i32] ( vec_at [i] upto parts ) )
    = k 0
    ~ < k nf {
        : i x ? > no 0 # i ( slice_at [i32] of k ) 0
        ? & >= x 0 < x parts {
            : i at ( vec_at [i] fill x )
            ( vec_put [i32] order at # i32 k )
            ( vec_put [i] fill x + at 1 )
        } {}
        = k + k 1
    }
    : AttrView nrm ( __view . m nrm 3 )
    : AttrView tan ( __view . m tan 4 )
    : AttrView uv ( __view . m uv 2 )
    : AttrView uv1 ( __view . m uv1 2 )
    : AttrView col ( __view . m col 4 )
    : b flip != . m flip < ( aff_det . m place ) 0.0
    // the vertices of each point, a chain from the last one made
    // bounded: one a point, whose places were asked for
    : ( Vec i32 ) head ( vec_zeroed [i32] np )
    : ( Slice i32 ) hd ( slice_from_vec [i32] head )
    : ( Vec i ) names ( vec_new [i] )
    : ( Vec V3 ) line ( vec_new [V3] )
    : ~ i work + 100000000 * 64 ( slice_len [i32] corner )
    : ~ i x 0
    ~ < x parts {
        : i from ( vec_at [i] upto x )
        : i to ( vec_at [i] upto + x 1 )
        ? > to from {
            : ( Vec i32 ) vc ( vec_new [i32] )
            : ( Vec i32 ) vf ( vec_new [i32] )
            : ( Vec i32 ) link ( vec_new [i32] )
            // bounded: asked for with the corners
            : ( Vec u32 ) idx ( vec_with_cap [u32] * 3 - to from )
            : ~ i o from
            ~ < o to {
                : i face # i ( vec_at [i32] order o )
                : i c0 # i ( slice_at [i32] start face )
                : i c1 # i ( slice_at [i32] start + face 1 )
                : i n - c1 c0
                ? >= n 3 {
                    ( vec_clear [i] names )
                    : ~ i c c0
                    ~ < c c1 {
                        : i p # i ( slice_at [i32] corner c )
                        : ~ i v - # i ( slice_at [i32] hd p ) 1
                        : ~ i steps 0
                        : ~ i found -1
                        ~ & >= v 0 < found 0 {
                            : i rc # i ( vec_at [i32] vc v )
                            : i rf # i ( vec_at [i32] vf v )
                            ? & & & & ( __same nrm 3 p rc rf c face ) ( __same uv 2 p rc rf c face )
                            ( __same uv1 2 p rc rf c face ) ( __same col 4 p rc rf c face ) ( __same tan 4 p rc rf c face ) { = found v } {
                                = v # i ( vec_at [i32] link v )
                                = steps + steps 1
                                ? > steps SAME_POINT_MOST { = v -1 } {}
                            }
                        }
                        ? < found 0 {
                            = found ( vec_len [i32] vc )
                            ( vec_push [i32] vc # i32 c )
                            ( vec_push [i32] vf # i32 face )
                            ( vec_push [i32] link - ( slice_at [i32] hd p ) # i32 1 )
                            ( slice_put [i32] hd p # i32 + found 1 )
                        } {}
                        ( vec_push [i] names found )
                        = c + c 1
                    }
                    ? == n 3 { ( __tri idx names 0 1 2 flip ) } {
                        ? == n 4 {
                            : V3 a ( __corner_at pos corner c0 )
                            : V3 b ( __corner_at pos corner + c0 1 )
                            : V3 c ( __corner_at pos corner + c0 2 )
                            : V3 d ( __corner_at pos corner + c0 3 )
                            : V3 ac ( v3_sub c a )
                            // (both halves on one side: else the corner b or d turns inwards)
                            ? >= ( v3_dot ( v3_cross ( v3_sub b a ) ac ) ( v3_cross ac ( v3_sub d a ) ) ) 0.0 {
                                ( __tri idx names 0 1 2 flip ) ( __tri idx names 0 2 3 flip )
                            } { ( __tri idx names 0 1 3 flip ) ( __tri idx names 1 2 3 flip ) }
                        } {
                            ( vec_clear [V3] line )
                            = c c0
                            ~ < c c1 { ( vec_push [V3] line ( __corner_at pos corner c ) ) = c + c 1 }
                            : ( Vec i ) t ( polygon_cut line ( v3_unit_or ( __face_normal pos corner c0 c1 ) ( v3_zero ) ) work )
                            : ~ i j 0
                            ~ < + j 2 ( vec_len [i] t ) {
                                ( __tri idx names ( vec_at [i] t j ) ( vec_at [i] t + j 1 ) ( vec_at [i] t + j 2 ) flip )
                                = j + j 3
                            }
                        }
                    }
                } {}
                = o + o 1
            }
            ? > ( vec_len [u32] idx ) 0 {
                : ( Slice i32 ) svc ( slice_from_vec [i32] vc )
                : ( Slice i32 ) svf ( slice_from_vec [i32] vf )
                : i own ? > ( vec_len [i] slot ) 0 ( vec_at [i] slot x ) x
                : ~ Part p ( part_new own )
                = . p idx idx
                = . p nrm ( __gather nrm 3 corner svc svf )
                = . p tan ( __gather tan 4 corner svc svf )
                = . p uv ( __gather uv 2 corner svc svf )
                = . p uv1 ( __gather uv1 2 corner svc svf )
                = . p col ( __gather col 4 corner svc svf )
                : i nv ( slice_len [i32] svc )
                // bounded: asked for with the corners
                : ( Vec i32 ) point ( vec_with_cap [i32] nv )
                : ~ i j 0
                ~ < j nv {
                    : i pt # i ( slice_at [i32] corner # i ( slice_at [i32] svc j ) )
                    ( vec_push [i32] point # i32 pt )
                    // (the next part starts with no vertices at any point)
                    ( slice_put [i32] hd pt # i32 0 )
                    = j + j 1
                }
                = . p pos ( __placed pos ( slice_from_vec [i32] point ) . m place )
                ( __turn_normals . p nrm 3 . m place )
                ( __turn_tangents . p tan . m place )
                ( vec_push [Part] into p )
                ( vec_push [( Vec i32 )] . out points point )
                ( vec_push [i] . out of own )
            } {
                : ~ i j 0
                ~ < j ( vec_len [i32] vc ) { ( slice_put [i32] hd # i ( slice_at [i32] corner # i ( vec_at [i32] vc j ) ) # i32 0 ) = j + j 1 }
            }
        } {}
        = x + x 1
    }
}

@ __tri ( Vec u32 ) idx ( Vec i ) names i a i b i c b flip → v {
    ( vec_push [u32] idx # u32 ( vec_at [i] names a ) )
    ( vec_push [u32] idx # u32 ( vec_at [i] names ? flip c b ) )
    ( vec_push [u32] idx # u32 ( vec_at [i] names ? flip b c ) )
}

@ _aff_is_one Aff m → b {
    : Aff o ( aff_one )
    ^ & & & == 0.0 ( v3_dist . m x . o x ) == 0.0 ( v3_dist . m y . o y ) == 0.0 ( v3_dist . m z . o z ) == 0.0 ( v3_dist . m t . o t )
}

@ __placed ( Slice f32 ) pos ( Slice i32 ) point Aff m → ( Vec f32 ) {
    : i n ( slice_len [i32] point )
    // bounded: asked for with the corners
    : ( Vec f32 ) out ( vec_zeroed [f32] * 3 n )
    : ( Slice f32 ) o ( slice_from_vec [f32] out )
    : b same ( _aff_is_one m )
    : ~ i k 0
    ~ < k n {
        : i p * 3 # i ( slice_at [i32] point k )
        ? same {
            ( slice_put [f32] o * 3 k ( slice_at [f32] pos p ) )
            ( slice_put [f32] o + * 3 k 1 ( slice_at [f32] pos + p 1 ) )
            ( slice_put [f32] o + * 3 k 2 ( slice_at [f32] pos + p 2 ) )
        } {
            : V3 q ( aff_point m @ V3 { # f ( slice_at [f32] pos p ) # f ( slice_at [f32] pos + p 1 ) # f ( slice_at [f32] pos + p 2 ) } )
            ( slice_put [f32] o * 3 k # f32 . q x )
            ( slice_put [f32] o + * 3 k 1 # f32 . q y )
            ( slice_put [f32] o + * 3 k 2 # f32 . q z )
        }
        = k + k 1
    }
    ^ out
}

// Normals across the surface moved by m, unit length.
@ __turn_normals ( Vec f32 ) nrm i width Aff m → v {
    : i n / ( vec_len [f32] nrm ) width
    : b same ( _aff_is_one m )
    : ( Slice f32 ) v ( slice_from_vec [f32] nrm )
    : ~ i k 0
    ~ < k n {
        : i at * k width
        : V3 a @ V3 { # f ( slice_at [f32] v at ) # f ( slice_at [f32] v + at 1 ) # f ( slice_at [f32] v + at 2 ) }
        : V3 r ( v3_unit ? same a ( aff_normal m a ) )
        ( slice_put [f32] v at # f32 . r x ) ( slice_put [f32] v + at 1 # f32 . r y ) ( slice_put [f32] v + at 2 # f32 . r z )
        = k + k 1
    }
}

@ __turn_tangents ( Vec f32 ) tan Aff m → v {
    : i n / ( vec_len [f32] tan ) 4
    : f side ? < ( aff_det m ) 0.0 -1.0 1.0
    : ( Slice f32 ) v ( slice_from_vec [f32] tan )
    : ~ i k 0
    ~ < k n {
        : i at * k 4
        : V3 a @ V3 { # f ( slice_at [f32] v at ) # f ( slice_at [f32] v + at 1 ) # f ( slice_at [f32] v + at 2 ) }
        : V3 r ( v3_unit_or ( aff_dir m a ) ( v3 1.0 0.0 0.0 ) )
        ( slice_put [f32] v at # f32 . r x ) ( slice_put [f32] v + at 1 # f32 . r y ) ( slice_put [f32] v + at 2 # f32 . r z )
        ( slice_put [f32] v + at 3 # f32 * side # f ( slice_at [f32] v + at 3 ) )
        = k + k 1
    }
}

// ── what hangs on points ──

// The four strongest joints of each point, their weights adding up to 1. Give
// it every (point, joint, weight) there is, then ask for a part's lists.
: Bonds { ( Vec i32 ) joint ( Vec f32 ) weight }

// bounded: 32 bytes a point, whose places were asked for as three numbers of eight
@ bonds_new i points → Bonds { ^ @ Bonds { ( vec_zeroed [i32] * 4 points ) ( vec_zeroed [f32] * 4 points ) } }

@ bonds_add Bonds o i point i joint f weight → v {
    : i at * 4 point
    ? & & >= point 0 <= + at 4 ( vec_len [f32] . o weight ) > weight 0.0 {} { ^ }
    // the four are kept strongest first
    : ~ i k + at 3
    ? > weight # f ( vec_at [f32] . o weight k ) {} { ^ }
    ~ & > k at > weight # f ( vec_at [f32] . o weight - k 1 ) {
        ( vec_put [f32] . o weight k ( vec_at [f32] . o weight - k 1 ) )
        ( vec_put [i32] . o joint k ( vec_at [i32] . o joint - k 1 ) )
        = k - k 1
    }
    ( vec_put [f32] . o weight k # f32 weight )
    ( vec_put [i32] . o joint k # i32 joint )
}

// A point no joint holds goes with the joint `free`.
@ bonds_into Bonds o inout Part p ( Vec i32 ) point i free → v {
    : i n ( vec_len [i32] point )
    // bounded: asked for with the corners
    : ( Vec i32 ) j ( vec_with_cap [i32] * 4 n )
    // bounded: asked for with the corners
    : ( Vec f32 ) w ( vec_with_cap [f32] * 4 n )
    : ~ i k 0
    ~ < k n {
        : i at * 4 # i ( vec_at [i32] point k )
        : ~ f sum 0.0
        : ~ i c 0
        ~ < c 4 { = sum + sum # f ( vec_at [f32] . o weight + at c ) = c + c 1 }
        = c 0
        ~ < c 4 {
            ( vec_push [i32] j ? > sum 0.0 ( vec_at [i32] . o joint + at c ) # i32 free )
            ( vec_push [f32] w ? > sum 0.0 # f32 / # f ( vec_at [f32] . o weight + at c ) sum ? == c 0 # f32 1.0 # f32 0.0 )
            = c + c 1
        }
        = k + k 1
    }
    = . p joints j
    = . p weights w
}

// A list of three numbers a point as one of three numbers a vertex, turned by m
// (without its move).
@ poly_deltas ( Vec f32 ) d ( Vec i32 ) point Aff m → ( Vec f32 ) {
    : i n ( vec_len [i32] point )
    : i have / ( vec_len [f32] d ) 3
    // bounded: asked for by the caller, for each shape
    : ( Vec f32 ) out ( vec_with_cap [f32] * 3 n )
    : ~ i k 0
    ~ < k n {
        : i p # i ( vec_at [i32] point k )
        ( push3 out ? < p have ( aff_dir m ( at3 d p ) ) ( v3_zero ) )
        = k + k 1
    }
    ^ out
}

// …and for changes of normals: `nrm` has the vertices' normals, moved by m
// already. What comes out turns those as `d` turns the ones before the move,
// at any strength.
@ poly_normal_deltas ( Vec f32 ) d ( Vec i32 ) point ( Vec f32 ) nrm Aff m → ( Vec f32 ) {
    : i n ( vec_len [i32] point )
    ? | ( _aff_is_one m ) < ( vec_len [f32] nrm ) * 3 n { ^ ( poly_deltas d point ( aff_one ) ) } {}
    : f det ( aff_det m )
    // bounded: asked for by the caller, for each shape
    ? == det 0.0 { ^ ( vec_zeroed [f32] * 3 n ) } {}
    : i have / ( vec_len [f32] d ) 3
    // (what takes normals along, before they are made one long again)
    : V3 cx ( v3_scale ( v3_cross . m y . m z ) / 1.0 det )
    : V3 cy ( v3_scale ( v3_cross . m z . m x ) / 1.0 det )
    : V3 cz ( v3_scale ( v3_cross . m x . m y ) / 1.0 det )
    // bounded: asked for by the caller, for each shape
    : ( Vec f32 ) out ( vec_with_cap [f32] * 3 n )
    : ~ i k 0
    ~ < k n {
        : i p # i ( vec_at [i32] point k )
        ? < p have {
            : V3 x ( at3 d p )
            : V3 now ( at3 nrm k )
            : f long ( v3_len @ V3 { ( v3_dot . m x now ) ( v3_dot . m y now ) ( v3_dot . m z now ) } )
            ( push3 out ( v3_scale ( v3_mad ( v3_mad ( v3_scale cx . x x ) cy . x y ) cz . x z ) long ) )
        } { ( push3 out ( v3_zero ) ) }
        = k + k 1
    }
    ^ out
}

// Shapes that are steps of one: `full` says, growing, at which number each is
// there in full. How much of each there is at `at`, added to `out`.
@ shape_weights ( Vec f ) full f at ( Vec f ) out → v {
    : i n ( vec_len [f] full )
    // the two weights that `at` lies between, 0 being the mesh itself
    : ~ i lo -1
    : ~ i hi -1
    : ~ i k 0
    ? > at 0.0 {
        ~ < k n {
            : f x ( vec_at [f] full k )
            ? & > x 0.0 | < hi 0 <= ( vec_at [f] full hi ) at { = lo hi = hi k } {}
            = k + k 1
        }
    } {
        = k - n 1
        ~ >= k 0 {
            : f x ( vec_at [f] full k )
            ? & < x 0.0 | < hi 0 >= ( vec_at [f] full hi ) at { = lo hi = hi k } {}
            = k - k 1
        }
        // (no shape on that side: the first one, the other way)
        ? & < hi 0 > n 0 { = hi 0 } {}
    }
    : f a ? >= lo 0 ( vec_at [f] full lo ) 0.0
    : f d ? >= hi 0 - ( vec_at [f] full hi ) a 0.0
    : f t ? != d 0.0 / - at a d 0.0
    = k 0
    ~ < k n {
        ( vec_push [f] out ? == k hi t ? == k lo - 1.0 t 0.0 )
        = k + k 1
    }
}
