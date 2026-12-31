// physics3d/num.nu — the arithmetic of the engine.
//
// Everything here is made of + - * / and square roots, whose results IEEE 754
// fixes to the last bit: the same numbers on every machine.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/float.nu`
$ `deps/vmath/src/vec.nu`

: f PI2 6.283185307179586

// A rotation as three columns: where the axes go.
: Rot { V3 x V3 y V3 z }

// A symmetric matrix.
: Sym3 { f xx f xy f xz f yy f yz f zz }

inline @ rot_of Quat q → Rot {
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
    ^ @ Rot {
        @ V3 { - 1.0 + yy zz + xy wz - xz wy }
        @ V3 { - xy wz - 1.0 + xx zz + yz wx }
        @ V3 { + xz wy - yz wx - 1.0 + xx yy }
    }
}

// m · v
inline @ rot_mul Rot m V3 v → V3 {
    ^ @ V3 {
        + + * . . m x x . v x * . . m y x . v y * . . m z x . v z
        + + * . . m x y . v x * . . m y y . v y * . . m z y . v z
        + + * . . m x z . v x * . . m y z . v y * . . m z z . v z
    }
}

// mᵀ · v
inline @ rot_tmul Rot m V3 v → V3 { ^ @ V3 { ( v3_dot . m x v ) ( v3_dot . m y v ) ( v3_dot . m z v ) } }

// aᵀ · b
inline @ rot_tmul_rot Rot a Rot b → Rot { ^ @ Rot { ( rot_tmul a . b x ) ( rot_tmul a . b y ) ( rot_tmul a . b z ) } }

inline @ sym_mul Sym3 s V3 v → V3 {
    ^ @ V3 {
        + + * . s xx . v x * . s xy . v y * . s xz . v z
        + + * . s xy . v x * . s yy . v y * . s yz . v z
        + + * . s xz . v x * . s yz . v y * . s zz . v z
    }
}

inline @ sym_add Sym3 a Sym3 b → Sym3 {
    ^ @ Sym3 { + . a xx . b xx + . a xy . b xy + . a xz . b xz + . a yy . b yy + . a yz . b yz + . a zz . b zz }
}

inline @ sym_scale Sym3 a f k → Sym3 {
    ^ @ Sym3 { * . a xx k * . a xy k * . a xz k * . a yy k * . a yz k * . a zz k }
}

inline @ sym_zero → Sym3 { ^ @ Sym3 { 0.0 0.0 0.0 0.0 0.0 0.0 } }

inline @ sym_diag f a f b f c → Sym3 { ^ @ Sym3 { a 0.0 0.0 b 0.0 c } }

// The inverse; all zeros where there is none.
@ sym_inverse Sym3 s → Sym3 {
    : f a - * . s yy . s zz * . s yz . s yz
    : f b - * . s xz . s yz * . s xy . s zz
    : f c - * . s xy . s yz * . s xz . s yy
    : f d + + * . s xx a * . s xy b * . s xz c
    ? & > ( float_abs d ) 0.0 < ( float_abs d ) 1.0e300 {} { ^ ( sym_zero ) }
    : f k / 1.0 d
    ^ @ Sym3 {
        * a k * b k * c k
        * - * . s xx . s zz * . s xz . s xz k
        * - * . s xy . s xz * . s xx . s yz k
        * - * . s xx . s yy * . s xy . s xy k
    }
}

// r · s · rᵀ
inline @ sym_turned Sym3 s Rot r → Sym3 {
    : V3 a ( rot_mul r @ V3 { . s xx . s xy . s xz } )
    : V3 b ( rot_mul r @ V3 { . s xy . s yy . s yz } )
    : V3 c ( rot_mul r @ V3 { . s xz . s yz . s zz } )
    // (a, b, c: the columns of r·s; times rᵀ)
    ^ @ Sym3 {
        + + * . a x . . r x x * . b x . . r y x * . c x . . r z x
        + + * . a x . . r x y * . b x . . r y y * . c x . . r z y
        + + * . a x . . r x z * . b x . . r y z * . c x . . r z z
        + + * . a y . . r x y * . b y . . r y y * . c y . . r z y
        + + * . a y . . r x z * . b y . . r y z * . c y . . r z z
        + + * . a z . . r x z * . b z . . r y z * . c z . . r z z
    }
}

