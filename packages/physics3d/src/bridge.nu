// physics3d/bridge.nu — a simulation as something to draw: a solid as a part of
// a mesh, a body as a node, a run as an animation. (Needs the package scene3d,
// which the rest of physics3d does not.)
//
//   : ~ Take t ( take_new )
//   ( take_follow t crate node )        body `crate` is drawn by node `node`
//   ( take_frame t w 0.0 )              after each step, or each n-th
//   ( scene_anim sc ( take_anim t `run` 0.0005 0.001 ) )

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rwlock.nu`
$ `deps/scene3d/src/scene.nu`
$ `deps/scene3d/src/shapes.nu`
$ `deps/scene3d/src/tools.nu`
$ `num.nu`
$ `solid.nu`
$ `core.nu`
$ `world.nu`

// The outside of a solid, round ones with n corners round them, in the frame its
// body holds it in.
@ part_of_solid Physics w Solid fo i n → Part {
    : ( RGuard Core ) g ( rw_read [Core] . w core )
    : Core c ( rguard_get [Core] g )
    ? > ( nurl_str_len ( solid_problem . c geo fo ) ) 0 { ^ ( part_new -1 ) } {}
    : i k . fo kind
    ? == k K_BOX { ^ ( shape_box ( v3 * 2.0 . fo a * 2.0 . fo b * 2.0 . fo c ) ) } {}
    ? == k K_BALL { ^ ( shape_sphere . fo a n ) } {}
    ? == k K_CYLINDER {
        : ~ Part p ( part_new -1 )
        ( part_join p ( shape_cylinder . fo a * 2.0 . fo b n ) ( aff_move ( v3 0.0 - 0.0 . fo b 0.0 ) ) )
        ^ p
    } {}
    ? == k K_CAPSULE {
        // a ball, pulled apart at its middle
        : ~ Part p ( shape_sphere . fo a * 2 / + n 1 2 )
        : i cu ? < * 2 / + n 1 2 3 3 * 2 / + n 1 2
        : Part ball p
        : ~ Part out ( part_new -1 )
        : i cv ? < / cu 2 2 2 / cu 2
        : ~ i j 0
        ~ <= j cv {
            : b middle == * 2 j cv
            : ~ i twice ? middle 0 1
            ~ < twice 2 {
                : f up ? middle ? == twice 0 -1.0 1.0 ? < * 2 j cv -1.0 1.0
                : ~ i q 0
                ~ <= q cu {
                    : i v + * j + cu 1 q
                    : i _v ( part_vertex out ( v3_add ( at3 . ball pos v ) ( v3 0.0 * up . fo b 0.0 ) ) ( at3 . ball nrm v ) / # f q # f cu # f ( vec_at [f32] . ball uv + * 2 v 1 ) )
                    = q + q 1
                }
                = twice + twice 1
            }
            = j + j 1
        }
        : i rows / ( part_vertices out ) + cu 1
        = j 0
        ~ < j - rows 1 {
            : ~ i q 0
            ~ < q cu {
                : i a + * j + cu 1 q
                : i b + + a cu 1
                ? > j 0 { ( part_tri out a + a 1 + b 1 ) } {}
                ? < j - rows 2 { ( part_tri out a + b 1 b ) } {}
                = q + q 1
            }
            = j + j 1
        }
        ^ out
    } {}
    ? == k K_HULL {
        : ~ Part p ( part_new -1 )
        : Cvx x ( cvx_of . c geo k 0.0 0.0 0.0 . fo geo )
        : i faces - ( slice_len [i] . x starts ) 1
        : ~ i j 0
        ~ < j faces {
            : V3 nn ( get3 . x plane * 4 j )
            : i from ( slice_at [i] . x starts j )
            : i to ( slice_at [i] . x starts + j 1 )
            : i base ( part_vertices p )
            : V3 bx ( v3_basis_x nn )
            : V3 by ( v3_basis_y nn )
            : ~ i q from
            ~ < q to {
                : V3 at ( get3 . x full * 3 ( slice_at [i] . x loops q ) )
                : i _v ( part_vertex p at nn ( v3_dot at bx ) ( v3_dot at by ) )
                ? >= q + from 2 { ( part_tri p base - + base - q from 1 + base - q from ) } {}
                = q + q 1
            }
            = j + j 1
        }
        ^ p
    } {}
    // a mesh, a field: triangle by triangle, smooth where corners meet
    : ~ Part p ( part_new -1 )
    : i nt ( geo_triangles . c geo . fo geo )
    : ~ i t 0
    ~ < t nt {
        : Tri3 x ( geo_triangle . c geo . fo geo t )
        ( push3 . p pos . x a ) ( push3 . p pos . x b ) ( push3 . p pos . x c )
        ( part_tri p * 3 t + * 3 t 1 + * 3 t 2 )
        = t + t 1
    }
    ( part_make_normals p )
    ^ p
}

// What is followed: bodies, the nodes that draw them, and at each time where the
// bodies were: x y z, x y z w.
: Take { ( Vec i ) bodies ( Vec i ) nodes ( Vec f ) times ( Vec f ) at }

@ take_new → Take { ^ @ Take { ( vec_new [i] ) ( vec_new [i] ) ( vec_new [f] ) ( vec_new [f] ) } }

// Before the first frame. The node is one without a parent.
@ take_follow inout Take t i body i node → v {
    ? > ( vec_len [f] . t times ) 0 { ^ } {}
    ( vec_push [i] . t bodies body )
    ( vec_push [i] . t nodes node )
}

// Where everything is now, at `time` (later than the frame before).
@ take_frame inout Take t Physics w f time → v {
    : i n ( vec_len [f] . t times )
    ? & > n 0 <= time ( vec_at [f] . t times - n 1 ) { ^ } {}
    ( vec_push [f] . t times time )
    : i m ( vec_len [i] . t bodies )
    : i base ( vec_len [f] . t at )
    ( more_f . t at * 7 m )
    : ( RGuard Core ) g ( rw_read [Core] . w core )
    : Core c ( rguard_get [Core] g )
    : ( Slice f ) all ( slice_from_vec [f] . t at )
    : ~ i k 0
    ~ < k m {
        : ( Slice f ) o ( slice_window [f] all + base * 7 k 7 )
        : i b ( body_at c ( vec_at [i] . t bodies k ) )
        ? >= b 0 {
            : Placing p ( _origin c b )
            : ~ Quat q . p q
            // (q and -q are one rotation: the one nearer to the last)
            ? > n 0 { ? < ( quat_dot q ( get4 all + 3 + - base * 7 m * 7 k ) ) 0.0 { = q @ Quat { - 0.0 . q x - 0.0 . q y - 0.0 . q z - 0.0 . q w } } {} } {}
            ( set3 o 0 . p p ) ( set4 o 3 q )
        } {
            // a body that is gone stays where it was
            ? > n 0 { : i _n ( slice_copy [f] o ( slice_window [f] all + - base * 7 m * 7 k 7 ) ) } { ( slice_put [f] o 6 1.0 ) }
        }
        = k + k 1
    }
}

// The run as an animation. Keys that the line between their neighbours comes
// near enough to are left out: within `far` metres and `turned` radians.
@ take_anim Take t s name f far f turned → Anim {
    : ~ Anim a @ Anim { ( string_from name ) ( vec_new [Motion] ) }
    : i n ( vec_len [f] . t times )
    : i m ( vec_len [i] . t bodies )
    ? == n 0 { ^ a } {}
    : ( Slice f ) all ( slice_from_vec [f] . t at )
    : ( Slice f ) ts ( slice_from_vec [f] . t times )
    : ~ i k 0
    ~ < k m {
        : i node ( vec_at [i] . t nodes k )
        : Motion place @ Motion { node @ Moves { Place } @ Between { Linear } ( vec_new [f] ) ( vec_new [f] ) }
        : Motion turn @ Motion { node @ Moves { Turn } @ Between { Linear } ( vec_new [f] ) ( vec_new [f] ) }
        ( __keys all ts n * 7 m * 7 k F far . place times . place values )
        ( __keys all ts n * 7 m * 7 k T turned . turn times . turn values )
        ( vec_push [Motion] . a motions place )
        ( vec_push [Motion] . a motions turn )
        = k + k 1
    }
    ^ a
}

@ __keys ( Slice f ) all ( Slice f ) ts i n i stride i off b turn f most ( Vec f ) times ( Vec f ) values → v {
    ( __key all ts stride off turn 0 times values )
    : ~ i from 0
    ~ < from - n 1 {
        // as far as one line goes: longer and longer until it does not, then between
        : ~ i good + from 1
        : ~ i reach 2
        ~ & < + from reach n ( __straight all ts stride off turn from + from reach most ) { = good + from reach = reach * reach 2 }
        : ~ i bad ? < + from reach n + from reach n
        ~ > - bad good 1 {
            : i mid / + good bad 2
            ? ( __straight all ts stride off turn from mid most ) { = good mid } { = bad mid }
        }
        ( __key all ts stride off turn good times values )
        = from good
    }
}

@ __key ( Slice f ) all ( Slice f ) ts i stride i off b turn i k ( Vec f ) times ( Vec f ) values → v {
    ( vec_push [f] times ( slice_at [f] ts k ) )
    : i o + + * stride k off ? turn 3 0
    : ~ i j 0
    ~ < j ? turn 4 3 { ( vec_push [f] values ( slice_at [f] all + o j ) ) = j + j 1 }
}

@ __straight ( Slice f ) all ( Slice f ) ts i stride i off b turn i from i to f most → b {
    : f t0 ( slice_at [f] ts from )
    : f per / 1.0 - ( slice_at [f] ts to ) t0
    : i a + * stride from off
    : i b + * stride to off
    : ~ i k + from 1
    ~ < k to {
        : f t * per - ( slice_at [f] ts k ) t0
        : i o + * stride k off
        ? turn {
            : Quat q ( quat_slerp ( get4 all + a 3 ) ( get4 all + b 3 ) t )
            : Quat r ( get4 all + o 3 )
            : V3 d @ V3 { - . q x . r x - . q y . r y - . q z . r z }
            : f w - . q w . r w
            ? > * 4.0 + ( v3_dot d d ) * w w * most most { ^ F } {}
        } { ? > ( v3_dist ( v3_lerp ( get3 all a ) ( get3 all b ) t ) ( get3 all o ) ) most { ^ F } {} }
        = k + k 1
    }
    ^ T
}
