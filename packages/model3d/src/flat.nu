// model3d/flat.nu — what the formats without a tree share: a scene as parts in
// the world, polygons cut into triangles, files beside a file.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/float.nu`
$ `stdlib/std/sort.nu`
$ `deps/vmath/src/vmath.nu`
$ `deps/scene3d/src/scene3d.nu`

// A file that goes beside the model's own.
: SideFile { String name ( Vec u ) bytes }

// A model as files: its own bytes, and what they name.
: ModelFiles { ( Vec u ) own ( Vec SideFile ) beside }

// Part `part` of mesh `mesh` as node `node` shows it (-1: one of a crowd),
// placed by `at`.
: FlatPart { i node i mesh i part Aff at }

// What it is called: as its node is, else as its mesh.
@ _flat_name Scene sc FlatPart f → String {
    ? >= . f node 0 {
        : SceneNode n ( vec_at [SceneNode] . sc nodes . f node )
        // bounded: one name, of a scene
        ? > ( string_len . n name ) 0 { ^ ( string_clone . n name ) } {}
    } {}
    // bounded: one name, of a scene
    ^ ( string_clone . ( vec_at [Mesh] . sc meshes . f mesh ) name )
}

@ __is_one Aff a → b {
    : Aff o ( aff_one )
    ^ == 0.0 + + + ( v3_dist . a x . o x ) ( v3_dist . a y . o y ) ( v3_dist . a z . o z ) ( v3_len . a t )
}

// Every part that is to be seen, in the order of the nodes; the pose is the
// scene's as it stands.
@ _flat_parts Scene sc Pose pose → ( Vec FlatPart ) { ^ ( __flat sc pose F ) }

// …the first part of each mesh alone.
@ _flat_meshes Scene sc Pose pose → ( Vec FlatPart ) { ^ ( __flat sc pose T ) }

@ __flat Scene sc Pose pose b firsts → ( Vec FlatPart ) {
    : ~ ( Vec FlatPart ) out ( vec_new [FlatPart] )
    : ~ i k 0
    ~ n . sc nodes {
        ? & >= . n mesh 0 ! ( vec_at [b] . pose hidden k ) {
            : Mesh m ( vec_at [Mesh] . sc meshes . n mesh )
            // (a skin places its vertices in the world by itself)
            : Aff at ? >= . n skin 0 ( aff_one ) ( vec_at [Aff] . pose world k )
            : i have ( vec_len [Part] . m parts )
            : i many ? & firsts > have 1 1 have
            : ~ i j 0
            ~ < j many {
                ( vec_push [FlatPart] out @ FlatPart { k . n mesh j at } )
                = j + j 1
            }
        } {}
        = k + k 1
    }
    ~ s . sc scatters {
        : Mesh m ( vec_at [Mesh] . sc meshes . s mesh )
        : b seen ? < . s parent 0 T ! ( vec_at [b] . pose hidden . s parent )
        ? seen {
            : i have ( vec_len [Part] . m parts )
            : i many ? & firsts > have 1 1 have
            : Aff up ? < . s parent 0 ( aff_one ) ( vec_at [Aff] . pose world . s parent )
            : ~ i c 0
            ~ < c ( scatter_len s ) {
                : Aff at ( aff_mul up ( scatter_at s c ) )
                : ~ i j 0
                ~ < j many {
                    ( vec_push [FlatPart] out @ FlatPart { -1 . s mesh j at } )
                    = j + j 1
                }
                = c + c 1
            }
        } {}
    }
    ^ out
}

// ── the box around it all ──

// A mesh as it lies in the file, and the box of it.
: FlatMesh { b bends Box3 box }

// The world's box of every mesh that is to be seen: the same as that of all
// _flat_parts, without making them. A mesh in many places is looked through again
// only where it is turned and may reach further than what is known.
@ _flat_box Scene sc Pose pose → Box3 {
    : ( Vec FlatMesh ) of ( vec_new [FlatMesh] )
    ~ m . sc meshes {
        : ~ b bends F
        ~ p . m parts { ? > ( vec_len [Morph] . p morphs ) 0 { = bends T } {} }
        ( vec_push [FlatMesh] of @ FlatMesh { bends ( mesh_box m ) } )
    }
    : ~ Box3 all ( box3_none )
    : ( Vec FlatPart ) firsts ( _flat_meshes sc pose )
    ~ f firsts {
        : FlatMesh q ( vec_at [FlatMesh] of . f mesh )
        : Mesh m ( vec_at [Mesh] . sc meshes . f mesh )
        : b worn ? >= . f node 0 >= . ( vec_at [SceneNode] . sc nodes . f node ) skin 0 F
        ? | . q bends worn {
            : ~ i j 0
            ~ < j ( vec_len [Part] . m parts ) {
                = all ( box3_join all ( part_box ( _flat_part sc pose @ FlatPart { . f node . f mesh j . f at } ) ) )
                = j + j 1
            }
        } ? ( __is_one . f at ) { = all ( box3_join all . q box ) } ? ! ( box3_is_none . q box ) {
            : Box3 around ( __box_at . q box . f at )
            ? ( __keeps_axes . f at ) { = all ( box3_join all around ) } ? ( __holds all around ) {} {
                ~ p . m parts {
                    : ~ i k 0
                    ~ < k ( part_vertices p ) { = all ( box3_grow all ( __single ( aff_point . f at ( at3 . p pos k ) ) ) ) = k + k 1 }
                }
            }
        } {}
    }
    ^ all
}