// The inertia of mass m a way d from the centre.
@ sym_steiner f m V3 d → Sym3 {
    : f xx * . d x . d x
    : f yy * . d y . d y
    : f zz * . d z . d z
    ^ @ Sym3 { * m + yy zz * m - 0.0 * . d x . d y * m - 0.0 * . d x . d z * m + xx zz * m - 0.0 * . d y . d z * m + xx yy }
}

// ── records in a list of numbers ──

inline @ get3 ( Slice f ) s i k → V3 { ^ @ V3 { ( slice_at [f] s k ) ( slice_at [f] s + k 1 ) ( slice_at [f] s + k 2 ) } }

inline @ set3 ( Slice f ) s i k V3 v → v { ( slice_put [f] s k . v x ) ( slice_put [f] s + k 1 . v y ) ( slice_put [f] s + k 2 . v z ) }

inline @ add3 ( Slice f ) s i k V3 v → v {
    ( slice_put [f] s k + ( slice_at [f] s k ) . v x )
    ( slice_put [f] s + k 1 + ( slice_at [f] s + k 1 ) . v y )
    ( slice_put [f] s + k 2 + ( slice_at [f] s + k 2 ) . v z )
}

inline @ get4 ( Slice f ) s i k → Quat { ^ @ Quat { ( slice_at [f] s k ) ( slice_at [f] s + k 1 ) ( slice_at [f] s + k 2 ) ( slice_at [f] s + k 3 ) } }

inline @ set4 ( Slice f ) s i k Quat q → v {
    ( slice_put [f] s k . q x ) ( slice_put [f] s + k 1 . q y ) ( slice_put [f] s + k 2 . q z ) ( slice_put [f] s + k 3 . q w )
}

inline @ get6 ( Slice f ) s i k → Sym3 {
    ^ @ Sym3 { ( slice_at [f] s k ) ( slice_at [f] s + k 1 ) ( slice_at [f] s + k 2 ) ( slice_at [f] s + k 3 ) ( slice_at [f] s + k 4 ) ( slice_at [f] s + k 5 ) }
}

inline @ set6 ( Slice f ) s i k Sym3 m → v {
    ( slice_put [f] s k . m xx ) ( slice_put [f] s + k 1 . m xy ) ( slice_put [f] s + k 2 . m xz )
    ( slice_put [f] s + k 3 . m yy ) ( slice_put [f] s + k 4 . m yz ) ( slice_put [f] s + k 5 . m zz )
}

inline @ getbox ( Slice f ) s i k → Box3 { ^ @ Box3 { ( get3 s k ) ( get3 s + k 3 ) } }

inline @ setbox ( Slice f ) s i k Box3 b → v { ( set3 s k . b lo ) ( set3 s + k 3 . b hi ) }

inline @ box3_meet Box3 a Box3 b → b {
    ^ & & & & & <= . . a lo x . . b hi x <= . . b lo x . . a hi x
    <= . . a lo y . . b hi y <= . . b lo y . . a hi y
    <= . . a lo z . . b hi z <= . . b lo z . . a hi z
}

inline @ box3_holds Box3 a Box3 b → b {
    ^ & & & & & <= . . a lo x . . b lo x >= . . a hi x . . b hi x
    <= . . a lo y . . b lo y >= . . a hi y . . b hi y
    <= . . a lo z . . b lo z >= . . a hi z . . b hi z
}

inline @ box3_wide Box3 a f m → Box3 { : V3 d ( v3_all m ) ^ @ Box3 { ( v3_sub . a lo d ) ( v3_add . a hi d ) } }

// n records of zeros more at the end of v.
@ more_f ( Vec f ) v i n → v { : b _r ( vec_resize_zeroed [f] v + ( vec_len [f] v ) n ) }

@ more_i ( Vec i ) v i n → v { : b _r ( vec_resize_zeroed [i] v + ( vec_len [i] v ) n ) }

// ── angles ──

inline @ quat_turned Quat q V3 v → V3 {
    : V3 u @ V3 { . q x . q y . q z }
    : V3 t ( v3_scale ( v3_cross u v ) 2.0 )
    ^ ( v3_add ( v3_mad v t . q w ) ( v3_cross u t ) )
}

