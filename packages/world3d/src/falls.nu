// world3d/falls.nu — things of a scene that fall, roll and knock each other over.
//
//   : ~ Falls w ( falls_new )
//   : !v String a ( falls_stand w sc floor 0.6 0.1 )          a node that others meet
//   : !v String b ( falls_drop w sc ball ( drop_new ) )       a node that falls
//   ( falls_run w sc 6.0 )                                    six seconds, as an animation
//
// What a node shows, with the nodes under it, is its body: a ball and a box as they are, any other shape as the
// hull around it; what stands is met triangle by triangle. Nodes that fall have no
// parent, or one that is only moved and turned about +Y and has no other above it.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `deps/scene3d/src/scene3d.nu`
$ `deps/physics3d/src/physics3d.nu`
$ `deps/physics3d/src/bridge.nu`

// How a thing begins, and what it is like: kilograms a cubic metre, how it rubs, how
// much of its speed it keeps when it bounces.
: Drop { V3 speed V3 spin f density f friction f bounce }

@ drop_new → Drop { ^ @ Drop { ( v3_zero ) ( v3_zero ) 700.0 0.6 0.25 } }

: Falls { Physics w Take take i count }

@ falls_new → Falls { ^ @ Falls { ( phys_new ( phys_opts ) ) ( take_new ) 0 } }

@ __done ! i String x → !v String { ^ ?? x { T _ → @ !v String { T 0 } F e → @ !v String { F e } } }

// The corners of what a node shows, by its size, and their triangles: its own mesh, and
// those of the nodes under it as they stand, which is what a model from a file is.
: _Body { ( Vec V3 ) at ( Vec i ) idx }

@ __body_of Scene sc i node → _Body {
    : ~ _Body o @ _Body { ( vec_new [V3] ) ( vec_new [i] ) }
    : i n ( vec_len [SceneNode] . sc nodes )
    : V3 size . ( vec_at [SceneNode] . sc nodes node ) s
    : ~ i k 0
    ~ < k n {
        ? >= . ( vec_at [SceneNode] . sc nodes k ) mesh 0 {
            : ~ Aff m ( aff_one )
            : ~ i at k
            : ~ i steps 0
            ~ & & != at node >= at 0 <= steps n {
                : SceneNode x ( vec_at [SceneNode] . sc nodes at )
                = m ( aff_mul ( node_local x ) m )
                = at . x parent
                = steps + steps 1
            }
            ? == at node { ( __corners sc k m size o ) } {}
        } {}
        = k + k 1
    }
    ^ o
}