// A place as a scene holds it: in 32 bits.
@ __single V3 p → V3 { ^ @ V3 { # f # f32 . p x # f # f32 . p y # f # f32 . p z } }

// The box around the corners of a box that is moved.
@ __box_at Box3 b2 Aff m → Box3 {
    : ~ Box3 o ( box3_none )
    : ~ i k 0
    ~ < k 8 {
        : V3 c @ V3 { ? == & k 1 0 . . b2 lo x . . b2 hi x ? == & k 2 0 . . b2 lo y . . b2 hi y ? == & k 4 0 . . b2 lo z . . b2 hi z }
        = o ( box3_grow o ( __single ( aff_point m c ) ) )
        = k + k 1
    }
    ^ o
}

// Does every axis stay along one of the world's?
@ __keeps_axes Aff m → b {
    ^ & & ( __one_of . . m x x . . m y x . . m z x ) ( __one_of . . m x y . . m y y . . m z y ) ( __one_of . . m x z . . m y z . . m z z )
}

@ __one_of f a f b2 f c → b { ^ | | & == a 0.0 == b2 0.0 & == a 0.0 == c 0.0 & == b2 0.0 == c 0.0 }

@ __holds Box3 a Box3 b2 → b {
    ^ & & & <= . . a lo x . . b2 lo x <= . . a lo y . . b2 lo y & <= . . a lo z . . b2 lo z >= . . a hi x . . b2 hi x & >= . . a hi y . . b2 hi y >= . . a hi z . . b2 hi z
}

// The part itself, bent and in the world. One that stands where it was made
// keeps every number.
@ _flat_part Scene sc Pose pose FlatPart f → Part {
    : Part src ( vec_at [Part] . ( vec_at [Mesh] . sc meshes . f mesh ) parts . f part )
    : b bends | > ( vec_len [Morph] . src morphs ) 0 > ( vec_len [i32] . src joints ) 0
    // bounded: a part of a scene, to write it: one at a time
    : ~ Part p ? & bends >= . f node 0 ( pose_part sc pose . f node . f part ) ( mem_dup src )
    // (one of a crowd has the shape that the mesh itself says)
    ? & bends < . f node 0 { ( __shape p . ( vec_at [Mesh] . sc meshes . f mesh ) weights ) } {}
    ? ( __is_one . f at ) { ^ p } {}
    ( _part_move p . f at )
    ^ p
}

// p with its morph targets put in, as much of each as `weights` says.
@ __shape inout Part p ( Vec f ) weights → v {
    // bounded: a part of a scene, to write it: one at a time
    : ( Vec Morph ) all ( vec_clone [Morph] . p morphs )
    : ~ i k 0
    ~ m all {
        : f w ?? ( vec_get [f] weights k ) { T x → x F → 0.0 }
        ? != w 0.0 { ( __put_in . p pos . m pos w ) ( __put_in . p nrm . m nrm w ) } {}
        = k + k 1
    }
    : ( Vec Morph ) none ( vec_new [Morph] )
    = . p morphs none
}

@ __put_in ( Vec f32 ) into ( Vec f32 ) from f w → v {
    ? != ( vec_len [f32] into ) ( vec_len [f32] from ) { ^ } {}
    : f32 by # f32 w
    : ~ i k 0
    ~ < k ( vec_len [f32] into ) { ( vec_put [f32] into k + ( vec_at [f32] into k ) * by ( vec_at [f32] from k ) ) = k + k 1 }
}

@ _part_move inout Part p Aff m → v {
    : i n ( part_vertices p )
    : b nrm == ( vec_len [f32] . p nrm ) * 3 n
    : ~ i k 0
    ~ < k n {
        ( put3 . p pos k ( aff_point m ( at3 . p pos k ) ) )
        ? nrm { ( put3 . p nrm k ( aff_normal m ( at3 . p nrm k ) ) ) } {}
        = k + k 1
    }
    ? < ( aff_det m ) 0.0 {
        // a mirror turns the front to the back
        = k 0
        ~ < k ( part_triangles p ) {
            : u32 a ( vec_at [u32] . p idx + * 3 k 1 )
            ( vec_put [u32] . p idx + * 3 k 1 ( vec_at [u32] . p idx + * 3 k 2 ) )
            ( vec_put [u32] . p idx + * 3 k 2 a )
            = k + k 1
        }
    } {}
}

// Has the scene a vertex that is nowhere (not finite)?
@ _is_wild Scene sc → b {
    ~ m . sc meshes {
        ~ p . m parts {
            : ( Slice f32 ) v ( slice_from_vec [f32] . p pos )
            : ~ f32 sum # f32 0.0
            : ~ i k 0
            ~ < k ( slice_len [f32] v ) { = sum + sum * # f32 0.0 ( slice_at [f32] v k ) = k + k 1 }
            ? == # f sum 0.0 {} { ^ T }
        }
    }
    ^ F
}

// ── polygons ──

inline @ __turn V2 a V2 b V2 c → f { ^ - * - . b x . a x - . c y . a y * - . b y . a y - . c x . a x }

// The polygon `line` as triangles, three numbers of corners each into `out`:
// any flat shape that does not cross itself; one that does, or has more than
// 4096 corners, comes out as well as it goes. Only corners that turn inwards
// can lie in an ear.
@ _polygon_cut ( Vec V3 ) line ( Vec i ) out → v {
    : i n ( vec_len [V3] line )
    ? < n 3 { ^ } {}
    ? | == n 3 > n 4096 {
        : ~ i k 2
        ~ < k n { ( vec_push [i] out 0 ) ( vec_push [i] out - k 1 ) ( vec_push [i] out k ) = k + k 1 }
        ^
    } {}
    : V3 o ( vec_at [V3] line 0 )
    : ~ V3 nr ( v3_zero )
    : ~ i k 1
    ~ < + k 1 n {
        = nr ( v3_add nr ( v3_cross ( v3_sub ( vec_at [V3] line k ) o ) ( v3_sub ( vec_at [V3] line + k 1 ) o ) ) )
        = k + k 1
    }
    : V3 u ( v3_unit nr )
    : V3 ax ( v3_basis_x u )
    : V3 ay ( v3_basis_y u )
    // bounded: as many as the polygon has corners
    : ( Vec V2 ) p ( vec_with_cap [V2] n )
    ~ x line { : V3 d ( v3_sub x o ) ( vec_push [V2] p @ V2 { ( v3_dot d ax ) ( v3_dot d ay ) } ) }
    // bounded: as many as the polygon has corners
    : ( Vec i ) next ( vec_with_cap [i] n )
    // bounded: as many as the polygon has corners
    : ( Vec i ) prev ( vec_with_cap [i] n )
    // bounded: as many as the polygon has corners
    : ( Vec b ) inward ( vec_with_cap [b] n )
    = k 0
    : ~ b any F
    ~ < k n {
        ( vec_push [i] next % + k 1 n )
        ( vec_push [i] prev % + k - n 1 n )
        : b in <= ( __turn ( vec_at [V2] p % + k - n 1 n ) ( vec_at [V2] p k ) ( vec_at [V2] p % + k 1 n ) ) 0.0
        ( vec_push [b] inward in )
        = any | any in
        = k + k 1
    }
    ? ! any {
        = k 2
        ~ < k n { ( vec_push [i] out 0 ) ( vec_push [i] out - k 1 ) ( vec_push [i] out k ) = k + k 1 }
        ^
    } {}
    : ~ i left n
    : ~ i at 0
    : ~ i idle 0
    // (a shape that crosses itself may have no ears for long: it gets as many
    // looks as a sound one could need, and is then cut on all the same)
    : ~ i looks + 1000 * n n
    ~ > left 3 {
        : i a ( vec_at [i] prev at )
        : i c ( vec_at [i] next at )
        : V2 pa ( vec_at [V2] p a )
        : V2 pb ( vec_at [V2] p at )
        : V2 pc ( vec_at [V2] p c )
        : ~ b ear > ( __turn pa pb pc ) 0.0
        ? & ear > looks 0 {
            : ~ i q ( vec_at [i] next c )
            ~ & ear != q a {
                = looks - looks 1
                ? ( vec_at [b] inward q ) {
                    : V2 pq ( vec_at [V2] p q )
                    ? & & >= ( __turn pa pb pq ) 0.0 >= ( __turn pb pc pq ) 0.0 >= ( __turn pc pa pq ) 0.0 {
                        // (a corner in the very place of one of these is no hindrance)
                        : b same | | & == . pq x . pa x == . pq y . pa y & == . pq x . pb x == . pq y . pb y & == . pq x . pc x == . pq y . pc y
                        ? same {} { = ear F }
                    } {}
                } {}
                = q ( vec_at [i] next q )
            }
        } {}
        ? | | ear > idle left < looks 1 {
            ( vec_push [i] out a ) ( vec_push [i] out at ) ( vec_push [i] out c )
            ( vec_put [i] next a c )
            ( vec_put [i] prev c a )
            ( vec_put [b] inward a <= ( __turn ( vec_at [V2] p ( vec_at [i] prev a ) ) pa pc ) 0.0 )
            ( vec_put [b] inward c <= ( __turn pa pc ( vec_at [V2] p ( vec_at [i] next c ) ) ) 0.0 )
            = left - left 1
            = idle 0
            // (the next cut starts further on: a fan from one corner makes slivers)
            = at ( vec_at [i] next c )
        } { = at c = idle + idle 1 }
    }
    ( vec_push [i] out ( vec_at [i] prev at ) ) ( vec_push [i] out at ) ( vec_push [i] out ( vec_at [i] next at ) )
}

// ── holes ──

// The corners of an outline and of the holes in it, joined to one ring.
: FlatRing { ( Vec V2 ) p ( Vec i ) at ( Vec i ) next ( Vec i ) prev }

inline @ __ring_at FlatRing g i k → V2 { ^ ( vec_at [V2] . g p ( vec_at [i] . g at k ) ) }

// Does the way from corner a to the point b begin inside the ring?
@ __goes_in FlatRing g i a V2 b2 → b {
    : V2 pa ( __ring_at g a )
    : V2 pn ( __ring_at g ( vec_at [i] . g next a ) )
    : V2 pp ( __ring_at g ( vec_at [i] . g prev a ) )
    ^ ? > ( __turn pp pa pn ) 0.0
    & <= ( __turn pa b2 pn ) 0.0 <= ( __turn pa pp b2 ) 0.0
    | > ( __turn pa b2 pp ) 0.0 > ( __turn pa pn b2 ) 0.0
}

// The corner of the ring that corner `h` of a hole, its leftmost, can be joined
// to without crossing a side; -1 where the hole does not lie in the ring.
@ __bridge FlatRing g i start i h inout i work → i {
    : V2 q ( __ring_at g h )
    : ~ f qx -1.0e300
    : ~ i m -1
    // the first side to the left
    : ~ i k start
    ~ T {
        = work - work 1
        : i n ( vec_at [i] . g next k )
        : V2 a ( __ring_at g k )
        : V2 b2 ( __ring_at g n )
        ? & & <= . q y . a y >= . q y . b2 y != . a y . b2 y {
            : f x + . a x / * - . q y . a y - . b2 x . a x - . b2 y . a y
            ? & <= x . q x > x qx {
                = qx x
                = m ? < . a x . b2 x k n
                ? == x . q x { ^ m } {}
            } {}
        } {}
        = k n
        ? == k start { break } {}
    }
    ? < m 0 { ^ -1 } {}
    // of the corners between, the one that is nearest to the level
    : V2 c ( __ring_at g m )
    : i stop m
    : ~ f least 1.0e300
    = k stop
    ~ T {
        = work - work 1
        : V2 a ( __ring_at g k )
        ? & & > . q x . a x >= . a x . c x ( __in_wedge ? < . q y . c y . q x qx . q y c ? < . q y . c y qx . q x a ) {
            : f slope / ( float_abs - . q y . a y ) - . q x . a x
            ? & < slope least ( __goes_in g k q ) { = least slope = m k } {}
        } {}
        = k ( vec_at [i] . g next k )
        ? == k stop { break } {}
    }
    ^ m
}

// Is `a` in the triangle (x0, y), c, (x1, y), or on it?
@ __in_wedge f x0 f y V2 c f x1 V2 a → b {
    ^ & & >= * - x1 . a x - y . a y * - x0 . a x - y . a y
    >= * - x0 . a x - . c y . a y * - . c x . a x - y . a y
    >= * - . c x . a x - y . a y * - x1 . a x - . c y . a y
}

// The corners of a polygon with holes as triangles, three numbers of `line`
// each. Contour c, the outline first, is line[from[c], from[c + 1]). F where so
// many holes lie in so many corners that joining them would take too long.
@ _polygon_holes ( Vec V3 ) line ( Vec i ) from ( Vec i ) out → b {
    : i n ( vec_len [V3] line )
    : i rim ( vec_at [i] from 1 )
    ? < rim 3 { ^ T } {}
    : V3 o ( vec_at [V3] line 0 )
    : ~ V3 nr ( v3_zero )
    : ~ i k 1
    ~ < + k 1 rim {
        = nr ( v3_add nr ( v3_cross ( v3_sub ( vec_at [V3] line k ) o ) ( v3_sub ( vec_at [V3] line + k 1 ) o ) ) )
        = k + k 1
    }
    : V3 u ( v3_unit nr )
    : V3 ax ( v3_basis_x u )
    : V3 ay ( v3_cross u ax )
    // bounded: as many as the polygon has corners
    : FlatRing g @ FlatRing { ( vec_with_cap [V2] n ) ( vec_iota 0 n ) ( vec_zeroed [i] n ) ( vec_zeroed [i] n ) }
    ~ x line { : V3 d ( v3_sub x o ) ( vec_push [V2] . g p @ V2 { ( v3_dot d ax ) ( v3_dot d ay ) } ) }
    // the outline runs to the left, the holes to the right
    : ( Vec i ) first ( vec_new [i] )
    : ( Vec f ) low ( vec_new [f] )
    : ( Vec i ) order ( vec_new [i] )
    : ~ i c 0
    ~ < + c 1 ( vec_len [i] from ) {
        : i a ( vec_at [i] from c )
        : i m - ( vec_at [i] from + c 1 ) a
        : ~ f area 0.0
        : ~ i left a
        = k 0
        ~ < k m {
            : V2 p0 ( vec_at [V2] . g p + a k )
            : V2 p1 ( vec_at [V2] . g p + a % + k 1 m )
            = area + area - * . p0 x . p1 y * . p1 x . p0 y
            : V2 pl ( vec_at [V2] . g p left )
            ? | < . p0 x . pl x & == . p0 x . pl x < . p0 y . pl y { = left + a k } {}
            = k + k 1
        }
        : b turned & > c 0 > area 0.0
        = k 0
        ~ < k m {
            : i on + a % + k 1 m
            : i back + a % + k - m 1 m
            ( vec_put [i] . g next + a k ? turned back on )
            ( vec_put [i] . g prev + a k ? turned on back )
            = k + k 1
        }
        ( vec_push [i] first left )
        ( vec_push [f] low ? > m 0 . ( vec_at [V2] . g p left ) x 0.0 )
        ? & > c 0 > m 2 { ( vec_push [i] order c ) } {}
        = c + c 1
    }
    ( sort_by [i] order \ i a i b2 → i { ^ ? < ( vec_at [f] low a ) ( vec_at [f] low b2 ) -1 ? > ( vec_at [f] low a ) ( vec_at [f] low b2 ) 1 0 } )
    : ~ i work + 10000000 * 1000 n
    ~ hole order {
        : i h ( vec_at [i] first hole )
        : i m ( __bridge g 0 h work )
        ? < work 0 { ^ F } {}
        ? >= m 0 {
            // there and back: both ends are two corners from here on
            : i m2 ( vec_len [i] . g at )
            : i h2 + m2 1
            : i mn ( vec_at [i] . g next m )
            : i hp ( vec_at [i] . g prev h )
            ( vec_push [i] . g at ( vec_at [i] . g at m ) ) ( vec_push [i] . g at ( vec_at [i] . g at h ) )
            ( vec_push [i] . g next mn ) ( vec_push [i] . g next m2 )
            ( vec_push [i] . g prev h2 ) ( vec_push [i] . g prev hp )
            ( vec_put [i] . g next m h ) ( vec_put [i] . g prev h m )
            ( vec_put [i] . g prev mn m2 ) ( vec_put [i] . g next hp h2 )
        } {}
    }
    : ( Vec i ) ring ( vec_new [i] )
    : ( Vec V3 ) whole ( vec_new [V3] )
    : ~ i at 0
    ~ T {
        : i x ( vec_at [i] . g at at )
        ( vec_push [i] ring x ) ( vec_push [V3] whole ( vec_at [V3] line x ) )
        = at ( vec_at [i] . g next at )
        ? == at 0 { break } {}
    }
    = work + 10000000 * 1000 n
    : ( Vec i ) cut ( polygon_cut whole u work )
    ~ x cut { ( vec_push [i] out ( vec_at [i] ring x ) ) }
    ^ T
}