// The sine and the cosine of x, as a V2 of cosine and sine.
@ cos_sin f x → V2 {
    : f a ( float_abs x )
    ? < a 1.0e9 {} { ^ @ V2 { 1.0 0.0 } }
    : i k ( _nearest_i * x 0.6366197723675814 )
    : f fk # f k
    // (π/2 in two parts, so that what is taken away is exact)
    : f r - - x * fk 1.5707963267341256 * fk 6.077100506506192e-11
    : f r2 * r r
    : f s + r * * r r2 + -0.16666666666666666 * r2 + 0.008333333333333333 * r2 + -0.0001984126984126984 * r2 + 2.7557319223985893e-06 * r2 + -2.505210838544172e-08 * r2 + 1.6059043836821613e-10 * r2 -7.647163731819816e-13
    : f c + 1.0 * r2 + -0.5 * r2 + 0.041666666666666664 * r2 + -0.001388888888888889 * r2 + 2.48015873015873e-05 * r2 + -2.755731922398589e-07 * r2 + 2.08767569878681e-09 * r2 -1.1470745597729725e-11
    : i q & k 3
    ? == q 0 { ^ @ V2 { c s } } {}
    ? == q 1 { ^ @ V2 { - 0.0 s c } } {}
    ? == q 2 { ^ @ V2 { - 0.0 c - 0.0 s } } {}
    ^ @ V2 { s - 0.0 c }
}

inline @ _nearest_i f x → i { ^ ? < x 0.0 # i - x 0.5 # i + x 0.5 }

// atan of 0 … 1.
@ __atan01 f x → f {
    // tan(π/8) splits the range: atan x = π/4 + atan( (x - 1) / (x + 1) )
    : b up > x 0.41421356237309503
    : f t ? up / - x 1.0 + x 1.0 x
    : f z * t t
    : f p + 1.0 * z + -0.3333333333333333 * z + 0.2 * z + -0.14285714285714285 * z + 0.1111111111111111 * z + -0.09090909090909091 * z + 0.07692307692307693 * z + -0.06666666666666667 * z + 0.058823529411764705 * z + -0.05263157894736842 * z + 0.047619047619047616 * z + -0.043478260869565216 * z + 0.04 * z + -0.037037037037037035 * z + 0.034482758620689655 * z -0.03225806451612903
    : f a * t p
    ^ ? up + 0.7853981633974483 a a
}

// The angle of (x, y), -π … π; 0 for (0, 0).
@ angle_of f y f x → f {
    : f ax ( float_abs x )
    : f ay ( float_abs y )
    ? & == ax 0.0 == ay 0.0 { ^ 0.0 } {}
    : ~ f a ? <= ay ax ( __atan01 / ay ax ) - 1.5707963267948966 ( __atan01 / ax ay )
    ? < x 0.0 { = a - 3.141592653589793 a } {}
    ^ ? < y 0.0 - 0.0 a a
}

@ quat_about V3 axis f angle → Quat {
    : V3 a ( v3_unit axis )
    : V2 h ( cos_sin * 0.5 angle )
    ^ @ Quat { * . a x . h y * . a y . h y * . a z . h y . h x }
}

// q turned by the rotation vector w (an axis times an angle, in the world).
@ quat_spun Quat q V3 w → Quat {
    : f a2 ( v3_dot w w )
    : ~ f s 0.5
    : ~ f c 1.0
    ? < a2 0.25 {
        // the series of sin(a/2)/a and cos(a/2)
        : f z * 0.25 a2
        = s * 0.5 + 1.0 * z + -0.16666666666666666 * z + 0.008333333333333333 * z + -0.0001984126984126984 * z 2.7557319223985893e-06
        = c + 1.0 * z + -0.5 * z + 0.041666666666666664 * z + -0.001388888888888889 * z 2.48015873015873e-05
    } {
        : f a ( float_sqrt a2 )
        : V2 h ( cos_sin * 0.5 a )
        = s / . h y a
        = c . h x
    }
    ^ ( quat_unit ( quat_mul @ Quat { * . w x s * . w y s * . w z s c } q ) )
}

@ is_real f x → b { ^ < ( float_abs x ) 1.0e300 }

@ v3_real V3 a → b { ^ & & ( is_real . a x ) ( is_real . a y ) ( is_real . a z ) }

@ v3_within V3 a f most → b { ^ & & <= ( float_abs . a x ) most <= ( float_abs . a y ) most <= ( float_abs . a z ) most }

@ near_one Quat q → b { ^ < ( float_abs - ( quat_dot q q ) 1.0 ) 1.0e-6 }
