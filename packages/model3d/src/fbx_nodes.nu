// model3d/fbx_nodes.nu — where an FBX model stands: its transform out of moves,
// pivots and three rotations, and what it takes over of its parent's scale.
//
//   T · Roff · Rp · Rpre · R · Rpost⁻¹ · Rp⁻¹ · Soff · Sp · S · Sp⁻¹
//
// All but the scale is a move and a turn, so it is one move, one turn and one
// scale. A node that does not take its parent's scale the plain way (InheritType)
// stands under a helper that undoes that scale.

$ `stdlib/core/vec.nu`
$ `deps/vmath/src/vmath.nu`
$ `deps/scene3d/src/scene3d.nu`
$ `fbx_objects.nu`
$ `fbx_keys.nu`
$ `fbx_curves.nu`

: FbNode {
    i object
    i parent  // a number in the list of these, -1 for the root
    i takes  // 0: R r S s, 1: R S r s, 2: R r s (of parent and child)
    i order
    b space  // pre- and post-rotation and the order count
    V3 t
    V3 r
    V3 s
    Quat pre
    Quat unpost
    V3 before  // the moves outside the rotation: Roff and Rp
    V3 after  // …and those inside it: Rp⁻¹, Soff and Sp
    V3 pivot  // Sp
    i node  // in the scene
    i helper  // …and what stands above it, -1 for none
}

// How a file's space becomes the scene's: metres a unit, and the turn (or the
// mirror) that brings its axes to right, up and towards the viewer.
: FbSpace { f unit Aff axes b same }

@ fb_space FbFile w → FbSpace {
    : FbObj o . w settings
    : f u * 0.01 ( fb_f w o `UnitScaleFactor` 1.0 )
    : i right ( fb_i w o `CoordAxis` 0 )
    : i up ( fb_i w o `UpAxis` 1 )
    : i front ( fb_i w o `FrontAxis` 2 )
    : V3 x ( __row right ( fb_i w o `CoordAxisSign` 1 ) )
    : V3 y ( __row up ( fb_i w o `UpAxisSign` 1 ) )
    : V3 z ( __row front ( fb_i w o `FrontAxisSign` 1 ) )
    : Aff m @ Aff { @ V3 { . x x . y x . z x } @ V3 { . x y . y y . z y } @ V3 { . x z . y z . z z } ( v3_zero ) }
    : b good & & != 0.0 ( aff_det m ) & & >= right 0 >= up 0 >= front 0 & & <= right 2 <= up 2 <= front 2
    : Aff axes ? good m ( aff_one )
    ^ @ FbSpace { ? & > u 1.0e-9 < u 1.0e9 u 0.01 axes == 0.0 + + ( v3_dist . axes x ( v3 1.0 0.0 0.0 ) ) ( v3_dist . axes y ( v3 0.0 1.0 0.0 ) ) ( v3_dist . axes z ( v3 0.0 0.0 1.0 ) ) }
}

@ __row i axis i sign → V3 {
    : f s ? < sign 0 -1.0 1.0
    ^ ? == axis 0 ( v3 s 0.0 0.0 ) ? == axis 1 ( v3 0.0 s 0.0 ) ( v3 0.0 0.0 s )
}

@ fb_node FbFile w i object → FbNode {
    : FbObj o ( fb_obj w object )
    : V3 zero ( v3_zero )
    : V3 rp ( fb_v3 w o `RotationPivot` zero )
    : V3 sp ( fb_v3 w o `ScalingPivot` zero )
    : i takes ( fb_i w o `InheritType` 1 )
    ^ @ FbNode {
        object -1 ? & >= takes 0 <= takes 2 takes 1 ( fb_i w o `RotationOrder` 0 )
        & != 0 ( fb_i w o `RotationActive` 1 ) == 0 ( fb_i w o `RotationSpaceForLimitOnly` 0 )
        ( fb_v3 w o `Lcl Translation` zero ) ( fb_v3 w o `Lcl Rotation` zero ) ( fb_v3 w o `Lcl Scaling` ( v3_all 1.0 ) )
        ( quat_euler ( fb_v3 w o `PreRotation` zero ) 0 ) ( quat_conj ( quat_euler ( fb_v3 w o `PostRotation` zero ) 0 ) )
        ( v3_add ( fb_v3 w o `RotationOffset` zero ) rp )
        ( v3_add ( v3_sub ( fb_v3 w o `ScalingOffset` zero ) rp ) sp )
        sp -1 -1
    }
}

// The transform of the chain above, lengths in metres.
@ __placed_by FbNode n V3 t Quat r V3 s f unit → Trs {
    : Quat q ? . n space ( quat_mul . n pre ( quat_mul r . n unpost ) ) r
    : V3 in ( v3_sub . n after ( v3_mul s . n pivot ) )
    : V3 at ( v3_add ( v3_add t . n before ) ( quat_rotate q in ) )
    ^ @ Trs { ( v3_scale at unit ) ( quat_unit q ) s }
}

@ __order FbNode n → i { ^ ? . n space . n order 0 }

