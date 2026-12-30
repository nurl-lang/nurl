// vmath/vec.nu — vectors, quaternions, affine transforms and boxes.
//
// All of them are plain values of `f`. The frame is glTF's: right-handed, +Y up,
// a camera looks along -Z. A quaternion is x y z w. An `Aff` is four columns:
// where the axes go, and where the origin does.

$ `stdlib/std/float.nu`

: V2 { f x f y }

: V3 { f x f y f z }

: Quat { f x f y f z f w }

: Aff { V3 x V3 y V3 z V3 t }

: Box3 { V3 lo V3 hi }

inline @ v2 f x f y → V2 { ^ @ V2 { x y } }

inline @ v3 f x f y f z → V3 { ^ @ V3 { x y z } }

inline @ v3_all f a → V3 { ^ @ V3 { a a a } }

inline @ v3_zero → V3 { ^ @ V3 { 0.0 0.0 0.0 } }

inline @ v3_add V3 a V3 b → V3 { ^ @ V3 { + . a x . b x + . a y . b y + . a z . b z } }

inline @ v3_sub V3 a V3 b → V3 { ^ @ V3 { - . a x . b x - . a y . b y - . a z . b z } }

inline @ v3_mul V3 a V3 b → V3 { ^ @ V3 { * . a x . b x * . a y . b y * . a z . b z } }

inline @ v3_scale V3 a f k → V3 { ^ @ V3 { * . a x k * . a y k * . a z k } }

// a + b · k
inline @ v3_mad V3 a V3 b f k → V3 { ^ @ V3 { + . a x * . b x k + . a y * . b y k + . a z * . b z k } }

inline @ v3_neg V3 a → V3 { ^ @ V3 { - 0.0 . a x - 0.0 . a y - 0.0 . a z } }

inline @ v3_dot V3 a V3 b → f { ^ + + * . a x . b x * . a y . b y * . a z . b z }

inline @ v3_cross V3 a V3 b → V3 {
    ^ @ V3 { - * . a y . b z * . a z . b y - * . a z . b x * . a x . b z - * . a x . b y * . a y . b x }
}

inline @ v3_len V3 a → f { ^ ( float_sqrt ( v3_dot a a ) ) }

inline @ v3_dist V3 a V3 b → f { ^ ( v3_len ( v3_sub a b ) ) }

inline @ v3_lerp V3 a V3 b f t → V3 { ^ ( v3_mad a ( v3_sub b a ) t ) }

inline @ f_min f a f b → f { ^ ? < a b a b }

inline @ f_max f a f b → f { ^ ? > a b a b }

inline @ f_clamp f x f lo f hi → f { ^ ? < x lo lo ? > x hi hi x }

inline @ f_lerp f a f b f t → f { ^ + a * - b a t }

// 0 at a, 1 at b, smooth between them and flat outside.
@ f_smoothstep f a f b f x → f {
    ? == a b { ^ ? < x a 0.0 1.0 } {}
    : f t ( f_clamp / - x a - b a 0.0 1.0 )
    ^ * * t t - 3.0 * 2.0 t
}

inline @ v3_min V3 a V3 b → V3 { ^ @ V3 { ( f_min . a x . b x ) ( f_min . a y . b y ) ( f_min . a z . b z ) } }

inline @ v3_max V3 a V3 b → V3 { ^ @ V3 { ( f_max . a x . b x ) ( f_max . a y . b y ) ( f_max . a z . b z ) } }

// The unit vector along `a`; `other` where `a` has no direction. (Scaled by its
// largest component first, so that a tiny vector keeps its direction and a huge
// one does not overflow.)
@ v3_unit_or V3 a V3 other → V3 {
    : f m ( f_max ( float_abs . a x ) ( f_max ( float_abs . a y ) ( float_abs . a z ) ) )
    ? & > m 0.0 < m 1.7976931348623157e308 {} { ^ other }
    // (1 / m is no number for the very smallest)
    : V3 s ? < m 1.0e-300 @ V3 { / . a x m / . a y m / . a z m } ( v3_scale a / 1.0 m )
    : f l ( v3_len s )
    ? > l 0.0 { ^ ( v3_scale s / 1.0 l ) } {}
    ^ other
}