@ __corners Scene sc i k Aff m V3 size inout _Body o → v {
    : i mesh . ( vec_at [SceneNode] . sc nodes k ) mesh
    ? >= mesh ( vec_len [Mesh] . sc meshes ) { ^ } {}
    ~ p . ( vec_at [Mesh] . sc meshes mesh ) parts {
        : i base ( vec_len [V3] . o at )
        : i nv ( part_vertices p )
        : ~ i j 0
        ~ < j nv { ( vec_push [V3] . o at ( v3_mul ( aff_point m ( at3 . p pos j ) ) size ) ) = j + j 1 }
        ~ x . p idx { ( vec_push [i] . o idx + base # i x ) }
    }
}

// Is every corner as far from the middle as every other? Then it is a ball of that size.
@ __ball_of ( Vec V3 ) at → f {
    ? < ( vec_len [V3] at ) 60 { ^ 0.0 } {}
    : f r ( v3_len ( vec_at [V3] at 0 ) )
    ~ q at { ? > ( float_abs - ( v3_len q ) r ) * 0.002 r { ^ 0.0 } {} }
    ^ r
}

// Half the sides of a box that has all its corners, or zero.
@ __box_of ( Vec V3 ) at → V3 {
    ? == ( vec_len [V3] at ) 0 { ^ ( v3_zero ) } {}
    : ~ Box3 b ( box3_none )
    ~ q at { = b ( box3_grow b q ) }
    : V3 h ( v3_scale ( v3_sub . b hi . b lo ) 0.5 )
    ? > ( v3_len ( v3_add . b hi . b lo ) ) * 0.001 ( v3_len h ) { ^ ( v3_zero ) } {}
    // (a sheet has no inside)
    ? < ( f_min . h x ( f_min . h y . h z ) ) 0.0005 { ^ ( v3_zero ) } {}
    ~ q at {
        ? | | > ( float_abs - ( float_abs . q x ) . h x ) * 0.001 . h x > ( float_abs - ( float_abs . q y ) . h y ) * 0.001 . h y > ( float_abs - ( float_abs . q z ) . h z ) * 0.001 . h z { ^ ( v3_zero ) } {}
    }
    ^ h
}

@ __spec_at Scene sc i node i motion → BodySpec {
    : SceneNode n ( vec_at [SceneNode] . sc nodes node )
    : ~ BodySpec b ( body_spec motion . n t )
    = . b turn . n r
    ^ b
}

// Node `node` stands where it is, and stops what comes.
@ falls_stand inout Falls w Scene sc i node f friction f bounce → !v String {
    : _Body o ( __body_of sc node )
    ? == ( vec_len [i] . o idx ) 0 { ^ @ !v String { F ( string_from `a thing without a surface stops nothing` ) } } {}
    : f ball ( __ball_of . o at )
    : V3 half ( __box_of . o at )
    // (a ball and a box have an inside; other shapes stop from both sides of their surface)
    : Solid so ? > ball 0.0 ( solid_ball ball ) ? > . half x 0.0 ( solid_box half ) ( solid_mesh \ ( phys_mesh . w w . o at . o idx T ) )
    ^ ( __done ( phys_put . w w ( __spec_at sc node STATIC ) so ( matter 1000.0 friction bounce ) ) )
}

// Land as nx × nz heights, `step` apart, the first at `from`.
@ falls_land inout Falls w V3 from i nx i nz f step ( Vec f ) heights f friction f bounce → !v String {
    : i geo \ ( phys_field . w w nx nz ( v2 step step ) heights )
    ^ ( __done ( phys_put . w w ( body_spec STATIC from ) ( solid_field geo ) ( matter 1000.0 friction bounce ) ) )
}

@ falls_drop inout Falls w Scene sc i node Drop d → !v String {
    : _Body o ( __body_of sc node )
    ? == ( vec_len [V3] . o at ) 0 { ^ @ !v String { F ( string_from `a thing without a shape cannot fall` ) } } {}
    : f ball ( __ball_of . o at )
    : V3 half ( __box_of . o at )
    : Solid so ? > ball 0.0 ( solid_ball ball ) ? > . half x 0.0 ( solid_box half ) ( solid_hull \ ( phys_hull . w w . o at ) )
    : ~ BodySpec b ( __spec_at sc node DYNAMIC )
    = . b speed . d speed
    = . b spin . d spin
    = . b bullet > ( v3_len . d speed ) 15.0
    : i body \ ( phys_put . w w b so ( matter . d density . d friction . d bounce ) )
    ( take_follow . w take body node )
    = . w count + . w count 1
    ^ @ !v String { T 0 }
}

// `seconds` of it, as one animation of the scene.
@ falls_run inout Falls w inout Scene sc f seconds → v {
    ? == . w count 0 { ^ } {}
    : i n # i ( float_ceil * ( f_clamp seconds 0.0 3600.0 ) 120.0 )
    ( take_frame . w take . w w 0.0 )
    : ~ i k 1
    ~ <= k n {
        ( phys_step . w w 0.008333333333333333 )
        ? == 0 & k 1 { ( take_frame . w take . w w / # f k 120.0 ) } {}
        = k + k 1
    }
    : i _a ( scene_anim sc ( take_anim . w take `falls` 0.0005 0.002 ) )
}