// The model by itself, at a moment of a take or (no take) at rest.
@ __local FbNode n ? FbTake take f t f unit → Trs {
    ^ ?? take {
        T a → ( __placed_by n ( fb_value_at a . n object FB_MOVE t . n t ) ( fb_turn_at a . n object t . n r ( __order n ) ) ( fb_value_at a . n object FB_SIZE t . n s ) unit )
        F → ( __placed_by n . n t ( quat_euler . n r ( __order n ) ) . n s unit )
    }
}

@ __size FbNode n ? FbTake take f t → V3 {
    ^ ?? take { T a → ( fb_value_at a . n object FB_SIZE t . n s ) F → . n s }
}

: i CHAIN_MOST 256

// The scale a node hands on, along the axes: its own, times what it took.
@ __scale_down ( Vec FbNode ) all i k ? FbTake take f t → V3 {
    : ~ V3 s ( v3_all 1.0 )
    : ~ i x k
    : ~ i steps 0
    ~ & >= x 0 < steps CHAIN_MOST {
        = s ( v3_mul s ( __size ( vec_at [FbNode] all x ) take t ) )
        = x ( __scale_from all x )
        = steps + steps 1
    }
    ^ s
}

// The node whose scale node k multiplies its own by, -1 for none.
@ __scale_from ( Vec FbNode ) all i k → i {
    : ~ i x k
    : ~ i steps 0
    ~ < steps CHAIN_MOST {
        : FbNode n ( vec_at [FbNode] all x )
        ? | == . n takes 1 < . n parent 0 { ^ -1 } {}
        ? == . n takes 0 { ^ . n parent } {}
        = x . n parent
        = steps + steps 1
    }
    ^ -1
}

@ __undone f x → f { ^ ? == x 0.0 1.0 / 1.0 x }

// Does the node need a helper above it? `moves`: does object k's scale change
// in some take?
@ fb_needs_helper ( Vec FbNode ) all i k ( Vec b ) moves → b {
    : FbNode n ( vec_at [FbNode] all k )
    ? | == . n takes 1 < . n parent 0 { ^ F } {}
    : ~ i x . n parent
    : ~ i steps 0
    ~ & >= x 0 < steps CHAIN_MOST {
        ? ( vec_at [b] moves x ) { ^ T } {}
        : V3 s . ( vec_at [FbNode] all x ) s
        ? > ( v3_dist s ( v3_all 1.0 ) ) 1.0e-9 { ^ T } {}
        = x ( __scale_from all x )
        = steps + steps 1
    }
    ^ F
}

// The helper's place, which has the node's move and undoes the parent's scale.
@ fb_helper_at ( Vec FbNode ) all i k ? FbTake take f t f unit → Trs {
    : FbNode n ( vec_at [FbNode] all k )
    : Trs l ( __local n take t unit )
    : V3 p ( __scale_down all . n parent take t )
    ^ @ Trs { . l t ( quat_one ) @ V3 { ( __undone . p x ) ( __undone . p y ) ( __undone . p z ) } }
}

// The node's place under its parent or its helper; a node at the top is turned
// to the scene's axes.
@ fb_node_at ( Vec FbNode ) all i k ? FbTake take f t FbSpace sp → Trs {
    : FbNode n ( vec_at [FbNode] all k )
    : Trs l ( __local n take t . sp unit )
    ? >= . n helper 0 {
        : i from ( __scale_from all k )
        ^ @ Trs { ( v3_zero ) . l r ? < from 0 . l s ( v3_mul . l s ( __scale_down all from take t ) ) }
    } {}
    ? | >= . n parent 0 . sp same { ^ l } {}
    ? > ( aff_det . sp axes ) 0.0 {
        ^ @ Trs { ( aff_dir . sp axes . l t ) ( quat_mul ( quat_of_axes . . sp axes x . . sp axes y . . sp axes z ) . l r ) . l s }
    } {}
    ^ ( aff_split ( aff_mul . sp axes ( aff_trs . l t . l r . l s ) ) )
}

// The times of all keys that move node k or its helper. F where nothing says a
// word about them.
@ fb_node_times ( Vec FbNode ) all i k FbTake a inout KeyRoom room ( Vec f ) t → b {
    : FbNode n ( vec_at [FbNode] all k )
    : ~ b told | | ( fb_is_told a . n object FB_MOVE ) ( fb_is_told a . n object FB_TURN ) ( fb_is_told a . n object FB_SIZE )
    ( fb_times_of a . n object FB_MOVE room t )
    ( fb_times_of a . n object FB_TURN room t )
    ( fb_times_of a . n object FB_SIZE room t )
    ? < . n helper 0 { ^ told } {}
    : ~ i x . n parent
    : ~ i steps 0
    ~ & >= x 0 < steps CHAIN_MOST {
        = told | told ( fb_is_told a . ( vec_at [FbNode] all x ) object FB_SIZE )
        ( fb_times_of a . ( vec_at [FbNode] all x ) object FB_SIZE room t )
        = x ( __scale_from all x )
        = steps + steps 1
    }
    = x ( __scale_from all k )
    = steps 0
    ~ & >= x 0 < steps CHAIN_MOST {
        = told | told ( fb_is_told a . ( vec_at [FbNode] all x ) object FB_SIZE )
        ( fb_times_of a . ( vec_at [FbNode] all x ) object FB_SIZE room t )
        = x ( __scale_from all x )
        = steps + steps 1
    }
    ^ told
}