@ v3_unit V3 a → V3 { ^ ( v3_unit_or a @ V3 { 0.0 1.0 0.0 } ) }

@ v3_is_finite V3 a → b {
    : f s + + * 0.0 . a x * 0.0 . a y * 0.0 . a z
    ^ == s 0.0
}

// Two unit vectors that make a right-handed frame with the unit vector n
// (Duff et al., without a branch on the axis).
@ v3_basis_x V3 n → V3 {
    : f s ? < . n z 0.0 -1.0 1.0
    : f a / -1.0 + s . n z
    ^ @ V3 { + 1.0 * * s * . n x . n x a * * s * . n x . n y a * - 0.0 s . n x }
}

@ v3_basis_y V3 n → V3 {
    : f s ? < . n z 0.0 -1.0 1.0
    : f a / -1.0 + s . n z
    ^ @ V3 { * * . n x . n y a + s * * . n y . n y a - 0.0 . n y }
}

// ── quaternions ──

inline @ quat_one → Quat { ^ @ Quat { 0.0 0.0 0.0 1.0 } }

@ quat_axis V3 axis f angle → Quat {
    : V3 a ( v3_unit axis )
    : f s ( float_sin * 0.5 angle )
    ^ @ Quat { * . a x s * . a y s * . a z s ( float_cos * 0.5 angle ) }
}

// a after b.
@ quat_mul Quat a Quat b → Quat {
    ^ @ Quat {
        - + + * . a w . b x * . a x . b w * . a y . b z * . a z . b y
        + + - * . a w . b y * . a x . b z * . a y . b w * . a z . b x
        + - + * . a w . b z * . a x . b y * . a y . b x * . a z . b w
        - - - * . a w . b w * . a x . b x * . a y . b y * . a z . b z
    }
}

@ quat_dot Quat a Quat b → f { ^ + + + * . a x . b x * . a y . b y * . a z . b z * . a w . b w }

@ quat_unit Quat q → Quat {
    : f l ( float_sqrt ( quat_dot q q ) )
    ? & > l 0.0 < l 1.7976931348623157e308 {} { ^ ( quat_one ) }
    : f k / 1.0 l
    ^ @ Quat { * . q x k * . q y k * . q z k * . q w k }
}

inline @ quat_conj Quat q → Quat { ^ @ Quat { - 0.0 . q x - 0.0 . q y - 0.0 . q z . q w } }

@ quat_rotate Quat q V3 v → V3 {
    : V3 u @ V3 { . q x . q y . q z }
    : V3 t ( v3_scale ( v3_cross u v ) 2.0 )
    ^ ( v3_add ( v3_mad v t . q w ) ( v3_cross u t ) )
}

// The shorter way round, at an even speed.
@ quat_slerp Quat a Quat b0 f t → Quat {
    : f d0 ( quat_dot a b0 )
    : f sg ? < d0 0.0 -1.0 1.0
    : f d * d0 sg
    : ~ f ka - 1.0 t
    : ~ f kb t
    ? < d 0.9995 {
        : f th ( float_atan2 ( float_sqrt - 1.0 * d d ) d )
        : f s ( float_sin th )
        = ka / ( float_sin * ka th ) s
        = kb / ( float_sin * kb th ) s
    } {}
    = kb * kb sg
    ^ ( quat_unit @ Quat { + * . a x ka * . b0 x kb + * . a y ka * . b0 y kb + * . a z ka * . b0 z kb + * . a w ka * . b0 w kb } )
}

// The rotation that takes the unit vector a to the unit vector b.
@ quat_between V3 a V3 b → Quat {
    : f d ( v3_dot a b )
    ? < d -0.999999 { ^ ( quat_axis ( v3_basis_x a ) 3.141592653589793 ) } {}
    : V3 c ( v3_cross a b )
    ^ ( quat_unit @ Quat { . c x . c y . c z + 1.0 d } )
}

// ── affine transforms ──

@ aff_one → Aff { ^ @ Aff { @ V3 { 1.0 0.0 0.0 } @ V3 { 0.0 1.0 0.0 } @ V3 { 0.0 0.0 1.0 } @ V3 { 0.0 0.0 0.0 } } }

@ aff_move V3 t → Aff { : ~ Aff m ( aff_one ) = . m t t ^ m }

@ aff_trs V3 t Quat q V3 s → Aff {
    : f x2 + . q x . q x
    : f y2 + . q y . q y
    : f z2 + . q z . q z
    : f xx * . q x x2
    : f yy * . q y y2
    : f zz * . q z z2
    : f xy * . q x y2
    : f xz * . q x z2
    : f yz * . q y z2
    : f wx * . q w x2
    : f wy * . q w y2
    : f wz * . q w z2
    ^ @ Aff {
        ( v3_scale @ V3 { - 1.0 + yy zz + xy wz - xz wy } . s x )
        ( v3_scale @ V3 { - xy wz - 1.0 + xx zz + yz wx } . s y )
        ( v3_scale @ V3 { + xz wy - yz wx - 1.0 + xx yy } . s z )
        t
    }
}

// A direction through m: no translation.
inline @ aff_dir Aff m V3 v → V3 {
    ^ ( v3_mad ( v3_mad ( v3_scale . m x . v x ) . m y . v y ) . m z . v z )
}

inline @ aff_point Aff m V3 p → V3 { ^ ( v3_add ( aff_dir m p ) . m t ) }

// a after b.
@ aff_mul Aff a Aff b → Aff {
    ^ @ Aff { ( aff_dir a . b x ) ( aff_dir a . b y ) ( aff_dir a . b z ) ( aff_point a . b t ) }
}

@ aff_det Aff m → f { ^ ( v3_dot . m x ( v3_cross . m y . m z ) ) }

// The inverse; F when m flattens space.
@ aff_inverse Aff m → ?Aff {
    : f d ( aff_det m )
    ? & != d 0.0 == 0.0 * 0.0 d {} { ^ @ ?Aff { F } }
    : f k / 1.0 d
    ? == 0.0 * 0.0 k {} { ^ @ ?Aff { F } }
    : V3 a ( v3_scale ( v3_cross . m y . m z ) k )
    : V3 b ( v3_scale ( v3_cross . m z . m x ) k )
    : V3 c ( v3_scale ( v3_cross . m x . m y ) k )
    : ~ Aff r @ Aff { @ V3 { . a x . b x . c x } @ V3 { . a y . b y . c y } @ V3 { . a z . b z . c z } ( v3_zero ) }
    = . r t ( v3_neg ( aff_dir r . m t ) )
    ^ @ ?Aff { T r }
}

// A normal of a surface moved by m: across the surface still, unit length, and
// on the same side also where m mirrors.
@ aff_normal Aff m V3 n → V3 {
    : V3 r ( v3_mad ( v3_mad ( v3_scale ( v3_cross . m y . m z ) . n x ) ( v3_cross . m z . m x ) . n y ) ( v3_cross . m x . m y ) . n z )
    ^ ( v3_unit_or ? < ( aff_det m ) 0.0 ( v3_neg r ) r n )
}

// Where something stands at `eye` that looks at `at` along its -Z.
@ aff_look V3 eye V3 at V3 up → Aff {
    : V3 z ( v3_unit_or ( v3_sub eye at ) @ V3 { 0.0 0.0 1.0 } )
    : V3 x ( v3_unit_or ( v3_cross up z ) ( v3_basis_x z ) )
    ^ @ Aff { x ( v3_cross z x ) z eye }
}

// The rotation of a frame of three unit axes.
@ quat_of_axes V3 x V3 y V3 z → Quat {
    : f tr + + . x x . y y . z z
    ? > tr 0.0 {
        : f s * 2.0 ( float_sqrt + tr 1.0 )
        ^ ( quat_unit @ Quat { / - . y z . z y s / - . z x . x z s / - . x y . y x s * 0.25 s } )
    } {}
    ? & > . x x . y y > . x x . z z {
        : f s * 2.0 ( float_sqrt ( f_max 1.0e-300 - - + 1.0 . x x . y y . z z ) )
        ^ ( quat_unit @ Quat { * 0.25 s / + . y x . x y s / + . z x . x z s / - . y z . z y s } )
    } {}
    ? > . y y . z z {
        : f s * 2.0 ( float_sqrt ( f_max 1.0e-300 - - + 1.0 . y y . x x . z z ) )
        ^ ( quat_unit @ Quat { / + . y x . x y s * 0.25 s / + . z y . y z s / - . z x . x z s } )
    } {}
    : f s * 2.0 ( float_sqrt ( f_max 1.0e-300 - - + 1.0 . z z . x x . y y ) )
    ^ ( quat_unit @ Quat { / + . z x . x z s / + . z y . y z s * 0.25 s / - . x y . y x s } )
}

// Move, rotate, scale: what aff_trs makes m from again, as far as m has no shear.
: Trs { V3 t Quat r V3 s }

@ aff_split Aff m → Trs {
    : f neg ? < ( aff_det m ) 0.0 -1.0 1.0
    : V3 s @ V3 { * neg ( v3_len . m x ) ( v3_len . m y ) ( v3_len . m z ) }
    : V3 x ( v3_scale ( v3_unit_or . m x @ V3 { 1.0 0.0 0.0 } ) neg )
    : V3 y ( v3_unit_or . m y @ V3 { 0.0 1.0 0.0 } )
    : V3 z ( v3_unit_or . m z @ V3 { 0.0 0.0 1.0 } )
    ^ @ Trs { . m t ( quat_of_axes x y z ) s }
}

// ── boxes ──

// Holds nothing; growing it by a point gives that point.
@ box3_none → Box3 { ^ @ Box3 { ( v3_all 1.0e300 ) ( v3_all -1.0e300 ) } }

@ box3_is_none Box3 b → b { ^ | > . . b lo x . . b hi x | > . . b lo y . . b hi y > . . b lo z . . b hi z }

inline @ box3_grow Box3 b V3 p → Box3 { ^ @ Box3 { ( v3_min . b lo p ) ( v3_max . b hi p ) } }

inline @ box3_join Box3 a Box3 b → Box3 { ^ @ Box3 { ( v3_min . a lo . b lo ) ( v3_max . a hi . b hi ) } }

@ box3_mid Box3 b → V3 { ^ ( v3_scale ( v3_add . b lo . b hi ) 0.5 ) }

@ box3_size Box3 b → V3 { ? ( box3_is_none b ) { ^ ( v3_zero ) } {} ^ ( v3_sub . b hi . b lo ) }

@ box3_area Box3 b → f {
    : V3 d ( box3_size b )
    ^ * 2.0 + + * . d x . d y * . d y . d z * . d z . d x
}

// The box around b moved by m.
@ box3_moved Box3 b Aff m → Box3 {
    ? ( box3_is_none b ) { ^ b } {}
    : V3 c ( aff_point m ( box3_mid b ) )
    : V3 h ( v3_scale ( box3_size b ) 0.5 )
    : V3 e @ V3 {
        + + * ( float_abs . . m x x ) . h x * ( float_abs . . m y x ) . h y * ( float_abs . . m z x ) . h z
        + + * ( float_abs . . m x y ) . h x * ( float_abs . . m y y ) . h y * ( float_abs . . m z y ) . h z
        + + * ( float_abs . . m x z ) . h x * ( float_abs . . m y z ) . h y * ( float_abs . . m z z ) . h z
    }
    ^ @ Box3 { ( v3_sub c e ) ( v3_add c e ) }
}
